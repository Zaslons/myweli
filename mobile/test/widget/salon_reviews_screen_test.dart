import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:myweli/core/auth/open_sign_in.dart';
import 'package:myweli/core/di/dependency_injection.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/models/api_response.dart';
import 'package:myweli/models/review.dart';
import 'package:myweli/models/review_page.dart';
import 'package:myweli/models/review_summary.dart';
import 'package:myweli/providers/auth_provider.dart';
import 'package:myweli/providers/provider_provider.dart';
import 'package:myweli/providers/salon_reviews_controller.dart';
import 'package:myweli/screens/providers/salon_reviews_screen.dart';
import 'package:myweli/services/interfaces/review_service_interface.dart';
import 'package:myweli/services/mock/mock_data.dart';
import 'package:myweli/widgets/review/review_tile.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/pump_app.dart';
import '../support/secure_storage.dart';

const _salon = SalonId('provider1');

Review _r(int i) => Review(
  id: 'r$i',
  providerId: _salon,
  userId: 'u$i',
  userName: 'Cliente $i',
  rating: 5,
  text: 'Avis $i',
  createdAt: DateTime(2026, 1, 1).subtract(Duration(days: i)),
);

const _summary = ReviewSummary(
  average: 4.3,
  count: 45,
  distribution: {5: 25, 4: 15, 3: 0, 2: 5, 1: 0},
);

/// A scripted public list: [total] reviews, [summary], and failures per page.
class _List implements ReviewServiceInterface {
  _List({this.total = 45, this.summary = _summary});

  final int total;
  final ReviewSummary? summary;
  final Map<int, ApiResponse<ReviewPage>> fail = {};

