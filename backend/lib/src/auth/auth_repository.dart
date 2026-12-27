import 'dart:math';

import '../admin/audit_log_repository.dart';
import 'tokens.dart';

/// An issued token pair + access expiry, returned to the client.
typedef TokenPair = ({
  String accessToken,
  String refreshToken,
  DateTime expiresAt,
});

/// Outcome of an OTP request. [code] is the plaintext for **delivery** (always
/// set on success, in-memory only — handed to the SMS/email sender, never
/// logged). [devCode] is the same value echoed to clients **only** outside
/// production.
typedef OtpRequestResult = ({
  bool ok,
  String? error,
  String? code,
  String? devCode,
  int expiresInSeconds,
});

/// Outcome of a login (OTP verification or social sign-in).
typedef OtpVerifyResult = ({
  bool ok,
  String? error,
  AuthUser? user,
  TokenPair? tokens,
});

/// Outcome of [AuthRepository.changeEmail] (B16.3,
/// docs/design/account-email-change.md §3.1, §5.2). On success [user] holds
/// the address, proven, and [previousEmail] is the address it replaced **if
/// that one was proven** (the notice goes there, Q6); null otherwise.
///
/// [error] is one of: the new address's code refused (`otp_invalid`,
/// `otp_expired`, `otp_none`, `otp_locked`); the current address's code
/// refused or missing when required (the same four, prefixed `current_`);
/// `email_unchanged` (it is already this account's proven address);
/// `email_taken` (another account proved it); `account_suspended`;
/// `not_found`.
typedef EmailChangeResult = ({
  bool ok,
  String? error,
  AuthUser? user,
  String? previousEmail,
});

EmailChangeResult emailChangeRefused(String error) =>
    (ok: false, error: error, user: null, previousEmail: null);

/// What [AuthRepository.setStatus] did: the user as now stored, and how many
/// of their refresh-token rows it deleted (F3 §3.3; the ban's audit row
/// carries the count).
typedef StatusChange = ({AuthUser user, int sessionsEnded});

/// What one refresh-token exchange did — the same four answers on every
/// principal (consumer, provider, admin) and in every store. Design:
/// docs/design/backend-refresh-rotation-atomic.md §5.
///
/// It is logged by the refresh routes (§6) and never sent: `ok` and `error`
/// keep their meaning, so the responses — and the API contract — are unchanged.
enum RefreshOutcome {
  /// This exchange claimed the token. Exactly one exchange per token can ever
  /// get here, however many arrive at once.
  rotated,

  /// The token was already rotated, within [kRefreshReuseGrace]: a concurrent
  /// or retried legitimate use (two calls 401 together on a cold start, a
  /// response lost on the way back). Answered with a SIBLING pair in the same
  /// family; nothing is revoked.
  grace,

  /// The token was rotated longer ago than the grace — or before the grace
  /// existed. Reuse: the whole family is revoked → `refresh_reused`.
  reused,

  /// No such token: never issued, or its family is already gone →
  /// `refresh_invalid`.
  invalid,

  /// F3 (docs/design/backend-session-end.md §3.1): an UNROTATED token past
  /// its principal's idle or absolute limit → `refresh_invalid`. Nothing is
  /// rotated and nothing is revoked. A ROTATED token is never answered this:
  /// past the grace it is reuse, whatever its age, so expiry never switches
  /// off the detection of a thief's branch.
  expired,

  /// F3 §3.3: the token's owner is a banned client or a disabled admin →
  /// `refresh_invalid`. Checked before everything else, so such a row is
  /// neither rotated, nor graced, nor mistaken for reuse.
  suspended,
}

/// How long a session lives (F3, docs/design/backend-session-end.md §3.1):
/// [idle] is the age of the CURRENT token — each refresh mints a new one, so a
/// person active within it stays signed in — and [absolute] the age of the
/// session itself, from its first token. Both compared on the database clock
/// in Postgres, inclusively (`>=` survives), as the grace is.
typedef SessionLimits = ({Duration idle, Duration absolute});

/// How long a sign-in code lives.
const Duration kOtpValidity = Duration(minutes: 5);

/// The client app and the website's client side: decisions 306 (90 days) and
/// 307 (1 year).
const SessionLimits kClientSessionLimits = (
  idle: Duration(days: 90),
  absolute: Duration(days: 365),
);

/// MyWeli Pro and the website's Pro side: decision 308. A salon's phone or
/// tablet may be shared, and it opens client records.
const SessionLimits kProSessionLimits = (
  idle: Duration(days: 30),
  absolute: Duration(days: 365),
);

/// The admin console: decision 309 (OWASP ASVS 4.0.3 V3.3.2, level 2).
const SessionLimits kAdminSessionLimits = (
  idle: Duration(minutes: 30),
  absolute: Duration(hours: 12),
);

