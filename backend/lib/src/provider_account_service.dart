import 'package:http/http.dart' as http;

import 'access/membership_repository.dart';
import 'appointments/appointment_repository.dart';
import 'auth/apple_tokens.dart';
import 'auth/demo_seam.dart';
import 'auth/provider_auth_repository.dart';
import 'idempotency/idempotency_store.dart';
import 'maintenance/salon_purge_repository.dart';
import 'maintenance/salon_purge_service.dart';
import 'net/outside_limits.dart';
import 'notifications/notifications_repository.dart';
import 'providers_repository.dart';
import 'push/device_token_repository.dart';
import 'site/site_rebuild_notifier.dart';
import 'storage/storage_service.dart';
import 'validation/salon_place_notice_repository.dart';
import 'validation/salon_validation_repository.dart';

/// Provider ACCOUNT lifecycle (audit 11.5 — threat T53): the deletion flow
/// that the `/me/provider` route delegates to. Orchestrates the demo lock
/// (T69), the future-bookings gate, the salon unpublish, the KYC storage
/// erasure and the identity delete. Design:
/// docs/design/pro-account-deletion-export.md; the demo lock:
/// docs/design/demo-account-deletion-lock.md.
class ProviderAccountService {
  ProviderAccountService(
    this._auth,
    this._providers,
    this._appointments,
    this._storage,
    this._memberships, {
    DeviceTokenRepository? devices,
    NotificationsRepository? notifications,
    IdempotencyStore? idempotency,
    AppleTokenService? apple,
    http.Client? client,
    Duration storageLimit = kStorageRequestLimit,
    SiteRebuildNotifier? rebuild,
    SalonValidationRepository? validations,
    SalonPlaceNoticeRepository? placeNotices,
    SalonPurgeRepository? purgeQueue,
    SalonPurgeNotifier? purgeNotifier,
    SalonPurgeMode purgeMode = SalonPurgeMode.rehearse,
  }) : _devices = devices,
       _notifications = notifications,
       _idempotency = idempotency,
       _apple = apple,
       _storageLimit = storageLimit,
       _client = LimitedClient(kStorageCallLimit, inner: client),
       _rebuild = rebuild ?? NoopSiteRebuildNotifier(),
       _validations = validations,
       _placeNotices = placeNotices,
       _purgeQueue = purgeQueue,
       _purgeNotifier = purgeNotifier,
       _purgeMode = purgeMode;

  final ProviderAuthRepository _auth;
  final ProvidersRepository _providers;
  final AppointmentRepository _appointments;
  final StorageService _storage;
  final MembershipRepository _memberships;

  /// L1/T59: optional so the existing constructions in tests keep compiling —
  /// but wired in `dependencies.dart`, so production always has them.
  final DeviceTokenRepository? _devices;
  final NotificationsRepository? _notifications;

  /// The kept answers of its writes (docs/design/write-idempotency.md §6) —
  /// a manual booking's holds the client's name and phone for 24 h.
  final IdempotencyStore? _idempotency;
  final http.Client _client;

  /// For ALL the documents one deletion erases: storage that stops answering
  /// must not hold it one wait per document.
  final Duration _storageLimit;
  final SiteRebuildNotifier _rebuild;

  /// Sign in with Apple (B6.7) — optional for the same reason; wired in
  /// `dependencies.dart`.
  final AppleTokenService? _apple;

  /// B0.18 §3.4 — optional for the same reason; wired in `dependencies.dart`
  /// (`salon_validation_wiring_test.dart` pins it).
  final SalonValidationRepository? _validations;

  /// B0.18, decision 133 — optional for the same reason; wired in
  /// `dependencies.dart` (`salon_place_notice_wiring_test.dart` pins it).
  final SalonPlaceNoticeRepository? _placeNotices;

  /// B0.24 (decisions 153–158) — optional for the same reason; wired in
  /// `dependencies.dart` (`salon_purge_wiring_test.dart` pins it). Each owned
  /// salon is queued for the purge; its clock starts, and its active members
  /// are e-mailed, only while real purges are on
  /// (docs/design/deleted-owner-salon-purge.md §6.2).
  final SalonPurgeRepository? _purgeQueue;
  final SalonPurgeNotifier? _purgeNotifier;
  final SalonPurgeMode _purgeMode;

