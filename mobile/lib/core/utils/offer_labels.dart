import '../../models/admin_salon_offer.dart';
import '../../models/salon_subscription.dart'
    show SalonOfferStatus, salonTierLabel;
import 'app_clock.dart';
import 'formatters.dart';
import 'salon_time.dart';

/// Why paid months start where they start (§2.7 step 2).
enum PaymentStartReason { trialEnd, paidPeriod, today }

/// From when a payment recorded now counts, and why.
typedef PaymentStart = ({DateTime from, PaymentStartReason reason});

/// The admin console's words for a salon's offer, and the date a payment
/// would produce (docs/design/admin-salon-page-offer-payment.md §2.3, §2.7,
/// §2.8). The salon's page and the request's page word an offer with
/// [sentence], so the two cannot differ.
///
/// Every date is written « 12 nov. 2026 » in the salon's own time zone, `tz`;
/// none, or an unknown one, reads in Abidjan's.
class OfferLabels {
  OfferLabels._();

  static const none = 'Aucune offre : l’essai démarrera à la validation';
  static const unreadable = 'Offre illisible par cette version de la console.';

  /// Added to any status: a salon can be paid and still offline.
  static const unpublishedSuffix = ' · salon dépublié pour impayé';

  static const trialEnd = 'Fin de l’essai';
  static const paidUntil = 'Payé jusqu’au';
  static const graceEnd = 'Fin de la période de grâce';
  static const noPayment = 'Aucun paiement enregistré';

  static const _unknown = '—';

  /// A date, in the salon's time.
  static String date(DateTime d, {String? tz}) =>
      Formatters.formatDateCompact(toSalonTime(d, tz: tz));

  /// The offer in one sentence. A date the server did not send is left out,
  /// never replaced.
  static String sentence(AdminSalonOffer? offer, {String? tz}) {
    if (offer == null) return none;
    final status = offer.status;
    if (status == null || !offer.isReadable) return unreadable;
    final tier = offer.tier;
    final name = tier == null ? _unknown : salonTierLabel(tier);
    String until(DateTime? d) =>
        d == null ? '' : ' · jusqu’au ${date(d, tz: tz)}';
    final said = switch (status) {
      SalonOfferStatus.trial =>
        'Essai gratuit · $name${until(offer.trialEndsAt)}',
      SalonOfferStatus.paid => 'Offre $name active${until(offer.paidUntil)}',
      SalonOfferStatus.grace =>
        'Période de grâce · $name${until(offer.graceEndsAt)}',
      SalonOfferStatus.expired => 'Offre expirée',
    };
    return offer.unpublishedForBilling ? '$said$unpublishedSuffix' : said;
  }

  /// « Payé jusqu’au »'s value: the date, or [noPayment].
  static String paidUntilValue(AdminSalonOffer offer, {String? tz}) {
    final d = offer.paidUntil;
    if (d != null) return date(d, tz: tz);
    return offer.paidUntilRaw == null ? noPayment : _unknown;
  }

  /// The card's three rows, label then value, shown whenever there is an
  /// offer: a date that has passed stays on the page.
  static List<(String, String)> rows(AdminSalonOffer offer, {String? tz}) {
    String value(DateTime? d) => d == null ? _unknown : date(d, tz: tz);
    return [
      (trialEnd, value(offer.trialEndsAt)),
      (paidUntil, paidUntilValue(offer, tz: tz)),
      (graceEnd, value(offer.graceEndsAt)),
    ];
  }

  // --- a payment's dates (§2.7, §3.2, §5.2) ---------------------------------

  /// From when a payment recorded now counts: the later of the server's
  /// `nextPaymentFrom` and this clock, since a « now » the server sent is
  /// already past when it is read. Null without `nextPaymentFrom` (an older
  /// server): the rule is the server's, and is not computed here.
  ///
  /// The reason is told by comparing instants; when the trial's end and the
  /// paid-until date are the same one, the paid period is named.
  static PaymentStart? paymentStart(AdminSalonOffer offer, {DateTime? now}) {
    final server = offer.nextPaymentFrom?.toUtc();
    if (server == null) return null;
    final clock = (now ?? AppClock.now()).toUtc();
    final from = clock.isAfter(server) ? clock : server;
    bool isFrom(DateTime? d) => d != null && d.isAtSameMomentAs(from);
    return (
      from: from,
      reason: isFrom(offer.paidUntil)
          ? PaymentStartReason.paidPeriod
          : isFrom(offer.trialEndsAt)
          ? PaymentStartReason.trialEnd
          : PaymentStartReason.today,
    );
  }

  /// The paid-until date [months] produce from [from]: a « mois » is 30 days,
  /// as the server counts (docs/design/fixtures/subscription-paid-until.json
  /// pins both).
  static DateTime paidUntilAfter(DateTime from, int months) =>
      from.toUtc().add(Duration(days: 30 * months));

  /// « 23 févr. 2027, fin de l’essai gratuit ».
  static String paymentStartSentence(PaymentStart start, {String? tz}) {
    final why = switch (start.reason) {
      PaymentStartReason.trialEnd => 'fin de l’essai gratuit',
      PaymentStartReason.paidPeriod => 'fin de la période déjà payée',
      PaymentStartReason.today => 'aujourd’hui',
    };
    return '${date(start.from, tz: tz)}, $why';
  }

  /// Why « Marquer payé » is disabled; null while the offer is being read.
  static String? paymentBlocked(AdminPaymentBlock block) => switch (block) {
    AdminPaymentBlock.reading => null,
    AdminPaymentBlock.readFailed =>
      'Offre non chargée : aucun paiement ne peut être enregistré.',
    AdminPaymentBlock.olderServer =>
      'Le serveur ne gère pas encore l’enregistrement des paiements depuis '
          'cette page.',
    AdminPaymentBlock.unreadable => unreadable,
    AdminPaymentBlock.noOffer =>
      'Ce salon n’a pas encore d’offre : son essai démarrera quand MyWeli '
          'validera sa mise en ligne.',
    AdminPaymentBlock.noOfferNoOwner =>
      'Ce salon n’a ni offre ni propriétaire : aucun paiement à enregistrer.',
    AdminPaymentBlock.reviewAccount =>
      'Salon du compte de revue des stores : aucun paiement à enregistrer.',
    AdminPaymentBlock.noOwner =>
      'Ce salon n’a pas de propriétaire : aucun paiement à enregistrer.',
  };
}
