import 'package:equatable/equatable.dart';

import 'review.dart';
import 'review_summary.dart';

/// One page of `GET /providers/{id}/reviews`: `{items, page, pageSize, total,
/// summary}` (docs/design/salon-team-and-reviews.md §3). `total` and
/// [summary] describe the WHOLE salon, never the page.
class ReviewPage extends Equatable {
  const ReviewPage({
    required this.items,
    required this.page,
    required this.pageSize,
    required this.total,
    this.summary,
  });

  final List<Review> items;
  final int page;
  final int pageSize;
  final int total;

  /// The salon's average, count and 5 → 1 split (A5-api). Absent from a
  /// server before A5-api: the screen then shows no bars (§2.5).
  final ReviewSummary? summary;

  /// More reviews than the pages up to this one hold (§2.5).
  bool get hasMore => page * pageSize < total;

  @override
  List<Object?> get props => [items, page, pageSize, total, summary];
}
