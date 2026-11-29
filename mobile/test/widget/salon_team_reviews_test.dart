import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:myweli/core/auth/open_sign_in.dart';
import 'package:myweli/core/di/dependency_injection.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/models/artist.dart';
import 'package:myweli/models/provider.dart' as models;
import 'package:myweli/models/service.dart';
import 'package:myweli/providers/appointment_provider.dart';
import 'package:myweli/providers/auth_provider.dart';
import 'package:myweli/providers/favorites_provider.dart';
import 'package:myweli/providers/provider_provider.dart';
import 'package:myweli/screens/providers/provider_detail_screen.dart';
import 'package:myweli/services/mock/mock_auth_service.dart';
import 'package:myweli/services/mock/mock_data.dart';
import 'package:myweli/widgets/providers/salon_team_section.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/pump_app.dart';
import '../support/secure_storage.dart';
import '../support/settle.dart';
import '../support/sign_in.dart';

Artist _a(String id, String name, {double? rating, int? reviews}) => Artist(
  id: id,
  name: name,
  providerId: const SalonId('team'),
  specialization: 'Coiffeuse',
  rating: rating,
  reviewCount: reviews,
);

Service _svc(
  String id, {
  List<String> artists = const [],
  bool active = true,
}) => Service(
  id: id,
  providerId: const SalonId('team'),
  name: 'Prestation $id',
  description: '',
  price: 5000,
  durationMinutes: 60,
  artistIds: artists,
  active: active,
);

