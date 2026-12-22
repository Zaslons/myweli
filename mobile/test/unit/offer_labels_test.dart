import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:myweli/core/utils/offer_labels.dart';
import 'package:myweli/models/admin_salon_offer.dart';

import '../support/admin_salon_validation_fixtures.dart';
import '../support/frozen_clock.dart';

/// The words for a salon's offer, and the date a payment would produce
/// (docs/design/admin-salon-page-offer-payment.md §2.3, §2.7, §2.8).
void main() {
  setUpAll(initializeDateFormatting);

  AdminSalonOffer read(Map<String, dynamic> json) =>
      AdminSalonOffer.fromJson(json);

  group('the sentence', () {
    for (final (what, json, sentence) in [
      ('none', null, 'Aucune offre : l’essai démarrera à la validation'),
      (
        'trial',
        trialOfferJson(),
        'Essai gratuit · Pro · jusqu’au 10 févr. 2027',
      ),
      ('paid', paidOfferJson(), 'Offre Pro active · jusqu’au 30 juin 2027'),
      (
        'grace',
        graceOfferJson(),
        'Période de grâce · Pro · jusqu’au 26 déc. 2026',
      ),
      ('expired', expiredOfferJson(), 'Offre expirée'),
      (
        'expired, unpublished',
        unpublishedOfferJson(),
        'Offre expirée · salon dépublié pour impayé',
      ),
      (
        'paid, unpublished',
        paidUnpublishedOfferJson(),
        'Offre Pro active · jusqu’au 30 juin 2027 · salon dépublié pour impayé',
      ),
      (
        'an unknown status',
        unknownStatusOfferJson(),
        'Offre illisible par cette version de la console.',
      ),
      (
        'an unknown tier',
        offerJson(tier: 'platine'),
        'Essai gratuit · — · jusqu’au 10 févr. 2027',
      ),
      (
        'a trial with no date',
        offerJson(trialEndsAt: null),
        'Essai gratuit · Pro',
      ),
    ]) {
      test(what, () {
        expect(
          OfferLabels.sentence(json == null ? null : read(json)),
          sentence,
        );
      });
    }

    test('its date is the salon’s day, not Abidjan’s', () {
      final o = read(offerJson(trialEndsAt: '2027-02-10T23:30:00.000Z'));
      expect(OfferLabels.sentence(o), endsWith('10 févr. 2027'));
      expect(
        OfferLabels.sentence(o, tz: 'Africa/Libreville'),
        endsWith('11 févr. 2027'),
      );
    });
  });

  test('the rows: three dates, passed or not', () {
    expect(OfferLabels.rows(read(expiredOfferJson())), [
      ('Fin de l’essai', '1 nov. 2026'),
      ('Payé jusqu’au', 'Aucun paiement enregistré'),
      ('Fin de la période de grâce', '8 nov. 2026'),
    ]);
    expect(OfferLabels.rows(read(paidOfferJson()))[1], (
      'Payé jusqu’au',
      '30 juin 2027',
    ));
    expect(
      OfferLabels.rows(
        read(offerJson(trialEndsAt: null, paidUntil: 'x')),
      ).map((r) => r.$2),
      ['—', '—', '17 févr. 2027'],
    );
  });

  group('where paid months start, and why', () {
    final now = DateTime.utc(2026, 12, 22, 9);

    test('the trial’s end', () {
      final s = OfferLabels.paymentStart(read(trialOfferJson()), now: now)!;
      expect(s.from, DateTime.utc(2027, 2, 10));
      expect(
        OfferLabels.paymentStartSentence(s),
        '10 févr. 2027, fin de l’essai gratuit',
      );
    });

    test('the end of the period already paid — named too when the trial '
        'ends at that instant', () {
      final s = OfferLabels.paymentStart(read(paidOfferJson()), now: now)!;
      expect(
        OfferLabels.paymentStartSentence(s),
        '30 juin 2027, fin de la période déjà payée',
      );
      final both = OfferLabels.paymentStart(
        read(offerJson(paidUntil: '2027-02-10T00:00:00.000Z')),
        now: now,
      )!;
      expect(both.reason, PaymentStartReason.paidPeriod);
    });

    test('today: the server’s now, or this clock when it is later', () {
      final server = OfferLabels.paymentStart(
        read(graceOfferJson()),
        now: now.subtract(const Duration(minutes: 1)),
      )!;
      expect(server.from, DateTime.parse(kOfferNow));
      expect(
        OfferLabels.paymentStartSentence(server),
        '22 déc. 2026, aujourd’hui',
      );

      final later = DateTime.utc(2027, 2, 12, 8);
      final clock = OfferLabels.paymentStart(
        read(trialOfferJson()),
        now: later,
      )!;
      expect(clock, (from: later, reason: PaymentStartReason.today));
    });

    test('this clock is the app’s', () {
      final later = DateTime.utc(2028);
      freezeClock(later);
      expect(OfferLabels.paymentStart(read(paidOfferJson()))!.from, later);
    });

    test('an older server’s offer: nothing is computed', () {
      expect(OfferLabels.paymentStart(read(olderServerOfferJson())), isNull);
    });
  });

  // The backend's salon_subscription_test.dart reads the same file.
  group('the shared table (subscription-paid-until.json)', () {
    final table =
        jsonDecode(
              File(
                '../docs/design/fixtures/subscription-paid-until.json',
              ).readAsStringSync(),
            )
            as Map<String, dynamic>;
    final rows = (table['rows'] as List).cast<Map<String, dynamic>>();

    test('holds every duration the console offers — an emptied file cannot '
        'pass', () {
      expect(rows.length, greaterThanOrEqualTo(8));
      expect(rows.map((r) => r['months']), containsAll([1, 3, 6, 12]));
    });

    for (final r in rows) {
      final from = r['nextPaymentFrom'] as String;
      final months = r['months'] as int;
      test('$from + $months → ${r['paidUntil']}', () {
        final start = OfferLabels.paymentStart(
          read(offerJson(nextPaymentFrom: from)),
          now: DateTime.utc(2026, 12, 22),
        )!;
        expect(
          OfferLabels.paidUntilAfter(start.from, months).toIso8601String(),
          r['paidUntil'],
        );
      });
    }
  });

  test('why « Marquer payé » is disabled, in words; none while reading', () {
    expect(
      {
        for (final b in AdminPaymentBlock.values)
          b: OfferLabels.paymentBlocked(b),
      },
      {
        AdminPaymentBlock.reading: null,
        AdminPaymentBlock.readFailed:
            'Offre non chargée : aucun paiement ne peut être enregistré.',
        AdminPaymentBlock.olderServer:
            'Le serveur ne gère pas encore l’enregistrement des paiements '
            'depuis cette page.',
        AdminPaymentBlock.unreadable:
            'Offre illisible par cette version de la console.',
        AdminPaymentBlock.noOffer:
            'Ce salon n’a pas encore d’offre : son essai démarrera quand '
            'MyWeli validera sa mise en ligne.',
        AdminPaymentBlock.noOfferNoOwner:
            'Ce salon n’a ni offre ni propriétaire : aucun paiement à '
            'enregistrer.',
        AdminPaymentBlock.reviewAccount:
            'Salon du compte de revue des stores : aucun paiement à '
            'enregistrer.',
        AdminPaymentBlock.noOwner:
            'Ce salon n’a pas de propriétaire : aucun paiement à enregistrer.',
      },
    );
  });
}
