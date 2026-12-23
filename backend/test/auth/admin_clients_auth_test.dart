import 'package:myweli_backend/src/admin/audit_log_repository.dart';
import 'package:myweli_backend/src/auth/auth_repository.dart';
import 'package:myweli_backend/src/auth/tokens.dart';
import 'package:test/test.dart';

import '../admin/text_like_audit_log.dart';
import 'admin_clients_auth_contract.dart';

/// The in-memory half of [adminClientsAuthContract], and what only this store
/// has: a log it may have been built without.
/// docs/design/admin-clients-page-erase.md §5.1.
void main() {
  final tokens = TokenService(secret: 'test-secret');
  InMemoryAuthRepository store({InMemoryAuditLogRepository? audit}) =>
      InMemoryAuthRepository(tokens: tokens, echoDevCode: true, audit: audit);

  group('the store contract (in memory)', () {
    late InMemoryAuditLogRepository audit;
    late InMemoryAuthRepository repo;
    setUp(() {
      audit = TextLikeAuditLog();
      repo = store(audit: audit);
    });

    adminClientsAuthContract(
      repo: () => repo,
      audit: () => audit,
      storeAddress: (id, email) async {
        repo.plantUnprovenEmailForTest(id, email); // the index's key
        (await repo.userById(id))!.email = email;
      },
      forceStatus: (id, status) async =>
          (await repo.userById(id))!.status = status,
    );
  });

  test('plantCreatedAtForTest carries the two links over', () async {
    final repo = store();
    for (final provider in ['google', 'apple']) {
      final id = (await repo.loginWithSocial(
        provider: provider,
        sub: 's1',
      )).user!.id;
      repo.plantCreatedAtForTest(id, DateTime.utc(2027));
      final u = (await repo.userById(id))!;
      expect(u.googleLinked, provider == 'google');
      expect(u.appleLinked, provider == 'apple');
    }
  });

  test('built without an audit log, it refuses a call that carries a line: it '
      'throws, and nothing changed', () async {
    final repo = store();
    final r = await repo.verifyEmailOtp(
      'client@example.test',
      (await repo.requestEmailOtp('client@example.test')).devCode!,
    );
    final id = r.user!.id;
    const entry = (
      actorAdminId: 'admin_1',
      action: 'user.ban',
      targetType: 'user',
      targetId: 'x',
      reason: null,
      metadata: <String, dynamic>{},
    );
    await expectLater(
      repo.setStatus(id, 'banned', audit: (_) => entry),
      throwsStateError,
    );
    await expectLater(repo.deleteUser(id, audit: entry), throwsStateError);
    expect((await repo.userById(id))!.status, 'active');
    expect((await repo.refresh(r.tokens!.refreshToken)).ok, isTrue);
  });
}
