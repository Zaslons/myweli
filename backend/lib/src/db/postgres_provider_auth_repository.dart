import 'dart:convert';
import 'dart:math';

import 'package:postgres/postgres.dart';

import '../auth/auth_repository.dart'
    show LogoutResult, OtpRequestResult, RefreshResult, TokenPair;
import '../auth/provider_auth_repository.dart'
    show
        KycWrite,
        ProviderAccount,
        ProviderAuthRepository,
        ProviderVerifyResult,
        kycKeysOf,
        kycStampPattern;
import '../auth/tokens.dart';
import 'refresh_exchange.dart';
import 'transaction_retry.dart';

/// Postgres-backed [ProviderAuthRepository]. Same security logic as the
/// in-memory impl (hashed OTP + attempt/resend budgets; registration required
/// before login; provider-role JWT on verify) expressed in SQL, parameterized.
/// OTP lives in its own table so it can't collide with consumer OTPs.
class PostgresProviderAuthRepository implements ProviderAuthRepository {
  @override
  Future<void> linkProvider(String accountId, String providerId) async {
    await _pool.execute(
      Sql.named('UPDATE provider_users SET provider_id = @pid WHERE id = @id'),
      parameters: {'pid': providerId, 'id': accountId},
    );
  }

  PostgresProviderAuthRepository(
    this._pool, {
    required TokenService tokens,
    required bool echoDevCode,
    Duration otpValidity = const Duration(minutes: 5),
    int maxAttempts = 5,
    int maxResends = 3,
  }) : _tokens = tokens,
       _echoDevCode = echoDevCode,
       _otpValidity = otpValidity,
       _maxAttempts = maxAttempts,
       _maxResends = maxResends;

  final Pool<void> _pool;
  final TokenService _tokens;
  final bool _echoDevCode;
  final Duration _otpValidity;
  final int _maxAttempts;
  final int _maxResends;
  final Random _random = Random.secure();

  @override
  Future<OtpRequestResult> requestEmailOtp(String email) => _requestOtpIn(
    'provider_email_otp_codes',
    'email',
    email.trim().toLowerCase(),
  );

  @override
  Future<void> refundEmailOtpResend(String email) => _refundResendIn(
    'provider_email_otp_codes',
    'email',
    email.trim().toLowerCase(),
  );

  /// One statement, and LEAST() is the guard: the refund can never lift an
  /// allowance above the maximum, however many times it is called. Scoped to an
  /// unexpired row so a stale code cannot be revived. Design:
  /// docs/design/backend-email-send-budget.md §9.
  Future<void> _refundResendIn(
    String table,
    String keyColumn,
    String key,
  ) async {
    await _pool.execute(
      Sql.named(
        'UPDATE $table SET resends_left = LEAST(resends_left + 1, @m) '
        'WHERE $keyColumn = @p AND expires_at > now()',
      ),
      parameters: {'p': key, 'm': _maxResends},
    );
  }

  Future<OtpRequestResult> _requestOtpIn(
    String table,
    String keyColumn,
    String key,
  ) async {
    // An expired code (abandoned flow) doesn't count against the budget.
    final existing = await _pool.execute(
      Sql.named(
        'SELECT resends_left FROM $table '
        'WHERE $keyColumn = @p AND expires_at > now()',
      ),
      parameters: {'p': key},
    );
    final hadExisting = existing.isNotEmpty;
    final prevResends = hadExisting
        ? existing.first.toColumnMap()['resends_left'] as int
        : 0;
    if (hadExisting && prevResends <= 0) {
      return (
        ok: false,
        error: 'otp_resend_limit',
        code: null,
        devCode: null,
        expiresInSeconds: 0,
      );
    }
    final resendsLeft = hadExisting ? prevResends - 1 : _maxResends;
    final code = (100000 + _random.nextInt(900000)).toString();
    await _pool.execute(
      Sql.named(
        'INSERT INTO $table '
        '($keyColumn, code_hash, expires_at, attempts_left, resends_left) '
        'VALUES (@p, @h, @e, @a, @r) '
        'ON CONFLICT ($keyColumn) DO UPDATE SET '
        'code_hash = EXCLUDED.code_hash, expires_at = EXCLUDED.expires_at, '
        'attempts_left = EXCLUDED.attempts_left, '
        'resends_left = EXCLUDED.resends_left',
      ),
      parameters: {
        'p': key,
        'h': _tokens.hashToken(code),
        'e': DateTime.now().toUtc().add(_otpValidity),
        'a': _maxAttempts,
        'r': resendsLeft,
      },
    );
    return (
      ok: true,
      error: null,
      code: code,
      devCode: _echoDevCode ? code : null,
      expiresInSeconds: _otpValidity.inSeconds,
    );
  }

