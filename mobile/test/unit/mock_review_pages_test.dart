import 'package:flutter_test/flutter_test.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/services/mock/mock_data.dart';
import 'package:myweli/services/mock/mock_review_service.dart';

/// The mock's public review list (salon-team-and-reviews.md §5): shaped like
/// A5-api's, and reconciled by one rule — the screen never contradicts the
/// page (« 120 avis » lists 120, with the salon's average).
void main() {
  final service = MockReviewService();
  final salon = MockData.providers.firstWhere((p) => p.id == 'provider1');

  test(
    'the seeded count is the total, and the listed reviews come first',
    () async {
      final res = await service.getProviderReviews(salon.id);
      final page = res.data!;
      expect(page.total, salon.reviewCount, reason: '« Voir les 120 avis »');
      expect(page.items, hasLength(20));
      expect(page.hasMore, isTrue);
      final listed = MockData.reviews
          .where((r) => r.providerId == salon.id)
          .length;
      expect(
        page.items.take(listed).every((r) => !r.id.contains('_seed_')),
        isTrue,
        reason: 'the reviews the salon page shows are the newest',
      );
    },
  );

  test('every page newest first, then by id, and no review twice', () async {
    final all = [
      for (var p = 1; p <= 7; p++)
        ...(await service.getProviderReviews(salon.id, page: p)).data!.items,
    ];
    expect(all, hasLength(salon.reviewCount));
    expect(all.map((r) => r.id).toSet(), hasLength(all.length));
    for (var i = 1; i < all.length; i++) {
      final a = all[i - 1], b = all[i];
      final order = b.createdAt.compareTo(a.createdAt);
      expect(order <= 0, isTrue, reason: 'newest first at $i');
      if (order == 0) expect(b.id.compareTo(a.id) < 0, isTrue);
    }
  });

  test('the summary is the whole salon\'s, at the seeded average', () async {
    final s = (await service.getProviderReviews(salon.id, page: 3)).data!;
    expect(s.summary!.count, salon.reviewCount);
    expect(s.summary!.average, salon.rating);
    final split = s.summary!.distribution.values.fold<int>(0, (a, b) => a + b);
    expect(split, salon.reviewCount);
  });

  test('page size clamped as the server clamps it', () async {
    final page = (await service.getProviderReviews(
      salon.id,
      pageSize: 500,
    )).data!;
    expect(page.pageSize, 50);
    expect(page.items, hasLength(50));
  });

  test('an unknown salon: not_found; failPages: no connection', () async {
    final gone = await service.getProviderReviews(const SalonId('nope'));
    expect(gone.code, 'not_found');
    final down = await MockReviewService(
      failPages: true,
    ).getProviderReviews(salon.id);
    expect(down.code, 'network');
  });
}