  /// Delete the account behind [accountId]. Error codes: `forbidden`
  /// (unknown account), `demo_account_locked` (the store-review demo
  /// identity, T69 — answered first, nothing is written), `future_bookings`
  /// (settle the agenda first).
  /// What an erased owner's salons lose (B6.3): the contact numbers, the
  /// address, and the deposit that needed the Mobile Money number — and,
  /// since B0.22 (decision 137), the map pin with the address: the null pin
  /// of a new salon, which every reader already draws. The commune, the city
  /// and `areaId` stay. Design: docs/design/pro-deletion-erase-gaps.md §3.1.
  static const Map<String, dynamic> _erasedContact = {
    'phoneNumber': '',
    'address': '',
    'whatsapp': null,
    'depositMobileMoneyNumber': null,
    'depositMobileMoneyOperator': null,
    'depositRequired': false,
    'latitude': null,
    'longitude': null,
  };

  /// R6 (T53): every salon [account] OWNS — the scalar link plus its active
  /// owner rows among [rows] (its memberships). Member-only salons are never
  /// touched. The one definition: [deleteAccount] hides exactly these, and
  /// the support lookup (`AdminProviderAccountService.lookup`) shows them to
  /// the owner before the yes, so the two can never disagree. Pure: the
  /// caller reads [rows].
  static Set<String> ownedSalonIds(
    ProviderAccount account,
    Iterable<Member> rows,
  ) => {
    if (account.providerId != null) account.providerId!,
    for (final m in rows)
      if (m.role == 'owner' && m.status == 'active') m.providerId,
  };

