import 'package:postgres/postgres.dart';

import '../auth/auth_repository.dart';

/// One principal's refresh-token table and what its exchange needs to know
/// about it. All code constants, never input — they are spliced into SQL.
typedef RefreshTable = ({
  /// The table.
  String table,

  /// The owner's column: `user_id`, `account_id` or `admin_id`.
  String ownerColumn,

  /// The columns a child is minted from (the owner, and the client's role).
  String ownerColumns,

  /// The principal's session limits (F3, docs/design/backend-session-end.md
  /// §3.1).
  SessionLimits limits,

  /// A predicate over the row that is true while its owner may hold a session
  /// — a client not banned, an admin not disabled (F3 §3.3) — or null when the
  /// principal has no account-level status (MyWeli Pro: a salon's suspension
  /// acts on the salon, not on the account).
  String? activeOwner,
});

/// The clients' sessions. The predicate is an `EXISTS`, not an
/// `UPDATE … FROM users` join, because both tables have `created_at` and the
/// join would make every expiry condition ambiguous (F3 §3.3).
const RefreshTable kClientRefreshTable = (
  table: 'refresh_tokens',
  ownerColumn: 'user_id',
  ownerColumns: 'user_id, role',
  limits: kClientSessionLimits,
  activeOwner:
      'EXISTS (SELECT 1 FROM users u '
      "WHERE u.id = refresh_tokens.user_id AND u.status = 'active')",
);

/// MyWeli Pro's sessions: no account-level status, so no predicate.
const RefreshTable kProRefreshTable = (
  table: 'provider_refresh_tokens',
  ownerColumn: 'account_id',
  ownerColumns: 'account_id',
  limits: kProSessionLimits,
  activeOwner: null,
);

/// The admin console's sessions. `admins.status` was read at login and at a
/// password change only; since F3 a disabled admin's refresh is refused too
/// (threat T17).
const RefreshTable kAdminRefreshTable = (
  table: 'admin_refresh_tokens',
  ownerColumn: 'admin_id',
  ownerColumns: 'admin_id',
  limits: kAdminSessionLimits,
  activeOwner:
      'EXISTS (SELECT 1 FROM admins a '
      "WHERE a.id = admin_refresh_tokens.admin_id AND a.status = 'active')",
);

/// The three, for the nightly prune.
const List<RefreshTable> kRefreshTables = [
  kClientRefreshTable,
  kProRefreshTable,
  kAdminRefreshTable,
];

/// When a session STARTED: its first token's `created_at`, carried by every
/// later row since migration 0054. A row from before it carries NULL and
/// starts its clock at its own `created_at` — generous, and stated
/// (F3 §3.1: no backfill, so the migration takes no long lock).
const String kFamilyStartedAt = 'COALESCE(family_started_at, created_at)';

/// True when a row is past its principal's idle or absolute limit, on the
/// DATABASE clock. Inclusive, as the grace is: exactly the limit survives.
const String kSessionExpired =
    '(created_at < now() - @idle:interval '
    'OR $kFamilyStartedAt < now() - @absolute:interval)';

