import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:myweli/core/access/account_scope.dart';
import 'package:myweli/core/auth/open_sign_in.dart';
import 'package:myweli/core/constants/failure_messages.dart';
import 'package:myweli/core/di/dependency_injection.dart';
import 'package:myweli/core/push/push_message_handler.dart';
import 'package:myweli/core/push/push_registration.dart';
import 'package:myweli/core/router/app_router.dart';
import 'package:myweli/core/router/missing_page.dart';
import 'package:myweli/main.dart';
import 'package:myweli/providers/auth_provider.dart';
import 'package:myweli/screens/auth/login_screen.dart';
import 'package:myweli/screens/missing/missing_page_screen.dart';
import 'package:myweli/services/mock/mock_appointment_service.dart';
import 'package:myweli/services/mock/mock_auth_service.dart';
import 'package:myweli/services/mock/mock_device_registration_service.dart';
import 'package:myweli/services/mock/mock_favorites_service.dart';
import 'package:myweli/services/mock/mock_locality_service.dart';
import 'package:myweli/services/mock/mock_messaging_service.dart';
import 'package:myweli/services/mock/mock_notification_service.dart';
import 'package:myweli/services/mock/mock_provider_service.dart';
import 'package:myweli/services/mock/mock_push_notification_service.dart';
import 'package:myweli/services/mock/mock_review_service.dart';
import 'package:myweli/widgets/common/account_loader.dart';
import 'package:myweli/widgets/common/app_button.dart';
import 'package:myweli/widgets/common/session_ended_notice.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/pump_app.dart';
import '../support/secure_storage.dart';
import '../support/settle.dart';
import '../support/surface.dart';