  Future<({bool ok, String? error})> deleteAccount(String accountId) async {
    final account = await _auth.accountById(accountId);
    if (account == null) return (ok: false, error: 'forbidden');

    // The demo review account (T69) may not delete itself. Its credential is
    // PUBLIC (printed in both stores' review notes), the Pro app offers
    // account deletion, and nothing recreates the identity automatically
    // (it can only be registered again by hand, into a new EMPTY salon): one
    // reviewer trying the feature on the shared account would end every
    // later review.
    //
    // FIRST, before the agenda gate below. That gate holds only while the
    // weekly reset's two upcoming bookings exist, and the account can clear
    // them itself — the answer must not depend on the day. Nothing past this
    // line runs: no unpublish, no KYC erasure, no device, notification or
    // membership write, no identity delete.
    //
    // Keyed on the CALLER's own e-mail (the caller is the subject, as for
    // salon creation) against the compile-time demo constant, and in the
    // service, not the route, so no future caller can route around it.
    // Design: docs/design/demo-account-deletion-lock.md.
    if (isDemoIdentity(account.email ?? '')) {
      return (ok: false, error: 'demo_account_locked');
    }

    final owned = ownedSalonIds(
      account,
      await _memberships.listForAccount(accountId),
    );
    // Every owned salon settles its agenda first — no surprise
    // mass-cancellations anywhere in the fleet.
    final now = DateTime.now().toUtc();
    for (final providerId in owned) {
      final open = await _appointments.listForProvider(providerId);
      final hasFuture = open.any((a) {
        final status = a['status'] as String?;
        if (status != 'pending' && status != 'confirmed') return false;
        final date = DateTime.tryParse(a['appointmentDate'] as String? ?? '');
        return date != null && date.isAfter(now);
      });
      if (hasFuture) return (ok: false, error: 'future_bookings');
    }
    // Unpublish, don't destroy: T51 hides drafts everywhere while bookings,
    // reviews and the CRM keep resolving (business history ≠ identity).
    //
    // The prior status is read per salon because the fire below must be
    // GUARDED: an owner whose salons were all draft (or suspended) changes
    // nothing in the prebuilt slug set, and an unguarded fire would recreate
    // the build-nothing-but-burn-the-cooldown defect this slice removed from
    // salon creation.
    var anyWasActive = false;
    for (final providerId in owned) {
      final before = await _providers.byId(providerId);
      if (before?['status'] == 'active') anyWasActive = true;
      await _providers.setStatus(providerId, 'draft');
      // The salon outlives its owner — its name and history stay for the
      // clients — but the PERSON's numbers and address do not (decision 17,
      // docs/design/backend-integrity-batch6.md §2.3). A deposit without a
      // number is no deposit: off.
      await _providers.updateProfile(providerId, _erasedContact);
      // B0.18 §3.4: a request waiting in the admin's queue goes — nobody is
      // left to run the salon — and the admin's free-text notes go from the
      // salon's validation and its history (the codes stay). A validated
      // salon keeps its validation: it stays with the salon, not the person.
      await _validations?.deletePending(providerId);
      await _validations?.clearNotes(providerId);
      // Decision 133: the place last reported to the admin — the person's
      // phone and address among it — and any summary still owed go too. The
      // salon row stays, so its foreign key's cascade would not.
      await _placeNotices?.forget(providerId);
    }
    // Once for the whole account, after the loop — one erasure, one build.
    if (anyWasActive) {
      await _rebuild.requestRebuild('account.erased');
    }

    // Erase the KYC objects from the private bucket (T53 — « définitive »
    // means the documents too). Own-prefix keys only (defense in depth); a
    // storage hiccup never blocks the account erasure — the rows go next,
    // making any survivor unreachable.
    final time = SharedLimit(_storageLimit);
    for (final doc in account.kycDocs) {
      final key = doc['key'] as String?;
      if (key == null || !key.startsWith('kyc/$accountId/')) continue;
      try {
        final url = _storage.presignDelete(key: key, bucket: StorageBucket.kyc);
        await time.run(() => _client.delete(Uri.parse(url)));
      } catch (_) {
        // Tolerated: uuid-named + private + rows deleted ⇒ unreachable.
      }
    }

    // L1/T59: the SAME defect the consumer side had. This flow settled the
    // agenda, unpublished the salons and erased the KYC documents, and never
    // touched either of these — so a deleted salon owner's phone kept ringing.
    // Before the identity delete, like everything else here.
    await _devices?.deleteForUser(accountId);
    await _notifications?.deleteForUser(accountId);
    await _idempotency?.deleteForAccount(accountId);

    // B6.7 (App Store 5.1.1(v)): revoke the Sign in with Apple authorization
    // and forget the token — never blocking, and before the identity, so a
    // failed delete retries into an empty list. The demo identity never gets
    // here (locked above). docs/design/backend-integrity-batch6.md §13.
    await _apple?.revokeAll(kind: 'provider', accountId: accountId);

    final ok = await _auth.deleteAccount(accountId);
    if (!ok) return (ok: false, error: 'forbidden');

    // Module `access` (drift §2.3-2): the identity's memberships die with it
    // — a member row must never outlive its account. DELETED, not revoked:
    // a revoked row keeps `account_id`, a foreign key to the identity, and
    // until 0038 that key had no ON DELETE action — so the identity delete
    // answered 500 to every salon owner in production (2026-10-14).
    //
    // AFTER the identity, never before. In Postgres 0038's cascade has
    // already removed the rows inside the identity's transaction, and this
    // finds none; it is what the in-memory twin, which has no foreign keys,
    // needs. Deleted first, a failed identity delete lost them for good, and
    // in between an account with no membership let GET /me/provider
    // auto-create a salon for a staff account.
    // docs/design/backend-provider-deletion-member-fk.md
    await _memberships.deleteAllForAccount(accountId);

    // B0.18 §3.2: the owner rows are gone now, so no going-live can win any
    // more — it needs an active owner. One may have won in the window
    // above, between hiding the salons and deleting the identity (the KYC
    // deletes and the Apple revoke are network calls): a validation decided
    // before `deletePending` ran, its going-live landing after the hide,
    // takes the salon public with its contact wiped and nobody to run it —
    // and nothing later hides it. So hide again, now that nothing can undo
    // it: a compare-and-set from `active`, touching only a salon that came
    // back, and the prebuilt set shrinks once more.
    var cameBack = false;
    for (final providerId in owned) {
      final hidden = await _providers.compareAndSetStatus(
        providerId,
        from: 'active',
        to: 'draft',
      );
      if (hidden != null) cameBack = true;
    }
    if (cameBack) await _rebuild.requestRebuild('account.erased');

    // B0.24 §6.2: the deletion stamps each owned salon — after the identity,
    // so a failed delete stamps nothing. It OVERWRITES a row a creation's
    // ownerless instant left. Best effort: the job's step 1 records any salon
    // a failed stamp missed, the night it sees it.
    final startClock = _purgeMode == SalonPurgeMode.execute;
    for (final providerId in owned) {
      try {
        await _purgeQueue?.stampDeletion(
          providerId,
          now,
          startClock: startClock,
        );
      } catch (_) {
        continue;
      }
      // Decision 156: told the day their clock starts, never before.
      if (startClock) {
        await _purgeNotifier?.clockStarted(
          providerId,
          now.add(kSalonPurgeRetention),
        );
      }
    }
    return (ok: true, error: null);
  }
}