/// The refresh-token exchange, written ONCE for the three principals' tables —
/// `refresh_tokens`, `provider_refresh_tokens`, `admin_refresh_tokens`.
/// Design: docs/design/backend-refresh-rotation-atomic.md §5, and since F3
/// docs/design/backend-session-end.md §3.1, §3.3.
///
/// **What it replaced.** Each repository read `rotated` with a lock-free
/// `SELECT`, then in a separate statement ran `UPDATE … SET rotated = true`
/// with no `AND rotated = false` and the row count ignored — so two concurrent
/// exchanges of one token BOTH succeeded and forked the family, which
/// production shows on cold starts (two `/auth/refresh` 200s 6 ms apart).
/// Admin had no transaction at all. And a sequential second use, arriving just
/// after the first committed, revoked the family — signing out clients that
/// raced slightly more slowly.
///
/// **[session] is the caller's transaction** — typed [TxSession], so passing
/// the pool does not compile. The claim, the child insert and the family revoke
/// commit or roll back together; [issueChild] must write through that same
/// transaction, or a child can outlive a rolled-back claim. The row it gets
/// carries `family_started_at` (already COALESCEd), which the child copies.
///
/// | the row | answer |
/// |---|---|
/// | its owner banned or disabled | `suspended`, before anything else |
/// | unrotated, within the limits | `rotated` (step 1) |
/// | unrotated, past a limit | `expired`: nothing rotated, nothing revoked |
/// | rotated, in the 30 s grace | `grace`: a sibling, even past a limit |
/// | rotated, past the grace | `reused`: the family revoked, whatever its age |
/// | unknown | `invalid` |
Future<RefreshResult> exchangeRefreshToken(
  TxSession session, {
  required RefreshTable on,
  required String tokenHash,
  required Future<TokenPair> Function(Map<String, dynamic> row) issueChild,
}) async {
  final table = on.table;
  final active = on.activeOwner;
  final limits = {'idle': on.limits.idle, 'absolute': on.limits.absolute};

  // 1 — The claim. Under READ COMMITTED a concurrent second UPDATE blocks on
  // the winner's row lock, re-evaluates `rotated = false` against the row the
  // winner committed, and matches nothing. Exactly one caller gets this row.
  //
  // F3: an expired token is never claimed, and neither is a token whose owner
  // is banned or disabled — so neither is ever rotated.
  final claimed = await session.execute(
    Sql.named(
      'UPDATE $table SET rotated = true, rotated_at = now() '
      'WHERE token_hash = @h AND rotated = false '
      'AND NOT $kSessionExpired'
      '${active == null ? '' : ' AND $active'} '
      'RETURNING ${on.ownerColumns}, family_id, '
      '$kFamilyStartedAt AS family_started_at',
    ),
    parameters: {'h': tokenHash, ...limits},
  );
  if (claimed.isNotEmpty) {
    return refreshRotated(await issueChild(claimed.first.toColumnMap()));
  }

  // 2 — Not claimed: already rotated, past a limit, its owner not active, or
  // unknown. `FOR UPDATE`, so a family revoke that has ALREADY locked this row
  // finishes first: the deleted row is then simply not returned and no sibling
  // is minted. The other order — this lock taken first, the revoke arriving
  // while the sibling is being minted — is closed by step 4's repeated DELETE,
  // not here.
  //
  // The grace and the limits are compared on the DATABASE clock — `rotated_at`
  // was written by `now()` in step 1, and `now()` is the transaction's start,
  // the same instant in both steps — so no instance's clock is involved. A
  // NULL `rotated_at` (rotated before migration 0037) is outside the grace.
  final seen = await session.execute(
    Sql.named(
      'SELECT ${on.ownerColumns}, family_id, rotated, '
      '$kFamilyStartedAt AS family_started_at, '
      'COALESCE(rotated_at >= now() - @grace:interval, false) AS in_grace, '
      '$kSessionExpired AS expired, '
      '${active ?? 'true'} AS active '
      'FROM $table WHERE token_hash = @h FOR UPDATE',
    ),
    parameters: {'h': tokenHash, 'grace': kRefreshReuseGrace, ...limits},
  );
  if (seen.isEmpty) return refreshInvalid;
  final row = seen.first.toColumnMap();

  // F3 §3.3 — the owner is banned or disabled: refused before the grace and
  // before reuse, so their surviving row is neither graced nor revoked as
  // theft. The ban deleted their families; this answers a row minted in a
  // race with it.
  if (!(row['active'] as bool)) return refreshSuspended;

  // F3 §3.1 — unrotated, yet step 1 did not claim it: past a limit. Nothing is
  // rotated and nothing is revoked. (Unrotated, active and within the limits
  // cannot reach here: step 1 would have claimed it, and a status lifted
  // between the two steps deletes the owner's rows. Answered as unknown.)
  if (!(row['rotated'] as bool)) {
    return (row['expired'] as bool) ? refreshExpired : refreshInvalid;
  }

  // 3 — Inside the grace: a concurrent or retried legitimate use. A sibling in
  // the same family; nothing revoked, the parent not rotated a second time.
  // **Even past a limit** (F3 §3.1): the website fires parallel refreshes, and
  // the parent may have crossed the limit within those seconds.
  if (row['in_grace'] as bool) return refreshGrace(await issueChild(row));

  // 4 — Past the grace: reuse, **whatever the row's age** (F3 §3.1). A
  // rotated token presented again means its family has another branch, which
  // may be a thief's: expiry must never switch this off, or a victim back
  // after the idle limit would no longer revoke the thief's branch. Revoke the
  // whole family (stolen-token containment, BACKEND.md §3.1).
  await deleteFamilyUntilEmpty(session, table, row['family_id'] as String);
  return refreshReused;
}

