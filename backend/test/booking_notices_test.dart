import 'dart:convert';
import 'dart:io';

import 'package:mocktail/mocktail.dart';
import 'package:myweli_backend/src/auth/auth_repository.dart';
import 'package:myweli_backend/src/messaging/booking_notifier.dart';
import 'package:myweli_backend/src/messaging/messaging_models.dart';
import 'package:myweli_backend/src/messaging/messaging_outbox_repository.dart';
import 'package:myweli_backend/src/messaging/messaging_prefs_repository.dart';
import 'package:myweli_backend/src/messaging/messaging_provider.dart';
import 'package:myweli_backend/src/messaging/messaging_service.dart';
import 'package:myweli_backend/src/notifications/notification_prefs_repository.dart';
import 'package:myweli_backend/src/notifications/notifications_repository.dart';
import 'package:myweli_backend/src/providers_repository.dart';
import 'package:myweli_backend/src/push/device_token_repository.dart';
import 'package:myweli_backend/src/push/push_provider.dart';
import 'package:myweli_backend/src/push/push_service.dart';
import 'package:test/test.dart';

/// What the server tells a client about a booking says only what MyWeli knows
/// (decision 421, docs/design/booking-notices-true-sentences.md).
///
/// Three texts used to say otherwise: « Acompte reçu : 0 FCFA » when a salon
/// accepted, « Acompte de … bien reçu » when a client attached a proof, and
/// « Votre acompte sera remboursé. » when a salon refused. A deposit is between
/// the client and the salon; the server never learns that money arrived, and
/// refunds none.

class _MockAuth extends Mock implements AuthRepository {}

class _MockProviders extends Mock implements ProvidersRepository {}

/// Keeps what a phone would show: the title and the text of each push.
class _Pushes implements PushProvider {
  final sent = <({String title, String body})>[];

  @override
  Future<PushSendResult> send({
    required List<String> tokens,
    required String title,
    required String body,
    Map<String, String> data = const {},
  }) async {
    sent.add((title: title, body: body));
    return (sent: tokens.length, invalidTokens: const <String>[], error: null);
  }
}

/// `//` to end of line and `/* … */`: a rule about what code does must not
/// fire on a sentence that describes it. Crude on purpose, as in
/// `no_secret_in_url_test.dart`: it does not know a string from code, so a
/// `/*` or a `//` inside a quoted text hides what follows it.
String _stripComments(String source) => source
    .replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), '')
    .replaceAll(RegExp(r'//[^\n]*'), '');