  @override
  Future<ProviderVerifyResult> loginWithSocial({
    required String provider,
    required String sub,
    String? email,
    bool emailVerified = false,
  }) async {
    final subColumn = switch (provider) {
      'google' => 'google_sub',
      'apple' => 'apple_sub',
      _ => throw ArgumentError.value(provider, 'provider'),
    };
    final emailKey = email?.trim().toLowerCase();
    // One transaction, re-run when a raced write of the same sub on another
    // account aborts it: the re-run finds that sub (§5.1).
    return retriedTransaction(
      raced: true,
      () => _pool.runTx((tx) async {
        var rows = await tx.execute(
          Sql.named('SELECT * FROM provider_users WHERE $subColumn = @s'),
          parameters: {'s': sub},
        );
        if (rows.isEmpty && emailKey != null && emailVerified) {
          // Link only on a verified email (T33/T35), only to an account that
          // PROVED the address (decision 287), and never over another sub for
          // this provider (decision 284): docs/design/auth-store-twins.md
          // §5.1. The holder is read FOR UPDATE, so what it holds is what the
          // write sees: two first links of one sub in flight — the second
          // waits on the row, then finds its own sub there and signs in; an
          // account deleted meanwhile is simply not found (§5.5).
          final holder = await tx.execute(
            Sql.named(
              'SELECT id, $subColumn AS linked FROM provider_users '
              'WHERE lower(email) = @e AND email_verified FOR UPDATE',
            ),
            parameters: {'e': emailKey},
          );
          if (holder.isNotEmpty) {
            final h = holder.first.toColumnMap();
            final linked = h['linked'] as String?;
            if (linked != null && linked != sub) {
              return (
                ok: false,
                error: 'social_link_taken',
                provider: null,
                tokens: null,
              );
            }
            // The row as written (B-P1-d). A raced 23505 on the sub index
            // (this sub linked to another account in between) re-runs, and
            // the re-run finds it by sub.
            rows = await tx.execute(
              Sql.named(
                'UPDATE provider_users SET $subColumn = @s WHERE id = @id '
                'RETURNING *',
              ),
              parameters: {'s': sub, 'id': h['id']},
            );
          }
        }
        if (rows.isEmpty) {
          // Never auto-create a salon — registration carries business fields.
          return (
            ok: false,
            error: 'provider_not_found',
            provider: null,
            tokens: null,
          );
        }
        final account = _toAccount(rows.first.toColumnMap());
        final tokens = await _issueInFamily(tx, account.id, _newId('fam'));
        return (ok: true, error: null, provider: account, tokens: tokens);
      }),
    );
  }

  @override
  Future<ProviderVerifyResult> verifyEmailOtp(String email, String code) {
    final key = email.trim().toLowerCase();
    return retriedTransaction(
      () => _pool.runTx((tx) async {
        // Checked under its row's lock and spent in this transaction
        // (docs/design/auth-store-twins.md §5.2): a refusal returns normally,
        // so its attempt accounting commits.
        final error = await _inspectEmailCode(tx, key, code);
        if (error != null) {
          return (ok: false, error: error, provider: null, tokens: null);
        }
        // Only an account that PROVED the address (decision 287).
        final rows = await tx.execute(
          Sql.named(
            'SELECT * FROM provider_users '
            'WHERE lower(email) = @e AND email_verified',
          ),
          parameters: {'e': key},
        );
        if (rows.isEmpty) {
          // Correct code, no salon → NOT consumed; the register screen
          // reuses it.
          return (
            ok: false,
            error: 'provider_not_found',
            provider: null,
            tokens: null,
          );
        }
        await _consumeEmailCode(tx, key);
        final account = _toAccount(rows.first.toColumnMap());
        final tokens = await _issueInFamily(tx, account.id, _newId('fam'));
        return (ok: true, error: null, provider: account, tokens: tokens);
      }),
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
  }) => _createAccount(
    email: email,
    authProvider: authProvider,
    emailCode: emailCode,
    googleSub: googleSub,
    appleSub: appleSub,
    insert: (tx, emailKey) => tx.execute(
      Sql.named(
        'INSERT INTO provider_users '
        '(id, phone_number, business_name, business_type, email, '
        'email_verified, auth_provider, google_sub, apple_sub, address, '
        'provider_id) '
        'VALUES (@id, @p, @bn, @bt, @e, true, @ap, @gs:text, @asub:text, '
        '@addr:text, @pid:text) RETURNING *',
      ),
      parameters: {
        'id': _newId('provider'),
        'p': phoneNumber,
        'bn': businessName,
        'bt': businessType,
        'e': emailKey,
        'ap': authProvider,
        'gs': googleSub,
        'asub': appleSub,
        'addr': address,
        'pid': providerId,
      },
    ),
  );