/// Whether a token minted at [createdAt], in a session started at
/// [familyStartedAt], is past [limits] at [now] — the in-memory twins' copy of
/// the SQL `created_at < now() - idle OR family_started_at < now() - absolute`,
/// kept in one place. Inclusive at each boundary: exactly the limit survives.
bool sessionExpired(
  DateTime createdAt,
  DateTime familyStartedAt,
  DateTime now,
  SessionLimits limits,
) =>
    createdAt.isBefore(now.subtract(limits.idle)) ||
    familyStartedAt.isBefore(now.subtract(limits.absolute));

/// What a logout did (F3 §3.2). The route answers 204 either way — no oracle —
/// and logs [revoked]; [ownerId] is the family's owner when one was found, for
/// the admin audit row only, never logged.
typedef LogoutResult = ({bool revoked, String? ownerId});

const LogoutResult logoutUnknown = (revoked: false, ownerId: null);

/// How long after its rotation a refresh token is still answered with a
/// sibling instead of revoking its family.
///
/// **The trade, stated** (design §3): a thief who replays a stolen token within
/// this window of the owner's own refresh gets a sibling instead of tripping
/// revocation — the standard "reuse interval" (Auth0, Okta). In return no
/// client race signs a user out. Reuse after the window is detected exactly as
/// before, and every acceptance inside it is logged (`outcome=grace`).
///
/// ONE constant for the three Postgres repositories (passed into the SQL as a
/// parameter, compared on the database clock) and the three in-memory twins.
const Duration kRefreshReuseGrace = Duration(seconds: 30);

/// Whether a token rotated at [rotatedAt] is still inside the grace at [now] —
/// inclusive at the boundary, as the SQL's `rotated_at >= now() - grace` is.
/// The in-memory twins' copy of that comparison, kept in one place.
bool withinRefreshGrace(DateTime rotatedAt, DateTime now) =>
    !now.isAfter(rotatedAt.add(kRefreshReuseGrace));

/// Outcome of a refresh-token exchange. [ok]/[error] are what the client sees;
/// [outcome] is what happened, for the log line.
typedef RefreshResult = ({
  bool ok,
  String? error,
  TokenPair? tokens,
  RefreshOutcome outcome,
});

/// The four result shapes, one per outcome, so no implementation can pair an
/// outcome with the wrong `ok`/`error`.
RefreshResult refreshRotated(TokenPair tokens) =>
    (ok: true, error: null, tokens: tokens, outcome: RefreshOutcome.rotated);

RefreshResult refreshGrace(TokenPair tokens) =>
    (ok: true, error: null, tokens: tokens, outcome: RefreshOutcome.grace);

const RefreshResult refreshInvalid = (
  ok: false,
  error: 'refresh_invalid',
  tokens: null,
  outcome: RefreshOutcome.invalid,
);

const RefreshResult refreshReused = (
  ok: false,
  error: 'refresh_reused',
  tokens: null,
  outcome: RefreshOutcome.reused,
);

/// F3: the client sees `refresh_invalid`, as for an unknown token; only the
/// log line tells them apart.
const RefreshResult refreshExpired = (
  ok: false,
  error: 'refresh_invalid',
  tokens: null,
  outcome: RefreshOutcome.expired,
);

const RefreshResult refreshSuspended = (
  ok: false,
  error: 'refresh_invalid',
  tokens: null,
  outcome: RefreshOutcome.suspended,
);

/// Public-facing user fields. Mirrors the app's `User` DTO and the OpenAPI
/// `User` schema field-for-field. Since the auth overhaul
/// (docs/design/auth-social-email.md) the canonical identity is the verified
/// **email** (Google/Apple/email-OTP); [phoneNumber] is an optional contact
/// attribute, verified later via SMS ([phoneVerified]).
class AuthUser {
  AuthUser({
    required this.id,
    required this.createdAt,
    this.phoneNumber,
    this.phoneVerified = false,
    this.email,
    this.emailVerified = false,
    this.authProvider,
    this.name,
    this.avatarUrl,
    this.status = 'active',
    this.googleLinked = false,
    this.appleLinked = false,
  });

  final String id;
  final DateTime createdAt;
  String? phoneNumber;
  bool phoneVerified;
  String? email;
  bool emailVerified;
  String? authProvider; // google | apple | email | phone
  String? name;
  String? avatarUrl;
  String status; // active | banned (admin-controlled)

  /// Whether a Google / an Apple account signs in to this one. For the admin
  /// console's sign-in methods only, and **never in [toJson]**, which the
  /// client's own app reads
  /// (docs/design/admin-clients-page-erase.md §5.1).
  bool googleLinked;
  bool appleLinked;

  Map<String, dynamic> toJson() => {
    'id': id,
    'phoneNumber': phoneNumber,
    'phoneVerified': phoneVerified,
    'name': name,
    'email': email,
    'emailVerified': emailVerified,
    'authProvider': authProvider,
    'avatarUrl': avatarUrl,
    'status': status,
    'createdAt': createdAt.toIso8601String(),
  };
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
    required this.userId,
    required this.role,
    required this.familyId,
    required this.createdAt,
    required this.familyStartedAt,
  });

  final String userId;
  final String role;
  final String familyId;

  /// When this token was minted (the idle clock) and when its session's first
  /// token was (the absolute clock) — F3 §3.1.
  final DateTime createdAt;
  final DateTime familyStartedAt;

  /// When this token was rotated; null while it is still unused.
  DateTime? rotatedAt;
}

