import 'package:myweli_backend/src/auth/auth_repository.dart';
import 'package:myweli_backend/src/auth/demo_client_seam.dart';
import 'package:myweli_backend/src/auth/tokens.dart';
import 'package:test/test.dart';

import 'phone_proven_contract.dart';

/// The in-memory half of [phoneProvenContract], and what only this store
/// has: no index by number (docs/design/phone-number-one-account.md §3.2).
void main() {
  final tokens = TokenService(secret: 'test-secret');
  late InMemoryAuthRepository repo;
  setUp(() {
    repo = InMemoryAuthRepository(tokens: tokens, echoDevCode: true);
  });

  group('the store contract (in memory)', () {
    phoneProvenContract(repo: () => repo);
  });

  // The store-review account is written with its number NOT proven, and the
  // map « number → account » this store kept before filed it all the same.
  test('the store-review account types a number: a code for that number '
      'opens a new account, twice the same, and the review account keeps '
      'its own', () async {
    const phone = '+2250700000000';
    Future<String> review() async => (await repo.loginReserved(
      id: kDemoClientId,
      email: 'review@example.test',
      name: 'Review',
      phone: phone,
    )).login.user!.id;
    Future<String> prove() async => (await repo.verifyOtp(
      phone,
      (await repo.requestOtp(phone)).devCode!,
    )).user!.id;

    expect(await review(), kDemoClientId);
    final holder = await prove();
    expect(holder, isNot(kDemoClientId));
    // Signing the review account in again writes its row again.
    expect(await review(), kDemoClientId);
    expect(await prove(), holder);
    final u = (await repo.userById(kDemoClientId))!;
    expect((u.phoneNumber, u.phoneVerified), (phone, false));
  });
}
