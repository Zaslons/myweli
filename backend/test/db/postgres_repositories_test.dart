@Tags(['postgres'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:myweli_backend/src/access/membership_service.dart';
import 'package:myweli_backend/src/access/salon_owner_contacts.dart';
import 'package:myweli_backend/src/admin/admin_provider_service.dart';
import 'package:myweli_backend/src/admin/audit_log_repository.dart';
import 'package:myweli_backend/src/appointments/appointment_repository.dart'
    show AdminBookingScope, AdminBookingSlice, RevenueLedgerStatus;
import 'package:myweli_backend/src/auth/apple_tokens.dart';
import 'package:myweli_backend/src/auth/auth_repository.dart'
    show
        EmailChangeResult,
        OtpVerifyResult,
        RefreshOutcome,
        RefreshResult,
        TokenPair,
        kRefreshReuseGrace;
import 'package:myweli_backend/src/auth/provider_auth_repository.dart'
    show KycWrite, ProviderVerifyResult, kycKeysOf;
import 'package:myweli_backend/src/auth/tokens.dart';
import 'package:myweli_backend/src/boot_config.dart';
import 'package:myweli_backend/src/clients/clients_repository.dart'
    show GuestPhoneChange, GuestPhoneOutcome;
import 'package:myweli_backend/src/clients/clients_service.dart';
import 'package:myweli_backend/src/db/database.dart';
import 'package:myweli_backend/src/db/migrations.dart';
import 'package:myweli_backend/src/db/postgres_apple_token_repository.dart';
import 'package:myweli_backend/src/db/postgres_appointment_repository.dart';
import 'package:myweli_backend/src/db/postgres_audit_log_repository.dart';
import 'package:myweli_backend/src/db/postgres_auth_repository.dart';
import 'package:myweli_backend/src/db/postgres_client_version_repository.dart';
import 'package:myweli_backend/src/db/postgres_clients_repository.dart';
import 'package:myweli_backend/src/db/postgres_demo_snapshot_repository.dart';
import 'package:myweli_backend/src/db/postgres_device_token_repository.dart';
import 'package:myweli_backend/src/db/postgres_disputes_repository.dart';
import 'package:myweli_backend/src/db/postgres_favorites_repository.dart';
import 'package:myweli_backend/src/db/postgres_idempotency_store.dart';
import 'package:myweli_backend/src/db/postgres_membership_repository.dart';
import 'package:myweli_backend/src/db/postgres_notification_prefs_repository.dart';
import 'package:myweli_backend/src/db/postgres_notifications_repository.dart';
import 'package:myweli_backend/src/db/postgres_provider_audit_repository.dart';
import 'package:myweli_backend/src/db/postgres_provider_auth_repository.dart';
import 'package:myweli_backend/src/db/postgres_providers_repository.dart';
import 'package:myweli_backend/src/db/postgres_reviews_repository.dart';
import 'package:myweli_backend/src/db/postgres_salon_place_notice_repository.dart';
import 'package:myweli_backend/src/db/postgres_salon_subscription_repository.dart';
import 'package:myweli_backend/src/db/postgres_salon_validation_repository.dart';
import 'package:myweli_backend/src/observability/error_reporter.dart';
import 'package:myweli_backend/src/privacy/user_erasure_service.dart';
import 'package:myweli_backend/src/provider_account_service.dart';
import 'package:myweli_backend/src/providers_repository.dart'
    show draftSalonDocument;
import 'package:myweli_backend/src/salon_provisioning_service.dart';
import 'package:myweli_backend/src/salon_time.dart';
import 'package:myweli_backend/src/salon_visibility.dart';
import 'package:myweli_backend/src/search_fold_table.dart';
import 'package:myweli_backend/src/search_text.dart';
import 'package:myweli_backend/src/storage/storage_service.dart';
import 'package:myweli_backend/src/subscription/salon_subscription_service.dart';
import 'package:myweli_backend/src/validation/salon_validation_repository.dart';
import 'package:postgres/postgres.dart';
import 'package:sentry/sentry.dart' show SentryEvent, SentryException;
import 'package:test/test.dart';

import '../access/ensure_owner_contract.dart';
import '../access/invite_contract.dart';
import '../appointments/appointment_repository_contract.dart';
import '../auth/account_email_contract.dart';
import '../auth/apple_token_repository_contract.dart';
import '../auth/kyc_write_contract.dart';
import '../auth/pro_signup_code_contract.dart';
import '../auth/pro_social_link_contract.dart';
import '../auth/user_list_contract.dart';
import '../clients/display_names_contract.dart';
import '../demo/demo_reset_restore_contract.dart';
import '../demo/demo_snapshot_contract.dart';
import '../idempotency/idempotency_contract.dart';
import '../providers/admin_list_order_contract.dart';
import '../providers/profile_filters_contract.dart';
import '../providers/replace_services_contract.dart';
import '../providers/search_contract.dart';
import '../subscription/record_payment_contract.dart';
import '../validation/salon_place_notice_contract.dart';
import '../validation/salon_validation_contract.dart';
import '../validation/validation_reads_contract.dart';

void main() {
  final url = Platform.environment['DATABASE_URL'];
  if (url == null || url.isEmpty) {
    test(
      'postgres repositories (skipped — set DATABASE_URL to run)',
      () {},
      skip: 'requires DATABASE_URL',
    );
    return;
  }

  late Pool<void> pool;
  final tokens = TokenService(secret: 'test-secret');
  const phone = '+2250707010101';

  setUpAll(() async {
    initSalonTime(); // salonWallClock needs the tz database
    pool = createPool(url);
    // **Under the schema lock, exactly as `dependencies.dart` does it.**
    // `runMigrations` does not take the lock itself — the caller does — and
    // calling it bare was safe here only while this was the ONLY test file that
    // did. A second DB-gated file made the two race, and `CREATE TABLE IF NOT
    // EXISTS` is not atomic against a concurrent creator: both check, both find
    // it absent, and one loses with 23505 on `pg_type_typname_nsp_index`.
    // Production already knew this — "Cloud Run boots cold instances in
    // parallel where Render never did" — and the tests were the copy that had
    // drifted.
    await withSchemaLock(pool, () async {
      await runMigrations(pool);
      await seedProvidersIfEmpty(pool, env: Env.dev);
      await backfillCatalogueIfNeeded(
        pool,
      ); // match production: catalogue → tables
    });
  });

  tearDownAll(() async => pool.close());

  setUp(() async {
    // Isolate state between tests; the seeded providers stay.
    await pool.execute(
      'TRUNCATE appointments, refresh_tokens, otp_codes, users, '
      'provider_users, provider_refresh_tokens, '
      'favorites, reviews, salon_clients, salon_client_notes, '
      'provider_audit_log CASCADE',
    );
  });

  /// Moves a token's rotation [ago] into the past on the DATABASE clock — the
  /// clock the grace is measured on — or, with null, clears it the way a row
  /// rotated before migration 0037 has it. How a test reaches either side of
  /// the 30 s grace without sleeping.
  Future<void> rotatedAgo(String table, String token, Duration? ago) =>
      pool.execute(
        Sql.named(
          ago == null
              ? 'UPDATE $table SET rotated_at = NULL WHERE token_hash = @h'
              : 'UPDATE $table SET rotated_at = now() - @ago:interval '
                    'WHERE token_hash = @h',
        ),
        parameters: {'h': tokens.hashToken(token), 'ago': ?ago},
      );

  /// The refresh-token family [token] belongs to, or null once it is gone.
  Future<String?> familyOf(String table, String token) async {
    final r = await pool.execute(
      Sql.named('SELECT family_id FROM $table WHERE token_hash = @h'),
      parameters: {'h': tokens.hashToken(token)},
    );
    return r.isEmpty ? null : r.first.toColumnMap()['family_id'] as String;
  }

  /// The token's `rotated_at` exactly as stored, or null.
  Future<DateTime?> rotatedAtOf(String table, String token) async {
    final r = await pool.execute(
      Sql.named('SELECT rotated_at FROM $table WHERE token_hash = @h'),
      parameters: {'h': tokens.hashToken(token)},
    );
    return r.first.toColumnMap()['rotated_at'] as DateTime?;
  }

  Future<int> familySize(String table, String familyId) async {
    final r = await pool.execute(
      Sql.named('SELECT count(*)::int AS n FROM $table WHERE family_id = @f'),
      parameters: {'f': familyId},
    );
    return r.first.toColumnMap()['n'] as int;
  }

  Map<String, dynamic> apptMap({
    required String id,
    String userId = 'u1',
    String providerId = 'provider1',
    String status = 'pending',
    int durationMinutes = 30,
    required DateTime when,
    String? artistId,
    String? currency = 'XOF',
  }) => {
    'id': id,
    'currency': currency,
    'userId': userId,
    'providerId': providerId,
    'serviceIds': ['service1'],
    'artistId': artistId,
    'appointmentDate': when.toUtc().toIso8601String(),
    'durationMinutes': durationMinutes,
    'status': status,
    'totalPrice': 15000,
    'depositAmount': 0,
    'balanceDue': 15000,
    'cancellationWindowHours': 24,
    'clientName': null,
    'clientPhone': null,
    'notes': null,
    'depositScreenshotUrl': null,
    'createdAt': DateTime.now().toUtc().toIso8601String(),
  };

  group('PostgresAppointmentRepository', () {
    final when = DateTime.utc(2030, 6, 25, 9);

    test('create + byId + listForUser/Provider + update', () async {
      final repo = PostgresAppointmentRepository(pool);
      final created = await repo.create(apptMap(id: 'a1', when: when));
      expect(created, isNotNull);
      expect(created!['totalPrice'], 15000);
      expect(created['appointmentDate'], when.toIso8601String());

      expect((await repo.byId('a1'))?['id'], 'a1');
      expect((await repo.listForUser('u1')).single['id'], 'a1');
      expect((await repo.listForProvider('provider1')).single['id'], 'a1');
      expect((await repo.listForUser('u1', status: 'confirmed')), isEmpty);

      final updated = await repo.update('a1', {'status': 'confirmed'});
      expect(updated!['status'], 'confirmed');

      // Provider list honours the status filter.
      expect(
        (await repo.listForProvider(
          'provider1',
          status: 'confirmed',
        )).single['id'],
        'a1',
      );
      expect(
        await repo.listForProvider('provider1', status: 'pending'),
        isEmpty,
      );
    });

    // docs/design/appointment-currency-stamp.md §8.1. Red on every image
    // before migration 0047: the INSERT had no `currency` column and the read
    // no key, so production never stored a booking's currency. XAF, not XOF:
    // a literal XOF default or any XOF fallback would pass on XOF.
    test('a booking created and read back through Postgres keeps its '
        'currency', () async {
      final repo = PostgresAppointmentRepository(pool);
      final created = await repo.create(
        apptMap(id: 'cur1', when: when, currency: 'XAF'),
      );
      expect(created?['currency'], 'XAF', reason: 'create (RETURNING *)');
      expect((await repo.byId('cur1'))?['currency'], 'XAF', reason: 'byId');
      expect(
        (await repo.listForUser('u1')).single['currency'],
        'XAF',
        reason: 'listForUser',
      );
      expect(
        (await repo.listForProvider('provider1')).single['currency'],
        'XAF',
        reason: 'listForProvider',
      );
      final updated = await repo.update('cur1', {'status': 'confirmed'});
      expect(updated?['currency'], 'XAF', reason: 'update');
      expect(
        (await repo.confirmedInWindow(
          when.subtract(const Duration(minutes: 1)),
          when,
        )).single['currency'],
        'XAF',
        reason: 'confirmedInWindow',
      );
    });

    group('the twin contract', () {
      appointmentRepositoryContract(
        repo: () => PostgresAppointmentRepository(pool),
      );
    });

    // docs/design/admin-clients-page-erase.md §7: a salon with thousands of
    // bookings sends 20 rows, not all of them to be cut in Dart — which the
    // contract above, reading only the answer, cannot tell apart.
    test(
      'adminBookings: the server sends the rows shown, and no more',
      () async {
        final now = DateTime.utc(2031, 5, 12, 10);
        final store = PostgresAppointmentRepository(pool);
        for (var i = 0; i < 25; i++) {
          for (final day in [i + 1, -i - 1]) {
            await store.create(
              apptMap(
                id: 'sent$day',
                when: now.add(Duration(days: day)),
              ),
            );
          }
        }
        final counting = _CountingPool(pool);
        final repo = PostgresAppointmentRepository(counting);
        for (final scope in const [
          AdminBookingScope.client('u1'),
          AdminBookingScope.salon('provider1'),
        ]) {
          for (final slice in AdminBookingSlice.values) {
            await repo.adminBookings(scope, slice: slice, now: now);
            await repo.adminBookings(scope, slice: slice, now: now, limit: 3);
          }
        }
        expect(counting.rowsSent, [
          for (var i = 0; i < 6; i++) ...[20, 3],
        ]);
        counting.rowsSent.clear();
        final totals = await repo.adminBookingTotals(
          const AdminBookingScope.client('u1'),
          now: now,
        );
        expect((totals.upcoming, totals.past), (25, 25));
        expect(counting.rowsSent, [1], reason: 'counted by the server');
      },
    );

    // R2 (docs/design/pro-revenue-analytics.md §8.3, §19): production stores
    // `service_ids` as a JSON STRING inside jsonb — `create` writes that form,
    // so the contract covers it — but a row may hold a real array, and one
    // may hold text that is not JSON at all. The ledger's prestation filter
    // reads both forms and skips the third instead of failing the page.
    test('revenueLedger: the prestation filter reads a jsonb array and a '
        'JSON string, and skips an unreadable value', () async {
      final repo = PostgresAppointmentRepository(pool);
      final at = DateTime.utc(2031, 3, 10, 9);
      Future<void> make(String id, int hour) async {
        await repo.create(
          apptMap(
            id: id,
            when: at.add(Duration(hours: hour)),
          )..['status'] = 'completed',
        );
      }

      await make('form-string', 0);
      await make('form-array', 1);
      await make('form-garbage', 2);
      await pool.execute(
        "UPDATE appointments SET service_ids = '[\"service1\"]'::jsonb "
        "WHERE id = 'form-array'",
      );
      await pool.execute(
        "UPDATE appointments SET service_ids = to_jsonb('not json'::text) "
        "WHERE id = 'form-garbage'",
      );
      final forms = await pool.execute(
        'SELECT id, jsonb_typeof(service_ids) FROM appointments ORDER BY id',
      );
      expect(
        {for (final r in forms) r[0]: r[1]},
        {
          'form-array': 'array',
          'form-garbage': 'string',
          'form-string': 'string',
        },
      );

      final page = await repo.revenueLedger(
        'provider1',
        fromUtc: at,
        toUtcExclusive: at.add(const Duration(days: 1)),
        status: RevenueLedgerStatus.completed,
        asOf: at,
        limit: 50,
        offset: 0,
        serviceId: 'service1',
      );
      expect([for (final x in page.items) x['id']]..sort(), [
        'form-array',
        'form-string',
      ]);
      expect(page.total, 2);

      // And the fold's read hands out a list or null — never the string.
      final rows = await repo.revenueRows(
        'provider1',
        at,
        at.add(const Duration(days: 1)),
      );
      expect(
        {for (final r in rows) r['id']: r['serviceIds']},
        {
          'form-string': ['service1'],
          'form-array': ['service1'],
          'form-garbage': null,
        },
      );
    });

    // R2 §20.3: `revenueRows` has Postgres write the ISO string itself
    // (`to_char … AT TIME ZONE 'UTC'`). A session in another zone must not
    // move it: without the `AT TIME ZONE`, `to_char` formats in the
    // session's zone and the « Z » would lie.
    test(
      'revenueRows: the start is UTC whatever the session\'s zone',
      () async {
        final at = DateTime.utc(2031, 3, 10, 9, 15);
        await PostgresAppointmentRepository(
          pool,
        ).create(apptMap(id: 'tz-1', when: at));
        final u = Uri.parse(url);
        final userInfo = u.userInfo.split(':');
        final tokyo = Pool<void>.withEndpoints(
          [
            Endpoint(
              host: u.host,
              port: u.hasPort ? u.port : 5432,
              database: u.pathSegments.first,
              username: userInfo.first,
              password: userInfo.length > 1 ? userInfo[1] : null,
            ),
          ],
          settings: PoolSettings(
            maxConnectionCount: 1,
            sslMode: SslMode.disable,
            onOpen: (c) async => c.execute("SET TIME ZONE 'Asia/Tokyo'"),
          ),
        );
        addTearDown(tokyo.close);
        final zone = await tokyo.execute('SHOW TIME ZONE');
        expect(zone.first.first, 'Asia/Tokyo', reason: 'the control');
        final rows = await PostgresAppointmentRepository(tokyo).revenueRows(
          'provider1',
          at.subtract(const Duration(hours: 1)),
          at.add(const Duration(hours: 1)),
        );
        expect(rows.single['appointmentDate'], '2031-03-10T09:15:00.000Z');
      },
    );

    // docs/design/appointment-twin-update.md §8.4: every key `update` may
    // write reaches its column, read back with SQL rather than through the
    // DTO, which is the only way to see `ends_at` (written, never read back).
    // The seven keys (six, and R1's kept name) are spelled out here, not taken from the set the fix
    // adds, so this test pins the set independently.
    test('update: each of the seven keys reaches its column', () async {
      final repo = PostgresAppointmentRepository(pool);
      // (key, column, the changes for a booking at [slot], the column's
      // expected value). Each change is built from the booking's own slot,
      // so every range stays valid.
      final cases =
          <
            (
              String,
              String,
              Map<String, dynamic> Function(DateTime slot),
              Object? Function(DateTime slot),
            )
          >[
            (
              'status',
              'status',
              (_) => {'status': 'confirmed'},
              (_) => 'confirmed',
            ),
            (
              'endsAt',
              'ends_at',
              (t) => {
                'endsAt': t.add(const Duration(hours: 1)).toIso8601String(),
              },
              (t) => t.add(const Duration(hours: 1)),
            ),
            (
              'appointmentDate',
              'appointment_date',
              (t) => {
                'appointmentDate': t
                    .add(const Duration(days: 1))
                    .toIso8601String(),
                'endsAt': t
                    .add(const Duration(days: 1, minutes: 30))
                    .toIso8601String(),
              },
              (t) => t.add(const Duration(days: 1)),
            ),
            (
              'depositScreenshotUrl',
              'deposit_screenshot_url',
              (_) => {'depositScreenshotUrl': 'deposit/p/a.jpg'},
              (_) => 'deposit/p/a.jpg',
            ),
            (
              'arrivedAt',
              'arrived_at',
              (t) => {
                'arrivedAt': t
                    .add(const Duration(minutes: 5))
                    .toIso8601String(),
              },
              (t) => t.add(const Duration(minutes: 5)),
            ),
            (
              'artistId',
              'artist_id',
              (_) => {'artistId': 'artist-a'},
              (_) => 'artist-a',
            ),
            // R1 (pro-revenue-analytics.md §8.1): only ever with `artistId`.
            (
              'artistNameKept',
              'artist_name_kept',
              (_) => {'artistId': 'artist-a', 'artistNameKept': 'Awa'},
              (_) => 'Awa',
            ),
          ];
      var n = 0;
      for (final (key, column, changes, want) in cases) {
        final id = 'cols_$key';
        // Each in its own slot: Postgres refuses two bookings in one.
        final slot = when.add(Duration(hours: 3 * ++n));
        final created = await repo.create(apptMap(id: id, when: slot));
        expect(created, isNotNull, reason: '$key: the slot was taken');
        await repo.update(id, changes(slot));
        final row = await pool.execute(
          Sql.named('SELECT $column FROM appointments WHERE id = @id'),
          parameters: {'id': id},
        );
        var got = row.single.first;
        if (got is DateTime) got = got.toUtc();
        expect(got, want(slot), reason: '"$key" did not reach $column');
      }
    });

    // docs/design/appointment-currency-stamp.md §8.3: the backfill migration
    // 0048 runs, against rows written the way an image older than 0047
    // writes them (no `currency` column named). Not red-first: it tests a
    // constant the fix creates; its evidence is mutations m3, m4 and m10.
    //
    // It does NOT assert which form `providers.data` has. That would turn red
    // on a repair if the storage were ever fixed; R1 and R2 cover both forms
    // instead.
    test(
      'the currency backfill: both forms of the salon document, a '
      'document that is not JSON, orphans, never overwrites, idempotent',
      () async {
        final providers = PostgresProvidersRepository(pool);
        final salons = <String>[];
        addTearDown(() async {
          for (final id in salons) {
            await pool.execute(
              Sql.named('DELETE FROM providers WHERE id = @id'),
              parameters: {'id': id},
            );
          }
        });
        Future<void> rawSalon(String id, String dataSql, [String? text]) async {
          salons.add(id);
          await pool.execute(
            Sql.named(
              'INSERT INTO providers (id, data) VALUES (@id, $dataSql)',
            ),
            parameters: {'id': id, 'text': ?text},
          );
        }

        // R1: written by the production writer, with a non-XOF currency.
        final r1 =
            (await providers.createSalon(
                  name: 'Salon R1',
                  category: 'salon',
                  phoneNumber: '+2250700000881',
                  address: 'Rue R1',
                ))['id']
                as String;
        salons.add(r1);
        await providers.updateProfile(r1, {'currency': 'XAF'});
        // R2: the document as a jsonb OBJECT (the ELSE branch).
        await rawSalon(
          'p_r2_object',
          'CAST(@text AS jsonb)',
          jsonEncode({'name': 'Salon R2', 'currency': 'XAF'}),
        );
        // R3: a document with no currency key.
        await rawSalon(
          'p_r3_nokey',
          'CAST(@text AS jsonb)',
          jsonEncode({'name': 'Salon R3'}),
        );
        // R6: a JSON string that is not valid JSON — must not fail the run.
        await rawSalon(
          'p_r6_notjson',
          'to_jsonb(CAST(@text AS text))',
          'not json',
        );

        // Since migration 0049 the column refuses NULL, so the rows an older
        // image writes can only be made where the NOT NULL is lifted: ONE
        // connection, one transaction, rolled back at the end — DDL is
        // transactional in Postgres, so neither the lifted constraint nor the
        // rows outlive this test. (B14.2, appointment-currency-stamp.md §3.7.)
        await pool.withConnection((c) async {
          await c.execute('BEGIN');
          try {
            await c.execute(
              'ALTER TABLE appointments ALTER COLUMN currency DROP NOT NULL',
            );
            Future<void> oldImageBooking(String id, String providerId) =>
                c.execute(
                  Sql.named(
                    'INSERT INTO appointments (id, user_id, provider_id, '
                    'service_ids, appointment_date, status, total_price) '
                    "VALUES (@id, 'u1', @p, '[]', @at, 'confirmed', 1000)",
                  ),
                  parameters: {'id': id, 'p': providerId, 'at': when},
                );
            await oldImageBooking('b_r1', r1);
            await oldImageBooking('b_r2', 'p_r2_object');
            await oldImageBooking('b_r3', 'p_r3_nokey');
            await oldImageBooking('b_r4', 'p_gone'); // R4: no salon row
            await oldImageBooking('b_r6', 'p_r6_notjson');
            // R5: already stamped XAF, at the seeded salon, which is XOF.
            await c.execute(
              Sql.named(
                'INSERT INTO appointments (id, user_id, provider_id, '
                'service_ids, appointment_date, status, total_price, '
                "currency) VALUES (@id, 'u1', 'provider1', '[]', @at, "
                "'confirmed', 1000, 'XAF')",
              ),
              parameters: {'id': 'b_r5', 'at': when},
            );

            Future<Map<String, String?>> currencies() async => {
              for (final r in await c.execute(
                'SELECT id, currency FROM appointments',
              ))
                r.toColumnMap()['id'] as String:
                    r.toColumnMap()['currency'] as String?,
            };
            expect(
              (await currencies())['b_r1'],
              isNull,
              reason: 'the control: an older image writes no currency',
            );

            const expected = {
              'b_r1': 'XAF',
              'b_r2': 'XAF',
              'b_r3': 'XOF',
              'b_r4': 'XOF',
              'b_r5': 'XAF',
              'b_r6': 'XOF',
            };
            await c.execute(kAppointmentCurrencyBackfill);
            expect(await currencies(), expected);
            await c.execute(kAppointmentCurrencyBackfill);
            expect(await currencies(), expected, reason: 'idempotent');
          } finally {
            await c.execute('ROLLBACK');
          }
        });
      },
    );

    // docs/design/appointment-currency-stamp.md §3.7 (B14.2, decision 187):
    // from migration 0049 the database itself refuses a booking without a
    // currency — the defect B14.1 fixed (a writer that drops the stamp) is
    // made loud. Red on every image before 0049: the column was nullable and
    // the same INSERT succeeded.
    test('the column refuses a booking without a currency (23502)', () async {
      final column = await pool.execute(
        "SELECT is_nullable FROM information_schema.columns "
        "WHERE table_name = 'appointments' AND column_name = 'currency'",
      );
      expect(column.single.toColumnMap()['is_nullable'], 'NO');
      await expectLater(
        pool.execute(
          Sql.named(
            'INSERT INTO appointments (id, user_id, provider_id, '
            'service_ids, appointment_date, status, total_price) '
            "VALUES ('no_currency', 'u1', 'provider1', '[]', @at, "
            "'confirmed', 1000)",
          ),
          parameters: {'at': when},
        ),
        throwsA(isA<ServerException>().having((e) => e.code, 'code', '23502')),
      );
    });

    // docs/design/pro-revenue-analytics.md §8.1, §19 (R1). Production stores
    // `service_ids` as a JSON *string* inside jsonb: it is `jsonEncode`d and
    // then handed to a `:jsonb` parameter, which encodes it again. The lines
    // are the list itself, so SQL can read them as an array — R2's
    // aggregates do. Read with SQL, because `_toDto` hides the difference.
    group('R1: the booking’s lines, kept name and channel', () {
      Map<String, dynamic> r1Map(String id, DateTime at) => {
        ...apptMap(id: id, when: at, artistId: 'artist-a'),
        'serviceLines': [
          {
            'serviceId': 'service1',
            'name': 'Tresses',
            'price': 15000.0,
            'durationMinutes': 180,
          },
        ],
        'artistNameKept': 'Awa',
        'channel': 'web',
      };

      test('the lines are stored as a JSON array, the name and the channel '
          'as written', () async {
        final repo = PostgresAppointmentRepository(pool);
        expect(await repo.create(r1Map('r1_cols', when)), isNotNull);
        final row = (await pool.execute(
          "SELECT jsonb_typeof(service_lines) AS lines_type, "
          'jsonb_array_length(service_lines) AS lines, '
          "service_lines -> 0 ->> 'name' AS first_name, "
          'artist_name_kept, channel, '
          'jsonb_typeof(service_ids) AS ids_type '
          "FROM appointments WHERE id = 'r1_cols'",
        )).single.toColumnMap();
        // The control: the same INSERT's `service_ids` is a string — the
        // probe tells the two forms apart.
        expect(row['ids_type'], 'string', reason: 'the control');
        expect(row['lines_type'], 'array', reason: 'lines stored as a string');
        expect(row['lines'], 1);
        expect(row['first_name'], 'Tresses');
        expect(row['artist_name_kept'], 'Awa');
        expect(row['channel'], 'web');
      });

      test(
        'each column is refused a value R2 could not read (23514)',
        () async {
          Future<void> insert(String id, String column, String value) =>
              pool.execute(
                Sql.named(
                  'INSERT INTO appointments (id, user_id, provider_id, '
                  'service_ids, appointment_date, status, total_price, '
                  'currency, $column) VALUES (@id, \'u1\', \'provider1\', '
                  "'[]', @at, 'confirmed', 1000, 'XOF', $value)",
                ),
                parameters: {
                  'id': id,
                  'at': when.add(Duration(hours: id.length)),
                },
              );
          // The controls: a value of each kind the writer sends is accepted.
          await insert('ok_ch', 'channel', "'salon'");
          await insert('ok_lines', 'service_lines', "'[]'::jsonb");
          for (final (id, column, value) in [
            ('bad_ch', 'channel', "'Web'"),
            ('bad_ch2', 'channel', "'online'"),
            ('bad_lines', 'service_lines', "'\"[]\"'::jsonb"),
            ('bad_lines2', 'service_lines', "'{}'::jsonb"),
          ]) {
            await expectLater(
              insert(id, column, value),
              throwsA(
                isA<ServerException>().having((e) => e.code, 'code', '23514'),
              ),
              reason: '$column = $value was stored',
            );
          }
        },
      );

      // Rollback safety (§8.1): an image from before R1 names none of the
      // three columns in its INSERT. They stay NULL — « made before R1 » —
      // and this image reads them as null, never as a value.
      test(
        'a booking written by an older image reads as made before R1',
        () async {
          // The columns the INSERT before R1 names, the three left out.
          await pool.execute(
            Sql.named(
              'INSERT INTO appointments (id, user_id, provider_id, '
              'service_ids, artist_id, appointment_date, duration_minutes, '
              "ends_at, status, total_price, currency) VALUES ('r1_old', "
              "'u1', 'provider1', '[\"service1\"]', 'artist-a', @at, 30, "
              "@ends, 'confirmed', 15000, 'XOF')",
            ),
            parameters: {
              'at': when,
              'ends': when.add(const Duration(minutes: 30)),
            },
          );
          final read = (await PostgresAppointmentRepository(
            pool,
          ).byId('r1_old'))!;
          expect(read['serviceLines'], isNull);
          expect(read['artistNameKept'], isNull);
          expect(read['channel'], isNull);
          expect(read['serviceIds'], ['service1'], reason: 'the control');
        },
      );
    });

    test('the partial unique index blocks a second booking on the same slot '
        'FOR THE SAME ARTIST (capacity model, migration 0026)', () async {
      final repo = PostgresAppointmentRepository(pool);
      expect(
        await repo.create(apptMap(id: 'a1', when: when, artistId: 'ar1')),
        isNotNull,
      );
      // Same provider + artist + exact start, still pending → null.
      expect(
        await repo.create(
          apptMap(id: 'a2', userId: 'u2', when: when, artistId: 'ar1'),
        ),
        isNull,
      );
      // A DIFFERENT artist takes the same slot — the multi-chair win.
      expect(
        await repo.create(
          apptMap(id: 'a2b', userId: 'u2', when: when, artistId: 'ar2'),
        ),
        isNotNull,
      );
      // After the first is cancelled, ar1's chair frees up.
      await repo.update('a1', {'status': 'cancelled'});
      expect(
        await repo.create(
          apptMap(id: 'a3', userId: 'u3', when: when, artistId: 'ar1'),
        ),
        isNotNull,
      );
      // Unassigned bookings are UNGUARDED at the DB level by design — the
      // slot engine's pool count owns them (spec §2.2).
      expect(await repo.create(apptMap(id: 'a4', when: when)), isNotNull);
      expect(
        await repo.create(apptMap(id: 'a5', userId: 'u5', when: when)),
        isNotNull,
      );
    });

    test(
      'btree_gist exclusion blocks duration overlaps (not just exact start)',
      () async {
        final repo = PostgresAppointmentRepository(pool);
        final at9 = DateTime.utc(2030, 6, 25, 9);
        // ar1, 09:00 for 120 min → occupies [09:00, 11:00).
        expect(
          await repo.create(
            apptMap(id: 'o1', when: at9, durationMinutes: 120, artistId: 'ar1'),
          ),
          isNotNull,
        );
        // ar1 again at 10:00 overlaps [09:00, 11:00) → rejected.
        expect(
          await repo.create(
            apptMap(
              id: 'o2',
              userId: 'u2',
              when: DateTime.utc(2030, 6, 25, 10),
              durationMinutes: 60,
              artistId: 'ar1',
            ),
          ),
          isNull,
        );
        // The SAME overlap on another artist → allowed (per-artist chairs).
        expect(
          await repo.create(
            apptMap(
              id: 'o2b',
              userId: 'u2',
              when: DateTime.utc(2030, 6, 25, 10),
              durationMinutes: 60,
              artistId: 'ar2',
            ),
          ),
          isNotNull,
        );
        // 11:00 is back-to-back for ar1 (half-open range) → allowed.
        expect(
          await repo.create(
            apptMap(
              id: 'o3',
              userId: 'u3',
              when: DateTime.utc(2030, 6, 25, 11),
              durationMinutes: 60,
              artistId: 'ar1',
            ),
          ),
          isNotNull,
        );
        // Same artist id at a DIFFERENT provider → allowed (per-provider).
        expect(
          await repo.create(
            apptMap(
              id: 'o4',
              userId: 'u4',
              providerId: 'provider2',
              when: DateTime.utc(2030, 6, 25, 10),
              durationMinutes: 60,
              artistId: 'ar1',
            ),
          ),
          isNotNull,
        );
        // Cancelling o1 frees ar1's [09:00, 11:00) → a 10:00 booking fits.
        await repo.update('o1', {'status': 'cancelled'});
        expect(
          await repo.create(
            apptMap(
              id: 'o5',
              userId: 'u5',
              when: DateTime.utc(2030, 6, 25, 10),
              durationMinutes: 60,
              artistId: 'ar1',
            ),
          ),
          isNotNull,
        );
      },
    );

    test(
      'reschedule update onto an overlapping slot is rejected (null)',
      () async {
        final repo = PostgresAppointmentRepository(pool);
        // Both bookings on the SAME artist — per-artist guards (0026).
        await repo.create(
          apptMap(
            id: 'r1',
            when: DateTime.utc(2030, 6, 25, 9),
            durationMinutes: 120,
            artistId: 'ar1',
          ),
        );
        await repo.create(
          apptMap(
            id: 'r2',
            userId: 'u2',
            when: DateTime.utc(2030, 6, 25, 14),
            durationMinutes: 60,
            artistId: 'ar1',
          ),
        );
        // Move r2 to 10:00–11:00 → overlaps r1's [09:00, 11:00) → null.
        expect(
          await repo.update('r2', {
            'appointmentDate': DateTime.utc(2030, 6, 25, 10).toIso8601String(),
            'endsAt': DateTime.utc(2030, 6, 25, 11).toIso8601String(),
          }),
          isNull,
        );
        // A non-overlapping move (12:00–13:00) succeeds.
        expect(
          await repo.update('r2', {
            'appointmentDate': DateTime.utc(2030, 6, 25, 12).toIso8601String(),
            'endsAt': DateTime.utc(2030, 6, 25, 13).toIso8601String(),
          }),
          isNotNull,
        );
      },
    );
  });

  group('PostgresProviderAuthRepository', () {
    const provPhone = '+2250544556677';
    PostgresProviderAuthRepository repo({int maxAttempts = 5}) =>
        PostgresProviderAuthRepository(
          pool,
          tokens: tokens,
          echoDevCode: true,
          maxAttempts: maxAttempts,
        );

    test(
      'register creates the account (+ link) and a provider session',
      () async {
        final r = repo();
        final reg = await r.register(
          email: 'reg28@test.pro',
          authProvider: 'google',
          googleSub: 'reg-sub-28',
          phoneNumber: provPhone,
          businessName: 'Élégance',
          businessType: 'salon',
          providerId: 'provider1',
        );
        expect(reg.ok, isTrue);
        expect(reg.provider!.providerId, 'provider1');
        expect(reg.tokens!.accessToken, isNotEmpty);

        // Duplicate identity (same email) is rejected.
        expect(
          (await r.register(
            email: 'reg28@test.pro',
            authProvider: 'google',
            googleSub: 'reg-sub-28b',
            phoneNumber: provPhone,
            businessName: 'X',
            businessType: 'salon',
          )).error,
          'provider_exists',
        );

        // The session registration hands back is a provider's
        // (the phone sign-in that used to be checked here is gone — B8.5).
        expect(
          tokens.verifyAccessToken(reg.tokens!.accessToken)!.payload,
          containsPair('role', 'provider'),
        );
        expect(
          (await r.accountById(reg.provider!.id))!.providerId,
          'provider1',
        );
      },
    );

    test(
      'refresh rotates; replaying a rotated token revokes the family',
      () async {
        final r = repo();
        final reg = await r.register(
          email: 'reg29@test.pro',
          authProvider: 'google',
          googleSub: 'reg-sub-29',
          phoneNumber: provPhone,
          businessName: 'Élégance',
          businessType: 'salon',
        );
        final first = reg.tokens!;

        final rotated = await r.refresh(first.refreshToken);
        expect(rotated.ok, isTrue);

        // Past the 30 s grace — inside it a replay gets a sibling (the
        // `refresh exchange` group below).
        await rotatedAgo(
          'provider_refresh_tokens',
          first.refreshToken,
          kRefreshReuseGrace + const Duration(seconds: 1),
        );
        final reuse = await r.refresh(first.refreshToken);
        expect(reuse.error, 'refresh_reused');
        expect(
          (await r.refresh(rotated.tokens!.refreshToken)).error,
          'refresh_invalid',
        );
      },
    );

    test('submitKyc persists kyc_docs + pending; survives re-read', () async {
      final r = repo();
      final reg = await r.register(
        email: 'reg31@test.pro',
        authProvider: 'google',
        googleSub: 'reg-sub-31',
        phoneNumber: provPhone,
        businessName: 'X',
        businessType: 'salon',
      );
      final id = reg.provider!.id;

      final updated = (await r.submitKyc(id, [
        {
          'type': 'idCard',
          'fileName': 'id.jpg',
          'key': 'kyc/$id/a.jpg',
          'submittedAt': '2030-06-26T09:00:00.000Z',
        },
      ])).account;
      expect(updated!.verificationStatus, 'pending');
      expect(updated.kycDocs.single['type'], 'idCard');

      final reread = await r.accountById(id);
      expect(reread!.kycDocs.single['key'], 'kyc/$id/a.jpg');
      final unknown = await r.submitKyc('nope', const []);
      expect(unknown.account, isNull);
      expect(unknown.refused, isFalse);
    });

    // B0.22 §3.2 — the compare under the row lock, the same contract as the
    // in-memory twin (kyc_test.dart). docs/design/pro-deletion-erase-gaps.md
    group('submitKyc — the twin contract', () {
      var n = 0;
      kycWriteContract(
        repo: repo,
        account: (r) async => (await r.register(
          email: 'kycw${++n}@test.pro',
          authProvider: 'google',
          googleSub: 'kycw-sub-$n',
          phoneNumber: provPhone,
          businessName: 'X',
          businessType: 'salon',
        )).provider!.id,
      );

      test('the lock reads the OLD string form too: a pass-through key '
          'stored that way is still stored', () async {
        final r = repo();
        final id = (await r.register(
          email: 'kycw-legacy@test.pro',
          authProvider: 'google',
          googleSub: 'kycw-sub-legacy',
          phoneNumber: provPhone,
          businessName: 'X',
          businessType: 'salon',
        )).provider!.id;
        final a = 'kyc/$id/a.jpg';
        await pool.execute(
          Sql.named(
            'UPDATE provider_users SET kyc_docs = to_jsonb(@t::text) '
            'WHERE id = @id',
          ),
          parameters: {
            'id': id,
            't': jsonEncode([
              {'type': 'idCard', 'key': a},
            ]),
          },
        );
        final w = await r.submitKyc(
          id,
          [
            {'type': 'idCard', 'key': a},
          ],
          passThrough: {a},
        );
        expect(w.refused, isFalse);
        expect(w.lockedKeys, [a]);
      });

      // The contract above runs one call at a time, so it cannot tell the
      // lock from its absence. Here a concurrent winner holds the row,
      // uncommitted, while the submit starts. With `FOR UPDATE` the submit's
      // read waits and then sees the winner's list: refused. Without it, the
      // read sees the old list at once, the UPDATE waits behind the winner,
      // and then writes k1 back — the row pointing at a deleted object.
      test('the row lock is real: a submit started while a concurrent write '
          'holds the row waits for it, then is refused', () async {
        final r = repo();
        final id = (await r.register(
          email: 'kycw-lock@test.pro',
          authProvider: 'google',
          googleSub: 'kycw-sub-lock',
          phoneNumber: provPhone,
          businessName: 'X',
          businessType: 'salon',
        )).provider!.id;
        Map<String, dynamic> doc(String key) => {
          'type': 'idCard',
          'key': key,
          'submittedAt': '2030-06-26T09:00:00.000Z',
        };
        final k1 = 'kyc/$id/k1.jpg';
        final k2 = 'kyc/$id/k2.jpg';
        final kx = 'kyc/$id/kx.jpg';
        await r.submitKyc(id, [doc(k1)]);

        // The winner and the watcher on a pool of their own, so neither
        // waits behind the submit's connection.
        final side = createPool(url);
        addTearDown(side.close);
        late Future<KycWrite> loser;
        await side.runTx((tx) async {
          final holder =
              (await tx.execute('SELECT pg_backend_pid()')).first.first! as int;
          await tx.execute(
            Sql.named(
              'UPDATE provider_users SET kyc_docs = @docs:jsonb WHERE id = @id',
            ),
            parameters: {
              'id': id,
              'docs': [doc(kx)],
            },
          );
          // Some session waits on the winner: the submit, at its locked
          // read (with the lock) or at its UPDATE (without it).
          Future<bool> submitWaits() async =>
              (await side.execute(
                'SELECT count(*)::int FROM pg_stat_activity '
                'WHERE $holder = ANY(pg_blocking_pids(pid))',
              )).first.first! !=
              0;

          loser = r.submitKyc(id, [doc(k1), doc(k2)], passThrough: {k1});
          final deadline = DateTime.now().add(const Duration(seconds: 10));
          while (!await submitWaits()) {
            if (DateTime.now().isAfter(deadline)) {
              loser.ignore();
              fail('the submit never waited on the winner\'s row');
            }
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
        });

        final w = await loser;
        expect(
          w.refused,
          isTrue,
          reason: 'k1 left the row while the submit waited for it',
        );
        expect(w.lockedKeys, [kx], reason: 'the winner\'s committed list');
        expect(kycKeysOf((await r.accountById(id))!.kycDocs), [
          kx,
        ], reason: 'the winner\'s row stands');
      });
    });

    // docs/design/admin-kyc-queue-submitted.md §4.2 — the SQL twin of
    // `ProviderAccount.awaitsKycReview` + `kycSubmittedAt`.
    test('listKycQueue: pending WITH documents only, oldest submission first; '
        'odd rows neither listed first nor able to break the query', () async {
      final r = repo();
      var n = 0;
      Future<String> account() async => (await r.register(
        email: 'q${++n}@test.pro',
        authProvider: 'google',
        googleSub: 'q-sub-$n',
        phoneNumber: provPhone,
        businessName: 'Q$n',
        businessType: 'salon',
      )).provider!.id;
      Future<void> stamped(String id, String stamp) => r.submitKyc(id, [
        {'type': 'idCard', 'key': 'kyc/$id/a.jpg', 'submittedAt': stamp},
      ]);

      await account(); // never submitted: `pending`, `[]`
      await r.createMemberAccount(
        email: 'qmember@test.pro',
        authProvider: 'google',
        googleSub: 'q-sub-member',
      );
      final later = await account();
      final earlier = await account();
      final unstamped = await account();
      final odd = await account();
      final verified = await account();
      // Two stamps in the same second: the fraction decides.
      await stamped(later, '2030-01-01T09:00:00.500Z');
      await stamped(earlier, '2030-01-01T09:00:00.100Z');
      // Stamps no writer produces: listed, last, and never cast. Postgres
      // would ACCEPT 'yesterday' (a special timestamp input) where Dart
      // refuses it — the backends would disagree — and would THROW on
      // 'not a date', failing the whole queue.
      await r.submitKyc(unstamped, [
        {
          'type': 'idCard',
          'key': 'kyc/$unstamped/a.jpg',
          'submittedAt': 'yesterday',
        },
        {
          'type': 'selfie',
          'key': 'kyc/$unstamped/b.jpg',
          'submittedAt': 'not a date',
        },
      ]);
      // kyc_docs that is not an array at all: not listed, no error.
      await pool.execute(
        Sql.named(
          "UPDATE provider_users SET kyc_docs = '{\"x\": 1}'::jsonb "
          'WHERE id = @id',
        ),
        parameters: {'id': odd},
      );
      await stamped(verified, '2029-01-01T00:00:00.000Z');
      await r.setVerification(verified, status: 'verified');

      // The form every submission had before this change, and old revisions
      // write until the deploy completes: a jsonb STRING holding the list's
      // JSON. A valid one is in the queue; invalid JSON and an old-style
      // empty `"[]"` (the demo reset) are not, and break nothing.
      Future<void> legacy(String id, String text) => pool.execute(
        Sql.named(
          'UPDATE provider_users SET kyc_docs = to_jsonb(@t::text) '
          'WHERE id = @id',
        ),
        parameters: {'id': id, 't': text},
      );
      final old = await account();
      await legacy(
        old,
        jsonEncode([
          {
            'type': 'idCard',
            'key': 'kyc/$old/a.jpg',
            'submittedAt': '2030-01-01T08:00:00.000Z',
          },
        ]),
      );
      await legacy(await account(), 'not json [');
      await legacy(await account(), '[]');

      // New writes are real arrays now.
      final types = await pool.execute(
        Sql.named(
          'SELECT jsonb_typeof(kyc_docs) FROM provider_users '
          'WHERE id = @id',
        ),
        parameters: {'id': later},
      );
      expect(types.first[0], 'array');
      expect(
        (await r.accountById(old))!.kycDocs.single['key'],
        'kyc/$old/a.jpg',
      );
      // B0.18's salon validation counts the owner's documents (`kycDocCount`)
      // through accountsByIds, not accountById: the same decoder must read
      // the legacy string, the new array, and a non-array as none.
      final byIds = await r.accountsByIds([old, later, odd]);
      expect(byIds[old]!.kycDocs.single['key'], 'kyc/$old/a.jpg');
      expect(byIds[later]!.kycDocs.single['key'], 'kyc/$later/a.jpg');
      expect(byIds[odd]!.kycDocs, isEmpty);

      final all = await r.listKycQueue();
      expect(all.items.map((a) => a.id), [old, earlier, later, unstamped]);
      expect(all.total, 4);

      final p1 = await r.listKycQueue(pageSize: 3);
      final p2 = await r.listKycQueue(page: 2, pageSize: 3);
      expect(p1.items.map((a) => a.id), [old, earlier, later]);
      expect(p2.items.map((a) => a.id), [unstamped]);
      expect(p2.total, 4);

      // The demo reset's empty `pending` leaves it.
      await r.submitKyc(earlier, const []);
      expect((await r.listKycQueue()).items.map((a) => a.id), [
        old,
        later,
        unstamped,
      ]);
    });
  });

  group('PostgresProvidersRepository', () {
    /// Delete a salon this suite created, on the way out.
    ///
    /// **`providers` is the one table `setUp` deliberately does NOT truncate**
    /// — the seeded demo salons have to survive, because sibling tests read
    /// `provider1` by id and assert on the seeded ordering. So anything
    /// `createSalon` writes here lives forever unless the test removes it, and
    /// six such rows had accumulated in a local database before this was
    /// noticed.
    void deleteOnTearDown(String id) => addTearDown(
      () => pool.execute(
        Sql.named('DELETE FROM providers WHERE id = @id'),
        parameters: {'id': id},
      ),
    );

    test('createSalon persists a hidden draft; linkProvider attaches it '
        '(pro-salon-lifecycle.md)', () async {
      final repo = PostgresProvidersRepository(pool);
      final before = (await repo.query()).length;
      final salon = await repo.createSalon(
        name: 'Salon Test Lifecycle',
        category: 'salon',
        phoneNumber: '+2250700000042',
        address: 'Rue du Test',
      );
      final id = salon['id'] as String;
      deleteOnTearDown(id);
      expect(salon['status'], 'draft');
      // Hidden from discovery (T51)…
      expect((await repo.query()).length, before);
      // …readable by id, and by slug at repo level (the route gates it).
      expect((await repo.byId(id))?['name'], 'Salon Test Lifecycle');
      // **The slug is read back from the document, never guessed.**
      //
      // This asserted `bySlug('salon-test-lifecycle')` for a long time, and
      // that is only correct against an EMPTY providers table. `slug` carries a
      // unique index, so `createSalon` suffixes on collision — the second run
      // against the same database creates `salon-test-lifecycle-2`, while
      // `bySlug('salon-test-lifecycle')` keeps returning the row the FIRST run
      // left behind. The test therefore passed exactly once per database and
      // failed on every run after, which reads like flakiness and is not: the
      // repository was behaving correctly and the assertion was wrong.
      //
      // CI never saw it because every CI run starts from a fresh database, so
      // the assertion always met an empty `providers` table. (This said CI
      // runs with no `DATABASE_URL`; it has always set one —
      // docs/design/appointment-twin-update.md §2.5.) Only a developer with a
      // local database ever ran it twice.
      expect((await repo.bySlug(salon['slug'] as String))?['id'], id);

      // Publish → discoverable.
      await repo.setStatus(id, 'active');
      expect((await repo.query()).any((x) => x['id'] == id), isTrue);

      // linkProvider round-trip on the auth side.
      final auth = PostgresProviderAuthRepository(
        pool,
        tokens: TokenService(secret: 'test-secret'),
        echoDevCode: true,
      );
      final reg = await auth.register(
        businessName: 'Salon Test Lifecycle',
        businessType: 'salon',
        phoneNumber: '+2250700000042',
        email: 'lifecycle@salon.test',
        authProvider: 'google',
        googleSub: 'sub-lifecycle',
      );
      expect(reg.ok, isTrue);
      expect(reg.provider!.providerId, isNull);
      await auth.linkProvider(reg.provider!.id, id);
      expect((await auth.accountById(reg.provider!.id))?.providerId, id);
    });

    test(
      'two salons of the same name get distinct slugs, each addressable',
      () async {
        // The behaviour that made the bug above look like flakiness, and which
        // nothing exercised on purpose. `slug` carries a unique index
        // (`providers_slug_idx`), so `createSalon` walks `-2`, `-3`, … until it
        // finds a free one. Two salons genuinely may share a name — « Chez Awa »
        // is not reserved to whoever registered first — so the suffix is product
        // behaviour, not a workaround, and it deserves a test that says so.
        final repo = PostgresProvidersRepository(pool);
        const name = 'Salon Slug Collision';
        const base = 'salon-slug-collision';

        final first = await repo.createSalon(
          name: name,
          category: 'salon',
          phoneNumber: '+2250700000043',
        );
        deleteOnTearDown(first['id'] as String);
        final second = await repo.createSalon(
          name: name,
          category: 'salon',
          phoneNumber: '+2250700000044',
        );
        deleteOnTearDown(second['id'] as String);

        // Asserted as "shares the base, differs overall" rather than as the
        // literal `$base-2`: on a database where an earlier row already holds
        // the base, these are `-2` and `-3`. Pinning the exact suffix would
        // reintroduce the very assumption this file just stopped making.
        expect(first['slug'], startsWith(base));
        expect(second['slug'], startsWith(base));
        expect(second['slug'], isNot(first['slug']));

        // Each resolves to ITS OWN row — the property the old assertion meant to
        // check and could not, because it guessed the slug instead of reading it.
        expect(
          (await repo.bySlug(first['slug'] as String))?['id'],
          first['id'],
        );
        expect(
          (await repo.bySlug(second['slug'] as String))?['id'],
          second['id'],
        );
      },
    );

    test('query returns seeded providers sorted by rating desc', () async {
      final repo = PostgresProvidersRepository(pool);
      final all = await repo.query();
      expect(all, isNotEmpty);
      for (var i = 1; i < all.length; i++) {
        expect(
          (all[i - 1]['rating'] as num) >= (all[i]['rating'] as num),
          isTrue,
        );
      }
    });

    test('filters by category and resolves byId', () async {
      final repo = PostgresProvidersRepository(pool);
      final barbers = await repo.query(category: 'barber');
      expect(barbers, isNotEmpty);
      expect(barbers.every((p) => p['category'] == 'barber'), isTrue);
      expect((await repo.byId('provider1'))?['id'], 'provider1');
      expect(await repo.byId('nope'), isNull);
    });

    test(
      'byId assembles services + availability from the normalized tables',
      () async {
        final p = await PostgresProvidersRepository(pool).byId('provider1');
        expect(p, isNotNull);

        final services = p!['services'] as List;
        expect(services, isNotEmpty);
        final svc = (services.first as Map).cast<String, dynamic>();
        expect(svc['providerId'], 'provider1');
        expect(svc.containsKey('active'), isTrue); // normalized flag present

        final avail = (p['availability'] as Map).cast<String, dynamic>();
        expect(avail['providerId'], 'provider1');
        expect(avail.containsKey('bufferMinutes'), isTrue);
        expect(avail['weeklySchedule'], isA<Map<dynamic, dynamic>>());
      },
    );

    test(
      'the backfill stripped services/availability from the providers doc',
      () async {
        final rows = await pool.execute(
          Sql.named('SELECT data FROM providers WHERE id = @id'),
          parameters: {'id': 'provider1'},
        );
        final data = rows.first.toColumnMap()['data'];
        final doc = data is String
            ? jsonDecode(data) as Map<String, dynamic>
            : Map<String, dynamic>.from(data as Map);
        expect(doc.containsKey('services'), isFalse);
        expect(doc.containsKey('availability'), isFalse);
      },
    );

    test(
      'query assembles the catalogue for every provider (no N+1 gaps)',
      () async {
        final all = await PostgresProvidersRepository(pool).query();
        expect(all, isNotEmpty);
        expect(
          all.every(
            (p) => p.containsKey('services') && p.containsKey('availability'),
          ),
          isTrue,
        );
      },
    );

    // Writes mutate provider3, kept last so the read assertions above (which
    // use provider1) are unaffected.
    test('addService / updateService / deleteService persist', () async {
      final repo = PostgresProvidersRepository(pool);
      final created = await repo.addService('provider3', {
        'id': 'svc_pr2_1',
        'name': 'Test',
        'description': '',
        'price': 5000.0,
        'priceMax': null,
        'durationMinutes': 30,
        'durationVariants': const <String, dynamic>{},
        'artistIds': const <String>[],
        'active': true,
      });
      expect(created, isNotNull);
      expect(created!['providerId'], 'provider3');

      final p = await repo.byId('provider3');
      expect(
        (p!['services'] as List).any((s) => s['id'] == 'svc_pr2_1'),
        isTrue,
      );

      final upd = await repo.updateService('provider3', 'svc_pr2_1', {
        'price': 6000.0,
        'active': false,
      });
      expect(upd!['price'], 6000);
      expect(upd['active'], false);

      expect(await repo.deleteService('provider3', 'svc_pr2_1'), isTrue);
      expect(await repo.deleteService('provider3', 'svc_pr2_1'), isFalse);
    });

    test('replaceAvailability replaces wholesale', () async {
      final repo = PostgresProvidersRepository(pool);
      final saved = await repo.replaceAvailability('provider3', {
        'providerId': 'provider3',
        'weeklySchedule': {
          '0': [
            {
              'startTime': '2024-01-01T08:00:00.000Z',
              'endTime': '2024-01-01T12:00:00.000Z',
              'isAvailable': true,
            },
          ],
        },
        'breaks': const <String, dynamic>{},
        'blockedDates': const ['2030-12-25T00:00:00.000Z'],
        'bufferMinutes': 25,
      });
      expect(saved!['bufferMinutes'], 25);

      final avail = (await repo.byId('provider3'))!['availability'] as Map;
      expect(avail['bufferMinutes'], 25);
      expect((avail['weeklySchedule'] as Map)['0'], isNotEmpty);
      expect((avail['blockedDates'] as List).length, 1);
    });

    test('a blocked date is the SALON calendar day, not the UTC one', () async {
      // `provider_blocked_dates.blocked_date` is a `date` column, and the write
      // took `(d as String).split('T').first` — the UTC calendar date of what
      // the client sent. The client sends SALON midnight, so for any salon east
      // of Greenwich that instant belongs to the PREVIOUS UTC day:
      //
      //   Lagos (UTC+1), blocking the 15th
      //     client sends  2026-03-14T23:00:00.000Z
      //     split('T')    2026-03-14        ← the pro blocked the 15th
      //     read back     2026-03-14T00:00Z → salon day 14. Wrong day, closed.
      //
      // Latent only because every seeded city is Africa/Abidjan (UTC+0). A14e
      // writes these in BULK, which is why this is fixed ahead of it.
      final repo = PostgresProvidersRepository(pool);
      // `providers.data` is jsonb holding a JSON *string* (the doc is
      // jsonEncode-d into it), so `jsonb_set` cannot path into it — read,
      // decode, set, re-encode, exactly as the repository's own writes do.
      final row = await pool.execute(
        Sql.named('SELECT data FROM providers WHERE id = @pid'),
        parameters: {'pid': 'provider3'},
      );
      final raw = row.first.toColumnMap()['data'];
      final doc =
          (raw is String ? jsonDecode(raw) : jsonDecode(jsonEncode(raw)))
              as Map<String, dynamic>;
      doc['timezone'] = 'Africa/Lagos';
      await pool.execute(
        Sql.named('UPDATE providers SET data = @data:jsonb WHERE id = @pid'),
        parameters: {'pid': 'provider3', 'data': jsonEncode(doc)},
      );

      // Salon midnight, 15 March 2026, in Lagos = 14 March 23:00 UTC.
      const salonMidnightUtc = '2026-03-14T23:00:00.000Z';
      await repo.replaceAvailability('provider3', {
        'providerId': 'provider3',
        'weeklySchedule': const <String, dynamic>{},
        'breaks': const <String, dynamic>{},
        'blockedDates': const [salonMidnightUtc],
        'bufferMinutes': 0,
      });

      final avail = (await repo.byId('provider3'))!['availability'] as Map;
      final stored = (avail['blockedDates'] as List).single as String;

      // What the client will make of it: the same conversion every reader
      // already does (mock_appointment_service.dart, mock_provider_service.dart
      // and slot_service.dart all compare through salonWallClock).
      final asSalonDay = salonWallClock(DateTime.parse(stored), 'Africa/Lagos');
      expect(
        asSalonDay.day,
        15,
        reason:
            'the pro blocked 15 March; a UTC-derived date closes 14 March '
            'instead — one day early, silently, on every salon east of UTC',
      );
      expect(asSalonDay.month, 3);
      expect(asSalonDay.year, 2026);
    });

    test('addArtist / updateArtist / deleteArtist persist into data', () async {
      final repo = PostgresProvidersRepository(pool);
      final created = await repo.addArtist('provider3', {
        'id': 'artist_pr3_1',
        'name': 'Awa',
        'specialization': 'Tresses',
        'imageUrl': null,
        'providerId': 'provider3',
        'rating': null,
        'reviewCount': null,
        'workingHours': const <String, dynamic>{},
      });
      expect(created!['name'], 'Awa');
      expect(
        ((await repo.byId('provider3'))!['artists'] as List).any(
          (a) => a['id'] == 'artist_pr3_1',
        ),
        isTrue,
      );

      final upd = await repo.updateArtist('provider3', 'artist_pr3_1', {
        'name': 'Awa K.',
      });
      expect(upd!['name'], 'Awa K.');
      expect(
        await repo.updateArtist('provider3', 'nope', {'name': 'X'}),
        isNull,
      );

      expect(await repo.deleteArtist('provider3', 'artist_pr3_1'), isTrue);
      expect(await repo.deleteArtist('provider3', 'artist_pr3_1'), isFalse);
    });

    test('updateGallery persists into data and survives re-read', () async {
      final repo = PostgresProvidersRepository(pool);
      final saved = await repo.updateGallery('provider3', [
        'https://cdn/p3-a.jpg',
        'https://cdn/p3-b.jpg',
      ]);
      expect(saved, ['https://cdn/p3-a.jpg', 'https://cdn/p3-b.jpg']);

      final urls = (await repo.byId('provider3'))!['imageUrls'] as List;
      expect(urls, ['https://cdn/p3-a.jpg', 'https://cdn/p3-b.jpg']);

      expect(await repo.updateGallery('nope', const []), isNull);
    });

    // What the salon card stands on (web-swiss-cards.md §3). `GET /providers`
    // reads through `query()` and the favourites through `byIds()`, each with
    // its own SELECT, so the test above, which reads by id, says nothing about
    // either. A route test over a mocked repository cannot see a SELECT at all.
    test('query and byIds both carry the gallery and the logo', () async {
      final repo = PostgresProvidersRepository(pool);
      const gallery = ['https://cdn/p3-cover.jpg', 'https://cdn/p3-room.jpg'];
      const logo = 'https://cdn/p3-logo.png';
      await repo.updateGallery('provider3', gallery);
      await repo.updateProfile('provider3', {'logoUrl': logo});

      final listed = (await repo.query()).singleWhere(
        (p) => p['id'] == 'provider3',
      );
      expect(listed['imageUrls'], gallery, reason: 'query: imageUrls');
      expect(listed['logoUrl'], logo, reason: 'query: logoUrl');

      final hydrated = (await repo.byIds(['provider3'])).single;
      expect(hydrated['imageUrls'], gallery, reason: 'byIds: imageUrls');
      expect(hydrated['logoUrl'], logo, reason: 'byIds: logoUrl');
    });

    test(
      'updateBeforeAfters persists into data and survives re-read',
      () async {
        final repo = PostgresProvidersRepository(pool);
        final saved = await repo.updateBeforeAfters('provider3', [
          {
            'before': 'https://cdn/b.jpg',
            'after': 'https://cdn/a.jpg',
            'caption': 'Tresses',
          },
        ]);
        expect(saved!.single['after'], 'https://cdn/a.jpg');

        final pairs = (await repo.byId('provider3'))!['beforeAfters'] as List;
        expect((pairs.single as Map)['caption'], 'Tresses');

        expect(await repo.updateBeforeAfters('nope', const []), isNull);
      },
    );

    test(
      'updateDepositPolicy persists into data and survives re-read',
      () async {
        final repo = PostgresProvidersRepository(pool);
        final saved = await repo.updateDepositPolicy('provider3', {
          'depositRequired': true,
          'depositPercentage': 0.35,
          'cancellationWindowHours': 48,
          'depositMobileMoneyOperator': 'wave',
          'depositMobileMoneyNumber': '+2250700000000',
        });
        expect(saved!['depositRequired'], true);

        final p = (await repo.byId('provider3'))!;
        expect(p['depositRequired'], true);
        expect(p['depositPercentage'], 0.35);
        expect(p['cancellationWindowHours'], 48);
        expect(p['depositMobileMoneyOperator'], 'wave');

        expect(await repo.updateDepositPolicy('nope', const {}), isNull);
      },
    );

    // B0.22 §3.1 and §5 (docs/design/pro-deletion-erase-gaps.md): the erased
    // owner's pin is two JSON nulls in `data` — no column, no migration —
    // and writing them leaves the synced `address` column alone.
    test('updateProfile with a null pin stores JSON nulls and leaves the '
        'address column untouched', () async {
      final repo = PostgresProvidersRepository(pool);
      final salon = await repo.createSalon(
        name: 'Salon B022 Pin',
        category: 'salon',
        phoneNumber: '+2250700002201',
        address: 'Rue des Jardins',
      );
      final id = salon['id'] as String;
      deleteOnTearDown(id);

      // The read a production check must use. `data` is stored as a jsonb
      // STRING whose text is the document: `updateProfile` hands
      // `jsonEncode(data)` to `@data:jsonb`, which encodes it again (the
      // double encoding `submitKyc`'s comment describes for `kyc_docs`). So
      // `data->'latitude'` reads SQL NULL on every runtime-written salon,
      // erased or not. Read through the scalar, the pin is a number before
      // and a JSON null after.
      Future<({String? form, String? naive, String? pin})> readBack() async {
        final r = (await pool.execute(
          Sql.named(
            'SELECT jsonb_typeof(data) AS form, '
            "jsonb_typeof(data -> 'latitude') AS naive, "
            'jsonb_typeof((CASE jsonb_typeof(data) '
            "WHEN 'string' THEN (data #>> '{}')::jsonb ELSE data END) "
            "-> 'latitude') AS pin "
            'FROM providers WHERE id = @id',
          ),
          parameters: {'id': id},
        )).single.toColumnMap();
        return (
          form: r['form'] as String?,
          naive: r['naive'] as String?,
          pin: r['pin'] as String?,
        );
      }

      await repo.updateProfile(id, {'latitude': 5.35, 'longitude': -3.99});
      expect((await repo.byId(id))!['latitude'], 5.35, reason: 'setup');
      final before = await readBack();
      expect(
        before.form,
        'string',
        reason:
            'the stored form a read-back must decode; if this turns '
            'red, the double encoding was fixed — update the read-back',
      );
      expect(
        before.naive,
        isNull,
        reason: "data->'latitude' cannot see a pin on this form",
      );
      expect(before.pin, 'number', reason: 'the read-back sees the pin');

      await repo.updateProfile(id, {'latitude': null, 'longitude': null});
      expect(
        (await readBack()).pin,
        'null',
        reason: 'the read-back sees the erased pin: a JSON null',
      );

      final row = (await pool.execute(
        Sql.named('SELECT data, address FROM providers WHERE id = @id'),
        parameters: {'id': id},
      )).single.toColumnMap();
      final raw = row['data'];
      final data = Map<String, dynamic>.from(
        (raw is String ? jsonDecode(raw) : raw) as Map,
      );
      expect(data.containsKey('latitude'), isTrue, reason: 'a stored key');
      expect(data['latitude'], isNull, reason: 'a JSON null, not 0');
      expect(data.containsKey('longitude'), isTrue, reason: 'a stored key');
      expect(data['longitude'], isNull, reason: 'a JSON null, not 0');
      expect(row['address'], 'Rue des Jardins', reason: 'the column');
      final reread = (await repo.byId(id))!;
      expect(reread['latitude'], isNull);
      expect(reread['longitude'], isNull);
      expect(reread['address'], 'Rue des Jardins');
    });

    // docs/design/provider-category-column.md §5.3 (B16.1, decisions
    // 224–226): a profile change reaches every filter that reads a column
    // `updateProfile` keeps. The same contract runs on the in-memory twin
    // (`providers/profile_filters_test.dart`), which filters on the document;
    // only this run can see a column left behind.
    group('updateProfile reaches every filter — the twin contract', () {
      profileFiltersContract(
        repo: () => PostgresProvidersRepository(pool),
        created: deleteOnTearDown,
      );
    });

    // docs/design/consumer-search.md §8 (A4-api, decision 228): what a search
    // finds. The same contract runs on the in-memory twin
    // (`providers/search_test.dart`).
    group('what a search finds — the twin contract', () {
      searchContract(
        repo: () => PostgresProvidersRepository(pool),
        created: deleteOnTearDown,
      );
    });

    // docs/design/demo-reset-restore.md §5.4 (B16.2, decisions 250–252): the
    // demo salon's reset puts the curated catalogue back through
    // `replaceServices`. The same three contracts run on the in-memory twins
    // (`providers/replace_services_test.dart`, `demo/demo_reset_restore_test
    // .dart`); only this run sees the tables `updateProfile` never reaches.
    group('replaceServices — the twin contract', () {
      replaceServicesContract(
        repo: () => PostgresProvidersRepository(pool),
        created: deleteOnTearDown,
        createdAt: (pid) async => {
          for (final r in await pool.execute(
            Sql.named(
              'SELECT id, created_at FROM provider_services '
              'WHERE provider_id = @pid',
            ),
            parameters: {'pid': pid},
          ))
            r.toColumnMap()['id'] as String:
                r.toColumnMap()['created_at'] as DateTime,
        },
      );
    });

    // One row, ever (`CHECK (id = 1)`): emptied around each run. No other
    // test file shares this database's `demo_snapshot` — the purge, admin
    // account and migration tests make databases of their own.
    group('the demo snapshot store — the twin contract', () {
      Future<void> empty() => pool.execute('DELETE FROM demo_snapshot');
      setUp(empty);
      tearDown(empty);
      demoSnapshotContract(repo: () => PostgresDemoSnapshotRepository(pool));
    });

    group('the demo reset restores the curated salon — the twin contract', () {
      Future<void> empty() => pool.execute('DELETE FROM demo_snapshot');
      setUpAll(empty);
      tearDownAll(empty);
      demoResetRestoreContract(
        providers: () => PostgresProvidersRepository(pool),
        snapshots: () => PostgresDemoSnapshotRepository(pool),
        created: deleteOnTearDown,
        ratingColumn: (id) async =>
            ((await pool.execute(
                      Sql.named('SELECT rating FROM providers WHERE id = @id'),
                      parameters: {'id': id},
                    )).first.toColumnMap()['rating']
                    as num)
                .toDouble(),
      );
    });

    // docs/design/consumer-search.md §3 (A4-api): the in-memory twin folds
    // with a table copied from this database's `unaccent()`
    // (tool/search_fold_table.dart). These two hold it to the database CI
    // runs, so a table that drifts — or a PostgreSQL that changes its rules —
    // fails here rather than making the twins disagree quietly.
    // The contract's order case depends on where Postgres stores the rows,
    // so it may pass without the tiebreak (it did, under mutation). Rows of
    // the test's own, out of id order, sorted by the repository's own
    // ORDER BY: without the id, a sort of ties keeps them as they came;
    // without `COLLATE "C"`, en_US puts « a » before « B ».
    test('kProviderDiscoveryOrder ends on the id, in byte order', () async {
      final rows = await pool.execute(
        "SELECT id FROM (VALUES ('b', false, 4.5::float8), "
        "('a', false, 4.5::float8), ('x', true, 1.0::float8), "
        "('B', false, 4.5::float8)) AS providers(id, featured, rating) "
        'ORDER BY $kProviderDiscoveryOrder',
      );
      expect([for (final r in rows) r[0]], ['x', 'B', 'a', 'b']);
      expect(['b', 'a', 'B']..sort(), [
        'B',
        'a',
        'b',
      ], reason: 'control: the in-memory twin sorts ids the same way');
    });

    // docs/design/admin-salons-list-owner.md §3.3. The same trap as above:
    // salons created through the repository arrive in id order, so a test
    // that only creates and lists may pass without the tiebreak. Rows of the
    // test's own, out of id order: without the id, a sort of ties keeps them
    // as they came; ascending, the three come back reversed. The `COLLATE
    // "C"` half cannot go red here on a database that already orders text in
    // byte order (CI's cluster is C.UTF-8): the next test gives the ids a
    // collation of their own for that.
    test('kProviderAdminListOrder: the rating, then the id in byte order, '
        'both descending', () async {
      final rows = await pool.execute(
        "SELECT id FROM (VALUES ('a', 4.5::float8), ('b', 4.5::float8), "
        "('x', 1.0::float8), ('B', 4.5::float8), ('z', 5.0::float8)) "
        'AS providers(id, rating) '
        'ORDER BY $kProviderAdminListOrder',
      );
      expect([for (final r in rows) r[0]], ['z', 'b', 'a', 'B', 'x']);
      expect(['a', 'b', 'B']..sort((x, y) => y.compareTo(x)), [
        'b',
        'a',
        'B',
      ], reason: 'control: the in-memory twin sorts ids the same way');
    });

    test('kProviderAdminListOrder: byte order whatever the column\'s own '
        'collation', () async {
      const icu = 'en-x-icu';
      final has = await pool.execute(
        Sql.named('SELECT 1 FROM pg_collation WHERE collname = @c'),
        parameters: {'c': icu},
      );
      if (has.isEmpty) {
        markTestSkipped('this PostgreSQL has no ICU collation « $icu »');
        return;
      }
      // The ids carry an ICU collation, as a column created under en_US
      // would: there « B » sorts after « b ».
      const rows =
          '(SELECT v.id COLLATE "$icu" AS id, v.rating FROM (VALUES '
          "('a', 4.5::float8), ('b', 4.5::float8), ('x', 1.0::float8), "
          "('B', 4.5::float8), ('z', 5.0::float8)) AS v(id, rating)) "
          'AS providers';
      final ordered = await pool.execute(
        'SELECT id FROM $rows ORDER BY $kProviderAdminListOrder',
      );
      expect([for (final r in ordered) r[0]], ['z', 'b', 'a', 'B', 'x']);
      final withoutC = await pool.execute(
        'SELECT id FROM $rows ORDER BY rating DESC, id DESC',
      );
      expect(
        [for (final r in withoutC) r[0]],
        ['z', 'B', 'b', 'a', 'x'],
        reason: 'control: without COLLATE "C" this column sorts otherwise',
      );
    });

    group('the admin list\'s order — the twin contract', () {
      adminListOrderContract(
        providers: () => PostgresProvidersRepository(pool),
        created: deleteOnTearDown,
      );
    });

    test('kUnaccentFold is unaccent(), entry for entry, over every '
        'code point', () async {
      final rows = await pool.execute(
        'SELECT n, unaccent(chr(n)) FROM generate_series(1, 1114111) n '
        'WHERE n NOT BETWEEN 55296 AND 57343 AND unaccent(chr(n)) <> chr(n)',
      );
      final database = {
        for (final row in rows) row[0]! as int: row[1]! as String,
      };
      expect(database.length, greaterThan(1000), reason: 'control: a table');
      expect(kUnaccentFold, equals(database));
    });

    // The lower-case half. Over the whole BMP, Dart's `toLowerCase` leaves
    // 186 characters upper case that this database lower-cases (PostgreSQL
    // 16.14, read 2026-11-25): Cherokee, Georgian Mtavruli, Latin
    // Extended-D, a few Cyrillic and Coptic letters. None is a letter of
    // French or of the Latin alphabets of Côte d'Ivoire's languages (ɛ, ɔ, ŋ
    // and their capitals are in the ranges below, and agree). So the sweep
    // covers the scripts a salon's name is written in, and that limit is
    // the in-memory twin's only: it never serves production.
    test('searchableText is the SQL on every character of Latin, its '
        'accents, white space, punctuation and full-width forms', () async {
      final rows = await pool.execute(
        Sql.named(
          'SELECT n, lower(unaccent(regexp_replace(chr(n), '
          "CAST(@spaces AS text), ' ', 'g'))) FROM ("
          'SELECT generate_series(9, 13) n ' // tab … carriage return
          'UNION ALL SELECT generate_series(32, 879) ' // Basic Latin … marks
          'UNION ALL SELECT generate_series(7680, 7935) ' // Latin Ext. Add.
          'UNION ALL SELECT generate_series(8192, 8303) ' // Gen. Punctuation
          'UNION ALL SELECT unnest(ARRAY[5760, 12288, 65279]) ' // other spaces
          'UNION ALL SELECT generate_series(65280, 65519)) c', // full-width
        ),
        parameters: {'spaces': kSearchSpaces},
      );
      expect(
        rows.length,
        5 + 848 + 256 + 112 + 3 + 240,
        reason: 'control: the ranges',
      );
      final differ = <String>[];
      for (final row in rows) {
        final n = row[0]! as int;
        final folded = searchableText(String.fromCharCode(n));
        if (folded != row[1]) {
          differ.add(
            'U+${n.toRadixString(16).toUpperCase()}: Dart '
            '«$folded», Postgres «${row[1]}»',
          );
        }
      }
      expect(differ, isEmpty, reason: differ.take(20).join('\n'));
    });

    // The order case of the contract cannot place ties out of id order (ids
    // follow creation). Two rows written here, the higher id first: a scan
    // meets it first, and a sort of ties keeps it there unless the ORDER BY
    // that query() really runs ends on the id.
    test(
      'query() ends its order on the id: ties inserted out of id order',
      () async {
        final repo = PostgresProvidersRepository(pool);
        Future<void> insert(String id) async {
          final doc = draftSalonDocument(
            id: id,
            slug: id,
            name: 'Salon Égalité Ordre',
            category: 'salon',
            phoneNumber: '+2250700001799',
          )..['status'] = 'active';
          await pool.execute(
            Sql.named(
              'INSERT INTO providers (id, slug, category, commune, rating, '
              'name, description, address, status, data) VALUES (@id, @id, '
              "'salon', NULL, 0, @name, '', '', 'active', @data:jsonb)",
            ),
            parameters: {
              'id': id,
              'name': doc['name'],
              'data': jsonEncode(doc),
            },
          );
          deleteOnTearDown(id);
        }

        await insert('zz-a4-order-b');
        await insert('zz-a4-order-a');
        expect(
          [for (final p in await repo.query(q: 'egalite ordre')) p['id']],
          ['zz-a4-order-a', 'zz-a4-order-b'],
        );
      },
    );

    // docs/design/provider-category-column.md §8.2 (B16.1, decision 225):
    // migration 0050's statement, on the forms a salon document takes.
    //
    // ONE connection, one transaction, rolled back at the end: the rows never
    // outlive the test, and no other test file running against this database
    // ever sees them (an unreadable document listed by `query()` would make
    // `_data` throw there). Every row is a `draft` anyway: the column's
    // default is `active`.
    test(
      'kProviderCategoryFromDocument: copies the document\'s text category '
      'in both forms, never a doubtful row, and twice changes nothing',
      () async {
        await pool.withConnection((c) async {
          await c.execute('BEGIN');
          try {
            const asString = 'to_jsonb(CAST(@text AS text))';
            const asObject = 'CAST(@text AS jsonb)';
            Future<void> salon(
              String id,
              String? column,
              String dataSql,
              String text,
            ) => c.execute(
              Sql.named(
                'INSERT INTO providers (id, status, category, data) '
                "VALUES (@id, 'draft', @column, $dataSql)",
              ),
              parameters: {'id': id, 'column': column, 'text': text},
            );
            await salon(
              'b16_str_differs',
              'salon',
              asString,
              '{"category":"barber"}',
            );
            await salon(
              'b16_obj_differs',
              'salon',
              asObject,
              '{"category":"spa"}',
            );
            await salon('b16_match', 'nails', asString, '{"category":"nails"}');
            await salon(
              'b16_null_column',
              null,
              asObject,
              '{"category":"massage"}',
            );
            await salon('b16_no_key', 'barber', asObject, '{"name":"Sans"}');
            await salon('b16_number', 'barber', asObject, '{"category":5}');
            await salon('b16_not_json', 'barber', asString, 'not json');
            await salon('b16_array', 'barber', asString, '[1,2]');

            Future<Map<String, (String?, String)>> rows() async => {
              for (final r in await c.execute(
                'SELECT id, category, data::text AS d FROM providers '
                "WHERE starts_with(id, 'b16_')",
              ))
                r.toColumnMap()['id'] as String: (
                  r.toColumnMap()['category'] as String?,
                  r.toColumnMap()['d'] as String,
                ),
            };
            final before = await rows();
            expect(
              before['b16_str_differs']!.$1,
              'salon',
              reason: '[migration] control: the column starts out different',
            );

            // In this order: a mutation is named by its first red.
            const want = <String, String?>{
              'b16_str_differs': 'barber',
              'b16_obj_differs': 'spa',
              'b16_match': 'nails',
              'b16_null_column': 'massage',
              'b16_no_key': 'barber',
              'b16_number': 'barber',
              'b16_not_json': 'barber',
              'b16_array': 'barber',
            };
            await c.execute(kProviderCategoryFromDocument);
            final after = await rows();
            for (final MapEntry(:key, :value) in want.entries) {
              expect(after[key]!.$1, value, reason: '[migration] $key');
              expect(
                after[key]!.$2,
                before[key]!.$2,
                reason: '[migration] $key: the document was changed',
              );
            }

            await c.execute(kProviderCategoryFromDocument);
            expect(
              await rows(),
              after,
              reason: '[migration] a second run changed something',
            );
          } finally {
            await c.execute('ROLLBACK');
          }
        });
      },
    );
  });

  group('PostgresAuthRepository', () {
    PostgresAuthRepository repo({int maxAttempts = 5}) =>
        PostgresAuthRepository(
          pool,
          tokens: tokens,
          echoDevCode: true,
          maxAttempts: maxAttempts,
        );

    test(
      'verify issues tokens and find-or-creates one user per phone',
      () async {
        final r = repo();
        final v = await r.verifyOtp(
          phone,
          (await r.requestOtp(phone)).devCode!,
        );
        expect(v.ok, isTrue);
        expect(v.user!.phoneNumber, phone);
        final v2 = await r.verifyOtp(
          phone,
          (await r.requestOtp(phone)).devCode!,
        );
        expect(v2.user!.id, v.user!.id);
      },
    );

    test('wrong code decrements then locks out', () async {
      final r = repo(maxAttempts: 2);
      final code = (await r.requestOtp(phone)).devCode!;
      final wrong = code == '111111' ? '222222' : '111111';
      expect((await r.verifyOtp(phone, wrong)).error, 'otp_invalid');
      expect((await r.verifyOtp(phone, wrong)).error, 'otp_locked');
    });

    test(
      'refresh rotates; replaying a rotated token revokes the family',
      () async {
        final r = repo();
        final first = (await r.verifyOtp(
          phone,
          (await r.requestOtp(phone)).devCode!,
        )).tokens!;
        final rotated = await r.refresh(first.refreshToken);
        expect(rotated.ok, isTrue);

        // Past the 30 s grace — inside it a replay gets a sibling (the
        // `refresh exchange` group below).
        await rotatedAgo(
          'refresh_tokens',
          first.refreshToken,
          kRefreshReuseGrace + const Duration(seconds: 1),
        );
        final reuse = await r.refresh(first.refreshToken);
        expect(reuse.error, 'refresh_reused');
        expect(
          (await r.refresh(rotated.tokens!.refreshToken)).error,
          'refresh_invalid',
        );
      },
    );

    test('updateUser + deleteUser', () async {
      final r = repo();
      final user = (await r.verifyOtp(
        phone,
        (await r.requestOtp(phone)).devCode!,
      )).user!;
      expect((await r.updateUser(user.id, name: 'Awa'))!.name, 'Awa');
      expect(await r.deleteUser(user.id), isTrue);
      expect(await r.userById(user.id), isNull);
    });
  });

  // B16.3 (docs/design/account-email-change.md §5.5): the account e-mail
  // contract, on Postgres. Here because this file TRUNCATEs `users` in setUp.
  group('an account\'s e-mail — the twin contract (B16.3)', () {
    accountEmailContract(
      repo: () =>
          PostgresAuthRepository(pool, tokens: tokens, echoDevCode: true),
      // The state a profile edit left before B16.3, and that such accounts
      // keep in production: the address, unproven.
      plant: (_, id, email) async {
        await pool.execute(
          Sql.named(
            'UPDATE users SET email = @e, email_verified = false '
            'WHERE id = @id',
          ),
          parameters: {'e': email, 'id': id},
        );
      },
    );

    test('[race] a holder that proves X after the holder read: email_taken, '
        'rolled back, the code left (§5.3)', () async {
      // The partial unique index is the last guard (§5.3): another account
      // commits X — a Google sign-in creating it, say — after changeEmail read
      // no holder. The UPDATE waits on that row, then fails 23505; the whole
      // transaction rolls back, the code's consumption included.
      final pool2 = createPool(url);
      addTearDown(pool2.close);
      final r = PostgresAuthRepository(pool, tokens: tokens, echoDevCode: true);
      final t = DateTime.now().microsecondsSinceEpoch;
      final a = (await r.loginWithSocial(
        provider: 'google',
        sub: 'race-gA-$t',
        email: 'race-a-$t@b163.test',
        emailVerified: true,
      )).user!;
      final x = 'race-x-$t@b163.test';
      final code = (await r.requestEmailOtp(x)).devCode!;

      final release = Completer<void>();
      final inserted = Completer<void>();
      // A failed premise must not leave this transaction open (see the
      // concurrent group's releaseAtEnd).
      addTearDown(() {
        if (!release.isCompleted) release.complete();
      });
      final other = pool2.runTx((tx) async {
        await tx.execute(
          Sql.named(
            "INSERT INTO users (id, email, email_verified, auth_provider) "
            "VALUES ('race-holder-$t', @e, true, 'google')",
          ),
          parameters: {'e': x},
        );
        inserted.complete();
        await release.future;
      });
      await inserted.future;
      final change = r.changeEmail(a.id, x, code);
      // Wait until the UPDATE is blocked on the other transaction's row.
      var waiting = false;
      for (var i = 0; i < 100 && !waiting; i++) {
        final w = await pool2.execute(
          'SELECT count(*)::int AS n FROM pg_stat_activity '
          "WHERE wait_event_type = 'Lock' "
          "AND query LIKE 'UPDATE users SET email = %'",
        );
        waiting = w.first.toColumnMap()['n'] == 1;
        if (!waiting) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      }
      expect(waiting, isTrue, reason: 'the premise: the UPDATE is waiting');
      release.complete();
      await other;
      final res = await change;
      expect(res.error, 'email_taken', reason: '[race] 23505 → email_taken');
      expect((await r.userById(a.id))!.email, 'race-a-$t@b163.test');
      final v = await r.verifyEmailOtp(x, code);
      expect(v.ok, isTrue, reason: '[race] the code was rolled back, not used');
      expect(v.user!.id, 'race-holder-$t');
    });

    test('scrubEvent strips a real 23505 detail: the address is gone, the '
        'code and the constraint stay (§5.7)', () async {
      const x = 'scrub.b163@b163.test';
      await pool.execute(
        Sql.named("INSERT INTO users (id, email) VALUES ('scrub-1', @e)"),
        parameters: {'e': x},
      );
      Object? thrown;
      try {
        await pool.execute(
          Sql.named("INSERT INTO users (id, email) VALUES ('scrub-2', @e)"),
          parameters: {'e': x.toUpperCase()},
        );
      } on Object catch (e) {
        thrown = e;
      }
      expect(thrown, isA<ServerException>(), reason: 'the index refused it');
      expect(
        thrown.toString(),
        contains(x),
        reason: 'the premise: Postgres names the address in its detail',
      );
      final scrubbed = scrubEvent(
        SentryEvent(
          throwable: thrown,
          exceptions: [
            SentryException(type: 'ServerException', value: thrown.toString()),
          ],
        ),
      )!;
      final value = scrubbed.exceptions!.single.value!;
      expect(
        value.toLowerCase(),
        isNot(contains(x)),
        reason: '[scrub] the address must not reach Sentry',
      );
      expect(value, contains('23505'));
      expect(value, contains('users_email_lower_key'));
      expect(
        value,
        contains('table: users'),
        reason: 'exact: what follows stays',
      );
    });

    test(
      'scrubEvent: a real detail holding « constraint » is gone whole',
      () async {
        // The words the old pattern stopped at, inside the key itself.
        const x = 'a constraint table: b@b163.test';
        await pool.execute(
          Sql.named("INSERT INTO users (id, email) VALUES ('scrub-3', @e)"),
          parameters: {'e': x},
        );
        Object? thrown;
        try {
          await pool.execute(
            Sql.named("INSERT INTO users (id, email) VALUES ('scrub-4', @e)"),
            parameters: {'e': x},
          );
        } on Object catch (e) {
          thrown = e;
        }
        expect(thrown.toString(), contains('b@b163.test'), reason: 'premise');
        final value = scrubEvent(
          SentryEvent(
            throwable: thrown,
            exceptions: [
              SentryException(
                type: 'ServerException',
                value: thrown.toString(),
              ),
            ],
          ),
        )!.exceptions!.single.value!;
        expect(value, isNot(contains('b@b163.test')), reason: '[scrub]');
        expect(value, contains('users_email_lower_key'));
      },
    );

    // The three concurrent cases of the review (spec §8.4): each holds a
    // transaction on a second pool, and waits until the one under test is
    // blocked on it, read from pg_stat_activity.
    group('concurrent', () {
      late Pool<void> side;
      setUpAll(() => side = createPool(url));
      tearDownAll(() => side.close());
      // Lazily: the group is declared before setUpAll opens `pool`.
      late final r = PostgresAuthRepository(
        pool,
        tokens: tokens,
        echoDevCode: true,
      );

      /// Completes [gates] when the test ends, whatever happened: a failed
      /// premise must not leave the side transaction open, or closing its
      /// pool waits on it for ever (found under mutation M8-pg).
      void releaseAtEnd(List<Completer<void>> gates) => addTearDown(() {
        for (final g in gates) {
          if (!g.isCompleted) g.complete();
        }
      });

      Future<void> blockedOn(String queryPrefix) async {
        for (var i = 0; i < 250; i++) {
          final w = await side.execute(
            Sql.named(
              'SELECT count(*)::int AS n FROM pg_stat_activity '
              "WHERE wait_event_type = 'Lock' AND query LIKE @q",
            ),
            parameters: {'q': '$queryPrefix%'},
          );
          if (w.first.toColumnMap()['n'] == 1) return;
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        fail('the premise: nothing blocked on « $queryPrefix »');
      }

      test('[race take] the unproven holder proves X while a change takes '
          'it: its address is kept, the change answers email_taken', () async {
        // The take's `AND NOT email_verified` is what keeps it: the UPDATE
        // waits on the holder's row, then re-reads it proven.
        final t = DateTime.now().microsecondsSinceEpoch;
        final h = (await r.loginWithSocial(
          provider: 'google',
          sub: 'rt-gH-$t',
          email: 'rt-h-$t@b163.test',
          emailVerified: true,
        )).user!;
        final x = 'rt-x-$t@b163.test';
        await pool.execute(
          Sql.named(
            'UPDATE users SET email = @e, email_verified = false WHERE id = @id',
          ),
          parameters: {'e': x, 'id': h.id},
        );
        final u = (await r.loginWithSocial(
          provider: 'apple',
          sub: 'rt-apU-$t',
          email: 'rt-u-$t@b163.test',
          emailVerified: true,
        )).user!;
        final code = (await r.requestEmailOtp(x)).devCode!;

        final proved = Completer<void>();
        final release = Completer<void>();
        releaseAtEnd([release]);
        final proof = side.runTx((tx) async {
          await tx.execute(
            Sql.named('UPDATE users SET email_verified = true WHERE id = @id'),
            parameters: {'id': h.id},
          );
          proved.complete();
          await release.future;
        });
        await proved.future;
        final change = r.changeEmail(u.id, x, code);
        await blockedOn('UPDATE users SET email = NULL');
        release.complete();
        await proof;
        final res = await change;
        expect(
          res.error,
          'email_taken',
          reason: '[race take] the holder proved it first',
        );
        final hAfter = (await r.userById(h.id))!;
        expect(hAfter.email, x, reason: '[race take] H keeps its address');
        expect(hAfter.emailVerified, isTrue);
      });

      test('[race insert] another account commits X while a code sign-in '
          'creates it: the sign-in re-runs and finds it', () async {
        final t = DateTime.now().microsecondsSinceEpoch;
        final x = 'ri-x-$t@b163.test';
        final code = (await r.requestEmailOtp(x)).devCode!;
        final inserted = Completer<void>();
        final release = Completer<void>();
        releaseAtEnd([release]);
        final other = side.runTx((tx) async {
          await tx.execute(
            Sql.named(
              'INSERT INTO users (id, email, email_verified, auth_provider) '
              "VALUES ('ri-holder-$t', @e, true, 'google')",
            ),
            parameters: {'e': x},
          );
          inserted.complete();
          await release.future;
        });
        await inserted.future;
        final signIn = r.verifyEmailOtp(x, code);
        await blockedOn('INSERT INTO users (id, email, email_verified');
        release.complete();
        await other;
        final OtpVerifyResult v;
        try {
          v = await signIn;
        } on Object catch (e) {
          fail('[race insert] the sign-in threw (${e.runtimeType}): a 500');
        }
        expect(v.ok, isTrue);
        expect(v.user!.id, 'ri-holder-$t', reason: 'it reaches the holder');
      });

      test('[deadlock] a change and a sign-in lock in opposite orders: the '
          'change is re-run, and succeeds', () async {
        // The change locks the account, then the code rows; a code sign-in
        // locks the code row, then the account (its take). `side` plays the
        // sign-in. Postgres aborts the first waiter — the change.
        final t = DateTime.now().microsecondsSinceEpoch;
        final current = 'dl-cur-$t@b163.test';
        final u = (await r.verifyEmailOtp(
          current,
          (await r.requestEmailOtp(current)).devCode!,
        )).user!;
        final x = 'dl-x-$t@b163.test';
        final code = (await r.requestEmailOtp(x)).devCode!;
        final currentCode = (await r.requestEmailOtp(current)).devCode!;

        final lockedCode = Completer<void>();
        final goForAccount = Completer<void>();
        final settled = Completer<void>();
        final release = Completer<void>();
        releaseAtEnd([goForAccount, release]);
        final signIn = side
            .runTx((tx) async {
              await tx.execute(
                Sql.named(
                  'SELECT 1 FROM email_otp_codes WHERE email = @e FOR UPDATE',
                ),
                parameters: {'e': current},
              );
              lockedCode.complete();
              await goForAccount.future;
              try {
                await tx.execute(
                  Sql.named(
                    'SELECT 1 FROM users WHERE id = @id FOR NO KEY UPDATE',
                  ),
                  parameters: {'id': u.id},
                );
              } finally {
                settled.complete();
              }
              await release.future;
            })
            .catchError((Object _) {});
        await lockedCode.future;
        final change = r.changeEmail(u.id, x, code, currentCode: currentCode);
        await blockedOn('SELECT code_hash, attempts_left');
        goForAccount.complete();
        await settled.future; // the deadlock was found and one side aborted
        release.complete();
        await signIn;
        final EmailChangeResult res;
        try {
          res = await change;
        } on Object catch (e) {
          fail('[deadlock] the change threw (${e.runtimeType}): a 500');
        }
        expect(res.ok, isTrue, reason: '${res.error}');
        expect(res.user!.email, x);
      });
    });
  });

  // The atomic exchange with the 30 s grace, on the two tables this file owns
  // (docs/design/backend-refresh-rotation-atomic.md §8). Here and not in a file
  // of its own because this file TRUNCATEs both tables in `setUp`: a second
  // file would race that. Admin is pinned in postgres_admin_auth_test.dart.
  // B16.4 (docs/design/auth-store-twins.md §8): the sign-in stores' twin
  // contracts, on Postgres. Here because this file TRUNCATEs `users` and
  // `provider_users` in setUp, so each case starts from an empty store.
  group('a Pro account\'s link — the twin contract (B16.4)', () {
    proSocialLinkContract(
      repo: () => PostgresProviderAuthRepository(
        pool,
        tokens: tokens,
        echoDevCode: true,
      ),
      // A row older than the auth overhaul: `email_verified` was added with
      // DEFAULT false (migrations.dart:556).
      plantUnproven: (_, id) async {
        await pool.execute(
          Sql.named(
            'UPDATE provider_users SET email_verified = false WHERE id = @id',
          ),
          parameters: {'id': id},
        );
      },
    );
  });

  group('a Pro sign-up\'s code — the twin contract (B16.4)', () {
    proSignupCodeContract(
      repo: () => PostgresProviderAuthRepository(
        pool,
        tokens: tokens,
        echoDevCode: true,
      ),
      expiring: () => PostgresProviderAuthRepository(
        pool,
        tokens: tokens,
        echoDevCode: true,
        otpValidity: const Duration(minutes: -1),
      ),
    );
  });

  group('the user list — the twin contract (B16.4)', () {
    userListContract(
      repo: () =>
          PostgresAuthRepository(pool, tokens: tokens, echoDevCode: true),
      plantCreatedAt: (_, ids, at) async {
        await pool.execute(
          Sql.named(
            'UPDATE users SET created_at = @t WHERE id = ANY(@ids:_text)',
          ),
          parameters: {'t': at, 'ids': ids},
        );
      },
    );
  });

  test('the user list — [tie, collation] ids in byte order, not the '
      "database's collation (B16.4 §5.3)", () async {
    // Under en_US, `-` and `_` are ignored at the first level, so
    // « zz-a_c » sorts after « zz-ab »; in byte order, before. The twin's
    // compareTo is byte order.
    for (final id in ['zz-a_c', 'zz-ab']) {
      await pool.execute(
        Sql.named(
          'INSERT INTO users (id, name, created_at) '
          "VALUES (@id, @id, '2026-01-01T00:00:00Z')",
        ),
        parameters: {'id': id},
      );
    }
    final collated = await pool.execute(
      "SELECT string_agg(x, ',' ORDER BY x DESC) AS o "
      "FROM (VALUES ('zz-a_c'), ('zz-ab')) v(x)",
    );
    if (collated.first.toColumnMap()['o'] != 'zz-a_c,zz-ab') {
      // CI's cluster takes the runner's locale (C.UTF-8): text is already in
      // byte order, so the tie-break cannot differ there. It runs where the
      // default collation is not byte order — en_US.utf8 locally, as
      // docker-compose.yml's database is — and decision 287's read reads
      // production's (docs/design/auth-store-twins.md §9).
      markTestSkipped(
        "this database orders text in byte order: the tie-break's "
        'collation cannot differ here',
      );
      return;
    }
    final r = PostgresAuthRepository(pool, tokens: tokens, echoDevCode: true);
    expect(
      [for (final u in (await r.listUsers()).items) u.id],
      ['zz-ab', 'zz-a_c'],
      reason: '[tie, collation] the tie-break must be byte order',
    );
  });

  test('the user list — [shared, order, collation] under the filter the '
      "numbers come in byte order, not in the database's collation "
      '(B22.5)', () async {
    // Under en_US a space is ignored at the first level, so « +225 08… »
    // sorts after « +22507… »; in byte order, before. The twin's compareTo
    // is byte order. Two accounts on each number, so that both are shared.
    const spaced = '+225 0800000000';
    const plain = '+2250700000000';
    for (final (id, number, at) in [
      ('zz-p1', plain, '2026-01-01T00:00:01Z'),
      ('zz-s1', spaced, '2026-01-01T00:00:02Z'),
      ('zz-p2', plain, '2026-01-01T00:00:03Z'),
      ('zz-s2', spaced, '2026-01-01T00:00:04Z'),
    ]) {
      await pool.execute(
        Sql.named(
          'INSERT INTO users (id, name, phone_number, created_at) '
          'VALUES (@id, @id, @n, @at::timestamptz)',
        ),
        parameters: {'id': id, 'n': number, 'at': at},
      );
    }
    final collated = await pool.execute(
      Sql.named(
        "SELECT string_agg(x, ',' ORDER BY x) AS o "
        'FROM (VALUES (@a), (@b)) v(x)',
      ),
      parameters: {'a': spaced, 'b': plain},
    );
    if (collated.first.toColumnMap()['o'] != '$plain,$spaced') {
      // CI's cluster takes the runner's locale (C.UTF-8): text is already in
      // byte order, so the order of the numbers cannot differ there. It runs
      // where the default collation is not byte order, en_US.utf8 locally.
      markTestSkipped(
        'this database orders text in byte order: the order of the numbers '
        'cannot differ here',
      );
      return;
    }
    final r = PostgresAuthRepository(pool, tokens: tokens, echoDevCode: true);
    expect(
      [for (final u in (await r.listUsers(sharedPhone: true)).items) u.id],
      ['zz-s2', 'zz-s1', 'zz-p2', 'zz-p1'],
      reason: '[shared, order, collation] the numbers must be in byte order',
    );
  });

  // B16.4 §8.2: the races, each FORCED on a side pool — never hoped for. The
  // in-memory twin cannot race (no `await` between its check and its write),
  // so these are the batch's own defect class: a test that passes while
  // production differs. B16.3a's [race insert] is the method.
  group('the Pro sign-in and sign-up — the races, forced (B16.4)', () {
    late Pool<void> side;
    setUpAll(() => side = createPool(url));
    tearDownAll(() => side.close());
    // Lazily: the group is declared before setUpAll opens `pool`.
    late final r = PostgresProviderAuthRepository(
      pool,
      tokens: tokens,
      echoDevCode: true,
    );
    final run = DateTime.now().microsecondsSinceEpoch;
    var n = 0;
    String address(String who) => '$who.${run}_${n++}@b164.test';

    /// Completes [gates] when the test ends, whatever happened: a failed
    /// premise must not leave the side transaction open.
    void releaseAtEnd(List<Completer<void>> gates) => addTearDown(() {
      for (final g in gates) {
        if (!g.isCompleted) g.complete();
      }
    });

    /// Waits until [count] statements matching the LIKE [pattern] wait on a
    /// lock — the side's own statements never wait, so these are the
    /// repository's.
    Future<void> blockedOn(String pattern, {int count = 1}) async {
      for (var i = 0; i < 250; i++) {
        final w = await side.execute(
          Sql.named(
            'SELECT count(*)::int AS n FROM pg_stat_activity '
            "WHERE wait_event_type = 'Lock' AND query LIKE @q "
            'AND datname = current_database()',
          ),
          parameters: {'q': pattern},
        );
        if (w.first.toColumnMap()['n'] == count) return;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      fail('the premise: not $count statement(s) blocked on « $pattern »');
    }

    Future<ProviderVerifyResult> signUpByCode(String email, String code) =>
        r.register(
          businessName: 'B16.4',
          businessType: 'salon',
          phoneNumber: '+2250700000001',
          email: email,
          authProvider: 'email',
          emailCode: code,
        );

    Future<void> sideAccount(
      Session tx, {
      required String id,
      required String email,
      String? googleSub,
    }) => tx.execute(
      Sql.named(
        'INSERT INTO provider_users (id, phone_number, business_name, '
        'business_type, email, email_verified, auth_provider, google_sub) '
        "VALUES (@id, '+2250700000002', 'Side', 'salon', @e, true, "
        "@ap, @gs:text)",
      ),
      parameters: {
        'id': id,
        'e': email,
        'ap': googleSub == null ? 'email' : 'google',
        'gs': googleSub,
      },
    );

    test('[race insert] another account commits X while an e-mail sign-up '
        'creates it: provider_exists, no throw, and the code kept', () async {
      final x = address('ri');
      final code = (await r.requestEmailOtp(x)).devCode!;
      final inserted = Completer<void>();
      final release = Completer<void>();
      releaseAtEnd([release]);
      final other = side.runTx((tx) async {
        await sideAccount(tx, id: 'ri-side-$run', email: x);
        inserted.complete();
        await release.future;
      });
      await inserted.future;
      final signUp = signUpByCode(x, code);
      await blockedOn('%INSERT INTO provider_users%');
      release.complete();
      await other;
      final ProviderVerifyResult v;
      try {
        v = await signUp;
      } on Object catch (e) {
        fail('[race insert] the sign-up threw (${e.runtimeType}): a 500');
      }
      expect(v.error, 'provider_exists', reason: '[race insert]');
      final login = await r.verifyEmailOtp(x, code);
      expect(
        login.ok,
        isTrue,
        reason: '[race insert] the rollback must keep the code: ${login.error}',
      );
      expect(login.provider!.id, 'ri-side-$run');
    });

    test('[race sub] another account commits a Google sub while a Google '
        'sign-up creates it: provider_exists, no throw', () async {
      final g = 'rs-g-$run';
      final inserted = Completer<void>();
      final release = Completer<void>();
      releaseAtEnd([release]);
      final other = side.runTx((tx) async {
        await sideAccount(
          tx,
          id: 'rs-side-$run',
          email: address('rs-side'),
          googleSub: g,
        );
        inserted.complete();
        await release.future;
      });
      await inserted.future;
      final signUp = r.register(
        businessName: 'B16.4',
        businessType: 'salon',
        phoneNumber: '+2250700000001',
        email: address('rs'),
        authProvider: 'google',
        googleSub: g,
      );
      await blockedOn('%INSERT INTO provider_users%');
      release.complete();
      await other;
      final ProviderVerifyResult v;
      try {
        v = await signUp;
      } on Object catch (e) {
        fail('[race sub] the sign-up threw (${e.runtimeType}): a 500');
      }
      expect(v.error, 'provider_exists', reason: '[race sub]');
    });

    test('[double link] two first links with one sub in flight: the second '
        'signs in, never social_link_taken', () async {
      final x = address('dl');
      final a = (await signUpByCode(
        x,
        (await r.requestEmailOtp(x)).devCode!,
      )).provider!;
      final g = 'dl-g-$run';
      final linked = Completer<void>();
      final release = Completer<void>();
      releaseAtEnd([release]);
      final other = side.runTx((tx) async {
        await tx.execute(
          Sql.named(
            'UPDATE provider_users SET google_sub = @g, email_verified = true '
            'WHERE id = @id',
          ),
          parameters: {'g': g, 'id': a.id},
        );
        linked.complete();
        await release.future;
      });
      await linked.future;
      final login = r.loginWithSocial(
        provider: 'google',
        sub: g,
        email: x,
        emailVerified: true,
      );
      // The holder is read FOR UPDATE, so the sign-in waits there.
      await blockedOn('SELECT id, google_sub AS linked%');
      release.complete();
      await other;
      final v = await login;
      expect(
        v.ok,
        isTrue,
        reason: '[double link] the rightful owner was refused: ${v.error}',
      );
      expect(v.provider!.id, a.id);
    });

    test('[one code, two sign-ups] the first holds the code and creates X: '
        'the second answers otp_none, no throw', () async {
      final x = address('oc');
      final code = (await r.requestEmailOtp(x)).devCode!;
      final done = Completer<void>();
      final release = Completer<void>();
      releaseAtEnd([release]);
      // The side plays the first sign-up: the code's row locked, the account
      // created, the code spent, not yet committed.
      final other = side.runTx((tx) async {
        await tx.execute(
          Sql.named(
            'SELECT 1 FROM provider_email_otp_codes WHERE email = @e '
            'FOR UPDATE',
          ),
          parameters: {'e': x},
        );
        await sideAccount(tx, id: 'oc-side-$run', email: x);
        await tx.execute(
          Sql.named('DELETE FROM provider_email_otp_codes WHERE email = @e'),
          parameters: {'e': x},
        );
        done.complete();
        await release.future;
      });
      await done.future;
      final signUp = signUpByCode(x, code);
      // Today it waits on the e-mail index; built, on the code's row lock.
      await blockedOn('%provider%');
      release.complete();
      await other;
      final ProviderVerifyResult v;
      try {
        v = await signUp;
      } on Object catch (e) {
        fail(
          '[one code, two sign-ups] the second threw (${e.runtimeType}): '
          'a 500',
        );
      }
      expect(v.error, 'otp_none', reason: '[one code, two sign-ups]');
    });

    test('[race relink] A is linked to g1 while g2, asserting X, signs in: '
        'social_link_taken, and A keeps g1', () async {
      final x = address('rr');
      final a = (await signUpByCode(
        x,
        (await r.requestEmailOtp(x)).devCode!,
      )).provider!;
      final g1 = 'rr-g1-$run';
      final linked = Completer<void>();
      final release = Completer<void>();
      releaseAtEnd([release]);
      final other = side.runTx((tx) async {
        await tx.execute(
          Sql.named('UPDATE provider_users SET google_sub = @g WHERE id = @id'),
          parameters: {'g': g1, 'id': a.id},
        );
        linked.complete();
        await release.future;
      });
      await linked.future;
      final login = r.loginWithSocial(
        provider: 'google',
        sub: 'rr-g2-$run',
        email: x,
        emailVerified: true,
      );
      await blockedOn('SELECT id, google_sub AS linked%');
      release.complete();
      await other;
      final v = await login;
      expect(
        v.error,
        'social_link_taken',
        reason: '[race relink] g2 relinked A under a race',
      );
      expect((await r.accountById(a.id))!.googleSub, g1);
    });

    test('[race link sub] a sign-in links sub g to A while another account '
        'commits g: the sign-in re-runs and reaches that account, no '
        'throw', () async {
      final x = address('rl');
      final a = (await signUpByCode(
        x,
        (await r.requestEmailOtp(x)).devCode!,
      )).provider!;
      final y = address('rl-b');
      final b = (await signUpByCode(
        y,
        (await r.requestEmailOtp(y)).devCode!,
      )).provider!;
      final g = 'rl-g-$run';
      final linked = Completer<void>();
      final release = Completer<void>();
      releaseAtEnd([release]);
      final other = side.runTx((tx) async {
        await tx.execute(
          Sql.named('UPDATE provider_users SET google_sub = @g WHERE id = @id'),
          parameters: {'g': g, 'id': b.id},
        );
        linked.complete();
        await release.future;
      });
      await linked.future;
      final login = r.loginWithSocial(
        provider: 'google',
        sub: g,
        email: x,
        emailVerified: true,
      );
      // A is free, so the link's UPDATE runs, and waits on the sub index.
      await blockedOn('UPDATE provider_users SET google_sub = %');
      release.complete();
      await other;
      final ProviderVerifyResult v;
      try {
        v = await login;
      } on Object catch (e) {
        fail('[race link sub] the sign-in threw (${e.runtimeType}): a 500');
      }
      expect(v.ok, isTrue, reason: '[race link sub] ${v.error}');
      expect(v.provider!.id, b.id, reason: "[race link sub] g is B's link");
      expect((await r.accountById(a.id))!.googleSub, isNull);
    });

    test(
      '[parallel guesses] wrong guesses in flight each cost an attempt',
      () async {
        final x = address('pg');
        final code = (await r.requestEmailOtp(x)).devCode!;
        final wrong = code == '000000' ? '111111' : '000000';
        final locked = Completer<void>();
        final release = Completer<void>();
        releaseAtEnd([release]);
        // The side holds the code's row, so every guess is in flight at once:
        // built, they queue on the row lock and are counted one by one; today
        // they all read 5 first, and each writes back 4.
        final other = side.runTx((tx) async {
          await tx.execute(
            Sql.named(
              'SELECT 1 FROM provider_email_otp_codes WHERE email = @e '
              'FOR UPDATE',
            ),
            parameters: {'e': x},
          );
          locked.complete();
          await release.future;
        });
        await locked.future;
        // The pool holds four connections (kMaxConnectionsPerInstance).
        final guesses = [
          for (var i = 0; i < 4; i++) r.verifyEmailOtp(x, wrong),
        ];
        await blockedOn('%provider_email_otp_codes%', count: 4);
        release.complete();
        await other;
        final answers = [for (final g in await Future.wait(guesses)) g.error];
        expect(answers, everyElement('otp_invalid'));
        expect(
          (await r.verifyEmailOtp(x, wrong)).error,
          'otp_locked',
          reason:
              '[parallel guesses] four guesses in flight cost fewer than four '
              'attempts',
        );
        expect((await r.verifyEmailOtp(x, code)).error, 'otp_locked');
      },
    );
  });

  group('refresh exchange — atomic, 30 s grace', () {
    // A second pool, so eight exchanges can hold eight connections AT ONCE —
    // one pool is capped at four per instance (kMaxConnectionsPerInstance).
    late Pool<void> pool2;
    setUpAll(() => pool2 = createPool(url));
    tearDownAll(() => pool2.close());

    // Holds a child INSERT into one family until the test lets go: a BEFORE
    // INSERT trigger, scoped to that family, that must take an advisory lock
    // the test holds. Keys are this file's own (postgres_admin_auth_test.dart
    // uses another range), so a concurrently running file never waits on one.
    const kHoldClass = 0x4D57;
    var nextHoldKey = 1000;
    Future<int> holdChildInserts(String table, String family) async {
      final key = nextHoldKey++;
      await pool.execute(
        r'CREATE OR REPLACE FUNCTION mw_test_hold_child() RETURNS trigger '
        r'LANGUAGE plpgsql AS $$ BEGIN '
        r'PERFORM pg_advisory_xact_lock(TG_ARGV[0]::int, TG_ARGV[1]::int); '
        r'RETURN NEW; END $$',
      );
      Future<void> drop() =>
          pool.execute('DROP TRIGGER IF EXISTS mw_test_hold_child ON $table');
      addTearDown(drop);
      await pool.execute(
        'CREATE TRIGGER mw_test_hold_child BEFORE INSERT ON $table '
        "FOR EACH ROW WHEN (NEW.family_id = '$family') "
        "EXECUTE FUNCTION mw_test_hold_child('$kHoldClass', '$key')",
      );
      return key;
    }

    Future<bool> childInsertWaiting(int key) async {
      final r = await pool.execute(
        'SELECT count(*)::int AS n FROM pg_locks '
        "WHERE locktype = 'advisory' AND NOT granted "
        'AND classid = $kHoldClass AND objid = $key AND objsubid = 2',
      );
      return r.first.toColumnMap()['n'] == 1;
    }

    Future<bool> familyDeleteWaiting(String table) async {
      final r = await pool.execute(
        'SELECT count(*)::int AS n FROM pg_stat_activity '
        "WHERE wait_event_type = 'Lock' "
        "AND query LIKE 'DELETE FROM $table WHERE family_id%'",
      );
      return r.first.toColumnMap()['n'] == 1;
    }

    /// Polls [probe] until true — bounded, so a setup that never reaches the
    /// interleaving fails loudly instead of hanging or passing.
    Future<void> until(Future<bool> Function() probe, String what) async {
      final deadline = DateTime.now().add(const Duration(seconds: 15));
      while (!await probe()) {
        if (DateTime.now().isAfter(deadline)) fail('never reached: $what');
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    }

    var n = 0;
    // `email_otp_codes` is not truncated between tests, so addresses carry a
    // per-run nonce — a re-run must not meet its own unexpired codes.
    final nonce = DateTime.now().microsecondsSinceEpoch;
    final principals =
        <
          ({
            String name,
            String table,
            Future<TokenPair> Function() login,
            Future<RefreshResult> Function(Pool<void> on, String token) refresh,
          })
        >[
          (
            name: 'consumer',
            table: 'refresh_tokens',
            login: () async {
              final r = PostgresAuthRepository(
                pool,
                tokens: tokens,
                echoDevCode: true,
              );
              final email = 'rot${n++}-$nonce@myweli.test';
              final code = (await r.requestEmailOtp(email)).devCode!;
              return (await r.verifyEmailOtp(email, code)).tokens!;
            },
            refresh: (on, t) => PostgresAuthRepository(
              on,
              tokens: tokens,
              echoDevCode: true,
            ).refresh(t),
          ),
          (
            name: 'provider',
            table: 'provider_refresh_tokens',
            login: () async {
              final i = n++;
              return (await PostgresProviderAuthRepository(
                    pool,
                    tokens: tokens,
                    echoDevCode: true,
                  ).register(
                    email: 'rot$i@test.pro',
                    authProvider: 'google',
                    googleSub: 'rot-sub-$i',
                    phoneNumber: '+2250566${i.toString().padLeft(6, '0')}',
                    businessName: 'Rotation $i',
                    businessType: 'salon',
                  ))
                  .tokens!;
            },
            refresh: (on, t) => PostgresProviderAuthRepository(
              on,
              tokens: tokens,
              echoDevCode: true,
            ).refresh(t),
          ),
        ];

    for (final p in principals) {
      test('${p.name}: N = 8 concurrent exchanges of one token → all ok, '
          'EXACTLY ONE rotated, seven grace siblings, all in its family '
          '(repeated, to make an interleaving likely)', () async {
        for (var round = 0; round < 6; round++) {
          final first = await p.login();
          final family = (await familyOf(p.table, first.refreshToken))!;
          final results = await Future.wait([
            for (var i = 0; i < 8; i++)
              p.refresh(i.isEven ? pool : pool2, first.refreshToken),
          ]);
          expect(
            results.map((r) => r.ok),
            everyElement(isTrue),
            reason: 'round $round: every racer is a legitimate use',
          );
          expect(
            results.where((r) => r.outcome == RefreshOutcome.rotated),
            hasLength(1),
            reason: 'round $round: the claim is atomic — exactly one winner',
          );
          expect(
            results.where((r) => r.outcome == RefreshOutcome.grace),
            hasLength(7),
            reason: 'round $round',
          );
          for (final r in results) {
            expect(
              await familyOf(p.table, r.tokens!.refreshToken),
              family,
              reason: 'round $round: no fork — every child is in the family',
            );
          }
          // The parent plus eight children, and the parent rotated once.
          expect(await familySize(p.table, family), 9, reason: 'round $round');
          final parent = await pool.execute(
            Sql.named(
              'SELECT rotated, rotated_at FROM ${p.table} WHERE token_hash = @h',
            ),
            parameters: {'h': tokens.hashToken(first.refreshToken)},
          );
          expect(parent.first.toColumnMap()['rotated'], isTrue);
          expect(parent.first.toColumnMap()['rotated_at'], isNotNull);
        }
      });

      test('${p.name}: rotated 29 s ago → GRACE, family intact; '
          '31 s ago → refresh_reused and the family is gone', () async {
        final first = await p.login();
        final child = await p.refresh(pool, first.refreshToken);
        expect(child.outcome, RefreshOutcome.rotated);
        final family = (await familyOf(p.table, first.refreshToken))!;

        await rotatedAgo(
          p.table,
          first.refreshToken,
          const Duration(seconds: 29),
        );
        final rotatedAt = await rotatedAtOf(p.table, first.refreshToken);
        expect(rotatedAt, isNotNull);
        final sibling = await p.refresh(pool, first.refreshToken);
        expect(sibling.outcome, RefreshOutcome.grace);
        expect(sibling.ok, isTrue);
        expect(sibling.error, isNull);
        expect(
          await familyOf(p.table, sibling.tokens!.refreshToken),
          family,
          reason: 'a sibling joins the SAME family',
        );
        expect(await familySize(p.table, family), 3, reason: 'nothing revoked');
        // The grace runs from the FIRST rotation. A grace exchange that moved
        // `rotated_at` would let a replay every 29 s keep it open forever, and
        // reuse would never be detected. The 31 s step below backdates the
        // row itself, so it cannot see this; only this read can.
        expect(
          await rotatedAtOf(p.table, first.refreshToken),
          rotatedAt,
          reason: 'a grace exchange must not move the parent\'s rotated_at',
        );

        await rotatedAgo(
          p.table,
          first.refreshToken,
          const Duration(seconds: 31),
        );
        final reuse = await p.refresh(pool, first.refreshToken);
        expect(reuse.outcome, RefreshOutcome.reused);
        expect(reuse.ok, isFalse);
        expect(reuse.error, 'refresh_reused');
        expect(reuse.tokens, isNull);
        expect(await familySize(p.table, family), 0, reason: 'family revoked');
        for (final dead in [child, sibling]) {
          final r = await p.refresh(pool, dead.tokens!.refreshToken);
          expect(r.outcome, RefreshOutcome.invalid);
          expect(r.error, 'refresh_invalid');
        }
      });

      test('${p.name}: a row rotated before migration 0037 (rotated_at NULL) '
          'is outside the grace → refresh_reused', () async {
        final first = await p.login();
        final child = await p.refresh(pool, first.refreshToken);
        expect(child.outcome, RefreshOutcome.rotated);
        await rotatedAgo(p.table, first.refreshToken, null);

        final reuse = await p.refresh(pool, first.refreshToken);
        expect(reuse.outcome, RefreshOutcome.reused);
        expect(reuse.error, 'refresh_reused');
        expect(
          (await p.refresh(pool, child.tokens!.refreshToken)).error,
          'refresh_invalid',
        );
      });

      test(
        '${p.name}: a grace exchange that arrives while a family revoke '
        'already holds the rows WAITS for it and mints nothing (FOR UPDATE)',
        () async {
          final first = await p.login();
          await p.refresh(pool, first.refreshToken); // rotated: now in grace
          final family = (await familyOf(p.table, first.refreshToken))!;

          late Future<RefreshResult> racing;
          await pool.runTx((tx) async {
            await tx.execute(
              Sql.named('DELETE FROM ${p.table} WHERE family_id = @f'),
              parameters: {'f': family},
            );
            // The revoke holds the family's rows, uncommitted. The exchange
            // starts now, on another connection, and must wait for it.
            racing = p.refresh(pool2, first.refreshToken);
            await Future<void>.delayed(const Duration(milliseconds: 500));
          });

          final r = await racing;
          expect(r.outcome, RefreshOutcome.invalid);
          expect(r.error, 'refresh_invalid');
          expect(
            await familySize(p.table, family),
            0,
            reason: 'no sibling slipped into the family as it was revoked',
          );
        },
      );

      // The other order: the exchange locked its row FIRST and is inserting
      // its child when the revoke arrives. The revoke's DELETE waits on that
      // row, and its snapshot predates the child — so ONE DELETE left the child
      // alive, unrotated, in a family whose reuse caller was told
      // refresh_reused. The revoke now repeats until it deletes nothing.
      // Ordered with an advisory lock the child insert must take (a trigger
      // scoped to this family), not with sleeps.
      for (final grace in [true, false]) {
        final what = grace
            ? 'a grace sibling'
            : 'the child of a plain rotation of the newest token';
        test(
          '${p.name}: $what, minted while a family revoke waits on its '
          'row, is deleted by that revoke too (the DELETE repeats)',
          () async {
            final t0 = await p.login();
            final t1 = (await p.refresh(pool, t0.refreshToken)).tokens!;
            final newest = (await p.refresh(pool, t1.refreshToken)).tokens!;
            final family = (await familyOf(p.table, t0.refreshToken))!;
            // t0 past the grace: presenting it is reuse. t1 was rotated just
            // now, so it is in the grace; the newest is unrotated.
            await rotatedAgo(
              p.table,
              t0.refreshToken,
              const Duration(minutes: 1),
            );
            final key = await holdChildInserts(p.table, family);

            late Future<RefreshResult> minting;
            late Future<RefreshResult> revoking;
            await pool.runTx((hold) async {
              await hold.execute(
                'SELECT pg_advisory_xact_lock($kHoldClass, $key)',
              );
              minting = p.refresh(
                pool2,
                grace ? t1.refreshToken : newest.refreshToken,
              );
              await until(
                () => childInsertWaiting(key),
                'the exchange holds its row and waits to insert its child',
              );
              revoking = p.refresh(pool2, t0.refreshToken);
              await until(
                () => familyDeleteWaiting(p.table),
                'the revoke DELETE waits on the row the exchange holds',
              );
            }); // the hold ends: the child commits, then the DELETE resumes

            final m = await minting;
            expect(
              m.outcome,
              grace ? RefreshOutcome.grace : RefreshOutcome.rotated,
            );
            final r = await revoking;
            expect(r.outcome, RefreshOutcome.reused);
            expect(r.error, 'refresh_reused');
            expect(
              await familySize(p.table, family),
              0,
              reason:
                  'the child committed while the revoke waited is revoked '
                  'with the rest of its family',
            );
            expect(
              (await p.refresh(pool, m.tokens!.refreshToken)).outcome,
              RefreshOutcome.invalid,
            );
          },
        );
      }

      test('${p.name}: an unknown token → refresh_invalid', () async {
        final r = await p.refresh(pool, 'never-issued');
        expect(r.outcome, RefreshOutcome.invalid);
        expect(r.ok, isFalse);
        expect(r.error, 'refresh_invalid');
        expect(r.tokens, isNull);
      });
    }
  });

  group('PostgresFavoritesRepository', () {
    test(
      'add idempotent + newest-first + remove + per-user isolation',
      () async {
        final r = PostgresFavoritesRepository(pool);
        await r.add('fav_user_A', 'provider1');
        await r.add('fav_user_A', 'provider1'); // dup → no-op
        await r.add('fav_user_A', 'provider2');
        expect(await r.listForUser('fav_user_A'), ['provider2', 'provider1']);
        expect(await r.listForUser('fav_user_B'), isEmpty);

        await r.remove('fav_user_A', 'provider1');
        await r.remove('fav_user_A', 'provider1'); // already gone → no-op
        expect(await r.listForUser('fav_user_A'), ['provider2']);
      },
    );
  });

  group(
    'PostgresNotificationPrefsRepository — emailAlerts (migration 0039)',
    () {
      // docs/design/salon-email-alerts.md: on by default; merges like the rest.
      test('default on; an update merges and keeps the others', () async {
        final repo = PostgresNotificationPrefsRepository(pool);
        final id = 'prefs-${DateTime.now().microsecondsSinceEpoch}';
        expect((await repo.get(id)).emailAlerts, isTrue);
        var p = await repo.update(id, emailAlerts: false);
        expect(p.emailAlerts, isFalse);
        expect(p.push, isTrue);
        p = await repo.update(id, push: false);
        expect(p.emailAlerts, isFalse, reason: 'preserved');
        expect((await repo.get(id)).emailAlerts, isFalse);
        await repo.deleteForUser(id);
      });
    },
  );

  group('PostgresClientVersionRepository (migration 0032)', () {
    test('the migration seeds four rows, all with NO floor', () async {
      // The mechanism must be inert on the day it ships. If this fails, a
      // deploy has started making version policy nobody decided.
      final r = PostgresClientVersionRepository(pool);
      final all = await r.all();
      expect(all, hasLength(4));
      expect(all.every((f) => f.minimumBuild == 0), isTrue);
      expect(all.every((f) => f.recommendedBuild == 0), isTrue);
      expect(all.map((f) => '${f.appId}/${f.platform}').toList(), [
        'com.myweli.app/android',
        'com.myweli.app/ios',
        'com.myweli.pro/android',
        'com.myweli.pro/ios',
      ]);
    });

    test('android is seeded with a store URL, ios deliberately NULL', () async {
      // Play's listing key IS the applicationId; iOS needs an adamId that does
      // not exist yet. The nullability is the design, not an oversight.
      final r = PostgresClientVersionRepository(pool);
      final android = await r.floor('com.myweli.app', 'android');
      final ios = await r.floor('com.myweli.app', 'ios');
      expect(android!.updateUrl, contains('play.google.com'));
      expect(ios!.updateUrl, isNull);
    });

    test('setFloor round-trips and UPDATEs, never inserts', () async {
      final r = PostgresClientVersionRepository(pool);
      final updated = await r.setFloor(
        'com.myweli.pro',
        'android',
        minimumBuild: 4,
        recommendedBuild: 6,
        updateUrl: 'https://x.test/p',
      );
      expect(updated!.minimumBuild, 4);
      expect((await r.floor('com.myweli.pro', 'android'))!.recommendedBuild, 6);

      // A typo'd app id must not silently create a row that governs nothing.
      expect(
        await r.setFloor(
          'com.myweli.typo',
          'android',
          minimumBuild: 1,
          recommendedBuild: 0,
          updateUrl: null,
        ),
        isNull,
      );
      expect(await r.all(), hasLength(4));

      // Leave the shared fixture as we found it.
      await r.setFloor(
        'com.myweli.pro',
        'android',
        minimumBuild: 0,
        recommendedBuild: 0,
        updateUrl:
            'https://play.google.com/store/apps/details?id=com.myweli.pro',
      );
    });

    test('an unknown pair reads as null, not an error', () async {
      final r = PostgresClientVersionRepository(pool);
      expect(await r.floor('com.myweli.app', 'windows'), isNull);
    });
  });

  group('journal J1 columns (module journal)', () {
    test('update round-trips arrivedAt + artistId (migration 0025)', () async {
      final repo = PostgresAppointmentRepository(pool);
      final when = DateTime.utc(2026, 8, 3, 10);
      await repo.create(apptMap(id: 'j1', status: 'confirmed', when: when));
      final arrived = await repo.update('j1', {
        'arrivedAt': when.toIso8601String(),
        'artistId': 'artist1',
      });
      expect(arrived?['arrivedAt'], when.toIso8601String());
      expect(arrived?['artistId'], 'artist1');
      // Clearing works too.
      final cleared = await repo.update('j1', {'arrivedAt': null});
      expect(cleared?['arrivedAt'], isNull);
    });
  });

  group('PostgresClientsRepository (module clients C1)', () {
    late PostgresClientsRepository clients;
    late PostgresProviderAuditLogRepository audit;

    setUp(() {
      clients = PostgresClientsRepository(pool);
      audit = PostgresProviderAuditLogRepository(pool);
    });

    // R2: the revenue ledger's batched names, the contract the in-memory
    // twin runs too (decision 223).
    group('the display-names contract', () {
      displayNamesContract(repo: () => PostgresClientsRepository(pool));
    });

    Map<String, dynamic> clientMap({
      required String id,
      String providerId = 'provider1',
      String? userId,
      String name = 'Aïcha',
      String? phone,
      List<String> tags = const [],
    }) => {
      'id': id,
      'providerId': providerId,
      'userId': userId,
      'displayName': name,
      'phone': phone,
      'tags': tags,
      'lastVisitAt': null,
      'createdAt': DateTime.now().toUtc().toIso8601String(),
    };

    test('create + scoped lookups + uniqueness upsert', () async {
      await clients.create(
        clientMap(id: 'c1', phone: '+2250700000001', userId: null),
      );
      // Same phone again → conflict swallowed, existing row returned.
      final dup = await clients.create(
        clientMap(id: 'c1bis', phone: '+2250700000001'),
      );
      expect(dup['id'], 'c1');

      expect(await clients.byId('provider1', 'c1'), isNotNull);
      // T45: scoped — the same id under another salon resolves to nothing.
      expect(await clients.byId('provider2', 'c1'), isNull);
      expect(
        (await clients.byPhone('provider1', '+2250700000001'))?['id'],
        'c1',
      );
    });

    test(
      'list: search by name/digits, tag filter, pagination + sort',
      () async {
        await clients.create(
          clientMap(id: 'l1', name: 'Aminata', phone: '+2250701112233'),
        );
        await clients.create(
          clientMap(
            id: 'l2',
            name: 'Binta',
            phone: '+2250704445566',
            tags: ['VIP'],
          ),
        );
        await clients.touchLastVisit('provider1', 'l2', DateTime.utc(2026, 7));

        final all = await clients.list('provider1', page: 1, pageSize: 20);
        expect(all.total, 2);
        // last_visit_at DESC NULLS LAST → l2 first.
        expect(all.items.first['id'], 'l2');

        final byName = await clients.list(
          'provider1',
          query: 'amin',
          page: 1,
          pageSize: 20,
        );
        expect(byName.items.single['id'], 'l1');

        final byDigits = await clients.list(
          'provider1',
          query: '0704 44',
          page: 1,
          pageSize: 20,
        );
        expect(byDigits.items.single['id'], 'l2');

        final byTag = await clients.list(
          'provider1',
          tag: 'VIP',
          page: 1,
          pageSize: 20,
        );
        expect(byTag.items.single['id'], 'l2');
        expect(await clients.tagsFor('provider1'), ['VIP']);
      },
    );

    test(
      'list: rows tied on both sort keys come back in id order, so a page '
      'walk sees each exactly once (web-pro-export-completeness.md §5)',
      () async {
        // One statement, one now(): the 0024 backfill's shape — the same
        // created_at, and no completed visit (NULL last_visit_at). Inserted
        // out of id order, so the heap order is not the answer by luck.
        await pool.execute(
          'INSERT INTO salon_clients '
          '(id, provider_id, user_id, display_name, phone) VALUES '
          "('t5', 'provider1', NULL, 'E', NULL), "
          "('t3', 'provider1', NULL, 'C', NULL), "
          "('t1', 'provider1', NULL, 'A', NULL), "
          "('t4', 'provider1', NULL, 'D', NULL), "
          "('t2', 'provider1', NULL, 'B', NULL)",
        );

        final walked = <String>[];
        for (var page = 1; page <= 3; page++) {
          final r = await clients.list('provider1', page: page, pageSize: 2);
          expect(r.total, 5);
          walked.addAll(r.items.map((c) => c['id'] as String));
        }
        expect(walked, ['t1', 't2', 't3', 't4', 't5']);

        final whole = await clients.list('provider1', page: 1, pageSize: 50);
        expect(whole.items.map((c) => c['id']), walked);
      },
    );

    test('tags update, notes CRUD, anonymize (T48)', () async {
      await clients.create(
        clientMap(id: 'n1', userId: 'uX', phone: '+2250700000002'),
      );
      final updated = await clients.updateTags('provider1', 'n1', [
        'VIP',
        'Fidèle',
      ]);
      expect(updated?['tags'], ['VIP', 'Fidèle']);

      await clients.addNote({
        'id': 'note1',
        'clientId': 'n1',
        'authorAccountId': 'acct1',
        'body': 'Préfère Awa',
        'createdAt': DateTime.now().toUtc().toIso8601String(),
      });
      expect((await clients.notesFor('n1')).single['body'], 'Préfère Awa');
      expect(await clients.deleteNote('n1', 'note1'), isTrue);
      expect(await clients.notesFor('n1'), isEmpty);

      await clients.anonymizeUser('uX');
      final anon = await clients.byId('provider1', 'n1');
      expect(anon?['userId'], isNull);
      expect(anon?['displayName'], 'Client');
      expect(anon?['phone'], isNull);
    });

    test('audit log round-trips (T46)', () async {
      await audit.log(
        providerId: 'provider1',
        actorAccountId: 'acct1',
        action: 'clients.list',
        meta: {'query': 'ami'},
      );
      final entries = await audit.entriesFor('provider1');
      expect(entries.single['action'], 'clients.list');
      expect((entries.single['meta'] as Map)['query'], 'ami');
    });

    test('0024 backfill created rows from historical bookings', () async {
      // The migration ran in setUpAll against whatever appointments existed;
      // here we assert the derived-upsert path stays consistent with it:
      // a completed booking + touchLastVisit orders the list.
      await clients.create(clientMap(id: 'b1', phone: '+2250700000003'));
      await clients.touchLastVisit('provider1', 'b1', DateTime.utc(2026, 7, 2));
      // Regressions never move it backwards.
      await clients.touchLastVisit('provider1', 'b1', DateTime.utc(2026, 6, 1));
      final row = await clients.byId('provider1', 'b1');
      expect(row?['lastVisitAt'], DateTime.utc(2026, 7, 2).toIso8601String());
    });

    // docs/design/phone-leftovers.md §8 — a guest's history resolves by
    // phone, so the card and its manual bookings move in ONE transaction.
    group('changeGuestPhone', () {
      const oldPhone = '+2250700000101';
      const newPhone = '+2250500000202';
      late PostgresAppointmentRepository appts;

      setUp(() => appts = PostgresAppointmentRepository(pool));

      Future<void> booking(
        String id, {
        String providerId = 'provider1',
        String userId = 'manual',
        String? phone = oldPhone,
        required int day,
      }) => appts.create({
        ...apptMap(
          id: id,
          userId: userId,
          providerId: providerId,
          status: 'completed',
          when: DateTime.utc(2030, 7, day, 9),
        ),
        'clientPhone': phone,
      });

      Future<String?> phoneOf(String appointmentId) async =>
          (await appts.byId(appointmentId))?['clientPhone'] as String?;

      test('the card and THIS salon\'s manual bookings with the old number '
          'move — never another salon\'s (T45), never a consumer\'s own, '
          'never a phone-less walk-in', () async {
        await clients.create(clientMap(id: 'pc1', phone: oldPhone));
        await booking('pm1', day: 1);
        await booking('pm2', day: 2);
        await booking('px1', providerId: 'provider2', day: 3);
        await booking('pu1', userId: 'u1', day: 4);
        await booking('pw1', phone: null, day: 5);

        final r = await clients.changeGuestPhone('provider1', 'pc1', newPhone);
        expect(r.outcome, GuestPhoneOutcome.changed);
        expect(r.client?['phone'], newPhone);
        expect((await clients.byId('provider1', 'pc1'))?['phone'], newPhone);
        expect(await phoneOf('pm1'), newPhone);
        expect(await phoneOf('pm2'), newPhone);
        expect(await phoneOf('px1'), oldPhone);
        expect(await phoneOf('pu1'), oldPhone);
        expect(await phoneOf('pw1'), isNull);
      });

      test('notFound across salons; linked; unchanged; taken — each writes '
          'nothing', () async {
        await clients.create(clientMap(id: 'pc1', phone: oldPhone));
        await clients.create(
          clientMap(id: 'pl1', userId: 'uL', phone: '+2250100000303'),
        );
        await clients.create(clientMap(id: 'pc2', phone: newPhone));
        await booking('pm1', day: 1);

        expect(
          (await clients.changeGuestPhone(
            'provider2',
            'pc1',
            '+2250500000404',
          )).outcome,
          GuestPhoneOutcome.notFound,
        );
        expect(
          (await clients.changeGuestPhone(
            'provider1',
            'pl1',
            '+2250500000404',
          )).outcome,
          GuestPhoneOutcome.linked,
        );
        expect(
          (await clients.changeGuestPhone(
            'provider1',
            'pc1',
            oldPhone,
          )).outcome,
          GuestPhoneOutcome.unchanged,
        );
        final taken = await clients.changeGuestPhone(
          'provider1',
          'pc1',
          newPhone,
        );
        expect(taken.outcome, GuestPhoneOutcome.taken);
        expect(taken.takenBy, 'pc2');

        expect((await clients.byId('provider1', 'pc1'))?['phone'], oldPhone);
        expect(
          (await clients.byId('provider1', 'pl1'))?['phone'],
          '+2250100000303',
        );
        expect(await phoneOf('pm1'), oldPhone);
      });

      test('a race lost on salon_clients_phone_key is `taken` — never a '
          'throw — and the loser moves nothing', () async {
        await clients.create(clientMap(id: 'rc1', phone: oldPhone));
        await booking('rm1', day: 1);

        late Future<Object> loser;
        await pool.runTx((tx) async {
          // Another request files the number and has not committed: the
          // loser's own look-up cannot see it, so its UPDATE waits on the
          // index entry — then fails 23505 when this commits.
          await tx.execute(
            Sql.named(
              'INSERT INTO salon_clients '
              '(id, provider_id, user_id, display_name, phone) '
              "VALUES ('rc2', 'provider1', NULL, 'Arrivée', @p)",
            ),
            parameters: {'p': newPhone},
          );
          loser = clients
              .changeGuestPhone('provider1', 'rc1', newPhone)
              .then<Object>((r) => r, onError: (Object e) => e);
          await Future<void>.delayed(const Duration(milliseconds: 500));
        });

        final outcome = await loser;
        expect(outcome, isA<GuestPhoneChange>(), reason: '$outcome');
        final r = outcome as GuestPhoneChange;
        expect(r.outcome, GuestPhoneOutcome.taken);
        expect(r.takenBy, 'rc2');
        expect((await clients.byId('provider1', 'rc1'))?['phone'], oldPhone);
        expect(await phoneOf('rm1'), oldPhone);
      });
    });
  });

  group('PostgresReviewsRepository', () {
    Map<String, dynamic> rv(String appt, {int rating = 5, String? artist}) => {
      'id': 'rev_$appt',
      'appointmentId': appt,
      'providerId': 'provider1',
      'userId': 'u_$appt',
      'userName': 'U',
      'rating': rating,
      'text': 'ok',
      'verified': true,
      'artistId': artist,
      'artistName': artist == null ? null : 'A',
      'serviceName': 'Coupe',
      'photoUrls': ['https://cdn/x.jpg'],
      'createdAt': DateTime.utc(2030, 6, int.parse(appt)).toIso8601String(),
    };

    // docs/design/backend-integrity-batch6.md §2.6 (B6.6) on the real schema
    // (migration 0041): a salon's report is kept as one, and the admin queue
    // says so; a second report from the same salon is no second row.
    test(
      'a salon’s report is marked in the queue (0041 reporter_kind)',
      () async {
        final r = PostgresReviewsRepository(pool);
        final stamp = DateTime.now().microsecondsSinceEpoch;
        final review = {
          ...rv('9'),
          'id': 'rev_b66_$stamp',
          'appointmentId': 'appt_b66_$stamp',
        };
        await r.upsertByAppointment(review);
        await r.addReport('rev_b66_$stamp', 'user_b66_$stamp', 'spam');
        final before = (await r.listReportedReviews(
          pageSize: 200,
        )).items.singleWhere((m) => m['reviewId'] == 'rev_b66_$stamp');
        expect(before['reportedBySalon'], isFalse);

        await r.addReport(
          'rev_b66_$stamp',
          'provider1',
          'Insultes',
          reporterKind: 'salon',
        );
        await r.addReport(
          'rev_b66_$stamp',
          'provider1',
          'Encore',
          reporterKind: 'salon',
        );
        final after = (await r.listReportedReviews(
          pageSize: 200,
        )).items.singleWhere((m) => m['reviewId'] == 'rev_b66_$stamp');
        expect(after['reportedBySalon'], isTrue);
        expect(after['reportCount'], 2);
      },
    );

    test(
      'upsert-by-appointment + paginate + aggregate (provider + artist)',
      () async {
        final r = PostgresReviewsRepository(pool);
        await r.upsertByAppointment(rv('1', rating: 4, artist: 'artist1'));
        await r.upsertByAppointment(rv('1', rating: 2, artist: 'artist1'));
        await r.upsertByAppointment(rv('2', rating: 5));

        final page = await r.listForProvider('provider1', pageSize: 1);
        expect(page.total, 2);
        expect(page.items, hasLength(1));
        expect(page.items.first['photoUrls'], ['https://cdn/x.jpg']);

        final agg = await r.aggregateProvider('provider1');
        expect(agg.count, 2);
        expect(agg.rating, (2 + 5) / 2);

        final byArtist = await r.aggregateByArtist('provider1');
        expect(byArtist['artist1']!.count, 1);
        expect(byArtist['artist1']!.rating, 2);

        expect(await r.recentForProvider('provider1', 1), hasLength(1));
      },
    );

    // A5-api (docs/design/salon-team-and-reviews.md §3) on the real schema:
    // `ORDER BY created_at DESC` alone left reviews of one instant in whatever
    // order the planner returned them, so OFFSET could put one on two pages and
    // skip another. The in-memory twin's test asserts the same list.
    test(
      'equal dates: newest first, then by id — pages never overlap',
      () async {
        final r = PostgresReviewsRepository(pool);
        Map<String, dynamic> at(String id, DateTime when) => {
          ...rv('1'),
          'id': 'rev_tie_$id',
          'appointmentId': 'appt_tie_$id',
          'userId': 'u_tie_$id',
          'createdAt': when.toIso8601String(),
        };
        final same = DateTime.utc(2030, 6, 20, 9);
        // Inserted out of id order, all in the same instant, plus one older.
        for (final id in ['c', 'a', 'e', 'b', 'd']) {
          await r.upsertByAppointment(at(id, same));
        }
        await r.upsertByAppointment(at('z', DateTime.utc(2030, 6, 1, 9)));

        final ids = <String>[];
        for (final page in [1, 2, 3]) {
          final res = await r.listForProvider(
            'provider1',
            page: page,
            pageSize: 2,
          );
          expect(res.total, 6);
          ids.addAll(res.items.map((m) => m['id'] as String));
        }
        expect(ids, [
          'rev_tie_e',
          'rev_tie_d',
          'rev_tie_c',
          'rev_tie_b',
          'rev_tie_a',
          'rev_tie_z',
        ]);
        // The salon read's embedded preview is the same order: page 1.
        expect(
          (await r.recentForProvider('provider1', 3)).map((m) => m['id']),
          ['rev_tie_e', 'rev_tie_d', 'rev_tie_c'],
        );
      },
    );

    test(
      'ratingDistribution: per star, visible only (salon-reviews-summary)',
      () async {
        // `reviews.provider_id` references a real salon, and the shared
        // fixture salon carries other tests' reviews: measure the change.
        final r = PostgresReviewsRepository(pool);
        final before = await r.ratingDistribution('provider1');
        expect(before.keys.toSet(), {5, 4, 3, 2, 1});
        Map<String, dynamic> one(String appt, int rating) => {
          'id': 'rev_dist_$appt',
          'appointmentId': 'dist_$appt',
          'providerId': 'provider1',
          'userId': 'u_dist_$appt',
          'userName': 'U',
          'rating': rating,
          'text': 'ok',
          'verified': true,
          'photoUrls': const <String>[],
          'createdAt': DateTime.utc(2030, 7, 1).toIso8601String(),
        };
        await r.upsertByAppointment(one('1', 5));
        await r.upsertByAppointment(one('2', 5));
        await r.upsertByAppointment(one('3', 2));
        await r.upsertByAppointment(one('4', 1));
        await pool.execute(
          Sql.named(
            "UPDATE reviews SET moderation_status = 'hidden' "
            'WHERE appointment_id = @a',
          ),
          parameters: {'a': 'dist_4'},
        );
        final after = await r.ratingDistribution('provider1');
        expect(
          {for (final k in after.keys) k: after[k]! - before[k]!},
          {
            5: 2,
            4: 0,
            3: 0,
            2: 1,
            1: 0, // hidden: counts nowhere
          },
        );
        expect(await r.ratingDistribution('no-such-salon'), {
          5: 0,
          4: 0,
          3: 0,
          2: 0,
          1: 0,
        });
      },
    );

    test('reviewByAppointment finds a HIDDEN review too', () async {
      // The moderation filter every other read carries would be wrong here: a
      // hidden review still owns its photo objects, so filtering it out makes
      // its author's own resubmit fail on their own stored urls — the
      // moderation state leaking out as an unexplained 400 on a path that has
      // nothing to do with it.
      final r = PostgresReviewsRepository(pool);
      await r.upsertByAppointment(rv('7'));
      await pool.execute(
        Sql.named(
          "UPDATE reviews SET moderation_status = 'hidden' "
          'WHERE appointment_id = @a',
        ),
        parameters: {'a': '7'},
      );
      final got = await r.reviewByAppointment('7');
      expect(got, isNotNull, reason: 'hidden is still the author\'s review');
      expect(got!['photoUrls'], ['https://cdn/x.jpg']);
      expect(await r.reviewByAppointment('no-such-appt'), isNull);
    });
  });

  /// The statement that actually deletes production rows.
  ///
  /// `PostgresDeviceTokenRepository` had **no** coverage here at all, which is
  /// how an unscoped `DELETE` driven by a misclassified FCM error went
  /// unnoticed. `remove` is deliberately not user-scoped — the provider reports
  /// a dead token, not a user — so the test pins that, and pins that the
  /// user-scoped variant refuses to cross accounts.
  // The invitation contract on the REAL schema — `UNIQUE (provider_id,
  // email)` is what the in-memory twin never had: re-inviting a revoked or
  // expired address raised 23505 here and answered 500 in production.
  // docs/design/backend-team-reinvite.md
  group('PostgresMembershipRepository — invite, the twin contract', () {
    var n = 0;
    inviteContract(
      repo: () => PostgresMembershipRepository(pool),
      providerId: 'provider1', // seeded
      account: (email) async {
        n++;
        final reg =
            await PostgresProviderAuthRepository(
              pool,
              tokens: tokens,
              echoDevCode: true,
            ).register(
              email: email,
              authProvider: 'google',
              googleSub: 'sub-contract-$n',
              phoneNumber: '+22505000020${n.toString().padLeft(2, '0')}',
              businessName: 'Contract',
              businessType: 'salon',
            );
        return reg.provider!.id;
      },
    );
  });

  // The owner row on the REAL schema — `ON CONFLICT … DO UPDATE SET
  // account_id` re-pointed a manager's, an invited or a revoked row at the
  // caller, keeping its role (docs/design/backend-integrity-batch6.md §2.8).
  group('PostgresMembershipRepository — ensureOwner, the twin contract', () {
    var n = 0;
    ensureOwnerContract(
      repo: () => PostgresMembershipRepository(pool),
      providerId: 'provider1', // seeded
      account: (email) async {
        n++;
        final reg =
            await PostgresProviderAuthRepository(
              pool,
              tokens: tokens,
              echoDevCode: true,
            ).register(
              email: email,
              authProvider: 'google',
              googleSub:
                  'sub-owner-contract-$n-${DateTime.now().microsecondsSinceEpoch}',
              phoneNumber: '+22505000030${n.toString().padLeft(2, '0')}',
              businessName: 'Contract',
              businessType: 'salon',
            );
        return reg.provider!.id;
      },
    );
  });

  // B6.7 (migration 0042) — the Sign in with Apple refresh tokens: the same
  // contract as the in-memory twin, and the table refuses an unknown kind.
  group('PostgresAppleTokenRepository — the twin contract (0042)', () {
    final stamp = DateTime.now().microsecondsSinceEpoch;
    appleTokenRepositoryContract(
      repo: () => PostgresAppleTokenRepository(pool),
      id: (name) => 'apple-$name-$stamp',
    );

    test('a kind other than user / provider is refused by the table', () async {
      await expectLater(
        PostgresAppleTokenRepository(pool).keep(
          kind: 'admin',
          accountId: 'apple-admin-$stamp',
          clientId: 'ci.myweli.app',
          refreshToken: 'rt',
        ),
        throwsA(anything),
      );
    });
  });

  // docs/design/write-idempotency.md §3 — the same contract as the in-memory
  // twin, on the real table (migration 0040).
  group('PostgresIdempotencyStore — the twin contract', () {
    idempotencyContract(
      store: (now) => PostgresIdempotencyStore(pool, now: now),
      prefix: 'pg-${DateTime.now().microsecondsSinceEpoch}-',
    );
  });

  group('PostgresDeviceTokenRepository (module push)', () {
    test(
      'remove deletes exactly one token; removeForUser is owner-scoped',
      () async {
        final r = PostgresDeviceTokenRepository(pool);
        await r.upsert(
          token: 'tok-a',
          userId: 'dtu1',
          role: 'user',
          platform: 'android',
        );
        await r.upsert(
          token: 'tok-b',
          userId: 'dtu1',
          role: 'user',
          platform: 'ios',
        );
        await r.upsert(
          token: 'tok-c',
          userId: 'dtu2',
          role: 'user',
          platform: 'android',
        );

        // Unscoped: takes the one token and nothing adjacent.
        await r.remove('tok-a');
        expect(await r.tokensForUser('dtu1'), ['tok-b']);
        expect(await r.tokensForUser('dtu2'), ['tok-c']);

        // Scoped: dtu1 must not be able to remove dtu2's token.
        await r.removeForUser('dtu1', 'tok-c');
        expect(await r.tokensForUser('dtu2'), [
          'tok-c',
        ], reason: 'removeForUser is owner-scoped');

        await r.removeForUser('dtu2', 'tok-c');
        expect(await r.tokensForUser('dtu2'), isEmpty);
      },
    );

    test('devicesForUser returns each token with its platform', () async {
      // docs/design/web-pro-browser-push.md §4: the notifier tells the app
      // from browsers by this column.
      final r = PostgresDeviceTokenRepository(pool);
      await r.upsert(
        token: 'tok-web',
        userId: 'dtu3',
        role: 'provider',
        platform: 'web',
      );
      await r.upsert(
        token: 'tok-and',
        userId: 'dtu3',
        role: 'provider',
        platform: 'android',
      );
      expect((await r.devicesForUser('dtu3')).toSet(), {
        (token: 'tok-web', platform: 'web'),
        (token: 'tok-and', platform: 'android'),
      });
      await r.deleteForUser('dtu3');
    });

    test('removing a token that is already gone is a no-op', () async {
      // The prune loop can race two fan-outs to the same user.
      final r = PostgresDeviceTokenRepository(pool);
      await r.remove('never-existed');
      expect(await r.tokensForUser('dtu1'), isNot(contains('never-existed')));
    });
  });

  /// The publish-time trial start (docs/design/pro-companion-path.md §3.1)
  /// writes through `createIfAbsent`, and its whole claim is the SQL: `ON
  /// CONFLICT DO NOTHING`, where `create` says `DO UPDATE SET tier`. The
  /// in-memory twin proves the interface; only this proves the statement.
  group('PostgresSalonSubscriptionRepository (companion path)', () {
    /// `provider_subscriptions` references `providers(id)`, which `setUp`
    /// does not truncate — so each test makes its own salon and removes it
    /// on the way out, after the rows that name it.
    Future<String> freshSalon() async {
      final salon = await PostgresProvidersRepository(pool).createSalon(
        name: 'Salon Test Offre',
        category: 'salon',
        phoneNumber: '+2250700000043',
      );
      final id = salon['id'] as String;
      addTearDown(() async {
        for (final sql in const [
          'DELETE FROM audit_log WHERE target_id = @id',
          'DELETE FROM subscription_notices WHERE provider_id = @id',
          'DELETE FROM provider_subscriptions WHERE provider_id = @id',
          'DELETE FROM providers WHERE id = @id',
        ]) {
          await pool.execute(Sql.named(sql), parameters: {'id': id});
        }
      });
      return id;
    }

    test('createIfAbsent inserts once, then NEVER overwrites tier, clock or '
        'paid coverage', () async {
      final repo = PostgresSalonSubscriptionRepository(pool);
      final id = await freshSalon();
      final t1 = DateTime.utc(2027, 1, 1);
      final created = await repo.createIfAbsent(
        providerId: id,
        tier: 'business',
        trialEndsAt: t1,
      );
      expect(created.tier, 'business');
      expect(created.trialEndsAt.toUtc(), t1);
      final paid = DateTime.utc(2027, 2, 1);
      await repo.update(id, paidUntil: paid);

      final again = await repo.createIfAbsent(
        providerId: id,
        tier: 'pro',
        trialEndsAt: DateTime.utc(2030, 1, 1),
      );
      expect(again.tier, 'business', reason: 'the winner row is read back');
      expect(again.trialEndsAt.toUtc(), t1);
      expect(again.paidUntil?.toUtc(), paid);
      final stored = (await repo.byProvider(id))!;
      expect(stored.tier, 'business');
      expect(stored.trialEndsAt.toUtc(), t1);
    });

    test('two concurrent createIfAbsent calls leave exactly ONE row, and both '
        'callers see it', () async {
      final repo = PostgresSalonSubscriptionRepository(pool);
      final id = await freshSalon();
      final results = await Future.wait([
        repo.createIfAbsent(
          providerId: id,
          tier: 'pro',
          trialEndsAt: DateTime.utc(2027, 1, 1),
        ),
        repo.createIfAbsent(
          providerId: id,
          tier: 'reseau',
          trialEndsAt: DateTime.utc(2028, 1, 1),
        ),
      ]);
      expect(results[0].tier, results[1].tier);
      expect(results[0].trialEndsAt, results[1].trialEndsAt);
      final count = await pool.execute(
        Sql.named(
          'SELECT count(*)::int AS n FROM provider_subscriptions '
          'WHERE provider_id = @id',
        ),
        parameters: {'id': id},
      );
      expect(count.first.toColumnMap()['n'], 1);
    });

    test('create keeps its upsert: a later CHOICE switches the tier and keeps '
        'the clock (chooseOffer semantics unchanged)', () async {
      final repo = PostgresSalonSubscriptionRepository(pool);
      final id = await freshSalon();
      final t1 = DateTime.utc(2027, 1, 1);
      await repo.createIfAbsent(providerId: id, tier: 'pro', trialEndsAt: t1);

      final chosen = await repo.create(
        providerId: id,
        tier: 'business',
        trialEndsAt: DateTime.utc(2030, 1, 1),
      );
      expect(chosen.tier, 'business');
      expect(chosen.trialEndsAt.toUtc(), t1);
    });

    // docs/design/admin-salon-page-offer-payment.md §5.1. The stale reads are
    // what holds `IS NOT DISTINCT FROM`; the failing line, that the date and
    // the warnings roll back. That the line is itself sent on the transaction
    // is held by subscription/record_payment_test.dart.
    group('recordPayment — the twin contract', () {
      recordPaymentContract(
        repo: () => PostgresSalonSubscriptionRepository(pool),
        audit: () => PostgresAuditLogRepository(pool),
        salon: freshSalon,
      );
    });

    test('two « Marquer payé » at once from the same page: one recorded, one '
        'refused, one line', () async {
      final id = await freshSalon();
      final repo = PostgresSalonSubscriptionRepository(pool);
      final members = PostgresMembershipRepository(pool);
      final accounts = PostgresProviderAuthRepository(
        pool,
        tokens: tokens,
        echoDevCode: true,
      );
      final service = SalonSubscriptionService(
        repo,
        MembershipService(members, accounts),
        members,
        PostgresProvidersRepository(pool),
        accounts,
        clock: () => DateTime.utc(2026, 12, 5, 9),
      );
      final trialEndsAt = DateTime.utc(2027, 2, 23, 9);
      await repo.createIfAbsent(
        providerId: id,
        tier: 'pro',
        trialEndsAt: trialEndsAt,
      );

      final results = await Future.wait([
        for (var i = 0; i < 2; i++)
          service.markPaid(
            id,
            adminId: 'admin_1',
            months: 1,
            expectedPaidUntil: (value: null),
          ),
      ]);
      expect(results.where((r) => r.ok), hasLength(1));
      expect(results.where((r) => !r.ok).single.error, 'paid_until_changed');
      expect(
        (await repo.byProvider(id))!.paidUntil?.toUtc(),
        trialEndsAt.add(const Duration(days: 30)),
      );
      final count = await pool.execute(
        Sql.named(
          'SELECT count(*)::int AS n FROM audit_log '
          "WHERE target_id = @id AND action = 'subscription.paid'",
        ),
        parameters: {'id': id},
      );
      expect(count.first.toColumnMap()['n'], 1);
    });
  });

  // ---- B0.18: a salon goes public only once MyWeli validates it ----------
  // Migration 0044 (docs/design/salon-go-live-approval.md §2, §3). The
  // in-memory twin proves the interface; only these prove the statements:
  // the two upserts, the compare-and-sets, and the going-live that must
  // roll back BOTH writes when any part fails.
  group('salon validation (0044)', () {
    final stamp = DateTime.now().microsecondsSinceEpoch;
    var n = 0;

    /// A fresh `draft` salon, its rows removed on the way out: the members
    /// and the offer first (their foreign keys have no cascade), then the
    /// salon, which takes its validation and its history with it (ON DELETE
    /// CASCADE). `setUp` does not truncate `providers` (the seed must
    /// survive), so each test owns its deletes.
    Future<String> freshSalon({bool withOwner = true}) async {
      n++;
      final created = await PostgresProvidersRepository(pool).createSalon(
        name: 'Salon Validation $stamp $n',
        category: 'salon',
        phoneNumber: '+2250700000044',
      );
      final id = created['id'] as String;
      addTearDown(() async {
        for (final sql in const [
          'DELETE FROM provider_members WHERE provider_id = @id',
          'DELETE FROM provider_subscriptions WHERE provider_id = @id',
          'DELETE FROM providers WHERE id = @id',
        ]) {
          await pool.execute(Sql.named(sql), parameters: {'id': id});
        }
      });
      if (withOwner) {
        final email = 'owner-$stamp-$n@validation.pro';
        final reg =
            await PostgresProviderAuthRepository(
              pool,
              tokens: tokens,
              echoDevCode: true,
            ).register(
              email: email,
              authProvider: 'google',
              googleSub: 'sub-validation-$stamp-$n',
              phoneNumber:
                  '+22505000044${(n % 100).toString().padLeft(2, '0')}',
              businessName: 'Validation',
              businessType: 'salon',
            );
        await PostgresMembershipRepository(pool).ensureOwner(
          providerId: id,
          accountId: reg.provider!.id,
          email: email,
        );
      }
      return id;
    }

    // B20.1 (docs/design/admin-salons-list-owner.md §8, backend test 8):
    // the Salons list's service over the real tables, where a salon's
    // document is stored as JSON and every read builds a fresh map.
    test('the admin Salons list carries each salon\'s owner, read from the '
        'real tables', () async {
      final owned = await freshSalon();
      final alone = await freshSalon(withOwner: false);
      final providers = PostgresProvidersRepository(pool);
      final members = PostgresMembershipRepository(pool);
      final accounts = PostgresProviderAuthRepository(
        pool,
        tokens: tokens,
        echoDevCode: true,
      );
      final service = AdminProviderService(
        providers,
        PostgresAppointmentRepository(pool),
        InMemoryAuditLogRepository(),
        SalonSubscriptionService(
          PostgresSalonSubscriptionRepository(pool),
          MembershipService(members, accounts),
          members,
          providers,
          accounts,
        ),
        validations: PostgresSalonValidationRepository(pool),
        members: members,
        owners: SalonOwnerContacts(members, accounts),
        users: PostgresAuthRepository(pool, tokens: tokens, echoDevCode: true),
        disputes: PostgresDisputesRepository(pool),
      );

      // Scoped by a `q` only this group's salons match: `providers` is not
      // emptied between tests.
      final r = await service.list(q: 'Salon Validation $stamp', pageSize: 100);
      final rows = {
        for (final row
            in ((r.data! as Map)['items'] as List).cast<Map<String, dynamic>>())
          row['id'] as String: row,
      };
      final owner = (await members.activeOwnersOf([owned]))[owned]!;
      expect(rows[owned]!['owner'], {
        'accountId': owner.accountId,
        'email': owner.email,
        'phone': startsWith('+22505000044'),
        'reviewAccount': false,
      });
      expect(owner.email, contains('@'), reason: 'control: an address');
      expect(rows[alone]!.containsKey('owner'), isTrue);
      expect(rows[alone]!['owner'], isNull);
      expect(rows[owned]!['status'], 'draft');

      // A control, not the copy rule's guard: on Postgres every read builds
      // a fresh map, so a write on a row could never reach this one. The
      // guard is `test/admin_salons_list_test.dart`, on the in-memory store.
      expect((await providers.byId(owned))!.containsKey('owner'), isFalse);
    });

    group('the twin contract', () {
      salonValidationContract(
        world: () => (
          validations: PostgresSalonValidationRepository(pool),
          providers: PostgresProvidersRepository(pool),
          members: PostgresMembershipRepository(pool),
        ),
        salon: (w, {withOwner = true}) => freshSalon(withOwner: withOwner),
      );
    });

    group('the stage-2 reads — the twin contract', () {
      validationReadsContract(
        providers: () => PostgresProvidersRepository(pool),
        members: () => PostgresMembershipRepository(pool),
        accounts: () => PostgresProviderAuthRepository(
          pool,
          tokens: tokens,
          echoDevCode: true,
        ),
        salon: ({withOwner = true}) => freshSalon(withOwner: withOwner),
      );
    });

    group('providers.suspended_from — the twin contract', () {
      suspendedFromContract(
        repo: () => PostgresProvidersRepository(pool),
        salon: (_) => freshSalon(withOwner: false),
      );
    });

    // Decision 133: the cap on the place-change e-mails (migration 0045).
    group('salon_place_notices (0045)', () {
      // The row's holder and its watcher on a pool of their own: they never
      // wait behind the connections the racing calls hold (4 per pool).
      late Pool<void> side;
      setUpAll(() => side = createPool(url));
      tearDownAll(() => side.close());

      /// The sessions waiting on a lock in a statement on the cap's table.
      Future<int> waitingOnTheTable() async {
        final r = await side.execute(
          'SELECT count(*)::int FROM pg_stat_activity '
          "WHERE datname = current_database() AND wait_event_type = 'Lock' "
          "AND query LIKE '%salon_place_notices%'",
        );
        return r.first.first! as int;
      }

      /// The contract's races on Postgres, made certain ([ContendedRace]):
      /// the salon's row held `FOR UPDATE` by a transaction of [side], the
      /// calls started, the lock released only once every call waits on it.
      Future<List<T>> contended<T>(
        String id,
        List<Future<T> Function()> calls,
      ) async {
        late Future<List<T>> racing;
        await side.runTx((tx) async {
          final held = await tx.execute(
            Sql.named(
              'SELECT 1 FROM salon_place_notices WHERE provider_id = @p '
              'FOR UPDATE',
            ),
            parameters: {'p': id},
          );
          expect(held, hasLength(1), reason: 'the race needs the row');
          racing = Future.wait([for (final c in calls) c()]);
          final deadline = DateTime.now().add(const Duration(seconds: 10));
          while (await waitingOnTheTable() < calls.length) {
            if (DateTime.now().isAfter(deadline)) {
              racing.ignore();
              fail('the ${calls.length} calls never all waited on the row');
            }
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
        });
        return racing;
      }

      group('the twin contract', () {
        salonPlaceNoticeContract(
          repo: () => PostgresSalonPlaceNoticeRepository(pool),
          salon: () => freshSalon(withOwner: false),
          contended: contended,
        );
      });

      Future<int> rows(String id) async {
        final r = await pool.execute(
          Sql.named(
            'SELECT count(*)::int FROM salon_place_notices '
            'WHERE provider_id = @id',
          ),
          parameters: {'id': id},
        );
        return r.first.first! as int;
      }

      Future<void> report(String id) =>
          PostgresSalonPlaceNoticeRepository(pool).recordSave(
            id,
            DateTime.utc(2026, 11, 12, 9),
            after: {'phone': '+2250700000045', 'address': 'Rue 45'},
            fields: ['phone'],
          );

      test(
        'a salon deleted takes its row with it (ON DELETE CASCADE)',
        () async {
          final id = await freshSalon(withOwner: false);
          await report(id);
          expect(await rows(id), 1);
          await pool.execute(
            Sql.named('DELETE FROM providers WHERE id = @id'),
            parameters: {'id': id},
          );
          expect(await rows(id), 0);
        },
      );

      test('account erasure deletes the place last reported — the salon row '
          'stays, so no cascade would', () async {
        final id = await freshSalon();
        await report(id);
        final owner = (await PostgresMembershipRepository(
          pool,
        ).listForProvider(id)).firstWhere((m) => m.role == 'owner');
        final erased = await ProviderAccountService(
          PostgresProviderAuthRepository(
            pool,
            tokens: tokens,
            echoDevCode: true,
          ),
          PostgresProvidersRepository(pool),
          PostgresAppointmentRepository(pool),
          FakeStorageService(),
          PostgresMembershipRepository(pool),
          validations: PostgresSalonValidationRepository(pool),
          placeNotices: PostgresSalonPlaceNoticeRepository(pool),
          client: MockClient((_) async => http.Response('', 204)),
        ).deleteAccount(owner.accountId!);
        expect(erased.ok, isTrue, reason: '${erased.error}');
        expect(await PostgresProvidersRepository(pool).byId(id), isNotNull);
        expect(await rows(id), 0);
      });
    });

    test(
      'suspended_from is a column, not a key of the public document',
      () async {
        final id = await freshSalon(withOwner: false);
        await PostgresProvidersRepository(pool).setStatus(id, 'suspended');
        final r = await pool.execute(
          Sql.named(
            'SELECT suspended_from, data FROM providers WHERE id = @id',
          ),
          parameters: {'id': id},
        );
        final m = r.first.toColumnMap();
        expect(m['suspended_from'], 'draft');
        final data = m['data'];
        final doc = data is String ? jsonDecode(data) : data;
        expect((doc as Map).keys, isNot(contains('suspendedFrom')));
      },
    );

    test(
      'an older image lifting a suspension leaves the column set; the read '
      'goes through the status, so it means nothing once not suspended',
      () async {
        final id = await freshSalon(withOwner: false);
        final providers = PostgresProvidersRepository(pool);
        await providers.setStatus(id, 'suspended');
        // What an image from before 0044 runs: it has never heard of the
        // column.
        await pool.execute(
          Sql.named("UPDATE providers SET status = 'active' WHERE id = @id"),
          parameters: {'id': id},
        );
        expect(await providers.suspendedFrom(id), isNull);
        await providers.setStatus(id, 'suspended');
        expect(
          await providers.suspendedFrom(id),
          'active',
          reason: 'the stale value is overwritten by the next suspension',
        );
      },
    );

    test('the event table refuses an unknown kind, the state table an unknown '
        'state (the CHECKs)', () async {
      final id = await freshSalon(withOwner: false);
      await expectLater(
        pool.execute(
          Sql.named(
            'INSERT INTO salon_validations (provider_id, state) '
            "VALUES (@id, 'live')",
          ),
          parameters: {'id': id},
        ),
        throwsA(isA<ServerException>()),
      );
      await expectLater(
        pool.execute(
          Sql.named(
            'INSERT INTO salon_validation_events '
            "(provider_id, kind, occurred_at) VALUES (@id, 'deleted', now())",
          ),
          parameters: {'id': id},
        ),
        throwsA(isA<ServerException>()),
      );
    });

    test('P1 on the real schema: a pending and a refused salon stay out of '
        'discovery and the sitemap, and by-slug reads them hidden; a '
        'validated one is in', () async {
      final providers = PostgresProvidersRepository(pool);
      final repo = PostgresSalonValidationRepository(pool);
      final pendingId = await freshSalon();
      await repo.submit(pendingId, DateTime.utc(2026, 11, 12));
      final refusedId = await freshSalon();
      await repo.submit(refusedId, DateTime.utc(2026, 11, 12));
      await repo.decide(
        refusedId,
        from: ValidationStates.pending,
        to: ValidationStates.refused,
        adminId: 'admin_1',
        code: 'photos',
      );
      final liveId = await freshSalon();
      await repo.submit(liveId, DateTime.utc(2026, 11, 12));
      await repo.decide(
        liveId,
        from: ValidationStates.pending,
        to: ValidationStates.approved,
        adminId: 'admin_1',
      );
      expect(await repo.goLive(liveId), GoLiveOutcome.live);

      final listed = {for (final p in await providers.query()) p['id']};
      expect(listed, contains(liveId));
      for (final id in [pendingId, refusedId]) {
        expect(listed, isNot(contains(id)), reason: id);
        final slug = (await providers.byId(id))!['slug'] as String;
        expect(isPublicSalon(await providers.bySlug(slug)), isFalse);
      }
    });

    test('the self-heal is followed by a RE-READ on the real schema: a legacy '
        'salon whose catalogue lives in its tables asks — 202, never a false '
        'incomplete (§3.1 step 3)', () async {
      final providers = PostgresProvidersRepository(pool);
      final id = await freshSalon();
      for (var i = 1; i <= 3; i++) {
        await providers.addService(id, {
          'id': 'svc_${id}_$i',
          'name': 'Prestation $i',
          'description': '',
          'price': 5000.0,
          'priceMax': null,
          'durationMinutes': 30,
          'durationVariants': const <String, dynamic>{},
          'artistIds': const <String>[],
          'active': true,
        });
      }
      await providers.replaceAvailability(id, {
        'providerId': id,
        'weeklySchedule': {
          '0': [
            {
              'startTime': '2024-01-01T08:00:00.000Z',
              'endTime': '2024-01-01T18:00:00.000Z',
              'isAvailable': true,
            },
          ],
        },
        'breaks': const <String, dynamic>{},
        'blockedDates': const <String>[],
        'bufferMinutes': 0,
      });
      await providers.updateGallery(id, const [
        'https://img.test/a.jpg',
        'https://img.test/b.jpg',
        'https://img.test/c.jpg',
      ]);
      // The rest of the profile, with a LEGACY commune by name: no areaId.
      final blob = await providers.updateProfile(id, {
        'description': 'Salon complet à Cocody.',
        'address': 'Rue des Jardins',
        'commune': 'Cocody',
        'latitude': 5.35,
        'longitude': -3.99,
      });
      expect((await providers.byId(id))!['areaId'], isNull);
      // Setup, and the bug this pins: what updateProfile hands back is the
      // raw blob, without the catalogue's tables — gating it says
      // « services » is missing.
      expect(SalonProvisioningService.publishGate(blob!), contains('services'));
      expect(
        SalonProvisioningService.publishGate((await providers.byId(id))!),
        isEmpty,
      );

      final r = await SalonProvisioningService(
        providers,
        PostgresProviderAuthRepository(pool, tokens: tokens, echoDevCode: true),
        PostgresMembershipRepository(pool),
        validations: PostgresSalonValidationRepository(pool),
      ).publish(id);
      expect(r.error, isNull, reason: '${r.data}');
      expect(r.accepted, isTrue);
      expect((await providers.byId(id))!['areaId'], 'cocody');
      expect(
        (await PostgresSalonValidationRepository(pool).get(id))!.state,
        ValidationStates.pending,
      );
    });

    test('§9.3 the roll-forward, by hand after a rollback: the listing names '
        'every salon an older image left public without a validation; the '
        'requeue puts the ones with no row or a refusal in the queue; '
        'nothing else moves; a second run finds nothing', () async {
      final providers = PostgresProvidersRepository(pool);
      final repo = PostgresSalonValidationRepository(pool);
      final asked = DateTime.utc(2026, 11, 12);
      // The seed's public salons are validated, as the dev boot does: the
      // roll-forward acts on the whole table, and must find only ours.
      await backfillSalonValidationsForDev(pool, env: Env.dev);

      // Published by the older image without ever asking.
      final noRow = await freshSalon();
      await providers.setStatus(noRow, 'active');
      // Refused, then published by the older image anyway.
      final refusedLive = await freshSalon();
      await repo.submit(refusedLive, asked);
      await repo.decide(
        refusedLive,
        from: ValidationStates.pending,
        to: ValidationStates.refused,
        adminId: 'admin_1',
        code: 'test_salon',
        note: 'Salon de démonstration.',
      );
      await providers.setStatus(refusedLive, 'active');
      // Asked, then published by the older image: in the queue already.
      final pendingLive = await freshSalon();
      await repo.submit(pendingLive, asked);
      await providers.setStatus(pendingLive, 'active');
      // Validated and live; a draft never asked; a refused draft: untouched.
      final live = await freshSalon();
      await repo.submit(live, asked);
      await repo.decide(
        live,
        from: ValidationStates.pending,
        to: ValidationStates.approved,
        adminId: 'admin_1',
      );
      expect(await repo.goLive(live), GoLiveOutcome.live);
      final draft = await freshSalon();
      final refusedDraft = await freshSalon();
      await repo.submit(refusedDraft, asked);
      await repo.decide(
        refusedDraft,
        from: ValidationStates.pending,
        to: ValidationStates.refused,
        adminId: 'admin_1',
        code: 'photos',
      );

      final listed = {
        for (final r in await pool.execute(kSalonValidationRollForwardList))
          r.toColumnMap()['id'],
      };
      expect(listed, containsAll([noRow, refusedLive, pendingLive]));
      for (final id in [live, draft, refusedDraft]) {
        expect(listed, isNot(contains(id)), reason: id);
      }

      await pool.execute(kSalonValidationRollForward);

      for (final id in [noRow, refusedLive]) {
        final v = (await repo.get(id))!;
        expect(v.state, ValidationStates.pending, reason: id);
        expect(v.submittedAt, isNotNull, reason: id);
        expect(v.refusalCode, isNull, reason: id);
        expect(v.refusalNote, isNull, reason: id);
        expect(v.decidedBy, isNull, reason: id);
      }
      expect((await repo.events(noRow)).map((e) => e.kind), [
        ValidationEventKinds.submitted,
      ]);
      final history = await repo.events(refusedLive);
      expect(history.map((e) => e.kind), [
        ValidationEventKinds.submitted,
        ValidationEventKinds.refused,
        ValidationEventKinds.submitted,
      ]);
      expect(history[1].refusalCode, 'test_salon', reason: 'history kept');
      expect(await repo.events(pendingLive), hasLength(1));
      expect((await repo.get(live))!.wentLive, isTrue);
      expect(await repo.get(draft), isNull);
      expect((await repo.get(refusedDraft))!.state, ValidationStates.refused);
      // Status untouched: deciding is the admin's.
      expect((await providers.byId(noRow))!['status'], 'active');

      final queued = {
        for (final v in (await repo.queue(
          ValidationStates.pending,
          pageSize: 1000,
        )).items)
          v.providerId,
      };
      expect(queued, containsAll([noRow, refusedLive, pendingLive]));

      await pool.execute(kSalonValidationRollForward);
      expect(await repo.events(noRow), hasLength(1));
      expect(await repo.events(refusedLive), hasLength(3));
    });

    group(
      'the backfill — migration 0044 and the dev-only boot step (§3.7)',
      () {
        /// Clears whatever row [ids] hold, so the backfill below is the one
        /// that writes — a salon created after the migration has none anyway;
        /// this keeps the test true if one ever does.
        Future<void> clear(List<String> ids) => pool.execute(
          Sql.named(
            'DELETE FROM salon_validations WHERE provider_id = ANY(@ids)',
          ),
          parameters: {'ids': ids},
        );

        test('active, and unpublished for non-payment, are validated and live; '
            'nothing else is', () async {
          final providers = PostgresProvidersRepository(pool);
          final subs = PostgresSalonSubscriptionRepository(pool);
          final active = await freshSalon(withOwner: false);
          await providers.setStatus(active, 'active');
          final unpaid = await freshSalon(withOwner: false);
          await subs.createIfAbsent(
            providerId: unpaid,
            tier: 'pro',
            trialEndsAt: DateTime.utc(2026, 1, 1),
          );
          await subs.update(unpaid, unpublishedAt: DateTime.utc(2026, 2, 1));
          // A draft with a running offer (a website choice before any
          // validation): never public, so never validated by the backfill.
          final chose = await freshSalon(withOwner: false);
          await subs.createIfAbsent(
            providerId: chose,
            tier: 'pro',
            trialEndsAt: DateTime.utc(2027, 1, 1),
          );
          final draft = await freshSalon(withOwner: false);
          final suspended = await freshSalon(withOwner: false);
          await providers.setStatus(suspended, 'suspended');
          await clear([active, unpaid, chose, draft, suspended]);

          await backfillSalonValidationsForDev(pool, env: Env.dev);

          final repo = PostgresSalonValidationRepository(pool);
          for (final id in [active, unpaid]) {
            final v = (await repo.get(id))!;
            expect(v.state, ValidationStates.approved, reason: id);
            expect(v.wentLive, isTrue, reason: id);
            expect(v.submittedAt, isNull, reason: 'never asked');
            expect(v.decidedBy, isNull, reason: 'no admin decided');
          }
          for (final id in [chose, draft, suspended]) {
            expect(await repo.get(id), isNull, reason: id);
          }
          expect(
            await repo.events(active),
            isEmpty,
            reason: 'no history made up',
          );
        });

        test('idempotent, and it never overwrites a decision', () async {
          final providers = PostgresProvidersRepository(pool);
          final repo = PostgresSalonValidationRepository(pool);
          final live = await freshSalon(withOwner: false);
          await providers.setStatus(live, 'active');
          // An active salon whose row is a refusal (§9.3: an older image
          // published it; the admin refused it by hand): the backfill must
          // not turn that into a validation.
          final refused = await freshSalon(withOwner: false);
          await repo.submit(refused, DateTime.utc(2026, 11, 12));
          await repo.decide(
            refused,
            from: ValidationStates.pending,
            to: ValidationStates.refused,
            adminId: 'admin_1',
            code: 'test_salon',
          );
          await providers.setStatus(refused, 'active');
          await clear([live]);

          await backfillSalonValidationsForDev(pool, env: Env.dev);
          final first = (await repo.get(live))!;
          await backfillSalonValidationsForDev(pool, env: Env.dev);
          final second = (await repo.get(live))!;
          expect(second.wentLiveAt, first.wentLiveAt, reason: 'insert-only');
          expect(second.decidedAt, first.decidedAt);
          expect((await repo.get(refused))!.state, ValidationStates.refused);
        });
      },
    );
  });

  // ---- Client account deletion on the REAL schema (B6.10) -----------------
  // The Pro deletion has run here since the 2026-10-14 production 500; the
  // client's ran only on the in-memory twins, which have no foreign keys and
  // none of the real statements. A victim and a bystander with the same
  // footprint, erased through the production service over the real schema:
  // the victim keeps nothing personal, the bystander keeps everything.
  // docs/design/backend-integrity-batch6.md §2.10
  group('client account deletion — on the real schema (B6.10)', () {
    final stamp = DateTime.now().microsecondsSinceEpoch;

    Future<int> count(String sql, Map<String, Object?> parameters) async {
      final r = await pool.execute(Sql.named(sql), parameters: parameters);
      return r.first.first! as int;
    }

    Future<String> user(String phone) async {
      final auth = PostgresAuthRepository(
        pool,
        tokens: tokens,
        echoDevCode: true,
      );
      final v = await auth.verifyOtp(
        phone,
        (await auth.requestOtp(phone)).devCode!,
      );
      return v.user!.id;
    }

    test(
      'the victim keeps nothing personal; the bystander keeps everything',
      () async {
        final devices = PostgresDeviceTokenRepository(pool);
        final notifications = PostgresNotificationsRepository(pool);
        final prefs = PostgresNotificationPrefsRepository(pool);
        final favorites = PostgresFavoritesRepository(pool);
        final reviews = PostgresReviewsRepository(pool);
        final appointments = PostgresAppointmentRepository(pool);
        final idem = PostgresIdempotencyStore(pool);
        final appleTokens = PostgresAppleTokenRepository(pool);

        final victim = await user(
          '+2250700${(stamp % 10000).toString().padLeft(4, '0')}91',
        );
        final bystander = await user(
          '+2250700${(stamp % 10000).toString().padLeft(4, '0')}92',
        );

        // A review both report — so the bystander's report must survive.
        await reviews.upsertByAppointment({
          'id': 'b610-target-$stamp',
          'appointmentId': 'b610-appt-target-$stamp',
          'userId': 'someone-else',
          'userName': 'Kouassi',
          'providerId': 'provider1',
          'rating': 1,
          'text': 'Bof',
          'createdAt': '2026-03-10T10:00:00.000Z',
        });

        var hour = 8;
        for (final uid in [victim, bystander]) {
          hour += 1;
          await devices.upsert(
            token: 'b610-tok-$uid',
            userId: uid,
            role: 'user',
            platform: 'android',
          );
          await notifications.add(
            userId: uid,
            type: 'booking_confirmed',
            title: 'Rendez-vous confirmé',
            body: 'Salon Excellence',
          );
          await prefs.update(uid, reminders: false, marketing: false);
          await favorites.add(uid, 'provider1');
          await appointments.create({
            'id': 'b610-appt-$uid',
            // Since migration 0049 the column refuses a booking without one,
            // as the booking service always stamps it (B14.2).
            'currency': 'XOF',
            'userId': uid,
            'providerId': 'provider1',
            'serviceIds': ['service1'],
            'clientName': 'Awa',
            'clientPhone': '+2250700000001',
            'notes': 'Allergique',
            'appointmentDate':
                '2026-03-${(stamp % 20 + 1).toString().padLeft(2, '0')}T${hour.toString().padLeft(2, '0')}:00:00.000Z',
            'status': 'completed',
            'totalPrice': 15000,
            'createdAt': '2026-03-01T10:00:00.000Z',
          });
          await reviews.upsertByAppointment({
            'id': 'b610-review-$uid',
            'appointmentId': 'b610-appt-$uid',
            'userId': uid,
            'userName': 'Awa',
            'providerId': 'provider1',
            'rating': 5,
            'text': 'Très bien',
            'createdAt': '2026-03-11T10:00:00.000Z',
          });
          await reviews.addReport('b610-target-$stamp', uid, 'spam');
          await idem.claim(
            accountId: uid,
            route: '/appointments',
            key: 'k-b610-0001',
            fingerprint: 'f',
          );
          await idem.complete(
            accountId: uid,
            route: '/appointments',
            key: 'k-b610-0001',
            status: 201,
            body: '{}',
          );
          // B6.7 — a Sign in with Apple token (0042).
          await appleTokens.keep(
            kind: 'user',
            accountId: uid,
            clientId: 'ci.myweli.app',
            refreshToken: 'rt-b610-$uid',
          );
        }

        final providerAuth = PostgresProviderAuthRepository(
          pool,
          tokens: tokens,
          echoDevCode: true,
        );
        final service = UserErasureService(
          PostgresAuthRepository(pool, tokens: tokens, echoDevCode: true),
          devices,
          notifications,
          prefs,
          favorites,
          reviews,
          appointments,
          ClientsService(
            providerAuth,
            MembershipService(PostgresMembershipRepository(pool), providerAuth),
            PostgresAuthRepository(pool, tokens: tokens, echoDevCode: true),
            PostgresClientsRepository(pool),
            appointments,
            PostgresProviderAuditLogRepository(pool),
          ),
          FakeStorageService(),
          idempotency: idem,
          // No key: nothing is revoked at Apple, the rows go all the same.
          apple: AppleTokenService(
            appleTokens,
            AppleSignInKeys.none,
            log: (_) {},
          ),
          client: MockClient((_) async => http.Response('', 204)),
        );

        final r = await service.eraseUser(victim);
        expect(r.ok, isTrue, reason: '${r.error}');

        // Per table: the victim's rows, then the bystander's.
        final perUser = {
          'users': 'SELECT count(*)::int FROM users WHERE id = @u',
          'device_tokens':
              'SELECT count(*)::int FROM device_tokens WHERE user_id = @u',
          'notifications':
              'SELECT count(*)::int FROM notifications WHERE user_id = @u',
          'notification_preferences':
              'SELECT count(*)::int FROM notification_preferences '
              'WHERE user_id = @u',
          'favorites': 'SELECT count(*)::int FROM favorites WHERE user_id = @u',
          'reviews (authored)':
              'SELECT count(*)::int FROM reviews WHERE user_id = @u',
          'review_reports':
              'SELECT count(*)::int FROM review_reports '
              'WHERE reporter_user_id = @u',
          'idempotency_keys':
              'SELECT count(*)::int FROM idempotency_keys WHERE account_id = @u',
          'apple_tokens':
              "SELECT count(*)::int FROM apple_tokens WHERE account_kind = 'user' "
              'AND account_id = @u',
        };
        for (final e in perUser.entries) {
          expect(await count(e.value, {'u': victim}), 0, reason: e.key);
          expect(
            await count(e.value, {'u': bystander}),
            greaterThan(0),
            reason: e.key,
          );
        }

        // The content survives, the person does not: the booking is stripped
        // (the salon keeps its book), the review is tombstoned.
        final appt = (await pool.execute(
          Sql.named(
            'SELECT client_name, client_phone, notes FROM appointments '
            'WHERE id = @id',
          ),
          parameters: {'id': 'b610-appt-$victim'},
        )).single;
        expect(appt, [null, null, null]);
        final keptAppt = (await pool.execute(
          Sql.named('SELECT client_name FROM appointments WHERE id = @id'),
          parameters: {'id': 'b610-appt-$bystander'},
        )).single;
        expect(keptAppt, ['Awa']);
        expect(
          await count('SELECT count(*)::int FROM reviews WHERE id = @id', {
            'id': 'b610-review-$victim',
          }),
          1,
          reason: 'the review text stays for the salon',
        );
      },
    );
  });

  // ---- Provider account deletion on the REAL schema (T53) -----------------
  // Production answered 500 `ForeignKeyViolationException` to every
  // `DELETE /me/provider` from a salon owner (2026-10-14, revision
  // myweli-api-00037-zzq): the service REVOKED the account's
  // `provider_members` rows — an UPDATE that keeps `account_id` — and the
  // identity delete then met `provider_members.account_id`, a foreign key
  // with no ON DELETE action. Every deletion test ran on the in-memory twins,
  // which have no foreign keys at all. These run the production wiring
  // (`dependencies.dart`) over the real schema.
  // docs/design/backend-provider-deletion-member-fk.md
  group('provider account deletion — on the real schema (T53)', () {
    PostgresProviderAuthRepository authRepo() =>
        PostgresProviderAuthRepository(pool, tokens: tokens, echoDevCode: true);

    ProviderAccountService service() => ProviderAccountService(
      authRepo(),
      PostgresProvidersRepository(pool),
      PostgresAppointmentRepository(pool),
      FakeStorageService(),
      PostgresMembershipRepository(pool),
      devices: PostgresDeviceTokenRepository(pool),
      notifications: PostgresNotificationsRepository(pool),
      client: MockClient((_) async => http.Response('', 204)),
    );

    Future<int> count(String sql, Map<String, Object?> parameters) async {
      final r = await pool.execute(Sql.named(sql), parameters: parameters);
      return r.first.first! as int;
    }

    /// An owner exactly as production makes one: a draft salon, the account
    /// linked to it, and the owner membership row
    /// (`SalonProvisioningService.ensureSalon`).
    Future<({String id, String salonId})> owner(
      String email,
      String phone,
    ) async {
      final salon = await PostgresProvidersRepository(pool).createSalon(
        name: 'Salon $email',
        category: 'salon',
        phoneNumber: phone,
      );
      final salonId = salon['id'] as String;
      final reg = await authRepo().register(
        email: email,
        authProvider: 'google',
        googleSub: 'sub-$email',
        phoneNumber: phone,
        businessName: 'Salon',
        businessType: 'salon',
        providerId: salonId,
      );
      final id = reg.provider!.id;
      await PostgresMembershipRepository(
        pool,
      ).ensureOwner(providerId: salonId, accountId: id, email: email);
      return (id: id, salonId: salonId);
    }

    // docs/design/backend-integrity-batch6.md §2.3 (B6.3): on the real
    // schema the address is a column AND a document key; both go.
    test('the erased owner’s salon keeps its name, loses its numbers and '
        'its address', () async {
      final providers = PostgresProvidersRepository(pool);
      final o = await owner('b63-owner@test.pro', '+2250500006301');
      await providers.updateProfile(o.salonId, {
        'name': 'Chez Awa B63',
        'address': 'Rue des Jardins, Cocody',
        'whatsapp': '+2250500006302',
        // B0.22 §3.1: the pin goes with the address.
        'latitude': 5.35,
        'longitude': -3.99,
      });
      await providers.updateDepositPolicy(o.salonId, {
        'depositRequired': true,
        'depositPercentage': 0.3,
        'depositMobileMoneyOperator': 'orange',
        'depositMobileMoneyNumber': '+2250500006303',
      });

      final r = await service().deleteAccount(o.id);
      expect(r.ok, isTrue, reason: '${r.error}');

      // The address column (search) by SQL; the document through the
      // repository's own reader (`data` is stored as an encoded string).
      final column = (await pool.execute(
        Sql.named('SELECT name, address FROM providers WHERE id = @id'),
        parameters: {'id': o.salonId},
      )).single;
      expect(column[0], 'Chez Awa B63', reason: 'the name stays');
      expect(column[1], '', reason: 'the address column');
      final doc = (await providers.byId(o.salonId))!;
      expect(doc['name'], 'Chez Awa B63');
      expect(doc['phoneNumber'], '', reason: 'the phone');
      expect(doc['address'], '', reason: 'the address in the document');
      expect(doc['whatsapp'], isNull, reason: 'WhatsApp');
      expect(doc['depositMobileMoneyNumber'], isNull, reason: 'the number');
      expect(doc['depositMobileMoneyOperator'], isNull, reason: 'the operator');
      expect(doc['depositRequired'], isFalse, reason: 'no deposit, no number');
      expect(doc['latitude'], isNull, reason: 'the pin (B0.22)');
      expect(doc['longitude'], isNull, reason: 'the pin (B0.22)');
    });

    test('a salon owner with a team is erased — the production path, end to '
        'end', () async {
      final members = PostgresMembershipRepository(pool);
      final providers = PostgresProvidersRepository(pool);
      final devices = PostgresDeviceTokenRepository(pool);
      final notifications = PostgresNotificationsRepository(pool);

      final o = await owner('del-owner@test.pro', '+2250500001001');
      await providers.setStatus(o.salonId, 'active');

      // A teammate in the owner's salon — their row must survive.
      final mate = (await authRepo().register(
        email: 'del-mate@test.pro',
        authProvider: 'google',
        googleSub: 'sub-del-mate',
        phoneNumber: '+2250500001002',
        businessName: 'Mate',
        businessType: 'salon',
      )).provider!.id;
      final mateInvite = await members.invite(
        providerId: o.salonId,
        email: 'del-mate@test.pro',
        role: 'staff',
        artistId: 'a1',
        expiresAt: DateTime.now().add(const Duration(days: 7)),
      );
      await members.activate(mateInvite!.id, mate);

      // A second salon where the owner is only STAFF: the row goes with the
      // identity, the salon itself is untouched (R6 — member-only salons).
      final other = await owner('del-other@test.pro', '+2250500001003');
      await providers.setStatus(other.salonId, 'active');
      final staffInvite = await members.invite(
        providerId: other.salonId,
        email: 'del-owner@test.pro',
        role: 'staff',
        artistId: 'a1',
        expiresAt: DateTime.now().add(const Duration(days: 7)),
      );
      await members.activate(staffInvite!.id, o.id);

      await devices.upsert(
        token: 'tok-del-owner',
        userId: o.id,
        role: 'provider',
        platform: 'ios',
      );
      await notifications.add(
        userId: o.id,
        type: 'system',
        title: 'Bienvenue',
        body: 'Votre salon est prêt.',
      );
      expect(
        await count(
          'SELECT count(*)::int FROM provider_members WHERE account_id = @a',
          {'a': o.id},
        ),
        2,
        reason: 'the control: the owner row and the staff row exist',
      );

      final r = await service().deleteAccount(o.id);

      expect(r.ok, isTrue);
      expect(r.error, isNull);
      expect(await authRepo().accountById(o.id), isNull);
      expect(
        await count(
          'SELECT count(*)::int FROM provider_members WHERE account_id = @a',
          {'a': o.id},
        ),
        0,
        reason: 'a member row never outlives its account',
      );
      expect(
        await count(
          'SELECT count(*)::int FROM provider_refresh_tokens '
          'WHERE account_id = @a',
          {'a': o.id},
        ),
        0,
      );
      expect((await providers.byId(o.salonId))!['status'], 'draft');
      // Scoped: the teammate keeps their seat, the other salon its owner and
      // its listing.
      expect(await members.activeMember(mate, o.salonId), isNotNull);
      expect(await members.activeMember(other.id, other.salonId), isNotNull);
      expect((await providers.byId(other.salonId))!['status'], 'active');
      expect(await devices.tokensForUser(o.id), isEmpty);
      expect(await notifications.listForUser(o.id, limit: 10), isEmpty);
    });

    test('no foreign key into an identity table can block its delete', () async {
      // The class of the defect, not just its instance: a table added later
      // that references an identity without ON DELETE would re-open the same
      // 500 on the same button. Each row is (table.column → identity, action);
      // `a`/`r` (no action / restrict) block the delete.
      final rows = await pool.execute('''
SELECT c.conrelid::regclass::text, a.attname::text,
       c.confrelid::regclass::text, c.confdeltype::text
FROM pg_constraint c
JOIN pg_attribute a ON a.attrelid = c.conrelid AND a.attnum = ANY (c.conkey)
WHERE c.contype = 'f'
  AND c.confrelid IN ('users'::regclass, 'provider_users'::regclass,
                      'admins'::regclass)''');
      final all = [for (final r in rows) '${r[0]}.${r[1]} → ${r[2]}: ${r[3]}'];
      // Not vacuous: the refresh-token tables of all three identities and the
      // member table are found.
      expect(all.length, greaterThanOrEqualTo(4), reason: all.join('\n'));
      expect(
        all.where((r) => !r.endsWith(': c') && !r.endsWith(': n')),
        isEmpty,
        reason: all.join('\n'),
      );
    });

    test('a failed identity delete changes nothing — the sessions survive '
        '(one transaction)', () async {
      final reg = await authRepo().register(
        email: 'del-atomic@test.pro',
        authProvider: 'google',
        googleSub: 'sub-del-atomic',
        phoneNumber: '+2250500001004',
        businessName: 'Atomic',
        businessType: 'salon',
      );
      final id = reg.provider!.id;
      Future<int> sessions() => count(
        'SELECT count(*)::int FROM provider_refresh_tokens '
        'WHERE account_id = @a',
        {'a': id},
      );
      final before = await sessions();
      expect(before, greaterThan(0));

      // A dependent row the delete cannot pass: a probe table, created and
      // dropped here (a TEMP table cannot reference a permanent one).
      await pool.execute(
        'CREATE TABLE deletion_blocker_probe '
        '(account_id text REFERENCES provider_users(id))',
      );
      try {
        await pool.execute(
          Sql.named('INSERT INTO deletion_blocker_probe VALUES (@a)'),
          parameters: {'a': id},
        );

        await expectLater(
          authRepo().deleteAccount(id),
          throwsA(isA<ServerException>()),
        );

        expect(await authRepo().accountById(id), isNotNull);
        expect(
          await sessions(),
          before,
          reason:
              'the sessions were deleted before the failing statement — the '
              'account is left signed out and undeletable',
        );
      } finally {
        await pool.execute('DROP TABLE IF EXISTS deletion_blocker_probe');
      }
    });

    test('a deletion that fails at the identity keeps the team rows — nothing '
        'of the account is lost before the last step', () async {
      // The rows go WITH the identity (0038's cascade, inside its
      // transaction), never before it: deleted first, a failed identity
      // delete lost them for good, and in between an account with no
      // membership at all let GET /me/provider auto-create a salon for a
      // staff account (adversarial review of 959c9634).
      final o = await owner('del-order@test.pro', '+2250500001005');
      Future<int> rows() => count(
        'SELECT count(*)::int FROM provider_members WHERE account_id = @a',
        {'a': o.id},
      );
      expect(await rows(), 1, reason: 'the control: the owner row exists');

      await pool.execute(
        'CREATE TABLE deletion_blocker_probe '
        '(account_id text REFERENCES provider_users(id))',
      );
      try {
        await pool.execute(
          Sql.named('INSERT INTO deletion_blocker_probe VALUES (@a)'),
          parameters: {'a': o.id},
        );

        await expectLater(
          service().deleteAccount(o.id),
          throwsA(isA<ServerException>()),
        );

        expect(await authRepo().accountById(o.id), isNotNull);
        expect(
          await rows(),
          1,
          reason: 'the team row was deleted before the identity delete failed',
        );
      } finally {
        await pool.execute('DROP TABLE IF EXISTS deletion_blocker_probe');
      }
    });

    // docs/design/product-questions-batch8.md §2.6 (B8.6, decision 32): the
    // deletion is a sequence of replayable steps, not one transaction — and
    // the answer to a failure in the middle is « Réessayez ». So the retry
    // must FINISH it: everything the first attempt erased stays erased, and
    // what it could not reach goes now.
    test('a deletion that fails at the identity, then a retry: everything '
        'is erased', () async {
      final o = await owner('del-retry@test.pro', '+2250500001006');
      Future<int> teamRows() => count(
        'SELECT count(*)::int FROM provider_members WHERE account_id = @a',
        {'a': o.id},
      );

      await pool.execute(
        'CREATE TABLE deletion_blocker_probe '
        '(account_id text REFERENCES provider_users(id))',
      );
      try {
        await pool.execute(
          Sql.named('INSERT INTO deletion_blocker_probe VALUES (@a)'),
          parameters: {'a': o.id},
        );
        await expectLater(
          service().deleteAccount(o.id),
          throwsA(isA<ServerException>()),
        );
        // Halfway: the salon is already unpublished and its contact erased;
        // the identity and its team row are still there.
        final halfway = await PostgresProvidersRepository(pool).byId(o.salonId);
        expect(halfway?['status'], 'draft');
        expect(halfway?['phoneNumber'], '');
        expect(await authRepo().accountById(o.id), isNotNull);
        expect(await teamRows(), 1);
      } finally {
        await pool.execute('DROP TABLE IF EXISTS deletion_blocker_probe');
      }

      // The retry, as « Réessayez » asks.
      final retry = await service().deleteAccount(o.id);

      expect(retry.ok, isTrue, reason: 'the retry did not finish: $retry');
      expect(await authRepo().accountById(o.id), isNull);
      expect(await teamRows(), 0);
      final salon = await PostgresProvidersRepository(pool).byId(o.salonId);
      expect(salon?['status'], 'draft', reason: 'the salon stays unpublished');
      expect(salon?['phoneNumber'], '', reason: 'and its contact erased');
    });
  });
}

/// Counts the rows each statement brings back from the server.
class _CountingPool implements Pool<void> {
  _CountingPool(this._inner);

  final Pool<void> _inner;
  final rowsSent = <int>[];

  @override
  Future<Result> execute(
    Object query, {
    Object? parameters,
    bool ignoreRows = false,
    QueryMode? queryMode,
    Duration? timeout,
  }) async {
    final result = await _inner.execute(
      query,
      parameters: parameters,
      ignoreRows: ignoreRows,
      queryMode: queryMode,
      timeout: timeout,
    );
    rowsSent.add(result.length);
    return result;
  }

  @override
  dynamic noSuchMethod(Invocation i) =>
      throw StateError('a read reached the database another way');
}