  @override
  Future<ApiResponse<ReviewPage>> getProviderReviews(
    SalonId providerId, {
    int page = 1,
    int pageSize = 20,
  }) async {
    final f = fail[page];
    if (f != null) return f;
    final from = (page - 1) * pageSize;
    final to = (from + pageSize).clamp(0, total);
    return ApiResponse.success(
      ReviewPage(
        items: [for (var i = from; i < to; i++) _r(i)],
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

/// The reviews screen (docs/design/salon-team-and-reviews.md §2.5): every
/// state, the footer, the announcement, « Réserver » and the copied name.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('fr_FR');
    SharedPreferences.setMockInitialValues({});
    stubSecureStorage();
    setupDependencyInjection();
  });

  Future<SalonReviewsController> pump(
    WidgetTester tester,
    ReviewServiceInterface service, {
    bool slotHoldsSalon = true,
  }) async {
    tester.view.physicalSize = const Size(400, 12000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final providers = ProviderProvider();
    if (slotHoldsSalon) {
      providers.showPreloaded(
        MockData.providers.firstWhere((p) => p.id == _salon),
      );
    }
    late final AuthProvider auth;
    await tester.runAsync(() async {
      auth = AuthProvider();
      for (var i = 0; i < 60 && auth.isLoading; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
    });
    final controller = SalonReviewsController(
      salonId: _salon,
      service: service,
    );
    addTearDown(controller.dispose);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) =>
              SalonReviewsScreen(providerId: _salon, controller: controller),
        ),
        GoRoute(
          path: '/booking',
          builder: (_, s) => Scaffold(body: Text('page: ${s.uri}')),
        ),
        GoRoute(
          path: '/login',
          builder: (_, s) => Scaffold(body: Text('page: ${s.uri}')),
        ),
      ],
    );
    await tester.pumpWidget(
      wrapApp(
        routerConfig: router,
        providers: [
          ChangeNotifierProvider.value(value: providers),
          ChangeNotifierProvider.value(value: auth),
        ],
      ),
    );
    await tester.pumpAndSettle();
    return controller;
  }

  testWidgets('success: the name, the whole salon\'s card with its bars, '
      '20 reviews and « Afficher plus d’avis »', (tester) async {
    await pump(tester, _List());
    final salon = MockData.providers.firstWhere((p) => p.id == _salon);
    expect(find.text('Avis'), findsOneWidget, reason: 'the bar');
    expect(find.text(salon.name), findsOneWidget);
    expect(find.text('4,3'), findsOneWidget);
    expect(find.text('45 avis'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNWidgets(5));
    expect(
      find.bySemanticsLabel('Note moyenne 4,3 sur 5, 45 avis'),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('2 étoiles : 5 avis'), findsOneWidget);
    expect(find.byType(ReviewTile), findsNWidgets(20));
    expect(find.text('Afficher plus d’avis'), findsOneWidget);
  });

  testWidgets('« Afficher plus d’avis » appends, announces, and goes at the '
      'end', (tester) async {
    await pump(tester, _List());
    tester.takeAnnouncements();
    await tester.tap(find.text('Afficher plus d’avis'));
    await tester.pumpAndSettle();
    expect(find.byType(ReviewTile), findsNWidgets(40));
    expect(
      [for (final a in tester.takeAnnouncements()) a.message],
      ['20 avis de plus, 40 sur 45'],
    );
    await tester.tap(find.text('Afficher plus d’avis'));
    await tester.pumpAndSettle();
    expect(find.byType(ReviewTile), findsNWidgets(45));
    expect(find.text('Afficher plus d’avis'), findsNothing);
  });

  testWidgets('a later page that fails: its line and « Réessayer »; the '
      'reviews stay', (tester) async {
    final service = _List()
      ..fail[2] = ApiResponse.error('Pas de connexion', code: 'network');
    await pump(tester, service);
    await tester.tap(find.text('Afficher plus d’avis'));
    await tester.pumpAndSettle();
    expect(find.text('Impossible d’afficher la suite.'), findsOneWidget);
    expect(find.byType(ReviewTile), findsNWidgets(20));
    service.fail.remove(2);
    await tester.tap(find.text('Réessayer'));
    await tester.pumpAndSettle();
    expect(find.byType(ReviewTile), findsNWidgets(40));
    expect(find.text('Impossible d’afficher la suite.'), findsNothing);
  });

  testWidgets('page 1 fails: the failure and « Réessayer »', (tester) async {
    final service = _List()
      ..fail[1] = ApiResponse.error('Pas de connexion', code: 'network');
    await pump(tester, service);
    expect(find.byType(ReviewTile), findsNothing);
    expect(find.text('Réessayer'), findsOneWidget);
    service.fail.remove(1);
    await tester.tap(find.text('Réessayer'));
    await tester.pumpAndSettle();
    expect(find.byType(ReviewTile), findsNWidgets(20));
  });

  testWidgets('the salon is no longer public: its sentence, no retry', (
    tester,
  ) async {
    final service = _List()
      ..fail[1] = ApiResponse.error('x', code: 'not_found');
    await pump(tester, service);
    expect(find.text('Ce salon n’est plus disponible sur MyWeli.'), findsOne);
    expect(find.text('Réessayer'), findsNothing);
  });

  testWidgets('a later page says the salon is gone: its sentence, no retry, '
      'no « Réserver » (the build\'s review #2, #3)', (tester) async {
    final service = _List()
      ..fail[2] = ApiResponse.error('x', code: 'not_found');
    await pump(tester, service);
    await tester.tap(find.text('Afficher plus d’avis'));
    await tester.pumpAndSettle();
    expect(find.text('Ce salon n’est plus disponible sur MyWeli.'), findsOne);
    expect(find.text('Réessayer'), findsNothing);
    expect(find.text('Réserver'), findsNothing);
  });

  testWidgets('a guest\'s « Signaler » here opens the sign-in with its line', (
    tester,
  ) async {
    await pump(tester, _List());
    await tester.tap(find.text('Signaler').first);
    await tester.pumpAndSettle();
    expect(find.text('page: /login?reason=report'), findsOneWidget);
    SignInGate.reset();
  });

  testWidgets('no review: « Pas encore d’avis. », never « ★ 0,0 · 0 avis »', (
    tester,
  ) async {
    await pump(
      tester,
      _List(total: 0, summary: const ReviewSummary(average: 0, count: 0)),
    );
    expect(find.text('Pas encore d’avis.'), findsOneWidget);
    expect(find.textContaining('0,0'), findsNothing);
    expect(find.text('0 avis'), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  testWidgets('a server before A5-api: the salon\'s figures, and no bars', (
    tester,
  ) async {
    await pump(tester, _List(total: 3, summary: null));
    final salon = MockData.providers.firstWhere((p) => p.id == _salon);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    // Both figures from the salon, one source (the build's review #9): its
    // average AND its count, not the count of a 3-review page.
    expect(
      find.bySemanticsLabel(
        'Note moyenne ${salon.rating.toString().replaceAll('.', ',')} sur 5, '
        '${salon.reviewCount} avis',
      ),
      findsOneWidget,
    );
    expect(find.byType(ReviewTile), findsNWidgets(3));
  });

  testWidgets('« Réserver » at the bottom opens the booking for this salon', (
    tester,
  ) async {
    await pump(tester, _List());
    await tester.tap(find.text('Réserver'));
    await tester.pumpAndSettle();
    expect(find.text('page: /booking?providerId=provider1'), findsOneWidget);
  });

  testWidgets('opened with the slot on another salon: no name, the card from '
      'the server', (tester) async {
    await pump(tester, _List(), slotHoldsSalon: false);
    final salon = MockData.providers.firstWhere((p) => p.id == _salon);
    expect(find.text(salon.name), findsNothing);
    expect(find.text('45 avis'), findsOneWidget);
  });

  testWidgets('the name is a copy: the slot emptied later does not take it', (
    tester,
  ) async {
    final controller = await pump(tester, _List());
    final salon = MockData.providers.firstWhere((p) => p.id == _salon);
    final element = tester.element(find.byType(SalonReviewsScreen));
    Provider.of<ProviderProvider>(
      element,
      listen: false,
    ).clearSelectedProvider();
    // A pull redraws the screen: a name read from the slot now would be gone.
    await controller.refresh();
    await tester.pumpAndSettle();
    expect(find.text(salon.name), findsOneWidget);
  });

  testWidgets('loading: the skeleton, one label', (tester) async {
    final gate = Completer<void>();
    await pump(tester, _Held(gate));
    expect(find.bySemanticsLabel('Chargement…'), findsOneWidget);
    expect(find.byType(ReviewTile), findsNothing);
    gate.complete();
    await tester.pumpAndSettle();
  });
}

class _Held extends _List {
  _Held(this.gate);
  final Completer<void> gate;

  @override
  Future<ApiResponse<ReviewPage>> getProviderReviews(
    SalonId providerId, {
    int page = 1,
    int pageSize = 20,
  }) async {
    await gate.future;
    return super.getProviderReviews(providerId, page: page, pageSize: pageSize);
  }
}
