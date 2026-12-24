import 'dart:convert';

import 'package:postgres/postgres.dart';

import '../appointments/booking_window.dart';
import '../boot_config.dart';
import '../localities/localities_repository.dart';
import '../providers_repository.dart';
import '../salon_time.dart';

/// One migration: an id and its ordered statements (each `execute` runs a
/// single statement in extended mode).
typedef _Migration = ({String id, List<String> statements});

/// Schema migrations, applied in order and recorded in `schema_migrations` so
/// each runs at most once. Embedded as Dart (not loose `.sql` files) so they
/// ship with `dart_frog build` and are unit-testable. (docs/BACKEND.md §1)
const List<_Migration> _migrations = [
  (
    id: '0001_init',
    statements: [
      '''
CREATE TABLE IF NOT EXISTS users (
  id          text PRIMARY KEY,
  phone_number text UNIQUE NOT NULL,
  name        text,
  email       text,
  avatar_url  text,
  created_at  timestamptz NOT NULL DEFAULT now()
)''',
      '''
CREATE TABLE IF NOT EXISTS otp_codes (
  phone_number text PRIMARY KEY,
  code_hash    text NOT NULL,
  expires_at   timestamptz NOT NULL,
  attempts_left int NOT NULL,
  resends_left  int NOT NULL
)''',
      '''
CREATE TABLE IF NOT EXISTS refresh_tokens (
  token_hash text PRIMARY KEY,
  user_id    text NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  role       text NOT NULL,
  family_id  text NOT NULL,
  rotated    boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now()
)''',
      'CREATE INDEX IF NOT EXISTS refresh_tokens_family_idx ON refresh_tokens(family_id)',
      '''
CREATE TABLE IF NOT EXISTS providers (
  id          text PRIMARY KEY,
  category    text,
  commune     text,
  rating      double precision NOT NULL DEFAULT 0,
  name        text,
  description text,
  address     text,
  data        jsonb NOT NULL
)''',
      'CREATE INDEX IF NOT EXISTS providers_category_idx ON providers(category)',
      'CREATE INDEX IF NOT EXISTS providers_commune_idx ON providers(commune)',
      'CREATE INDEX IF NOT EXISTS providers_rating_idx ON providers(rating DESC)',
    ],
  ),
  (
    id: '0002_appointments',
    statements: [
      '''
CREATE TABLE IF NOT EXISTS appointments (
  id                        text PRIMARY KEY,
  user_id                   text NOT NULL,
  provider_id               text NOT NULL,
  service_ids               jsonb NOT NULL,
  artist_id                 text,
  appointment_date          timestamptz NOT NULL,
  status                    text NOT NULL,
  total_price               double precision NOT NULL,
  deposit_amount            double precision NOT NULL DEFAULT 0,
  balance_due               double precision NOT NULL DEFAULT 0,
  cancellation_window_hours int NOT NULL DEFAULT 24,
  client_name               text,
  client_phone              text,
  notes                     text,
  deposit_screenshot_url    text,
  created_at                timestamptz NOT NULL DEFAULT now()
)''',
      'CREATE INDEX IF NOT EXISTS appointments_user_idx ON appointments(user_id)',
      'CREATE INDEX IF NOT EXISTS appointments_provider_date_idx '
          'ON appointments(provider_id, appointment_date)',
      // Atomic double-booking guard: at most one non-cancelled booking per
      // (provider, exact start). Duration-overlap exclusion is a follow-up.
      'CREATE UNIQUE INDEX IF NOT EXISTS appointments_slot_unique '
          "ON appointments(provider_id, appointment_date) "
          "WHERE status IN ('pending', 'confirmed')",
    ],
  ),
  (
    id: '0003_provider_accounts',
    statements: [
      '''
CREATE TABLE IF NOT EXISTS provider_users (
  id                  text PRIMARY KEY,
  phone_number        text UNIQUE NOT NULL,
  name                text,
  business_name       text NOT NULL,
  business_type       text NOT NULL,
  email               text,
  address             text,
  verification_status text NOT NULL DEFAULT 'pending',
  rejection_reason    text,
  provider_id         text,
  created_at          timestamptz NOT NULL DEFAULT now()
)''',
      // Separate from the consumer `otp_codes` (both phone-keyed) so a phone
      // used as both consumer and provider doesn't collide.
      '''
CREATE TABLE IF NOT EXISTS provider_otp_codes (
  phone_number  text PRIMARY KEY,
  code_hash     text NOT NULL,
  expires_at    timestamptz NOT NULL,
  attempts_left int NOT NULL,
  resends_left  int NOT NULL
)''',
    ],
  ),
  (
    id: '0004_provider_refresh_tokens',
    statements: [
      // Provider refresh-token families (hashed, rotating, reuse → family
      // revoke). `account_id` is the provider_users row (the JWT `sub`) —
      // separate from the consumer `refresh_tokens` table, which FKs to users.
      '''
CREATE TABLE IF NOT EXISTS provider_refresh_tokens (
  token_hash text PRIMARY KEY,
  account_id text NOT NULL REFERENCES provider_users(id) ON DELETE CASCADE,
  family_id  text NOT NULL,
  rotated    boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now()
)''',
      'CREATE INDEX IF NOT EXISTS provider_refresh_tokens_family_idx '
          'ON provider_refresh_tokens(family_id)',
    ],
  ),
  (
    // Normalize the salon catalogue + working hours out of the providers JSONB
    // document into first-class tables (design: docs/design/
    // provider-services-availability-backend.md). The provider DTO is
    // reassembled from these by the repository, so reads / slot engine /
    // booking are unchanged. Backfilled from `data` at startup (see
    // backfillCatalogueIfNeeded), which then strips them from `data`.
    id: '0005_provider_catalogue',
    statements: [
      '''
CREATE TABLE IF NOT EXISTS provider_services (
  id                text PRIMARY KEY,
  provider_id       text NOT NULL REFERENCES providers(id) ON DELETE CASCADE,
  name              text NOT NULL,
  description       text NOT NULL DEFAULT '',
  price             double precision NOT NULL,
  price_max         double precision,
  duration_minutes  int NOT NULL,
  duration_variants jsonb NOT NULL DEFAULT '{}',
  artist_ids        jsonb NOT NULL DEFAULT '[]',
  active            boolean NOT NULL DEFAULT true,
  created_at        timestamptz NOT NULL DEFAULT now()
)''',
      'CREATE INDEX IF NOT EXISTS provider_services_provider_idx '
          'ON provider_services(provider_id)',
      // One config row per provider (the scalar buffer + an anchor row).
      '''
CREATE TABLE IF NOT EXISTS provider_availability (
  provider_id            text PRIMARY KEY REFERENCES providers(id) ON DELETE CASCADE,
  buffer_minutes         int NOT NULL DEFAULT 0,
  booking_horizon_days   int NOT NULL DEFAULT 365,
  minimum_notice_minutes int NOT NULL DEFAULT 60
)''',
      '''
CREATE TABLE IF NOT EXISTS provider_working_hours (
  id           text PRIMARY KEY,
  provider_id  text NOT NULL REFERENCES providers(id) ON DELETE CASCADE,
  weekday      smallint NOT NULL CHECK (weekday BETWEEN 0 AND 6),
  start_time   time NOT NULL,
  end_time     time NOT NULL,
  is_available boolean NOT NULL DEFAULT true
)''',
      'CREATE INDEX IF NOT EXISTS provider_working_hours_provider_idx '
          'ON provider_working_hours(provider_id)',
      '''
CREATE TABLE IF NOT EXISTS provider_breaks (
  id          text PRIMARY KEY,
  provider_id text NOT NULL REFERENCES providers(id) ON DELETE CASCADE,
  weekday     smallint NOT NULL CHECK (weekday BETWEEN 0 AND 6),
  start_time  time NOT NULL,
  end_time    time NOT NULL
)''',
      'CREATE INDEX IF NOT EXISTS provider_breaks_provider_idx '
          'ON provider_breaks(provider_id)',
      '''
CREATE TABLE IF NOT EXISTS provider_blocked_dates (
  provider_id  text NOT NULL REFERENCES providers(id) ON DELETE CASCADE,
  blocked_date date NOT NULL,
  PRIMARY KEY (provider_id, blocked_date)
)''',
    ],
  ),
  (
    // Consumer favorites: saved providers per user. The PK doubles as the
    // list-by-user index and makes add idempotent (ON CONFLICT DO NOTHING).
    id: '0006_favorites',
    statements: [
      '''
CREATE TABLE IF NOT EXISTS favorites (
  user_id     text NOT NULL,
  provider_id text NOT NULL,
  created_at  timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, provider_id)
)''',
    ],
  ),
  (
    // Consumer reviews: one per completed appointment (UNIQUE appointment_id →
    // upsert), attributed to the artist who performed it. Provider/artist
    // ratings stay denormalized; this is the source of truth for recompute.
    id: '0007_reviews',
    statements: [
      '''
CREATE TABLE IF NOT EXISTS reviews (
  id             text PRIMARY KEY,
  appointment_id text NOT NULL UNIQUE,
  provider_id    text NOT NULL REFERENCES providers(id) ON DELETE CASCADE,
  user_id        text NOT NULL,
  user_name      text NOT NULL,
  rating         smallint NOT NULL CHECK (rating BETWEEN 1 AND 5),
  text           text NOT NULL DEFAULT '',
  verified       boolean NOT NULL DEFAULT true,
  artist_id      text,
  artist_name    text,
  service_name   text NOT NULL DEFAULT '',
  photo_urls     jsonb NOT NULL DEFAULT '[]',
  created_at     timestamptz NOT NULL DEFAULT now()
)''',
      'CREATE INDEX IF NOT EXISTS reviews_provider_idx '
          'ON reviews(provider_id, created_at DESC)',
    ],
  ),
  (
    // Provider KYC: the submitted documents' metadata + private storage keys
    // (the bytes live in a private bucket; only the key + metadata are here).
    id: '0008_kyc_docs',
    statements: [
      "ALTER TABLE provider_users "
          "ADD COLUMN IF NOT EXISTS kyc_docs jsonb NOT NULL DEFAULT '[]'",
    ],
  ),
  (
    // Booking duration-overlap exclusion (T11 follow-up). The exact-start
    // unique index only blocks identical starts; this rejects any time-range
    // overlap per provider atomically (concurrency-safe). Range is half-open
    // [start, start+duration) so back-to-back bookings are allowed. Buffer
    // stays an app-level slot-engine concern.
    id: '0009_booking_overlap_exclusion',
    // rollback-unsafe: appointments_no_overlap rejects any time-range overlap
    // per provider. An image from before this migration books by exact slot
    // only, so two overlapping-but-not-identical bookings were legal to it and
    // the database now refuses the second. The constraint survives a rollback;
    // the code that respected it does not.
    statements: [
      'ALTER TABLE appointments '
          'ADD COLUMN IF NOT EXISTS duration_minutes int NOT NULL DEFAULT 30',
      // `ends_at` is stored (computed in Dart = start + duration) because
      // `timestamptz + interval` is STABLE, not IMMUTABLE, so it can't appear
      // in the constraint expression. Ranging over two plain columns is
      // immutable. Empty table at migration time → the default is unused.
      'ALTER TABLE appointments '
          'ADD COLUMN IF NOT EXISTS ends_at timestamptz NOT NULL DEFAULT now()',
      'CREATE EXTENSION IF NOT EXISTS btree_gist',
      '''
ALTER TABLE appointments ADD CONSTRAINT appointments_no_overlap
  EXCLUDE USING gist (
    provider_id WITH =,
    tstzrange(appointment_date, ends_at) WITH &&
  ) WHERE (status IN ('pending', 'confirmed'))''',
    ],
  ),
  (
    id: '0010_admin',
    statements: [
      // Internal Myweli staff. Seeded super-admin; no self-signup.
      '''
CREATE TABLE admins (
  id text PRIMARY KEY,
  email text NOT NULL UNIQUE,
  password_hash text NOT NULL,
  status text NOT NULL DEFAULT 'active',
  created_at timestamptz NOT NULL DEFAULT now()
)''',
      '''
CREATE TABLE admin_refresh_tokens (
  token_hash text PRIMARY KEY,
  admin_id text NOT NULL REFERENCES admins(id) ON DELETE CASCADE,
  family_id text NOT NULL,
  rotated boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now()
)''',
      'CREATE INDEX admin_refresh_family_idx '
          'ON admin_refresh_tokens(family_id)',
      // Append-only record of every privileged admin action.
      '''
CREATE TABLE audit_log (
  id text PRIMARY KEY,
  actor_admin_id text NOT NULL,
  action text NOT NULL,
  target_type text NOT NULL,
  target_id text,
  reason text,
  metadata jsonb NOT NULL DEFAULT '{}',
  created_at timestamptz NOT NULL DEFAULT now()
)''',
      'CREATE INDEX audit_log_created_idx ON audit_log(created_at DESC)',
      'CREATE INDEX audit_log_actor_idx ON audit_log(actor_admin_id)',
    ],
  ),
  (
    id: '0011_review_moderation',
    statements: [
      "ALTER TABLE reviews "
          "ADD COLUMN moderation_status text NOT NULL DEFAULT 'visible'",
      // Consumer reports (FR-REV-005). One report per (review, reporter).
      '''
CREATE TABLE review_reports (
  id text PRIMARY KEY,
  review_id text NOT NULL REFERENCES reviews(id) ON DELETE CASCADE,
  reporter_user_id text NOT NULL,
  reason text NOT NULL DEFAULT '',
  status text NOT NULL DEFAULT 'open',
  created_at timestamptz NOT NULL DEFAULT now(),
  resolved_by text,
  resolved_at timestamptz,
  UNIQUE (review_id, reporter_user_id)
)''',
      "CREATE INDEX review_reports_open_idx "
          "ON review_reports(review_id) WHERE status = 'open'",
    ],
  ),
  (
    id: '0012_provider_mgmt',
    statements: [
      // Admin marketplace management: suspend (hide from discovery + block new
      // bookings) and feature (homepage placement). Real columns so discovery
      // can filter/order on them (the rest of the provider lives in `data`).
      "ALTER TABLE providers ADD COLUMN status text NOT NULL DEFAULT 'active'",
      'ALTER TABLE providers '
          'ADD COLUMN featured boolean NOT NULL DEFAULT false',
    ],
  ),
  (
    id: '0013_user_status',
    statements: [
      // Admin can ban a consumer (blocks login + booking). active | banned.
      "ALTER TABLE users ADD COLUMN status text NOT NULL DEFAULT 'active'",
    ],
  ),
  (
    id: '0014_disputes',
    statements: [
      // Admin-recorded dispute cases on a booking (no money moves — no-custody).
      '''
CREATE TABLE disputes (
  id text PRIMARY KEY,
  appointment_id text NOT NULL REFERENCES appointments(id) ON DELETE CASCADE,
  opened_by text NOT NULL,
  status text NOT NULL DEFAULT 'open',
  reason text NOT NULL,
  resolution text,
  created_at timestamptz NOT NULL DEFAULT now(),
  resolved_by text,
  resolved_at timestamptz
)''',
      "CREATE INDEX disputes_open_idx ON disputes(created_at DESC) "
          "WHERE status = 'open'",
      'CREATE INDEX disputes_appointment_idx ON disputes(appointment_id)',
    ],
  ),
  (
    id: '0015_messaging',
    statements: [
      // Outbound-message log (FR-NOTIF-001). OTP is NOT stored here (sent via
      // MessagingService.sendOtp). Design: docs/design/messaging-notifications.md.
      '''
CREATE TABLE outbound_messages (
  id text PRIMARY KEY,
  recipient_phone text NOT NULL,
  channel text NOT NULL,
  template text NOT NULL,
  params jsonb NOT NULL DEFAULT '{}',
  body text NOT NULL,
  status text NOT NULL DEFAULT 'queued',
  provider_message_id text,
  created_at timestamptz NOT NULL DEFAULT now()
)''',
      'CREATE INDEX outbound_messages_recipient_idx '
          'ON outbound_messages(recipient_phone, created_at DESC)',
      'CREATE INDEX outbound_messages_provider_idx '
          'ON outbound_messages(provider_message_id)',
      // Promotional opt-out (transactional always sends).
      '''
CREATE TABLE messaging_opt_out (
  phone text PRIMARY KEY,
  opted_out boolean NOT NULL DEFAULT true,
  updated_at timestamptz NOT NULL DEFAULT now()
)''',
    ],
  ),
  (
    id: '0016_appointment_reminders',
    statements: [
      // Idempotency log for the 24h/2h reminder scheduler (one row per
      // appointment+kind). Design: docs/design/messaging-notifications.md.
      '''
CREATE TABLE appointment_reminders (
  appointment_id text NOT NULL REFERENCES appointments(id) ON DELETE CASCADE,
  kind text NOT NULL,
  sent_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (appointment_id, kind)
)''',
    ],
  ),
  (
    id: '0017_device_tokens',
    statements: [
      // FCM device-token registry (one token → one user). Design:
      // docs/design/push-notifications-fcm.md.
      '''
CREATE TABLE device_tokens (
  token text PRIMARY KEY,
  user_id text NOT NULL,
  role text NOT NULL,
  platform text NOT NULL,
  updated_at timestamptz NOT NULL DEFAULT now()
)''',
      'CREATE INDEX device_tokens_user_idx ON device_tokens(user_id)',
    ],
  ),
  (
    id: '0018_notifications',
    statements: [
      // In-app notification feed (per consumer). Design:
      // docs/design/notification-center.md.
      '''
CREATE TABLE notifications (
  id text PRIMARY KEY,
  user_id text NOT NULL,
  type text NOT NULL,
  title text NOT NULL,
  body text NOT NULL,
  route text,
  read boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now()
)''',
      'CREATE INDEX notifications_user_idx '
          'ON notifications(user_id, created_at DESC)',
    ],
  ),
  (
    id: '0019_notification_preferences',
    statements: [
      // Per-user notification opt-out prefs (default all on). Design:
      // docs/design/notification-preferences.md.
      '''
CREATE TABLE notification_preferences (
  user_id text PRIMARY KEY,
  reminders boolean NOT NULL DEFAULT true,
  marketing boolean NOT NULL DEFAULT true,
  push boolean NOT NULL DEFAULT true,
  updated_at timestamptz NOT NULL DEFAULT now()
)''',
    ],
  ),
  (
    id: '0020_appointments_client_phone_idx',
    statements: [
      // Index the manual-booking phone so the consumer list's auto-sync match
      // (FR-APPT-008) stays index-backed. Design: docs/design/appointment-auto-sync.md.
      'CREATE INDEX appointments_client_phone_idx '
          'ON appointments(client_phone) WHERE client_phone IS NOT NULL',
    ],
  ),
  (
    id: '0021_providers_slug',
    // rollback-safe: providers_slug_idx is unique over a NULLABLE column that
    // this same migration adds. An older image does not know `slug`, so every
    // row it inserts leaves it NULL, and Postgres allows any number of NULLs in
    // a unique index. Nothing it can write violates this.
    statements: [
      // Public web slug per provider (myweli.ci/<slug>). Backfill from the seed
      // data jsonb, then enforce uniqueness. Design: docs/design/web-m1-backend-glue.md.
      'ALTER TABLE providers ADD COLUMN IF NOT EXISTS slug text',
      "UPDATE providers SET slug = data->>'slug' WHERE slug IS NULL",
      'CREATE UNIQUE INDEX IF NOT EXISTS providers_slug_idx ON providers(slug)',
    ],
  ),
  (
    id: '0022_auth_social_email',
    // rollback-unsafe: users_email_lower_key. `users.email` has existed since
    // 0001 as a free-text profile field with no uniqueness — identity was the
    // phone number — so an older image can create two accounts sharing one
    // email, which this partial index now refuses.
    // rollback-safe: users_google_sub_key and users_apple_sub_key are unique
    // over columns THIS migration adds, and both are partial (WHERE ... IS NOT
    // NULL). An older image leaves them NULL and is excluded from the index.
    statements: [
      // Auth overhaul (docs/design/auth-social-email.md): identity = verified
      // email (Google/Apple/email-OTP); phone becomes an optional, initially
      // unverified contact attribute (verified later via SMS/Termii).
      'ALTER TABLE users ALTER COLUMN phone_number DROP NOT NULL',
      // Phone is contact data now, not an identity → uniqueness is no longer
      // an invariant (the dormant phone-OTP path is disabled via AUTH_METHODS).
      'ALTER TABLE users DROP CONSTRAINT IF EXISTS users_phone_number_key',
      'ALTER TABLE users ADD COLUMN IF NOT EXISTS phone_verified boolean NOT NULL DEFAULT false',
      // Existing accounts proved their number via SMS-OTP.
      'UPDATE users SET phone_verified = true WHERE phone_number IS NOT NULL',
      'ALTER TABLE users ADD COLUMN IF NOT EXISTS email_verified boolean NOT NULL DEFAULT false',
      'ALTER TABLE users ADD COLUMN IF NOT EXISTS google_sub text',
      'ALTER TABLE users ADD COLUMN IF NOT EXISTS apple_sub text',
      'ALTER TABLE users ADD COLUMN IF NOT EXISTS auth_provider text',
      'CREATE UNIQUE INDEX IF NOT EXISTS users_email_lower_key '
          'ON users (lower(email)) WHERE email IS NOT NULL',
      'CREATE UNIQUE INDEX IF NOT EXISTS users_google_sub_key '
          'ON users (google_sub) WHERE google_sub IS NOT NULL',
      'CREATE UNIQUE INDEX IF NOT EXISTS users_apple_sub_key '
          'ON users (apple_sub) WHERE apple_sub IS NOT NULL',
      'CREATE INDEX IF NOT EXISTS users_phone_number_idx '
          'ON users (phone_number) WHERE phone_number IS NOT NULL',
      '''
CREATE TABLE IF NOT EXISTS email_otp_codes (
  email        text PRIMARY KEY,
  code_hash    text NOT NULL,
  expires_at   timestamptz NOT NULL,
  attempts_left int NOT NULL,
  resends_left  int NOT NULL
)''',
    ],
  ),
  (
    id: '0023_provider_auth_social',
    // rollback-unsafe: provider_users_email_lower_key. Same shape as 0022 —
    // `provider_users.email` has been a non-unique field since 0003, so an
    // older image can register two salons under one email.
    // rollback-safe: provider_users_google_sub_key and _apple_sub_key are on
    // columns added here, partial, and NULL for anything an older image writes.
    statements: [
      // Pro auth overhaul (docs/design/pro-auth-social.md): salon identity =
      // verified email (Google/Apple/email-OTP); phone stays the REQUIRED
      // salon contact (uniqueness dropped — no longer an identity).
      'ALTER TABLE provider_users DROP CONSTRAINT IF EXISTS provider_users_phone_number_key',
      'ALTER TABLE provider_users ADD COLUMN IF NOT EXISTS email_verified boolean NOT NULL DEFAULT false',
      'ALTER TABLE provider_users ADD COLUMN IF NOT EXISTS google_sub text',
      'ALTER TABLE provider_users ADD COLUMN IF NOT EXISTS apple_sub text',
      'ALTER TABLE provider_users ADD COLUMN IF NOT EXISTS auth_provider text',
      'CREATE UNIQUE INDEX IF NOT EXISTS provider_users_email_lower_key '
          'ON provider_users (lower(email)) WHERE email IS NOT NULL',
      'CREATE UNIQUE INDEX IF NOT EXISTS provider_users_google_sub_key '
          'ON provider_users (google_sub) WHERE google_sub IS NOT NULL',
      'CREATE UNIQUE INDEX IF NOT EXISTS provider_users_apple_sub_key '
          'ON provider_users (apple_sub) WHERE apple_sub IS NOT NULL',
      'CREATE INDEX IF NOT EXISTS provider_users_phone_number_idx '
          'ON provider_users (phone_number)',
      '''
CREATE TABLE IF NOT EXISTS provider_email_otp_codes (
  email        text PRIMARY KEY,
  code_hash    text NOT NULL,
  expires_at   timestamptz NOT NULL,
  attempts_left int NOT NULL,
  resends_left  int NOT NULL
)''',
    ],
  ),
  (
    id: '0024_salon_clients',
    statements: [
      // Module `clients` C1 (docs/design/clients-c1.md): the salon client
      // base, DERIVED from bookings. One row per (salon, platform user) or
      // (salon, guest phone); tags jsonb (codebase idiom); stats stay
      // computed — only last_visit_at is denormalized (list sort).
      '''
CREATE TABLE IF NOT EXISTS salon_clients (
  id            text PRIMARY KEY,
  provider_id   text NOT NULL,
  user_id       text,
  display_name  text NOT NULL,
  phone         text,
  tags          jsonb NOT NULL DEFAULT '[]',
  last_visit_at timestamptz,
  created_at    timestamptz NOT NULL DEFAULT now(),
  updated_at    timestamptz NOT NULL DEFAULT now()
)''',
      'CREATE UNIQUE INDEX IF NOT EXISTS salon_clients_user_key '
          'ON salon_clients (provider_id, user_id) WHERE user_id IS NOT NULL',
      'CREATE UNIQUE INDEX IF NOT EXISTS salon_clients_phone_key '
          'ON salon_clients (provider_id, phone) WHERE phone IS NOT NULL',
      'CREATE INDEX IF NOT EXISTS salon_clients_list_idx '
          'ON salon_clients (provider_id, last_visit_at DESC NULLS LAST)',
      '''
CREATE TABLE IF NOT EXISTS salon_client_notes (
  id                text PRIMARY KEY,
  client_id         text NOT NULL REFERENCES salon_clients(id)
                      ON DELETE CASCADE,
  author_account_id text NOT NULL,
  body              text NOT NULL,
  created_at        timestamptz NOT NULL DEFAULT now()
)''',
      'CREATE INDEX IF NOT EXISTS salon_client_notes_client_idx '
          'ON salon_client_notes (client_id, created_at DESC)',
      // Salon-scoped audit trail (T46/T39; `access` A2 reuses it).
      '''
CREATE TABLE IF NOT EXISTS provider_audit_log (
  id               text PRIMARY KEY,
  provider_id      text NOT NULL,
  actor_account_id text NOT NULL,
  action           text NOT NULL,
  target_id        text,
  meta             jsonb NOT NULL DEFAULT '{}',
  created_at       timestamptz NOT NULL DEFAULT now()
)''',
      'CREATE INDEX IF NOT EXISTS provider_audit_log_idx '
          'ON provider_audit_log (provider_id, created_at DESC)',
      // Stats resolve a client's bookings by user_id / guest phone.
      'CREATE INDEX IF NOT EXISTS appointments_provider_user_idx '
          'ON appointments (provider_id, user_id)',
      'CREATE INDEX IF NOT EXISTS appointments_provider_client_phone_idx '
          'ON appointments (provider_id, client_phone) '
          'WHERE client_phone IS NOT NULL',
      // Backfill 1/2 — platform users who ever booked. A linked client's
      // phone is stored only when VERIFIED (T33/T49 bar).
      '''
INSERT INTO salon_clients
  (id, provider_id, user_id, display_name, phone, last_visit_at)
SELECT gen_random_uuid()::text,
       a.provider_id,
       a.user_id,
       COALESCE(u.name, 'Client'),
       CASE WHEN u.phone_verified THEN u.phone_number END,
       MAX(a.appointment_date) FILTER (WHERE a.status = 'completed')
FROM appointments a
JOIN users u ON u.id = a.user_id
WHERE a.user_id <> 'manual'
GROUP BY a.provider_id, a.user_id, u.name, u.phone_number, u.phone_verified
ON CONFLICT DO NOTHING''',
      // Backfill 2/2 — walk-in guests (manual bookings keyed by phone). A
      // guest phone equal to a user's VERIFIED phone at the same salon merges
      // into that user row (skipped here — the user row already claims it).
      '''
INSERT INTO salon_clients
  (id, provider_id, user_id, display_name, phone, last_visit_at)
SELECT gen_random_uuid()::text,
       a.provider_id,
       NULL,
       COALESCE(MAX(a.client_name) FILTER (WHERE a.client_name IS NOT NULL),
                'Client'),
       a.client_phone,
       MAX(a.appointment_date) FILTER (WHERE a.status = 'completed')
FROM appointments a
WHERE a.user_id = 'manual' AND a.client_phone IS NOT NULL
GROUP BY a.provider_id, a.client_phone
ON CONFLICT DO NOTHING''',
    ],
  ),
  (
    id: '0025_appointment_arrived',
    statements: [
      // Journal J1/J2 (docs/design/journal-j1-grid.md): the in-day
      // « Client arrivé » flag — a timestamp on confirmed bookings.
      'ALTER TABLE appointments ADD COLUMN IF NOT EXISTS '
          'arrived_at timestamptz',
    ],
  ),
  (
    id: '0026_per_artist_capacity',
    // rollback-unsafe: BOTH appointments_artist_slot_unique and
    // appointments_artist_no_overlap. Every image before this one books per
    // SALON — it has no notion of an artist's calendar — so two bookings for
    // one artist at one time were correct behaviour and are now rejected. This
    // is the migration a rollback is most likely to cross, being the most
    // recent of the five, and the failure lands on the booking path.
    statements: [
      // Capacity model (docs/design/booking-capacity-web-hub.md): a salon is
      // no longer one chair. Collisions are enforced PER ARTIST; unassigned
      // (« Sans préférence ») bookings are pool-counted app-side (§2.2).
      'ALTER TABLE appointments DROP CONSTRAINT IF EXISTS '
          'appointments_no_overlap',
      'DROP INDEX IF EXISTS appointments_slot_unique',
      'CREATE UNIQUE INDEX IF NOT EXISTS appointments_artist_slot_unique '
          'ON appointments (provider_id, artist_id, appointment_date) '
          "WHERE status IN ('pending', 'confirmed') AND artist_id IS NOT NULL",
      '''
ALTER TABLE appointments ADD CONSTRAINT appointments_artist_no_overlap
  EXCLUDE USING gist (
    provider_id WITH =,
    artist_id WITH =,
    tstzrange(appointment_date, ends_at) WITH &&
  ) WHERE (status IN ('pending', 'confirmed') AND artist_id IS NOT NULL)''',
    ],
  ),
  (
    id: '0027_provider_members',
    statements: [
      // Module `access` (docs/modules/access.md §3): who can act inside
      // which salon, as which role. One row per (salon, email); account_id
      // stays NULL while the invitation is pending (R2).
      '''
CREATE TABLE IF NOT EXISTS provider_members (
  id           text PRIMARY KEY,
  provider_id  text NOT NULL REFERENCES providers(id),
  account_id   text REFERENCES provider_users(id),
  email        text NOT NULL,
  role         text NOT NULL,
  artist_id    text,
  status       text NOT NULL,
  grants       jsonb NOT NULL DEFAULT '[]',
  denies       jsonb NOT NULL DEFAULT '[]',
  invited_by   text,
  invited_at   timestamptz NOT NULL DEFAULT now(),
  accepted_at  timestamptz,
  revoked_at   timestamptz,
  UNIQUE (provider_id, email)
)''',
      'CREATE INDEX IF NOT EXISTS provider_members_account '
          'ON provider_members (account_id, status)',
      'CREATE INDEX IF NOT EXISTS provider_members_provider '
          'ON provider_members (provider_id)',
      // Backfill: every linked account becomes its salon's owner row.
      '''
INSERT INTO provider_members
  (id, provider_id, account_id, email, role, status, invited_at, accepted_at)
SELECT 'mem_' || id, provider_id, id,
       lower(coalesce(email, phone_number)), 'owner', 'active', now(), now()
FROM provider_users WHERE provider_id IS NOT NULL
ON CONFLICT (provider_id, email) DO NOTHING''',
    ],
  ),
  (
    id: '0028_salon_subscriptions',
    statements: [
      // The pricing pivot (docs/design/team-access-r2a-offers.md): offers
      // hang on the SALON. A separate table by design — the public provider
      // payload serializes the whole `data` blob, so billing state must
      // never live there.
      '''
CREATE TABLE IF NOT EXISTS provider_subscriptions (
  provider_id     text PRIMARY KEY REFERENCES providers(id),
  tier            text NOT NULL,
  trial_ends_at   timestamptz NOT NULL,
  paid_until      timestamptz,
  unpublished_at  timestamptz,
  chosen_at       timestamptz NOT NULL DEFAULT now(),
  updated_at      timestamptz NOT NULL DEFAULT now()
)''',
      // Warning idempotency (the appointment_reminders pattern): one notice
      // per (salon, kind) per billing cycle — rows cleared on markPaid.
      '''
CREATE TABLE IF NOT EXISTS subscription_notices (
  provider_id  text NOT NULL REFERENCES providers(id),
  kind         text NOT NULL,
  sent_at      timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (provider_id, kind)
)''',
      // Grandfather (sign-off 2026-07-11): every ACTIVE salon starts a fresh
      // 3-month Pro trial (existing salons are pre-launch test data).
      '''
INSERT INTO provider_subscriptions (provider_id, tier, trial_ends_at)
SELECT id, 'pro', now() + interval '90 days'
FROM providers WHERE status = 'active'
ON CONFLICT (provider_id) DO NOTHING''',
    ],
  ),
  (
    id: '0029_member_invitations',
    statements: [
      // Module `access` R2b (docs/design/team-access-r2b-invitations.md):
      // the invitation half of provider_members — a 7-day validity window
      // and a resend budget (the email-OTP budget model).
      'ALTER TABLE provider_members ADD COLUMN IF NOT EXISTS '
          'expires_at timestamptz',
      'ALTER TABLE provider_members ADD COLUMN IF NOT EXISTS '
          'resends_left int NOT NULL DEFAULT 3',
      'CREATE INDEX IF NOT EXISTS provider_members_email '
          'ON provider_members (email, status)',
    ],
  ),
  (
    id: '0030_localities_and_salon_market',
    statements: [
      // Module `multi-pays` MP1 (docs/design/multi-pays-end-version.md §2):
      // the locality reference tree + the per-country Mobile-Money operator
      // catalog. Reference data only — seeded from the Dart seed lists
      // (seedLocalitiesIfEmpty), changed by reviewed deploys (threat T56).
      // The salon's market fields (areaId/citySlug/countryCode/timezone/
      // currency) ride the providers `data` jsonb — no providers columns.
      '''
CREATE TABLE IF NOT EXISTS countries (
  code          text PRIMARY KEY,
  name          text NOT NULL,
  currency      text NOT NULL,
  phone_prefix  text NOT NULL,
  active        boolean NOT NULL DEFAULT true
)''',
      '''
CREATE TABLE IF NOT EXISTS cities (
  id            text PRIMARY KEY,
  country_code  text NOT NULL REFERENCES countries(code),
  name          text NOT NULL,
  slug          text NOT NULL,
  timezone      text NOT NULL,
  lat           double precision,
  lng           double precision,
  active        boolean NOT NULL DEFAULT true,
  UNIQUE (country_code, slug)
)''',
      '''
CREATE TABLE IF NOT EXISTS areas (
  id          text PRIMARY KEY,
  city_id     text NOT NULL REFERENCES cities(id),
  name        text NOT NULL,
  slug        text NOT NULL,
  label_kind  text NOT NULL,
  lat         double precision,
  lng         double precision,
  active      boolean NOT NULL DEFAULT true,
  UNIQUE (city_id, slug)
)''',
      '''
CREATE TABLE IF NOT EXISTS momo_operators (
  country_code    text NOT NULL REFERENCES countries(code),
  id              text NOT NULL,
  label           text NOT NULL,
  deep_link_kind  text,
  active          boolean NOT NULL DEFAULT true,
  PRIMARY KEY (country_code, id)
)''',
    ],
  ),
  (
    id: '0031_booking_window',
    statements: [
      // A14d (§21 row 76): the bookable window becomes a per-salon setting.
      // Both columns are NOT NULL DEFAULT so every existing row is backfilled
      // with today's behaviour — 365 is the app's kBookingHorizon, 60 is the
      // literal slot_service.dart already enforced — and no salon's calendar
      // changes on the day this ships.
      'ALTER TABLE provider_availability ADD COLUMN IF NOT EXISTS '
          'booking_horizon_days int NOT NULL DEFAULT 365',
      'ALTER TABLE provider_availability ADD COLUMN IF NOT EXISTS '
          'minimum_notice_minutes int NOT NULL DEFAULT 60',
    ],
  ),
  (
    id: '0032_client_version_floors',
    statements: [
      // The minimum supported client version, per app × platform
      // (docs/design/client-version-gate.md §5).
      //
      // **In the database rather than an env var, deliberately.** An env var is
      // changed by rolling a revision — single-digit minutes at best, and
      // `deploy-backend.yml` refuses to deploy while a rollback traffic pin is
      // in place, which is exactly the incident where you would want to retire
      // a client. A row is seconds, and a pin does not touch it.
      //
      // `minimum_build`/`recommended_build` are BUILD numbers, not semver:
      // pubspec's `+N` feeds versionCode, CFBundleVersion and
      // FLUTTER_BUILD_NUMBER alike, so it is one monotonic integer with a total
      // order and no parsing traps.
      //
      // **0 means "no floor", and every row is seeded 0/0** — shipping the
      // mechanism must change nobody's behaviour on day one. Raising a floor is
      // a separate, audited, deliberate act.
      //
      // `update_url` is NULLABLE and that nullability is load-bearing: iOS has
      // no bundle-id-based store URL (it needs the numeric adamId, which App
      // Store Connect mints when the record is created, and no record exists).
      // The verdict service refuses to block a platform whose URL is NULL —
      // you cannot block users you have nowhere to send.
      'CREATE TABLE IF NOT EXISTS client_version_floors ('
          'app_id text NOT NULL, '
          'platform text NOT NULL, '
          'minimum_build int NOT NULL DEFAULT 0, '
          'recommended_build int NOT NULL DEFAULT 0, '
          'update_url text, '
          'updated_at timestamptz NOT NULL DEFAULT now(), '
          'PRIMARY KEY (app_id, platform))',
      // Android's listing key IS the applicationId, so its URL is knowable now.
      // iOS is left NULL on purpose — see above.
      "INSERT INTO client_version_floors (app_id, platform, update_url) VALUES "
          "('com.myweli.app', 'android', "
          "'https://play.google.com/store/apps/details?id=com.myweli.app'), "
          "('com.myweli.app', 'ios', NULL), "
          "('com.myweli.pro', 'android', "
          "'https://play.google.com/store/apps/details?id=com.myweli.pro'), "
          "('com.myweli.pro', 'ios', NULL) "
          "ON CONFLICT (app_id, platform) DO NOTHING",
    ],
  ),
  (
    id: '0033_email_send_budget',
    statements: [
      // The outbound-email ceiling (docs/design/backend-email-send-budget.md).
      //
      // **In Postgres, not memory, and the cautionary tale is in this repo.**
      // `LoginThrottle` holds its state in a plain Map and its own comment says
      // "move to a shared store if the API is ever horizontally scaled" — on a
      // service that has run `maxScale: 4` for weeks. Per-instance counters
      // mean N times the budget and a reset on every cold start, which for a
      // SEND budget means the bound does not exist at all.
      //
      // `bucket` is the CLASS, not the recipient. One global ceiling would be
      // worse than none: an attacker exhausts it in a minute and every
      // legitimate email for the rest of the hour is dropped — booking
      // confirmations included. That turns spam prevention into a cheaper
      // availability attack. cold and warm never share a row.
      'CREATE TABLE IF NOT EXISTS email_send_budget ('
          'bucket text NOT NULL, '
          'window_start timestamptz NOT NULL, '
          'sent int NOT NULL DEFAULT 0, '
          'PRIMARY KEY (bucket, window_start))',
      // Old windows are dead weight; nothing reads them. Cheap to prune later,
      // and an index on window_start is what makes that a range delete rather
      // than a full scan.
      'CREATE INDEX IF NOT EXISTS email_send_budget_window_idx '
          'ON email_send_budget (window_start)',
    ],
  ),
  (
    id: '0034_identity_rate_limits',
    statements: [
      // Per-identity rate limits for booking, review submission and upload
      // signing (docs/design/backend-identity-rate-limits.md).
      //
      // **A sibling of `email_send_budget`, not a generalisation of it.** That
      // table shipped to production, migrations here are forward-only, and
      // `PostgresSendBudget` queries it by literal name — so renaming it to
      // serve both would break every OTP email the moment anyone rolled the
      // revision back. Two near-identical tables is the cheaper mistake. If a
      // THIRD counter ever appears, that is the point to extract a shared
      // windowed counter, not before.
      //
      // **In Postgres, not memory**, for the reason `LoginThrottle` and
      // `TeamService._inviteCounts` demonstrate: per-instance counters on a
      // `maxScale: 4` service mean N times the budget and a reset on every cold
      // start, which is to say no bound at all.
      //
      // `bucket` holds a surface prefix plus a JWT-verified `sub` — never a
      // client-supplied string. A key built from an open set would let an
      // attacker mint a fresh bucket per request, which both evaporates the
      // limit and turns this table into the write amplifier they wanted.
      'CREATE TABLE IF NOT EXISTS identity_rate_limits ('
          'bucket text NOT NULL, '
          'window_start timestamptz NOT NULL, '
          'hits int NOT NULL DEFAULT 0, '
          'PRIMARY KEY (bucket, window_start))',
      // Old windows are dead weight; nothing reads them. Cheap to prune later,
      // and this index is what makes that a range delete rather than a full
      // scan — the same reasoning as the budget table's.
      'CREATE INDEX IF NOT EXISTS identity_rate_limits_window_idx '
          'ON identity_rate_limits (window_start)',
    ],
  ),
  (
    id: '0035_admin_login_throttle',
    statements: [
      // The admin-login failure lockout (docs/design/backend-admin-login-throttle.md).
      //
      // **A third counter, and the rule of three does NOT fire.** `0033` and
      // `0034` are windowed counters, and `0034`'s comment says a third is when
      // to extract a shared one. This is not windowed: a lockout's penalty runs
      // from the triggering failure, so it needs an absolute `locked_until` that
      // no `window_start` can express. Five failures at 10:59:50 would be
      // forgiven at 11:00:00 by a clock-aligned window. Extracting a shared
      // abstraction across these three would produce the wrong one.
      //
      // **Why this moved out of memory at all.** `LoginThrottle` kept its state
      // in a plain Map on a `maxScale: 4` service — up to 20 guesses per 15
      // minutes, reset by every cold start — and the reason recorded for leaving
      // it there was that admin login "sits behind Cloudflare Access". That
      // premise was false twice over when this was written: nothing in this
      // repo shows Access is configured, and `api.myweli.com` was DNS-only by
      // design (the managed certificate needed Google to answer the
      // challenge), so Cloudflare was not in the request path at all. Since
      // the front door (docs/design/infra-cloudflare-front-door.md) the record
      // IS proxied and Cloudflare IS in the path — but as a Worker plus a
      // 10-per-10-s edge rule, still not Access, so the argument for a shared
      // store stands unchanged.
      //
      // **`key_hash`, not the email.** The key is the caller's own input on an
      // unauthenticated endpoint, and unknown addresses are counted too —
      // deliberately, so `locked_out` never reveals which addresses are admins.
      // That makes the key set open, so a SHA-256 digest keeps every row 64
      // bytes wide regardless of what was submitted, keeps third-party addresses
      // out of the table, and makes the key safe to log. `sha256()` exists in
      // Postgres, so the break-glass unlock stays one line.
      //
      // `updated_at` deliberately has NO `DEFAULT now()`: every write passes the
      // injected Dart clock, and a default would let a forgotten parameter
      // silently substitute the server's — the kind of divergence that surfaces
      // in an expiry test six months later.
      'CREATE TABLE IF NOT EXISTS admin_login_throttle ('
          'key_hash text PRIMARY KEY, '
          'fail_count int NOT NULL DEFAULT 0, '
          'locked_until timestamptz, '
          'updated_at timestamptz NOT NULL)',
      // On `updated_at` rather than `locked_until`, because the prune must also
      // reach rows that were never locked — a stalled count of three otherwise
      // sits there forever, and a count that never decays is its own defect.
      'CREATE INDEX IF NOT EXISTS admin_login_throttle_updated_idx '
          'ON admin_login_throttle (updated_at)',
    ],
  ),
  (
    id: '0036_demo_snapshot',
    statements: [
      // The store-review demo account's reset (T69,
      // docs/design/backend-demo-review-account.md §6.2): a SINGLE row
      // holding the curated demo-salon document, restored weekly by the
      // due-gated tick (on the subscriptions cron until 2026-10-21, the
      // maintenance cron since). `CHECK (id = 1)` makes the
      // single-row-ness a database fact rather than a code convention.
      'CREATE TABLE IF NOT EXISTS demo_snapshot ('
          'id int PRIMARY KEY DEFAULT 1 CHECK (id = 1), '
          'provider_id text NOT NULL, '
          'doc jsonb NOT NULL, '
          'captured_at timestamptz NOT NULL, '
          'last_reset_at timestamptz)',
    ],
  ),
  (
    id: '0037_refresh_rotated_at',
    statements: [
      // WHEN each refresh token was rotated, on all three principals' tables
      // (docs/design/backend-refresh-rotation-atomic.md §4). The exchange
      // claims a token atomically and answers a second presentation inside a
      // 30-second grace with a sibling in the same family; past the grace it
      // is reuse and the family is revoked. The grace is measured on the
      // DATABASE clock — `rotated_at = now()` on the claim, compared against
      // `now()` on the second presentation — so no instance ever compares its
      // own clock with another's.
      //
      // Nullable, no backfill, on purpose: a row rotated before this migration
      // has `rotated_at IS NULL` and is treated as rotated long ago, i.e.
      // outside the grace — exactly today's behaviour for it. Purely additive:
      // an older image never selects the column and runs unchanged. No unique
      // index on the family either — siblings inside the grace are allowed by
      // design.
      'ALTER TABLE refresh_tokens '
          'ADD COLUMN IF NOT EXISTS rotated_at timestamptz',
      'ALTER TABLE provider_refresh_tokens '
          'ADD COLUMN IF NOT EXISTS rotated_at timestamptz',
      'ALTER TABLE admin_refresh_tokens '
          'ADD COLUMN IF NOT EXISTS rotated_at timestamptz',
    ],
  ),
  (
    id: '0038_provider_members_account_cascade',
    statements: [
      // A member row never outlives its account (module `access`, drift
      // §2.3-2) — now a fact of the schema, as it already was for
      // `provider_refresh_tokens`. 0027 declared `account_id` with NO ON
      // DELETE action, and the deletion flow only REVOKED the account's rows
      // (an UPDATE that keeps `account_id`), so every `DELETE /me/provider`
      // from a salon owner answered 500 in production (2026-10-14):
      // docs/design/backend-provider-deletion-member-fk.md.
      //
      // The name is the one 0027's inline REFERENCES produced
      // (`<table>_<column>_fkey`), read from the 23503 the same DDL raises in
      // the test database. Both statements run in this migration's single
      // transaction, so there is no instant without the key. Widening, not
      // narrowing: the rows it accepts are unchanged, and an older image's
      // revoke-then-delete now succeeds instead of failing.
      'ALTER TABLE provider_members '
          'DROP CONSTRAINT IF EXISTS provider_members_account_id_fkey',
      'ALTER TABLE provider_members '
          'ADD CONSTRAINT provider_members_account_id_fkey '
          'FOREIGN KEY (account_id) REFERENCES provider_users(id) '
          'ON DELETE CASCADE',
    ],
  ),
  (
    id: '0039_notification_prefs_email_alerts',
    statements: [
      // A salon member's alerts by e-mail when no push of the app reached
      // them — on by default, like every other preference (owner Q2):
      // docs/design/salon-email-alerts.md §5. Additive: an older image never
      // selects it, and its upserts take the default.
      'ALTER TABLE notification_preferences '
          'ADD COLUMN IF NOT EXISTS email_alerts boolean NOT NULL DEFAULT true',
    ],
  ),
  (
    id: '0040_idempotency_keys',
    statements: [
      // The kept answers of the four creating POSTs, replayed for the same
      // `Idempotency-Key` instead of a second booking, note or invitation
      // (docs/design/write-idempotency.md §3).
      //
      // `account_id` is the session's `sub` — a consumer OR a salon account,
      // two tables, so no foreign key: the erasure services delete the rows
      // themselves. `status` NULL = the write is still running; `body` is the
      // answer as sent, kept 24 h and pruned daily by the subscriptions cron.
      // Additive: an older image never reads it.
      'CREATE TABLE IF NOT EXISTS idempotency_keys ('
          'account_id text NOT NULL, '
          'route text NOT NULL, '
          'key text NOT NULL, '
          'fingerprint text NOT NULL, '
          'status int, '
          'body text, '
          'created_at timestamptz NOT NULL, '
          'PRIMARY KEY (account_id, route, key))',
      // What makes the daily prune a range delete rather than a full scan.
      'CREATE INDEX IF NOT EXISTS idempotency_keys_created_idx '
          'ON idempotency_keys (created_at)',
    ],
  ),
  (
    id: '0041_review_reports_reporter_kind',
    statements: [
      // A salon reports reviews of its own salon (B6.6, App Store 1.2):
      // `reporter_kind` says who — `user` (every row so far, the default) or
      // `salon`, whose `reporter_user_id` is then the salon's id. The UNIQUE
      // (review_id, reporter_user_id) stays as it is: user and salon ids
      // never collide (`user_…` / `provider_…`), so it already means one
      // report per review and reporter — and an older image's
      // `ON CONFLICT (review_id, reporter_user_id)` keeps its index.
      // Additive: an older image never reads it, its inserts take the
      // default. docs/design/backend-integrity-batch6.md §2.6, §5.
      'ALTER TABLE review_reports '
          "ADD COLUMN IF NOT EXISTS reporter_kind text NOT NULL DEFAULT 'user'",
    ],
  ),
  (
    id: '0042_apple_tokens',
    statements: [
      // Sign in with Apple's refresh tokens (B6.7, App Store 5.1.1(v)): kept
      // at sign-in, revoked when the account is deleted, so MyWeli leaves the
      // person's « Apps using Apple ID ». One per (kind, account, client) —
      // the app's bundle id and the web's Services ID each get theirs.
      // `account_kind` says which identity table the id is in (`users` or
      // `provider_users`, separate id spaces) — hence no foreign key: the two
      // deletion paths erase these rows explicitly. A token alone is useless
      // without the `.p8` key that signs the client secret.
      // docs/design/backend-integrity-batch6.md §13.
      'CREATE TABLE IF NOT EXISTS apple_tokens ('
          'account_kind text NOT NULL '
          "CHECK (account_kind IN ('user', 'provider')), "
          'account_id text NOT NULL, '
          'client_id text NOT NULL, '
          'refresh_token text NOT NULL, '
          'created_at timestamptz NOT NULL DEFAULT now(), '
          'PRIMARY KEY (account_kind, account_id, client_id))',
    ],
  ),
  (
    id: '0043_drop_provider_otp_codes',
    // rollback-unsafe: provider_otp_codes is gone. The Pro phone codes have
    // been unread and unwritten since B8.5 (#685, image eca4db6, revision
    // myweli-api-00046-bzg), and a rollback ONE step — to that revision — is
    // safe: it never names the table. Two steps back, to 00045-8hs (batch 6)
    // or older, every Pro account deletion would fail on its
    // `DELETE FROM provider_otp_codes` and answer 500. The contract step of
    // LAUNCH §1.4, once no deployed image reads it.
    // docs/design/hygiene-batch9.md §2.11 (B9.12).
    statements: ['DROP TABLE IF EXISTS provider_otp_codes'],
  ),
  (
    id: '0044_salon_validations',
    statements: [
      // B0.18 (decision 120): a salon goes public only once MyWeli validates
      // it. `providers.status` stays `draft` until then, and the validation
      // sits BESIDE it — a new status value would fail open wherever the
      // hide-set is spelled out, and an older image would publish every
      // waiting salon. Never in `providers.data`: that blob is the public
      // payload. docs/design/salon-go-live-approval.md §2.
      //
      // The current state, one row per salon. `went_live_at` is set once, by
      // the single winner that took the salon public (§3.2 step 4).
      '''
CREATE TABLE IF NOT EXISTS salon_validations (
  provider_id   text PRIMARY KEY REFERENCES providers(id) ON DELETE CASCADE,
  state         text NOT NULL
                CHECK (state IN ('pending', 'approved', 'refused')),
  submitted_at  timestamptz,
  decided_at    timestamptz,
  decided_by    text,
  refusal_code  text,
  refusal_note  text,
  went_live_at  timestamptz
)''',
      // The admin queue: pending, oldest request first.
      'CREATE INDEX IF NOT EXISTS salon_validations_queue_idx '
          'ON salon_validations (state, submitted_at)',
      // The history the admin detail shows. `occurred_at` and `by_admin` are
      // the design's « at » and « by », spelled so that neither is an SQL key
      // word. The id is the insertion order, the tie-break on equal times.
      '''
CREATE TABLE IF NOT EXISTS salon_validation_events (
  id            bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  provider_id   text NOT NULL REFERENCES providers(id) ON DELETE CASCADE,
  kind          text NOT NULL
                CHECK (kind IN ('submitted', 'approved', 'refused')),
  occurred_at   timestamptz NOT NULL,
  by_admin      text,
  refusal_code  text,
  refusal_note  text
)''',
      'CREATE INDEX IF NOT EXISTS salon_validation_events_provider_idx '
          'ON salon_validation_events (provider_id, occurred_at)',
      // The status a suspension interrupted (§3.4), so lifting it can go back
      // to `active` only for a salon that was live. NULL on every salon
      // suspended before this migration: unknown, which lifts to `draft`.
      'ALTER TABLE providers ADD COLUMN IF NOT EXISTS suspended_from text',
      // Already public, or unpublished only for non-payment: validated and
      // live, with no notification, no rebuild, trials untouched (§3.7).
      kSalonValidationBackfill,
    ],
  ),
  (
    id: '0045_salon_place_notices',
    statements: [
      // B0.18, decision 133 (T82): the place-change e-mails to the admin are
      // capped — at once only when none went for the salon in the last hour,
      // the changes after it summed up in one e-mail once the hour has
      // passed. One row per salon: the last e-mail's time, the place it
      // reported (the four values the e-mail shows, phone included — so
      // account erasure deletes the row), and the saves not yet e-mailed.
      // Additive: an older image never reads it.
      // docs/design/salon-go-live-approval.md §5.1.
      '''
CREATE TABLE IF NOT EXISTS salon_place_notices (
  provider_id    text PRIMARY KEY REFERENCES providers(id) ON DELETE CASCADE,
  last_sent_at   timestamptz,
  reported       jsonb,
  pending_count  int NOT NULL DEFAULT 0,
  pending_since  timestamptz,
  pending_fields jsonb NOT NULL DEFAULT '[]'::jsonb
)''',
      // The reminders cron's « due » read: only rows with saves pending.
      'CREATE INDEX IF NOT EXISTS salon_place_notices_pending_idx '
          'ON salon_place_notices (pending_since) WHERE pending_count > 0',
    ],
  ),
  (
    id: '0046_salon_purge',
    statements: [
      // B0.24, decisions 153–158: a deleted owner's salon is purged 90 days
      // after its clock starts (docs/design/deleted-owner-salon-purge.md §6.2).
      // One row per salon with no owner. No foreign key: the row outlives the
      // salon until its files are gone. `clock_started_at` stays NULL while
      // the job only rehearses, so no date is ever promised before real
      // purges are on. No owner id is kept (§4.2). Additive: an older image
      // never reads it.
      '''
CREATE TABLE IF NOT EXISTS salon_purge_queue (
  provider_id      text PRIMARY KEY,
  owner_erased_at  timestamptz NOT NULL,
  clock_started_at timestamptz,
  reminder_sent_at timestamptz,
  rows_purged_at   timestamptz,
  pending_objects  jsonb NOT NULL DEFAULT '[]'::jsonb
)''',
      // The purge REVOKES the members' rows and then deletes the salon
      // (§4.2): deleting them would leave a member with no membership, and
      // GET /me/provider would auto-create an empty salon for them. A revoked
      // row keeps its `provider_id`, which this key would refuse (23503).
      // The name is the one 0027's inline REFERENCES produced, read from a
      // real schema (`pg_constraint`, 2026-11-21). Widening, not narrowing:
      // an older image never deletes a salon.
      'ALTER TABLE provider_members '
          'DROP CONSTRAINT IF EXISTS provider_members_provider_id_fkey',
      // Decision 157: the Clients search text is erased after 90 days in
      // every salon; the daily scrub reads by date, not by salon. The
      // writer stores `meta` as an object (PostgresProviderAuditRepository),
      // which `?` needs — pinned by postgres_salon_purge_test.dart.
      'CREATE INDEX IF NOT EXISTS provider_audit_log_query_scrub_idx '
          "ON provider_audit_log (created_at) WHERE action = 'clients.list' "
          "AND meta ? 'query'",
    ],
  ),
  (
    id: '0047_appointment_currency',
    statements: [
      // B14.1, decisions 187–193 (docs/design/appointment-currency-stamp.md
      // §3.2): the booking's currency, stamped by the booking service since
      // multi-pays MP1 and never stored until now. Nullable on purpose: an
      // older image's INSERT does not name it and writes NULL, which every
      // reader already handles (`currency ?? providerCurrency`). The NOT NULL
      // is B14.2, once no rollback target is older than this. Its own
      // migration, so the table lock is released before the backfill below.
      'ALTER TABLE appointments ADD COLUMN IF NOT EXISTS currency text',
    ],
  ),
  (
    id: '0048_appointment_currency_backfill',
    statements: [
      // Fills only the empty rows, from each booking's salon (§3.3).
      kAppointmentCurrencyBackfill,
    ],
  ),
  (
    id: '0049_appointment_currency_not_null',
    // rollback-unsafe: an image older than 0047 omits `currency` from its
    // INSERT, and with this constraint every booking it writes fails (23502).
    // Roll back no further than the first image that writes the column:
    // myweli-api-00055-jv2, image d80b430 (B14.1). docs/design/
    // appointment-currency-stamp.md §3.7.
    statements: [
      // B14.2, decision 187: the backfill again first, for any row an older
      // image wrote during a deploy or a rollback window, then the database
      // refuses a booking with no stamp — the defect B14.1 fixed, made loud.
      kAppointmentCurrencyBackfill,
      'ALTER TABLE appointments ALTER COLUMN currency SET NOT NULL',
    ],
  ),
  (
    id: '0050_provider_category_from_document',
    statements: [
      // B16.1, decision 225 (docs/design/provider-category-column.md §5.2):
      // the salons whose category column an older image left behind, set from
      // their document. Data only, no DDL: an older image reads and writes the
      // same columns as before.
      kProviderCategoryFromDocument,
    ],
  ),
  (
    id: '0051_unaccent',
    statements: [
      // A4-api, decision 228 (docs/design/consumer-search.md §3): a search
      // ignores accents through `lower(unaccent(…))`. Additive: an image from
      // before this never calls it, so rolling back past it is safe, and the
      // extension left behind is unused. `unaccent` is a trusted extension
      // (PostgreSQL 13+), created the way 0009 creates btree_gist.
      'CREATE EXTENSION IF NOT EXISTS unaccent',
    ],
  ),
  (
    id: '0052_appointment_revenue_facts',
    statements: [
      // R1, decisions 241–243 (docs/design/pro-revenue-analytics.md §8.1):
      // what a booking keeps so the salon's revenue can be split by
      // prestation, collaborateur and channel after the catalogue, the roster
      // or a price changes. Nullable, no backfill: NULL is « made before R1 »,
      // and the revenue read estimates those rows (§3.4) rather than
      // rewriting them.
      //
      // Rollback: an older image selects `*` and picks named keys, so it
      // ignores the columns; its INSERT names none of them and leaves NULL,
      // which both CHECKs accept. One known drift, accepted: an older image
      // that moves a booking to another collaborateur writes `artist_id` and
      // leaves `artist_name_kept` naming the previous one.
      //
      // The lines: one per `service_ids` entry, in its order. The CHECK keeps
      // them an array — `service_ids` is stored as a JSON string (§19), and
      // the revenue read cannot sum a string.
      'ALTER TABLE appointments ADD COLUMN IF NOT EXISTS service_lines jsonb '
          "CHECK (jsonb_typeof(service_lines) = 'array')",
      // The collaborateur's name when the booking was made or moved to them.
      'ALTER TABLE appointments ADD COLUMN IF NOT EXISTS artist_name_kept text',
      // Where it was made: the app, the website (the BFF's header), the salon.
      'ALTER TABLE appointments ADD COLUMN IF NOT EXISTS channel text '
          "CHECK (channel IN ('app', 'web', 'salon'))",
    ],
  ),
  (
    id: '0053_outbound_messages_unsent',
    statements: [
      // B2, decision 291 (docs/design/consumer-privacy-truth.md §3.1): the
      // message log keeps no message that was never sent. With messaging
      // switched off (`MESSAGING_PROVIDER=disabled`, G1) every booking event
      // wrote a `failed` row — the client's number and the full text — and
      // nothing ever deleted one. The service writes none since this change;
      // these are the rows written before it. In production every `failed` row
      // comes from the switched-off provider (INFERRED: `MESSAGING_PROVIDER` is
      // `disabled` in the production manifest since G1). The table keeps no
      // error word, so a status cannot tell a real provider's failure from a
      // refusal: the read-only count made before this merges (spec §8 step 3)
      // reads the rows by status AND by `created_at`, and any row from before
      // G1 is older than the 90-day prune anyway.
      //
      // Data only, no DDL: an older image runs on the same schema, so this is
      // not rollback-unsafe in the reversibility test's sense. The rollback
      // risk is the OLDER CODE writing `failed` rows again; this does not run
      // twice (spec §8 step 4).
      "DELETE FROM outbound_messages WHERE status = 'failed'",
    ],
  ),
  (
    id: '0054_refresh_family_started_at',
    statements: [
      // F3 (docs/design/backend-session-end.md §3.1): a session's absolute
      // limit is measured from its FIRST token, so every row carries when its
      // family started; a child copies its parent's value in the exchange.
      //
      // **Nullable, no default, no backfill — on purpose.** A nullable column
      // with no default is a catalogue change: the table is not rewritten and
      // no long lock is held while the previous revision serves. Reads use
      // `COALESCE(family_started_at, created_at)`, so a session that exists
      // at the deploy starts its absolute clock at its current token
      // (generous, and stated). Purely additive: an older image never selects
      // the column, and the rows it writes carry NULL, which reads as
      // `created_at` — a rollback is safe.
      'ALTER TABLE refresh_tokens '
          'ADD COLUMN IF NOT EXISTS family_started_at timestamptz',
      'ALTER TABLE provider_refresh_tokens '
          'ADD COLUMN IF NOT EXISTS family_started_at timestamptz',
      'ALTER TABLE admin_refresh_tokens '
          'ADD COLUMN IF NOT EXISTS family_started_at timestamptz',
    ],
  ),
  (
    id: '0055_notices_true_sentences',
    // Decision 421: the lines of « Actu » already stored lose three texts the
    // server no longer writes. Data only, no DDL. The statements, and why
    // they are a list of their own, are at [_noticesTrueSentences].
    statements: _noticesTrueSentences,
  ),
  (
    id: '0056_users_phone_proven_unique',
    // Decision 431 (docs/design/phone-number-one-account.md §3.3): a PROVEN
    // phone number belongs to one client account, held by the database. A
    // typed number is outside the index: it may be on several accounts
    // (decision 430), which 0022 chose when it dropped
    // `users_phone_number_key`. `provider_users` is not touched (decision 433).
    //
    // rollback-safe: users_phone_proven_key is unique over the PROVEN numbers
    // only, and an older image writes `phone_verified = true` in two places.
    // (1) Its phone sign-in, which marked proven an account that had only
    // typed the number (T92): the route is closed, `AUTH_METHODS` leaves
    // `phone` out and `test/infra/service_files_test.dart` holds it out.
    // (2) Its profile save, which wrote the flag back from an earlier read:
    // with the route closed it can only restore a pair the same row already
    // held. So while phone sign-in is closed nothing an older image writes is
    // refused. THE CONDITION: with phone sign-in switched on, do not roll
    // back to an image from before this one.
    //
    // It refuses to be created over two accounts proven on one number, and
    // that failure stops the boot (each migration is one transaction). The
    // counts-only read of the spec's §9.2 comes before the deploy for that
    // reason. No column, no backfill, no row changed.
    //
    // **Never dropped by hand.** A migration already recorded does not run
    // again, so a dropped index would not come back, and the sign-in's
    // run-again on a duplicate (`verifyOtp`) depends on it.
    statements: [
      'CREATE UNIQUE INDEX IF NOT EXISTS users_phone_proven_key '
          'ON users (phone_number) '
          'WHERE phone_verified AND phone_number IS NOT NULL',
    ],
  ),
  (
    id: '0057_notices_true_sentences_again',
    // Decision 421, the second run that 0055 was written to need
    // (docs/design/booking-notices-true-sentences.md §13.4): 0055 ran while
    // the revision before it still served, and any notice that revision
    // stored afterwards kept the old words. Nothing to do with 0056: it is
    // here because 0056 is the next migration to have been added, which is
    // the moment `test/db/notices_true_sentences_again_test.dart` asks for
    // it. The same list, not a copy; data only, no DDL; it changes nothing
    // where no such notice was written.
    statements: _noticesTrueSentences,
  ),
];

