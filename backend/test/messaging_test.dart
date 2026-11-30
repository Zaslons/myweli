import 'package:myweli_backend/src/messaging/messaging_models.dart';
import 'package:myweli_backend/src/messaging/messaging_outbox_repository.dart';
import 'package:myweli_backend/src/messaging/messaging_prefs_repository.dart';
import 'package:myweli_backend/src/messaging/messaging_provider.dart';
import 'package:myweli_backend/src/messaging/messaging_service.dart';
import 'package:test/test.dart';

class _FakeProvider implements MessagingProvider {
  _FakeProvider({this.failWhatsApp = false, this.failAll = false});
  final bool failWhatsApp;
  final bool failAll;
  final List<({String to, MessageChannel channel, String body})> sent = [];
  var _seq = 0;

  @override
  Future<ProviderSendResult> send({
    required String to,
    required MessageChannel channel,
    required String body,
  }) async {
    sent.add((to: to, channel: channel, body: body));
    if (failAll || (failWhatsApp && channel == MessageChannel.whatsApp)) {
      return (ok: false, providerMessageId: null, error: 'x');
    }
    return (ok: true, providerMessageId: 'p${_seq++}', error: null);
  }
}

/// An outbox whose write fails the way a database write does: asynchronously,
/// as a Future that completes with an error.
class _FailingOutbox implements MessagingOutboxRepository {
  @override
  Future<Map<String, dynamic>> append({
    required String id,
    required String recipientPhone,
    required MessageChannel channel,
    required MessageTemplate template,
    required Map<String, String> params,
    required String body,
    required DeliveryStatus status,
    String? providerMessageId,
  }) async {
    throw StateError('outbox write failed');
  }

  @override
  Future<Map<String, dynamic>?> updateStatus(
    String providerMessageId,
    DeliveryStatus status,
  ) => throw UnimplementedError();

  @override
  Future<({List<Map<String, dynamic>> items, int total})> list({
    int page = 1,
    int pageSize = 20,
  }) => throw UnimplementedError();

  @override
  Future<int> prune(Duration olderThan) => throw UnimplementedError();
}

