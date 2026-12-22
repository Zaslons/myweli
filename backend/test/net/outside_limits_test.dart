import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:http/testing.dart';
import 'package:myweli_backend/src/auth/jwks_cache.dart';
import 'package:myweli_backend/src/email/resend_email_provider.dart';
import 'package:myweli_backend/src/email/send_budget.dart';
import 'package:myweli_backend/src/messaging/messaging_models.dart';
import 'package:myweli_backend/src/messaging/termii_messaging_provider.dart';
import 'package:myweli_backend/src/messaging/twilio_messaging_provider.dart';
import 'package:myweli_backend/src/net/outside_limits.dart';
import 'package:myweli_backend/src/push/access_token_source.dart';
import 'package:myweli_backend/src/push/device_token_repository.dart';
import 'package:myweli_backend/src/push/fcm_v1_push_provider.dart';
import 'package:myweli_backend/src/push/push_provider.dart';
import 'package:myweli_backend/src/push/push_service.dart';
import 'package:myweli_backend/src/storage/storage_service.dart';
import 'package:myweli_backend/src/upload_verification_service.dart';
import 'package:test/test.dart';

/// A service outside ours that never answers, for each line of the server's
/// table (docs/design/network-time-limits.md §3, §8).
void main() {
  const short = Duration(milliseconds: 150);

  /// Takes the request, and never answers it.
  http.Client silent([void Function(http.Request)? onAsk]) =>
      MockClient((request) {
        onAsk?.call(request);
        return Completer<http.Response>().future;
      });

  /// Runs [body] and answers the limits it set, its timers firing at once: the
  /// numbers production uses, without waiting for them.
  Future<(T, List<Duration>)> limitsOf<T>(Future<T> Function() body) async {
    final set = <Duration>[];
    final result = await runZoned(
      body,
      zoneSpecification: ZoneSpecification(
        createTimer: (self, parent, zone, duration, f) {
          if (duration > Duration.zero) set.add(duration);
          return parent.createTimer(
            zone,
            duration > Duration.zero
                ? const Duration(milliseconds: 5)
                : duration,
            f,
          );
        },
      ),
    );
    return (result, set);
  }

  group('LimitedClient, on a real server', () {
    late HttpServer server;
    late List<Completer<void>> closed;
    Uri at(String path) => Uri.parse('http://127.0.0.1:${server.port}$path');

    setUp(() async {
      closed = [];
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((q) async {
        q.response.bufferOutput = false;
        switch (q.uri.path) {
          case '/never':
            final gone = Completer<void>();
            closed.add(gone);
            final socket = await q.response.detachSocket(writeHeaders: false);
            socket.listen(
              (_) {},
              onError: (_) {},
              onDone: () {
                if (!gone.isCompleted) gone.complete();
                socket.destroy();
              },
            );
            return;
          case '/stops':
            q.response.contentLength = 1000;
            q.response.add(List.filled(400, 65));
            await q.response.flush();
            return;
          case '/slow':
            await Future<void>.delayed(const Duration(milliseconds: 60));
            q.response.write('fine');
          case '/echo':
            final body = await utf8.decodeStream(q);
            q.response
              ..statusCode = 202
              ..headers.set('x-back', 'yes')
              ..write('${q.method} ${q.headers.value('x-mine')} $body');
        }
        await q.response.close();
      });
    });
    tearDown(() => server.close(force: true));

    for (final path in ['/never', '/stops']) {
      test('$path: given up at the limit, answer included', () async {
        final client = LimitedClient(short);
        final clock = Stopwatch()..start();
        await expectLater(
          client.get(at(path)),
          throwsA(
            isA<TimeoutException>().having(
              (e) => '$e',
              'says nothing of the address',
              isNot(contains('127.0.0.1')),
            ),
          ),
        );
        expect(clock.elapsedMilliseconds, inInclusiveRange(120, 1500));
      });
    }

    test('and the line is hung up, not left open for ever', () async {
      await expectLater(
        LimitedClient(short).get(at('/never')),
        throwsA(isA<TimeoutException>()),
      );
      await closed.single.future.timeout(const Duration(seconds: 3));
    });

    test('a connection nobody opens is given up on too', () async {
      final raw = HttpClient()
        ..connectionFactory = (url, proxyHost, proxyPort) async {
          await Completer<void>().future;
          throw StateError('never');
        };
      await expectLater(
        LimitedClient(short, inner: IOClient(raw)).get(at('/slow')),
        throwsA(isA<TimeoutException>()),
      );
    });

    test('control: an answer inside the limit arrives whole', () async {
      final res = await LimitedClient(
        const Duration(seconds: 5),
      ).get(at('/slow'));
      expect(res.body, 'fine');
    });

    test(
      'what is sent is what was asked, and what is answered what came',
      () async {
        final res = await LimitedClient(
          const Duration(seconds: 5),
        ).post(at('/echo'), headers: {'x-mine': 'here'}, body: 'é1');
        expect(res.statusCode, 202);
        expect(res.headers['x-back'], 'yes');
        expect(utf8.decode(res.bodyBytes), 'POST here é1');
      },
    );
  });

  // Found by CI on this very change: a timer rings up to 1 ms early, and one
  // call out of the next documents started with the crumbs.
  test('SharedLimit: once a call was given up on, nothing is left and nothing '
      'more starts', () async {
    var asked = 0;
    Future<void> never() {
      asked++;
      return Completer<void>().future;
    }

    for (var i = 0; i < 25; i++) {
      final time = SharedLimit(const Duration(milliseconds: 3));
      await expectLater(time.run(never), throwsA(isA<TimeoutException>()));
      expect(time.left, Duration.zero);
      await expectLater(time.run(never), throwsA(isA<TimeoutException>()));
    }
    expect(asked, 25);
  });

  group('each service, when it never answers', () {
    test('Google’s and Apple’s keys: 5 s; without any, no key', () async {
      final (key, limits) = await limitsOf(
        () => JwksCache('https://keys.test', client: silent()).keyFor('k1'),
      );
      expect(key, isNull);
      expect(limits, [kSignInKeysLimit]);
    });

    test('the keys already held stay in use', () async {
      var now = DateTime.utc(2026, 12, 22, 10);
      var answers = true;
      final cache = JwksCache(
        'https://keys.test',
        limit: short,
        clock: () => now,
        client: MockClient((_) async {
          if (!answers) return Completer<http.Response>().future;
          return http.Response(
            jsonEncode({
              'keys': [
                {'kty': 'RSA', 'kid': 'k1', 'n': 'AQAB', 'e': 'AQAB'},
              ],
            }),
            200,
          );
        }),
      );
      expect(await cache.keyFor('k1'), isNotNull);
      now = now.add(const Duration(hours: 2)); // past their own life
      answers = false;
      expect(await cache.keyFor('k1'), isNotNull);
    });

    test('an e-mail: 10 s, a failed send', () async {
      final (sent, limits) = await limitsOf(
        () =>
            ResendEmailProvider(
              apiKey: 'k',
              from: 'f@myweli.test',
              client: silent(),
            ).send(
              to: 'a@b.test',
              subject: 's',
              text: 't',
              classification: EmailClass.warm,
            ),
      );
      expect(sent.ok, isFalse);
      expect(sent.error, 'resend_unreachable');
      expect(limits, [kEmailLimit]);
    });

    test('an SMS, a WhatsApp message: 10 s, a failed send', () async {
      for (final (provider, error) in [
        (
          TermiiMessagingProvider(
            apiKey: 'k',
            senderId: 'MyWeli',
            client: silent(),
          ),
          'termii_unreachable',
        ),
        (
          TwilioMessagingProvider(
            accountSid: 'AC',
            authToken: 't',
            smsFrom: '+1555',
            client: silent(),
          ),
          'twilio_unreachable',
        ),
      ]) {
        final (sent, limits) = await limitsOf(
          () => provider.send(
            to: '+2250700000000',
            channel: MessageChannel.sms,
            body: 'b',
          ),
        );
        expect(sent.error, error);
        expect(limits, [kSendLimit], reason: error);
      }
    });

    test('storage: 5 s a call', () async {
      final store = R2StorageService(
        endpoint: 'https://r2.test',
        bucket: 'b',
        accessKeyId: 'a',
        secretAccessKey: 's',
        publicBaseUrl: 'https://cdn.test',
        client: silent(),
      );
      for (final call in <Future<Object?> Function()>[
        () => store.objectSize(key: 'k', bucket: StorageBucket.public),
        () => store
            .copyObject(fromKey: 'a', toKey: 'b', bucket: StorageBucket.public)
            .then((_) => null),
        () => store
            .deleteObject(key: 'k', bucket: StorageBucket.public)
            .then((_) => null),
        () => store.listKeys(prefix: 'p/', bucket: StorageBucket.public),
      ]) {
        final (error, limits) = await limitsOf(
          () => call().then<Object?>((_) => null, onError: (Object e) => e),
        );
        expect(error, isA<TimeoutException>());
        expect(limits, [kStorageCallLimit]);
      }
    });
  });

  group('a push that never leaves', () {
    test('one person’s devices share ONE limit, and none is pruned', () async {
      var asked = 0;
      final fcm = FcmV1PushProvider(
        projectId: 'p',
        tokenSource: _Token(() async => 'access'),
        client: silent((_) => asked++),
        limit: const Duration(milliseconds: 300),
      );
      final clock = Stopwatch()..start();
      final r = await fcm.send(tokens: ['a', 'b', 'c'], title: 't', body: 'b');
      expect(clock.elapsedMilliseconds, inInclusiveRange(250, 700));
      expect(asked, 1, reason: 'no time was left for the others');
      expect(r.sent, 0);
      expect(r.invalidTokens, isEmpty, reason: 'no answer is no dead token');
      expect(r.error, 'push_send_failed');
    });

    test('an access token that never comes counts in it', () async {
      final fcm = FcmV1PushProvider(
        projectId: 'p',
        tokenSource: _Token(() => Completer<String?>().future),
        client: silent(),
        limit: short,
      );
      final r = await fcm
          .send(tokens: ['a'], title: 't', body: 'b')
          .timeout(const Duration(seconds: 3));
      expect(r.error, 'push_auth_failed');
    });

    test('10 s in production', () async {
      final (_, limits) = await limitsOf(
        () => FcmV1PushProvider(
          projectId: 'p',
          tokenSource: _Token(() async => 'access'),
          client: silent(),
        ).send(tokens: ['a'], title: 't', body: 'b'),
      );
      expect(limits, isNotEmpty);
      for (final l in limits) {
        expect(l, lessThanOrEqualTo(kSendLimit));
        expect(l, greaterThan(kSendLimit - const Duration(seconds: 1)));
      }
    });

    test('the app’s and the browser’s go out at once, not one after the '
        'other', () async {
      final tokens = InMemoryDeviceTokenRepository();
      for (final p in ['ios', 'web']) {
        await tokens.upsert(
          token: 't-$p',
          userId: 'u',
          role: 'provider',
          platform: p,
        );
      }
      final gate = Completer<void>();
      final asked = <List<String>>[];
      final done = PushService(
        _Push((t) async {
          asked.add(t);
          await gate.future;
          return (sent: t.length, invalidTokens: const <String>[], error: null);
        }),
        tokens,
      ).sendToUserByKind('u', title: 't', body: 'b');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(asked, hasLength(2), reason: 'neither waits for the other');
      gate.complete();
      expect(await done, (app: 1, web: 1));
    });
  });

  group('a claimed photo, when storage stops answering', () {
    const keys = ['pending/kyc/a/1.jpg', 'pending/kyc/a/2.jpg'];

    Future<({bool ok, String? error, List<String> keys})> claim(
      _StuckStorage storage,
    ) => UploadVerificationService(
      storage: storage,
      limit: const Duration(milliseconds: 300),
    ).promoteNewKeys(keys, alreadyStored: const {}, bucket: StorageBucket.kyc);

    for (final step in ['size', 'copy']) {
      test('at the $step: refused in ONE limit whatever the photos, and '
          'nothing is deleted — the same request can be sent again', () async {
        final storage = _StuckStorage(step);
        final clock = Stopwatch()..start();
        final r = await claim(storage);
        expect(clock.elapsedMilliseconds, inInclusiveRange(250, 700));
        expect(r.ok, isFalse);
        expect(r.error, 'storage_unavailable');
        expect(storage.deleted, isEmpty);
      });
    }

    test('a slow check leaves the copies what is left, not a limit of '
        'their own', () async {
      final clock = Stopwatch()..start();
      final r = await claim(
        _StuckStorage('copy', check: const Duration(milliseconds: 220)),
      );
      expect(clock.elapsedMilliseconds, inInclusiveRange(250, 450));
      expect(r.error, 'storage_unavailable');
    });

    test('at the clean-up: every copy has landed, so it is accepted', () async {
      final clock = Stopwatch()..start();
      final r = await claim(_StuckStorage('delete'));
      expect(clock.elapsedMilliseconds, lessThan(700));
      expect(r.ok, isTrue);
      expect(r.keys, ['kyc/a/1.jpg', 'kyc/a/2.jpg']);
    });

    test(
      'a photo too big whose delete hangs is still refused in time',
      () async {
        final clock = Stopwatch()..start();
        final r = await UploadVerificationService(
          storage: _StuckStorage('delete'),
          maxBytes: 10,
          limit: short,
        ).verify(['pending/x.jpg'], bucket: StorageBucket.public);
        expect(r.error, 'upload_too_large');
        expect(clock.elapsedMilliseconds, lessThan(1000));
      },
      timeout: const Timeout(Duration(seconds: 5)),
    );

    // One photo costs about 1.15 s in production (three calls): one after the
    // other, a gallery's 20 took 23 s, and the limit refused them every time.
    test('20 photos, each call as slow as in production, fit in the limit — '
        'told ten times faster', () async {
      final many = [for (var i = 0; i < 20; i++) 'pending/g/$i.jpg'];
      final storage = _SlowStorage(const Duration(milliseconds: 40));
      final clock = Stopwatch()..start();
      final r =
          await UploadVerificationService(
            storage: storage,
            limit: const Duration(milliseconds: 1500),
          ).promoteNewKeys(
            many,
            alreadyStored: const {},
            bucket: StorageBucket.public,
          );
      expect(r.ok, isTrue, reason: '${r.error} at ${clock.elapsed}');
      expect(r.keys, [for (var i = 0; i < 20; i++) 'g/$i.jpg']);
      expect(storage.most, 4, reason: 'a few at once, never all');
      expect(storage.deleted.toSet(), many.toSet());
    });

    test('the first refusal in the order of the photos is the one said, and '
        'nothing goes on behind it', () async {
      final many = [for (var i = 0; i < 12; i++) 'pending/g/$i.jpg'];
      // The second answers « too large » long before the first « not found ».
      final storage = _SlowStorage(
        const Duration(milliseconds: 5),
        slow: {many[0]: const Duration(milliseconds: 80)},
        missing: {many[0]},
        sizes: {many[1]: 6 * 1024 * 1024},
      );
      final r = await UploadVerificationService(storage: storage)
          .promoteNewKeys(
            many,
            alreadyStored: const {},
            bucket: StorageBucket.public,
          );
      expect(r.error, 'upload_not_found');
      final asked = storage.calls;
      expect(asked, 5, reason: 'four checks, and the delete of the big one');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(storage.calls, asked);
      expect(storage.copied, isEmpty);
    });

    test('a copy that fails stops the ones after its group, and every source '
        'survives', () async {
      final many = [for (var i = 0; i < 12; i++) 'pending/g/$i.jpg'];
      final storage = _SlowStorage(
        const Duration(milliseconds: 5),
        failsCopy: many[1],
      );
      final r = await UploadVerificationService(storage: storage)
          .promoteNewKeys(
            many,
            alreadyStored: const {},
            bucket: StorageBucket.public,
          );
      expect(r.error, 'storage_unavailable');
      expect(storage.copied, hasLength(3), reason: 'its group, not the rest');
      expect(storage.deleted, isEmpty);
    });

    test('10 s in production', () async {
      final (r, limits) = await limitsOf(
        () => UploadVerificationService(
          storage: _StuckStorage('size'),
        ).verify(['pending/x.jpg'], bucket: StorageBucket.public),
      );
      expect(r.error, 'storage_unavailable');
      expect(limits.single, lessThanOrEqualTo(kStorageRequestLimit));
      expect(
        limits.single,
        greaterThan(kStorageRequestLimit - const Duration(seconds: 1)),
      );
    });
  });
}