/// What migration 0055 runs: the notices already stored lose three texts that
/// said something about a deposit MyWeli does not know or does not do
/// (decision 421, docs/design/booking-notices-true-sentences.md §5). The code
/// writes none of them since that change; these are the lines of « Actu »
/// written before it, which nothing ever deletes while the account lives.
///
/// **Clients' notices only, and only these three texts.** Each statement
/// names the kind the notifier stored and the fixed words around the salon's
/// name, so a salon's own notice, a note an admin typed and any other text
/// are not matched. `read`, `created_at` and `route` are not written. The
/// SMS log (`outbound_messages`) is left alone: it records what was sent.
///
/// **Data only, no DDL:** an older image runs on the same schema, so this is
/// not rollback-unsafe in the reversibility test's sense. That test reads the
/// list above and not this one, so nothing but an `UPDATE` of these words may
/// live here (`test/db/notices_true_sentences_again_test.dart` holds it to
/// that). What is removed is not kept, so nothing puts it back — which is
/// the point.
///
/// **A list of its own, because it has to run twice.** A migration runs when
/// the new revision boots, while the previous one still serves. A salon that
/// accepts or refuses in those seconds is answered by the OLD code, which
/// stores the old words after these statements have passed; a rollback does
/// the same for as long as it lasts. Every statement changes nothing on a
/// second run, so the next migration to be added, whatever it is for, is
/// followed by `NNNN_notices_true_sentences_again` with this same list. The
/// test named above fails until it is.
const List<String> _noticesTrueSentences = [
  // 1. A refusal promised a refund. The first sentence stays.
  'UPDATE notifications '
      'SET body = left(body, '
      "length(body) - length(' Votre acompte sera remboursé.')) "
      "WHERE type = 'cancellation' "
      "AND body LIKE '% ne peut pas honorer le créneau du % "
      "Votre acompte sera remboursé.'",
  // 2. A confirmation said a deposit was received — « 0 FCFA » at a salon
  // that asks for none. The amount holds no full stop (whole units and a
  // unit), so the sentence ends at the first one.
  'UPDATE notifications '
      "SET body = regexp_replace(body, ' Acompte reçu : [^.]*[.]', '') "
      "WHERE type = 'bookingConfirmed' "
      "AND body LIKE 'Votre réservation chez % est confirmée. "
      "Acompte reçu : %'",
  // 3. A proof attached was announced as a deposit received. In the past
  // tense and without a promise: that booking may since have been
  // confirmed, refused or held. The salon's own notice has another title.
  'UPDATE notifications '
      "SET title = 'Justificatif envoyé', "
      "body = 'Votre justificatif d’acompte a été transmis au salon.' "
      "WHERE type = 'depositReceived' AND title = 'Acompte reçu' "
      "AND body LIKE 'Acompte de % bien reçu pour votre rendez-vous "
      "chez %'",
];

