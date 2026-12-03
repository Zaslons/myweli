import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:myweli/models/provider_session.dart';
import 'package:myweli/services/api/api_auth_service.dart';
import 'package:myweli/services/api/api_pro_service.dart';
import 'package:myweli/services/api/idempotent_write.dart';
import 'package:myweli/services/api/refreshing_http_client.dart';
import 'package:myweli/services/interfaces/session_store.dart';
import 'package:myweli/services/mock/mock_data.dart';

/// F3 in the apps (docs/design/backend-session-end.md §3.7, §16):
/// « Déconnexion » ends the session on the server, then here; and an answer
/// that comes back after it neither brings the session back nor touches the
/// next person's.

final _clientSession = jsonEncode({
  'token': 'access-1',
  'refreshToken': 'refresh-1',
  'user': {'id': 'u1', 'createdAt': DateTime(2026).toIso8601String()},
});

final _proSession = jsonEncode(
  ProviderSession(
    token: 'access-1',
    refreshToken: 'refresh-1',
    provider: MockData.providerUsers.first,
  ).toJson(),
);

Future<InMemorySessionStore> _storeOf(String session) async {
  final store = InMemorySessionStore();
  await store.save(session);
  return store;
}

/// The phone's secure storage, as slow as it really is: an operation runs when
/// its turn comes, in the order asked. [readFails]: a Keystore that will not
/// decrypt (a restored phone).
class _SlowStore implements SessionStore {
  _SlowStore(this._value);

  String? _value;
  bool readFails = false;

  /// Called as a read is ASKED, before it is answered.
  void Function()? onRead;
  Future<void> _turn = Future.value();

  Future<T> _inTurn<T>(T Function() op) {
    final done = _turn.then((_) async {
      await Future<void>.delayed(Duration.zero);
      return op();
    });
    _turn = done.then((_) {}, onError: (_) {});
    return done;
  }

  @override
  Future<String?> read() {
    final answer = _inTurn(() {
      if (readFails) throw StateError('keystore');
      return _value;
    });
    onRead?.call();
    return answer;
  }

  @override
  Future<void> save(String value) => _inTurn(() => _value = value);

  @override
  Future<void> clear() => _inTurn(() => _value = null);

  @override
  Object get identity => this;
}