/// « Équipe » and « Voir les N avis » on the salon page
/// (docs/design/salon-team-and-reviews.md §2.2, §2.3, §2.6).
void main() {
  final base = MockData.providers.firstWhere((p) => p.id == 'provider1');
  final seeded = List<models.Provider>.of(MockData.providers);

  setUpAll(() async {
    // The sign-in case runs real async time (`runAsync`) while the page's map
    // preview is up, and `flutter_map` then opens its tile cache through
    // `path_provider`, which a test does not have: a temporary folder.
    final cache = Directory.systemTemp.createTempSync('a5_tiles');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => cache.path,
        );
    await initializeDateFormatting('fr_FR');
    SharedPreferences.setMockInitialValues({});
    stubSecureStorage();
    setupDependencyInjection();
  });

  // The mock salon service reads MockData.providers; each case puts its salon
  // in place of provider1 and the seed comes back after it.
  tearDown(() async {
    SignInGate.reset();
    MockData.providers
      ..clear()
      ..addAll(seeded);
  });

  late AuthProvider lastAuth;

  /// The salon page at `/`, with every place it can push recorded.
  Future<GoRouter> pump(WidgetTester tester, models.Provider salon) async {
    final i = MockData.providers.indexWhere((p) => p.id == salon.id);
    MockData.providers[i] = salon;
    tester.view.physicalSize = const Size(420, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late final AuthProvider auth;
    await tester.runAsync(() async {
      auth = AuthProvider();
      for (var i = 0; i < 60 && auth.isLoading; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
    });
    lastAuth = auth;
    // Each stub says the address it was opened at — what a pushed route is
    // asked for (go_router's own « current location » stays on the base).
    Widget stub(GoRouterState s) => Scaffold(body: Text('page: ${s.uri}'));
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => ProviderDetailScreen(providerId: salon.id),
        ),
        GoRoute(path: '/booking', builder: (_, s) => stub(s)),
        GoRoute(path: '/provider/:id/avis', builder: (_, s) => stub(s)),
        GoRoute(path: '/login', builder: (_, s) => stub(s)),
      ],
    );
    await tester.pumpWidget(
      wrapApp(
        routerConfig: router,
        providers: [
          ChangeNotifierProvider.value(value: auth),
          ChangeNotifierProvider(create: (_) => ProviderProvider()),
          ChangeNotifierProvider(create: (_) => AppointmentProvider()),
          ChangeNotifierProvider(create: (_) => FavoritesProvider()),
        ],
      ),
    );
    await settleMocks(tester, rounds: 5);
    return router;
  }

  group('« Équipe »', () {
    testWidgets('after « Services », each person with « Réserver »; a tap '
        'books with them', (tester) async {
      await pump(tester, base);
      expect(find.text('Équipe'), findsOneWidget);
      final services = tester.getTopLeft(find.text('Services')).dy;
      final team = tester.getTopLeft(find.text('Équipe')).dy;
      final contact = tester.getTopLeft(find.text('Contact')).dy;
      expect(services < team && team < contact, isTrue, reason: '§2.2 order');

      final first = base.artists.first;
      expect(find.byType(TeamMemberRow), findsNWidgets(base.artists.length));
      expect(find.text(first.name), findsWidgets);
      final row = find.widgetWithText(TeamMemberRow, first.name);
      expect(
        tester.getSemantics(row),
        matchesSemantics(
          label:
              'Réserver avec ${first.name}, ${first.specialization}, note '
              '4,8 sur 5, ${first.reviewCount} avis',
          isButton: true,
          hasTapAction: true,
          isFocusable: true,
          hasFocusAction: true,
        ),
      );
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(
        find.text('page: /booking?providerId=provider1&artistId=${first.id}'),
        findsOneWidget,
      );
    });

    testWidgets('no team → no section', (tester) async {
      await pump(tester, base.copyWith(artists: const []));
      expect(find.text('Équipe'), findsNothing);
      expect(find.byType(TeamMemberRow), findsNothing);
    });

    testWidgets('no rating before one review — never « Nouveau » on a person', (
      tester,
    ) async {
      await pump(
        tester,
        base.copyWith(
          artists: [_a('n', 'Awa Neuve', rating: 0, reviews: 0)],
          services: [_svc('tous')],
        ),
      );
      final row = find.byType(TeamMemberRow);
      expect(
        find.descendant(of: row, matching: find.text('Nouveau')),
        findsNothing,
      );
      expect(
        tester.getSemantics(row).label,
        'Réserver avec Awa Neuve, Coiffeuse',
      );
    });

    testWidgets('a person who does no active service is not a button', (
      tester,
    ) async {
      await pump(
        tester,
        base.copyWith(
          artists: [_a('x', 'Awa Seule'), _a('y', 'Bintou Libre')],
          // y is listed on an INACTIVE service only.
          services: [
            _svc('s1', artists: ['x']),
            _svc('s2', artists: ['y'], active: false),
          ],
        ),
      );
      final rows = tester.widgetList<TeamMemberRow>(find.byType(TeamMemberRow));
      expect(rows.map((r) => r.onBook != null), [true, false]);
      expect(
        find.descendant(
          of: find.widgetWithText(TeamMemberRow, 'Bintou Libre'),
          matching: find.text('Réserver'),
        ),
        findsNothing,
      );
    });

    testWidgets('six people: all six, no button', (tester) async {
      await pump(
        tester,
        base.copyWith(
          artists: [for (var i = 1; i <= 6; i++) _a('a$i', 'Personne $i')],
        ),
      );
      expect(find.byType(TeamMemberRow), findsNWidgets(6));
      expect(find.textContaining('Voir toute l’équipe'), findsNothing);
    });

    testWidgets('seven: five, « Voir toute l’équipe (7) », then all seven '
        'and the focus on the sixth', (tester) async {
      await pump(
        tester,
        base.copyWith(
          artists: [for (var i = 1; i <= 7; i++) _a('a$i', 'Personne $i')],
          services: [_svc('tous')],
        ),
      );
      expect(find.byType(TeamMemberRow), findsNWidgets(5));
      await tester.tap(find.text('Voir toute l’équipe (7)'));
      await tester.pumpAndSettle();
      expect(find.byType(TeamMemberRow), findsNWidgets(7));
      expect(find.textContaining('Voir toute l’équipe'), findsNothing);
      final sixth = tester.widget<TeamMemberRow>(
        find.widgetWithText(TeamMemberRow, 'Personne 6'),
      );
      expect(sixth.focusNode?.hasFocus, isTrue);
    });
  });

  group('« Voir les N avis »', () {
    testWidgets('more reviews than shown: the button, to the reviews screen', (
      tester,
    ) async {
      await pump(tester, base);
      expect(base.reviewCount, greaterThan(5));
      final more = find.text('Voir les ${base.reviewCount} avis');
      expect(more, findsOneWidget);
      await tester.ensureVisible(more);
      await tester.tap(more);
      await tester.pumpAndSettle();
      expect(find.text('page: /provider/provider1/avis'), findsOneWidget);
    });

    testWidgets('every review already shown: no button', (tester) async {
      final listed = MockData.reviews
          .where((r) => r.providerId == 'provider1')
          .length;
      await pump(tester, base.copyWith(reviewCount: listed));
      expect(find.textContaining(RegExp(r'^Voir les \d+ avis$')), findsNothing);
    });
  });

  testWidgets('active services only on the salon page', (tester) async {
    await pump(
      tester,
      base.copyWith(services: [_svc('on'), _svc('off', active: false)]),
    );
    await tester.tap(find.text('Services'));
    await tester.pumpAndSettle();
    expect(find.text('Prestation on'), findsOneWidget);
    expect(find.text('Prestation off'), findsNothing);
    // The folded line counts the active ones too.
    expect(find.text('1 service • Voir les tarifs'), findsOneWidget);
  });

  testWidgets('a guest\'s « Signaler » opens the sign-in with its line; '
      'closed, nothing is reported', (tester) async {
    final router = await pump(tester, base);
    final report = find.text('Signaler').first;
    await tester.ensureVisible(report);
    await tester.tap(report);
    await tester.pumpAndSettle();
    expect(find.text('page: /login?reason=report'), findsOneWidget);
    expect(
      SignInReason.fromKey('report').line,
      'Connectez-vous pour signaler un avis.',
    );
    router.pop();
    SignInGate.answer(false);
    await tester.pumpAndSettle();
    expect(find.textContaining('page:'), findsNothing, reason: 'back on it');
    expect(find.text('Signaler cet avis ?'), findsNothing);
    expect(find.text('Connectez-vous pour signaler un avis.'), findsNothing);
  });

  testWidgets('a guest who signs in is back on the page, with the report '
      'dialog for that review', (tester) async {
    final router = await pump(tester, base);
    final report = find.text('Signaler').first;
    await tester.ensureVisible(report);
    await tester.tap(report);
    await tester.pumpAndSettle();
    expect(find.text('page: /login?reason=report'), findsOneWidget);
    await tester.runAsync(() async {
      await lastAuth.sendOtp(kConsumerPhone);
      await lastAuth.verifyOtp(kConsumerPhone, MockAuthService.demoOtp);
    });
    expect(lastAuth.isAuthenticated, isTrue);
    router.pop();
    SignInGate.answer(true);
    await tester.pumpAndSettle();
    expect(find.text('Signaler cet avis ?'), findsOneWidget);
    await tester.runAsync(serviceLocator.authService.logout);
  });

  testWidgets('the sixth person takes the focus even when they cannot book', (
    tester,
  ) async {
    await pump(
      tester,
      base.copyWith(
        artists: [for (var i = 1; i <= 7; i++) _a('a$i', 'Personne $i')],
        // Everyone but the sixth does the one service.
        services: [
          _svc(
            'seule',
            artists: [
              for (var i = 1; i <= 7; i++)
                if (i != 6) 'a$i',
            ],
          ),
        ],
      ),
    );
    await tester.tap(find.text('Voir toute l’équipe (7)'));
    await tester.pumpAndSettle();
    final sixth = tester.widget<TeamMemberRow>(
      find.widgetWithText(TeamMemberRow, 'Personne 6'),
    );
    expect(sixth.onBook, isNull, reason: 'the case under test');
    expect(sixth.focusNode?.hasFocus, isTrue);
  });
}
