import 'dart:convert';
import 'dart:math';

import 'package:postgres/postgres.dart';

import '../admin/audit_log_repository.dart';

/// Postgres-backed append-only audit log.
class PostgresAuditLogRepository implements AuditLogRepository {
  PostgresAuditLogRepository(this._pool);

  final Pool<void> _pool;
  static final _rng = Random.secure();

  static String _id() {
    final bytes = List<int>.generate(12, (_) => _rng.nextInt(256));
    return 'audit_${base64Url.encode(bytes).replaceAll('=', '')}';
  }

  @override
  Future<void> append(AuditEntry entry) => insert(_pool, entry);

  /// The insert of [append] on [session]: a repository that records its own
  /// change and the audit row as one write passes its transaction.
  ///
  /// The date is the insert's own, not the column's `now()`, which is when the
  /// transaction BEGAN: a ban that began first and got the account second would
  /// be dated before the lifting it follows, and [lastSuspension] would call it
  /// lifted.
  static Future<void> insert(Session session, AuditEntry entry) async {
    await session.execute(
      Sql.named(
        'INSERT INTO audit_log '
        '(id, actor_admin_id, action, target_type, target_id, reason, '
        'metadata, created_at) VALUES (@id, @actor, @action, @tt, @ti, '
        '@reason, @meta:jsonb, clock_timestamp())',
      ),
      parameters: {
        'id': _id(),
        'actor': entry.actorAdminId,
        'action': entry.action,
        'tt': entry.targetType,
        'ti': entry.targetId,
        'reason': entry.reason,
        'meta': jsonEncode(entry.metadata),
      },
    );
  }

  @override
  Future<SuspensionRecord?> lastSuspension(String userId) async {
    final rows = await _pool.execute(
      Sql.named(
        'SELECT b.created_at, b.reason, '
        '(SELECT u.created_at FROM audit_log u '
        "WHERE u.target_type = 'user' AND u.target_id = b.target_id "
        "AND u.action = 'user.unban' AND u.created_at > b.created_at "
        'ORDER BY u.created_at, u.id LIMIT 1) AS lifted_at '
        'FROM audit_log b '
        "WHERE b.target_type = 'user' AND b.target_id = @id "
        "AND b.action = 'user.ban' "
        'ORDER BY b.created_at DESC, b.id DESC LIMIT 1',
      ),
      parameters: {'id': userId},
    );
    if (rows.isEmpty) return null;
    final row = rows.first;
    return (
      at: (row[0]! as DateTime).toUtc(),
      reason: row[1] as String?,
      liftedAt: (row[2] as DateTime?)?.toUtc(),
    );
  }

  @override
  Future<({List<Map<String, dynamic>> items, int total})> list({
    int page = 1,
    int pageSize = 20,
    String? actor,
    String? action,
  }) async {
    final where = <String>[];
    final params = <String, dynamic>{};
    if (actor != null) {
      where.add('actor_admin_id = @actor');
      params['actor'] = actor;
    }
    if (action != null) {
      where.add('action = @action');
      params['action'] = action;
    }
    final clause = where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}';

    final count = await _pool.execute(
      Sql.named('SELECT COUNT(*)::int FROM audit_log $clause'),
      parameters: params,
    );
    final total = count.first[0]! as int;

    final rows = await _pool.execute(
      Sql.named(
        'SELECT id, actor_admin_id, action, target_type, target_id, reason, '
        'metadata, created_at FROM audit_log $clause '
        'ORDER BY created_at DESC LIMIT @ps OFFSET @off',
      ),
      parameters: {...params, 'ps': pageSize, 'off': (page - 1) * pageSize},
    );

    return (
      items: rows.map((r) {
        final meta = r[6];
        return {
          'id': r[0],
          'actorAdminId': r[1],
          'action': r[2],
          'targetType': r[3],
          'targetId': r[4],
          'reason': r[5],
          'metadata': meta is String ? jsonDecode(meta) : meta,
          'createdAt': (r[7]! as DateTime).toUtc().toIso8601String(),
        };
      }).toList(),
      total: total,
    );
  }
}
