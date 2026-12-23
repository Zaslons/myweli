import 'dart:convert';

import 'package:bcrypt/bcrypt.dart';

import '../auth/auth_repository.dart'
    show
        LogoutResult,
        RefreshResult,
        TokenPair,
        kAdminSessionLimits,
        logoutUnknown,
        refreshExpired,
        refreshGrace,
        refreshInvalid,
        refreshReused,
        refreshRotated,
        refreshSuspended,
        sessionExpired,
        withinRefreshGrace;
import '../auth/login_throttle.dart';
import '../auth/tokens.dart';

/// An internal Myweli staff account. Email + password (bcrypt); seeded, never
/// self-signup. Design: docs/design/admin-console.md.
class AdminAccount {
  AdminAccount({required this.id, required this.email, required this.status});

  final String id;
  final String email;
  final String status; // active | disabled
}

typedef AdminLoginResult = ({bool ok, String? error, TokenPair? tokens});

typedef AdminPasswordChangeResult = ({bool ok, String? error});

typedef AdminPasswordCheckResult = ({bool ok, String? error});

/// The floor on a staff password, and the first one this codebase states.
///
/// The seeder has never had one: `ADMIN_PASSWORD` could be `x` and the admin
/// would exist. That is not fixed here — a floor applied at boot turns a weak
/// secret into a service that will not start — but every password set through
/// [AdminAuthRepository.changePassword] clears it.
const int kAdminPasswordMinLength = 12;

/// What bcrypt accepts: 72 BYTES of UTF-8, not characters (40 « é » are 80).
/// Past them the package throws an error whose text is the password itself,
/// which the edge would hand to the error reporter.
const int kBcryptMaxBytes = 72;

bool passwordFitsBcrypt(String password) =>
    utf8.encode(password).length <= kBcryptMaxBytes;

/// `BCrypt.checkpw`, except that a [password] too long to be anyone's does not
/// match instead of throwing it. Both stores compare through this.
bool adminPasswordMatches(String password, String hash) =>
    passwordFitsBcrypt(password) && BCrypt.checkpw(password, hash);

/// Admin authentication: email/password login → access JWT (role `admin`) + a
/// rotating opaque refresh token (hashed at rest; reuse revokes the family,
/// like the consumer/provider flows).
abstract interface class AdminAuthRepository {
  Future<AdminLoginResult> login(String email, String password);

  /// Exactly one exchange rotates the token; another within
  /// `kRefreshReuseGrace` (30 s) gets a sibling in the same family; after the
  /// grace it is reuse and revokes the family. One transaction in Postgres.
  /// Design: docs/design/backend-refresh-rotation-atomic.md. Since F3
  /// (docs/design/backend-session-end.md §3.1, §3.3) an unrotated token past
  /// `kAdminSessionLimits` is `expired`, and a disabled admin's is `suspended`.
  Future<RefreshResult> refresh(String refreshToken);

  /// Deletes the whole family of [refreshToken], repeated until nothing is
  /// left (F3 §3.2). The result names the admin, for the audit row only.
  Future<LogoutResult> logout(String refreshToken);
  Future<AdminAccount?> adminById(String id);

  /// Change [adminId]'s own password, proving possession of the current one.
  ///
  /// **The current password is required even though the caller already holds an
  /// admin token**, because otherwise a stolen access token — fifteen minutes
  /// of access — converts into permanent account takeover. With it, the thief
  /// must also know the password, which is the thing they were trying to get.
  ///
  /// On success every refresh token for the admin is revoked, so a leaked
  /// refresh token dies with the rotation. The caller's *access* token is not
  /// revoked and stays valid until it expires: access tokens are stateless JWTs
  /// and there is no denylist. A bounded (~15 min) residual, written down here
  /// rather than left to be discovered.
  ///
  /// Errors: `invalid_credentials`, `locked_out`, `throttle_unavailable`,
  /// `password_unchanged`, `weak_password`, `not_found`.
  /// Design: docs/design/backend-admin-password-change.md
  Future<AdminPasswordChangeResult> changePassword({
    required String adminId,
    required String currentPassword,
    required String newPassword,
  });

  /// Whether [password] is [adminId]'s own, asked again before an act that
  /// cannot be undone (the erase of a client account). Changes nothing and
  /// ends no session.
  ///
  /// **The sign-in's own counter**, as [changePassword]: failures there and
  /// here add up, five lock both for fifteen minutes, a success clears them.
  /// The try is counted BEFORE the comparison ([LoginThrottle.takeTry]): no
  /// per-IP limit covers this route, and requests sent together would all be
  /// compared. So a counter that cannot count refuses the right password too.
  ///
  /// Errors: `wrong_password`, `locked_out`, `throttle_unavailable`. Never
  /// `not_found`: on the route that asks, that word means the client. An
  /// unknown [adminId] is `wrong_password`, uncounted (the count is kept under
  /// the admin's address, and there is none); a disabled admin is
  /// `wrong_password` whatever was typed, counted.
  /// Design: docs/design/admin-clients-page-erase.md §5.1.
  Future<AdminPasswordCheckResult> verifyPassword({
    required String adminId,
    required String password,
  });