void main() {
  final root = Directory.current.path.endsWith('backend')
      ? '${Directory.current.path}/..'
      : Directory.current.path;

  final rows =
      ((jsonDecode(
                    File(
                      '$root/docs/design/fixtures/booking-notices.json',
                    ).readAsStringSync(),
                  )
                  as Map<String, dynamic>)['rows']
              as List)
          .cast<Map<String, dynamic>>();

  final titles =
      ((jsonDecode(
                    File(
                      '$root/docs/design/fixtures/booking-notices.json',
                    ).readAsStringSync(),
                  )
                  as Map<String, dynamic>)['titles']
              as Map<String, dynamic>)
          .cast<String, String>();

  /// The templates the table says are sent.
  final sentTemplates = {
    for (final r in rows)
      if (r['sent'] == true) r['template'] as String,
  };

  group('the shared table (docs/design/fixtures/booking-notices.json)', () {
    test('holds every text the server can write — an emptied file, or a new '
        'template without its row, fails here', () {
      expect(rows.map((r) => r['template']).toSet(), {
        for (final t in MessageTemplate.values) t.name,
      });
    });

    for (final row in rows) {
      test('${row['template']} — ${row['case']}', () {
        final template = MessageTemplate.tryParse(row['template'] as String);
        expect(template, isNotNull);
        expect(
          renderTemplate(
            template!,
            (row['params'] as Map<String, dynamic>).cast<String, String>(),
          ),
          row['text'],
        );
      });
    }

    // The app's copy differs in one row, which carries an `appText` beside
    // its `text`: the rebook reminder, which no route sends. This suite reads
    // `text`, the app's suite `appText` where there is one.
    // `everyElement`, not a list of one: the day the two rebook texts are
    // made the same, the `appText` goes and this stays green.
    test('the app’s copy differs from the server’s in the rebook reminder '
        'only', () {
      expect(
        rows.where((r) => r['appText'] != null).map((r) => r['template']),
        everyElement('rebookReminder'),
      );
    });

    // A denial, pinned: read on what `renderTemplate` returns, never on the
    // source, where a comment may quote the old words. The same denial is
    // made further down on what the notifier really writes, titles included.
    test('no text that is sent speaks of money received or given back', () {
      final sent = rows.where((r) => r['sent'] == true).toList();
      expect(sent, isNotEmpty);
      for (final row in sent) {
        final text = renderTemplate(
          MessageTemplate.tryParse(row['template'] as String)!,
          (row['params'] as Map<String, dynamic>).cast<String, String>(),
        ).toLowerCase();
        expect(text, isNot(contains('rembours')), reason: '${row['case']}');
        expect(text, isNot(contains('reçu')), reason: '${row['case']}');
      }
    });

    test('every text that is sent has its title in the table, and no other '
        'text has one', () {
      expect(titles.keys.toSet(), sentTemplates);
    });

    // Ties the table's `sent` to the code. `refund` says « Remboursement de …
    // effectué »: MyWeli refunds nothing, so no route may send it — and a
    // template that starts being sent must first pass the denial above.
    test('`sent` is what the code sends: the templates named outside the two '
        'files that define and map them', () {
      const defining = {
        'lib/src/messaging/messaging_models.dart',
        'lib/src/messaging/booking_notifier.dart',
      };
      final named = <String>{};
      var read = 0;
      final files = [
        File('$root/backend/main.dart'),
        for (final dir in const ['lib', 'routes', 'tool'])
          ...Directory(
            '$root/backend/$dir',
          ).listSync(recursive: true).whereType<File>(),
      ];
      for (final f in files) {
        if (!f.path.endsWith('.dart')) continue;
        if (defining.any(f.path.replaceAll(r'\', '/').endsWith)) continue;
        read++;
        for (final m in RegExp(
          r'MessageTemplate\.([a-zA-Z0-9]+)\b',
        ).allMatches(_stripComments(f.readAsStringSync()))) {
          named.add(m.group(1)!);
        }
      }
      // The scan must have seen the code: a wrong folder reads nothing and
      // would agree with an all-false table.
      expect(read, greaterThan(100));
      final templates = {for (final t in MessageTemplate.values) t.name};
      expect(named.intersection(templates), sentTemplates);
      expect(named, isNot(contains('refund')));
      // A template chosen at run time is named nowhere: `tryParse` on a text
      // that came from outside, or a pick out of `values`. Neither exists
      // today; either one would make this table's `sent` a guess.
      expect(named, isNot(contains('tryParse')));
      expect(named, isNot(contains('values')));
    });

    // The scan above skips the two files that define and map the templates,
    // which is where a `notifyRefund()` would be written: a route calling it
    // names no template at all. So the refund text is counted there. Three
    // mentions exist and each is a mapping: its text, its kind, its title.
    test('inside the two files it skips, the refund text is named by its '
        'three mappings and nothing else', () {
      int mentions(String file) => RegExp(r'MessageTemplate\.refund\b')
          .allMatches(
            _stripComments(File('$root/backend/$file').readAsStringSync()),
          )
          .length;
      expect(mentions('lib/src/messaging/messaging_models.dart'), 1);
      expect(mentions('lib/src/messaging/booking_notifier.dart'), 2);
    });
  });

  group('what a client receives', () {
    late InMemoryMessagingOutboxRepository outbox;
    late InMemoryNotificationsRepository feed;
    late _Pushes pushes;
    late BookingNotifier notifier;

    setUp(() async {
      outbox = InMemoryMessagingOutboxRepository();
      feed = InMemoryNotificationsRepository();
      pushes = _Pushes();
      final users = _MockAuth();
      final providers = _MockProviders();
      when(() => providers.byId(any())).thenAnswer(
        (_) async => {'name': 'Salon Excellence', 'currency': 'XOF'},
      );
      when(() => users.userById(any())).thenAnswer(
        (i) async => AuthUser(
          id: i.positionalArguments.single as String,
          phoneNumber: '+2250700000002',
          createdAt: DateTime.utc(2026),
        ),
      );
      final devices = InMemoryDeviceTokenRepository();
      await devices.upsert(
        token: 'tok-u1',
        userId: 'u1',
        role: 'user',
        platform: 'ios',
      );
      notifier = BookingNotifier(
        MessagingService(
          LogMessagingProvider(),
          outbox,
          InMemoryMessagingPrefsRepository(),
        ),
        users,
        providers,
        PushService(pushes, devices),
        feed,
        InMemoryNotificationPrefsRepository(),
      );
    });

    Map<String, dynamic> booking({num deposit = 0, String? proof}) => {
      'id': 'a1',
      'providerId': 'p1',
      'userId': 'u1',
      // 09:00 in Abidjan, which is UTC.
      'appointmentDate': '2027-01-12T09:00:00.000Z',
      'totalPrice': 25000,
      'depositAmount': deposit,
      'depositScreenshotUrl': proof,
    };

    /// The three places one text goes: the SMS, the push, the line of « Actu ».
    Future<List<String>> bodies() async => [
      (await outbox.list()).items.single['body'] as String,
      pushes.sent.single.body,
      (await feed.listForUser('u1')).single['body'] as String,
    ];

    const confirmed =
        'Votre réservation chez Salon Excellence le 12/01/2027 à 09:00 est '
        'confirmée. À bientôt !';
    const declined =
        'Salon Excellence ne peut pas honorer le créneau du 12/01/2027.';
    const seeTheSalon =
        ' Pour votre acompte, voyez directement avec le salon\u00a0: MyWeli ne '
        'détient aucun acompte.';

    group('the salon accepts: the booking is confirmed, and nothing is said '
        'of a deposit', () {
      final cases = <String, Map<String, dynamic> Function()>{
        'the salon asks for no deposit': booking,
        'a deposit is due and no proof was sent': () => booking(deposit: 7500),
        'a deposit is due and a proof was sent': () =>
            booking(deposit: 7500, proof: 'deposit/u1/a1.jpg'),
      };
      cases.forEach((name, build) {
        test(name, () async {
          await notifier.notify(build(), MessageTemplate.bookingConfirmed);
          expect(await bodies(), everyElement(confirmed));
          expect(pushes.sent.single.title, 'Réservation confirmée');
          expect(pushes.sent.single.title, titles['bookingConfirmed']);
        });
      });
    });

    group('the salon refuses: no promise', () {
      final alone = <String, Map<String, dynamic> Function()>{
        'no deposit': booking,
        'a deposit and no proof': () => booking(deposit: 7500),
        // A proof on a booking with no deposit to pay is not a deposit.
        'a proof and no deposit': () => booking(proof: 'deposit/u1/a1.jpg'),
        'a deposit and an empty proof': () => booking(deposit: 7500, proof: ''),
      };
      alone.forEach((name, build) {
        test('$name: the refusal, and no more', () async {
          await notifier.notify(build(), MessageTemplate.bookingDeclined);
          expect(await bodies(), everyElement(declined));
        });
      });

      test('a deposit and a proof: where to turn, in the booking page’s own '
          'words', () async {
        await notifier.notify(
          booking(deposit: 7500, proof: 'deposit/u1/a1.jpg'),
          MessageTemplate.bookingDeclined,
        );
        expect(await bodies(), everyElement('$declined$seeTheSalon'));
        expect(pushes.sent.single.title, 'Réservation refusée');
      });

      test('only a refusal carries that sentence: a cancellation of the same '
          'booking does not', () async {
        await notifier.notify(
          booking(deposit: 7500, proof: 'deposit/u1/a1.jpg'),
          MessageTemplate.cancelled,
        );
        for (final body in await bodies()) {
          expect(body, isNot(contains('acompte')));
        }
        expect(
          (await outbox.list()).items.single['params'],
          isNot(contains(kDepositProofParam)),
        );
      });
    });

    test('the client attaches a proof: « Justificatif envoyé », and the salon '
        'has yet to check', () async {
      await notifier.notify(
        booking(deposit: 7500, proof: 'deposit/u1/a1.jpg'),
        MessageTemplate.depositReceived,
      );
      expect(
        await bodies(),
        everyElement(
          'Votre justificatif d’acompte de 7\u202f500 FCFA est transmis à '
          'Salon Excellence. Le salon confirmera après vérification.',
        ),
      );
      expect(pushes.sent.single.title, 'Justificatif envoyé');
      expect(
        (await feed.listForUser('u1')).single['title'],
        'Justificatif envoyé',
      );
    });

    // The denial again, on what leaves the notifier: every text that is
    // sent, every parameter filled, the booking with a deposit and a proof.
    // Titles included, which `renderTemplate` does not write.
    test('nothing a client is sent speaks of money received or given back: '
        'title and text, in the SMS, the push and « Actu »', () async {
      final sent = [
        for (final t in MessageTemplate.values)
          if (sentTemplates.contains(t.name)) t,
      ];
      expect(sent, hasLength(greaterThan(5)));
      for (final template in sent) {
        await notifier.notify(
          booking(deposit: 7500, proof: 'deposit/u1/a1.jpg'),
          template,
        );
      }
      final sms = (await outbox.list()).items;
      final lines = await feed.listForUser('u1');
      // Each one was really written, three times: a text that was held back
      // would pass a denial without being read.
      expect(sms, hasLength(sent.length));
      expect(pushes.sent, hasLength(sent.length));
      expect(lines, hasLength(sent.length));
      final written = [
        for (final m in sms) m['body'] as String,
        for (final p in pushes.sent) ...[p.title, p.body],
        for (final l in lines) ...[l['title'] as String, l['body'] as String],
      ];
      for (final text in written) {
        expect(text.toLowerCase(), isNot(contains('rembours')), reason: text);
        expect(text.toLowerCase(), isNot(contains('reçu')), reason: text);
      }
      // And each title is the table's.
      expect(pushes.sent.map((p) => p.title).toList(), [
        for (final t in sent) titles[t.name],
      ]);
      expect(lines.map((l) => l['title']).toSet(), titles.values.toSet());
    });

    group('an amount is written as the app writes it', () {
      final amounts = <num, String>{
        0: '0',
        999: '999',
        1000: '1\u202f000',
        7500: '7\u202f500',
        125000: '125\u202f000',
        1234567: '1\u202f234\u202f567',
        7499.6: '7\u202f500',
      };
      amounts.forEach((amount, written) {
        test('$amount → « $written FCFA »', () async {
          await notifier.notify(
            booking(deposit: amount, proof: 'deposit/u1/a1.jpg'),
            MessageTemplate.depositReceived,
          );
          expect(
            (await feed.listForUser('u1')).single['body'],
            contains(' de $written FCFA est transmis'),
          );
        });
      });

      // The app's own: `Formatters.formatCurrency` groups with U+202F, pinned
      // in `mobile/test/unit/formatters_test.dart`.
      test('the separator is the narrow no-break space U+202F, and only '
          'it', () async {
        await notifier.notify(
          booking(deposit: 1234567, proof: 'deposit/u1/a1.jpg'),
          MessageTemplate.depositReceived,
        );
        final body = (await feed.listForUser('u1')).single['body'] as String;
        final figure = RegExp(r'de (.+) FCFA').firstMatch(body)!.group(1)!;
        expect(figure.replaceAll(RegExp('[0-9]'), '').codeUnits, [
          0x202F,
          0x202F,
        ]);
      });
    });
  });
}
