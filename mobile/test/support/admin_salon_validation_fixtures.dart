/// The B0.18 admin routes' bodies, as the backend builds them
/// (`SalonValidationService.queue` / `.detail`, salon_validation_dto.dart) —
/// for the console's service and provider tests.
library;

Map<String, dynamic> validationJson({
  String state = 'pending',
  bool wentLive = false,
  String? decidedAt,
  Map<String, dynamic>? refusal,
}) => {
  'state': state,
  'submittedAt': '2026-11-12T09:00:00.000Z',
  'decidedAt': ?decidedAt,
  'wentLive': wentLive,
  'refusal': ?refusal,
};

Map<String, dynamic> queueItem({
  String id = 'provider_1',
  String name = 'Beauté Divine',
  String state = 'pending',
  bool wentLive = false,
}) => {
  'providerId': id,
  'name': name,
  'commune': 'Cocody',
  'city': 'Abidjan',
  'countryCode': 'CI',
  'salonStatus': 'draft',
  'validation': validationJson(state: state, wentLive: wentLive),
  'ownerContact': 'awa@example.com',
  'kycDocCount': 0,
};

Map<String, dynamic> queuePage({
  int total = 1,
  int page = 1,
  List<Map<String, dynamic>>? items,
}) => {
  'items': items ?? [queueItem()],
  'page': page,
  'pageSize': 50,
  'total': total,
};

/// The marker for « the usual offer »: [trialOfferJson]. `offer: null` is
/// another answer: the salon has no offer.
const Object kUsualOffer = _UsualOffer();

class _UsualOffer {
  const _UsualOffer();
}

/// The server's now in the offers below, where paid months would count from
/// it (grace, expired).
const kOfferNow = '2026-12-22T09:00:00.000Z';

/// The offer object, key by key as `SalonSubscriptionService._derive` builds
/// it (docs/design/admin-salon-page-offer-payment.md §3.3). One builder per
/// state follows; « none » is `offer: null`.
Map<String, dynamic> offerJson({
  Object? tier = 'pro',
  Object? status = 'trial',
  Object? trialEndsAt = '2027-02-10T00:00:00.000Z',
  Object? paidUntil,
  Object? graceEndsAt = '2027-02-17T00:00:00.000Z',
  bool unpublishedForBilling = false,
  Object? nextPaymentFrom = '2027-02-10T00:00:00.000Z',
}) => {
  'tier': tier,
  'status': status,
  'trialEndsAt': trialEndsAt,
  'paidUntil': paidUntil,
  'graceEndsAt': graceEndsAt,
  'unpublishedForBilling': unpublishedForBilling,
  'seats': {'cap': 5, 'used': 1},
  'nextPaymentFrom': nextPaymentFrom,
};

/// In its free trial, never paid: paid months count from the trial's end.
Map<String, dynamic> trialOfferJson() => offerJson();

/// Paid until [paidUntil], past the trial: paid months count from there.
/// Also what a payment answers.
Map<String, dynamic> paidOfferJson({
  String paidUntil = '2027-06-30T00:00:00.000Z',
  bool unpublishedForBilling = false,
}) => offerJson(
  status: 'paid',
  paidUntil: paidUntil,
  graceEndsAt: '2027-07-07T00:00:00.000Z',
  unpublishedForBilling: unpublishedForBilling,
  nextPaymentFrom: paidUntil,
);

/// The trial ended three days ago: paid months count from the server's now.
Map<String, dynamic> graceOfferJson() => offerJson(
  status: 'grace',
  trialEndsAt: '2026-12-19T00:00:00.000Z',
  graceEndsAt: '2026-12-26T00:00:00.000Z',
  nextPaymentFrom: kOfferNow,
);

/// The trial and its grace are over, and nobody paid.
Map<String, dynamic> expiredOfferJson({bool unpublishedForBilling = false}) =>
    offerJson(
      status: 'expired',
      trialEndsAt: '2026-11-01T00:00:00.000Z',
      graceEndsAt: '2026-11-08T00:00:00.000Z',
      unpublishedForBilling: unpublishedForBilling,
      nextPaymentFrom: kOfferNow,
    );