/// Gives every booking with no stored currency its salon's currency, else
/// XOF — the booking service's own rule (`provider['currency'] ?? 'XOF'`).
/// Docs: docs/design/appointment-currency-stamp.md §3.2–§3.3.
///
/// **The salon's currency at the time this runs, not at the time it was
/// booked:** nothing recorded the latter. It is exact for every booking while
/// only XOF has existed (one country in the locality tree).
///
/// **`providers.data` is a JSON string in production**, not an object (8 of
/// 8 rows on 2026-11-20), so `data->>'currency'` is NULL there and a backfill
/// written that way would stamp XOF everywhere and look right. Both forms are
/// decoded. Nested `CASE`s because `CASE` is the construct whose evaluation
/// order Postgres guarantees: the cast only ever sees text
/// `pg_input_is_valid` accepted (Postgres 16, as CI and Cloud SQL), so one
/// salon document that is not valid JSON falls to XOF instead of failing the
/// migration — and with it every deploy.
///
/// Only `NULL` rows: it never overwrites a stamp, and running it twice
/// changes nothing. Run by migration 0048, and again by 0049 (B14.2) right
/// before the column becomes NOT NULL, for rows an older image wrote during a
/// deploy or a rollback window.
const String kAppointmentCurrencyBackfill = '''
UPDATE appointments a
   SET currency = COALESCE(
         (SELECT CASE jsonb_typeof(p.data)
                   WHEN 'string' THEN
                     CASE WHEN pg_input_is_valid(p.data #>> '{}', 'jsonb')
                          THEN (p.data #>> '{}')::jsonb ->> 'currency' END
                   ELSE p.data ->> 'currency'
                 END
            FROM providers p
           WHERE p.id = a.provider_id),
         'XOF')
 WHERE a.currency IS NULL''';

