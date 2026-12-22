import 'dart:async';

import 'package:mocktail/mocktail.dart';
import 'package:myweli_backend/src/admin/admin_auth_repository.dart';
import 'package:myweli_backend/src/admin/admin_kyc_service.dart'
    show AdminResult;
import 'package:myweli_backend/src/admin/admin_user_service.dart';
import 'package:myweli_backend/src/admin/audit_log_repository.dart'
    show AuditEntry;
import 'package:myweli_backend/src/admin/disputes_repository.dart';
import 'package:myweli_backend/src/auth/demo_client_seam.dart';
import 'package:myweli_backend/src/privacy/user_erasure_service.dart';
import 'package:test/test.dart';

import 'admin_clients_world.dart';

/// Runs [onRead] when the open disputes are asked: between the erase's own
/// check of the bookings and the cascade's.
class _Racing extends InMemoryDisputesRepository {
  _Racing({required super.appointments, required this.onRead});

  final Future<void> Function() onRead;

  @override
  Future<List<OpenDisputeRow>> openForUser(String userId) async {
    await onRead();
    return super.openForUser(userId);
  }
}

/// The cascade, refusing [refusals] times because of an upcoming booking.
class _RefusingErasure extends Fake implements UserErasureService {
  _RefusingErasure(this._inner, this.refusals);

  final UserErasureService _inner;
  int refusals;

  @override
  Future<({bool ok, String? error})> eraseUser(
    String userId, {
    AuditEntry? audit,
  }) async => refusals-- > 0
      ? (ok: false, error: 'future_bookings')
      : _inner.eraseUser(userId, audit: audit);
}

class _BrokenAdminAuth extends Mock implements AdminAuthRepository {}