/// A sign-in always answers, and frees [SignInGate], wherever it was asked from
/// (docs/design/consumer-signin-push.md §2.1).
///
/// On a page that does not exist, go_router used to draw its own error page and
/// nothing else: whatever was pushed over it was in the stack and never on the
/// screen. The sign-in was one of those. Its screen was never built, so nobody
/// answered, and the gate stayed shut until the app restarted: no other sign-in,
/// and no tapped notification. « Page introuvable » is a page like any other
/// (`missing_page_test.dart`), and the sign-in opens over it.
///
/// The app's own router, stores and root widgets.
void main() {
  final auth = MockAuthService();

  setUpAll(() async {
    await initializeDateFormatting('fr_FR', null);
    stubSecureStorage();
    final push = MockPushNotificationService();
    serviceLocator
      ..authService = auth
      ..appointmentService = MockAppointmentService()
      ..favoritesService = MockFavoritesService()
      ..reviewService = MockReviewService()
      ..notificationService = MockNotificationService()
      ..providerService = MockProviderService()
      ..localityService = MockLocalityService()
      ..messagingService = MockMessagingService()
      ..pushNotificationService = push
      ..pushRegistration = PushRegistration(
        push: push,
        devices: MockDeviceRegistrationService(),
      );
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AccountScope.clear();
  });
  tearDown(SignInGate.reset);

  late AuthProvider session;
  late GoRouter router;

  List<String> stack() => [
    for (final page in router.routerDelegate.currentConfiguration.matches)
      page.matchedLocation,
  ];

  Future<void> settle(WidgetTester tester) => settleMocks(tester, rounds: 4);

  /// The app as it runs, its client signed in, on Accueil.
  Future<void> launch(WidgetTester tester) async {
    pinSurface(tester, size: const Size(800, 2400));
    // In the test's own time, not `signInConsumer`'s real one: the notice hears
    // the session through this store.
    await auth.expireSession();
    session = AuthProvider();
    final sent = session.requestEmailOtp('awa@myweli.test');
    await tester.pump(const Duration(milliseconds: 400));
    expect(await sent, isTrue, reason: 'the scenario');
    final signedIn = session.verifyEmailOtp(
      'awa@myweli.test',
      MockAuthService.demoOtp,
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(await signedIn, isTrue, reason: 'the scenario');
    router = AppRouter.build()..go('/home');
    addTearDown(router.dispose);
    await tester.pumpWidget(
      wrapApp(
        routerConfig: router,
        providers: consumerAppProviders(session),
        builder: (_, child) => SessionEndedNotice(
          router: router,
          child: AccountLoader(child: child!),
        ),
      ),
    );
    await settle(tester);
  }

  /// The server ends the session on a page the app does not have, and
  /// « Se connecter » is touched on the bar that says so.
  Future<void> signInFromTheMissingPage(WidgetTester tester) async {
    await launch(tester);
    router.go('/nowhere');
    await settle(tester);
    expect(stack(), ['/home', kMissingPagePath], reason: 'the scenario');
    await auth.expireSession();
    await settle(tester);
    expect(session.isAuthenticated, isFalse, reason: 'the scenario');
    expect(find.text(kSessionEndedMessage), findsOneWidget);
    await tester.tap(find.widgetWithText(SnackBarAction, 'Se connecter'));
    await settle(tester);
  }

  testWidgets('from a page that does not exist, the sign-in is on the screen, '
      'with its reason', (tester) async {
    await signInFromTheMissingPage(tester);
    expect(tester.takeException(), isNull);
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.text(SignInReason.sessionEnded.line), findsOneWidget);
    expect(stack(), ['/home', kMissingPagePath, '/login']);
    expect(SignInGate.isOpen.value, isTrue);
  });

  testWidgets('…« Fermer » goes back to it, and the next sign-in opens', (
    tester,
  ) async {
    await signInFromTheMissingPage(tester);
    await tester.tap(find.byTooltip('Fermer'));
    await settle(tester);
    expect(stack(), ['/home', kMissingPagePath]);
    expect(find.byType(MissingPageScreen), findsOneWidget);
    expect(SignInGate.isOpen.value, isFalse);

    unawaited(router.push('/bookings'));
    await settle(tester);
    await tester.tap(find.widgetWithText(AppButton, 'Se connecter'));
    await settle(tester);
    expect(find.byType(LoginScreen), findsOneWidget);
  });

  for (final (who, email, beneath) in [
    ('she', 'awa@myweli.test', ['/home', kMissingPagePath]),
    // Decision 315: it was not theirs (consumer-account-scope.md §13).
    ('someone else', 'binta@myweli.test', ['/home']),
  ]) {
    testWidgets(
      '…signed in, $who: over ${beneath.last}, where the notification '
      'that waited opens',
      (tester) async {
        await signInFromTheMissingPage(tester);
        // main.dart's wiring, without Firebase.
        final handler = PushMessageHandler(
          navigate: (route) async => router.push<Object?>(route),
          ready: SignInGate.whenClosed,
          allowedRoutePrefixes: kConsumerRoutePrefixes,
          isAuthenticated: () => session.isAuthenticated,
        );
        unawaited(handler.handleData(const {'route': '/bookings'}));

        Finder field() => find.descendant(
          of: find.byType(LoginScreen),
          matching: find.byType(TextField),
        );
        await tester.enterText(field().first, email);
        await tester.tap(
          find.widgetWithText(AppButton, 'Continuer avec e-mail'),
        );
        await settle(tester);
        await tester.enterText(field().first, MockAuthService.demoOtp);
        await tester.tap(find.widgetWithText(AppButton, 'Se connecter'));
        await settle(tester);
        // A new account gives its number; the sign-in is still open meanwhile.
        expect(session.user?.email, email, reason: 'the scenario');
        expect(stack().last, '/login');
        await tester.enterText(field().first, '0700000001');
        await tester.tap(find.widgetWithText(AppButton, 'Continuer'));
        await settle(tester);
        expect(SignInGate.isOpen.value, isFalse);
        expect(stack(), [...beneath, '/bookings']);
        await settle(tester);
      },
    );
  }

  testWidgets('taken out of the stack before it was drawn, it answers all the '
      'same', (tester) async {
    await launch(tester);
    bool? answer;
    unawaited(openSignIn(router).then((a) => answer = a));
    router.go('/bookings'); // the same instant: no frame between the two
    await settle(tester);
    expect(find.byType(LoginScreen), findsNothing, reason: 'the scenario');
    expect(answer, isFalse);
    expect(SignInGate.isOpen.value, isFalse);
  });
}