/// Sets each salon's `category` column from its document where they differ:
/// the document is what the salon chose and what its page shows, and the
/// column is what discovery's category filter reads. Until B16.1,
/// `updateProfile` never wrote the column, so a salon that changed its
/// category kept the old one there (one salon of nine in production, read
/// 2026-11-24). Docs: docs/design/provider-category-column.md §5.2.
///
/// **Both forms of `providers.data` are decoded**, as
/// [kAppointmentCurrencyBackfill] does: a runtime-written document is a JSON
/// string inside `jsonb`, so `data->>'category'` alone reads NULL. Nested
/// `CASE`s, so the cast only sees text `pg_input_is_valid` accepted: one
/// unreadable document is skipped instead of failing the migration, and with
/// it every deploy.
///
/// **Only a category that is JSON text is copied.** A document with no
/// category, a JSON null, a number or a boolean leaves the column as it is:
/// a doubtful row never loses its listing. It never writes NULL.
///
/// Only rows that differ change, and running it twice changes nothing. Run
/// by migration 0050; after a rollback and roll-forward, run it by hand
/// (DEPLOYMENT.md, Phase C's rollback notes).
const String kProviderCategoryFromDocument = '''
UPDATE providers p
   SET category = d.doc ->> 'category'
  FROM (SELECT id,
               CASE jsonb_typeof(data)
                 WHEN 'string' THEN
                   CASE WHEN pg_input_is_valid(data #>> '{}', 'jsonb')
                        THEN (data #>> '{}')::jsonb END
                 ELSE data
               END AS doc
          FROM providers) d
 WHERE p.id = d.id
   AND jsonb_typeof(d.doc -> 'category') = 'string'
   AND p.category IS DISTINCT FROM (d.doc ->> 'category')''';