class _Token implements AccessTokenSource {
  _Token(this._mint);
  final Future<String?> Function() _mint;
  @override
  Future<String?> token() => _mint();
}

class _Push implements PushProvider {
  _Push(this._send);
  final Future<PushSendResult> Function(List<String>) _send;
  @override
  Future<PushSendResult> send({
    required List<String> tokens,
    required String title,
    required String body,
    Map<String, String> data = const {},
  }) => _send(tokens);
}

/// Works, until [step]: that call never ends.
class _StuckStorage extends FakeStorageService {
  _StuckStorage(this.step, {this.check = Duration.zero});
  final String step;

  /// How long each size check takes.
  final Duration check;

  Future<T> _never<T>() => Completer<T>().future;

  @override
  Future<int?> objectSize({
    required String key,
    required StorageBucket bucket,
  }) async {
    if (step == 'size') return _never();
    await Future<void>.delayed(check);
    return super.objectSize(key: key, bucket: bucket);
  }

  @override
  Future<void> copyObject({
    required String fromKey,
    required String toKey,
    required StorageBucket bucket,
  }) => step == 'copy'
      ? _never()
      : super.copyObject(fromKey: fromKey, toKey: toKey, bucket: bucket);

  @override
  Future<void> deleteObject({
    required String key,
    required StorageBucket bucket,
  }) => step == 'delete'
      ? _never()
      : super.deleteObject(key: key, bucket: bucket);
}