void main() {
  /// The two apps' sign-outs, through the service the screens use.
  for (final (app, route, session, build) in [
    (
      'MyWeli',
      '/auth/logout',
      _clientSession,
      (http.Client c, SessionStore s) {
        final auth = ApiAuthService(
          client: c,
          baseUrl: 'http://x',
          sessionStore: s,
        );
        return (auth.logout, auth.getCurrentUser);
      },
    ),
    (
      'MyWeli Pro',
      '/auth/provider/logout',
      _proSession,
      (http.Client c, SessionStore s) {
        final auth = ApiAuthService(
          client: c,
          baseUrl: 'http://x',
          providerSessionStore: s,
        );
        return (auth.logoutProvider, auth.getCurrentProvider);
      },
    ),
  ]) {
    group('« Déconnexion », $app', () {
      test(
        'the server ends the session while the phone still holds it',
        () async {
          final store = await _storeOf(session);
          final asked = <http.Request>[];
          String? storedWhenAsked;
          final (signOut, signedIn) = build(
            MockClient((req) async {
              asked.add(req);
              storedWhenAsked = await store.read();
              return http.Response('', 204);
            }),
            store,
          );
          expect(await signedIn(), isNotNull, reason: 'the scenario');

          await signOut();

          expect(asked, hasLength(1));
          expect(
            '${asked.single.method} ${asked.single.url}',
            'POST http://x$route',
          );
          expect(
            asked.single.headers['content-type'],
            contains('application/json'),
          );
          expect(jsonDecode(asked.single.body), {'refreshToken': 'refresh-1'});
          expect(storedWhenAsked, session, reason: 'before it is cleared');
          expect(await store.read(), isNull);
          expect(await signedIn(), isNull);
        },
      );

      for (final (why, answer) in <(String, Future<http.Response> Function())>[
        ('a 429', () async => http.Response('', 429)),
        ('a 500', () async => http.Response('', 500)),
        (
          'a 404 (an API older than the route)',
          () async => http.Response('', 404),
        ),
        ('no answer', () async => throw http.ClientException('offline')),
      ]) {
        test('$why: signed out here all the same', () async {
          final store = await _storeOf(session);
          var asked = 0;
          final (signOut, signedIn) = build(
            MockClient((_) {
              asked++;
              return answer();
            }),
            store,
          );

          await signOut();

          expect(asked, 1);
          expect(await store.read(), isNull);
          expect(await signedIn(), isNull);
        });
      }

      // `testWidgets` for its clock: nothing is drawn.
      testWidgets(
        'a server that never answers holds it five seconds, no more',
        (tester) async {
          final store = await _storeOf(session);
          final (signOut, signedIn) = build(
            MockClient((_) => Completer<http.Response>().future),
            store,
          );
          var out = false;
          unawaited(signOut().then((_) => out = true));

          await tester.pump(kLogoutTimeout - const Duration(milliseconds: 1));
          expect(out, isFalse);
          expect(await signedIn(), isNotNull, reason: 'not signed out yet');
          await tester.pump(const Duration(milliseconds: 1));
          await tester.pump();

          expect(kLogoutTimeout, const Duration(seconds: 5));
          expect(out, isTrue);
          expect(await store.read(), isNull);
          expect(await signedIn(), isNull);
        },
      );

      // Recorded, not `fail`ed: a sign-out swallows whatever its call throws.
      for (final (what, stored) in <(String, String?)>[
        ('nobody signed in', null),
        ('a session with no refresh token', '{"token":"t"}'),
        ('an empty one', '{"token":"t","refreshToken":""}'),
      ]) {
        test('$what: nothing is asked', () async {
          final store = InMemorySessionStore();
          if (stored != null) await store.save(stored);
          final asked = <http.Request>[];
          final (signOut, _) = build(
            MockClient((req) async {
              asked.add(req);
              return http.Response('', 204);
            }),
            store,
          );

          await signOut();

          expect(asked, isEmpty);
          expect(await store.read(), isNull);
        });
      }

      test('a storage that cannot be read is still cleared', () async {
        final store = _SlowStore(session)..readFails = true;
        final asked = <http.Request>[];
        final (signOut, _) = build(
          MockClient((req) async {
            asked.add(req);
            return http.Response('', 204);
          }),
          store,
        );

        await signOut();

        store.readFails = false;
        expect(await store.read(), isNull);
        expect(asked, isEmpty);
      });

      test('is announced to nobody: it is no expired session', () async {
        final store = await _storeOf(session);
        final (signOut, _) = build(
          MockClient((_) async => http.Response('', 204)),
          store,
        );
        final ended = <Object>[];
        final sub = RefreshingHttpClient.sessionsEnded.listen(ended.add);

        await signOut();
        await pumpEventQueue();
        await sub.cancel();

        expect(ended, isEmpty);
      });
    });
  }

  group('an account deletion ends its sessions itself', () {
    MockClient server(List<String> asked, int status) => MockClient((
      req,
    ) async {
      asked.add('${req.method} ${req.url.path}');
      return http.Response(status == 204 ? '' : '{"error":"refused"}', status);
    });

    test('MyWeli: no logout is asked, and the phone forgets', () async {
      final store = await _storeOf(_clientSession);
      final asked = <String>[];
      final auth = ApiAuthService(
        client: server(asked, 204),
        baseUrl: 'http://x',
        sessionStore: store,
      );
      expect((await auth.getCurrentUser())?.id, 'u1', reason: 'remembered');

      expect((await auth.deleteAccount()).success, isTrue);

      expect(asked, ['DELETE /me']);
      expect(await store.read(), isNull);
      expect(await auth.getCurrentUser(), isNull);
    });

    test('MyWeli Pro: nor by the sign-out that follows', () async {
      final store = await _storeOf(_proSession);
      final asked = <String>[];
      final client = server(asked, 204);
      final auth = ApiAuthService(
        client: client,
        baseUrl: 'http://x',
        providerSessionStore: store,
      );
      final pro = ApiProService(
        client: client,
        baseUrl: 'http://x',
        providerSessionStore: store,
      );

      expect((await pro.deleteProviderAccount()).success, isTrue);
      await auth.logoutProvider();

      expect(asked, ['DELETE /me/provider']);
      expect(await store.read(), isNull);
      expect(await auth.getCurrentProvider(), isNull);
    });

    test('refused, the session stays', () async {
      final clientStore = await _storeOf(_clientSession);
      final proStore = await _storeOf(_proSession);

      await ApiAuthService(
        client: server([], 409),
        baseUrl: 'http://x',
        sessionStore: clientStore,
      ).deleteAccount();
      await ApiProService(
        client: server([], 409),
        baseUrl: 'http://x',
        providerSessionStore: proStore,
      ).deleteProviderAccount();

      expect(await clientStore.read(), _clientSession);
      expect(await proStore.read(), _proSession);
    });
  });

  group('an answer that comes back after the sign-out', () {
    const nextPerson = '{"token":"access-B","refreshToken":"refresh-B"}';
    late Completer<http.Response> refresh;
    late List<String> asked;
    late List<Object> ended;
    late StreamSubscription<Object> sub;

    setUp(() {
      refresh = Completer();
      asked = [];
      ended = [];
      sub = RefreshingHttpClient.sessionsEnded.listen(ended.add);
    });
    tearDown(() => sub.cancel());

    MockClient server() => MockClient((req) {
      asked.add('${req.url.path} ${req.headers['Authorization'] ?? ''}'.trim());
      return switch (req.url.path) {
        '/auth/refresh' => refresh.future,
        '/auth/logout' => Future.value(http.Response('', 204)),
        _ => Future.value(http.Response('', 401)),
      };
    });

    Future<http.Response?> read(RefreshingHttpClient client, http.Client c) =>
        client.send(
          (t) => c.get(
            Uri.parse('http://x/me'),
            headers: {'Authorization': 'Bearer $t'},
          ),
        );

    final renewed = http.Response(
      jsonEncode({'accessToken': 'access-2', 'refreshToken': 'refresh-2'}),
      200,
    );
    final refused = http.Response('{"error":"refresh_invalid"}', 401);

    for (final (what, answer) in [('renewed', renewed), ('refused', refused)]) {
      test('a session $what brings nothing back, and says nothing', () async {
        final store = await _storeOf(_clientSession);
        final c = server();
        final client = RefreshingHttpClient(
          client: c,
          baseUrl: 'http://x',
          store: store,
        );
        final late = read(client, c);
        await pumpEventQueue();
        expect(asked, ['/me Bearer access-1', '/auth/refresh'], reason: 'out');

        await client.signOut('/auth/logout');
        refresh.complete(answer);

        expect((await late)!.statusCode, 401);
        await pumpEventQueue();
        expect(await store.read(), isNull);
        expect(ended, isEmpty);
        expect(asked.where((a) => a.contains('access-2')), isEmpty);
      });

      test('a session $what leaves the next person’s alone', () async {
        final store = await _storeOf(_clientSession);
        final c = server();
        final client = RefreshingHttpClient(
          client: c,
          baseUrl: 'http://x',
          store: store,
        );
        final late = read(client, c);
        await pumpEventQueue();

        await client.signOut('/auth/logout');
        await store.save(nextPerson);
        refresh.complete(answer);
        await late;
        await pumpEventQueue();

        expect(await store.read(), nextPerson);
        expect(ended, isEmpty);
      });
    }

    // No ending to count: another tab of the admin console renewed the same
    // session first (they share their storage, not their memory). Neither
    // rotated over, nor « sign in again »: asked again, it uses that pair.
    test('a session renewed elsewhere meanwhile is left as it is', () async {
      final store = await _storeOf(_clientSession);
      final c = server();
      final client = RefreshingHttpClient(
        client: c,
        baseUrl: 'http://x',
        store: store,
      );
      final late = read(client, c);
      await pumpEventQueue();

      await store.save(nextPerson);
      refresh.complete(renewed);

      expect((await late)!.statusCode, 500);
      expect(await store.read(), nextPerson);
    });

    // The store is asked, and the sign-out comes before it answers: what it
    // says is already past. Only the count of sign-outs sees that one.
    test('even between its last look at the storage and its save', () async {
      final store = _SlowStore(_clientSession);
      final c = server();
      final client = RefreshingHttpClient(
        client: c,
        baseUrl: 'http://x',
        store: store,
      );
      final late = read(client, c);
      await pumpEventQueue();
      expect(asked.last, '/auth/refresh', reason: 'the scenario: out');

      Future<void>? left;
      store.onRead = () => left ??= client.forget();
      refresh.complete(renewed);
      await late;
      store.onRead = null;
      await left;
      await pumpEventQueue();

      expect(await store.read(), isNull);
    });

    // A session the SERVER ended counts like one that was left.
    test('nor after a refusal: two requests out, one refused, and the next '
        'person signs in', () async {
      final store = await _storeOf(_clientSession);
      final second = Completer<http.Response>();
      final seen = <String?>[];
      final c = MockClient((req) {
        if (req.url.path == '/auth/refresh') return Future.value(refused);
        seen.add(req.headers['Authorization']);
        return seen.length == 1
            ? Future.value(http.Response('', 401))
            : second.future;
      });
      final client = RefreshingHttpClient(
        client: c,
        baseUrl: 'http://x',
        store: store,
      );
      final first = read(client, c);
      final late = read(client, c);
      await first;
      expect(await store.read(), isNull, reason: 'the scenario: refused');

      await store.save(nextPerson);
      second.complete(http.Response('', 401));

      expect((await late)!.statusCode, 401);
      expect(seen, ['Bearer access-1', 'Bearer access-1']);
      expect(await store.read(), nextPerson);
    });

    test('a booking whose answer was lost is not asked again as the next '
        'person', () async {
      final store = await _storeOf(_clientSession);
      final lost = Completer<http.Response>();
      final seen = <String?>[];
      final c = MockClient((req) {
        if (req.url.path == '/auth/logout') {
          return Future.value(http.Response('', 204));
        }
        seen.add(req.headers['Authorization']);
        return lost.future;
      });
      final client = RefreshingHttpClient(
        client: c,
        baseUrl: 'http://x',
        store: store,
      );
      final booking = sendIdempotent(
        client,
        (t, key) => c.post(
          Uri.parse('http://x/appointments'),
          headers: {...key, 'Authorization': 'Bearer $t'},
        ),
        key: 'k1',
      );
      await pumpEventQueue();

      await client.signOut('/auth/logout');
      await store.save(nextPerson);
      lost.completeError(http.ClientException('lost'));

      expect(await booking, isNull);
      expect(seen, ['Bearer access-1']);
    });

    // MyWeli Pro, the phone a salon shares (docs/design/pro-account-scope.md
    // §13.1): « Supprimer mon compte », then « Déconnexion » while the server
    // still works on it. The 204 forgot whichever session was stored by then.
    test('an account deleted late does not take the next person’s session '
        'with it', () async {
      final store = await _storeOf(_proSession);
      final answer = Completer<http.Response>();
      final client = MockClient(
        (req) => req.method == 'DELETE'
            ? answer.future
            : Future.value(http.Response('', 204)),
      );
      final pro = ApiProService(
        client: client,
        baseUrl: 'http://x',
        providerSessionStore: store,
      );
      final auth = ApiAuthService(
        client: client,
        baseUrl: 'http://x',
        providerSessionStore: store,
      );
      final deletion = pro.deleteProviderAccount();
      await pumpEventQueue();

      await auth.logoutProvider();
      await store.save(nextPerson);
      answer.complete(http.Response('', 204));

      expect((await deletion).success, isTrue, reason: 'it WAS deleted');
      expect(await store.read(), nextPerson);
    });

    // MyWeli (docs/design/consumer-account-scope.md §12.1): the same, and what
    // this service remembers of the next person stays too.
    test('MyWeli: an account deleted late takes neither the next person’s '
        'session nor what is remembered of them', () async {
      final store = await _storeOf(_clientSession);
      final answer = Completer<http.Response>();
      final auth = ApiAuthService(
        client: MockClient(
          (req) => switch ((req.method, req.url.path)) {
            ('DELETE', _) => answer.future,
            (_, '/auth/email/otp/verify') => Future.value(
              http.Response(
                jsonEncode({
                  'tokens': {
                    'accessToken': 'access-B',
                    'refreshToken': 'refresh-B',
                  },
                  'user': {
                    'id': 'u2',
                    'createdAt': DateTime(2026).toIso8601String(),
                  },
                }),
                200,
              ),
            ),
            _ => Future.value(http.Response('', 204)),
          },
        ),
        baseUrl: 'http://x',
        sessionStore: store,
      );
      expect((await auth.getCurrentUser())?.id, 'u1', reason: 'the scenario');
      final deletion = auth.deleteAccount();
      await pumpEventQueue();

      await auth.logout();
      final next = (await auth.verifyEmailOtp('b@myweli.test', '123456')).data;
      final stored = await store.read();
      expect(stored, contains('refresh-B'), reason: 'the scenario');
      answer.complete(http.Response('', 204));

      expect((await deletion).success, isTrue, reason: 'it WAS deleted');
      expect(await store.read(), stored);
      expect(await auth.getCurrentUser(), same(next));
    });

    test('a profile edit is not written over the next person', () async {
      final store = await _storeOf(_clientSession);
      final answer = Completer<http.Response>();
      final auth = ApiAuthService(
        client: MockClient(
          (req) => req.method == 'PATCH'
              ? answer.future
              : Future.value(http.Response('', 204)),
        ),
        baseUrl: 'http://x',
        sessionStore: store,
      );
      final edit = auth.updateUser(name: 'Awa');
      await pumpEventQueue();

      await auth.logout();
      final next = jsonEncode({
        'token': 'access-B',
        'refreshToken': 'refresh-B',
        'user': {'id': 'uB', 'createdAt': DateTime(2026).toIso8601String()},
      });
      await store.save(next);
      answer.complete(
        http.Response(
          jsonEncode({
            'id': 'u1',
            'name': 'Awa',
            'createdAt': DateTime(2026).toIso8601String(),
          }),
          200,
        ),
      );
      await edit;

      expect(await store.read(), next);
      expect((await auth.getCurrentUser())!.id, 'uB');
    });

    test('the next person’s own renewal does not wait for it', () async {
      final store = await _storeOf(_clientSession);
      final renewals = <String>[];
      final c = MockClient((req) async {
        if (req.url.path == '/auth/refresh') {
          final token = (jsonDecode(req.body) as Map)['refreshToken'] as String;
          renewals.add(token);
          if (token == 'refresh-1') return refresh.future; // never answers
          return http.Response(
            jsonEncode({'accessToken': 'new-B', 'refreshToken': 'r-B2'}),
            200,
          );
        }
        final ok = req.headers['Authorization'] == 'Bearer new-B';
        return http.Response('', ok ? 200 : 401);
      });
      final client = RefreshingHttpClient(
        client: c,
        baseUrl: 'http://x',
        store: store,
      );
      unawaited(read(client, c));
      await pumpEventQueue();
      await client.forget();
      await store.save(nextPerson);

      final theirs = read(client, c);
      await pumpEventQueue();

      expect(renewals, ['refresh-1', 'refresh-B']);
      expect((await theirs)!.statusCode, 200);
    });

    // The 401 is the previous person's; the token stored by then is not.
    test(
      'a request of theirs is never sent again as the next person',
      () async {
        final store = await _storeOf(_clientSession);
        final held = Completer<http.Response>();
        final seen = <String?>[];
        final c = MockClient((req) {
          if (req.url.path == '/auth/logout') {
            return Future.value(http.Response('', 204));
          }
          seen.add(req.headers['Authorization']);
          return held.future;
        });
        final client = RefreshingHttpClient(
          client: c,
          baseUrl: 'http://x',
          store: store,
        );
        final late = read(client, c);
        await pumpEventQueue();

        await client.signOut('/auth/logout');
        await store.save(nextPerson);
        held.complete(http.Response('', 401));

        expect((await late)!.statusCode, 401);
        expect(seen, ['Bearer access-1']);
      },
    );
  });

  // Each of these reads the stored session, changes it and writes it back. A
  // sign-out issued between the two was undone by the write: the whole session
  // came back, tokens included.
  group('a rewrite of the stored session never undoes a sign-out', () {
    for (final (what, write)
        in <(String, Future<void> Function(ApiAuthService))>[
          ('the membership', (a) => a.cacheProviderMembership(null)),
          ('the salon chosen', (a) => a.setSelectedProviderSalon(null)),
          ('the salon’s market', (a) => a.cacheProviderSalonMarket(null)),
          ('the salon’s facts', (a) => a.cacheProviderSalonFacts(null)),
        ]) {
      test(what, () async {
        final store = _SlowStore(_proSession);
        final auth = ApiAuthService(
          client: MockClient((_) async => http.Response('', 204)),
          baseUrl: 'http://x',
          providerSessionStore: store,
        );
        final client = RefreshingHttpClient(
          client: MockClient((_) async => http.Response('', 204)),
          baseUrl: 'http://x',
          store: store,
        );
        Future<void>? left;
        store.onRead = () => left ??= client.forget();

        await write(auth);
        store.onRead = null;
        await left;

        expect(left, isNotNull, reason: 'the scenario');
        expect(await store.read(), isNull);
      });
    }

    test('CONTROL: nobody leaves, and it is written', () async {
      final store = _SlowStore(
        jsonEncode({
          ...jsonDecode(_proSession) as Map<String, dynamic>,
          'selectedSalonId': 'salon_1',
        }),
      );
      final auth = ApiAuthService(
        client: MockClient((_) async => http.Response('', 204)),
        baseUrl: 'http://x',
        providerSessionStore: store,
      );
      expect(await auth.getSelectedProviderSalon(), 'salon_1');

      await auth.setSelectedProviderSalon(null);

      expect(await auth.getSelectedProviderSalon(), isNull);
      expect(await store.read(), isNotNull);
    });
  });
}