/// The salons that count as validated and live without asking (§3.7):
/// every `active` salon, and every `draft` whose offer row says it was
/// unpublished for non-payment (it was live). Suspended salons get no row —
/// lifting their suspension takes them to `draft` (§3.4).
///
/// `submitted_at` stays null (no request was ever made) and so does
/// `decided_by` (no admin decided): only the time is recorded. Insert-only
/// (`ON CONFLICT DO NOTHING`), so it never overwrites a decision and running
/// it again changes nothing. Shared by migration 0044 and the dev-only boot
/// step [backfillSalonValidationsForDev], so the two cannot drift.
const String kSalonValidationBackfill = '''
INSERT INTO salon_validations (provider_id, state, decided_at, went_live_at)
SELECT p.id, 'approved', now(), now()
FROM providers p
LEFT JOIN provider_subscriptions s ON s.provider_id = p.id
WHERE p.status = 'active'
   OR (p.status = 'draft' AND s.unpublished_at IS NOT NULL)
ON CONFLICT (provider_id) DO NOTHING''';

/// §9.3's roll-forward, step 1 — run BY HAND after a rollback: the `active`
/// salons with no validated-and-live row, i.e. every salon an older image
/// (which publishes directly) may have taken public while it served.
/// Read-only. Each line says what the admin does with it: no row or a
/// refusal → [kSalonValidationRollForward] puts it in the queue; `pending` →
/// it is in the queue already; `approved` never live → « Validation à
/// terminer », which hands the salon back to `draft` before taking it live.
const String kSalonValidationRollForwardList = '''
SELECT p.id, p.name, v.state, v.went_live_at
FROM providers p
LEFT JOIN salon_validations v ON v.provider_id = p.id
WHERE p.status = 'active'
  AND (v.provider_id IS NULL OR v.state <> 'approved' OR v.went_live_at IS NULL)
ORDER BY p.id''';