  @override
  Future<ProviderVerifyResult> createMemberAccount({
    required String email,
    required String authProvider,
    String? emailCode,
    String? googleSub,
    String? appleSub,
  }) => _createAccount(
    email: email,
    authProvider: authProvider,
    emailCode: emailCode,
    googleSub: googleSub,
    appleSub: appleSub,
    // Bare member account (module `access` R2b): no business fields, no
    // salon — the membership is the relationship.
    insert: (tx, emailKey) => tx.execute(
      Sql.named(
        'INSERT INTO provider_users '
        '(id, phone_number, business_name, business_type, email, '
        'email_verified, auth_provider, google_sub, apple_sub) '
        "VALUES (@id, '', '', 'other', @e, true, @ap, @gs:text, "
        '@asub:text) RETURNING *',
      ),
      parameters: {
        'id': _newId('provider'),
        'e': emailKey,
        'ap': authProvider,
        'gs': googleSub,
        'asub': appleSub,
      },
    ),
  );

  /// The one way an account is created, for [register] and
  /// [createMemberAccount] (docs/design/auth-store-twins.md §5.2, decision
  /// 285). One transaction:
  /// 1. on the e-mail path, the code checked under its row's lock;
  /// 2. `provider_exists` when the address or a sub is taken — the code NOT
  ///    spent;
  /// 3. [insert], then the code spent (e-mail path only: a Google or Apple
  ///    sign-up leaves a pending code alone), then the session.
  ///
  /// An [insert] that loses a race to another account (it committed the
  /// address or the sub after step 2) throws `23505`: the transaction is
  /// rolled back whole, the code's consumption included, and re-run; the
  /// re-run's step 2 answers `provider_exists`. Never a 500.
  Future<ProviderVerifyResult> _createAccount({
    required String email,
    required String authProvider,
    required String? emailCode,
    required String? googleSub,
    required String? appleSub,
    required Future<Result> Function(Session tx, String emailKey) insert,
  }) {
    final emailKey = email.trim().toLowerCase();
    final byCode = authProvider == 'email';
    return retriedTransaction(
      raced: true,
      () => _pool.runTx((tx) async {
        if (byCode) {
          final error = await _inspectEmailCode(tx, emailKey, emailCode ?? '');
          if (error != null) {
            return (ok: false, error: error, provider: null, tokens: null);
          }
        }
        final exists = await tx.execute(
          Sql.named(
            'SELECT 1 FROM provider_users WHERE lower(email) = @e '
            'OR (google_sub IS NOT NULL AND google_sub = @gs:text) '
            'OR (apple_sub IS NOT NULL AND apple_sub = @asub:text)',
          ),
          parameters: {'e': emailKey, 'gs': googleSub, 'asub': appleSub},
        );
        if (exists.isNotEmpty) {
          return (
            ok: false,
            error: 'provider_exists',
            provider: null,
            tokens: null,
          );
        }
        final rows = await insert(tx, emailKey);
        if (byCode) await _consumeEmailCode(tx, emailKey);
        final account = _toAccount(rows.first.toColumnMap());
        final tokens = await _issueInFamily(tx, account.id, _newId('fam'));
        return (ok: true, error: null, provider: account, tokens: tokens);
      }),
    );
  }