  /// **Bootstrap only — this does NOT rotate the password.**
  ///
  /// Creates the seed super-admin if no admin with [email] exists, and
  /// otherwise returns having done nothing. Changing `ADMIN_PASSWORD` and
  /// redeploying therefore has **no effect** on a database that already holds
  /// the admin, which is every database that has ever booted. Rotate through
  /// [changePassword]; `dependencies.dart` says so in the boot log when this
  /// call finds an existing row.
  ///
  /// Overwriting here instead would mean anyone who can set an environment
  /// variable owns the admin account, and a rollback to an old revision would
  /// silently restore an old password. Two tests pin the no-overwrite.
  ///
  /// Returns **true when it created the admin**, false when one already
  /// existed and the supplied password was therefore discarded. The caller
  /// says so in the boot log — a rotation that quietly fails is worse than one
  /// that errors, because the operator's belief updates and the system does not.
  Future<bool> ensureSeedAdmin({
    required String email,
    required String password,
  });
}

class _Refresh {
  _Refresh({
    required this.adminId,
    required this.familyId,
    required this.createdAt,
    required this.familyStartedAt,
  });
  final String adminId;
  final String familyId;

  /// The idle clock and the absolute clock (F3 §3.1).
  final DateTime createdAt;
  final DateTime familyStartedAt;

  /// When this token was rotated; null while it is still unused.
  DateTime? rotatedAt;
}

class InMemoryAdminAuthRepository implements AdminAuthRepository {
  InMemoryAdminAuthRepository({
    required TokenService tokens,
    LoginThrottle? throttle,
    DateTime Function()? clock,
  }) : _tokens = tokens,
       _throttle = throttle ?? InMemoryLoginThrottle(),
       _clock = clock ?? DateTime.now;

  final TokenService _tokens;
  final LoginThrottle _throttle;

  /// Drives the refresh reuse grace and the session limits (F3) — the
  /// Postgres twin reads the database's `now()` there, and a test must step
  /// past 30 s or 30 minutes without sleeping.
  final DateTime Function() _clock;
  final Map<String, AdminAccount> _byId = {};
  final Map<String, String> _idByEmail = {};
  final Map<String, String> _hashByEmail = {};
  final Map<String, _Refresh> _refreshByHash = {};
  var _seq = 0;

  @override
  Future<bool> ensureSeedAdmin({
    required String email,
    required String password,
  }) async {
    final e = email.trim().toLowerCase();
    if (_idByEmail.containsKey(e)) return false;
    final id = 'admin_${_seq++}';
    _byId[id] = AdminAccount(id: id, email: e, status: 'active');
    _idByEmail[e] = id;
    _hashByEmail[e] = BCrypt.hashpw(password, BCrypt.gensalt());
    return true;
  }

  @override
  Future<AdminAccount?> adminById(String id) async => _byId[id];

  /// **A test seam, not a writer:** sets [adminId]'s status the way an
  /// operator's SQL does — no route disables an admin — so the refresh
  /// predicate (F3 §3.3) holds on this twin as it does on Postgres. No route
  /// reaches it.
  void setStatusForTest(String adminId, String status) {
    final a = _byId[adminId]!;
    _byId[adminId] = AdminAccount(id: a.id, email: a.email, status: status);
  }

  @override
  Future<AdminLoginResult> login(String email, String password) async {
    final e = adminThrottleKey(email);
    // **Fail closed.** A `null` means the store could not answer, and it gets a
    // code of its own — not `locked_out`, which would tell an operator at 2am
    // that someone guessed too often when the truth is that Postgres is sick.
    final locked = await throttleValue(() => _throttle.isLocked(e));
    if (locked == null) {
      return (ok: false, error: 'throttle_unavailable', tokens: null);
    }
    if (locked) {
      return (ok: false, error: 'locked_out', tokens: null);
    }
    final id = _idByEmail[e];
    final hash = _hashByEmail[e];
    final account = id == null ? null : _byId[id];
    if (id == null ||
        hash == null ||
        account == null ||
        account.status != 'active' ||
        !adminPasswordMatches(password, hash)) {
      // Also fail closed: a failure that bcrypt rejected but the store did
      // not COUNT is a repeatable free guess, which is the whole attack.
      if (!await throttleOk(() => _throttle.recordFailure(e))) {
        return (ok: false, error: 'throttle_unavailable', tokens: null);
      }
      return (ok: false, error: 'invalid_credentials', tokens: null);
    }
    // **The one exception, and the asymmetry is the point: the operations that
    // bound the ATTACKER fail closed; the one that forgives the USER fails
    // open.** If this throws the count simply is not cleared — strictly
    // stricter, never looser — and 503-ing someone who just proved they hold
    // the password would be a self-inflicted outage with no security benefit.
    await throttleOk(() => _throttle.reset(e));
    return (
      ok: true,
      error: null,
      tokens: _issueInFamily(id, _tokens.generateRefreshToken()),
    );
  }