/// §9.3's roll-forward, step 2 — run BY HAND, never a boot step (deciding is
/// the admin's): every salon an older image left public without a
/// validation joins the admin's queue, to be validated or refused like any
/// request. Refusing hides it (`salon.refused`); validating hands it back to
/// `draft`, then takes it live. Without this, a salon with no row had no way
/// in: the queue reads only validation rows, approve and refuse are
/// compare-and-sets on one, and the owner's publish answers an `active`
/// salon « already live ».
///
/// Two kinds, both `active`:
/// - **no validation row** (published by the older image without ever
///   asking under this one): a `pending` row;
/// - **a refusal** (refused, then published by the older image anyway): back
///   to `pending`, the refusal cleared from the state row — the history
///   keeps it.
///
/// Each gets a `submitted` event at the roll-forward's time: the older
/// image's publish was the owner asking to go live. A `pending` salon is in
/// the queue already, and an `approved` one is left as it is. Idempotent: a
/// second run finds nothing.
const String kSalonValidationRollForward = '''
WITH requeued AS (
  INSERT INTO salon_validations (provider_id, state, submitted_at)
  SELECT p.id, 'pending', now()
  FROM providers p
  LEFT JOIN salon_validations v ON v.provider_id = p.id
  WHERE p.status = 'active'
    AND (v.provider_id IS NULL OR v.state = 'refused')
  ON CONFLICT (provider_id) DO UPDATE SET
    state = 'pending', submitted_at = EXCLUDED.submitted_at,
    decided_at = NULL, decided_by = NULL,
    refusal_code = NULL, refusal_note = NULL
  WHERE salon_validations.state = 'refused'
  RETURNING provider_id
)
INSERT INTO salon_validation_events (provider_id, kind, occurred_at)
SELECT provider_id, 'submitted', now() FROM requeued''';

