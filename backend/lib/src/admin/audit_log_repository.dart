/// One privileged admin action to record. Append-only.
typedef AuditEntry = ({
  String actorAdminId,
  String action,
  String targetType,
  String? targetId,
  String? reason,
  Map<String, dynamic> metadata,
});

/// A client's latest suspension, from the log's own lines: when, the reason
/// typed, and when it was lifted (null while it holds). Dates in UTC.
typedef SuspensionRecord = ({DateTime at, String? reason, DateTime? liftedAt});

/// Append-only log of every privileged admin action (who, what, target, reason).
/// The audit trail is the backbone of the admin trust boundary
/// (docs/BACKEND.md §7 T17). There is intentionally no update/delete.
abstract interface class AuditLogRepository {
  Future<void> append(AuditEntry entry);

  /// Newest-first, paginated, optionally filtered by actor / action.
  Future<({List<Map<String, dynamic>> items, int total})> list({
    int page,
    int pageSize,
    String? actor,
    String? action,
  });

  /// The latest `user.ban` line of client [userId] and the first `user.unban`
  /// after it; null when the log holds no ban of theirs — which an account
  /// banned directly in the database has none of. A scan on Postgres, once per
  /// opening of a client's page: docs/design/admin-clients-page-erase.md §4
  /// says when an index is due.
  Future<SuspensionRecord?> lastSuspension(String userId);
}

class InMemoryAuditLogRepository implements AuditLogRepository {
  final List<Map<String, dynamic>> _rows = [];
  var _seq = 0;

  @override
  Future<void> append(AuditEntry entry) async => appendNow(entry);

  /// [append] with no asynchronous gap, for another in-memory store that
  /// records its own change and the audit row as one write.
  void appendNow(AuditEntry entry) {
    _rows.add({
      'id': 'audit_${_seq++}',
      'actorAdminId': entry.actorAdminId,
      'action': entry.action,
      'targetType': entry.targetType,
      'targetId': entry.targetId,
      'reason': entry.reason,
      'metadata': entry.metadata,
      'createdAt': DateTime.now().toUtc().toIso8601String(),
    });
  }

  /// By the order of the lines, never their timestamps: two can share one.
  @override
  Future<SuspensionRecord?> lastSuspension(String userId) async {
    bool isLine(Map<String, dynamic> r, String action) =>
        r['targetType'] == 'user' &&
        r['targetId'] == userId &&
        r['action'] == action;
    DateTime at(Map<String, dynamic> r) =>
        DateTime.parse(r['createdAt'] as String);
    final i = _rows.lastIndexWhere((r) => isLine(r, 'user.ban'));
    if (i < 0) return null;
    final lifted = _rows.indexWhere((r) => isLine(r, 'user.unban'), i + 1);
    return (
      at: at(_rows[i]),
      reason: _rows[i]['reason'] as String?,
      liftedAt: lifted < 0 ? null : at(_rows[lifted]),
    );
  }

  @override
  Future<({List<Map<String, dynamic>> items, int total})> list({
    int page = 1,
    int pageSize = 20,
    String? actor,
    String? action,
  }) async {
    final filtered = _rows
        .where((r) => actor == null || r['actorAdminId'] == actor)
        .where((r) => action == null || r['action'] == action)
        .toList()
        .reversed
        .toList();
    final start = (page - 1) * pageSize;
    final items = start >= filtered.length
        ? <Map<String, dynamic>>[]
        : filtered.sublist(start, (start + pageSize).clamp(0, filtered.length));
    return (items: items, total: filtered.length);
  }
}
