import 'dart:math';

import 'auth_repository.dart'
    show
        LogoutResult,
        OtpRequestResult,
        RefreshResult,
        TokenPair,
        kProSessionLimits,
        logoutUnknown,
        refreshExpired,
        refreshGrace,
        refreshInvalid,
        refreshReused,
        refreshRotated,
        sessionExpired,
        withinRefreshGrace;
import 'tokens.dart';

/// Public-facing provider-account fields. Mirrors the app's `ProviderUser` DTO
/// (and the OpenAPI `ProviderUser` schema) field-for-field. `kycDocs` holds the
/// submitted KYC document metadata + private storage keys (design:
/// docs/design/pro-kyc.md).
class ProviderAccount {
  ProviderAccount({
    required this.id,
    required this.phoneNumber,
    required this.businessName,
    required this.businessType,
    required this.createdAt,
    this.name,
    this.email,
    this.emailVerified = false,
    this.authProvider,
    this.googleSub,
    this.appleSub,
    this.address,
    this.verificationStatus = 'pending',
    this.rejectionReason,
    this.providerId,
    this.kycDocs = const [],
  });

  final String id;

  /// Salon CONTACT phone (required at registration — clients/Myweli must be
  /// able to call). Not an identity since the auth overhaul
  /// (docs/design/pro-auth-social.md).
  final String phoneNumber;
  final String businessName;
  final String businessType;
  final DateTime createdAt;
  String? name;

  /// Identity email (Google/Apple/email-OTP) — unique per account.
  String? email;
  bool emailVerified;
  String? authProvider; // google | apple | email | phone (legacy)
  String? googleSub;
  String? appleSub;
  String? address;
  String verificationStatus;
  String? rejectionReason;
  String? providerId;
  List<Map<String, dynamic>> kycDocs;

  /// The admin KYC queue's one definition (docs/design/admin-kyc-queue-submitted.md
  /// §4.1): `pending` **and** at least one document. `pending` alone is every
  /// account ever made — the column defaults to it, neither INSERT sets it,
  /// and the demo reset writes it with an empty list — so the queue used to
  /// list team members and salons that never sent a thing.
  bool get awaitsKycReview =>
      verificationStatus == 'pending' && kycDocs.isNotEmpty;

  Map<String, dynamic> toJson() => {
    'id': id,
    'phoneNumber': phoneNumber,
    'name': name,
    'businessName': businessName,
    'businessType': businessType,
    'email': email,
    'authProvider': authProvider,
    'address': address,
    'verificationStatus': verificationStatus,
    'rejectionReason': rejectionReason,
    'kycDocs': kycDocs,
    'createdAt': createdAt.toIso8601String(),
    'providerId': providerId,
  };
}

/// A server-written KYC stamp: `DateTime.toUtc().toIso8601String()`
/// (`kyc_service.dart`). The Postgres queue's `ORDER BY` uses the SAME pattern
/// to decide what it casts, so both backends agree on which stamps count.
final RegExp kycStampPattern = RegExp(
  r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d+)?Z$',
);

/// When the account last submitted its KYC: the newest `submittedAt` among
/// [docs]. Every document of one submission is stamped in the same loop, kept
/// ones included, so this is the latest submission's time; a resubmission
/// after a refusal moves it. Null when no document carries a parsable stamp —
/// never the account's creation time, which is what the queue used to show as
/// « Soumis le » (docs/design/admin-kyc-queue-submitted.md §4.1, §4.3).
DateTime? kycSubmittedAt(List<Map<String, dynamic>> docs) {
  DateTime? latest;
  for (final d in docs) {
    final raw = d['submittedAt'];
    if (raw is! String || !kycStampPattern.hasMatch(raw)) continue;
    final t = DateTime.tryParse(raw);
    if (t == null) continue;
    if (latest == null || t.isAfter(latest)) latest = t;
  }
  return latest;
}

/// What [ProviderAuthRepository.submitKyc] did (B0.22 — design:
/// docs/design/pro-deletion-erase-gaps.md §3.2).
///
/// - [account]: the updated account; null when the account is unknown or the
///   write was [refused].
/// - [refused]: a pass-through key was no longer in the row under the lock,
///   so nothing was written.
/// - [lockedKeys]: the keys the row held under the lock — the PREVIOUS list
///   after a write, the CURRENT one after a refusal; empty for an unknown
///   account. The caller deletes from it after the transaction, never inside.
typedef KycWrite = ({
  ProviderAccount? account,
  bool refused,
  List<String> lockedKeys,
});