  /// A Pro e-mail code checked under its row's lock, NOT consumed: null means
  /// valid. A refusal is accounted here — an expired row deleted, a wrong
  /// guess spending an attempt from the LOCKED row, so guesses in flight are
  /// counted one by one (T32). B16.3a's `_inspectEmailCode`, for the Pro
  /// table (docs/design/auth-store-twins.md §5.2).
  Future<String?> _inspectEmailCode(Session tx, String key, String code) async {
    final rows = await tx.execute(
      Sql.named(
        'SELECT code_hash, attempts_left, expires_at <= now() AS expired '
        'FROM provider_email_otp_codes WHERE email = @e FOR UPDATE',
      ),
      parameters: {'e': key},
    );
    if (rows.isEmpty) return 'otp_none';
    final row = rows.first.toColumnMap();
    if (row['expired'] as bool) {
      await _consumeEmailCode(tx, key);
      return 'otp_expired';
    }
    final attemptsLeft = row['attempts_left'] as int;
    if (attemptsLeft <= 0) return 'otp_locked';
    if ((row['code_hash'] as String) != _tokens.hashToken(code)) {
      final left = attemptsLeft - 1;
      await tx.execute(
        Sql.named(
          'UPDATE provider_email_otp_codes SET attempts_left = @a '
          'WHERE email = @e',
        ),
        parameters: {'a': left, 'e': key},
      );
      return left <= 0 ? 'otp_locked' : 'otp_invalid';
    }
    return null;
  }

  Future<void> _consumeEmailCode(Session tx, String key) => tx.execute(
    Sql.named('DELETE FROM provider_email_otp_codes WHERE email = @e'),
    parameters: {'e': key},
  );

  /// One transaction: atomic claim, 30 s grace on the database clock, family
  /// revoke past it; since F3 the session limits ([kProRefreshTable]).
  /// Design: docs/design/backend-refresh-rotation-atomic.md,
  /// docs/design/backend-session-end.md.
  @override
  Future<RefreshResult> refresh(String refreshToken) {
    final hash = _tokens.hashToken(refreshToken);
    return _pool.runTx(
      (tx) => exchangeRefreshToken(
        tx,
        on: kProRefreshTable,
        tokenHash: hash,
        issueChild: (row) => _issueInFamily(
          tx,
          row['account_id'] as String,
          row['family_id'] as String,
          familyStartedAt: row['family_started_at'] as DateTime,
        ),
      ),
    );
  }

  /// F3 §3.2, retried on a deadlock rather than answered 500.
  @override
  Future<LogoutResult> logout(String refreshToken) {
    final hash = _tokens.hashToken(refreshToken);
    return retriedTransaction(
      () => _pool.runTx(
        (tx) => revokeFamilyByToken(tx, on: kProRefreshTable, tokenHash: hash),
      ),
    );
  }

  /// [familyStartedAt] null = a new session, started now on the database
  /// clock; a child or a grace sibling carries its parent's (F3 §3.1).
  Future<TokenPair> _issueInFamily(
    Session session,
    String accountId,
    String familyId, {
    DateTime? familyStartedAt,
  }) async {
    final access = _tokens.issueAccessToken(
      subject: accountId,
      role: 'provider',
    );
    final refresh = _tokens.generateRefreshToken();
    await session.execute(
      Sql.named(
        'INSERT INTO provider_refresh_tokens '
        '(token_hash, account_id, family_id, family_started_at) '
        'VALUES (@h, @a, @f, COALESCE(@fs:timestamptz, now()))',
      ),
      parameters: {
        'h': _tokens.hashToken(refresh),
        'a': accountId,
        'f': familyId,
        'fs': familyStartedAt,
      },
    );
    return (
      accessToken: access.token,
      refreshToken: refresh,
      expiresAt: access.expiresAt,
    );
  }

  @override
  Future<ProviderAccount?> accountById(String id) async {
    final rows = await _pool.execute(
      Sql.named('SELECT * FROM provider_users WHERE id = @id'),
      parameters: {'id': id},
    );
    if (rows.isEmpty) return null;
    return _toAccount(rows.first.toColumnMap());
  }

  @override
  Future<Map<String, ProviderAccount>> accountsByIds(
    Iterable<String> ids,
  ) async {
    final wanted = ids.toSet().toList();
    if (wanted.isEmpty) return const {};
    final rows = await _pool.execute(
      Sql.named('SELECT * FROM provider_users WHERE id = ANY(@ids)'),
      parameters: {'ids': wanted},
    );
    return {
      for (final r in rows)
        r.toColumnMap()['id'] as String: _toAccount(r.toColumnMap()),
    };
  }

  @override
  Future<ProviderAccount?> accountByEmail(String email) async {
    final rows = await _pool.execute(
      Sql.named('SELECT * FROM provider_users WHERE lower(email) = @e'),
      parameters: {'e': email.trim().toLowerCase()},
    );
    if (rows.isEmpty) return null;
    return _toAccount(rows.first.toColumnMap());
  }

