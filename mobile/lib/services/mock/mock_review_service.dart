import '../../core/constants/app_constants.dart';
import '../../core/constants/failure_messages.dart';
import '../../core/utils/salon_figures.dart';
import '../../core/utils/salon_id.dart';
import '../../models/api_response.dart';
import '../../models/provider.dart';
import '../../models/review.dart';
import '../../models/review_page.dart';
import '../../models/review_summary.dart';
import '../interfaces/review_service_interface.dart';
import 'mock_data.dart';

class MockReviewService implements ReviewServiceInterface {
  /// [failPages]: every page of a salon's reviews answers « Pas de connexion »,
  /// for the reviews screen's failure states.
  MockReviewService({this.failPages = false});

  final bool failPages;

  /// Stores the review the way the server does — one per appointment, and
  /// the salon's figures moved with the write
  /// (docs/design/consumer-reviews.md §3).
  ///
  /// It used to append the review to `MockData.providers[i].reviews`, which
  /// nothing reads back: `MockProviderService.getProviderById` rebuilds a
  /// salon's reviews from [MockData.reviews] and returns the salon's own
  /// `rating`/`reviewCount`. So any read after a submit erased the review and
  /// restored the old figures — and the app now re-reads the salon right
  /// after « Publier » (`ProviderProvider.rereadSalonAfterReview`).
  @override
  Future<ApiResponse<Review>> submitReview(Review review) async {
    await Future.delayed(AppConstants.mockDelay);

    if (review.rating < 1 || review.rating > 5) {
      return ApiResponse.error('Note invalide');
    }

    // Upsert on the appointment, like `ON CONFLICT (appointment_id)`. A
    // review that names none (the server refuses those; some fixtures send
    // them) is simply stored.
    final visit = review.appointmentId;
    final stored = visit.isEmpty
        ? -1
        : MockData.reviews.indexWhere((r) => r.appointmentId == visit);
    final replaced = stored == -1 ? null : MockData.reviews.removeAt(stored);
    MockData.reviews.add(review);

    // The seeded figures stand for reviews the mock list does not hold
    // (« 120 avis », three listed), so they are MOVED by this write — one
    // more for a new visit, none for a visit reviewed again — rather than
    // recounted from the list. No seeded figure changes until someone posts.
    final index = MockData.providers.indexWhere(
      (p) => p.id == review.providerId,
    );
    if (index != -1) {
      final provider = MockData.providers[index];
      final figures = figuresAfterReview(
        rating: provider.rating,
        reviewCount: provider.reviewCount,
        stars: review.rating,
        replacedStars: replaced?.rating,
      );
      MockData.providers[index] = provider.copyWith(
        rating: figures.rating,
        reviewCount: figures.reviewCount,
      );
    }
    return ApiResponse.success(review, message: 'Avis publié');
  }

  /// `GET /providers/{id}/reviews` as A5-api answers it
  /// (docs/design/salon-team-and-reviews.md §3, §5): newest first, then by
  /// id; the page and its size clamped as the server clamps them; `total`
  /// and `summary` over the whole salon; an unknown salon `not_found`.
  ///
  /// **One rule reconciles the mock: the screen never contradicts the page.**
  /// A seeded salon's figures stand for reviews [MockData.reviews] does not
  /// hold (« 120 avis », three listed). So its missing reviews are made here,
  /// older than the listed ones and with its average, and only here: the salon
  /// read still embeds the listed ones alone, so its page is unchanged.
  @override
  Future<ApiResponse<ReviewPage>> getProviderReviews(
    SalonId providerId, {
    int page = 1,
    int pageSize = 20,
  }) async {
    await Future.delayed(AppConstants.mockDelay);
    if (failPages) {
      return ApiResponse.error(kNoConnectionMessage, code: 'network');
    }
    final salon = MockData.providers.where((p) => p.id == providerId);
    if (salon.isEmpty) {
      return ApiResponse.error(kGenericErrorMessage, code: 'not_found');
    }
    final all = mockSalonReviews(salon.first);
    final p = page < 1 ? 1 : page;
    final size = pageSize.clamp(1, 50);
    final start = (p - 1) * size;
    final items = start >= all.length
        ? <Review>[]
        : all.sublist(start, (start + size).clamp(0, all.length));
    return ApiResponse.success(
      ReviewPage(
        items: items,
        page: p,
        pageSize: size,
        total: all.length,
        summary: _summaryOf(all),
      ),
    );
  }

  static ReviewSummary _summaryOf(List<Review> all) {
    final split = {5: 0, 4: 0, 3: 0, 2: 0, 1: 0};
    for (final r in all) {
      split[r.rating] = (split[r.rating] ?? 0) + 1;
    }
    final sum = all.fold<int>(0, (s, r) => s + r.rating);
    return ReviewSummary(
      average: all.isEmpty ? 0 : (sum / all.length * 10).round() / 10,
      count: all.length,
      distribution: split,
    );
  }

  @override
  Future<ApiResponse<void>> reportReview(
    String reviewId, {
    String? reason,
  }) async {
    await Future.delayed(AppConstants.mockDelay);
    return ApiResponse.success(null, message: 'Avis signalé');
  }
}

/// A salon's reviews as the mock server holds them, newest first then by id:
/// the listed [MockData.reviews], then — when the salon's seeded
/// `reviewCount` says there are more — the missing ones, older, with the
/// seeded average (§5, « the screen never contradicts the page »).
List<Review> mockSalonReviews(Provider salon) {
  int newestFirst(Review a, Review b) {
    final byDate = b.createdAt.compareTo(a.createdAt);
    return byDate != 0 ? byDate : b.id.compareTo(a.id);
  }

  final listed =
      MockData.reviews.where((r) => r.providerId == salon.id).toList()
        ..sort(newestFirst);
  final missing = salon.reviewCount - listed.length;
  if (missing <= 0) return listed;

  // Stars that bring the whole salon to its seeded average: the sum it
  // implies, less what the listed reviews already give, spread as evenly as
  // whole stars allow.
  final target =
      (salon.rating * salon.reviewCount).round() -
      listed.fold<int>(0, (s, r) => s + r.rating);
  final base = (target ~/ missing).clamp(1, 5);
  final higher = (target - base * missing).clamp(0, missing);
  final oldest = listed.isEmpty
      ? DateTime(2025, 3, 1)
      : listed.map((r) => r.createdAt).reduce((a, b) => a.isBefore(b) ? a : b);
  final artists = salon.artists;
  return [
    ...listed,
    for (var i = 0; i < missing; i++)
      Review(
        id: 'review_${salon.id}_seed_${(i + 1).toString().padLeft(4, '0')}',
        providerId: salon.id,
        userId: 'seed_user_$i',
        userName: _seedNames[i % _seedNames.length],
        rating: (i < higher ? base + 1 : base).clamp(1, 5),
        text: _seedTexts[i % _seedTexts.length],
        verified: true,
        artistId: artists.isEmpty ? null : artists[i % artists.length].id,
        artistName: artists.isEmpty ? null : artists[i % artists.length].name,
        createdAt: oldest.subtract(Duration(days: 2 * (i + 1))),
      ),
  ];
}

const _seedNames = [
  'Awa Koné',
  'Ibrahim Touré',
  'Mariam Bamba',
  'Koffi Yao',
  'Fatoumata Cissé',
  'Serge Kouadio',
];

const _seedTexts = [
  'Très bon accueil, je reviendrai.',
  '',
  'Travail soigné et à l’heure.',
  'Le résultat est exactement ce que je voulais.',
  '',
  'Salon propre, équipe aimable.',
];