/// The guarded erase of a client account
/// (docs/design/admin-clients-page-erase.md §3.7, §8.1, §8.4). The cascade
/// reads the real clock, so the dates here are around the real now.
void main() {
  const email = 'client@example.test';
  const caseRef = 'MWC-A1B2C3';
  late ClientsWorld w;
  late AdminUserService svc;
  late String admin;
  late String id;

  DateTime inDays(int n) => DateTime.now().toUtc().add(Duration(days: n));

  setUp(() async {
    w = ClientsWorld();
    svc = w.service();
    admin = await w.admin();
    id = await w.google();
    await w.devices.upsert(
      token: 'phone',
      userId: id,
      role: 'user',
      platform: 'android',
    );
    await w.favorites.add(id, 'salon_1');
  });

  Future<AdminResult> erase({
    String? target,
    String confirmEmail = email,
    String reason = 'support_request',
    String? ref = caseRef,
    String password = ClientsWorld.password,
    AdminUserService? by,
  }) => (by ?? svc).erase(
    admin,
    target ?? id,
    confirmEmail: confirmEmail,
    reason: reason,
    caseRef: ref,
    password: password,
  );

  /// The account and what hangs on it are as they were, no line was written,
  /// and [tries] of the admin's five are gone.
  Future<void> untouched({int tries = 0}) async {
    expect(await w.auth.userById(id), isNotNull);
    expect(await w.devices.tokensForUser(id), ['phone']);
    expect(await w.favorites.listForUser(id), ['salon_1']);
    expect([
      for (final l in await w.lines())
        if (l['action'] == 'user.erase') l,
    ], isEmpty);
    expect(w.throttle.counted, hasLength(tries));
  }

  Future<void> refused(
    Future<AdminResult> answer,
    String error, {
    int tries = 0,
  }) async {
    final r = await answer;
    expect((r.ok, r.error, r.data), (false, error, null));
    await untouched(tries: tries);
  }

  group('it goes through', () {
    test('on a support request: the person is gone, and one line has the '
        'reason and the case, never who it was', () async {
      final r = await erase(confirmEmail: ' Client@Example.TEST ');
      expect((r.ok, r.error, r.data), (true, null, null));
      expect(await w.auth.userById(id), isNull);
      expect(await w.devices.tokensForUser(id), isEmpty);
      expect(await w.favorites.listForUser(id), isEmpty);
      final line = (await w.lines()).single;
      expect(line['actorAdminId'], admin);
      expect(line['action'], 'user.erase');
      expect(line['targetType'], 'user');
      expect(line['targetId'], id);
      expect(line['reason'], 'support_request');
      expect(line['metadata'], {'caseRef': caseRef});
      expect('$line'.toLowerCase(), isNot(contains('client@')));
      expect('$line', isNot(contains('Awa')));
      expect(w.throttle.counted, isEmpty);
    });

    test('an address on file with capitals and spaces is the one typed '
        'without', () async {
      (await w.auth.userById(id))!.email = ' Client@Example.test ';
      expect((await erase()).ok, isTrue);
      expect(await w.auth.userById(id), isNull);
    });

    test('on a test account of ours, its address proven or not: no case '
        'number in the line', () async {
      (await w.auth.userById(id))!.emailVerified = false;
      expect((await erase(reason: 'test_account', ref: null)).ok, isTrue);
      final line = (await w.lines()).single;
      expect(line['reason'], 'test_account');
      expect(line['metadata'], isEmpty);
    });

    test('a past or cancelled booking, a resolved dispute and another '
        'client\'s open one do not stop it', () async {
      final past = await w.book(id, inDays(-3));
      await w.book(id, inDays(3), status: 'cancelled');
      final theirs = await w.book('somebody_else', inDays(3));
      w.disputes
        ..plantForTest(id: 'done', appointmentId: past, status: 'resolved')
        ..plantForTest(id: 'theirs', appointmentId: theirs);
      expect((await erase()).ok, isTrue);
    });

    test(
      'twice at once: one goes through, one finds nobody, one line',
      () async {
        final both = await Future.wait([erase(), erase()]);
        expect([for (final r in both) r.ok]..sort((a, b) => a ? -1 : 1), [
          true,
          false,
        ]);
        expect(both.singleWhere((r) => !r.ok).error, 'not_found');
        expect(await w.lines(), hasLength(1));
      },
    );

    test('again afterwards: not_found', () async {
      await erase();
      expect((await erase()).error, 'not_found');
      expect(await w.lines(), hasLength(1));
    });
  });

  group('3. what was sent', () {
    test('an address, a reason, a case number or a password that cannot be '
        'is invalid_input, and nothing is read', () async {
      final calls = <String>[];
      final counted = w.service(calls: calls);
      final sent = <String, Future<AdminResult> Function()>{
        'no address': () => erase(by: counted, confirmEmail: ''),
        'no @': () => erase(by: counted, confirmEmail: 'client'),
        'two @': () => erase(by: counted, confirmEmail: 'a@b@c'),
        '255': () =>
            erase(by: counted, confirmEmail: '${'a' * 242}@example.test'),
        'no reason': () => erase(by: counted, reason: '', ref: null),
        'free text': () =>
            erase(by: counted, reason: 'demande par e-mail', ref: null),
        'no case': () => erase(by: counted, ref: null),
        'empty case': () => erase(by: counted, ref: ''),
        'short case': () => erase(by: counted, ref: 'MWC-A1B2C'),
        'lower case': () => erase(by: counted, ref: 'MWC-a1b2c3'),
        'spaced case': () => erase(by: counted, ref: ' $caseRef'),
        'line after': () => erase(by: counted, ref: '$caseRef\n'),
        'a case on a test account': () =>
            erase(by: counted, reason: 'test_account'),
        'no password': () => erase(by: counted, password: ''),
        '73': () => erase(by: counted, password: 'x' * 73),
        '40 letters, 80 bytes': () => erase(by: counted, password: 'é' * 40),
      };
      for (final MapEntry(:key, :value) in sent.entries) {
        final r = await value();
        expect((r.ok, r.error), (false, 'invalid_input'), reason: key);
      }
      expect(calls, isEmpty);
      await untouched();
    });

    test('72 characters are a password', () async {
      await refused(erase(password: 'x' * 72), 'wrong_password', tries: 1);
    });

    test('is checked before the account', () async {
      await refused(erase(target: 'nope', password: ''), 'invalid_input');
    });
  });

  test('4. nobody: not_found, no try spent', () async {
    await refused(erase(target: 'nope', password: 'wrong'), 'not_found');
  });

  test('5. the review account, its sign-in open or closed: refused, before '
      'its address is compared; it still deletes itself', () async {
    await w.review();
    await w.devices.upsert(
      token: 'reviewer',
      userId: kDemoClientId,
      role: 'user',
      platform: 'ios',
    );
    await w.favorites.add(kDemoClientId, 'salon_2');
    for (final open in [true, false]) {
      await refused(
        erase(
          target: kDemoClientId,
          by: w.service(reviewSignInOpen: open),
        ),
        'demo_account_locked',
      );
    }
    expect(await w.auth.userById(kDemoClientId), isNotNull);
    expect(await w.devices.tokensForUser(kDemoClientId), ['reviewer']);
    expect(await w.favorites.listForUser(kDemoClientId), ['salon_2']);
    expect((await w.erasure.eraseUser(kDemoClientId)).ok, isTrue);
    expect(await w.lines(), isEmpty);
  });

  test('6. another address, or none on file: confirmation_mismatch, before '
      'the address is asked to be proven', () async {
    (await w.auth.userById(id))!.emailVerified = false;
    await refused(
      erase(confirmEmail: 'autre@example.test'),
      'confirmation_mismatch',
    );
    (await w.auth.userById(id))!.email = null;
    await refused(erase(), 'confirmation_mismatch');
  });

  test('7. a support request on an address never proven: email_unverified, '
      'before the bookings', () async {
    (await w.auth.userById(id))!.emailVerified = false;
    await w.book(id, inDays(2));
    await refused(erase(), 'email_unverified');
  });

  test('8. upcoming bookings: 20 of them soonest first and how many, before '
      'the disputes', () async {
    for (var i = 25; i >= 1; i--) {
      await w.book(id, inDays(i), id: 'b$i', status: 'pending');
    }
    w.disputes.plantForTest(id: 'd', appointmentId: 'b1');
    final r = await erase(password: 'wrong');
    expect((r.ok, r.error), (false, 'future_bookings'));
    final data = r.data! as Map;
    expect(data.keys, unorderedEquals(['bookings', 'total']));
    expect(data['total'], 25);
    final bookings = (data['bookings'] as List).cast<Map<String, dynamic>>();
    expect(
      [for (final b in bookings) b['id']],
      [for (var i = 1; i <= 20; i++) 'b$i'],
    );
    expect(bookings.first.keys.toSet(), {
      'id',
      'appointmentDate',
      'status',
      'totalPrice',
      'dispute',
      'salon',
    });
    expect((bookings.first['salon'] as Map)['name'], 'Salon 1');
    expect(bookings.first['dispute'], {'id': 'd', 'status': 'open'});
    await untouched();
  });

  test('9. an open dispute, on a booking no page shows: every one of them '
      'oldest first, before the password', () async {
    final old = await w.book(id, inDays(-90), id: 'hidden');
    for (var i = 1; i <= 20; i++) {
      await w.book(id, inDays(-i), id: 'p$i');
    }
    w.disputes
      ..plantForTest(id: 'second', appointmentId: 'p1')
      ..plantForTest(
        id: 'first',
        appointmentId: old,
        createdAt: DateTime.utc(2026),
      );
    final r = await erase(password: 'wrong');
    expect((r.ok, r.error), (false, 'open_dispute'));
    final data = r.data! as Map;
    expect(data.keys, ['disputes']);
    final disputes = (data['disputes'] as List).cast<Map<String, dynamic>>();
    expect([for (final d in disputes) d['id']], ['first', 'second']);
    expect(disputes.first.keys.toSet(), {
      'id',
      'appointmentId',
      'appointmentDate',
      'salon',
    });
    expect(disputes.first['appointmentId'], 'hidden');
    expect((disputes.first['salon'] as Map)['id'], 'salon_1');
    await untouched();
  });

  group('10. the password', () {
    test('wrong: one try spent; five lock the sign-in too, and then the right '
        'one is refused', () async {
      for (var i = 1; i <= 5; i++) {
        await refused(erase(password: 'wrong'), 'wrong_password', tries: i);
      }
      await refused(erase(), 'locked_out', tries: 5);
      final signIn = await w.adminAuth.login(
        'admin@example.test',
        ClientsWorld.password,
      );
      expect(signIn.error, 'locked_out');
    });

    test('the counter cannot be read: refused', () async {
      w.throttle.readFails = true;
      await refused(erase(), 'throttle_unavailable');
    });
  });

  group('11. the erasure', () {
    test('a booking made since the check is answered as check 8', () async {
      final racing = _Racing(
        appointments: w.appointments,
        onRead: () => w.book(id, inDays(1), id: 'raced'),
      );
      final r = await erase(by: w.service(disputes: racing));
      expect((r.ok, r.error), (false, 'future_bookings'));
      final data = r.data! as Map;
      expect(data['total'], 1);
      expect(((data['bookings'] as List).single as Map)['id'], 'raced');
      await untouched();
    });

    group('that booking\'s hour passes before the list is read', () {
      test('nothing blocks any more: the cascade is asked again, and the '
          'person is gone, one line', () async {
        final r = await erase(
          by: w.service(erasure: _RefusingErasure(w.erasure, 1)),
        );
        expect((r.ok, r.error, r.data), (true, null, null));
        expect(await w.auth.userById(id), isNull);
        expect(await w.lines(), hasLength(1));
        expect(w.throttle.cleared, hasLength(1), reason: 'one password check');
      });

      test('refused again: the 409 keeps its two keys', () async {
        final r = await erase(
          by: w.service(erasure: _RefusingErasure(w.erasure, 2)),
        );
        expect((r.ok, r.error), (false, 'future_bookings'));
        expect(r.data, {'bookings': isEmpty, 'total': 0});
        await untouched();
      });
    });

    test('its line cannot be written: it throws, and the identity is still '
        'there to try again', () async {
      w.audit.refuses = true;
      await expectLater(erase(), throwsStateError);
      expect(await w.auth.userById(id), isNotNull);
      w.audit.refuses = false;
      expect((await erase()).ok, isTrue);
      expect(await w.lines(), hasLength(1));
    });
  });

  test('nothing is printed: on success, on a refusal, locked out, or when the '
      'password check throws', () async {
    await w.review();
    final broken = _BrokenAdminAuth();
    when(
      () => broken.verifyPassword(
        adminId: any(named: 'adminId'),
        password: any(named: 'password'),
      ),
    ).thenThrow(StateError('down'));
    final printed = <String>[];
    await runZoned(
      () async {
        await erase(confirmEmail: 'autre@example.test');
        await erase(target: kDemoClientId);
        for (var i = 0; i < 5; i++) {
          await erase(password: 'wrong');
        }
        expect((await erase()).error, 'locked_out');
        await w.throttle.reset('admin@example.test');
        await expectLater(
          erase(by: w.service(adminAuth: broken)),
          throwsStateError,
        );
        await erase();
      },
      zoneSpecification: ZoneSpecification(
        print: (_, _, _, line) => printed.add(line),
      ),
    );
    expect(printed, isEmpty);
    expect(await w.auth.userById(id), isNull);
  });

  test('the person\'s own deletion is not stopped by an open dispute, and '
      'writes no admin line', () async {
    final past = await w.book(id, inDays(-1));
    w.disputes.plantForTest(id: 'd', appointmentId: past);
    expect(await w.erasure.eraseUser(id), (ok: true, error: null));
    expect(await w.lines(), isEmpty);
    expect((await w.disputes.byId('d'))!['status'], 'open');
  });
}
