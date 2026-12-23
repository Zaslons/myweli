import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:myweli/core/di/dependency_injection.dart';
import 'package:myweli/core/utils/message_templates.dart';
import 'package:myweli/models/app_notification.dart';
import 'package:myweli/models/messaging.dart';
import 'package:myweli/providers/messaging_provider.dart';
import 'package:myweli/services/mock/mock_messaging_service.dart';
import 'package:myweli/services/mock/mock_notification_service.dart';

void main() {
  group('renderTemplate', () {
    test('booking confirmation substitutes its params, and says nothing of a '
        'deposit', () {
      final body = renderTemplate(MessageTemplate.bookingConfirmed, const {
        'provider': 'Beauté Divine',
        'date': '23 juin',
        'time': '10:00',
        'deposit': '6 000 FCFA',
      });
      expect(body, contains('Beauté Divine'));
      expect(body, contains('23 juin'));
      expect(body, contains('10:00'));
      // Decision 421: a salon confirms a booking, not a payment.
      expect(body, isNot(contains('6 000 FCFA')));
      expect(body.toLowerCase(), isNot(contains('acompte')));
    });

    // The server's suite reads the same file
    // (backend/test/booking_notices_test.dart): the app's copy and the
    // server's texts cannot drift apart.
    group('the shared table '
        '(docs/design/fixtures/booking-notices.json)', () {
      final rows =
          ((jsonDecode(
                        File(
                          '../docs/design/fixtures/booking-notices.json',
                        ).readAsStringSync(),
                      )
                      as Map<String, dynamic>)['rows']
                  as List)
              .cast<Map<String, dynamic>>();

      test('holds every template — an emptied file, or a new template '
          'without its row, fails here', () {
        expect(rows.map((r) => r['template']).toSet(), {
          for (final t in MessageTemplate.values) t.name,
        });
      });

      for (final row in rows) {
        test('${row['template']} — ${row['case']}', () {
          final template = MessageTemplate.values.singleWhere(
            (t) => t.name == row['template'],
          );
          expect(
            renderTemplate(
              template,
              (row['params'] as Map<String, dynamic>).cast<String, String>(),
            ),
            // One row has a text of the app's own: the rebook reminder,
            // which no route sends.
            row['appText'] ?? row['text'],
          );
        });
      }

      // `everyElement`, not a list of one: the day the two rebook texts are
      // made the same, the `appText` goes and this stays green.
      test('the app’s copy differs from the server’s in the rebook reminder '
          'only', () {
        expect(
          rows.where((r) => r['appText'] != null).map((r) => r['template']),
          everyElement('rebookReminder'),
        );
      });

      // A title exists on the server only. The sample feed shows one, the
      // proof's, and it is read from the same table as the server's.
      test('the sample feed’s proof notice has the server’s title and the '
          'app’s text', () async {
        final titles =
            ((jsonDecode(
                          File(
                            '../docs/design/fixtures/booking-notices.json',
                          ).readAsStringSync(),
                        )
                        as Map<String, dynamic>)['titles']
                    as Map<String, dynamic>)
                .cast<String, String>();
        final feed = (await MockNotificationService().getNotifications()).data!;
        final proof = feed.singleWhere(
          (n) => n.type == AppNotificationType.depositReceived,
        );
        expect(proof.title, titles['depositReceived']);
        expect(
          proof.body,
          'Votre justificatif d’acompte de 6\u202f000 FCFA est transmis à '
          'Salon Excellence. Le salon confirmera après vérification.',
        );
      });
    });

    test('missing params render as empty, not an error', () {
      expect(
        () => renderTemplate(MessageTemplate.reminder24h, const {}),
        returnsNormally,
      );
    });
  });

  group('MockMessagingService', () {
    late MockMessagingService service;
    setUp(() => service = MockMessagingService());

    test('sends over WhatsApp and records to the outbox', () async {
      final res = await service.send(
        recipientPhone: '+2250701020305',
        template: MessageTemplate.bookingConfirmed,
        params: const {'provider': 'Salon X'},
      );
      expect(res.success, isTrue);
      expect(res.data!.channel, MessageChannel.whatsApp);
      expect(res.data!.status, DeliveryStatus.delivered);
      expect(res.data!.body, contains('Salon X'));

      final outbox = await service.getOutbox();
      expect(outbox.data, hasLength(1));
    });

    test('falls back to SMS when WhatsApp is unavailable', () async {
      final res = await service.send(
        recipientPhone: '+2250000000000', // ends in 0 → no WhatsApp
        template: MessageTemplate.bookingConfirmed,
      );
      expect(res.data!.channel, MessageChannel.sms);
    });

    test('rejects an empty recipient', () async {
      final res = await service.send(
        recipientPhone: '   ',
        template: MessageTemplate.bookingConfirmed,
      );
      expect(res.success, isFalse);
    });

    test('blocks promotional messages to opted-out recipients', () async {
      const phone = '+2250701020301';
      service.setOptedOut(phone, true);

      final promo = await service.send(
        recipientPhone: phone,
        template: MessageTemplate.rebookReminder,
      );
      expect(promo.success, isFalse);

      // Transactional still goes through despite the opt-out.
      final txn = await service.send(
        recipientPhone: phone,
        template: MessageTemplate.bookingConfirmed,
      );
      expect(txn.success, isTrue);
    });
  });

  group('MessagingProvider', () {
    setUpAll(() async {
      await initializeDateFormatting('fr_FR', null);
      serviceLocator.messagingService = MockMessagingService();
    });

    test('sendBookingConfirmation adds a confirmation to the outbox', () async {
      final provider = MessagingProvider();
      await provider.sendBookingConfirmation(
        recipientPhone: '+2250701020305',
        providerName: 'Beauté Divine',
        dateTime: DateTime(2026, 6, 23, 10),
        depositAmount: 6000,
      );
      expect(provider.outbox, isNotEmpty);
      expect(provider.outbox.last.template, MessageTemplate.bookingConfirmed);
    });

    test('the confirmation renders the SALON wall-clock, and its amount is '
        'passed in FCFA for XAF (multi-pays MP2)', () async {
      final provider = MessagingProvider();
      await provider.sendBookingConfirmation(
        recipientPhone: '+2410701020305',
        providerName: 'Institut Libreville',
        dateTime: DateTime.utc(2026, 6, 23, 9), // = 10:00 in Libreville
        depositAmount: 6000,
        tz: 'Africa/Libreville',
        currency: 'XAF',
      );
      final sent = provider.outbox.last;
      expect(sent.body, contains('10:00')); // salon wall-clock, not 09:00Z
      // Decision 421: the confirmation says nothing of a deposit. The amount
      // is still passed, in the salon's currency: XAF reads FCFA.
      expect(sent.body, isNot(contains('FCFA')));
      expect(sent.params['deposit'], contains('FCFA'));
      expect(sent.params['deposit'], isNot(contains('XAF')));
    });
  });
}
