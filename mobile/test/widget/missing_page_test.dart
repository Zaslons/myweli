import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:myweli/core/access/account_scope.dart';
import 'package:myweli/core/access/pro_salon_scope.dart';
import 'package:myweli/core/auth/open_sign_in.dart';
import 'package:myweli/core/di/dependency_injection.dart';
import 'package:myweli/core/push/push_message_handler.dart';
import 'package:myweli/core/router/app_router.dart';
import 'package:myweli/core/router/missing_page.dart';
import 'package:myweli/core/router/pro_router.dart';
import 'package:myweli/main.dart';
import 'package:myweli/main_pro.dart';
import 'package:myweli/models/api_response.dart';
import 'package:myweli/models/app_notification.dart';
import 'package:myweli/providers/auth_provider.dart';
import 'package:myweli/providers/notifications_provider.dart';
import 'package:myweli/providers/pro_auth_provider.dart';
import 'package:myweli/screens/home/home_screen.dart';
import 'package:myweli/screens/missing/missing_page_screen.dart';
import 'package:myweli/screens/provider/auth/pro_login_screen.dart';
import 'package:myweli/screens/provider/dashboard/dashboard_screen.dart';
import 'package:myweli/screens/provider/staff/staff_home_screen.dart';
import 'package:myweli/services/mock/mock_data.dart';
import 'package:myweli/services/mock/mock_notification_service.dart';
import 'package:myweli/widgets/common/app_button.dart';
import 'package:myweli/widgets/notifications/notification_tile.dart';
import 'package:myweli/widgets/provider/pro_salon_gate.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/pump_app.dart';
import '../support/secure_storage.dart';
import '../support/settle.dart';
import '../support/sign_in.dart';
import '../support/surface.dart';

/// The feed a server newer than this app could write: a page the app has not.
class _NewerServer extends MockNotificationService {
  @override
  Future<ApiResponse<List<AppNotification>>> getNotifications() async =>
      ApiResponse.success([
        AppNotification(
          id: 'newer',
          type: AppNotificationType.general,
          title: 'Votre carte de fidélité',
          body: 'Elle est prête.',
          createdAt: DateTime(2026, 12, 3),
          route: '/fidelite/carte',
        ),
      ]);
}

