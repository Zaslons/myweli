import '../../core/utils/salon_id.dart';
import '../../models/api_response.dart';
import '../../models/review.dart';
import '../../models/review_page.dart';

abstract class ReviewServiceInterface {
  /// Submit a review of a completed appointment ([Review.appointmentId]). The
  /// server derives provider/artist/service/reviewer/verified from the
  /// appointment; only rating/text/photos are taken from the client.
  Future<ApiResponse<Review>> submitReview(Review review);

  /// A salon's reviews, newest first, one page at a time, with the whole
  /// salon's `total` and `summary` (docs/design/salon-team-and-reviews.md §3).
  /// A salon that is no longer public answers with `code: 'not_found'`.
  Future<ApiResponse<ReviewPage>> getProviderReviews(
    SalonId providerId, {
    int page,
    int pageSize,
  });

  /// Flag a review for moderation (FR-REV-005). Consumer-only; idempotent
  /// per (review, reporter); [reason] is optional (≤500 chars server-side).
  Future<ApiResponse<void>> reportReview(String reviewId, {String? reason});
}