void main() {
  late InMemoryMessagingOutboxRepository outbox;
  late InMemoryMessagingPrefsRepository prefs;

  setUp(() {
    outbox = InMemoryMessagingOutboxRepository();
    prefs = InMemoryMessagingPrefsRepository();
  });

  MessagingService svc(MessagingProvider p) =>
      MessagingService(p, outbox, prefs);

  test('transactional message sends + records the outbox row', () async {
    final p = _FakeProvider();
    final row = await svc(p).sendTemplate(
      recipientPhone: '+2250700000000',
      template: MessageTemplate.bookingConfirmed,
      params: {'provider': 'Beauté Divine', 'date': '15/06', 'time': '14:30'},
    );
    expect(row, isNotNull);
    expect(row!['status'], 'sent');
    expect((await outbox.list()).total, 1);
    expect(p.sent.single.body, contains('Beauté Divine'));
  });

  test('promotional is skipped for an opted-out recipient', () async {
    await prefs.setOptedOut('+2250700000000', true);
    final p = _FakeProvider();
    final row = await svc(p).sendTemplate(
      recipientPhone: '+2250700000000',
      template: MessageTemplate.rebookReminder,
      params: {'provider': 'X', 'weeks': '6'},
    );
    expect(row, isNull);
    expect(p.sent, isEmpty);
    expect((await outbox.list()).total, 0);
  });

  test('falls back to SMS when WhatsApp fails', () async {
    final p = _FakeProvider(failWhatsApp: true);
    final row = await svc(p).sendTemplate(
      recipientPhone: '+2250700000000',
      template: MessageTemplate.reminder24h,
      params: {'provider': 'X', 'time': '14:30'},
    );
    expect(row!['status'], 'sent');
    expect(row['channel'], 'sms');
    expect(p.sent.map((s) => s.channel), [
      MessageChannel.whatsApp,
      MessageChannel.sms,
    ]);
  });

  test('a total provider failure records status failed', () async {
    // A real provider that failed: the message was ATTEMPTED, so its row stays
    // (B2, decision 291) — only a switched-off provider's refusal leaves none.
    final row = await svc(_FakeProvider(failAll: true)).sendTemplate(
      recipientPhone: '+2250700000000',
      template: MessageTemplate.cancelled,
      params: {'provider': 'X', 'date': '15/06'},
    );
    expect(row!['status'], 'failed');
    expect((await outbox.list()).total, 1);
  });

  // B2, decision 291 (docs/design/consumer-privacy-truth.md §3.1): with
  // messaging switched off, every booking event wrote the client's number and
  // the full text of a message never sent, kept with no limit. Nothing was
  // attempted, so nothing is kept.
  test('a switched-off provider: no row, and null', () async {
    final row = await svc(DisabledMessagingProvider()).sendTemplate(
      recipientPhone: '+2250700000000',
      template: MessageTemplate.bookingConfirmed,
      params: {'provider': 'X', 'date': '15/06', 'time': '14:30'},
    );
    expect(row, isNull);
    expect((await outbox.list()).total, 0);
  });

  group('the 90-day prune (B2, decision 291)', () {
    test('a row of 91 days goes, one of 89 days stays', () async {
      var now = DateTime.utc(2026, 1, 1);
      final clocked = InMemoryMessagingOutboxRepository(clock: () => now);
      final s = MessagingService(_FakeProvider(), clocked, prefs);
      Future<void> sendAt(DateTime at) async {
        now = at;
        await s.sendTemplate(
          recipientPhone: '+2250700000000',
          template: MessageTemplate.cancelled,
          params: {'provider': 'X', 'date': '15/06'},
        );
      }

      final today = DateTime.utc(2026, 6, 1);
      await sendAt(today.subtract(const Duration(days: 91)));
      await sendAt(today.subtract(const Duration(days: 89)));
      now = today;
      expect(await clocked.prune(kOutboundMessageRetention), 1);
      final left = (await clocked.list()).items;
      expect(left, hasLength(1));
      expect(
        DateTime.parse(left.single['createdAt'] as String),
        today.subtract(const Duration(days: 89)),
      );
    });

    test('the retention is the policy’s « 90 jours »', () {
      expect(kOutboundMessageRetention, const Duration(days: 90));
    });
  });

  test('an outbox that fails to record returns null — it never throws', () async {
    // The contract on sendTemplate: "returns the stored row, or null when
    // skipped/failed-to-record (never throws)". The row used to be RETURNED
    // un-awaited from inside the `try`, so a failed write — a Future that
    // completes with an error — left the function after the `catch` had
    // already been passed, and reached the caller. Found by Dart 3.13's
    // `unawaited_return_in_try_block` (docs/design/backend-dart-sdk-pin.md §6).
    final p = _FakeProvider();
    final row = await MessagingService(p, _FailingOutbox(), prefs).sendTemplate(
      recipientPhone: '+2250700000000',
      template: MessageTemplate.bookingConfirmed,
      params: {'provider': 'X', 'date': '15/06', 'time': '14:30'},
    );
    expect(row, isNull);
    expect(p.sent, hasLength(1), reason: 'the message itself did go out');
  });

  test('sendOtp sends over SMS and never persists the code', () async {
    final p = _FakeProvider();
    final ok = await svc(p).sendOtp('+2250700000000', '123456');
    expect(ok, isTrue);
    expect(p.sent.single.channel, MessageChannel.sms);
    expect((await outbox.list()).total, 0); // not in the outbox
  });

  test('mapTwilioStatus maps the webhook vocabulary', () {
    expect(mapTwilioStatus('delivered'), DeliveryStatus.delivered);
    expect(mapTwilioStatus('sent'), DeliveryStatus.sent);
    expect(mapTwilioStatus('undelivered'), DeliveryStatus.failed);
    expect(mapTwilioStatus('queued'), DeliveryStatus.queued);
    expect(mapTwilioStatus('weird'), isNull);
  });

  test('updateStatus advances the outbox row', () async {
    final p = _FakeProvider();
    final row = await svc(p).sendTemplate(
      recipientPhone: '+2250700000000',
      template: MessageTemplate.bookingConfirmed,
      params: const {},
    );
    await svc(p).updateStatus(
      row!['providerMessageId'] as String,
      DeliveryStatus.delivered,
    );
    final stored = (await outbox.list()).items.single;
    expect(stored['status'], 'delivered');
  });
}
