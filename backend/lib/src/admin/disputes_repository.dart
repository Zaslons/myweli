import '../appointments/appointment_repository.dart';
import 'audit_log_repository.dart';

/// Admin-recorded dispute cases on a booking. Myweli holds no funds, so a
/// dispute is a **record + resolution** (advisory + consequence), never a
/// money movement. Design: docs/design/admin-console.md §12.
abstract interface class DisputesRepository {
  Future<({List<Map<String, dynamic>> items, int total})> list({
    String? status,
    int page,
    int pageSize,
  });

  Future<Map<String, dynamic>?> byId(String id);

  /// Mark a dispute resolved with [resolution]; returns it, or null if absent.
  Future<Map<String, dynamic>?> resolve(
    String id, {
    required String resolution,
    required String resolvedBy,
  });

  // docs/design/admin-clients-page-erase.md §3.9, §5.1.

  /// Opens a dispute on [appointmentId] unless one is open there already; a
  /// resolved one does not count. The dispute and the line [audit] builds for
  /// it are one write: both or neither. [audit] may be called again when a
  /// transaction is run again, so it must only build the entry.
  Future<DisputeOpening> openIfNone({
    required String appointmentId,
    required String openedBy,
    required String reason,
    required AuditEntry Function(String disputeId) audit,
  });

  /// Every dispute of the bookings [ids], oldest first. One read.
  Future<List<DisputeMark>> forAppointments(List<String> ids);

  /// The open disputes on the bookings of client [userId], oldest first.
  Future<List<OpenDisputeRow>> openForUser(String userId);
}

/// What [DisputesRepository.openIfNone] did.
sealed class DisputeOpening {
  const DisputeOpening();
}

final class DisputeOpened extends DisputeOpening {
  const DisputeOpened(this.row);

  /// The new dispute, in the shape of [DisputesRepository.byId].
  final Map<String, dynamic> row;
}

/// Nothing was written: [id] is the open dispute (the oldest, if old data
/// holds two).
final class DisputeAlreadyOpen extends DisputeOpening {
  const DisputeAlreadyOpen(this.id);

  final String id;
}

/// Nothing was written: the booking does not exist, or no longer does.
final class DisputeAppointmentMissing extends DisputeOpening {
  const DisputeAppointmentMissing();
}

/// A dispute, as a booking of an admin list is marked with it. UTC.
typedef DisputeMark = ({
  String id,
  String appointmentId,
  String status,
  DateTime createdAt,
});

/// An open dispute with its booking's date, in UTC, and salon.
typedef OpenDisputeRow = ({
  String id,
  String appointmentId,
  DateTime appointmentDate,
  String providerId,
});

/// [openIfNone] needs the log its line goes to and the bookings;
/// [openForUser] needs the bookings. Without them they throw.
class InMemoryDisputesRepository implements DisputesRepository {
  InMemoryDisputesRepository({
    InMemoryAuditLogRepository? audit,
    AppointmentRepository? appointments,
  }) : _audit = audit,
       _appointments = appointments;

  final InMemoryAuditLogRepository? _audit;
  final AppointmentRepository? _appointments;

  /// Oldest first.
  final List<Map<String, dynamic>> _rows = [];
  var _seq = 0;

  Map<String, dynamic> _open(
    String appointmentId,
    String openedBy,
    String reason,
  ) => {
    'id': 'dispute_${_seq++}',
    'appointmentId': appointmentId,
    'openedBy': openedBy,
    'status': 'open',
    'reason': reason,
    'resolution': null,
    'createdAt': DateTime.now().toUtc().toIso8601String(),
    'resolvedBy': null,
    'resolvedAt': null,
  };

  static DateTime _createdAt(Map<String, dynamic> r) =>
      DateTime.parse(r['createdAt'] as String);

