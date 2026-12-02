import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/models/api_response.dart';
import 'package:myweli/models/salon_validation.dart';
import 'package:myweli/providers/admin/admin_auth_provider.dart';
import 'package:myweli/services/admin/admin_service.dart';
import 'package:myweli/services/api/refreshing_http_client.dart';
import 'package:myweli/services/interfaces/session_store.dart';

/// F3 in the admin console (docs/design/backend-session-end.md §3.7, §17): its
/// « Déconnexion » ends the session on the server, and a session that ended
/// without one sends the console back to its login. Before, every action on
/// every page answered « Session expirée ou hors ligne », and the only way out
/// was a sign-out of a session already gone.
final _session = jsonEncode({'token': 'a1', 'refreshToken': 'r1'});

void main() {
  late InMemorySessionStore store;
  late List<http.Request> asked;
  late Future<http.Response> Function(http.Request) server;
  late AdminService service;
  late AdminAuthProvider auth;

  http.Response json(Object body, [int status = 200]) =>
      http.Response(jsonEncode(body), status);

  setUp(() async {
    store = InMemorySessionStore();
    await store.save(_session);
    asked = [];
    server = (_) async => json({});
    service = AdminService(
      client: MockClient((req) {
        asked.add(req);
        return server(req);
      }),
      baseUrl: 'http://x',
      store: store,
    );
    auth = AdminAuthProvider(service: service);
    await auth.restore();
    expect(auth.isAuthenticated, isTrue, reason: 'the scenario');
  });
  tearDown(() => auth.dispose());

  group('« Déconnexion »', () {
    test(
      'the server ends the session while the browser still holds it',
      () async {
        String? storedWhenAsked;
        server = (_) async {
          storedWhenAsked = await store.read();
          return http.Response('', 204);
        };

        await auth.logout();

        final req = asked.single;
        expect('${req.method} ${req.url}', 'POST http://x/admin/auth/logout');
        expect(req.headers['content-type'], contains('application/json'));
        expect(jsonDecode(req.body), {'refreshToken': 'r1'});
        expect(storedWhenAsked, _session);
        expect(await store.read(), isNull);
        expect(auth.isAuthenticated, isFalse);
        expect(auth.sessionExpired, isFalse, reason: 'they asked for it');
      },
    );

    for (final (why, answer) in <(String, Future<http.Response> Function())>[
      ('a 500', () async => http.Response('', 500)),
      ('no answer', () async => throw http.ClientException('offline')),
    ]) {
      test('$why: signed out here all the same', () async {
        server = (_) => answer();
        await auth.logout();
        expect(await store.read(), isNull);
        expect(auth.isAuthenticated, isFalse);
      });
    }

    // `testWidgets` for its clock: nothing is drawn.
    testWidgets('says it is working, five seconds at most; a second press is '
        'the same sign-out', (tester) async {
      server = (_) => Completer<http.Response>().future;
      unawaited(auth.logout());
      expect(auth.isSigningOut, isTrue);
      unawaited(auth.logout());

      await tester.pump(kLogoutTimeout - const Duration(milliseconds: 1));
      expect(auth.isSigningOut, isTrue);
      expect(auth.isAuthenticated, isTrue);
      expect(asked, hasLength(1));
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump();

      expect(auth.isSigningOut, isFalse);
      expect(auth.isAuthenticated, isFalse);
    });
  });

  group('a session that ended without one → the login, and why', () {
    final refused = json({'error': 'refresh_invalid'}, 401);
    final expired = json({'error': 'unauthorized'}, 401);

    Future<void> ends() async {
      await pumpEventQueue();
      expect(auth.isAuthenticated, isFalse);
      expect(auth.sessionExpired, isTrue);
    }

    test('the server refuses to renew it (30 minutes unused, 12 hours, the '
        'admin disabled)', () async {
      server = (req) async =>
          req.url.path == '/admin/auth/refresh' ? refused : expired;

      final res = await service.overview();

      expect(res.error, 'Veuillez vous reconnecter.');
      await ends();
      expect(await store.read(), isNull);
    });

    test('the same from a typed call (the salon queue)', () async {
      server = (req) async =>
          req.url.path == '/admin/auth/refresh' ? refused : expired;

      final res = await service.salonValidationQueue(
        state: SalonValidationState.pending,
      );

      expect(res.error, 'Veuillez vous reconnecter.');
      await ends();
    });

    // Each verb goes its own way to the server.
    for (final (verb, write)
        in <(String, Future<ApiResponse<Object>> Function(AdminService))>[
          ('POST', (s) => s.approveKyc('acc_1')),
          (
            'PUT',
            (s) => s.setClientVersionFloor(
              appId: 'consumer',
              platform: 'ios',
              minimumBuild: 1,
              recommendedBuild: 2,
              updateUrl: null,
            ),
          ),
        ]) {
      test('the same from a write ($verb)', () async {
        server = (req) async =>
            req.url.path == '/admin/auth/refresh' ? refused : expired;

        final res = await write(service);

        expect(asked.first.method, verb, reason: 'the scenario');
        expect(res.error, 'Veuillez vous reconnecter.');
        await ends();
      });
    }

    test(
      'another tab signed out: the next action finds nothing stored',
      () async {
        await store.clear();

        final res = await service.overview();

        expect(asked, isEmpty);
        expect(res.code, 'unauthorized');
        expect(res.error, 'Veuillez vous reconnecter.');
        await ends();
      },
    );

    test('another tab signed out while a request was out', () async {
      server = (_) async {
        await store.clear();
        return expired;
      };
      await service.overview();
      await ends();
    });

    test('another tab signed out: seen on coming back to this one', () async {
      await store.clear();
      await auth.recheck();
      await ends();
      expect(asked, isEmpty);
    });

    test('the sentence stays through a wrong password, and goes with a '
        'sign-in', () async {
      await store.clear();
      await auth.recheck();

      server = (_) async => json({}, 401);
      expect(await auth.login('a@myweli.ci', 'non'), isFalse);
      expect(auth.sessionExpired, isTrue);
      server = (_) async => json({'accessToken': 'a2', 'refreshToken': 'r2'});
      expect(await auth.login('a@myweli.ci', 'oui'), isTrue);
      expect(auth.sessionExpired, isFalse);
      expect(auth.isAuthenticated, isTrue);
    });
  });

  group('what is no ending', () {
    Future<void> stays() async {
      await pumpEventQueue();
      expect(auth.isAuthenticated, isTrue);
      expect(auth.sessionExpired, isFalse);
      expect(await store.read(), _session);
    }

    test('nothing answers: « Pas de connexion »', () async {
      server = (_) async => throw http.ClientException('offline');
      final res = await service.overview();
      expect(res.code, 'network');
      expect(res.error, 'Pas de connexion. Réessayez.');
      await stays();
    });

    // The server adds the months to the date it has: recorded twice, the salon
    // is credited twice.
    test('« Paiement reçu » with no answer never says to try again', () async {
      server = (_) async => throw http.ClientException('offline');
      final res = await service.markSubscriptionPaid(SalonId('s1'), 3);
      expect(res.success, isFalse);
      expect(res.error, kPaymentMaybeRecordedMessage);
      expect(res.error, isNot(contains('Réessayez')));
      expect(res.error, contains('Journal'));
      await stays();
    });

    test('CONTROL: refused, it says what the server said', () async {
      server = (_) async => json({'error': 'not_found'}, 404);
      final res = await service.markSubscriptionPaid(SalonId('s1'), 3);
      expect(res.error, 'Introuvable.');
    });

    test('the server is too busy to renew it', () async {
      server = (req) async =>
          json({}, req.url.path == '/admin/auth/refresh' ? 429 : 401);
      final res = await service.overview();
      expect(res.error, 'Une erreur est survenue.');
      await stays();
    });

    test('a request refused although the session was just renewed', () async {
      server = (req) async => req.url.path == '/admin/auth/refresh'
          ? json({'accessToken': 'a2', 'refreshToken': 'r2'})
          : json({'error': 'unauthorized'}, 401);
      await service.overview();
      await pumpEventQueue();
      expect(auth.isAuthenticated, isTrue);
      expect(auth.sessionExpired, isFalse);
      expect(await store.read(), contains('r2'));
    });

    test('coming back to a tab still signed in', () async {
      await auth.recheck();
      await stays();
    });

    test('a refusal heard while signing out is that same way out', () async {
      final hold = Completer<http.Response>();
      server = (req) => switch (req.url.path) {
        '/admin/auth/logout' => hold.future,
        '/admin/auth/refresh' => Future.value(json({}, 401)),
        _ => Future.value(json({}, 401)),
      };
      final out = auth.logout();
      await service.overview();
      await auth.recheck();
      await pumpEventQueue();
      expect(auth.sessionExpired, isFalse);

      hold.complete(http.Response('', 204));
      await out;
      expect(auth.isAuthenticated, isFalse);
      expect(auth.sessionExpired, isFalse);
    });

    test(
      'a page that loads while nobody is signed in (the first visit)',
      () async {
        final empty = AdminService(
          client: MockClient((_) async => json({})),
          baseUrl: 'http://x',
          store: InMemorySessionStore(),
        );
        final visitor = AdminAuthProvider(service: empty);
        await empty.overview();
        await visitor.restore();
        await empty.overview();
        await pumpEventQueue();
        expect(visitor.isAuthenticated, isFalse);
        expect(visitor.sessionExpired, isFalse);
        visitor.dispose();
      },
    );
  });

  group('what is stored cannot be used', () {
    Future<AdminAuthProvider> opened(SessionStore broken) async {
      final p = AdminAuthProvider(
        service: AdminService(
          client: MockClient((_) async => json({})),
          baseUrl: 'http://x',
          store: broken,
        ),
      );
      addTearDown(p.dispose);
      await p.restore();
      return p;
    }

    test('no token in it: signed out, not offline for ever', () async {
      final empty = InMemorySessionStore();
      await empty.save('{"refreshToken":"r1"}');
      final p = await opened(empty);
      expect(p.isAuthenticated, isFalse);
      expect(p.restoring, isFalse);
    });

    test('it cannot be read: the login, not an endless wait', () async {
      final p = await opened(_Unreadable());
      expect(p.isAuthenticated, isFalse);
      expect(p.restoring, isFalse);
    });
  });
}

class _Unreadable extends InMemorySessionStore {
  @override
  Future<String?> read() async => throw StateError('storage');
}
