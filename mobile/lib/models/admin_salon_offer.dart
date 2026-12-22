import 'package:equatable/equatable.dart';

import 'salon_subscription.dart' show SalonOfferStatus, SalonTier;

/// Why « Marquer payé » cannot apply to a salon, first reason first
/// (docs/design/admin-salon-page-offer-payment.md §2.8). Worded by
/// `OfferLabels.paymentBlocked`.
enum AdminPaymentBlock {
  /// The offer is being read: disabled, with no sentence.
  reading,

  /// The offer's read failed.
  readFailed,

  /// The server has no validation view, or an offer without
  /// `nextPaymentFrom`: it would record by an older rule, with no guard.
  olderServer,

  /// The offer holds something this build cannot read.
  unreadable,

  /// The salon has no offer yet (decision 362).
  noOffer,

  /// No offer, and no active owner either.
  noOfferNoOwner,

  /// The salon of the stores' review account.
  reviewAccount,

  /// The salon has no active owner.
  noOwner,
}

/// A salon's offer as the admin console reads it
/// (docs/design/admin-salon-page-offer-payment.md §3.3, §5.2): the `offer` of
/// `GET /admin/salons/{id}/validation`, and the answer of a payment.
///
/// **No value is invented.** The Pro app's reader (`SalonSubscription`) fills
/// what it cannot read with « Pro », « expired » and today's date; here a tier
/// or a date that cannot be read is null, and a status this build does not
/// know makes the offer [isReadable] false, never « expired ».
class AdminSalonOffer extends Equatable {
  const AdminSalonOffer({
    required this.unpublishedForBilling,
    this.tier,
    this.status,
    this.trialEndsAt,
    this.paidUntil,
    this.paidUntilRaw,
    this.graceEndsAt,
    this.nextPaymentFrom,
  });

  /// Null for a tier this build does not know: « — ».
  final SalonTier? tier;

  /// Null for a status this build does not know.
  final SalonOfferStatus? status;

  final DateTime? trialEndsAt;

  /// Null when no payment is recorded — or, on an offer that is not
  /// [isReadable], when the date sent is not one.
  final DateTime? paidUntil;

  /// [paidUntil] exactly as the server wrote it, microseconds included: what
  /// a payment sends back as `expectedPaidUntil`. A browser's date holds
  /// milliseconds only, so it is never rebuilt from [paidUntil].
  final String? paidUntilRaw;

  final DateTime? graceEndsAt;

  /// The salon is still marked unpublished for non-payment, whatever its
  /// [status].
  final bool unpublishedForBilling;

  /// From when a payment recorded at the moment of the read would count.
  /// Null from a server that does not send it.
  final DateTime? nextPaymentFrom;

  /// False when the status is unknown, or when a paid-until date was sent
  /// that is not a date: reading that one as « no payment » would be false.
  bool get isReadable =>
      status != null && (paidUntilRaw == null || paidUntil != null);

  factory AdminSalonOffer.fromJson(Map<String, dynamic> json) {
    final paid = json['paidUntil'];
    return AdminSalonOffer(
      tier: _named(SalonTier.values, json['tier']),
      status: _named(SalonOfferStatus.values, json['status']),
      trialEndsAt: _instant(json['trialEndsAt']),
      paidUntil: _instant(paid),
      paidUntilRaw: paid == null ? null : '$paid',
      graceEndsAt: _instant(json['graceEndsAt']),
      unpublishedForBilling: json['unpublishedForBilling'] == true,
      nextPaymentFrom: _instant(json['nextPaymentFrom']),
    );
  }

  /// Whether two paid-until strings are the same date, by the server's own
  /// rule: the same millisecond (§3.1). Two nulls are « no payment » twice.
  static bool samePaidUntil(String? a, String? b) {
    if (a == b) return true;
    final x = _instant(a);
    final y = _instant(b);
    return x != null &&
        y != null &&
        x.millisecondsSinceEpoch == y.millisecondsSinceEpoch;
  }

  static T? _named<T extends Enum>(List<T> values, Object? raw) {
    for (final v in values) {
      if (v.name == raw) return v;
    }
    return null;
  }

  static DateTime? _instant(Object? raw) =>
      raw is String ? DateTime.tryParse(raw) : null;

  @override
  List<Object?> get props => [
    tier,
    status,
    trialEndsAt,
    paidUntil,
    paidUntilRaw,
    graceEndsAt,
    unpublishedForBilling,
    nextPaymentFrom,
  ];
}