/// Auth storage + security logic behind the auth routes (docs/BACKEND.md §3).
/// In-memory now; a Postgres impl (B3b) satisfies the same interface, so the
/// routes are unchanged when the store swaps.
abstract interface class AuthRepository {
  // --- Phone OTP (dormant at launch — AUTH_METHODS gates the routes) --------
  Future<OtpRequestResult> requestOtp(String phoneNumber);

  /// A correct [code] proves the phone. The rule (decisions 431 and 432,
  /// docs/design/phone-number-one-account.md §3.2), one on both stores and
  /// pinned by `test/auth/phone_proven_contract.dart`:
  /// 1. the account that holds [phoneNumber] **as proven** is signed in, and
  ///    there is at most one;
  /// 2. with none, an account is created, holding it as proven;
  /// 3. an account that only TYPED the number is not read, not signed into
  ///    and not marked: a typed number may be on several accounts (decision
  ///    430) and opens none (threat model T92).
  Future<OtpVerifyResult> verifyOtp(String phoneNumber, String code);

  // --- Email OTP (docs/design/auth-social-email.md §7) ----------------------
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
  Future<OtpVerifyResult> verifyEmailOtp(String email, String code);

  /// Login with identity-provider claims (Google/Apple). The rules
  /// (docs/design/account-email-change.md §5.1, B16.3):
  /// 1. by provider [sub]; an account found so, holding [email] unproven,
  ///    has it marked proven when the provider verified it;
  /// 2. else by a **verified** [email] that an account has **proven**: the sub
  ///    links to it when its own sub for this provider is empty, and is
  ///    **never replaced** otherwise (a new account without the address);
  /// 3. else create, taking a verified [email] from any account holding it
  ///    unproven. An unverified [email] is stored only when no account holds
  ///    it, and never takes anything (threat model T33).
  Future<OtpVerifyResult> loginWithSocial({
    required String provider,
    required String sub,
    String? email,
    bool emailVerified = false,
    String? name,
    String? avatarUrl,
  });

  /// Refreshes past [kClientSessionLimits] are `expired`; a banned client's
  /// are `suspended` (F3, docs/design/backend-session-end.md §3.1, §3.3).
  Future<RefreshResult> refresh(String refreshToken);

  /// Deletes the whole family of [refreshToken] — any row of it serves, an
  /// expired or a rotated one included — repeated until nothing is left, so a
  /// child a racing refresh commits goes too. Other families of the same
  /// person are untouched (F3 §3.2).
  Future<LogoutResult> logout(String refreshToken);
  Future<AuthUser?> userById(String id);

  /// The account holding [email], whole and case ignored, proven or not; null
  /// when nobody holds it. For the admin's lookup
  /// (docs/design/admin-clients-page-erase.md §3.4).
  Future<AuthUser?> userByEmail(String email);

  /// The accounts among [ids] that exist, each once, **in no promised order**,
  /// in one read. An empty list asks nothing.
  Future<List<AuthUser>> usersByIds(List<String> ids);

  /// Update mutable profile fields. Empty string clears [phone]; a [phone]
  /// that differs from the account's is stored NOT proven (it was typed, and
  /// may also be on another account: decision 430); the same number sent
  /// again keeps its state. A null [name], [avatarUrl] or [phone] leaves that
  /// field as the account holds it **when the save is written**, never as an
  /// earlier read saw it (docs/design/phone-number-one-account.md §3.2).
  ///
  /// **The address is not here** (B16.3): it changes only through
  /// [changeEmail], proven. A profile edit that could write it stored an
  /// address nobody had proven, and every sign-in found an account by it.
  Future<AuthUser?> updateUser(
    String id, {
    String? name,
    String? avatarUrl,
    String? phone,
  });

  /// How many OTHER accounts hold exactly [phoneNumber], typed or proven: the
  /// count behind the console's line on a client's page (decision 434,
  /// docs/design/phone-number-one-account.md §3.4). A count, never the
  /// accounts. [listUsers] gives the same count for each row of a page, by
  /// the same rule: `test/auth/user_list_contract.dart` holds the two as one.
  Future<int> othersWithPhone(String phoneNumber, {required String except});

  /// Deletes the account, its sessions and its pending codes; false when there
  /// is none. With [audit], that line is written in the same transaction: a
  /// deleted account always has its line, and a line always means the account
  /// is gone (docs/design/admin-clients-page-erase.md §3.7). Without it —
  /// `DELETE /me` — no line.
  Future<bool> deleteUser(String id, {AuditEntry? audit});

  /// Signs in the account [id], which IS [email]: puts its row exactly so — the
  /// address proven, [name], [phone] unproven, no photo — made when absent,
  /// written back when there, and issues its session, **in one transaction**. A
  /// deletion racing it either ends that session too or finds the account made
  /// again: there is never another account at this address. Whoever else holds
  /// it, proven or not, loses it. **`status` is not touched:** a banned account
  /// answers `account_suspended`. `replacedPhoto` is for the caller to erase.
  ///
  /// For the store-review account alone (`DemoClientService`,
  /// docs/design/client-review-account.md §5.2).
  Future<({OtpVerifyResult login, String? replacedPhoto})> loginReserved({
    required String id,
    required String email,
    required String name,
    required String phone,
  });

