import 'package:myweli_backend/src/admin/audit_log_repository.dart';
import 'package:test/test.dart';

import 'last_suspension_contract.dart';

/// The in-memory half of [lastSuspensionContract].
void main() {
  late InMemoryAuditLogRepository repo;
  setUp(() => repo = InMemoryAuditLogRepository());

  lastSuspensionContract(
    repo: () => repo,
    plant: (action, targetId, {targetType = 'user', reason}) async {
      repo.appendNow((
        actorAdminId: 'admin_1',
        action: action,
        targetType: targetType,
        targetId: targetId,
        reason: reason,
        metadata: const {},
      ));
      final line = (await repo.list(pageSize: 1)).items.single;
      return DateTime.parse(line['createdAt'] as String);
    },
  );
}
