import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/constants/failure_messages.dart';
import '../core/di/dependency_injection.dart';
import '../core/utils/salon_id.dart';
import '../models/api_response.dart';
import '../models/review.dart';
import '../models/review_page.dart';
import '../models/review_summary.dart';
import '../services/interfaces/review_service_interface.dart';

/// Reviews per page on the reviews screen (docs/design/salon-team-and-reviews.md
/// §2.5, decision 279).
const kSalonReviewsPageSize = 20;

/// The reviews screen's own state (§5): one salon's reviews, page by page,
/// with the whole salon's `total` and `summary`.
///
/// **Not `ProviderProvider`.** Its one page slot is shared by every salon page,
/// hub and confirmation in the stack (consumer-reviews.md, « The page slot is
/// not the open salon page »); this screen asks the review list itself, so
/// nothing another screen reads can move what it shows, and nothing it reads
/// moves another screen.
///
/// The pattern is A4's `SalonSearchController`: page 1 on creation; « Afficher
/// plus d’avis » appends the next page, de-duplicated by id; a pull starts again
/// at page 1; an answer that arrives after a newer request is dropped.
class SalonReviewsController extends ChangeNotifier {
  SalonReviewsController({
    required this.salonId,
    ReviewServiceInterface? service,
    this.pageSize = kSalonReviewsPageSize,
  }) : _service = service ?? serviceLocator.reviewService {
    unawaited(_load());
  }

  final SalonId salonId;
  final int pageSize;
  final ReviewServiceInterface _service;

  List<Review>? _items;
  int _total = 0;
  int _page = 0;
  int _pageSize = kSalonReviewsPageSize;
  ReviewSummary? _summary;

  bool _isLoading = false;
  bool _isLoadingMore = false;
  String? _error;
  String? _errorCode;
  String? _moreError;
  int _req = 0;
  bool _disposed = false;

  /// The last page that landed added this many reviews — what « 20 avis de
  /// plus, 40 sur 63 » says (§2.5). Null until a later page has landed.
  int? _lastAdded;

  /// Bumped each time a later page lands, so the screen announces once.
  int _morePages = 0;

  /// Null until page 1 has answered once.
  List<Review>? get items => _items;

  /// The whole salon's count of visible reviews — the newest page's.
  int get total => _total;

  /// The whole salon's card, or null from a server before A5-api.
  ReviewSummary? get summary => _summary;

  bool get isLoading => _isLoading;
  bool get isLoadingMore => _isLoadingMore;

  /// Page 1's failure, in its own words; [errorCode] tells `not_found` (the
  /// salon is no longer public) from a load that failed.
  String? get error => _error;
  String? get errorCode => _errorCode;

  /// A later page's failure. What was read stays (SYSTEM §12.1).
  String? get moreError => _moreError;

  bool get hasMore => _items != null && _page * _pageSize < _total;
  bool get canLoadMore => hasMore && !_isLoading && !_isLoadingMore;

  int? get lastAdded => _lastAdded;
  int get morePages => _morePages;

  /// Pull to refresh: page 1 again. What was read stays while it is out.
  Future<void> refresh() => _load();

  Future<void> loadMore() async {
    if (!canLoadMore) return;
    final req = _req;
    _isLoadingMore = true;
    _moreError = null;
    notifyListeners();

    final res = await _ask(_page + 1);
    // A pull started while this page was out: it is not that read's page.
    if (_disposed || req != _req) return;
    final page = res.data;
    if (res.success && page != null) {
      final before = _items?.length ?? 0;
      final seen = {for (final r in _items ?? const <Review>[]) r.id};
      _items = [
        ...?_items,
        for (final r in page.items)
          if (seen.add(r.id)) r,
      ];
      _lastAdded = _items!.length - before;
      _page = page.page;
      _pageSize = page.pageSize;
      _total = page.total;
      _summary = page.summary ?? _summary;
      _morePages++;
    } else if (res.code == 'not_found') {
      // The salon stopped being public while its list was read: no retry can
      // bring it back (the build's review #2, the website's §12 #16).
      _error = res.error ?? kGenericErrorMessage;
      _errorCode = 'not_found';
    } else {
      _moreError = res.error ?? kGenericErrorMessage;
    }
    _isLoadingMore = false;
    notifyListeners();
  }

  Future<void> _load() async {
    final req = ++_req;
    _isLoading = true;
    _isLoadingMore = false;
    _moreError = null;
    notifyListeners();

    final res = await _ask(1);
    if (_disposed || req != _req) return;
    final page = res.data;
    if (res.success && page != null) {
      final seen = <String>{};
      _items = [
        for (final r in page.items)
          if (seen.add(r.id)) r,
      ];
      _page = page.page;
      _pageSize = page.pageSize;
      _total = page.total;
      _summary = page.summary;
      _error = null;
      _errorCode = null;
    } else {
      // A failed pull keeps what was shown (SYSTEM §12.1); a failed first
      // read has nothing to keep and shows the failure.
      _error = res.error ?? kGenericErrorMessage;
      _errorCode = res.code;
    }
    _isLoading = false;
    notifyListeners();
  }

  Future<ApiResponse<ReviewPage>> _ask(int page) async {
    try {
      return await _service.getProviderReviews(
        salonId,
        page: page,
        pageSize: pageSize,
      );
    } catch (_) {
      return ApiResponse.error(kGenericErrorMessage);
    }
  }

  @override
  void notifyListeners() {
    if (_disposed) return;
    super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