/// Answers, but each call takes [each].
class _SlowStorage extends FakeStorageService {
  _SlowStorage(
    this.each, {
    this.slow = const {},
    this.failsCopy,
    super.missing,
    super.sizes,
  });
  final Duration each;
  final Map<String, Duration> slow;
  final String? failsCopy;

  int calls = 0;
  int _now = 0;

  /// The most calls out at one moment.
  int most = 0;

  Future<T> _take<T>(String key, Future<T> Function() call) async {
    calls++;
    _now++;
    if (_now > most) most = _now;
    await Future<void>.delayed(slow[key] ?? each);
    _now--;
    return call();
  }

  @override
  Future<int?> objectSize({
    required String key,
    required StorageBucket bucket,
  }) => _take(key, () => super.objectSize(key: key, bucket: bucket));

  @override
  Future<void> copyObject({
    required String fromKey,
    required String toKey,
    required StorageBucket bucket,
  }) => _take(fromKey, () {
    if (fromKey == failsCopy) throw StateError('copy failed');
    return super.copyObject(fromKey: fromKey, toKey: toKey, bucket: bucket);
  });

  @override
  Future<void> deleteObject({
    required String key,
    required StorageBucket bucket,
  }) => _take(key, () => super.deleteObject(key: key, bucket: bucket));
}