  @override
  Future<AdminPasswordChangeResult> changePassword({
    required String adminId,
    required String currentPassword,
    required String newPassword,
  }) async {
    final account = _byId[adminId];
    if (account == null) return (ok: false, error: 'not_found');
    final e = adminThrottleKey(account.email);
    // Same key as `login`, deliberately: a key of its own would hand a stolen
    // access token a FRESH five-guess budget that login's lockout never sees.
    final locked = await throttleValue(() => _throttle.isLocked(e));
    if (locked == null) return (ok: false, error: 'throttle_unavailable');
    if (locked) return (ok: false, error: 'locked_out');
    final hash = _hashByEmail[e];
    if (hash == null || !adminPasswordMatches(currentPassword, hash)) {
      if (!await throttleOk(() => _throttle.recordFailure(e))) {
        return (ok: false, error: 'throttle_unavailable');
      }
      return (ok: false, error: 'invalid_credentials');
    }
    if (newPassword.length < kAdminPasswordMinLength) {
      return (ok: false, error: 'weak_password');
    }
    if (adminPasswordMatches(newPassword, hash)) {
      return (ok: false, error: 'password_unchanged');
    }
    _hashByEmail[e] = BCrypt.hashpw(newPassword, BCrypt.gensalt());
    _refreshByHash.removeWhere((_, r) => r.adminId == adminId);
    await throttleOk(() => _throttle.reset(e));
    return (ok: true, error: null);
  }

  @override
  Future<AdminPasswordCheckResult> verifyPassword({
    required String adminId,
    required String password,
  }) async {
    final account = _byId[adminId];
    if (account == null) return (ok: false, error: 'wrong_password');
    final e = adminThrottleKey(account.email);
    final locked = await throttleValue(() => _throttle.isLocked(e));
    if (locked == null) return (ok: false, error: 'throttle_unavailable');
    if (locked) return (ok: false, error: 'locked_out');
    final mayTry = await throttleValue(() => _throttle.takeTry(e));
    if (mayTry == null) return (ok: false, error: 'throttle_unavailable');
    if (!mayTry) return (ok: false, error: 'locked_out');
    // Compared for a disabled admin too: the same time taken.
    final hash = _hashByEmail[e];
    final matches = hash != null && adminPasswordMatches(password, hash);
    if (!matches || account.status != 'active') {
      return (ok: false, error: 'wrong_password');
    }
    await throttleOk(() => _throttle.reset(e));
    return (ok: true, error: null);
  }

  /// Same semantics as the Postgres twin (design §5); no `await` between the
  /// read and the write, so the claim is atomic on the one isolate.
  @override
  Future<RefreshResult> refresh(String refreshToken) async {
    final rec = _refreshByHash[_tokens.hashToken(refreshToken)];
    if (rec == null) return refreshInvalid;
    if (_byId[rec.adminId]?.status != 'active') return refreshSuspended;
    final now = _clock();
    final rotatedAt = rec.rotatedAt;
    if (rotatedAt == null) {
      if (sessionExpired(
        rec.createdAt,
        rec.familyStartedAt,
        now,
        kAdminSessionLimits,
      )) {
        return refreshExpired;
      }
      rec.rotatedAt = now;
      return refreshRotated(_issueChild(rec));
    }
    if (withinRefreshGrace(rotatedAt, now)) {
      return refreshGrace(_issueChild(rec));
    }
    _refreshByHash.removeWhere((_, r) => r.familyId == rec.familyId);
    return refreshReused;
  }

  @override
  Future<LogoutResult> logout(String refreshToken) async {
    final rec = _refreshByHash[_tokens.hashToken(refreshToken)];
    if (rec == null) return logoutUnknown;
    _refreshByHash.removeWhere((_, r) => r.familyId == rec.familyId);
    return (revoked: true, ownerId: rec.adminId);
  }

  /// A child or a grace sibling: the session's start carried over (F3 §3.1).
  TokenPair _issueChild(_Refresh parent) => _issueInFamily(
    parent.adminId,
    parent.familyId,
    familyStartedAt: parent.familyStartedAt,
  );

  /// [familyStartedAt] null = a new session, starting now.
  TokenPair _issueInFamily(
    String adminId,
    String familyId, {
    DateTime? familyStartedAt,
  }) {
    final access = _tokens.issueAccessToken(subject: adminId, role: 'admin');
    final refresh = _tokens.generateRefreshToken();
    final now = _clock();
    _refreshByHash[_tokens.hashToken(refresh)] = _Refresh(
      adminId: adminId,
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
}
