import 'package:myweli_backend/src/admin/admin_auth_repository.dart';
import 'package:myweli_backend/src/auth/login_throttle.dart';
import 'package:test/test.dart';

/// The store's real throttle, counting what it is asked and able to fail one
/// call at a time. Switchable, because the fixture signs in first.
class ProbedThrottle implements LoginThrottle {
  ProbedThrottle(this._inner);
  final LoginThrottle _inner;

  /// The keys of the tries spent and not given back since, and of the resets
  /// asked.
  final List<String> counted = [];
  final List<String> cleared = [];
  bool readFails = false;
  bool countFails = false;
  bool resetFails = false;

  @override
  Future<bool> isLocked(String key) async =>
      readFails ? throw StateError('down') : _inner.isLocked(key);

  @override
  Future<void> recordFailure(String key) async {
    if (countFails) throw StateError('down');
    counted.add(key);
    await _inner.recordFailure(key);
  }

  @override
  Future<bool> takeTry(String key) async {
    if (countFails) throw StateError('down');
    counted.add(key);
    return _inner.takeTry(key);
  }

  @override
  Future<void> reset(String key) async {
    if (resetFails) throw StateError('down');
    counted.removeWhere((k) => k == key);
    cleared.add(key);
    await _inner.reset(key);
  }
}

/// [AdminAuthRepository.verifyPassword], run against BOTH stores:
/// `verify_password_test.dart` and `db/postgres_admin_clients_auth_test.dart`.
/// Not a test file itself. docs/design/admin-clients-page-erase.md §8.1.
///
/// [repo] uses [throttle], over a throttle of five tries. [idOf] is the id of
/// the admin holding an address, [disable] sets the status `disabled`.
void verifyPasswordContract({
  required AdminAuthRepository Function() repo,
  required ProbedThrottle Function() throttle,
  required Future<String> Function(String email) idOf,
  required Future<void> Function(String adminId) disable,
}) {
  const right = 'the-right-password';
  const wrong = 'not-the-password';
  const refused = (ok: false, error: 'wrong_password');
  final run = DateTime.now().microsecondsSinceEpoch;
  var n = 0;
  late String email;
  late String id;

  setUp(() async {
    email = 'admin-verify-${n++}-$run@example.test';
    await repo().ensureSeedAdmin(email: email, password: right);
    id = await idOf(email);
  });

  Future<AdminPasswordCheckResult> check(String password) =>
      repo().verifyPassword(adminId: id, password: password);

  test('right: ok, nothing counted, the password and the session as they '
      'were', () async {
    final session = (await repo().login(email, right)).tokens!;
    expect(await check(right), (ok: true, error: null));
    expect(throttle().counted, isEmpty);
    expect((await repo().refresh(session.refreshToken)).ok, isTrue);
    expect((await repo().login(email, right)).ok, isTrue);
  });

  test(
    'wrong: wrong_password, counted once under the sign-in\'s key',
    () async {
      expect(await check(wrong), refused);
      expect(throttle().counted, [adminThrottleKey(email)]);
    },
  );

  test(
    'an unknown admin: wrong_password, never not_found, nothing counted',
    () async {
      expect(
        await repo().verifyPassword(adminId: 'admin_nobody', password: right),
        refused,
      );
      expect(throttle().counted, isEmpty);
    },
  );

  test(
    'a disabled admin: wrong_password with the right password, counted',
    () async {
      await disable(id);
      expect(await check(right), refused);
      expect(throttle().counted, [adminThrottleKey(email)]);
    },
  );

  test('four failures at the sign-in and one here lock both, the right '
      'password included', () async {
    for (var i = 0; i < 4; i++) {
      expect((await repo().login(email, wrong)).error, 'invalid_credentials');
    }
    expect(await check(wrong), refused);
    expect(await check(right), (ok: false, error: 'locked_out'));
    expect((await repo().login(email, right)).error, 'locked_out');
    expect(throttle().counted, hasLength(5), reason: 'a locked try is free');
  });

  test('twelve wrong at once: five are compared, no more, and the right one '
      'is then refused', () async {
    final all = await Future.wait([for (var i = 0; i < 12; i++) check(wrong)]);
    expect(all.where((r) => r == refused), hasLength(5));
    expect(all.where((r) => r.error == 'locked_out'), hasLength(7));
    expect(await check(right), (ok: false, error: 'locked_out'));
  });

  test('40 « é », 80 bytes: not the password, and nothing throws with it, '
      'here or at the sign-in', () async {
    final long = 'é' * 40;
    expect(await check(long), refused);
    expect(throttle().counted, hasLength(1));
    expect((await repo().login(email, long)).error, 'invalid_credentials');
    expect(
      await repo().changePassword(
        adminId: id,
        currentPassword: long,
        newPassword: 'another-password',
      ),
      (ok: false, error: 'invalid_credentials'),
    );
  });

  test('a success clears the counter', () async {
    for (var i = 0; i < 4; i++) {
      await check(wrong);
    }
    expect((await check(right)).ok, isTrue);
    expect(await check(wrong), refused);
    expect((await check(right)).ok, isTrue, reason: 'one failure, not five');
  });

  test('the counter\'s store fails on the read: refused, even right', () async {
    throttle().readFails = true;
    expect(await check(right), (ok: false, error: 'throttle_unavailable'));
  });

  test('the counter\'s store fails on the count: throttle_unavailable, not '
      'an uncounted wrong_password', () async {
    throttle().countFails = true;
    expect(await check(wrong), (ok: false, error: 'throttle_unavailable'));
    expect(await check(right), (
      ok: false,
      error: 'throttle_unavailable',
    ), reason: 'the try is counted before it is compared');
  });

  test('the counter\'s store fails on the reset: the right password still '
      'passes', () async {
    throttle().resetFails = true;
    expect(await check(right), (ok: true, error: null));
  });
}