/// How long a schema-setup statement may **wait for a lock** before giving up.
///
/// Deliberately an order of magnitude below [kSchemaStatementTimeout]: a
/// `lock_timeout` at or above the statement timeout can never be the reported
/// cause, because the statement timeout fires first. Keeping them far apart is
/// what makes *blocked* and *slow* distinguishable in a deploy log.
const Duration kSchemaLockTimeout = Duration(seconds: 3);

/// How long a schema-setup statement may **run** before giving up.
///
/// A migration that legitimately needs longer raises its own ceiling as its
/// first statement — see [applySchemaTimeouts].
///
/// **Measured 2026-08-16** (docs/design/backend-migration-volume.md), and kept
/// at 60s *because* of what the measurement found rather than in spite of it.
/// On `db-f1-micro` an `EXCLUDE USING gist` build over `appointments` — a shape
/// this file uses twice — takes 14.3s at 100k rows and **264s at 150k**: a
/// cliff, caused by shared-core CPU throttling (not `maintenance_work_mem`,
/// which was tested and made no difference).
///
/// Raising this would not help. Migrations run before the port binds, so the
/// real ceiling is the **300s `startupProbe`** budget in both service files;
/// past ~200k rows that statement exceeds it too, and a larger timeout only
/// converts "aborted in a minute" into "revision never became ready after
/// five". An index-building migration on a large table needs the escape hatch
/// AND a check against 300s — or it should not run at boot at all.
const Duration kSchemaStatementTimeout = Duration(seconds: 60);

/// Bounds one schema-setup transaction. Call it **first** inside every `runTx`
/// on this path (docs/design/backend-migration-timeouts.md).
///
/// **The hazard.** Migrations run at boot, before the port binds, while the
/// PREVIOUS Cloud Run revision is still serving traffic — so the database has
/// concurrent readers throughout. An `ALTER TABLE` needs `ACCESS EXCLUSIVE`,
/// and if anything holds a conflicting lock the `ALTER` waits; worse, a
/// *pending* `ACCESS EXCLUSIVE` request queues every subsequent reader behind
/// it, because new `ACCESS SHARE` requests do not jump the lock queue. One
/// blocked migration then freezes a table that was serving fine a second
/// earlier. Failing fast instead means the revision never becomes ready and the
/// old one keeps serving — a deploy that rolls itself back.
///
/// **`SET LOCAL`, never `SET`.** This pool also serves requests. A plain `SET`
/// would ride the pooled connection into application queries and give every
/// later request on it a 60s statement timeout. Measured: `SET LOCAL` applies
/// inside the transaction and reads back as `0` on six subsequent pooled
/// queries.
///
/// **Not applied to [withSchemaLock].** Both timeouts DO abort a waiting
/// `pg_advisory_lock()` — measured, not assumed — and that lock is contended by
/// design: when instances cold-start together exactly one wins and the others
/// are SUPPOSED to wait. A timeout there would not bound a pathology, it would
/// put a deadline on normal contention and kill every instance that loses the
/// race once migrations outlast it.
///
/// **The escape hatch.** These are applied first and the migration's own
/// statements run after, in the same transaction, so a migration that needs
/// longer simply says so:
///
///     statements: ["SET LOCAL statement_timeout = '10min'", 'UPDATE …'],
Future<void> applySchemaTimeouts(TxSession tx) async {
  await tx.execute(
    "SET LOCAL lock_timeout = '${kSchemaLockTimeout.inMilliseconds}ms'",
  );
  await tx.execute(
    "SET LOCAL statement_timeout = "
    "'${kSchemaStatementTimeout.inMilliseconds}ms'",
  );
}

/// Applies any not-yet-applied migrations. Idempotent.
Future<void> runMigrations(Pool<void> pool) async {
  await pool.execute(
    'CREATE TABLE IF NOT EXISTS schema_migrations '
    '(id text PRIMARY KEY, applied_at timestamptz NOT NULL DEFAULT now())',
  );
  for (final migration in _migrations) {
    final applied = await pool.execute(
      Sql.named('SELECT 1 FROM schema_migrations WHERE id = @id'),
      parameters: {'id': migration.id},
    );
    if (applied.isNotEmpty) continue;
    await pool.runTx((tx) async {
      // First, so a migration's own statements can raise the ceiling.
      await applySchemaTimeouts(tx);
      for (final statement in migration.statements) {
        await tx.execute(statement);
      }
      await tx.execute(
        Sql.named('INSERT INTO schema_migrations (id) VALUES (@id)'),
        parameters: {'id': migration.id},
      );
    });
  }
}

/// Seeds the `providers` table from [seedProviders] when it is empty, so the
/// read slice has data (mirrors the in-memory seed).
/// Cluster-wide key for the schema-setup critical section — `MYWELI` in hex.
///
/// Any int64 works so long as **every process agrees on it**: `pg_advisory_lock`
/// namespaces nothing, so a changed value silently disables the mutual
/// exclusion rather than failing. Hence a named constant, never a literal at
/// the call site.
const int kSchemaSetupLockKey = 0x4D5957454C49;

/// Run [body] while holding the schema-setup advisory lock, so exactly one
/// process migrates and seeds at a time (G1).
///
/// **Why this is needed now and was not before.** Render ran a single
/// always-on instance, so `initializeDatabase()` was a sequence with no
/// competitor. Cloud Run starts cold instances in parallel, and every step it
/// guards is either a migration or a **check-then-act** seed
/// (`SELECT count(*)` → `if > 0 return` → `INSERT`). Two instances both read
/// zero and both insert. They then fail *differently*:
///
///   · [seedProvidersIfEmpty] inserts FIXED ids, so the loser hits a
///     primary-key conflict and crash-loops on boot — an outage, but loud;
///   · [backfillCatalogueIfNeeded] generates FRESH ids, so nothing collides and
///     it silently **doubles every salon's service list** — the kind of defect
///     nobody reports as a bug, they just stop trusting the app.
///
/// The lock is held on a dedicated session for the whole block. Sibling pool
/// connections are separate sessions that never request this key, so there is
/// no self-deadlock. If the process dies the session dies with it and Postgres
/// releases the lock, so a crash cannot wedge every future boot — which is why
/// this is an advisory lock and not a row in a table.
Future<void> withSchemaLock(Pool<void> pool, Future<void> Function() body) {
  return pool.withConnection((lockHolder) async {
    await lockHolder.execute(
      Sql.named('SELECT pg_advisory_lock(@k)'),
      parameters: {'k': kSchemaSetupLockKey},
    );
    try {
      await body();
    } finally {
      await lockHolder.execute(
        Sql.named('SELECT pg_advisory_unlock(@k)'),
        parameters: {'k': kSchemaSetupLockKey},
      );
    }
  });
}

/// Inserts the fictional demo salons when `providers` is empty.
///
/// **Dev only, and it enforces that itself.** The caller in `dependencies.dart`
/// already gates on `ENV == dev`; this second check exists because the first one
/// is a single line in a composition root that a refactor can drop without any
/// test noticing — and the consequence of dropping it is fabricated salons, with
/// invented ratings and review counts, in a live marketplace.
///
/// [env] is passed rather than read from `Platform.environment` so this stays
/// testable in-process, matching `boot_config.dart`'s reason for existing.
Future<void> seedProvidersIfEmpty(Pool<void> pool, {required Env env}) async {
  if (env != Env.dev) {
    throw StateError(
      'seedProvidersIfEmpty is dev-only and was called with ENV=${env.name}. '
      'These rows are fictional salons with invented ratings — seeding them '
      'outside dev puts fabricated listings in front of real users. Staging '
      'seeds deliberately, with namespaced ids '
      '(docs/design/infra-staging.md §2.1).',
    );
  }
  final count = await pool.execute('SELECT count(*) AS n FROM providers');
  if ((count.first.toColumnMap()['n'] as int) > 0) return;
  for (final p in seedProviders) {
    await pool.execute(
      Sql.named(
        'INSERT INTO providers '
        '(id, slug, category, commune, rating, name, description, address, data) '
        'VALUES (@id, @slug, @category, @commune, @rating, @name, @description, '
        '@address, @data:jsonb)',
      ),
      parameters: {
        'id': p['id'],
        'slug': p['slug'],
        'category': p['category'],
        'commune': p['commune'],
        'rating': p['rating'],
        'name': p['name'],
        'description': p['description'],
        'address': p['address'],
        'data': jsonEncode(p),
      },
    );
  }
}

/// Marks the dev seed's public salons validated and live: the statement
/// migration 0044 ran once ([kSalonValidationBackfill]), run again right after
/// the seed (docs/design/salon-go-live-approval.md §3.7).
///
/// **Why the migration alone is not enough in dev.** The seed inserts ACTIVE
/// salons after the migrations, so on a fresh dev database 0044 found nothing
/// to backfill — and the CI funnel smoke boots exactly such a database. Every
/// seeded salon would be public with no validation, which every later reader
/// (restore, the republish) takes for « never validated ».
///
/// **Dev only, and it enforces that itself**, as [seedProvidersIfEmpty] does.
/// In production it would silently validate whatever an older image published
/// during a rollback (§9.3) — those are decided by hand. The check runs
/// before any query, so calling it on a production pool touches nothing.
/// Idempotent: insert-only.
Future<void> backfillSalonValidationsForDev(
  Pool<void> pool, {
  required Env env,
}) async {
  if (env != Env.dev) {
    throw StateError(
      'backfillSalonValidationsForDev is dev-only and was called with '
      'ENV=${env.name}. Outside dev it would validate, with no admin, every '
      'salon an older image published during a rollback — those are '
      'validated or refused by hand, after kSalonValidationRollForward puts '
      'them in the queue (docs/design/salon-go-live-approval.md §9.3).',
    );
  }
  await pool.execute(kSalonValidationBackfill);
}