  @override
  Future<DisputeOpening> openIfNone({
    required String appointmentId,
    required String openedBy,
    required String reason,
    required AuditEntry Function(String disputeId) audit,
  }) async {
    final log =
        _audit ??
        (throw StateError('openIfNone needs the audit log its line goes to'));
    final bookings =
        _appointments ?? (throw StateError('openIfNone needs the bookings'));
    if (await bookings.byId(appointmentId) == null) {
      return const DisputeAppointmentMissing();
    }
    // Nothing yields from here on: the twin of the lock on the booking. The
    // line goes first, so that a log that refuses it leaves no dispute.
    for (final r in _rows) {
      if (r['appointmentId'] == appointmentId && r['status'] == 'open') {
        return DisputeAlreadyOpen(r['id'] as String);
      }
    }
    final row = _open(appointmentId, openedBy, reason);
    log.appendNow(audit(row['id'] as String));
    _rows.add(row);
    return DisputeOpened({...row});
  }

  @override
  Future<List<DisputeMark>> forAppointments(List<String> ids) async {
    final wanted = ids.toSet();
    return [
      for (final r in _rows)
        if (wanted.contains(r['appointmentId']))
          (
            id: r['id'] as String,
            appointmentId: r['appointmentId'] as String,
            status: r['status'] as String,
            createdAt: _createdAt(r),
          ),
    ];
  }

  @override
  Future<List<OpenDisputeRow>> openForUser(String userId) async {
    final bookings =
        _appointments ?? (throw StateError('openForUser needs the bookings'));
    final open = [
      for (final r in _rows)
        if (r['status'] == 'open')
          (id: r['id'] as String, on: r['appointmentId'] as String),
    ];
    final out = <OpenDisputeRow>[];
    for (final d in open) {
      final a = await bookings.byId(d.on);
      if (a == null || a['userId'] != userId) continue;
      out.add((
        id: d.id,
        appointmentId: d.on,
        appointmentDate: DateTime.parse(a['appointmentDate'] as String).toUtc(),
        providerId: a['providerId'] as String,
      ));
    }
    return out;
  }

  /// Old data as production may hold it: two open disputes on one booking,
  /// which [openIfNone] no longer makes. Tests only.
  void plantForTest({
    required String id,
    required String appointmentId,
    String status = 'open',
    DateTime? createdAt,
  }) {
    final at = (createdAt ?? DateTime.now()).toUtc();
    final row = _open(appointmentId, 'admin_planted', 'planted')
      ..['id'] = id
      ..['status'] = status
      ..['createdAt'] = at.toIso8601String();
    // At its own place by age, then by id, as Postgres orders them.
    final i = _rows.indexWhere((r) {
      final byAge = _createdAt(r).compareTo(at);
      return byAge > 0 || (byAge == 0 && (r['id'] as String).compareTo(id) > 0);
    });
    _rows.insert(i < 0 ? _rows.length : i, row);
  }

  @override
  Future<({List<Map<String, dynamic>> items, int total})> list({
    String? status,
    int page = 1,
    int pageSize = 20,
  }) async {
    final all = _rows
        .where((r) => status == null || r['status'] == status)
        .toList()
        .reversed
        .toList();
    final start = (page - 1) * pageSize;
    final items = start >= all.length
        ? <Map<String, dynamic>>[]
        : all.sublist(start, (start + pageSize).clamp(0, all.length));
    return (items: items, total: all.length);
  }

  @override
  Future<Map<String, dynamic>?> byId(String id) async {
    for (final r in _rows) {
      if (r['id'] == id) return r;
    }
    return null;
  }

  @override
  Future<Map<String, dynamic>?> resolve(
    String id, {
    required String resolution,
    required String resolvedBy,
  }) async {
    final row = await byId(id);
    if (row == null) return null;
    row
      ..['status'] = 'resolved'
      ..['resolution'] = resolution
      ..['resolvedBy'] = resolvedBy
      ..['resolvedAt'] = DateTime.now().toUtc().toIso8601String();
    return row;
  }
}
