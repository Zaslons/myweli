import 'dart:convert';
import 'dart:math';

import 'package:postgres/postgres.dart';

import '../admin/audit_log_repository.dart';
import '../admin/disputes_repository.dart';
import 'postgres_audit_log_repository.dart';
import 'transaction_retry.dart';

/// Postgres-backed dispute records (table `disputes`, migration `0014`).
class PostgresDisputesRepository implements DisputesRepository {
  PostgresDisputesRepository(this._pool);

  final Pool<void> _pool;
  final _rng = Random.secure();

  String _id() {
    final bytes = List<int>.generate(12, (_) => _rng.nextInt(256));
    return 'dispute_${base64Url.encode(bytes).replaceAll('=', '')}';
  }

  @override
  Future<({List<Map<String, dynamic>> items, int total})> list({
    String? status,
    int page = 1,
    int pageSize = 20,
  }) async {
    final where = status != null ? 'WHERE status = @status' : '';
    final params = <String, Object?>{if (status != null) 'status': status};
    final count = await _pool.execute(
      Sql.named('SELECT COUNT(*)::int AS n FROM disputes $where'),
      parameters: params,
    );
    final rows = await _pool.execute(
      Sql.named(
        'SELECT * FROM disputes $where '
        'ORDER BY created_at DESC LIMIT @ps OFFSET @off',
      ),
      parameters: {...params, 'ps': pageSize, 'off': (page - 1) * pageSize},
    );
    return (
      items: rows.map((r) => _dto(r.toColumnMap())).toList(),
      total: count.first.toColumnMap()['n'] as int,
    );
  }

  @override
  Future<Map<String, dynamic>?> byId(String id) async {
    final rows = await _pool.execute(
      Sql.named('SELECT * FROM disputes WHERE id = @id'),
      parameters: {'id': id},
    );
    if (rows.isEmpty) return null;
    return _dto(rows.first.toColumnMap());
  }

  @override
  Future<Map<String, dynamic>?> resolve(
    String id, {
    required String resolution,
    required String resolvedBy,
  }) async {
    final rows = await _pool.execute(
      Sql.named(
        "UPDATE disputes SET status = 'resolved', resolution = @r, "
        'resolved_by = @by, resolved_at = now() WHERE id = @id RETURNING *',
      ),
      parameters: {'id': id, 'r': resolution, 'by': resolvedBy},
    );
    if (rows.isEmpty) return null;
    return _dto(rows.first.toColumnMap());
  }

  @override
  Future<DisputeOpening> openIfNone({
    required String appointmentId,
    required String openedBy,
    required String reason,
    required AuditEntry Function(String disputeId) audit,
  }) => retriedTransaction(
    () => _pool.runTx((tx) async {
      // The lock makes two requests on one booking queue: no index forbids a
      // second open dispute (docs/design/admin-clients-page-erase.md §4). Not
      // FOR UPDATE, which would also hold up an insert that references it.
      final booking = await tx.execute(
        Sql.named(
          'SELECT id FROM appointments WHERE id = @a FOR NO KEY UPDATE',
        ),
        parameters: {'a': appointmentId},
      );
      if (booking.isEmpty) return const DisputeAppointmentMissing();
      final open = await tx.execute(
        Sql.named(
          "SELECT id FROM disputes WHERE appointment_id = @a AND status = 'open' "
          'ORDER BY created_at, id COLLATE "C" LIMIT 1',
        ),
        parameters: {'a': appointmentId},
      );
      if (open.isNotEmpty) return DisputeAlreadyOpen(open.first[0]! as String);
      final rows = await tx.execute(
        Sql.named(
          'INSERT INTO disputes (id, appointment_id, opened_by, reason) '
          'VALUES (@id, @appt, @by, @reason) RETURNING *',
        ),
        parameters: {
          'id': _id(),
          'appt': appointmentId,
          'by': openedBy,
          'reason': reason,
        },
      );
      final row = _dto(rows.first.toColumnMap());
      await PostgresAuditLogRepository.insert(tx, audit(row['id'] as String));
      return DisputeOpened(row);
    }),
  );

  @override
  Future<List<DisputeMark>> forAppointments(List<String> ids) async {
    if (ids.isEmpty) return const [];
    final rows = await _pool.execute(
      Sql.named(
        'SELECT id, appointment_id, status, created_at FROM disputes '
        'WHERE appointment_id = ANY(@ids:_text) '
        'ORDER BY created_at, id COLLATE "C"',
      ),
      parameters: {'ids': ids},
    );
    return [
      for (final r in rows)
        (
          id: r[0]! as String,
          appointmentId: r[1]! as String,
          status: r[2]! as String,
          createdAt: (r[3]! as DateTime).toUtc(),
        ),
    ];
  }

  @override
  Future<List<OpenDisputeRow>> openForUser(String userId) async {
    final rows = await _pool.execute(
      Sql.named(
        'SELECT d.id, d.appointment_id, a.appointment_date, a.provider_id '
        'FROM disputes d JOIN appointments a ON a.id = d.appointment_id '
        "WHERE a.user_id = @u AND d.status = 'open' "
        'ORDER BY d.created_at, d.id COLLATE "C"',
      ),
      parameters: {'u': userId},
    );
    return [
      for (final r in rows)
        (
          id: r[0]! as String,
          appointmentId: r[1]! as String,
          appointmentDate: (r[2]! as DateTime).toUtc(),
          providerId: r[3]! as String,
        ),
    ];
  }

  Map<String, dynamic> _dto(Map<String, dynamic> m) => {
    'id': m['id'],
    'appointmentId': m['appointment_id'],
    'openedBy': m['opened_by'],
    'status': m['status'],
    'reason': m['reason'],
    'resolution': m['resolution'],
    'createdAt': (m['created_at'] as DateTime).toIso8601String(),
    'resolvedBy': m['resolved_by'],
    'resolvedAt': (m['resolved_at'] as DateTime?)?.toIso8601String(),
  };
}
