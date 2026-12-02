import 'package:postgres/postgres.dart';

import '../db/refresh_exchange.dart';

/// Rows a single prune statement deletes at most (F3,
/// docs/design/backend-session-end.md §3.4). Each batch is its own statement,
/// so its own short transaction: no lock is held across a whole table.
const int kRefreshPruneBatch = 5000;

/// Batches per rule per table per night. The read-only count before the merge
/// (§7 step 2, 2026-12-01) found 6 to 80 rows to prune per table — far below
/// 5,000 × 20 — so the bound only matters if the tables grow; what it leaves
/// is pruned the next night.
const int kRefreshPruneMaxBatches = 20;

/// A prune statement's ceiling, as the other housekeeping statements have.
const Duration kRefreshPruneQueryTimeout = Duration(seconds: 10);

/// The three rules of §3.4, as SQL predicates over a row of one of the three
/// tables, compared on the database clock with that principal's limits
/// (`@idle`, `@absolute`):
///
/// | the rule | why the row is dead |
/// |---|---|
/// | unrotated, `created_at` past the idle limit | the token can never be claimed again |
/// | rotated, `rotated_at` past the idle limit | reuse stayed detectable for an idle limit after the rotation |
/// | any row whose session started past the absolute limit | the session itself is over |
///
/// **A NULL `rotated_at`** (a row rotated before migration 0037) is treated
/// as rotated long ago — what the exchange already does with it, which keeps
/// it outside the grace. The count before the merge found 10 such rows.
///
/// **The trade, stated:** a stolen token replayed after its rotated row is
/// pruned (an idle limit after the rotation) is `invalid`, not `reused`, and
/// revokes nothing.
const List<({String name, String where})> kRefreshPruneRules = [
  (
    name: 'unrotated_idle',
    where: 'NOT rotated AND created_at < now() - @idle:interval',
  ),
  (
    name: 'rotated_idle',
    where:
        'rotated AND (rotated_at IS NULL '
        'OR rotated_at < now() - @idle:interval)',
  ),
  (
    name: 'session_absolute',
    where: '$kFamilyStartedAt < now() - @absolute:interval',
  ),
];

/// The nightly prune of dead refresh-token rows, on the three tables.
///
/// Postgres only, like the code prune: the in-memory twins are dev and CI,
/// emptied by a restart.
///
/// **Safe against the exchange.** No row a refresh could still use matches:
/// an unrotated token past the idle limit is refused by the claim itself
/// (`expired`), a rotated row past the grace is only ever `reused`, and the
/// DELETE re-checks the rule on each row it locks (READ COMMITTED), so a row
/// that stopped matching meanwhile is kept. A grace sibling minted in a family
/// already past its absolute limit carries the family's start and is pruned
/// the next night.
class PostgresRefreshTokenPrune {
  PostgresRefreshTokenPrune(
    this._pool, {
    int batch = kRefreshPruneBatch,
    int maxBatches = kRefreshPruneMaxBatches,
  }) : _batch = batch,
       _maxBatches = maxBatches;

  final Pool<void> _pool;
  final int _batch;
  final int _maxBatches;

  /// Deletes every dead row of the three tables, up to [kRefreshPruneBatch] ×
  /// [kRefreshPruneMaxBatches] per rule per table; answers how many went.
  Future<int> prune() async {
    var total = 0;
    for (final on in kRefreshTables) {
      for (final rule in kRefreshPruneRules) {
        for (var i = 0; i < _maxBatches; i++) {
          final r = await _pool.execute(
            Sql.named(
              'DELETE FROM ${on.table} WHERE token_hash IN ('
              'SELECT token_hash FROM ${on.table} WHERE ${rule.where} '
              'LIMIT @batch) AND ${rule.where}',
            ),
            // Only the limits this rule names: a named parameter the SQL
            // does not use is refused.
            parameters: {
              if (rule.where.contains('@idle')) 'idle': on.limits.idle,
              if (rule.where.contains('@absolute'))
                'absolute': on.limits.absolute,
              'batch': _batch,
            },
            timeout: kRefreshPruneQueryTimeout,
          );
          total += r.affectedRows;
          if (r.affectedRows < _batch) break;
        }
      }
    }
    return total;
  }
}