  // --- An account's e-mail — docs/design/account-email-change.md (B16.3) --
  /// Whether changing [userId]'s address also takes a code sent to its
  /// current one (decision 265): the account has a proven address and no
  /// Google or Apple link, so that address is its only way in.
  Future<bool> emailIsOnlySignIn(String userId);

  /// Proves [email] by [code] (and the current address by [currentCode] when
  /// [emailIsOnlySignIn]), then makes it [userId]'s address, proven, taking
  /// it from any account holding it unproven. Atomic: nothing is consumed
  /// unless the change is made, and on `email_taken` the code stays valid
  /// for its owner's sign-in (§3.1, §5.3).
  Future<EmailChangeResult> changeEmail(
    String userId,
    String email,
    String code, {
    String? currentCode,
  });

  // --- Admin user management — design: docs/design/admin-console.md §12 ------
  /// Set a user's `status` (`active`/`banned`). Banned → login blocked, and
  /// since F3 (docs/design/backend-session-end.md §3.3) every session of the
  /// user is deleted in the same transaction, repeated until nothing is left.
  /// **A change to or from `banned` deletes, in both directions**: lifting a
  /// ban removes anything a sign-in racing the ban committed, and the person
  /// signs in again. « active » on an active account deletes nothing.
  /// Returns the updated user and how many refresh rows went, or null if
  /// absent.
  ///
  /// [audit] makes the action's line from the number of sessions ended. It is
  /// called, and its line written in the same transaction, **only when the
  /// status changed**: a repeated ban sweeps the sessions again and keeps the
  /// first line and its reason (docs/design/admin-clients-page-erase.md §3.5).
  /// It must be pure: a transaction run again calls it again.
  Future<StatusChange?> setStatus(
    String id,
    String status, {
    AuditEntry Function(int sessionsEnded)? audit,
  });

  /// Admin list, filterable by status + free-text, paginated. One rule on
  /// both twins (docs/design/auth-store-twins.md §5.3, decision 286): newest
  /// first, a tie broken by the id in byte order, both descending; [q]
  /// matches name, phone or e-mail **each on its own**, case ignored, with
  /// `%`, `_`, `\` and accents taken as typed. Pinned by
  /// `test/auth/user_list_contract.dart` on both twins.
  ///
  /// `phoneAlsoOn` gives, for each account of the page and by its id, how many
  /// OTHER accounts hold exactly its number: [othersWithPhone]'s rule, read
  /// with the rows and not one read a row. 0 for an account with no number.
  ///
  /// [sharedPhone] keeps only the accounts whose number another account
  /// holds — judged over every account, whatever [status] and [q] keep — and
  /// puts the accounts of one number together: by number in byte order, then
  /// the order above (docs/design/admin-clients-shared-number-in-list.md
  /// §3.1, §5; decisions 454, 456 and 457).
  Future<({List<AuthUser> items, int total, Map<String, int> phoneAlsoOn})>
  listUsers({
    String? status,
    String? q,
    bool sharedPhone,
    int page,
    int pageSize,
  });
}

/// In-memory implementation: per-phone/per-email OTP state (hashed code + an
/// attempt/resend budget), social-sub indexes, and refresh-token families
/// (hashed, rotating, reuse detection).
class InMemoryAuthRepository implements AuthRepository {
  /// [audit] is the log the admin's lines go to. A store built without one
  /// refuses a call that carries a line ([setStatus], [deleteUser]).
  InMemoryAuthRepository({
    required TokenService tokens,
    required bool echoDevCode,
    Duration otpValidity = kOtpValidity,
    int maxAttempts = 5,
    int maxResends = 3,
    DateTime Function()? clock,
    InMemoryAuditLogRepository? audit,
  }) : _tokens = tokens,
       _echoDevCode = echoDevCode,
       _otpValidity = otpValidity,
       _maxAttempts = maxAttempts,
       _maxResends = maxResends,
       _clock = clock ?? DateTime.now,
       _audit = audit;

  final InMemoryAuditLogRepository? _audit;
  final TokenService _tokens;
  final bool _echoDevCode;
  final Duration _otpValidity;
  final int _maxAttempts;
  final int _maxResends;
  final Random _random = Random.secure();

  /// Drives the refresh reuse grace and the session limits (F3) — the
  /// Postgres twin reads the database's `now()` there, and a test must step
  /// past 30 s or 90 days without sleeping. OTP expiry still reads the wall
  /// clock.
  final DateTime Function() _clock;