/// The keys of a stored KYC list, in order — entries without a string key
/// (never written by the service) are skipped, as every reader skips them.
List<String> kycKeysOf(List<Map<String, dynamic>> docs) => [
  for (final d in docs)
    if (d['key'] is String) d['key'] as String,
];

/// Verify outcome: the provider account + a freshly issued token pair (access
/// JWT role `provider` + a rotating opaque refresh token).
typedef ProviderVerifyResult = ({
  bool ok,
  String? error,
  ProviderAccount? provider,
  TokenPair? tokens,
});

/// Provider auth store + security logic (docs/BACKEND.md §3): hashed OTP with an
/// attempt/resend budget, mirroring the consumer flow. In-memory now; a Postgres
/// impl satisfies the same interface in a follow-up.
abstract interface class ProviderAuthRepository {
  /// Link a salon to an account (salon provisioning —
  /// docs/design/pro-salon-lifecycle.md §2). Idempotent.
  Future<void> linkProvider(String accountId, String providerId);

  // --- Auth overhaul (docs/design/pro-auth-social.md) ------------------------

  /// LOGIN-ONLY with verified identity-provider claims: match by [sub] → else
  /// by **verified** [email], only to an account that proved that address
  /// (decision 287), linking the sub where the account has none for this
  /// provider. One that already has ANOTHER sub for it is never relinked: the
  /// sign-in is refused, `social_link_taken` (decision 284). A salon is never
  /// auto-created (`provider_not_found`) — registration carries required
  /// business fields. Design: docs/design/auth-store-twins.md §5.1.
  Future<ProviderVerifyResult> loginWithSocial({
    required String provider,
    required String sub,
    String? email,
    bool emailVerified = false,
  });

  /// Email OTP, keyed on a provider-scoped store (a consumer with the same
  /// email must not collide).
  Future<OtpRequestResult> requestEmailOtp(String email);

  /// Give back one resend spent on a message we ourselves declined to send.
  ///
  /// The budget refuses AFTER `requestEmailOtp` has already decremented the
  /// allowance, so without this a global ceiling becomes a per-user lockout
  /// that outlasts the hour causing it — the user burns all four resends on
  /// mail that never left, then gets a hard `otp_resend_limit` that survives
  /// the window reset. Clamped at the maximum and scoped to an unexpired row,
  /// so it can neither inflate an allowance nor revive a stale one.
  ///
  /// Deliberately NOT called for a provider failure: that was a real delivery
  /// attempt. Design: docs/design/backend-email-send-budget.md §9.
  Future<void> refundEmailOtpResend(String email);

  /// LOGIN-ONLY email verify: a correct code with no account that proved the
  /// address returns `provider_not_found` **without consuming the code**, so
  /// the register screen can reuse it (it stays TTL/attempt-bounded).
  /// **Not** for an address an unproven account holds (a row older than the
  /// auth overhaul): register then answers `provider_exists`, so such an
  /// address can neither sign in nor sign up. B16.4a deploys only once
  /// decision 287's production read counts no such account
  /// (docs/design/auth-store-twins.md §5.2, §9).
  Future<ProviderVerifyResult> verifyEmailOtp(String email, String code);

  /// Registration = identity + business fields in one shot, returning a live
  /// session. The identity is proven EITHER by the route (Google/Apple token
  /// verification → [googleSub]/[appleSub]) OR by [emailCode] when
  /// [authProvider] is `email`: checked here, in the transaction that creates
  /// the account, and spent only by that creation. A refusal
  /// (`provider_exists`, a lost race included) leaves the code valid, and only
  /// the e-mail path touches a code. Design: docs/design/auth-store-twins.md
  /// §5.2 (decision 285).
  Future<ProviderVerifyResult> register({
    required String businessName,
    required String businessType,
    required String phoneNumber,
    required String email,
    required String authProvider,
    String? emailCode,
    String? googleSub,
    String? appleSub,
    String? address,
    String? providerId,
  });

