import 'package:myweli_backend/src/admin/admin_auth_repository.dart';
import 'package:myweli_backend/src/auth/login_throttle.dart';
import 'package:myweli_backend/src/auth/tokens.dart';
import 'package:test/test.dart';

import 'verify_password_contract.dart';

/// The in-memory half of [verifyPasswordContract].
void main() {
  final tokens = TokenService(secret: 'test-secret');
  late ProbedThrottle throttle;
  late InMemoryAdminAuthRepository repo;
  setUp(() {
    throttle = ProbedThrottle(InMemoryLoginThrottle());
    repo = InMemoryAdminAuthRepository(tokens: tokens, throttle: throttle);
  });

  verifyPasswordContract(
    repo: () => repo,
    throttle: () => throttle,
    // The store has no read by address: the id is the first one it gives.
    idOf: (email) async {
      final a = (await repo.adminById('admin_0'))!;
      expect(a.email, email);
      return a.id;
    },
    disable: (id) async => repo.setStatusForTest(id, 'disabled'),
  );
}
