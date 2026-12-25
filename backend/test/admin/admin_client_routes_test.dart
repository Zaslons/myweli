import 'dart:convert';
import 'dart:io';

import 'package:dart_frog/dart_frog.dart';
import 'package:myweli_backend/src/auth/demo_client_seam.dart';
import 'package:myweli_backend/src/auth/tokens.dart';
import 'package:myweli_backend/src/responses.dart';
import 'package:test/test.dart';

import '../../routes/admin/_middleware.dart' as admin_mw;
import '../../routes/admin/disputes/index.dart' as disputes_route;
import '../../routes/admin/users/[id]/ban.dart' as ban_route;
import '../../routes/admin/users/[id]/erase.dart' as erase_route;
import '../../routes/admin/users/[id]/index.dart' as page_route;
import '../../routes/admin/users/[id]/unban.dart' as unban_route;
import '../../routes/admin/users/index.dart' as list_route;
import '../../routes/admin/users/lookup.dart' as lookup_route;
import 'admin_clients_routes.dart';
import 'admin_clients_world.dart';

/// The admin's Clients over HTTP, the erase apart
/// (`admin_client_erase_routes_test.dart`): every verb, body and status of
/// docs/design/admin-clients-page-erase.md §3.2–§3.6 and §3.9, and the
/// REQUIRED negative tests 1 and 8 of §8.4.
void main() {
  late ClientsWorld w;
  late ClientsRoutes r;

  setUp(() {
    w = ClientsWorld();
    r = ClientsRoutes(w);
  });

  final notAllowed = answers(405, {'error': 'method_not_allowed'});
  final invalidBody = answers(400, {'error': 'invalid_body'});
  final invalidInput = answers(400, {'error': 'invalid_input'});
  final notFound = answers(404, {'error': 'not_found'});

  DateTime inDays(int n) => DateTime.now().toUtc().add(Duration(days: n));

  Map<String, dynamic> object(Object? body) => body! as Map<String, dynamic>;

  group('GET /admin/users', () {
    test('405 for another verb', () async {
      expect(await answered(r.list(method: 'POST')), notAllowed);
    });

    test('the page asked for, clamped, and its filters', () async {
      final awa = await w.google(email: 'a@example.test', name: 'Awa');
      final koffi = await w.google(email: 'b@example.test', name: 'Koffi');
      await r.ban(koffi);

      final (status, body) = await answered(
        r.list(query: 'page=0&pageSize=500'),
      );
      expect(status, 200);
      expect(object(body)..remove('items'), {
        'page': 1,
        'pageSize': 100,
        'total': 2,
      });
      Future<List<Object?>> ids(String query) async => [
        for (final i
            in object((await answered(r.list(query: query))).$2)['items']
                as List)
          (i as Map)['id'],
      ];
      expect(await ids('status=banned'), [koffi]);
      expect(await ids('q=awa'), [awa]);
      // The console in production still searches by address (§3.2).
      expect(await ids('q=b%40example.test'), [koffi]);
    });

    // docs/design/admin-clients-shared-number-in-list.md §4 (B22.5).
    test('each row carries `phoneAlsoOn`; `phone=shared` keeps the accounts '
        'whose number another holds, with `status` and `q`', () async {
      const x = '+2250700000042';
      final awa = await w.google(email: 'a@example.test', name: 'Awa');
      final koffi = await w.google(email: 'b@example.test', name: 'Koffi');
      final seule = await w.google(email: 'c@example.test', name: 'Seule');
      await w.auth.updateUser(awa, phone: x);
      await w.auth.updateUser(koffi, phone: x);
      await w.auth.updateUser(seule, phone: '+2250700000043');
      await r.ban(koffi);

      /// The counts by id of the rows `?[query]` answers; its total is [n].
      Future<Map<Object?, Object?>> asked(String query, int n) async {
        final (status, body) = await answered(r.list(query: query));
        expect(status, 200, reason: query);
        expect(object(body)['total'], n, reason: query);
        return {
          for (final i in object(body)['items'] as List)
            (i as Map)['id']: i['phoneAlsoOn'],
        };
      }

      expect(await asked('', 3), {awa: 1, koffi: 1, seule: 0});
      expect(await asked('phone=shared', 2), {awa: 1, koffi: 1});
      expect(await asked('phone=', 3), {awa: 1, koffi: 1, seule: 0});
      expect(await asked('phone=shared&status=active', 1), {awa: 1});
      expect(await asked('phone=shared&q=koffi', 1), {koffi: 1});
    });

    test('400 invalid_input for any other `phone`: never read as « no '
        'filter »', () async {
      await w.google();
      for (final wrong in ['all', 'Shared', 'true', 'shared%20', '1']) {
        expect(
          await answered(r.list(query: 'phone=$wrong')),
          invalidInput,
          reason: wrong,
        );
      }
    });

    test('400 invalid_input for a `phone` given more than once: the last '
        'value does not decide', () async {
      await w.google();
      for (final twice in [
        'phone=all&phone=', // the last alone would read « no filter »
        'phone=all&phone=shared', // the last alone would read the filter
        'phone=shared&phone=',
        'phone=shared&phone=shared',
        'phone=&phone=',
      ]) {
        expect(
          await answered(r.list(query: twice)),
          invalidInput,
          reason: twice,
        );
      }
      // Once, with no value or with nothing after it: no filter, as absent.
      for (final once in ['phone', 'phone=', 'status=active&phone=']) {
        expect((await answered(r.list(query: once))).$1, 200, reason: once);
      }
    });
  });

  group('GET /admin/users/{id}', () {
    test('405, 404, 200', () async {
      final id = await w.google();
      expect(await answered(r.page(id, method: 'DELETE')), notAllowed);
      expect(await answered(r.page('nope')), notFound);
      final (status, body) = await answered(r.page(id));
      expect(status, 200);
      expect(object(body)['id'], id);
      expect(object(body)['bookings'], isA<Map<String, dynamic>>());
    });
  });

  group('GET /admin/providers/{id}', () {
    test('405, 404, 200', () async {
      expect(await answered(r.salon('salon_1', method: 'DELETE')), notAllowed);
      expect(await answered(r.salon('nope')), notFound);
      final (status, body) = await answered(r.salon('salon_1'));
      expect(status, 200);
      expect(object(body)['bookings'], isA<Map<String, dynamic>>());
    });
  });

  group('POST /admin/users/lookup', () {
    test('405: never a GET, whose address the host would keep', () async {
      expect(await answered(r.lookup(null, method: 'GET')), notAllowed);
    });

    test('invalid_body: no body, not JSON, not an object, no address, or one '
        'that is not text', () async {
      for (final raw in ['', '{', '[]', 'null', '"a@b.test"', '{}']) {
        expect(
          await answered(r.lookup(null, raw: raw)),
          invalidBody,
          reason: raw,
        );
      }
      for (final email in [null, 5, true, <Object>[]]) {
        expect(
          await answered(r.lookup({'email': email})),
          invalidBody,
          reason: '$email',
        );
      }
    });

    test('invalid_input for what is no address; 404 for nobody\'s', () async {
      await w.google();
      expect(await answered(r.lookup({'email': 'client'})), invalidInput);
      expect(await answered(r.lookup({'email': 'client@example'})), notFound);
    });

    test('200: the account, whatever the case', () async {
      final id = await w.google();
      final (status, body) = await answered(
        r.lookup({'email': ' CLIENT@example.test ', 'page': 3}),
      );
      expect(status, 200);
      expect(object(body)['id'], id);
    });
  });

  group('POST /admin/users/{id}/ban', () {
    Future<String> statusOf(String id) async =>
        (await w.auth.userById(id))!.status;

    test('405 and 404', () async {
      final id = await w.google();
      expect(await answered(r.ban(id, method: 'DELETE')), notAllowed);
      expect(await answered(r.ban('nope')), notFound);
      expect(await statusOf(id), 'active');
    });

    test('a body that cannot be read bans nobody', () async {
      final id = await w.google();
      for (final raw in [
        '{',
        '[]',
        'null',
        '"abus"',
        'abus',
        '{"reason": 5}',
        '{"reason": ["abus"]}',
      ]) {
        expect(await answered(r.ban(id, raw: raw)), invalidBody, reason: raw);
      }
      expect(await statusOf(id), 'active');
      expect(await w.lines(), isEmpty);
    });

    test('no body, an empty one, or no reason: banned without one', () async {
      for (final (i, raw) in [
        null,
        '',
        ' \n',
        '{}',
        '{"reason": null}',
      ].indexed) {
        final id = await w.google(email: 'c$i@example.test');
        final (status, body) = await answered(r.ban(id, raw: raw));
        expect(status, 200, reason: '$raw');
        expect(object(body)['status'], 'banned');
        expect((object(body)['lastSuspension'] as Map)['reason'], isNull);
      }
      expect(await w.lines(), hasLength(5));
    });

    test('its reason is kept, and signed by the admin of the token; over 500 '
        'code points: note_too_long', () async {
      final id = await w.google();
      expect(
        await answered(r.ban(id, body: {'reason': 'x' * 501})),
        answers(400, {'error': 'note_too_long'}),
      );
      expect(
        await answered(
          r.ban(id, body: {'reason': 'a${String.fromCharCode(0)}'}),
        ),
        invalidInput,
      );
      expect(await statusOf(id), 'active');
      final (_, body) = await answered(r.ban(id, body: {'reason': 'abus'}));
      expect((object(body)['lastSuspension'] as Map)['reason'], 'abus');
      final line = (await w.lines()).single;
      expect(line['actorAdminId'], 'admin_0');
      expect(line['reason'], 'abus');
    });

    test(
      'the stores\' review account while its sign-in is open: 403',
      () async {
        final id = await w.review();
        final open = ClientsRoutes(w, users: w.service(reviewSignInOpen: true));
        expect(
          await answered(open.ban(id)),
          answers(403, {'error': 'demo_account_locked'}),
        );
        expect(await statusOf(id), 'active');
        expect((await answered(r.ban(id))).$1, 200);
      },
    );
  });

  group('POST /admin/users/{id}/unban', () {
    test('405, 404, 200; its body is not read', () async {
      final id = await w.google();
      await r.ban(id);
      expect(await answered(r.unban(id, method: 'GET')), notAllowed);
      expect(await answered(r.unban('nope')), notFound);
      final (status, body) = await answered(r.unban(id, raw: '{'));
      expect(status, 200);
      expect(object(body)['status'], 'active');
      expect((object(body)['lastSuspension'] as Map)['liftedAt'], isNotNull);
      expect((await w.lines()).first['actorAdminId'], 'admin_0');
    });
  });

  group('POST /admin/disputes', () {
    test('a second open one: 409 with the first\'s id; the older answers as '
        'they were', () async {
      final booking = await w.book('u', inDays(-1));
      Object sent(Object? reason) => {
        'appointmentId': booking,
        'reason': reason,
      };
      final (status, body) = await answered(r.openDispute(sent('retard')));
      expect(status, 200);
      final first = object(body)['id'];
      expect(
        await answered(r.openDispute(sent('autre motif'))),
        answers(409, {'error': 'dispute_already_open', 'disputeId': first}),
      );
      expect(await w.lines(), hasLength(1));

      expect(await answered(r.openDispute(sent(' '))), invalidInput);
      expect(await answered(r.openDispute(sent(5))), invalidInput);
      expect(
        await answered(
          r.openDispute({'appointmentId': 'nope', 'reason': 'retard'}),
        ),
        notFound,
      );
      expect(await answered(r.openDispute([])), invalidBody);
      expect(
        await answered(r.openDispute(sent('x'), method: 'PUT')),
        notAllowed,
      );
    });
  });

  test('REQUIRED 1 (§8.4): no token, an expired admin\'s, a client\'s and a '
      'Pro\'s are refused on the seven routes, the list with its filter too; '
      'nothing is read or written, and the answer is not stored', () async {
    final id = await w.google();
    await w.admin();
    final booking = await w.book(id, inDays(-1));
    final calls = <String>[];
    final watched = ClientsRoutes(w, users: w.service(calls: calls));
    final expired = TokenService(
      secret: 'test-secret',
      accessTtl: const Duration(seconds: -1),
    ).issueAccessToken(subject: 'admin_0', role: 'admin').token;

    final routes = <(String, String, Handler, Object?)>[
      ('GET', '/admin/users', list_route.onRequest, null),
      ('GET', '/admin/users?phone=shared', list_route.onRequest, null),
      ('GET', '/admin/users/$id', (c) => page_route.onRequest(c, id), null),
      (
        'POST',
        '/admin/users/lookup',
        lookup_route.onRequest,
        {'email': 'client@example.test'},
      ),
      ('POST', '/admin/users/$id/ban', (c) => ban_route.onRequest(c, id), null),
      (
        'POST',
        '/admin/users/$id/unban',
        (c) => unban_route.onRequest(c, id),
        null,
      ),
      (
        'DELETE',
        '/admin/users/$id/erase',
        (c) => erase_route.onRequest(c, id),
        {
          'confirmEmail': 'client@example.test',
          'reason': 'test_account',
          'password': ClientsWorld.password,
        },
      ),
      (
        'POST',
        '/admin/disputes',
        disputes_route.onRequest,
        {'appointmentId': booking, 'reason': 'retard'},
      ),
    ];
    final callers = {
      'no token': (null, 401, 'unauthorized'),
      'an expired admin token': (expired, 401, 'unauthorized'),
      'a client': (watched.token(id, 'user'), 403, 'forbidden'),
      'a Pro': (watched.token('pro_1', 'provider'), 403, 'forbidden'),
    };
    for (final (method, path, route, body) in routes) {
      for (final MapEntry(key: who, value: (bearer, status, code))
          in callers.entries) {
        final res = await watched.send(
          method,
          path,
          admin_mw.middleware(route),
          body: body,
          bearer: bearer,
        );
        final what = '$method $path, $who';
        expect(res.statusCode, status, reason: what);
        expect(await res.json(), {'error': code}, reason: what);
        expect(res.headers['Cache-Control'], 'private, no-store', reason: what);
      }
    }
    // The gate answers before the route: a wrong `phone` is not a 400 to
    // someone who may not ask at all (the list's 400 is an admin's).
    for (final MapEntry(key: who, value: (bearer, status, code))
        in callers.entries) {
      final res = await watched.send(
        'GET',
        '/admin/users?phone=all',
        admin_mw.middleware(list_route.onRequest),
        bearer: bearer,
      );
      expect(res.statusCode, status, reason: 'phone=all, $who');
      expect(await res.json(), {'error': code}, reason: 'phone=all, $who');
    }
    expect(calls, isEmpty);
    expect(await w.lines(), isEmpty);
    expect((await w.disputes.list()).total, 0);
    expect((await w.auth.userById(id))!.status, 'active');
    expect(w.throttle.counted, isEmpty);

    // The same requests, an admin's: each is let through.
    for (final (method, path, route, body) in routes) {
      final res = await watched.send(
        method,
        path,
        admin_mw.middleware(route),
        body: body,
        bearer: watched.admin,
      );
      expect(res.statusCode, lessThan(300), reason: '$method $path');
      expect(res.headers['Cache-Control'], 'private, no-store');
    }
  });

  test(
    'REQUIRED 8 (§8.4): no answer holds a booking\'s notes, phone, '
    'capture or deposit, a photo, nor a Google or Apple identifier',
    () async {
      await w.admin();
      final id = await w.google();
      final upcoming = await w.book(id, inDays(2));
      final past = await w.book(id, inDays(-2));
      final typed = await w.book('manual', inDays(1), clientName: 'Koffi');

      final stored = jsonEncode(await w.appointments.byId(upcoming));
      for (final secret in ['NOTE-SECRET', 'KEY-SECRET', 'PLACE-SECRET']) {
        expect(stored, contains(secret), reason: 'control: it is stored');
      }

      final erase = {
        'confirmEmail': 'client@example.test',
        'reason': 'test_account',
        'password': ClientsWorld.password,
      };
      final answers = <String, Response>{
        'dispute': await r.openDispute({
          'appointmentId': past,
          'reason': 'retard',
        }),
        'second dispute': await r.openDispute({
          'appointmentId': past,
          'reason': 'retard',
        }),
        'list': await r.list(),
        'page': await r.page(id),
        'lookup': await r.lookup({'email': 'client@example.test'}),
        'ban': await r.ban(id),
        'unban': await r.unban(id),
        'erase, future_bookings': await r.erase(id, erase),
      };
      for (final b in [upcoming, typed]) {
        await w.appointments.update(b, {'status': 'cancelled'});
      }
      answers['erase, open_dispute'] = await r.erase(id, erase);
      answers['salon'] = await r.salon('salon_1');

      final sent = {
        for (final MapEntry(:key, :value) in answers.entries)
          key: (value.statusCode, await value.body()),
      };
      expect(
        {for (final MapEntry(:key, :value) in sent.entries) key: value.$1},
        {
          'dispute': 200,
          'second dispute': 409,
          'list': 200,
          'page': 200,
          'lookup': 200,
          'ban': 200,
          'unban': 200,
          'erase, future_bookings': 409,
          'erase, open_dispute': 409,
          'salon': 200,
        },
      );
      for (final MapEntry(:key, :value) in sent.entries) {
        // The salon's own document has its own phone and deposit number, as
        // before: only its bookings are looked at.
        final text = key == 'salon'
            ? jsonEncode({
                for (final k in ['bookings', 'recentAppointments'])
                  k: object(jsonDecode(value.$2))[k]!,
              })
            : value.$2;
        for (final secret in ClientsWorld.secrets) {
          expect(text, isNot(contains(secret)), reason: '$key holds $secret');
        }
      }
      expect(sent['salon']!.$2, contains('Awa Test'), reason: 'it does name');
    },
  );

  group('adminClientResponse', () {
    test('a code with no status throws, never a 400', () {
      for (final code in ['not_a_code', null]) {
        expect(
          () => adminClientResponse((ok: false, error: code, data: null)),
          throwsStateError,
        );
      }
    });

    test('nothing to say is 204, with no body', () async {
      final res = adminClientResponse((ok: true, error: null, data: null));
      expect(res.statusCode, HttpStatus.noContent);
      expect(await res.body(), isEmpty);
    });
  });

  test('the review account is marked on the list and by the lookup', () async {
    await w.review();
    final (_, list) = await answered(r.list());
    expect(
      ((object(list)['items'] as List).single as Map)['reviewAccount'],
      isTrue,
    );
    final (_, found) = await answered(r.lookup({'email': kDemoClientEmail}));
    expect(object(found)['reviewAccount'], isTrue);
  });
}