  /// Exchange a refresh token for a fresh pair (mirrors the consumer flow).
  /// Exactly one exchange rotates the presented token; another presentation
  /// within `kRefreshReuseGrace` (30 s) of that rotation gets a sibling in the
  /// same family; after the grace it is reuse and revokes the whole family.
  /// Design: docs/design/backend-refresh-rotation-atomic.md. Since F3 an
  /// unrotated token past `kProSessionLimits` is `expired`
  /// (docs/design/backend-session-end.md §3.1).
  Future<RefreshResult> refresh(String refreshToken);

  /// Deletes the whole family of [refreshToken], repeated until nothing is
  /// left; other families of the account are untouched (F3 §3.2).
  Future<LogoutResult> logout(String refreshToken);

  /// The provider account for an id (the access-token `sub`), or null — used to
  /// authorize pro actions (resolve the account → the Provider it manages).
  Future<ProviderAccount?> accountById(String id);

  /// [accountById] for a set, in ONE round trip — the admin validation
  /// queue's owner contact and KYC count (B0.18 §3.5), which would otherwise
  /// read one account per row. Unknown ids are absent from the map.
  Future<Map<String, ProviderAccount>> accountsByIds(Iterable<String> ids);

  /// The account behind [email] (trimmed, case-insensitive), or null.
  Future<ProviderAccount?> accountByEmail(String email);

  /// Store submitted KYC [docs] for the account and reset verification to
  /// `pending` (clearing any prior rejection). (Design: docs/design/pro-kyc.md.)
  ///
  /// **A compare under a row lock** (B0.22 — design:
  /// docs/design/pro-deletion-erase-gaps.md §3.2): in one step the row's
  /// current keys are read under a lock; if any key of [passThrough] — the
  /// stored keys the request re-sent rather than just promoted — is no longer
  /// among them, nothing is written and the result is [KycWrite.refused].
  /// Otherwise the list is replaced and the PREVIOUS keys come back, for the
  /// caller to delete the ones the new list leaves out. An empty
  /// [passThrough] (the demo reset, the tests) is never refused.
  Future<KycWrite> submitKyc(
    String accountId,
    List<Map<String, dynamic>> docs, {
    Set<String> passThrough = const {},
  });

  /// Admin: accounts with the given verification [status], newest-first,
  /// paginated. (Design: docs/design/admin-console.md.) **Not the KYC queue:**
  /// `pending` here is every account that was never verified or refused,
  /// documents or not — use [listKycQueue] for « awaiting review ».
  Future<({List<ProviderAccount> items, int total})> listByVerificationStatus(
    String status, {
    int page,
    int pageSize,
  });

  /// Admin KYC queue: the accounts that [ProviderAccount.awaitsKycReview] —
  /// `pending` with at least one document — **oldest submission first**
  /// ([kycSubmittedAt]; no parsable stamp → last), then by id. Paginated.
  /// (Design: docs/design/admin-kyc-queue-submitted.md §4.2.)
  Future<({List<ProviderAccount> items, int total})> listKycQueue({
    int page,
    int pageSize,
  });

  /// Admin: set an account's verification [status] (`verified`/`rejected`) and
  /// optional [rejectionReason]. Returns the updated account, or null if absent.
  Future<ProviderAccount?> setVerification(
    String accountId, {
    required String status,
    String? rejectionReason,
  });

  /// Erase the account identity (audit 11.5 — AUTH-004 for pros): the account
  /// row (KYC docs live on it), its OTP state and EVERY refresh token go; all
  /// sessions die. The salon LISTING is handled by the caller (unpublished,
  /// not destroyed). Returns false when the id is unknown.
  Future<bool> deleteAccount(String accountId);

  /// A BARE member account for an invitation-accept (module `access` R2b):
  /// no business fields, no salon — the membership is the relationship.
  /// Verifies identity exactly like [register] (email OTP consumed here;
  /// Google/Apple verified by the route). Dedup like register.
  Future<ProviderVerifyResult> createMemberAccount({
    required String email,
    required String authProvider,
    String? emailCode,
    String? googleSub,
    String? appleSub,
  });
}

class _Otp {
  _Otp({
    required this.codeHash,
    required this.expiresAt,
    required this.attemptsLeft,
    required this.resendsLeft,
  });
  final String codeHash;
  final DateTime expiresAt;
  int attemptsLeft;
  int resendsLeft;
}