  // No index by number, on purpose (docs/design/phone-number-one-account.md
  // §3.2): a number is not a key to an account. The one read by number is
  // [_findOrCreateByPhone], which looks for the account that PROVED it. A map
  // « number → account » kept here before filed whichever account wrote the
  // number last, typed or not, and four writers each removed the entry of
  // whichever account held it, their own or not.
  final Map<String, AuthUser> _usersById = {};
  final Map<String, AuthUser> _usersByEmail = {}; // lowercased email
  final Map<String, AuthUser> _usersBySocial = {}; // '<provider>:<sub>'
  final Map<String, _Otp> _otps = {}; // phone OTPs
  final Map<String, _Otp> _emailOtps = {}; // email OTPs (lowercased)
  final Map<String, _Refresh> _refreshByHash = {};

  /// Issue (or resend) an OTP for [phoneNumber]. Enforces the resend budget.
  @override
  Future<OtpRequestResult> requestOtp(String phoneNumber) async =>
      _requestOtpIn(_otps, phoneNumber);

  @override
  Future<OtpRequestResult> requestEmailOtp(String email) async =>
      _requestOtpIn(_emailOtps, email.trim().toLowerCase());

  @override
  Future<void> refundEmailOtpResend(String email) async {
    final stored = _emailOtps[email.trim().toLowerCase()];
    if (stored == null) return;
    if (DateTime.now().isAfter(stored.expiresAt)) return;
    if (stored.resendsLeft >= _maxResends) return;
    stored.resendsLeft += 1;
  }

  OtpRequestResult _requestOtpIn(Map<String, _Otp> store, String key) {
    // An expired code (never verified, e.g. the user abandoned the flow)
    // doesn't count against the resend budget — treat it as absent.
    final stored = store[key];
    final existing = stored != null && DateTime.now().isAfter(stored.expiresAt)
        ? null
        : stored;
    if (existing != null && existing.resendsLeft <= 0) {
      return (
        ok: false,
        error: 'otp_resend_limit',
        code: null,
        devCode: null,
        expiresInSeconds: 0,
      );
    }
    final resendsLeft = existing == null
        ? _maxResends
        : existing.resendsLeft - 1;
    final code = (100000 + _random.nextInt(900000)).toString(); // 6 digits
    store[key] = _Otp(
      codeHash: _tokens.hashToken(code),
      expiresAt: DateTime.now().add(_otpValidity),
      attemptsLeft: _maxAttempts,
      resendsLeft: resendsLeft,
    );
    return (
      ok: true,
      error: null,
      code: code,
      devCode: _echoDevCode ? code : null,
      expiresInSeconds: _otpValidity.inSeconds,
    );
  }