/// Deletes the family [familyId] from [table], **repeated until it deletes
/// nothing**; answers how many rows went.
///
/// One DELETE sees the family as of its own snapshot. An exchange that locked
/// a row of this family before the DELETE reached it — a grace sibling (step
/// 3) or a plain rotation (step 1) — makes the DELETE wait, then commits its
/// child, which that snapshot does not contain: the child would outlive the
/// revoke. Under READ COMMITTED each statement takes a fresh snapshot, so the
/// next DELETE sees it. An exchange arriving after a row is deleted blocks on
/// that row until this commits, then finds it gone and mints nothing. Without
/// contention: two statements. A further pass happens only because another
/// exchange COMMITTED a child of this family meanwhile, so the loop ends once
/// none is in flight.
///
/// The reuse revoke and the logout (F3 §3.2) share it, so a logout racing a
/// refresh is closed the same way.
Future<int> deleteFamilyUntilEmpty(
  TxSession session,
  String table,
  String familyId,
) async {
  var total = 0;
  int deleted;
  do {
    deleted = (await session.execute(
      Sql.named('DELETE FROM $table WHERE family_id = @f'),
      parameters: {'f': familyId},
    )).affectedRows;
    total += deleted;
  } while (deleted > 0);
  return total;
}

/// A logout (F3, docs/design/backend-session-end.md §3.2): the whole family of
/// the presented token goes — the live token and its ancestors — and other
/// families of the same owner are untouched.
///
/// **Any row of the family serves**, an expired or a rotated one included:
/// holding an ancestor already lets its holder revoke the family through
/// reuse, so logout adds no power. The family is read without a lock; the
/// repeated DELETE catches a child a racing refresh commits meanwhile, and a
/// refresh that arrives after a row is deleted finds it gone and mints
/// nothing. The caller runs it under `retriedTransaction`, so a deadlock with
/// a concurrent revoke or prune is retried, not a 500.
Future<LogoutResult> revokeFamilyByToken(
  TxSession session, {
  required RefreshTable on,
  required String tokenHash,
}) async {
  final found = await session.execute(
    Sql.named(
      'SELECT family_id, ${on.ownerColumn} AS owner '
      'FROM ${on.table} WHERE token_hash = @h',
    ),
    parameters: {'h': tokenHash},
  );
  if (found.isEmpty) return logoutUnknown;
  final row = found.first.toColumnMap();
  await deleteFamilyUntilEmpty(session, on.table, row['family_id'] as String);
  return (revoked: true, ownerId: row['owner'] as String);
}

/// Every session of [ownerId] in [on]'s table — a ban, its lifting (F3 §3.3) —
/// **repeated until it deletes nothing**: a sign-in or a claim racing it
/// commits a row the first snapshot missed. Answers how many rows went.
Future<int> deleteOwnerSessionsUntilEmpty(
  TxSession session, {
  required RefreshTable on,
  required String ownerId,
}) async {
  var total = 0;
  int deleted;
  do {
    deleted = (await session.execute(
      Sql.named('DELETE FROM ${on.table} WHERE ${on.ownerColumn} = @o'),
      parameters: {'o': ownerId},
    )).affectedRows;
    total += deleted;
  } while (deleted > 0);
  return total;
}