  @override
  Future<KycWrite> submitKyc(
    String accountId,
    List<Map<String, dynamic>> docs, {
    Set<String> passThrough = const {},
  }) {
    // B0.22 §3.2: a compare under the row lock, in ONE transaction. Without
    // it, a submit that validated a stored key before a concurrent re-submit
    // replaced (and deleted) it would write that key back — the row pointing
    // at a deleted object. docs/design/pro-deletion-erase-gaps.md
    return _pool.runTx<KycWrite>((tx) async {
      final locked = await tx.execute(
        Sql.named(
          'SELECT kyc_docs FROM provider_users WHERE id = @id FOR UPDATE',
        ),
        parameters: {'id': accountId},
      );
      if (locked.isEmpty) {
        return (account: null, refused: false, lockedKeys: const <String>[]);
      }
      // The same decoder as every read, so the old string form counts too.
      final keys = kycKeysOf(_kycDocs(locked.first.toColumnMap()['kyc_docs']));
      if (!passThrough.every(keys.contains)) {
        return (account: null, refused: true, lockedKeys: keys);
      }
      final rows = await tx.execute(
        Sql.named(
          "UPDATE provider_users SET kyc_docs = @docs:jsonb, "
          "verification_status = 'pending', rejection_reason = NULL "
          "WHERE id = @id RETURNING *",
        ),
        // The LIST, not `jsonEncode(docs)`: a String given to a `:jsonb`
        // parameter is encoded again, so the column held a jsonb STRING whose
        // text was the list — invisible to the app (`_kycDocs` decodes both)
        // and to nothing else until SQL read inside it (the KYC queue). Rows
        // written that way stay; the queue's SQL reads both forms
        // (docs/design/admin-kyc-queue-submitted.md §4.2).
        // `salon_clients.tags` is written the same way, for the same reason.
        parameters: {'id': accountId, 'docs': docs},
      );
      return (
        account: _toAccount(rows.first.toColumnMap()),
        refused: false,
        lockedKeys: keys,
      );
    });
  }

  @override
  Future<({List<ProviderAccount> items, int total})> listByVerificationStatus(
    String status, {
    int page = 1,
    int pageSize = 20,
  }) async {
    final count = await _pool.execute(
      Sql.named(
        'SELECT COUNT(*)::int FROM provider_users '
        'WHERE verification_status = @s',
      ),
      parameters: {'s': status},
    );
    final total = count.first[0]! as int;
    final rows = await _pool.execute(
      Sql.named(
        'SELECT * FROM provider_users WHERE verification_status = @s '
        'ORDER BY created_at DESC LIMIT @ps OFFSET @off',
      ),
      parameters: {'s': status, 'ps': pageSize, 'off': (page - 1) * pageSize},
    );
    return (
      items: rows.map((r) => _toAccount(r.toColumnMap())).toList(),
      total: total,
    );
  }

  /// `kyc_docs` as a jsonb ARRAY, or NULL when it holds no list. Rows written
  /// before 2026-11-12 hold the list double-encoded — a jsonb STRING whose
  /// text is the JSON (see [submitKyc]) — and old revisions keep writing that
  /// form until the deploy completes, so both are read. Nested `CASE`s because
  /// `CASE` is the one construct whose evaluation order Postgres guarantees:
  /// the cast only ever sees text `pg_input_is_valid` accepted (Postgres 16,
  /// as CI and Cloud SQL), and nothing downstream sees a non-array — one odd
  /// row must not turn the whole queue into a 500.
  static const _kycDocsArray =
      "(CASE jsonb_typeof(kyc_docs) WHEN 'array' THEN kyc_docs "
      "WHEN 'string' THEN CASE WHEN pg_input_is_valid(kyc_docs #>> '{}', "
      "'jsonb') THEN CASE WHEN jsonb_typeof((kyc_docs #>> '{}')::jsonb) = "
      "'array' THEN (kyc_docs #>> '{}')::jsonb END END END)";

  /// « Awaiting review » in SQL — [ProviderAccount.awaitsKycReview].
  static const _awaitsKycReview =
      "verification_status = 'pending' AND "
      'COALESCE(jsonb_array_length($_kycDocsArray), 0) > 0';