/// Expired, and the salon was unpublished for it.
Map<String, dynamic> unpublishedOfferJson() =>
    expiredOfferJson(unpublishedForBilling: true);

/// Paid, and the salon still carries the unpublished mark.
Map<String, dynamic> paidUnpublishedOfferJson() =>
    paidOfferJson(unpublishedForBilling: true);

/// What a server from before `nextPaymentFrom` sends: no such key.
Map<String, dynamic> olderServerOfferJson() =>
    offerJson()..remove('nextPaymentFrom');

/// A paid-until date with microseconds, as the database keeps it: a browser's
/// date would lose the last three digits.
const kMicrosecondDate = '2027-06-30T18:45:12.301457Z';
Map<String, dynamic> microsecondOfferJson() =>
    paidOfferJson(paidUntil: kMicrosecondDate);

/// A status a newer server could send.
Map<String, dynamic> unknownStatusOfferJson() => offerJson(status: 'paused');

/// [owner] is laid over the default owner (one key changed, the rest kept);
/// [noOwner] answers `owner: null`, a salon with no active owner. [offer] is
/// one of the builders above, or null for a salon with no offer.
Map<String, dynamic> detailJson({
  String id = 'provider_1',
  String name = 'Beauté Divine',
  String salonStatus = 'draft',
  Map<String, dynamic>? validation,
  bool neverAsked = false,
  Map<String, dynamic>? owner,
  bool noOwner = false,
  Object? offer = kUsualOffer,
}) => {
  'salon': {
    'id': id,
    'name': name,
    'category': 'coiffure',
    'description': 'Tresses et soins',
    'status': salonStatus,
    'imageUrls': [
      'https://cdn.myweli.com/a.jpg',
      'https://cdn.myweli.com/b.jpg',
      'https://cdn.myweli.com/c.jpg',
    ],
    'logoUrl': null,
    'services': [
      {
        'id': 's1',
        'name': 'Tresses',
        'price': 15000,
        'priceMax': 25000,
        'durationMinutes': 120,
        'active': true,
      },
      {
        'id': 's2',
        'name': 'Brushing',
        'price': 5000,
        'durationMinutes': 45,
        'active': false,
      },
    ],
    'availability': {
      'providerId': id,
      'weeklySchedule': {
        '0': [
          {
            'startTime': '2024-01-01T09:00:00.000',
            'endTime': '2024-01-01T18:00:00.000',
            'isAvailable': true,
          },
        ],
        '6': <Map<String, dynamic>>[],
      },
      'blockedDates': <String>[],
      'bufferMinutes': 0,
    },
    'address': 'Rue des Jardins',
    'commune': 'Cocody',
    'city': 'Abidjan',
    'areaId': 'ci-abidjan-cocody',
    'countryCode': 'CI',
    'timezone': 'Africa/Abidjan',
    'currency': 'XOF',
    'latitude': 5.36,
    'longitude': -3.99,
    'phoneNumber': '+2250707070707',
    'whatsapp': null,
  },
  'offer': identical(offer, kUsualOffer) ? trialOfferJson() : offer,
  'owner': noOwner
      ? null
      : {
          'accountId': 'acc_1',
          'name': 'Awa Koné',
          'businessName': 'Beauté Divine',
          'email': 'awa@example.com',
          'phone': '+2250707070707',
          'contact': 'awa@example.com',
          'createdAt': '2026-10-31T09:00:00.000Z',
          'accountAgeDays': 12,
          'kycStatus': 'pending',
          'kycDocCount': 0,
          'otherSalons': [
            {'id': 'provider_2', 'name': 'Beauté Divine 2', 'status': 'draft'},
          ],
          // B20.1's backend (admin-salons-list-owner.md §3.2): additive.
          'reviewAccount': false,
          ...?owner,
        },
  'validation': neverAsked
      ? null
      : (validation ?? {...validationJson(), 'decidedBy': null}),
  'events': neverAsked
      ? <Map<String, dynamic>>[]
      : [
          {
            'kind': 'submitted',
            'at': '2026-11-12T09:00:00.000Z',
            'by': null,
            'refusalCode': null,
            'refusalNote': null,
          },
        ],
};