/// Moves embedded `services` + `availability` out of each provider's `data`
/// JSONB into the normalized tables (migration `0005`), then strips them from
/// `data` so there is a single source of truth. Runs once — a no-op when
/// `provider_services` already holds rows. (Design:
/// docs/design/provider-services-availability-backend.md.)
Future<void> backfillCatalogueIfNeeded(Pool<void> pool) async {
  final existing = await pool.execute(
    'SELECT count(*) AS n FROM provider_services',
  );
  if ((existing.first.toColumnMap()['n'] as int) > 0) return;

  final providers = await pool.execute('SELECT id, data FROM providers');
  if (providers.isEmpty) return;

  await pool.runTx((tx) async {
    await applySchemaTimeouts(tx);
    for (final row in providers) {
      final m = row.toColumnMap();
      final id = m['id'] as String;
      final raw = m['data'];
      final doc = raw is String
          ? jsonDecode(raw) as Map<String, dynamic>
          : Map<String, dynamic>.from(raw as Map);
      await insertProviderCatalogue(tx, id, doc);
      // Strip the now-normalized keys in Dart and write the cleaned document
      // back (the `data` column is stored as a JSON-string scalar, like the
      // rest of the codebase, so the jsonb `-` key-delete operator can't be
      // used). Single source of truth: services/availability now live in the
      // tables only.
      doc.remove('services');
      doc.remove('availability');
      await tx.execute(
        Sql.named('UPDATE providers SET data = @data:jsonb WHERE id = @id'),
        parameters: {'id': id, 'data': jsonEncode(doc)},
      );
    }
  });
}

/// Inserts the `services` + `availability` embedded in a provider [doc] into the
/// normalized tables, within [session]. Shared by the backfill and the seed.
Future<void> insertProviderCatalogue(
  Session session,
  String providerId,
  Map<String, dynamic> doc,
) async {
  for (final s in (doc['services'] as List? ?? const [])) {
    final svc = (s as Map).cast<String, dynamic>();
    await session.execute(
      Sql.named(
        'INSERT INTO provider_services '
        '(id, provider_id, name, description, price, price_max, '
        'duration_minutes, duration_variants, artist_ids, active) '
        'VALUES (@id, @pid, @name, @desc, @price, @price_max, @dur, '
        '@variants:jsonb, @artists:jsonb, @active) ON CONFLICT (id) DO NOTHING',
      ),
      parameters: {
        'id': svc['id'],
        'pid': providerId,
        'name': svc['name'],
        'desc': svc['description'] ?? '',
        'price': (svc['price'] as num).toDouble(),
        'price_max': (svc['priceMax'] as num?)?.toDouble(),
        'dur': (svc['durationMinutes'] as num).toInt(),
        'variants': jsonEncode(svc['durationVariants'] ?? const {}),
        'artists': jsonEncode(svc['artistIds'] ?? const []),
        'active': svc['active'] as bool? ?? true,
      },
    );
  }

  final availability = (doc['availability'] as Map?)?.cast<String, dynamic>();
  if (availability != null) {
    await insertProviderAvailability(
      session,
      providerId,
      availability,
      tzName: doc['timezone'] as String?,
    );
  }
}

/// Inserts a provider's [availability] (buffer + working hours + breaks +
/// blocked dates) into the normalized tables, within [session]. Assumes any
/// prior rows for [providerId] are already cleared (the caller replaces
/// wholesale or starts empty). Shared by the backfill and `replaceAvailability`.
Future<void> insertProviderAvailability(
  Session session,
  String providerId,
  Map<String, dynamic> availability, {

  /// The salon's IANA zone. Required to store a blocked date as the SALON's
  /// calendar day; null falls back to the platform default, which is only
  /// correct for a UTC+0 salon.
  String? tzName,
}) async {
  await session.execute(
    Sql.named(
      'INSERT INTO provider_availability (provider_id, buffer_minutes, '
      'booking_horizon_days, minimum_notice_minutes) '
      'VALUES (@pid, @buffer, @horizon, @notice) '
      'ON CONFLICT (provider_id) DO UPDATE SET '
      'buffer_minutes = EXCLUDED.buffer_minutes, '
      'booking_horizon_days = EXCLUDED.booking_horizon_days, '
      'minimum_notice_minutes = EXCLUDED.minimum_notice_minutes',
    ),
    parameters: {
      'pid': providerId,
      'buffer': (availability['bufferMinutes'] as num?)?.toInt() ?? 0,
      // A14d. This function is both the API write and the seed backfill, so a
      // column missing here is dropped on BOTH paths.
      'horizon':
          (availability['bookingHorizonDays'] as num?)?.toInt() ??
          kDefaultBookingHorizonDays,
      'notice':
          (availability['minimumNoticeMinutes'] as num?)?.toInt() ??
          kDefaultMinimumNoticeMinutes,
    },
  );

  await _insertWindows(
    session,
    providerId,
    availability['weeklySchedule'],
    table: 'provider_working_hours',
    withAvailable: true,
  );
  await _insertWindows(
    session,
    providerId,
    availability['breaks'],
    table: 'provider_breaks',
    withAvailable: false,
  );

  for (final d in (availability['blockedDates'] as List? ?? const [])) {
    await session.execute(
      Sql.named(
        'INSERT INTO provider_blocked_dates (provider_id, blocked_date) '
        'VALUES (@pid, CAST(@d AS date)) ON CONFLICT DO NOTHING',
      ),
      parameters: {
        'pid': providerId,
        // The SALON's calendar day, not the UTC one. `blocked_date` is a
        // `date`, and the client sends salon MIDNIGHT — which for any salon
        // east of Greenwich belongs to the previous UTC day. Lagos (UTC+1)
        // blocking the 15th sends 2026-03-14T23:00Z, and `split('T').first`
        // stored 2026-03-14: the salon closed the wrong day, silently, on
        // every save. Latent only because every seeded city is UTC+0.
        'd': salonDayKey(DateTime.parse(d as String), tzName),
      },
    );
  }
}

/// Inserts the per-weekday `{ "0".."6": [TimeSlot] }` [schedule] into [table]
/// (working hours or breaks), one row per window.
Future<void> _insertWindows(
  Session session,
  String providerId,
  Object? schedule, {
  required String table,
  required bool withAvailable,
}) async {
  final byWeekday = (schedule as Map?)?.cast<String, dynamic>() ?? const {};
  var i = 0;
  for (final entry in byWeekday.entries) {
    final weekday = int.parse(entry.key);
    for (final slot in (entry.value as List? ?? const [])) {
      final s = (slot as Map).cast<String, dynamic>();
      final id =
          '${providerId}_${table == 'provider_breaks' ? 'br' : 'wh'}_'
          '${weekday}_${i++}';
      final cols = withAvailable
          ? '(id, provider_id, weekday, start_time, end_time, is_available)'
          : '(id, provider_id, weekday, start_time, end_time)';
      final vals = withAvailable
          ? '(@id, @pid, @wd, CAST(@start AS time), CAST(@end AS time), @avail)'
          : '(@id, @pid, @wd, CAST(@start AS time), CAST(@end AS time))';
      await session.execute(
        Sql.named('INSERT INTO $table $cols VALUES $vals'),
        parameters: {
          'id': id,
          'pid': providerId,
          'wd': weekday,
          'start': _timeOfDay(s['startTime'] as String),
          'end': _timeOfDay(s['endTime'] as String),
          if (withAvailable) 'avail': s['isAvailable'] as bool? ?? true,
        },
      );
    }
  }
}

/// `HH:mm:ss` time-of-day from an ISO timestamp (Abidjan is UTC+0, and the slot
/// engine only uses the time component).
String _timeOfDay(String iso) {
  final t = DateTime.parse(iso).toUtc();
  final hh = t.hour.toString().padLeft(2, '0');
  final mm = t.minute.toString().padLeft(2, '0');
  return '$hh:$mm:00';
}

/// Seeds the locality reference tables from the Dart seed lists when empty
/// (multi-pays MP1 — docs/design/multi-pays-end-version.md §2). The Dart
/// lists in `localities_repository.dart` are the single source of truth; a
/// new market appends rows there and redeploys.
Future<void> seedLocalitiesIfEmpty(Pool<void> pool) async {
  final count = await pool.execute('SELECT count(*) AS n FROM countries');
  if ((count.first.toColumnMap()['n'] as int) > 0) return;
  await pool.runTx((tx) async {
    await applySchemaTimeouts(tx);
    for (final c in seedCountries) {
      await tx.execute(
        Sql.named(
          'INSERT INTO countries (code, name, currency, phone_prefix, active) '
          'VALUES (@code, @name, @currency, @prefix, @active)',
        ),
        parameters: {
          'code': c.code,
          'name': c.name,
          'currency': c.currency,
          'prefix': c.phonePrefix,
          'active': c.active,
        },
      );
    }
    for (final city in seedCities) {
      await tx.execute(
        Sql.named(
          'INSERT INTO cities '
          '(id, country_code, name, slug, timezone, lat, lng, active) '
          'VALUES (@id, @country, @name, @slug, @tz, @lat, @lng, @active)',
        ),
        parameters: {
          'id': city.id,
          'country': city.countryCode,
          'name': city.name,
          'slug': city.slug,
          'tz': city.timezone,
          'lat': city.lat,
          'lng': city.lng,
          'active': city.active,
        },
      );
    }
    for (final a in seedAreas) {
      await tx.execute(
        Sql.named(
          'INSERT INTO areas '
          '(id, city_id, name, slug, label_kind, lat, lng, active) '
          'VALUES (@id, @city, @name, @slug, @kind, @lat, @lng, @active)',
        ),
        parameters: {
          'id': a.id,
          'city': a.cityId,
          'name': a.name,
          'slug': a.slug,
          'kind': a.labelKind,
          'lat': a.lat,
          'lng': a.lng,
          'active': a.active,
        },
      );
    }
    for (final o in seedMomoOperators) {
      await tx.execute(
        Sql.named(
          'INSERT INTO momo_operators '
          '(country_code, id, label, deep_link_kind, active) '
          'VALUES (@country, @id, @label, @kind, @active)',
        ),
        parameters: {
          'country': o.countryCode,
          'id': o.id,
          'label': o.label,
          'kind': o.deepLinkKind,
          'active': o.active,
        },
      );
    }
  });
}

/// Backfills the salon market fields (areaId/citySlug/countryCode/timezone/
/// currency) onto every provider document that predates multi-pays MP1 —
/// commune display names slug-match into areas (accent/case-insensitive);
/// a miss leaves `areaId` null (it self-heals at the first picker save and
/// only blocks a NEW publish). Wave-0 defaults (CI · Africa/Abidjan · XOF)
/// apply regardless, since every pre-MP1 salon is Ivorian. Idempotent: docs
/// that already carry `timezone` are skipped. Like `backfillCatalogueIfNeeded`
/// this is a Dart read-modify-write — the `data` value round-trips as a JSON
/// document, so SQL-side jsonb operators are not used.
Future<void> backfillSalonMarketIfNeeded(Pool<void> pool) async {
  final providers = await pool.execute('SELECT id, data FROM providers');
  if (providers.isEmpty) return;

  await pool.runTx((tx) async {
    await applySchemaTimeouts(tx);
    for (final row in providers) {
      final m = row.toColumnMap();
      final raw = m['data'];
      final doc = raw is String
          ? jsonDecode(raw) as Map<String, dynamic>
          : Map<String, dynamic>.from(raw as Map);
      if (doc['timezone'] != null) continue; // already market-stamped
      await tx.execute(
        Sql.named('UPDATE providers SET data = @data:jsonb WHERE id = @id'),
        parameters: {
          'id': m['id'],
          'data': jsonEncode(applySalonMarketDefaults(doc)),
        },
      );
    }
  });
}

/// Stamps the Wave-0 market defaults + the commune→area match onto a provider
/// [doc] (shared by the Postgres backfill and the in-memory seed/self-heal).
/// Market facts derive from the SEED lists (the locality tree), never from
/// literals, so a matched area in any future city resolves correctly.
Map<String, dynamic> applySalonMarketDefaults(Map<String, dynamic> doc) {
  final commune = doc['commune'] as String?;
  final match = commune == null ? null : seedAreaForCommuneName(commune);
  if (match != null) {
    doc.addAll(marketChangesForArea(match));
    return doc;
  }
  // Wave-0 defaults when unmatched — every pre-MP1 salon is Ivorian; the
  // areaId self-heals at the first picker save (and gates NEW publishes).
  doc['areaId'] = null;
  doc['citySlug'] = null;
  doc['countryCode'] = 'CI';
  doc['timezone'] = 'Africa/Abidjan';
  doc['currency'] = 'XOF';
  return doc;
}
