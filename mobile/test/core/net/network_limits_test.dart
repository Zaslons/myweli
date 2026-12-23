import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:myweli/core/net/app_http_transport.dart';

import '../../support/dart_source.dart';

/// The numbers of docs/design/network-time-limits.md §3, and that the one door
/// every request goes through applies them. The five bad networks of §2.4 are
/// in `bad_networks_test.dart`, against a real server.
void main() {
  http.Request request(
    String method,
    String path, {
    String? key,
    int bytes = 0,
  }) {
    final r = http.Request(method, Uri.parse('https://api.myweli.com$path'));
    if (key != null) r.headers[kIdempotencyKeyHeader] = key;
    if (bytes > 0) r.bodyBytes = List.filled(bytes, 0);
    return r;
  }

  group('one line of §3 each', () {
    final lines = <(String, http.Request, int, int, bool)>[
      ('a read', request('GET', '/providers/p1'), 15, 15, false),
      ('a photo', request('GET', '/a.jpg'), 15, 15, false),
      (
        'the right to send a photo changes nothing',
        request('POST', '/uploads/sign', bytes: 60),
        15,
        15,
        false,
      ),
      (
        'the console\'s search by e-mail is a read',
        request('POST', '/admin/provider-accounts/lookup', bytes: 60),
        15,
        15,
        false,
      ),
      (
        'its search of a client by e-mail too',
        request('POST', '/admin/users/lookup', bytes: 60),
        15,
        15,
        false,
      ),
      (
        'a save under a key',
        request('POST', '/appointments', key: 'k1', bytes: 300),
        15,
        15,
        true,
      ),
      (
        'any other save',
        request('POST', '/appointments/a1/accept'),
        30,
        15,
        true,
      ),
      ('a change', request('PATCH', '/me', bytes: 80), 30, 15, true),
      ('a deletion', request('DELETE', '/me'), 30, 15, true),
      ('a code asked for', request('POST', '/auth/otp/request'), 30, 15, false),
      (
        'a code to change the address',
        request('POST', '/me/email/otp/request'),
        30,
        15,
        false,
      ),
      (
        'a sign-in with a code',
        request('POST', '/auth/provider/email/otp/verify'),
        30,
        15,
        false,
      ),
      ('with Google', request('POST', '/auth/google'), 30, 15, false),
      ('with Apple', request('POST', '/auth/provider/apple'), 30, 15, false),
      (
        'the new address confirmed IS a save',
        request('POST', '/me/email/otp/verify'),
        30,
        15,
        true,
      ),
      (
        'the account created IS a save',
        request('POST', '/auth/provider/register'),
        30,
        15,
        true,
      ),
      ('a renewal, clients', request('POST', '/auth/refresh'), 10, 10, false),
      (
        'a renewal, salons',
        request('POST', '/auth/provider/refresh'),
        10,
        10,
        false,
      ),
      (
        'a renewal, the console',
        request('POST', '/admin/auth/refresh'),
        10,
        10,
        false,
      ),
      (
        'a photo sent: one second more per 40 KB',
        request('PUT', '/bucket/key', bytes: 800 * 1024),
        50,
        15,
        true,
      ),
    ];
    for (final (what, r, start, silence, maySave) in lines) {
      test('$what: $start s, then $silence s of silence', () {
        final limits = NetworkLimits.forRequest(r);
        expect(limits.start, Duration(seconds: start));
        expect(limits.silence, Duration(seconds: silence));
        expect(limits.maySave, maySave);
      });
    }
  });

  test('two tries at a renewal end while the server still takes the token', () {
    final root = Directory.current.path.endsWith('mobile') ? '../' : '';
    final grace = RegExp(r'kRefreshReuseGrace = Duration\(seconds: (\d+)\)')
        .firstMatch(
          stripDartComments(
            File(
              '${root}backend/lib/src/auth/auth_repository.dart',
            ).readAsStringSync(),
          ),
        );
    expect(grace, isNotNull, reason: 'the server\'s rule moved: read it again');
    expect(
      kRefreshLimit * 2,
      lessThan(Duration(seconds: int.parse(grace!.group(1)!))),
    );
  });

  test('the phone gives up on a connection nobody opens', () {
    final root = Directory.current.path.endsWith('mobile') ? '' : 'mobile/';
    expect(
      stripDartComments(
        File('${root}lib/core/net/platform_clients_io.dart').readAsStringSync(),
      ),
      contains('connectionTimeout = kConnectLimit'),
    );
    expect(kConnectLimit, lessThan(kSaveLimit));
  });

  group('the shared client', () {
    // As a phone that is still connecting: it answers nothing, and the
    // library's « abort » does nothing either (§2.4).
    AppHttpTransport connectingForEver() => AppHttpTransport(
      isAndroid: false,
      apiBaseUrl: 'https://api.myweli.com',
      buildCronet: (_) => fail('not Android'),
      buildPlatformClient: () =>
          MockClient((_) => Completer<http.Response>().future),
      readUserAgent: () async => 'test',
    );

    for (final (what, r, seconds, maySave) in [
      ('a read', request('GET', '/me'), 15, false),
      ('a save', request('POST', '/appointments/a1/accept'), 30, true),
      ('a save under a key', request('POST', '/x', key: 'k'), 15, true),
      ('a renewal', request('POST', '/auth/refresh'), 10, false),
    ]) {
      testWidgets('gives up on $what after $seconds s, not before', (
        tester,
      ) async {
        Object? failure;
        unawaited(
          connectingForEver().sharedClient
              .send(r)
              .then((_) {}, onError: (Object e) => failure = e),
        );
        await tester.pump(Duration(seconds: seconds - 1));
        expect(failure, isNull);
        await tester.pump(const Duration(seconds: 1));
        expect(
          failure,
          isA<NoAnswerException>().having((e) => e.maySave, 'maySave', maySave),
        );
        expect('$failure', isNot(contains('api.myweli.com')));
      });
    }

    // In real time, not `testWidgets`: the test clock never delivers the end of
    // a `Stream.timeout`, even on a plain stream.
    test('leaves no timer behind once it has answered', () async {
      final timers = <Timer>[];
      final t = AppHttpTransport(
        isAndroid: false,
        apiBaseUrl: 'https://api.myweli.com',
        buildCronet: (_) => fail('not Android'),
        buildPlatformClient: () =>
            MockClient((_) async => http.Response('ok', 200)),
        readUserAgent: () async => 'test',
      );
      final body = await runZoned(
        () async => (await t.sharedClient.get(Uri.parse('https://x/me'))).body,
        zoneSpecification: ZoneSpecification(
          createTimer: (self, parent, zone, after, run) {
            final timer = parent.createTimer(zone, after, run);
            timers.add(timer);
            return timer;
          },
        ),
      );
      expect(body, 'ok');
      // The two limits at least, and none still running.
      expect(timers.length, greaterThanOrEqualTo(2));
      expect(timers.where((t) => t.isActive), isEmpty);
    });
  });

  group('what is sent is what was asked', () {
    test('method, address, headers, body and settings', () async {
      late http.BaseRequest seen;
      late List<int> body;
      final client = MockClient.streaming((req, bytes) async {
        seen = req;
        body = await bytes.toBytes();
        return http.StreamedResponse(Stream.value([1, 2]), 201);
      });
      final asked = http.Request('PATCH', Uri.parse('https://x/me?a=1'))
        ..headers['Authorization'] = 'Bearer t'
        ..headers['content-type'] = 'application/json'
        ..followRedirects = false
        ..maxRedirects = 2
        ..persistentConnection = false
        ..body = '{"name":"Élodie"}';

      final res = await sendWithinLimits(Future.value(client), asked);

      expect(res.statusCode, 201);
      expect(await res.stream.toBytes(), [1, 2]);
      expect(seen.method, 'PATCH');
      expect(seen.url, asked.url);
      expect(seen.headers, asked.headers);
      expect(body, asked.bodyBytes);
      expect(seen.followRedirects, isFalse);
      expect(seen.maxRedirects, 2);
      expect(seen.persistentConnection, isFalse);
    });

    test('a streamed body too (the map\'s retries send one)', () async {
      late List<int> body;
      final client = MockClient.streaming((req, bytes) async {
        expect(req.contentLength, 3);
        body = await bytes.toBytes();
        return http.StreamedResponse(const Stream.empty(), 200);
      });
      final asked = http.StreamedRequest('POST', Uri.parse('https://x/s'))
        ..contentLength = 3;
      asked.sink.add([7, 8, 9]);
      unawaited(asked.sink.close());

      await sendWithinLimits(Future.value(client), asked);
      expect(body, [7, 8, 9]);
    });

    test('the map still stops the tiles it has scrolled past', () async {
      final scrolledPast = Completer<void>();
      Future<void>? trigger;
      final client = MockClient.streaming((req, _) async {
        trigger = (req as http.Abortable).abortTrigger;
        return http.StreamedResponse(const Stream.empty(), 200);
      });
      await sendWithinLimits(
        Future.value(client),
        http.AbortableRequest(
          'GET',
          Uri.parse('https://tiles/1/2/3.png'),
          abortTrigger: scrolledPast.future,
        ),
      );
      var stopped = false;
      unawaited(trigger!.then((_) => stopped = true));
      await pumpEventQueue();
      expect(stopped, isFalse);
      scrolledPast.complete();
      await pumpEventQueue();
      expect(stopped, isTrue);
    });
  });
}