/// « Page introuvable » (docs/design/salon-state-and-refusals.md §10.5,
/// decision 316): a page the app does not have is said in French, over where the
/// person was, with a way out. It was go_router's own: English, over nothing,
/// with a « Home » that led back to it, and nothing could be opened on top.
///
/// The REAL routers, each app's own, built as it builds them.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('fr_FR', null);
    SharedPreferences.setMockInitialValues({});
    stubSecureStorage();
    setupDependencyInjection();
  });
  setUp(() {
    AccountScope.clear();
    ProSalonScope.clear();
    MockData.resetTeam();
  });
  tearDown(SignInGate.reset);

  late GoRouter router;

  List<String> stack() => [
    for (final page in router.routerDelegate.currentConfiguration.matches)
      page.matchedLocation,
  ];

  Future<void> settle(WidgetTester tester) => settleMocks(tester, rounds: 4);

  Future<void> open(WidgetTester tester, String page) async {
    unawaited(router.push(page));
    await settle(tester);
  }

  void expectThePage(WidgetTester tester, {required String button}) {
    expect(tester.takeException(), isNull);
    expect(find.byType(MissingPageScreen), findsOneWidget);
    expect(find.widgetWithText(AppBar, 'Page introuvable'), findsOneWidget);
    expect(
      find.text('Cette page n’existe pas (ou\u00A0plus).'),
      findsOneWidget,
    );
    expect(find.widgetWithText(AppButton, button), findsOneWidget);
    expect(find.text('Page Not Found'), findsNothing);
    expect(find.textContaining('GoException'), findsNothing);
  }

  group('the client app', () {
    const button = 'Découvrir des salons';

    Future<AuthProvider> launch(
      WidgetTester tester, {
      String at = '/home',
      List<SingleChildWidgetOverride> extra = const [],
    }) async {
      pinSurface(tester, size: const Size(800, 2400));
      final auth = await signInConsumer(tester);
      router = AppRouter.build()..go(at);
      addTearDown(router.dispose);
      await tester.pumpWidget(
        wrapApp(
          routerConfig: router,
          providers: [
            ...consumerAppProviders(auth),
            for (final o in extra) o(),
          ],
        ),
      );
      await settle(tester);
      return auth;
    }

    testWidgets('a page it does not have opens over where the person was, and '
        '« Retour » goes back there', (tester) async {
      await launch(tester);
      await open(tester, '/bookings');
      await open(tester, '/nowhere');
      expectThePage(tester, button: button);
      expect(stack(), ['/home', '/bookings', kMissingPagePath]);

      await tester.tap(find.byType(BackButton));
      await settle(tester);
      expect(stack(), ['/home', '/bookings']);
    });

    testWidgets('the button leads to Accueil, alone', (tester) async {
      await launch(tester);
      await open(tester, '/bookings');
      await open(tester, '/nowhere');
      await tester.tap(find.text(button));
      await settle(tester);
      expect(stack(), ['/home']);
      expect(find.byType(HomeScreen), findsOneWidget);
    });

    testWidgets('a `go` there opens over the stack too, and does not take its '
        'place', (tester) async {
      await launch(tester);
      await open(tester, '/bookings');
      router.go('/nowhere');
      await settle(tester);
      expectThePage(tester, button: button);
      expect(stack(), ['/home', '/bookings', kMissingPagePath]);
    });

    testWidgets('with nothing beneath: no arrow, and the button', (
      tester,
    ) async {
      await launch(tester, at: '/nowhere');
      expectThePage(tester, button: button);
      expect(stack(), [kMissingPagePath]);
      expect(find.byType(BackButton), findsNothing);
      await tester.tap(find.text(button));
      await settle(tester);
      expect(stack(), ['/home']);
    });

    testWidgets('a second one changes nothing: one page, one « Retour »', (
      tester,
    ) async {
      await launch(tester);
      await open(tester, '/nowhere');
      await open(tester, '/nowhere-else');
      expect(stack(), ['/home', kMissingPagePath]);
      expectThePage(tester, button: button);
    });

    testWidgets('a notification of a newer server, touched in « Actu »', (
      tester,
    ) async {
      await launch(
        tester,
        extra: [
          () => ChangeNotifierProvider(
            create: (_) => NotificationsProvider(service: _NewerServer()),
          ),
        ],
      );
      await open(tester, '/notifications');
      await tester.tap(find.byType(NotificationTile));
      await settle(tester);
      expectThePage(tester, button: button);
      expect(stack(), ['/home', '/notifications', kMissingPagePath]);
    });

    testWidgets('a tapped push whose page it does not have, and then one whose '
        'page it has: it opens on top', (tester) async {
      await launch(tester);
      // main.dart's wiring, without Firebase.
      final handler = PushMessageHandler(
        navigate: (route) async => router.push<Object?>(route),
        allowedRoutePrefixes: kConsumerRoutePrefixes,
      );
      unawaited(handler.handleData(const {'route': '/appointment/a/photos'}));
      await settle(tester);
      expectThePage(tester, button: button);

      unawaited(handler.handleData(const {'route': '/bookings'}));
      await settle(tester);
      expect(stack(), ['/home', kMissingPagePath, '/bookings']);
      expect(find.byType(MissingPageScreen), findsNothing);
    });
  });

  group('MyWeli Pro', () {
    const button = 'Retour à l’accueil';

    Future<void> launch(
      WidgetTester tester,
      ProAuthProvider auth, {
      required String at,
    }) async {
      pinSurface(tester, size: const Size(800, 2400));
      router = ProRouter.build(null)..go(at);
      addTearDown(router.dispose);
      await tester.pumpWidget(
        wrapApp(
          routerConfig: router,
          providers: proAppProviders(auth),
          // main_pro.dart's.
          builder: (_, child) => ProSalonGate(router: router, child: child!),
        ),
      );
      await settle(tester);
    }

    testWidgets('an owner: over their page, then « Accueil »', (tester) async {
      await launch(tester, await signInPro(tester), at: '/pro/dashboard');
      await open(tester, '/pro/reviews');
      await open(tester, '/pro/nowhere');
      expectThePage(tester, button: button);
      expect(stack(), ['/pro/dashboard', '/pro/reviews', kMissingPagePath]);

      await tester.tap(find.text(button));
      await settle(tester);
      expect(stack(), ['/pro/dashboard']);
      expect(find.byType(DashboardScreen), findsOneWidget);
    });

    testWidgets('a Collaborateur: their own « Accueil », never the owner’s', (
      tester,
    ) async {
      final auth = await signInPro(tester, email: 'sonia.staff@myweli.test');
      expect(auth.isStaff, isTrue, reason: 'the scenario');
      await launch(tester, auth, at: '/pro/staff');
      await open(tester, '/pro/nowhere');
      expectThePage(tester, button: button);
      await tester.tap(find.text(button));
      await settle(tester);
      expect(stack(), ['/pro/staff']);
      expect(find.byType(StaffHomeScreen), findsOneWidget);
    });

    testWidgets('nobody signed in: the sign-in', (tester) async {
      late ProAuthProvider auth;
      await tester.runAsync(() async {
        await serviceLocator.authService.logoutProvider();
        auth = ProAuthProvider();
        await Future<void>.delayed(const Duration(milliseconds: 600));
      });
      expect(auth.isAuthenticated, isFalse, reason: 'the scenario');
      await launch(tester, auth, at: '/pro/nowhere');
      expectThePage(tester, button: button);
      await tester.tap(find.text(button));
      await settle(tester);
      expect(stack(), ['/pro/login']);
      expect(find.byType(ProLoginScreen), findsOneWidget);
    });
  });
}

typedef SingleChildWidgetOverride =
    ChangeNotifierProvider<NotificationsProvider> Function();
