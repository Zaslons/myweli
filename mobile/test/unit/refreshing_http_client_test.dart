import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:myweli/core/constants/failure_messages.dart';
import 'package:myweli/core/net/network_limits.dart';
import 'package:myweli/services/api/api_errors.dart';
import 'package:myweli/services/api/idempotent_write.dart';
import 'package:myweli/services/api/refreshing_http_client.dart';
import 'package:myweli/services/interfaces/session_store.dart';
import 'package:myweli/services/secure_session_store.dart';

Future<InMemorySessionStore> _store({String? refresh = 'r1'}) async {
  final s = InMemorySessionStore();
  await s.save(
    jsonEncode({
      'token': 'old-access',
      'refreshToken': refresh,
      'user': {'id': 'u1'},
    }),
  );
  return s;
}

RefreshingHttpClient _client(http.Client c, SessionStore store) =>
    RefreshingHttpClient(client: c, baseUrl: 'http://x', store: store);

Future<http.Response> _get(http.Client c, String token) => c.get(
  Uri.parse('http://x/me'),
  headers: {'Authorization': 'Bearer $token'},
);

void main() {
  test('a non-401 response passes straight through (no refresh)', () async {
    var calls = 0;
    final store = await _store();
    final mock = MockClient((req) async {
      calls++;
      return http.Response('ok', 200);
    });
    final res = await _client(mock, store).send((t) => _get(mock, t));

    expect(res!.statusCode, 200);
    expect(calls, 1); // no refresh round-trip
  });

  test(
    '401 → refresh → retry with the new token; session is rotated',
    () async {
      final store = await _store();
      final seen = <String?>[];
      final mock = MockClient((req) async {
        if (req.url.path == '/auth/refresh') {
          expect((jsonDecode(req.body) as Map)['refreshToken'], 'r1');
          return http.Response(
            jsonEncode({
              'accessToken': 'new-access',
              'refreshToken': 'r2',
              'expiresAt': DateTime.utc(2030).toIso8601String(),
            }),
            200,
          );
        }
        final auth =
            req.headers['authorization'] ?? req.headers['Authorization'];
        seen.add(auth);
        return http.Response('', auth == 'Bearer new-access' ? 200 : 401);
      });

      final res = await _client(mock, store).send((t) => _get(mock, t));

      expect(res!.statusCode, 200);
      expect(seen, ['Bearer old-access', 'Bearer new-access']); // retried once
      final stored = jsonDecode((await store.read())!) as Map<String, dynamic>;
      expect(stored['token'], 'new-access');
      expect(stored['refreshToken'], 'r2');
      expect(stored['user'], {'id': 'u1'}); // untouched
    },
  );

  test(
    'a rejected refresh (401) clears the session and surfaces the 401',
    () async {
      final store = await _store();
      final mock = MockClient((req) async {
        if (req.url.path == '/auth/refresh') {
          return http.Response(jsonEncode({'error': 'refresh_reused'}), 401);
        }
        return http.Response('', 401);
      });

      final res = await _client(mock, store).send((t) => _get(mock, t));

      expect(res!.statusCode, 401);
      expect(await store.read(), isNull); // session ended
    },
  );

  // F3 (docs/design/backend-session-end.md §3.7, §16): only the server's 401
  // to a refresh ends a session. The rest used to end it too (every answer but
  // a 200) or to surface the original 401 — « Veuillez vous reconnecter. » to
  // somebody whose session is alive.
  group('a refresh that is not a refusal keeps the session', () {
    Future<(http.Response?, String?, int)> refreshAnswering(
      Future<http.Response> Function() refresh,
    ) async {
      final store = await _store();
      final before = await store.read();
      var asked = 0;
      final mock = MockClient((req) async {
        if (req.url.path == '/auth/refresh') return refresh();
        asked++;
        return http.Response(jsonEncode({'error': 'unauthorized'}), 401);
      });
      final res = await _client(mock, store).send((t) => _get(mock, t));
      expect(await store.read(), before, reason: 'the session, untouched');
      final error = res == null
          ? networkError<void>().error
          : errorFromResponse<void>(res).error;
      return (res, error, asked);
    }

    for (final (why, refresh) in <(String, http.Response)>[
      ('a 429', http.Response(jsonEncode({'error': 'rate_limited'}), 429)),
      ('a 500', http.Response('', 500)),
      ('a 502', http.Response('<html>', 502)),
      ('a 503', http.Response('', 503)),
      ('a 403 (a gateway, not the API)', http.Response('', 403)),
      ('a 404', http.Response('', 404)),
      ('a page in a 200', http.Response('<html>', 200)),
      (
        'a 200 without the new pair',
        http.Response(jsonEncode({'accessToken': 'a'}), 200),
      ),
    ]) {
      test('$why → a 500 of our own, « Une erreur est survenue. »', () async {
        final (res, error, asked) = await refreshAnswering(() async => refresh);

        expect(res!.statusCode, 500);
        expect(jsonDecode(res.body), {'error': 'session_unavailable'});
        expect(error, kGenericErrorMessage);
        expect(asked, 1, reason: 'the request is not sent again');
      });
    }

    test('no answer → null, « Pas de connexion »', () async {
      final (res, error, asked) = await refreshAnswering(
        () async => throw Exception('network down'),
      );

      expect(res, isNull);
      expect(error, kNoConnectionMessage);
      expect(asked, 1);
    });

    // To `sendIdempotent` a 502 or a 503 is a lost answer: passed through, a
    // busy refresh had the booking asked again at once, into the same refusal,
    // and then « Pas de connexion » said to somebody online.
    test('a creating write is asked once, and gets its answer', () async {
      final store = await _store();
      final asked = <String>[];
      final mock = MockClient((req) async {
        asked.add(req.url.path);
        return http.Response('', req.url.path == '/auth/refresh' ? 503 : 401);
      });

      final res = await sendIdempotent(
        _client(mock, store),
        (t, key) => mock.post(Uri.parse('http://x/appointments'), headers: key),
        key: 'k1',
      );

      expect(res?.statusCode, 500);
      expect(asked, ['/appointments', '/auth/refresh']);
    });
  });

  test(
    'what was saved while a refresh was out is kept (a profile edit)',
    () async {
      final store = await _store();
      final hold = Completer<void>();
      final mock = MockClient((req) async {
        if (req.url.path == '/auth/refresh') {
          await hold.future;
          return http.Response(
            jsonEncode({'accessToken': 'new-access', 'refreshToken': 'r2'}),
            200,
          );
        }
        return http.Response(
          '',
          req.headers['Authorization'] == 'Bearer new-access' ? 200 : 401,
        );
      });
      final client = _client(mock, store);

      final read = client.send((t) => _get(mock, t));
      await pumpEventQueue();
      await client.mergeIntoSession({
        'user': {'id': 'u1', 'name': 'Awa'},
      });
      hold.complete();
      expect((await read)!.statusCode, 200);

      final stored = jsonDecode((await store.read())!) as Map<String, dynamic>;
      expect(stored['user'], {'id': 'u1', 'name': 'Awa'});
      expect(stored['token'], 'new-access');
      expect(stored['refreshToken'], 'r2');
    },
  );

  test('a 401 with no stored refresh token clears the session', () async {
    final store = await _store(refresh: null);
    final mock = MockClient((req) async => http.Response('', 401));

    final res = await _client(mock, store).send((t) => _get(mock, t));

    expect(res!.statusCode, 401);
    expect(await store.read(), isNull);
  });

  test('with no session, send does nothing and returns null', () async {
    var calls = 0;
    final store = InMemorySessionStore();
    final mock = MockClient((req) async {
      calls++;
      return http.Response('', 200);
    });
    final client = _client(mock, store);

    expect(await client.send((t) => _get(mock, t)), isNull);
    expect(calls, 0);
    expect(await client.accessToken(), isNull);
  });

  group('one refresh at a time per session (session-refresh.md)', () {
    // A server that behaves like ours: refresh tokens are single-use, and a
    // reused one revokes the family (`refresh_reused`).
    MockClient singleUseServer({
      required List<String> refreshes,
      Completer<void>? holdRefresh,
    }) {
      final used = <String>{};
      return MockClient((req) async {
        if (req.url.path == '/auth/refresh') {
          final token = (jsonDecode(req.body) as Map)['refreshToken'] as String;
          refreshes.add(token);
          if (holdRefresh != null) await holdRefresh.future;
          if (!used.add(token)) {
            return http.Response(jsonEncode({'error': 'refresh_reused'}), 401);
          }
          return http.Response(
            jsonEncode({'accessToken': 'new-access', 'refreshToken': 'r2'}),
            200,
          );
        }
        final auth = req.headers['Authorization'];
        return http.Response('', auth == 'Bearer new-access' ? 200 : 401);
      });
    }

    test('two clients on one session, two concurrent 401s → ONE exchange, '
        'both retried, still signed in', () async {
      final store = await _store();
      final refreshes = <String>[];
      final hold = Completer<void>();
      final mock = singleUseServer(refreshes: refreshes, holdRefresh: hold);
      // Two services, each with its own client over the same session — the
      // cold-start shape (GET /me/provider + POST /me/devices).
      final a = _client(mock, store);
      final b = _client(mock, store);

      final both = Future.wait([
        a.send((t) => _get(mock, t)),
        b.send((t) => _get(mock, t)),
      ]);
      await pumpEventQueue();
      hold.complete();
      final res = await both;

      expect(refreshes, ['r1'], reason: 'the second 401 joins the first');
      expect(res.map((r) => r!.statusCode), [200, 200]);
      final stored = jsonDecode((await store.read())!) as Map<String, dynamic>;
      expect(stored['refreshToken'], 'r2', reason: 'never signed out');
    });

    test('equal store identities share the exchange (SecureSessionStore: '
        'the storage key)', () {
      expect(
        SecureSessionStore(key: 'k').identity,
        SecureSessionStore(key: 'k').identity,
      );
      expect(
        SecureSessionStore(key: 'k').identity,
        isNot(SecureSessionStore(key: 'other').identity),
      );
      expect(SecureSessionStore().identity, isNot(InMemorySessionStore()));
    });

    test('different sessions never share an exchange', () async {
      final refreshes = <String>[];
      final hold = Completer<void>();
      final mock = singleUseServer(refreshes: refreshes, holdRefresh: hold);
      final consumer = _client(mock, await _store(refresh: 'c1'));
      final provider = _client(mock, await _store(refresh: 'p1'));

      final both = Future.wait([
        consumer.send((t) => _get(mock, t)),
        provider.send((t) => _get(mock, t)),
      ]);
      await pumpEventQueue();
      hold.complete();
      await both;

      expect(refreshes..sort(), ['c1', 'p1']);
    });

    test('a 401 that lands after another request rotated the session retries '
        'with the stored token — no second exchange', () async {
      final store = await _store();
      final refreshes = <String>[];
      final seen = <String?>[];
      final mock = MockClient((req) async {
        if (req.url.path == '/auth/refresh') {
          refreshes.add('called');
          return http.Response('', 500);
        }
        final auth = req.headers['Authorization'];
        seen.add(auth);
        if (auth == 'Bearer old-access') {
          // Meanwhile another request finished its refresh.
          await store.save(
            jsonEncode({'token': 'new-access', 'refreshToken': 'r2'}),
          );
          return http.Response('', 401);
        }
        return http.Response('', 200);
      });

      final res = await _client(mock, store).send((t) => _get(mock, t));

      expect(res!.statusCode, 200);
      expect(seen, ['Bearer old-access', 'Bearer new-access']);
      expect(refreshes, isEmpty);
    });
  });

  // docs/design/network-time-limits.md §5.3: the server may have renewed the
  // session and lost only its answer. It takes the same token again for 30 s.
  group('a lost answer to a renewal', () {
    /// A server that renews every time, and whose first [lost] answers never
    /// arrive. Ours replays inside its grace, so the same token works again.
    (MockClient, List<String>) losing(int lost, {Object? failure}) {
      final asked = <String>[];
      final mock = MockClient((req) async {
        if (req.url.path == '/auth/refresh') {
          asked.add((jsonDecode(req.body) as Map)['refreshToken'] as String);
          if (asked.length <= lost) {
            throw failure ?? NoAnswerException(maySave: false);
          }
          return http.Response(
            jsonEncode({'accessToken': 'new-access', 'refreshToken': 'r2'}),
            200,
          );
        }
        return http.Response(
          '',
          req.headers['Authorization'] == 'Bearer new-access' ? 200 : 401,
        );
      });
      return (mock, asked);
    }

    for (final (what, failure) in [
      ('the limit reached', NoAnswerException(maySave: false)),
      ('the line cut', http.ClientException('reset')),
    ]) {
      test('$what: asked again once, same token, still signed in', () async {
        final store = await _store();
        final (mock, asked) = losing(1, failure: failure);

        final res = await _client(mock, store).send((t) => _get(mock, t));

        expect(res!.statusCode, 200);
        expect(asked, ['r1', 'r1']);
        final stored = jsonDecode((await store.read())!) as Map;
        expect(stored['refreshToken'], 'r2');
      });
    }

    test('lost twice: not a third time, and the session is kept', () async {
      final store = await _store();
      final before = await store.read();
      final (mock, asked) = losing(2);

      expect(await _client(mock, store).send((t) => _get(mock, t)), isNull);
      expect(asked, ['r1', 'r1']);
      expect(await store.read(), before);
    });

    test('ten requests at once still make one renewal, asked twice', () async {
      final store = await _store();
      final (mock, asked) = losing(1);
      final all = await Future.wait([
        for (var i = 0; i < 10; i++)
          _client(mock, store).send((t) => _get(mock, t)),
      ]);
      expect(all.map((r) => r!.statusCode), everyElement(200));
      expect(asked, ['r1', 'r1']);
    });

    test('signed out meanwhile: not asked again', () async {
      final store = await _store();
      late RefreshingHttpClient client;
      var asked = 0;
      final mock = MockClient((req) async {
        if (req.url.path != '/auth/refresh') return http.Response('', 401);
        asked++;
        await client.forget(since: client.serial);
        throw NoAnswerException(maySave: false);
      });
      client = _client(mock, store);
      await client.send((t) => _get(mock, t));
      expect(asked, 1);
      expect(await store.read(), isNull);
    });

    // The answer may start and then stop: the body counts in the 10 s too, or
    // two tries could outlast the server's 30 s.
    testWidgets('each try is given up at 10 s, body included', (tester) async {
      final store = await _store();
      var asked = 0;
      final mock = MockClient((req) {
        if (req.url.path != '/auth/refresh') {
          return Future.value(http.Response('', 401));
        }
        asked++;
        return Completer<http.Response>().future;
      });
      var done = false;
      unawaited(
        _client(
          mock,
          store,
        ).send((t) => _get(mock, t)).then((_) => done = true),
      );
      await tester.pump();
      expect(asked, 1);
      await tester.pump(const Duration(seconds: 10));
      expect(asked, 2);
      expect(done, isFalse);
      await tester.pump(const Duration(seconds: 10));
      expect(done, isTrue);
      expect(asked, 2);
    });
  });

  test('mergeIntoSession updates fields while preserving the tokens', () async {
    final store = await _store();
    final client = _client(
      MockClient((_) async => http.Response('', 200)),
      store,
    );

    await client.mergeIntoSession({
      'user': {'id': 'u2'},
    });

    final stored = jsonDecode((await store.read())!) as Map<String, dynamic>;
    expect(stored['user'], {'id': 'u2'});
    expect(stored['token'], 'old-access');
    expect(stored['refreshToken'], 'r1');
  });
}
