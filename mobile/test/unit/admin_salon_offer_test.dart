import 'package:flutter_test/flutter_test.dart';
import 'package:myweli/models/admin_salon_offer.dart';
import 'package:myweli/models/admin_salon_validation.dart';
import 'package:myweli/models/salon_subscription.dart'
    show SalonOfferStatus, SalonTier;

import '../support/admin_salon_validation_fixtures.dart';

/// The console's reader of a salon's offer
/// (docs/design/admin-salon-page-offer-payment.md §5.2): no invented value.
void main() {
  AdminSalonOffer read(Map<String, dynamic> json) =>
      AdminSalonOffer.fromJson(json);

  test('each state the server sends is read as it is', () {
    for (final (json, status, unpublished) in [
      (trialOfferJson(), SalonOfferStatus.trial, false),
      (paidOfferJson(), SalonOfferStatus.paid, false),
      (graceOfferJson(), SalonOfferStatus.grace, false),
      (expiredOfferJson(), SalonOfferStatus.expired, false),
      (unpublishedOfferJson(), SalonOfferStatus.expired, true),
      (paidUnpublishedOfferJson(), SalonOfferStatus.paid, true),
    ]) {
      final o = read(json);
      expect(o.isReadable, isTrue);
      expect(o.tier, SalonTier.pro);
      expect(o.status, status);
      expect(o.unpublishedForBilling, unpublished);
      expect(o.trialEndsAt, DateTime.parse(json['trialEndsAt'] as String));
      expect(o.graceEndsAt, DateTime.parse(json['graceEndsAt'] as String));
      expect(
        o.nextPaymentFrom,
        DateTime.parse(json['nextPaymentFrom'] as String),
      );
    }
  });

  test('no payment yet: no date and no string', () {
    final o = read(trialOfferJson());
    expect((o.paidUntil, o.paidUntilRaw), (null, null));
  });

  test('the paid-until string is kept byte for byte', () {
    expect(read(microsecondOfferJson()).paidUntilRaw, kMicrosecondDate);
    // One no DateTime writes back the same way.
    const odd = '2027-06-30T18:45:12+00:00';
    expect(read(paidOfferJson(paidUntil: odd)).paidUntilRaw, odd);
  });

  test('an older server’s offer has no « next payment from »', () {
    final o = read(olderServerOfferJson());
    expect(o.nextPaymentFrom, isNull);
    expect(o.isReadable, isTrue);
  });

  test('an unknown status is unreadable, never « expired »', () {
    for (final status in <Object?>['paused', null, 3]) {
      final o = read(offerJson(status: status));
      expect(o.status, isNull);
      expect(o.isReadable, isFalse);
    }
  });

  test('an unknown tier is unknown, never « Pro »; the offer still '
      'reads', () {
    final o = read(offerJson(tier: 'platine'));
    expect(o.tier, isNull);
    expect(o.isReadable, isTrue);
  });

  test('a date that is not one is absent, never today; a paid-until that is '
      'not one is not « no payment »', () {
    final o = read(offerJson(trialEndsAt: 'bientôt', graceEndsAt: null));
    expect((o.trialEndsAt, o.graceEndsAt), (null, null));
    expect(o.isReadable, isTrue);
    expect(read(offerJson(paidUntil: 'bientôt')).isReadable, isFalse);
    expect(read(offerJson(paidUntil: 12)).isReadable, isFalse);
  });

  test('two dates are the same in the same millisecond, as the server '
      'compares them', () {
    const same = AdminSalonOffer.samePaidUntil;
    expect(same(null, null), isTrue);
    expect(same(null, kMicrosecondDate), isFalse);
    expect(same(kMicrosecondDate, null), isFalse);
    expect(same(kMicrosecondDate, '2027-06-30T18:45:12.301Z'), isTrue);
    expect(same(kMicrosecondDate, '2027-06-30T18:45:12.302Z'), isFalse);
  });

  test('the validation view reads its offer with it; none is null', () {
    expect(
      SalonValidationDetail.fromJson(
        detailJson(offer: unknownStatusOfferJson()),
      ).offer!.isReadable,
      isFalse,
    );
    expect(
      SalonValidationDetail.fromJson(detailJson(offer: null)).offer,
      isNull,
    );
  });
}