class _Refresh {
  _Refresh({
    required this.accountId,
    required this.familyId,
    required this.createdAt,
    required this.familyStartedAt,
  });
  final String accountId;
  final String familyId;

  /// The idle clock and the absolute clock (F3 §3.1).
  final DateTime createdAt;
  final DateTime familyStartedAt;

  /// When this token was rotated; null while it is still unused.
  DateTime? rotatedAt;
}

class InMemoryProviderAuthRepository implements ProviderAuthRepository {
  @override
  Future<void> linkProvider(String accountId, String providerId) async {
    _byId[accountId]?.providerId = providerId;
  }

  InMemoryProviderAuthRepository({
    required TokenService tokens,
    required bool echoDevCode,
    Duration otpValidity = const Duration(minutes: 5),
    int maxAttempts = 5,
    int maxResends = 3,
    DateTime Function()? clock,
  }) : _tokens = tokens,
       _echoDevCode = echoDevCode,
       _otpValidity = otpValidity,
       _maxAttempts = maxAttempts,
       _maxResends = maxResends,
       _clock = clock ?? DateTime.now;

  final TokenService _tokens;
  final bool _echoDevCode;
  final Duration _otpValidity;
  final int _maxAttempts;
  final int _maxResends;
  final Random _random = Random.secure();

  /// Drives the refresh reuse grace and the session limits (F3) — the
  /// Postgres twin reads the database's `now()` there, and a test must step
  /// past 30 s or 30 days without sleeping. OTP expiry still reads the wall
  /// clock.
  final DateTime Function() _clock;

  final Map<String, _Refresh> _refreshByHash = {};
  final Map<String, ProviderAccount> _byId = {};
  final Map<String, ProviderAccount> _byEmail = {}; // lowercased email
  final Map<String, ProviderAccount> _bySocial = {}; // '<provider>:<sub>'
  final Map<String, _Otp> _emailOtps = {}; // lowercased email

  /// **A test seam, not a writer:** marks account [accountId]'s address
  /// unproven, the state of a row older than the auth overhaul
  /// (`email_verified` was added with `DEFAULT false`, `migrations.dart:556`),
  /// so the link contract can hold that row on this twin as it does on
  /// Postgres by SQL (docs/design/auth-store-twins.md §2.2, decision 287). No
  /// route reaches it.
  void plantUnprovenEmailForTest(String accountId) =>
      _byId[accountId]!.emailVerified = false;

  @override
  Future<ProviderAccount?> accountById(String id) async => _byId[id];

  @override
  Future<Map<String, ProviderAccount>> accountsByIds(
    Iterable<String> ids,
  ) async => {
    for (final id in ids)
      if (_byId[id] != null) id: _byId[id]!,
  };

  @override
  Future<ProviderAccount?> accountByEmail(String email) async =>
      _byEmail[email.trim().toLowerCase()];

  @override
  Future<KycWrite> submitKyc(
    String accountId,
    List<Map<String, dynamic>> docs, {
    Set<String> passThrough = const {},
  }) async {
    final account = _byId[accountId];
    if (account == null) {
      return (account: null, refused: false, lockedKeys: const <String>[]);
    }
    // The twin of Postgres's `FOR UPDATE`: no `await` between this read and
    // the write below, so no other submit can land in between.
    final locked = kycKeysOf(account.kycDocs);
    if (!passThrough.every(locked.contains)) {
      return (account: null, refused: true, lockedKeys: locked);
    }
    account
      ..kycDocs = List<Map<String, dynamic>>.from(docs)
      ..verificationStatus = 'pending'
      ..rejectionReason = null;
    return (account: account, refused: false, lockedKeys: locked);
  }

  @override
  Future<({List<ProviderAccount> items, int total})> listByVerificationStatus(
    String status, {
    int page = 1,
    int pageSize = 20,
  }) async {
    final all =
        _byId.values.where((a) => a.verificationStatus == status).toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final start = (page - 1) * pageSize;
    final items = start >= all.length
        ? <ProviderAccount>[]
        : all.sublist(start, (start + pageSize).clamp(0, all.length));
    return (items: items, total: all.length);
  }