  /// [kycSubmittedAt] in SQL: the newest stamp, cast only when it has the
  /// server's shape ([kycStampPattern] — the same pattern, so both backends
  /// agree on which stamps count), again behind a `CASE`.
  static final _kycSubmittedAt =
      "(SELECT max(CASE WHEN d->>'submittedAt' ~ "
      "'${kycStampPattern.pattern}' "
      "THEN (d->>'submittedAt')::timestamptz END) "
      'FROM jsonb_array_elements($_kycDocsArray) d)';

  @override
  Future<({List<ProviderAccount> items, int total})> listKycQueue({
    int page = 1,
    int pageSize = 20,
  }) async {
    final count = await _pool.execute(
      Sql.named(
        'SELECT COUNT(*)::int FROM provider_users WHERE $_awaitsKycReview',
      ),
    );
    final total = count.first[0]! as int;
    // `id COLLATE "C"`: code-unit order, as the in-memory `compareTo`.
    final rows = await _pool.execute(
      Sql.named(
        'SELECT * FROM provider_users WHERE $_awaitsKycReview '
        'ORDER BY $_kycSubmittedAt ASC NULLS LAST, id COLLATE "C" ASC '
        'LIMIT @ps OFFSET @off',
      ),
      parameters: {'ps': pageSize, 'off': (page - 1) * pageSize},
    );
    return (
      items: rows.map((r) => _toAccount(r.toColumnMap())).toList(),
      total: total,
    );
  }

  @override
  Future<ProviderAccount?> setVerification(
    String accountId, {
    required String status,
    String? rejectionReason,
  }) async {
    final rows = await _pool.execute(
      Sql.named(
        'UPDATE provider_users SET verification_status = @s, '
        'rejection_reason = @r WHERE id = @id RETURNING *',
      ),
      parameters: {'id': accountId, 's': status, 'r': rejectionReason},
    );
    if (rows.isEmpty) return null;
    return _toAccount(rows.first.toColumnMap());
  }

  ProviderAccount _toAccount(Map<String, dynamic> r) => ProviderAccount(
    id: r['id'] as String,
    phoneNumber: r['phone_number'] as String,
    businessName: r['business_name'] as String,
    businessType: r['business_type'] as String,
    createdAt: r['created_at'] as DateTime,
    name: r['name'] as String?,
    email: r['email'] as String?,
    emailVerified: (r['email_verified'] as bool?) ?? false,
    authProvider: r['auth_provider'] as String?,
    googleSub: r['google_sub'] as String?,
    appleSub: r['apple_sub'] as String?,
    address: r['address'] as String?,
    verificationStatus: (r['verification_status'] as String?) ?? 'pending',
    rejectionReason: r['rejection_reason'] as String?,
    providerId: r['provider_id'] as String?,
    kycDocs: _kycDocs(r['kyc_docs']),
  );

  List<Map<String, dynamic>> _kycDocs(Object? raw) {
    final decoded = raw is String ? jsonDecode(raw) : raw;
    if (decoded is! List) return const [];
    return [for (final e in decoded) Map<String, dynamic>.from(e as Map)];
  }

  @override
  Future<bool> deleteAccount(String accountId) async {
    final account = await accountById(accountId);
    if (account == null) return false;
    // ONE transaction. These four statements used to run one by one, so when
    // the identity delete failed (a member row still referencing it — the
    // 2026-10-14 production 500) the sessions and codes were already gone:
    // the account survived, signed out, with no way back to the button.
    // docs/design/backend-provider-deletion-member-fk.md
    return _pool.runTx((tx) async {
      // Sessions first: every refresh token of the account dies.
      await tx.execute(
        Sql.named('DELETE FROM provider_refresh_tokens WHERE account_id = @a'),
        parameters: {'a': accountId},
      );
      final email = account.email?.toLowerCase();
      if (email != null) {
        await tx.execute(
          Sql.named('DELETE FROM provider_email_otp_codes WHERE email = @e'),
          parameters: {'e': email},
        );
      }
      // The row carries the KYC docs (kyc_docs jsonb) — they go with it, and
      // its `provider_members` rows by ON DELETE CASCADE (0038).
      final res = await tx.execute(
        Sql.named('DELETE FROM provider_users WHERE id = @id'),
        parameters: {'id': accountId},
      );
      return res.affectedRows > 0;
    });
  }

  String _newId(String prefix) =>
      '${prefix}_${DateTime.now().microsecondsSinceEpoch}_${_random.nextInt(1 << 32)}';
}
