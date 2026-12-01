import 'package:myweli_backend/src/maintenance/maintenance_tick.dart';
import 'package:test/test.dart';

/// The daily housekeeping, off the subscriptions cron
/// (docs/design/infra-cron-maintenance.md §2.1): the four tasks run in
/// today's order, each once, and their counts come out as they came — a
/// failed prune is a `null`, never a guess; a demo reset that throws makes the
/// tick throw (a 500 the cron alert sees, as before the move). Since B0.24 a
/// fifth, the salon purge, runs LAST (deleted-owner-salon-purge.md §6.3).
/// Since B2 the message log and the expired codes are pruned with the first
/// three, BEFORE the demo reset and the purge, which throw on purpose
/// (docs/design/consumer-privacy-truth.md §3.1, §3.3).
void main() {
  final calls = <String>[];
  late DateTime? resetAt;

  setUp(() {
    calls.clear();
    resetAt = null;
  });

  MaintenanceTick tick({
    int? throttle = 3,
    int? windows = 40,
    int? keys = 7,
    int? messages = 12,
    int? codes = 5,
    int? sessions = 9,
    String demo = 'not_due',
    bool demoThrows = false,
    bool purgeThrows = false,
  }) => MaintenanceTick(
    pruneThrottle: () async {
      calls.add('throttle');
      return throttle;
    },
    pruneRateLimits: () async {
      calls.add('windows');
      return windows;
    },
    pruneIdempotency: () async {
      calls.add('keys');
      return keys;
    },
    pruneOutboundMessages: () async {
      calls.add('messages');
      return messages;
    },
    pruneExpiredCodes: () async {
      calls.add('codes');
      return codes;
    },
    pruneRefreshTokens: () async {
      calls.add('sessions');
      return sessions;
    },
    demoReset: (now) async {
      calls.add('demo');
      resetAt = now;
      if (demoThrows) throw StateError('snapshot unreadable');
      return demo;
    },
    salonPurge: (now) async {
      calls.add('purge');
      if (purgeThrows) throw StateError('tripwire');
      return {'mode': 'rehearse', 'rehearsed': <Object>[]};
    },
  );

  test(
    'the eight tasks, in order, each once — and their eight answers',
    () async {
      final now = DateTime.utc(2026, 10, 22, 3, 30);
      final body = await tick(demo: 'ran').run(now);
      expect(calls, [
        'throttle',
        'windows',
        'keys',
        'messages',
        'codes',
        'sessions',
        'demo',
        'purge',
      ]);
      expect(body, {
        'throttleRowsPruned': 3,
        'rateLimitWindowsPruned': 40,
        'idempotencyKeysPruned': 7,
        'outboundMessagesPruned': 12,
        'expiredCodesPruned': 5,
        'refreshTokensPruned': 9,
        'demoReset': 'ran',
        'salonPurge': {'mode': 'rehearse', 'rehearsed': <Object>[]},
      });
      expect(resetAt, now, reason: 'the reset is judged at the tick’s instant');
    },
  );

  test('a prune that failed stays a null — the others still run', () async {
    final body = await tick(
      windows: null,
      keys: null,
      messages: null,
      codes: null,
      sessions: null,
    ).run(DateTime.utc(2026));
    expect(calls, [
      'throttle',
      'windows',
      'keys',
      'messages',
      'codes',
      'sessions',
      'demo',
      'purge',
    ]);
    expect(body['rateLimitWindowsPruned'], isNull);
    expect(body['idempotencyKeysPruned'], isNull);
    expect(body['outboundMessagesPruned'], isNull);
    expect(body['expiredCodesPruned'], isNull);
    expect(body['refreshTokensPruned'], isNull);
    expect(body.containsKey('refreshTokensPruned'), isTrue);
    expect(body.containsKey('rateLimitWindowsPruned'), isTrue);
    expect(body.containsKey('outboundMessagesPruned'), isTrue);
    expect(body.containsKey('expiredCodesPruned'), isTrue);
    expect(body['throttleRowsPruned'], 3);
  });

  // docs/design/backend-integrity-batch6.md §2.9 (B6.9): `false` said both
  // « not the day » and « refused » — the second is the demo identity lost.
  test('the demo reset says why it did not run', () async {
    for (final why in ['not_due', 'no_snapshot', 'refused:not_demo_owned']) {
      final body = await tick(demo: why).run(DateTime.utc(2026));
      expect(body['demoReset'], why);
    }
  });

  test('a demo reset that throws makes the tick throw (the alert sees it)', () {
    expect(tick(demoThrows: true).run(DateTime.utc(2026)), throwsStateError);
  });

  // B2: the policy promises « 90 jours » and « au plus tard deux jours »; a
  // night whose demo reset throws must still have kept both. F3: and the dead
  // sessions are gone too (docs/design/backend-session-end.md §3.4).
  test(
    'a demo reset that throws: B2’s two prunes and F3’s have already run',
    () async {
      await expectLater(
        tick(demoThrows: true).run(DateTime.utc(2026)),
        throwsStateError,
      );
      expect(calls, [
        'throttle',
        'windows',
        'keys',
        'messages',
        'codes',
        'sessions',
        'demo',
      ]);
    },
  );

  // B0.24 §6.5: the tripwire's throw is the cron's 500 — and, run last, it
  // lands after the four others have done their work.
  test(
    'a purge that throws makes the tick throw, after the four others',
    () async {
      await expectLater(
        tick(purgeThrows: true).run(DateTime.utc(2026)),
        throwsStateError,
      );
      expect(calls, [
        'throttle',
        'windows',
        'keys',
        'messages',
        'codes',
        'sessions',
        'demo',
        'purge',
      ]);
    },
  );
}
