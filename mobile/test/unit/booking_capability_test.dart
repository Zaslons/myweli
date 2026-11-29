import 'package:flutter_test/flutter_test.dart';
import 'package:myweli/core/utils/booking_capability.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/models/service.dart';
import 'package:myweli/services/mock/mock_data.dart';

Service _s(String id, {List<String> artists = const [], bool active = true}) =>
    Service(
      id: id,
      providerId: const SalonId('s1'),
      name: id,
      description: '',
      price: 1000,
      durationMinutes: 30,
      artistIds: artists,
      active: active,
    );

/// The capability rule (salon-team-and-reviews.md §2.2, §2.4, §5): one rule,
/// the website's and the server's, now shared by the hub and the salon page.
void main() {
  final all = [
    _s('tous'), // unrestricted
    _s('awa', artists: ['a']),
    _s('bintou', artists: ['b']),
    _s('both', artists: ['a', 'b']),
  ];

  group('artistCanDoServices', () {
    test('nothing selected → capable', () {
      expect(artistCanDoServices(all, 'a', const []), isTrue);
    });
    test(
      'listed on every selected service → capable; on one missing → not',
      () {
        expect(artistCanDoServices(all, 'a', ['awa', 'both']), isTrue);
        expect(artistCanDoServices(all, 'a', ['bintou']), isFalse);
        expect(artistCanDoServices(all, 'a', ['awa', 'bintou']), isFalse);
      },
    );
    test('the recorded leniency: one unrestricted service accepts anyone', () {
      // §13: the server's rule too (slot_service.dart). Held here so a change
      // to it is a decision, not an accident.
      expect(artistCanDoServices(all, 'a', ['tous', 'bintou']), isTrue);
    });
    test(
      'an unknown id in the selection is ignored, as the hub ignores it',
      () {
        expect(artistCanDoServices(all, 'a', ['gone']), isTrue);
      },
    );
  });

  group('artistDoesAnyService — a team row\'s « Réserver »', () {
    test(
      'a person on one service, or with any unrestricted one, does some',
      () {
        expect(artistDoesAnyService(all, 'b'), isTrue);
        expect(
          artistDoesAnyService([
            _s('awa', artists: ['a']),
          ], 'b'),
          isFalse,
          reason: 'every service names its people, and not this one',
        );
        expect(artistDoesAnyService([_s('tous')], 'z'), isTrue);
        expect(artistDoesAnyService(const [], 'a'), isFalse);
      },
    );
  });

  test('Provider.activeServices drops the inactive ones', () {
    final p = MockData.providers.first.copyWith(
      services: [_s('on'), _s('off', active: false)],
    );
    expect(p.activeServices.map((s) => s.id), ['on']);
    // A person only on the inactive service does nothing bookable.
    expect(
      artistDoesAnyService([
        ...p.activeServices.map((s) => s.copyWith(artistIds: ['x'])),
      ], 'y'),
      isFalse,
    );
  });
}