  @override
  Future<({List<ProviderAccount> items, int total})> listKycQueue({
    int page = 1,
    int pageSize = 20,
  }) async {
    final all = _byId.values.where((a) => a.awaitsKycReview).toList()
      ..sort((a, b) {
        final ta = kycSubmittedAt(a.kycDocs);
        final tb = kycSubmittedAt(b.kycDocs);
        // Postgres' `ASC NULLS LAST`, then `id ASC`.
        if (ta != null && tb != null) {
          final byTime = ta.compareTo(tb);
          if (byTime != 0) return byTime;
        } else if (ta != null || tb != null) {
          return ta == null ? 1 : -1;
        }
        return a.id.compareTo(b.id);
      });
    final start = (page - 1) * pageSize;
    final items = start >= all.length
        ? <ProviderAccount>[]
        : all.sublist(start, (start + pageSize).clamp(0, all.length));
    return (items: items, total: all.length);
  }

  @override
  Future<ProviderAccount?> setVerification(
    String accountId, {
    required String status,
    String? rejectionReason,
  }) async {
    final account = _byId[accountId];
    if (account == null) return null;
    account
      ..verificationStatus = status
      ..rejectionReason = rejectionReason;
    return account;
  }

  @override
  Future<ProviderVerifyResult> loginWithSocial({
    required String provider,
    required String sub,
    String? email,
    bool emailVerified = false,
  }) async {
    // Only google and apple have a link, as on Postgres (its sub column).
    if (provider != 'google' && provider != 'apple') {
      throw ArgumentError.value(provider, 'provider');
    }
    final key = '$provider:$sub';
    final emailKey = email?.trim().toLowerCase();
    var account = _bySocial[key];
    if (account == null && emailKey != null && emailVerified) {
      // Link only on a verified email (T33/T35), only to an account that
      // proved it (decision 287), and never over another sub for this
      // provider (decision 284): docs/design/auth-store-twins.md §5.1.
      final holder = _byEmail[emailKey];
      if (holder != null && holder.emailVerified) {
        final linked = provider == 'google'
            ? holder.googleSub
            : holder.appleSub;
        if (linked != null && linked != sub) {
          return (
            ok: false,
            error: 'social_link_taken',
            provider: null,
            tokens: null,
          );
        }
        _bySocial[key] = holder;
        if (provider == 'google') holder.googleSub = sub;
        if (provider == 'apple') holder.appleSub = sub;
        account = holder;
      }
    }
    if (account == null) {
      // Never auto-create a salon — registration carries business fields.
      return (
        ok: false,
        error: 'provider_not_found',
        provider: null,
        tokens: null,
      );
    }
    return (
      ok: true,
      error: null,
      provider: account,
      tokens: _issueInFamily(account.id, _newId('fam')),
    );
  }

  @override
  Future<void> refundEmailOtpResend(String email) async {
    final stored = _emailOtps[email.trim().toLowerCase()];
    if (stored == null) return;
    if (DateTime.now().toUtc().isAfter(stored.expiresAt)) return;
    if (stored.resendsLeft >= _maxResends) return;
    stored.resendsLeft += 1;
  }

  @override
  Future<OtpRequestResult> requestEmailOtp(String email) async {
    final key = email.trim().toLowerCase();
    final issued = _issueOtpIn(_emailOtps, key);
    if (issued == null) {
      return (
        ok: false,
        error: 'otp_resend_limit',
        code: null,
        devCode: null,
        expiresInSeconds: 0,
      );
    }
    return (
      ok: true,
      error: null,
      code: issued.code,
      devCode: issued.devCode,
      expiresInSeconds: issued.expiresInSeconds,
    );
  }

  @override
  Future<ProviderVerifyResult> verifyEmailOtp(String email, String code) async {
    final key = email.trim().toLowerCase();
    final error = _checkOtpIn(_emailOtps, key, code, consume: false);
    if (error != null) {
      return (ok: false, error: error, provider: null, tokens: null);
    }
    final account = _byEmail[key];
    if (account == null || !account.emailVerified) {
      // Correct code, no salon that proved the address (decision 287) → the
      // register screen reuses this code.
      return (
        ok: false,
        error: 'provider_not_found',
        provider: null,
        tokens: null,
      );
    }
    _emailOtps.remove(key);
    return (
      ok: true,
      error: null,
      provider: account,
      tokens: _issueInFamily(account.id, _newId('fam')),
    );
  }

