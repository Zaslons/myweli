import 'dart:async';
import 'dart:convert';

import 'package:dart_frog/dart_frog.dart';
import 'package:mocktail/mocktail.dart';
import 'package:myweli_backend/src/admin/admin_auth_repository.dart';
import 'package:myweli_backend/src/auth/auth_repository.dart';
import 'package:myweli_backend/src/auth/demo_client_seam.dart';
import 'package:test/test.dart';

import 'admin_clients_routes.dart';
import 'admin_clients_world.dart';

class _BrokenAdminAuth extends Mock implements AdminAuthRepository {}

/// `DELETE /admin/users/{id}/erase` over HTTP
/// (docs/design/admin-clients-page-erase.md §3.7): each of its eleven checks
/// alone, their order by pairs of neighbours (§8.3), and the REQUIRED negative
/// tests 2 to 7 and 9 to 13 of §8.4. The cascade reads the real clock, so the
/// dates are around the real now.
void main() {
  const email = 'client@example.test';
  const caseRef = 'MWC-A1B2C3';
  late ClientsWorld w;
  late ClientsRoutes r;
  late String id;
  String? reviewed;

  /// A device and a favourite of [person]'s.
  Future<void> furnish(String person) async {
    await w.devices.upsert(
      token: 'phone-$person',
      userId: person,
      role: 'user',
      platform: 'android',
    );
    await w.favorites.add(person, 'salon_1');
  }

  Future<void> review() async => furnish(reviewed = await w.review());

  DateTime inDays(int n) => DateTime.now().toUtc().add(Duration(days: n));

  setUp(() async {
    w = ClientsWorld();
    r = ClientsRoutes(w);
    await w.admin();
    id = await w.google();
    reviewed = null;
    await furnish(id);
  });

  /// A request nothing is wrong with, [changes] apart.
  Map<String, Object?> sent([Map<String, Object?> changes = const {}]) => {
    'confirmEmail': email,
    'reason': 'support_request',
    'caseRef': caseRef,
    'password': ClientsWorld.password,
    ...changes,
  };
  Map<String, Object?> without(String key) => sent()..remove(key);
  const wrong = {'password': 'wrong'};

  Future<(int, Object?)> erase([Map<String, Object?>? body, String? target]) =>
      answered(r.erase(target ?? id, body ?? sent()));

  Future<List<Map<String, dynamic>>> eraseLines() async => [
    for (final l in await w.lines())
      if (l['action'] == 'user.erase') l,
  ];

  /// The account and what hangs on it are as they were, no line was written,
  /// and [tries] of the admin's five are gone.
  Future<void> untouched({int tries = 0}) async {
    // The review account too, once [review] made it.
    for (final person in {id, ?reviewed}) {
      expect(await w.auth.userById(person), isNotNull, reason: person);
      expect(await w.devices.tokensForUser(person), ['phone-$person']);
      expect(await w.favorites.listForUser(person), ['salon_1']);
    }
    expect(await eraseLines(), isEmpty);
    expect(w.throttle.counted, hasLength(tries));
  }

  /// [answer] is [status] with nothing but [code], and nothing was touched.
  Future<void> refused(
    Future<(int, Object?)> answer,
    int status,
    String code, {
    int tries = 0,
    String? reason,
  }) async {
    expect(
      await answer,
      answers(status, {'error': code}),
      reason: reason ?? code,
    );
    await untouched(tries: tries);
  }

  Future<AuthUser> account() async => (await w.auth.userById(id))!;

  Future<String> openDispute({int days = -1}) async {
    final booking = await w.book(id, inDays(days));
    w.disputes.plantForTest(id: 'd', appointmentId: booking);
    return booking;
  }

  group('REQUIRED 2 (§8.4): each check of §3.7 alone, nothing touched', () {
    test('1. another verb: 405', () async {
      for (final verb in ['GET', 'POST', 'PUT']) {
        await refused(
          answered(r.erase(id, sent(), method: verb)),
          405,
          'method_not_allowed',
        );
      }
    });

    test('2. no body, not an object, or a field that is not text: 400 '
        'invalid_body', () async {
      for (final raw in ['', '{', '[]', 'null', '"oui"']) {
        await refused(
          answered(r.erase(id, null, raw: raw)),
          400,
          'invalid_body',
          reason: raw,
        );
      }
      for (final field in ['confirmEmail', 'reason', 'caseRef', 'password']) {
        await refused(
          erase(sent({field: 5})),
          400,
          'invalid_body',
          reason: field,
        );
      }
    });

    test('3. a field absent, null or malformed: 400 invalid_input', () async {
      for (final field in ['confirmEmail', 'reason', 'caseRef', 'password']) {
        for (final body in [
          without(field),
          sent({field: null}),
          sent({field: ''}),
          sent({field: 'x' * 300}),
        ]) {
          await refused(
            erase(body),
            400,
            'invalid_input',
            reason: '$field: ${body[field]}',
          );
        }
      }
    });

    test('4. nobody: 404', () async {
      await refused(erase(null, 'nope'), 404, 'not_found');
    });

    test('5. the stores\' review account: 403', () async {
      await review();
      await refused(
        erase(sent({'confirmEmail': kDemoClientEmail}), kDemoClientId),
        403,
        'demo_account_locked',
      );
    });

    test('6. not the address on file: 409', () async {
      await refused(
        erase(sent({'confirmEmail': 'autre@example.test'})),
        409,
        'confirmation_mismatch',
      );
    });

    test('7. a support request on an address never proven: 409', () async {
      (await account()).emailVerified = false;
      await refused(erase(), 409, 'email_unverified');
    });

    test('8. an upcoming booking: 409, with the bookings and how '
        'many', () async {
      for (var i = 1; i <= 21; i++) {
        await w.book(id, inDays(i), id: 'b${i.toString().padLeft(2, '0')}');
      }
      final (status, body) = await erase();
      expect(status, 409);
      final data = body! as Map;
      expect(data.keys, unorderedEquals(['error', 'bookings', 'total']));
      expect(data['error'], 'future_bookings');
      expect(data['total'], 21);
      final bookings = data['bookings'] as List;
      expect(bookings, hasLength(20));
      expect((bookings.first as Map)['id'], 'b01');
      expect(((bookings.first as Map)['salon'] as Map)['name'], 'Salon 1');
      await untouched();
    });

    test('9. an open dispute: 409, with the disputes', () async {
      final booking = await openDispute();
      final (status, body) = await erase();
      expect(status, 409);
      final data = body! as Map;
      expect(data.keys, unorderedEquals(['error', 'disputes']));
      expect(data['error'], 'open_dispute');
      final dispute = (data['disputes'] as List).single as Map;
      expect(dispute['id'], 'd');
      expect(dispute['appointmentId'], booking);
      await untouched();
    });

    test('10. the password: wrong is 403; a store that does not answer is '
        '503, with when to come back', () async {
      await refused(erase(sent(wrong)), 403, 'wrong_password', tries: 1);

      w.throttle.countFails = true;
      await refused(erase(sent(wrong)), 503, 'throttle_unavailable', tries: 1);
      w.throttle
        ..countFails = false
        ..readFails = true;
      final res = await r.erase(id, sent());
      expect(res.statusCode, 503);
      expect(res.headers['retry-after'], '5');
      expect(await res.json(), {'error': 'throttle_unavailable'});
      await untouched(tries: 1);
    });

    test('11. nothing in the way: 204 with no body; again, 404 and no second '
        'line', () async {
      expect(await erase(), answers(204));
      expect(await w.auth.userById(id), isNull);
      expect(await w.devices.tokensForUser(id), isEmpty);
      expect(await erase(), answers(404, {'error': 'not_found'}));
      expect(await eraseLines(), hasLength(1));
    });
  });

  group('two faults: the earlier check answers (§8.3)', () {
    test('1 and 2: the verb, then the body', () async {
      await refused(
        answered(r.erase(id, null, raw: '{', method: 'POST')),
        405,
        'method_not_allowed',
      );
    });

    test('2 and 3: a wrong type, then a wrong value', () async {
      await refused(
        erase(sent({'confirmEmail': 'client', 'password': 5})),
        400,
        'invalid_body',
      );
    });

    test('3 and 4: a wrong value, then nobody', () async {
      await refused(
        erase(sent({'reason': 'spam'}), 'nope'),
        400,
        'invalid_input',
      );
    });

    test('4 and 5: nobody, then the review account', () async {
      expect(await w.auth.userById(kDemoClientId), isNull);
      await refused(erase(null, kDemoClientId), 404, 'not_found');
    });

    test('5 and 6: the review account, then its address', () async {
      await review();
      await refused(erase(null, kDemoClientId), 403, 'demo_account_locked');
    });

    test('6 and 7: another address, then one never proven', () async {
      (await account()).emailVerified = false;
      await refused(
        erase(sent({'confirmEmail': 'autre@example.test'})),
        409,
        'confirmation_mismatch',
      );
    });

    test('7 and 8: an address never proven, then a booking', () async {
      (await account()).emailVerified = false;
      await w.book(id, inDays(1));
      await refused(erase(), 409, 'email_unverified');
    });

    test('8 and 9: a booking, then a dispute', () async {
      await openDispute(days: 1);
      final (status, body) = await erase();
      expect((status, (body! as Map)['error']), (409, 'future_bookings'));
      await untouched();
    });

    test('9 and 10: a dispute, then the password; no try is spent', () async {
      await openDispute();
      final (status, body) = await erase(sent(wrong));
      expect((status, (body! as Map)['error']), (409, 'open_dispute'));
      await untouched();
    });

    test('10 and 11: the password, then an erasure that fails', () async {
      w.audit.refuses = true;
      await refused(erase(sent(wrong)), 403, 'wrong_password', tries: 1);
    });
  });

  test('REQUIRED 3 (§8.4): a wrong password is 403, never 401; the fifth locks '
      'the sign-in too, and the right one is then refused', () async {
    for (var i = 1; i <= 5; i++) {
      await refused(erase(sent(wrong)), 403, 'wrong_password', tries: i);
    }
    await refused(erase(), 429, 'locked_out', tries: 5);
    final signIn = await w.adminAuth.login(
      'admin@example.test',
      ClientsWorld.password,
    );
    expect(signIn.error, 'locked_out');
  });

  test('REQUIRED 4 (§8.4): a test account with a case number, a support '
      'request without one: invalid_input', () async {
    await refused(
      erase(sent({'reason': 'test_account'})),
      400,
      'invalid_input',
    );
    await refused(erase(without('caseRef')), 400, 'invalid_input');
    expect(
      await erase(sent({'reason': 'test_account', 'caseRef': null})),
      answers(204),
    );
  });

  test('REQUIRED 5 (§8.4): a resolved dispute does not block, nor an open one '
      'on another client\'s booking', () async {
    final past = await w.book(id, inDays(-3));
    final theirs = await w.book('somebody_else', inDays(-3));
    w.disputes
      ..plantForTest(id: 'done', appointmentId: past, status: 'resolved')
      ..plantForTest(id: 'theirs', appointmentId: theirs);
    expect(await erase(), answers(204));
  });

  test('REQUIRED 6 (§8.4): an open dispute on a booking outside the 20 shown '
      'blocks', () async {
    final hidden = await openDispute(days: -90);
    for (var i = 1; i <= 20; i++) {
      await w.book(id, inDays(-i));
    }
    final (_, page) = await answered(r.page(id));
    final shown =
        (((page! as Map)['bookings'] as Map)['past'] as Map)['items'] as List;
    expect(shown, hasLength(20));
    expect([for (final b in shown) (b as Map)['id']], isNot(contains(hidden)));

    final (status, body) = await erase();
    expect((status, (body! as Map)['error']), (409, 'open_dispute'));
    await untouched();
  });

  test('REQUIRED 7 (§8.4): the line cannot be written: 500, not 204, and the '
      'person is still there', () async {
    w.audit.refuses = true;
    expect(await erase(), answers(500, {'error': 'internal_error'}));
    expect(await w.auth.userById(id), isNotNull);
    w.audit.refuses = false;
    expect(await erase(), answers(204));
    expect(await eraseLines(), hasLength(1));
  });

  test('REQUIRED 9 (§8.4): what the person\'s own app reads of an account has '
      'the keys it had', () async {
    expect((await account()).toJson().keys, [
      'id',
      'phoneNumber',
      'phoneVerified',
      'name',
      'email',
      'emailVerified',
      'authProvider',
      'avatarUrl',
      'status',
      'createdAt',
    ]);
  });

  test('REQUIRED 10 (§8.4): DELETE /me is 204 with an open dispute, asks no '
      'password, and writes no admin line', () async {
    await openDispute();
    expect(await answered(r.deleteMe(id)), answers(204));
    expect(await w.auth.userById(id), isNull);
    expect(await w.lines(), isEmpty);
    expect(w.throttle.counted, isEmpty);
    expect((await w.disputes.byId('d'))!['status'], 'open');
  });

  test('REQUIRED 11 (§8.4): the password, the address and the case number are '
      'in no log line: refused, failed, or done', () async {
    const typed = 'the-WRONG-password';
    final tooLong = 'é' * 40; // 80 bytes: bcrypt would throw, quoting it
    await review();
    final broken = _BrokenAdminAuth();
    when(
      () => broken.verifyPassword(
        adminId: any(named: 'adminId'),
        password: any(named: 'password'),
      ),
    ).thenThrow(ArgumentError.value(typed, email, caseRef));
    final failing = ClientsRoutes(w, users: w.service(adminAuth: broken));

    final printed = <String>[];
    final statuses = <int>[];
    await runZoned(
      () async {
        Future<void> say(Future<Response> answer) async =>
            statuses.add((await answer).statusCode);
        await say(r.erase(id, sent({'caseRef': 5})));
        await say(r.erase(id, sent({'reason': 'spam'})));
        await say(r.erase(id, sent({'password': tooLong})));
        await say(r.erase('nope', sent()));
        await say(
          r.erase(kDemoClientId, sent({'confirmEmail': kDemoClientEmail})),
        );
        await say(r.erase(id, sent({'confirmEmail': 'autre@example.test'})));
        (await account()).emailVerified = false;
        await say(r.erase(id, sent()));
        (await account()).emailVerified = true;
        final booking = await w.book(id, inDays(1));
        await say(r.erase(id, sent()));
        await w.appointments.update(booking, {'status': 'cancelled'});
        w.disputes.plantForTest(id: 'd', appointmentId: booking);
        await say(r.erase(id, sent()));
        await w.disputes.resolve('d', resolution: 'ok', resolvedBy: 'admin_0');
        for (var i = 0; i < 5; i++) {
          await say(r.erase(id, sent({'password': typed})));
        }
        await say(r.erase(id, sent()));
        await w.throttle.reset('admin@example.test');
        w.throttle.readFails = true;
        await say(r.erase(id, sent()));
        w.throttle.readFails = false;
        await say(failing.erase(id, sent({'password': typed})));
        w.audit.refuses = true;
        await say(r.erase(id, sent()));
        w.audit.refuses = false;
        await say(r.erase(id, sent()));
      },
      zoneSpecification: ZoneSpecification(
        print: (_, _, _, line) => printed.add(line),
      ),
    );
    expect(statuses, [
      400,
      400,
      400,
      404,
      403,
      409,
      409,
      409,
      409,
      ...List.filled(5, 403),
      429,
      503,
      500,
      500,
      204,
    ]);
    // The two 500 each write the edge's line: the path and the error's type.
    expect(printed, hasLength(2));
    final log = printed.join('\n').toLowerCase();
    for (final secret in [
      typed,
      tooLong,
      kDemoClientEmail,
      ClientsWorld.password,
      email,
      'autre@',
      caseRef,
      'awa',
    ]) {
      expect(log, isNot(contains(secret.toLowerCase())));
    }
  });

  test('REQUIRED 12 (§8.4): the line has the case number and the reason, '
      'never the address or the name', () async {
    expect(await erase(), answers(204));
    final line = (await eraseLines()).single;
    expect(line['actorAdminId'], 'admin_0');
    expect(line['targetId'], id);
    expect(line['reason'], 'support_request');
    expect(line['metadata'], {'caseRef': caseRef});
    final text = jsonEncode(line).toLowerCase();
    expect(text, isNot(contains('client@')));
    expect(text, isNot(contains('awa')));
  });

  test('REQUIRED 13 (§8.4): the review account is erased by no admin, its '
      'sign-in open or closed, and still deletes itself', () async {
    await review();
    for (final open in [true, false]) {
      final routes = ClientsRoutes(w, users: w.service(reviewSignInOpen: open));
      await refused(
        answered(
          routes.erase(kDemoClientId, sent({'confirmEmail': kDemoClientEmail})),
        ),
        403,
        'demo_account_locked',
      );
    }
    expect(await answered(r.deleteMe(kDemoClientId)), answers(204));
    expect(await w.auth.userById(kDemoClientId), isNull);
  });

  test('the password asked is the token\'s admin\'s, and the line is signed by '
      'them: another\'s is wrong', () async {
    const theirs = 'the-second-admins-own';
    await w.adminAuth.ensureSeedAdmin(
      email: 'second@example.test',
      password: theirs,
    );
    Future<(int, Object?)> bySecond(String password) => answered(
      r.erase(
        id,
        sent({'password': password}),
        bearer: r.token('admin_1', 'admin'),
      ),
    );
    await refused(
      bySecond(ClientsWorld.password),
      403,
      'wrong_password',
      tries: 1,
    );
    expect(w.throttle.counted, ['second@example.test']);
    expect(await bySecond(theirs), answers(204));
    expect((await eraseLines()).single['actorAdminId'], 'admin_1');
  });

  test('two confirmations at once: one 204, one 404, one line', () async {
    final both = await Future.wait([erase(), erase()]);
    expect([for (final (status, _) in both) status]..sort(), [204, 404]);
    expect(await eraseLines(), hasLength(1));
  });
}
