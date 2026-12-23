import 'package:myweli_backend/src/admin/audit_log_repository.dart';

/// U+0000, which Postgres refuses in a `text` value: a reason holding it makes
/// a line's insert fail there.
final String nul = String.fromCharCode(0);

/// The in-memory audit log, refusing what Postgres's `text` refuses, so that
/// one contract makes a line's write fail on both stores.
class TextLikeAuditLog extends InMemoryAuditLogRepository {
  @override
  void appendNow(AuditEntry entry) {
    if (entry.reason?.contains(nul) ?? false) {
      throw const FormatException('invalid byte sequence');
    }
    super.appendNow(entry);
  }
}