  @override
  Future<ProviderVerifyResult> register({
    required String businessName,
    required String businessType,
    required String phoneNumber,
    required String email,
    required String authProvider,
    String? emailCode,
    String? googleSub,
    String? appleSub,
    String? address,
    String? providerId,
  }) async {
    final emailKey = email.trim().toLowerCase();
    // Email-identity registrations prove inbox ownership here, atomically
    // with creation (Google/Apple were verified by the route).
    // Checked, not spent: a refusal below keeps the code, and only the
    // creation spends it (decision 285). No `await` between the check and
    // the creation, so this twin cannot race.
    if (authProvider == 'email') {
      final error = _checkOtpIn(
        _emailOtps,
        emailKey,
        emailCode ?? '',
        consume: false,
      );
      if (error != null) {
        return (ok: false, error: error, provider: null, tokens: null);
      }
    }
    if (_byEmail.containsKey(emailKey) ||
        (googleSub != null && _bySocial.containsKey('google:$googleSub')) ||
        (appleSub != null && _bySocial.containsKey('apple:$appleSub'))) {
      return (
        ok: false,
        error: 'provider_exists',
        provider: null,
        tokens: null,
      );
    }
    final account = ProviderAccount(
      id: _newId('provider'),
      phoneNumber: phoneNumber,
      businessName: businessName,
      businessType: businessType,
      email: emailKey,
      emailVerified: true,
      authProvider: authProvider,
      googleSub: googleSub,
      appleSub: appleSub,
      address: address,
      providerId: providerId,
      createdAt: DateTime.now().toUtc(),
    );
    _byId[account.id] = account;
    _byEmail[emailKey] = account;
    if (googleSub != null) _bySocial['google:$googleSub'] = account;
    if (appleSub != null) _bySocial['apple:$appleSub'] = account;
    if (authProvider == 'email') _emailOtps.remove(emailKey);
    return (
      ok: true,
      error: null,
      provider: account,
      tokens: _issueInFamily(account.id, _newId('fam')),
    );
  }

  @override
  Future<ProviderVerifyResult> createMemberAccount({
    required String email,
    required String authProvider,
    String? emailCode,
    String? googleSub,
    String? appleSub,
  }) async {
    final emailKey = email.trim().toLowerCase();
    // Checked, not spent: a refusal below keeps the code, and only the
    // creation spends it (decision 285). No `await` between the check and
    // the creation, so this twin cannot race.
    if (authProvider == 'email') {
      final error = _checkOtpIn(
        _emailOtps,
        emailKey,
        emailCode ?? '',
        consume: false,
      );
      if (error != null) {
        return (ok: false, error: error, provider: null, tokens: null);
      }
    }
    if (_byEmail.containsKey(emailKey) ||
        (googleSub != null && _bySocial.containsKey('google:$googleSub')) ||
        (appleSub != null && _bySocial.containsKey('apple:$appleSub'))) {
      return (
        ok: false,
        error: 'provider_exists',
        provider: null,
        tokens: null,
      );
    }
    // Bare: no business fields, no phone, NO salon (the R1 provisioning
    // guard keeps ensureSalon away from membership-holding accounts).
    final account = ProviderAccount(
      id: _newId('provider'),
      phoneNumber: '',
      businessName: '',
      businessType: 'other',
      email: emailKey,
      emailVerified: true,
      authProvider: authProvider,
      googleSub: googleSub,
      appleSub: appleSub,
      createdAt: DateTime.now().toUtc(),
    );
    _byId[account.id] = account;
    _byEmail[emailKey] = account;
    if (googleSub != null) _bySocial['google:$googleSub'] = account;
    if (appleSub != null) _bySocial['apple:$appleSub'] = account;
    if (authProvider == 'email') _emailOtps.remove(emailKey);
    return (
      ok: true,
      error: null,
      provider: account,
      tokens: _issueInFamily(account.id, _newId('fam')),
    );
  }

  /// Check a code in [store]; null = valid. [consume] removes it on success —
  /// login keeps `consume: false` on the not-found path (see verifyEmailOtp).
  String? _checkOtpIn(
    Map<String, _Otp> store,
    String key,
    String code, {
    bool consume = true,
  }) {
    final otp = store[key];
    if (otp == null) return 'otp_none';
    if (DateTime.now().toUtc().isAfter(otp.expiresAt)) {
      store.remove(key);
      return 'otp_expired';
    }
    if (otp.attemptsLeft <= 0) return 'otp_locked';
    if (otp.codeHash != _tokens.hashToken(code)) {
      otp.attemptsLeft -= 1;
      return otp.attemptsLeft <= 0 ? 'otp_locked' : 'otp_invalid';
    }
    if (consume) store.remove(key);
    return null;
  }