  /// Check a code against [store]; null means valid — and consumed, unless
  /// [consume] is false (the e-mail change checks both codes before it
  /// consumes either, §5.3). A refusal is accounted either way.
  String? _checkOtp(
    Map<String, _Otp> store,
    String key,
    String code, {
    bool consume = true,
  }) {
    final otp = store[key];
    if (otp == null) return 'otp_none';
    if (DateTime.now().isAfter(otp.expiresAt)) {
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

  /// Verify a code; on success find-or-create the user and issue a token pair.
  @override
  Future<OtpVerifyResult> verifyOtp(String phoneNumber, String code) async {
    final error = _checkOtp(_otps, phoneNumber, code);
    if (error != null) {
      return (ok: false, error: error, user: null, tokens: null);
    }
    final user = _findOrCreateByPhone(phoneNumber);
    return _loginAs(user);
  }

  @override
  Future<OtpVerifyResult> verifyEmailOtp(String email, String code) async {
    final key = email.trim().toLowerCase();
    final error = _checkOtp(_emailOtps, key, code);
    if (error != null) {
      return (ok: false, error: error, user: null, tokens: null);
    }
    // B16.3 §5.1: the code proves the inbox, so the address reaches only an
    // account that PROVED it; one holding it unproven loses it to the prover.
    final holder = _usersByEmail[key];
    if (holder != null && holder.emailVerified) return _loginAs(holder);
    if (holder != null) _take(holder);
    return _loginAs(
      _addUser(
        AuthUser(
          id: _newId('user'),
          createdAt: DateTime.now().toUtc(),
          email: key,
          emailVerified: true,
          authProvider: 'email',
        ),
      ),
    );
  }

  @override
  Future<OtpVerifyResult> loginWithSocial({
    required String provider,
    required String sub,
    String? email,
    bool emailVerified = false,
    String? name,
    String? avatarUrl,
  }) async {
    final key = '$provider:$sub';
    final emailKey = email?.trim().toLowerCase();
    final proves = emailKey != null && emailVerified;
    // 1. By sub. Its own unproven address, asserted by the provider, is
    //    proven now; it takes nothing from anyone else (B16.3 §5.1).
    final bySub = _usersBySocial[key];
    if (bySub != null) {
      if (proves && bySub.email == emailKey) bySub.emailVerified = true;
      return _loginAs(bySub);
    }
    final holder = emailKey == null ? null : _usersByEmail[emailKey];
    AuthUser create({required String? address, required bool proven}) =>
        _addUser(
          AuthUser(
            id: _newId('user'),
            createdAt: DateTime.now().toUtc(),
            email: address,
            emailVerified: proven,
            authProvider: provider,
            name: name,
            avatarUrl: avatarUrl,
            googleLinked: provider == 'google',
            appleLinked: provider == 'apple',
          ),
          socialKey: key,
        );
    if (!proves) {
      // Kept out: an unverified address is stored only when nobody holds it,
      // and takes nothing (T33).
      return _loginAs(
        create(address: holder == null ? emailKey : null, proven: false),
      );
    }
    // 2. A proven holder: link when its sub for this provider is empty; a
    //    sub already there is NEVER replaced (the account it reaches stays
    //    its holder's) — this sign-in gets an account of its own.
    if (holder != null && holder.emailVerified) {
      if (_linkedTo(holder.id, provider)) {
        return _loginAs(create(address: null, proven: false));
      }
      _usersBySocial[key] = holder;
      holder
        ..name ??= name
        ..avatarUrl ??= avatarUrl
        ..googleLinked = holder.googleLinked || provider == 'google'
        ..appleLinked = holder.appleLinked || provider == 'apple';
      return _loginAs(holder);
    }
    // 3. Take it from an unproven holder, then create.
    if (holder != null) _take(holder);
    return _loginAs(create(address: emailKey, proven: true));
  }

  /// Whether account [id] already has a sub for [provider].
  bool _linkedTo(String id, String provider) => _usersBySocial.entries.any(
    (e) => e.value.id == id && e.key.startsWith('$provider:'),
  );

  /// The holder of an address it never proved loses it (B16.3 §5.1). Its
  /// account, sessions and other sign-ins stay.
  void _take(AuthUser holder) {
    _usersByEmail.remove(holder.email);
    holder
      ..email = null
      ..emailVerified = false;
  }

  /// **A test seam, not a writer:** puts [email] on account [id] unproven,
  /// the state a profile edit left before B16.3 — and the state such accounts
  /// keep in production — so the contract can set a trap on this twin as it
  /// does on Postgres by SQL. No route reaches it.
  void plantUnprovenEmailForTest(String id, String email) {
    final user = _usersById[id]!;
    if (user.email != null) _usersByEmail.remove(user.email);
    final key = email.trim().toLowerCase();
    user
      ..email = key
      ..emailVerified = false;
    _usersByEmail[key] = user;
  }

  /// **A test seam, not a writer:** gives account [id] the creation time
  /// [at], so the user list's contract can make two accounts tie on it, as
  /// it does on Postgres by SQL (docs/design/auth-store-twins.md §5.3). The
  /// account is rebuilt (`createdAt` is final) and every index repointed. No
  /// route reaches it.
  void plantCreatedAtForTest(String id, DateTime at) {
    final old = _usersById[id]!;
    final copy = AuthUser(
      id: old.id,
      createdAt: at,
      phoneNumber: old.phoneNumber,
      phoneVerified: old.phoneVerified,
      email: old.email,
      emailVerified: old.emailVerified,
      authProvider: old.authProvider,
      name: old.name,
      avatarUrl: old.avatarUrl,
      status: old.status,
      googleLinked: old.googleLinked,
      appleLinked: old.appleLinked,
    );
    for (final index in [_usersById, _usersByEmail, _usersBySocial]) {
      for (final key in [
        for (final e in index.entries)
          if (identical(e.value, old)) e.key,
      ]) {
        index[key] = copy;
      }
    }
  }

  @override
  Future<bool> emailIsOnlySignIn(String userId) async {
    final user = _usersById[userId];
    return user != null &&
        user.email != null &&
        user.emailVerified &&
        !_linkedTo(userId, 'google') &&
        !_linkedTo(userId, 'apple');
  }

  /// No `await` between the reads and the writes: atomic by construction on
  /// the one isolate, as Postgres's transaction is (§5.3).
  @override
  Future<EmailChangeResult> changeEmail(
    String userId,
    String email,
    String code, {
    String? currentCode,
  }) async {
    final user = _usersById[userId];
    if (user == null) return emailChangeRefused('not_found');
    if (user.status == 'banned') return emailChangeRefused('account_suspended');
    final key = email.trim().toLowerCase();
    if (user.email == key && user.emailVerified) {
      return emailChangeRefused('email_unchanged');
    }
    // The new address's code FIRST, so « taken » is said only to whoever
    // proves the inbox (decision 262); checked, not yet consumed.
    final refused = _checkOtp(_emailOtps, key, code, consume: false);
    if (refused != null) return emailChangeRefused(refused);
    final holder = _usersByEmail[key];
    if (holder != null && holder.id != userId && holder.emailVerified) {
      // Nothing consumed: the code still signs its owner in (§3.1).
      return emailChangeRefused('email_taken');
    }
    final current = user.email;
    final needsCurrent =
        current != null &&
        user.emailVerified &&
        !_linkedTo(userId, 'google') &&
        !_linkedTo(userId, 'apple');
    if (needsCurrent) {
      if (currentCode == null) return emailChangeRefused('current_otp_none');
      final refusedCurrent = _checkOtp(
        _emailOtps,
        current,
        currentCode,
        consume: false,
      );
      if (refusedCurrent != null) {
        return emailChangeRefused('current_$refusedCurrent');
      }
      _emailOtps.remove(current);
    }
    _emailOtps.remove(key);
    if (holder != null && holder.id != userId) _take(holder);
    final previous = user.emailVerified ? current : null;
    if (current != null) _usersByEmail.remove(current);
    user
      ..email = key
      ..emailVerified = true;
    _usersByEmail[key] = user;
    return (ok: true, error: null, user: user, previousEmail: previous);
  }

  OtpVerifyResult _loginAs(AuthUser user) {
    if (user.status == 'banned') {
      return (ok: false, error: 'account_suspended', user: null, tokens: null);
    }
    return (
      ok: true,
      error: null,
      user: user,
      tokens: _issueInFamily(user.id, 'user', _newId('fam')),
    );
  }

  /// Exchange a refresh token for a fresh pair, with the Postgres twin's
  /// semantics (docs/design/backend-refresh-rotation-atomic.md §5): the first
  /// exchange rotates it; another within [kRefreshReuseGrace] of that gets a
  /// sibling in the same family; after the grace it is reuse and the whole
  /// family is revoked. No `await` between the read and the write, so the
  /// claim is atomic by construction on the one isolate.
  ///
  /// F3 (docs/design/backend-session-end.md §3.1, §3.3): a banned owner's
  /// token is `suspended` before anything else; an unrotated token past
  /// [kClientSessionLimits] is `expired`, nothing rotated or revoked; a
  /// rotated one keeps the grace and the reuse revoke, whatever its age.
  @override
  Future<RefreshResult> refresh(String refreshToken) async {
    final rec = _refreshByHash[_tokens.hashToken(refreshToken)];
    if (rec == null) return refreshInvalid;
    if (_usersById[rec.userId]?.status != 'active') return refreshSuspended;
    final now = _clock();
    final rotatedAt = rec.rotatedAt;
    if (rotatedAt == null) {
      if (sessionExpired(
        rec.createdAt,
        rec.familyStartedAt,
        now,
        kClientSessionLimits,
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
    return (revoked: true, ownerId: rec.userId);
  }

  @override
  Future<AuthUser?> userById(String id) async => _usersById[id];

  @override
  Future<AuthUser?> userByEmail(String email) async =>
      _usersByEmail[email.trim().toLowerCase()];

  @override
  Future<List<AuthUser>> usersByIds(List<String> ids) async => [
    for (final id in ids.toSet()) ?_usersById[id],
  ];

  /// The log a line goes to. Throws when this store was built without one: a
  /// test that forgot the wiring must fail, not lose the line.
  InMemoryAuditLogRepository _logFor(String call) =>
      _audit ??
      (throw StateError('$call needs the audit log its line goes to'));

  /// No `await` from the read to the last write: one write, as on Postgres.
  @override
  Future<StatusChange?> setStatus(
    String id,
    String status, {
    AuditEntry Function(int sessionsEnded)? audit,
  }) async {
    final log = audit == null ? null : _logFor('setStatus');
    final user = _usersById[id];
    if (user == null) return null;
    // Only a change to or from `banned` deletes, as on Postgres.
    final sweeps = user.status == 'banned' || status == 'banned';
    final ended = sweeps
        ? _refreshByHash.values.where((r) => r.userId == id).length
        : 0;
    // The line first: if it throws, nothing else is written.
    if (user.status != status) log?.appendNow(audit!(ended));
    user.status = status;
    if (sweeps) _refreshByHash.removeWhere((_, r) => r.userId == id);
    return (user: user, sessionsEnded: ended);
  }

  @override
  Future<({List<AuthUser> items, int total, Map<String, int> phoneAlsoOn})>
  listUsers({
    String? status,
    String? q,
    bool sharedPhone = false,
    int page = 1,
    int pageSize = 20,
  }) async {
    final needle = q?.toLowerCase();
    // How many accounts hold each number, over every account: the count of a
    // row is not narrowed by the tab or the search it is listed under.
    final holders = <String, int>{};
    for (final u in _usersById.values) {
      if (u.phoneNumber case final number?) {
        holders[number] = (holders[number] ?? 0) + 1;
      }
    }
    int others(AuthUser u) => switch (u.phoneNumber) {
      final number? => holders[number]! - 1,
      null => 0,
    };
    final all =
        _usersById.values.where((u) {
          if (sharedPhone && others(u) == 0) return false;
          if (status != null && status.isNotEmpty && u.status != status) {
            return false;
          }
          if (needle != null && needle.isNotEmpty) {
            // Each field on its own, as Postgres's three ILIKEs
            // (docs/design/auth-store-twins.md §5.3).
            return [
              u.name,
              u.phoneNumber,
              u.email,
            ].any((f) => f != null && f.toLowerCase().contains(needle));
          }
          return true;
        }).toList()..sort((a, b) {
          if (sharedPhone) {
            // Code-unit order, which is Postgres's `COLLATE "C"` (byte
            // order) for every character a number can hold: the two differ
            // only above U+E000. Every account kept here has a number.
            final byNumber = a.phoneNumber!.compareTo(b.phoneNumber!);
            if (byNumber != 0) return byNumber;
          }
          final byTime = b.createdAt.compareTo(a.createdAt);
          return byTime != 0 ? byTime : b.id.compareTo(a.id);
        });
    final start = (page - 1) * pageSize;
    final items = start >= all.length
        ? <AuthUser>[]
        : all.sublist(start, (start + pageSize).clamp(0, all.length));
    return (
      items: items,
      total: all.length,
      phoneAlsoOn: {for (final u in items) u.id: others(u)},
    );
  }

  /// Update mutable profile fields. `phone: ''` clears; null leaves.
  @override
  Future<AuthUser?> updateUser(
    String id, {
    String? name,
    String? avatarUrl,
    String? phone,
  }) async {
    final user = _usersById[id];
    if (user == null) return null;
    if (name != null && name.isNotEmpty) user.name = name;
    if (avatarUrl != null) user.avatarUrl = avatarUrl;
    if (phone != null) {
      final newPhone = phone.isEmpty ? null : phone.trim();
      if (newPhone != user.phoneNumber) {
        user
          ..phoneNumber = newPhone
          ..phoneVerified = false; // typed: not proven, and maybe not theirs
      }
    }
    return user;
  }

  @override
  Future<int> othersWithPhone(
    String phoneNumber, {
    required String except,
  }) async => _usersById.values
      .where((u) => u.id != except && u.phoneNumber == phoneNumber)
      .length;

  @override
  Future<({OtpVerifyResult login, String? replacedPhoto})> loginReserved({
    required String id,
    required String email,
    required String name,
    required String phone,
  }) async {
    final key = email.trim().toLowerCase();
    final holder = _usersByEmail[key];
    if (holder != null && holder.id != id) _take(holder);
    final user =
        _usersById[id] ?? AuthUser(id: id, createdAt: DateTime.now().toUtc());
    final photo = user.avatarUrl;
    user
      ..email = key
      ..emailVerified = true
      ..authProvider = 'email'
      ..name = name
      ..phoneNumber = phone
      ..phoneVerified = false
      ..avatarUrl = null;
    return (login: _loginAs(_addUser(user)), replacedPhoto: photo);
  }

  @override
  Future<bool> deleteUser(String id, {AuditEntry? audit}) async {
    final log = audit == null ? null : _logFor('deleteUser');
    final user = _usersById[id];
    if (user == null) return false;
    // The line first: if it throws, nothing else is written.
    log?.appendNow(audit!);
    _usersById.remove(id);
    // For a typer too, as on Postgres: known, and left as it was (the twin's
    // comment says why and where it is written down).
    if (user.phoneNumber != null) _otps.remove(user.phoneNumber);
    if (user.email != null) {
      final key = user.email!.toLowerCase();
      _usersByEmail.remove(key);
      _emailOtps.remove(key);
    }
    _usersBySocial.removeWhere((_, u) => u.id == id);
    _refreshByHash.removeWhere((_, r) => r.userId == id);
    return true;
  }

  /// A child or a grace sibling: the same family, and the session's start
  /// carried over, so a refresh never resets the absolute clock (F3 §3.1).
  TokenPair _issueChild(_Refresh parent) => _issueInFamily(
    parent.userId,
    parent.role,
    parent.familyId,
    familyStartedAt: parent.familyStartedAt,
  );

  /// [familyStartedAt] null = a new session, starting now.
  TokenPair _issueInFamily(
    String userId,
    String role,
    String familyId, {
    DateTime? familyStartedAt,
  }) {
    final access = _tokens.issueAccessToken(subject: userId, role: role);
    final refresh = _tokens.generateRefreshToken();
    final now = _clock();
    _refreshByHash[_tokens.hashToken(refresh)] = _Refresh(
      userId: userId,
      role: role,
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

  /// The account a proven [phoneNumber] opens: the one that holds it AS
  /// PROVEN, else a new one ([AuthRepository.verifyOtp], rules 1 to 3). An
  /// account that only typed the number is passed over. This is the only
  /// writer of a proven number, and it writes one only when no account holds
  /// it proven: so at most one does, which the Postgres twin's
  /// `users_phone_proven_key` (0056) holds in the database.
  AuthUser _findOrCreateByPhone(String phoneNumber) {
    for (final user in _usersById.values) {
      if (user.phoneNumber == phoneNumber && user.phoneVerified) return user;
    }
    return _addUser(
      AuthUser(
        id: _newId('user'),
        createdAt: DateTime.now().toUtc(),
        phoneNumber: phoneNumber,
        phoneVerified: true,
        authProvider: 'phone',
      ),
    );
  }

  AuthUser _addUser(AuthUser user, {String? socialKey}) {
    _usersById[user.id] = user;
    if (user.email != null) _usersByEmail[user.email!] = user;
    if (socialKey != null) _usersBySocial[socialKey] = user;
    return user;
  }

  String _newId(String prefix) =>
      '${prefix}_${DateTime.now().microsecondsSinceEpoch}_${_random.nextInt(1 << 32)}';
}
