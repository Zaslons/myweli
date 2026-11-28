import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/models/api_response.dart';
import 'package:myweli/models/review.dart';
import 'package:myweli/models/review_page.dart';
import 'package:myweli/models/review_summary.dart';
import 'package:myweli/providers/salon_reviews_controller.dart';
import 'package:myweli/services/interfaces/review_service_interface.dart';

Review _r(String id) => Review(
  id: id,
  providerId: const SalonId('s1'),
  userId: 'u',
  userName: 'Awa',
  rating: 5,
  text: '',
  createdAt: DateTime(2026, 1, 1),
);

const _summary = ReviewSummary(
  average: 4.3,
  count: 45,
  distribution: {5: 25, 4: 15, 3: 0, 2: 5, 1: 0},
);

/// Answers each page from [pages] (1-based), or a failure from [fail].
class _Pages implements ReviewServiceInterface {
  _Pages(this.pages, {this.total = 45, this.summary = _summary});

  final Map<int, List<Review>> pages;
  final int total;
  final ReviewSummary? summary;
  final Map<int, ApiResponse<ReviewPage>> fail = {};
  final Map<int, Completer<void>> hold = {};
  final asked = <int>[];

  @override
  Future<ApiResponse<ReviewPage>> getProviderReviews(
    SalonId providerId, {
    int page = 1,
    int pageSize = 20,
  }) async {
    asked.add(page);
    await hold[page]?.future;
    final f = fail.remove(page);
    if (f != null) return f;
    return ApiResponse.success(
      ReviewPage(
        items: pages[page] ?? const [],
        page: page,
        pageSize: pageSize,
        total: total,
        summary: summary,
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

List<Review> _range(int from, int to) => [
  for (var i = from; i < to; i++) _r('r$i'),
];

Future<void> _idle() => Future<void>.delayed(Duration.zero);

/// The reviews screen's own state (salon-team-and-reviews.md §2.5, §5).
void main() {
  test('page 1: the reviews, the whole salon\'s total and summary', () async {
    final svc = _Pages({1: _range(0, 20)});
    final c = SalonReviewsController(
      salonId: const SalonId('s1'),
      service: svc,
    );
    expect(c.isLoading, isTrue);
    await _idle();
    expect(c.items, hasLength(20));
    expect(c.total, 45);
    expect(c.summary, _summary);
    expect(c.hasMore, isTrue);
    expect(c.canLoadMore, isTrue);
    expect(svc.asked, [1]);
  });

  test('« Afficher plus d’avis » appends the next page, de-duplicated; the '
      'newest total ends the button', () async {
    // Page 2 repeats r19 — a review written between the two reads pushed
    // the list down by one (§2.8).
    final svc = _Pages({
      1: _range(0, 20),
      2: _range(19, 39),
      3: _range(39, 45),
    });
    final c = SalonReviewsController(
      salonId: const SalonId('s1'),
      service: svc,
    );
    await _idle();
    await c.loadMore();
    expect(c.items, hasLength(39), reason: 'r19 once, not twice');
    expect(c.items!.map((r) => r.id).toSet(), hasLength(39));
    expect(c.lastAdded, 19);
    expect(c.morePages, 1);
    expect(c.hasMore, isTrue);
    await c.loadMore();
    expect(c.items, hasLength(45));
    expect(c.hasMore, isFalse, reason: '3 × 20 ≥ 45');
    expect(c.canLoadMore, isFalse);
    await c.loadMore(); // a tap on a gone button asks nothing
    expect(svc.asked, [1, 2, 3]);
  });

  test('a later page that fails keeps what was read; « Réessayer » asks it '
      'again', () async {
    final svc = _Pages({1: _range(0, 20), 2: _range(20, 40)});
    svc.fail[2] = ApiResponse.error('Pas de connexion', code: 'network');
    final c = SalonReviewsController(
      salonId: const SalonId('s1'),
      service: svc,
    );
    await _idle();
    await c.loadMore();
    expect(c.items, hasLength(20));
    expect(c.moreError, 'Pas de connexion');
    expect(c.canLoadMore, isTrue, reason: 'the retry is the same button');
    await c.loadMore();
    expect(c.moreError, isNull);
    expect(c.items, hasLength(40));
  });

  test(
    'page 1 failing: the failure and its code; a salon gone is not_found',
    () async {
      final svc = _Pages({});
      svc.fail[1] = ApiResponse.error('x', code: 'not_found');
      final c = SalonReviewsController(
        salonId: const SalonId('s1'),
        service: svc,
      );
      await _idle();
      expect(c.items, isNull);
      expect(c.errorCode, 'not_found');
      expect(c.hasMore, isFalse);
    },
  );

  test(
    'a later page answering not_found: the salon is gone, no retry',
    () async {
      final svc = _Pages({1: _range(0, 20)});
      svc.fail[2] = ApiResponse.error('x', code: 'not_found');
      final c = SalonReviewsController(
        salonId: const SalonId('s1'),
        service: svc,
      );
      await _idle();
      await c.loadMore();
      expect(c.errorCode, 'not_found');
      expect(
        c.moreError,
        isNull,
        reason: 'not « Impossible d’afficher la suite »',
      );
    },
  );

  test(
    'a pull starts again at page 1, and a failed pull keeps the list',
    () async {
      final svc = _Pages({1: _range(0, 20), 2: _range(20, 40)});
      final c = SalonReviewsController(
        salonId: const SalonId('s1'),
        service: svc,
      );
      await _idle();
      await c.loadMore();
      expect(c.items, hasLength(40));
      await c.refresh();
      expect(c.items, hasLength(20), reason: 'page 1 again');
      svc.fail[1] = ApiResponse.error('Pas de connexion', code: 'network');
      await c.refresh();
      expect(
        c.items,
        hasLength(20),
        reason: 'SYSTEM §12.1: what was read stays',
      );
      expect(c.error, 'Pas de connexion');
    },
  );

  test(
    'a page that lands after a pull is not appended to the pull\'s list',
    () async {
      final svc = _Pages({1: _range(0, 20), 2: _range(20, 40)});
      final c = SalonReviewsController(
        salonId: const SalonId('s1'),
        service: svc,
      );
      await _idle();
      svc.hold[2] = Completer<void>();
      final more = c.loadMore();
      await _idle();
      expect(c.isLoadingMore, isTrue);
      await c.refresh();
      svc.hold[2]!.complete();
      await more;
      expect(c.items, hasLength(20), reason: 'page 2 belonged to the old read');
      expect(c.morePages, 0);
    },
  );

  test('a server before A5-api: no summary, and nothing breaks', () async {
    final svc = _Pages({1: _range(0, 5)}, total: 5, summary: null);
    final c = SalonReviewsController(
      salonId: const SalonId('s1'),
      service: svc,
    );
    await _idle();
    expect(c.summary, isNull);
    expect(c.items, hasLength(5));
    expect(c.hasMore, isFalse);
  });

  test('a service that throws is a failure, never an exception', () async {
    final c = SalonReviewsController(
      salonId: const SalonId('s1'),
      service: _Throws(),
    );
    await _idle();
    expect(c.items, isNull);
    expect(c.error, isNotNull);
  });
}

class _Throws implements ReviewServiceInterface {
  @override
  Future<ApiResponse<ReviewPage>> getProviderReviews(
    SalonId providerId, {
    int page = 1,
    int pageSize = 20,
  }) async => throw StateError('boom');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