  /// Same semantics as the Postgres twin (design §5); no `await` between the
  /// read and the write, so the claim is atomic on the one isolate.
  @override
  Future<RefreshResult> refresh(String refreshToken) async {
    final rec = _refreshByHash[_tokens.hashToken(refreshToken)];
    if (rec == null) return refreshInvalid;
    final now = _clock();
    final rotatedAt = rec.rotatedAt;
    if (rotatedAt == null) {
      if (sessionExpired(
        rec.createdAt,
        rec.familyStartedAt,
        now,
        kProSessionLimits,
      )) {
        return refreshExpired;
      }
      rec.rotatedAt = now;
      return refreshRotated(_issueChild(rec));
    }
    if (withinRefreshGrace(rotatedAt, now)) {
      return refreshGrace(_issueChild(rec));
    }
    _revokeFamily(rec.familyId);
    return refreshReused;
  }

  @override
  Future<LogoutResult> logout(String refreshToken) async {
    final rec = _refreshByHash[_tokens.hashToken(refreshToken)];
    if (rec == null) return logoutUnknown;
    _revokeFamily(rec.familyId);
    return (revoked: true, ownerId: rec.accountId);
  }

  /// A child or a grace sibling: the session's start carried over (F3 §3.1).
  TokenPair _issueChild(_Refresh parent) => _issueInFamily(
    parent.accountId,
    parent.familyId,
    familyStartedAt: parent.familyStartedAt,
  );

  /// Issues an access JWT (role `provider`) + a rotating opaque refresh token,
  /// storing only the refresh hash, tied to [familyId]. [familyStartedAt]
  /// null = a new session, starting now.
  TokenPair _issueInFamily(
    String accountId,
    String familyId, {
    DateTime? familyStartedAt,
  }) {
    final access = _tokens.issueAccessToken(
      subject: accountId,
      role: 'provider',
    );
    final refresh = _tokens.generateRefreshToken();
    final now = _clock();
    _refreshByHash[_tokens.hashToken(refresh)] = _Refresh(
      accountId: accountId,
      familyId: familyId,
      createdAt: now,
      familyStartedAt: familyStartedAt ?? now,
    );
    return (
      accessToken: access.token,
      refreshToken: refresh,
      expiresAt: access.expiresAt,
    );
  }

  void _revokeFamily(String familyId) =>
      _refreshByHash.removeWhere((_, r) => r.familyId == familyId);

  @override
  Future<bool> deleteAccount(String accountId) async {
    final account = _byId.remove(accountId);
    if (account == null) return false;
    final email = account.email?.toLowerCase();
    if (email != null) {
      _byEmail.remove(email);
      _emailOtps.remove(email);
    }
    _bySocial.removeWhere((_, a) => a.id == accountId);
    _refreshByHash.removeWhere((_, r) => r.accountId == accountId);
    return true;
  }

  ({String? code, String? devCode, int expiresInSeconds})? _issueOtpIn(
    Map<String, _Otp> store,
    String key,
  ) {
    // An expired code (abandoned flow) doesn't count against the budget.
    final stored = store[key];
    final existing =
        stored != null && DateTime.now().toUtc().isAfter(stored.expiresAt)
        ? null
        : stored;
    if (existing != null && existing.resendsLeft <= 0) return null;
    final resendsLeft = existing == null
        ? _maxResends
        : existing.resendsLeft - 1;
    final code = (100000 + _random.nextInt(900000)).toString();
    store[key] = _Otp(
      codeHash: _tokens.hashToken(code),
      expiresAt: DateTime.now().toUtc().add(_otpValidity),
      attemptsLeft: _maxAttempts,
      resendsLeft: resendsLeft,
    );
    return (
      code: code,
      devCode: _echoDevCode ? code : null,
      expiresInSeconds: _otpValidity.inSeconds,
    );
  }

  String _newId(String prefix) =>
      '${prefix}_${DateTime.now().microsecondsSinceEpoch}_${_random.nextInt(1 << 32)}';
}
