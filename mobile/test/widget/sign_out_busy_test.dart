import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:myweli/core/di/dependency_injection.dart';
import 'package:myweli/core/push/push_registration.dart';
import 'package:myweli/providers/auth_provider.dart';
import 'package:myweli/providers/favorites_provider.dart';
import 'package:myweli/providers/pro_auth_provider.dart';
import 'package:myweli/providers/pro_team_provider.dart';
import 'package:myweli/screens/profile/profile_screen.dart';
import 'package:myweli/screens/provider/profile/pro_profile_screen.dart';
import 'package:myweli/services/mock/mock_auth_service.dart';
import 'package:myweli/services/mock/mock_data.dart';
import 'package:myweli/services/mock/mock_device_registration_service.dart';
import 'package:myweli/services/mock/mock_favorites_service.dart';
import 'package:myweli/services/mock/mock_pro_service.dart';
import 'package:myweli/services/mock/mock_pro_team_service.dart';
import 'package:myweli/services/mock/mock_push_notification_service.dart';
import 'package:myweli/widgets/common/app_button.dart';
import 'package:myweli/widgets/common/loading_indicator.dart';
import 'package:myweli/widgets/provider/pro_salon_gate.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/pump_app.dart';
import '../support/secure_storage.dart';
import '../support/settle.dart';
import '../support/sign_in.dart';

/// A sign-out now asks the server first, and can take a few seconds on a bad
/// network (F3, docs/design/backend-session-end.md §16): its control says so,
/// and is not tapped twice.
class _Auth extends MockAuthService {
  /// Made inside each test: a future made outside the test's own zone is not
  /// moved by its clock.
  late Completer<void> hold;
  int signOuts = 0;

  @override
  Future<void> logout() async {
    signOuts++;
    await hold.future;
    await super.logout();
  }

  @override
  Future<void> logoutProvider() async {
    signOuts++;
    await hold.future;
    await super.logoutProvider();
  }
}

void main() {
  final auth = _Auth();

  setUpAll(() {
    SharedPreferences.setMockInitialValues({});
    stubSecureStorage();
    serviceLocator
      ..authService = auth
      ..favoritesService = MockFavoritesService()
      ..proService = MockProService()
      ..proTeamService = MockProTeamService()
      ..pushRegistration = PushRegistration(
        push: MockPushNotificationService(),
        devices: MockDeviceRegistrationService(),
      )
      ..proPushRegistration = PushRegistration(
        push: MockPushNotificationService(),
        devices: MockDeviceRegistrationService(),
      );
  });
  setUp(() {
    MockData.resetTeam();
    auth.signOuts = 0;
  });

  late GoRouter router;

  Future<void> pump(
    WidgetTester tester,
    Widget screen,
    List<ChangeNotifierProvider> providers,
  ) async {
    auth.hold = Completer();
    await tester.pumpWidget(
      wrapApp(
        providers: providers,
        routerConfig: router = GoRouter(
          initialLocation: '/here',
          routes: [
            GoRoute(path: '/here', builder: (_, _) => screen),
            GoRoute(
              path: '/elsewhere',
              builder: (_, _) => const Scaffold(body: Text('AILLEURS')),
            ),
            GoRoute(
              path: '/home',
              builder: (_, _) => const Scaffold(body: Text('ACCUEIL')),
            ),
            GoRoute(
              path: '/pro/login',
              builder: (_, _) => const Scaffold(body: Text('CONNEXION')),
            ),
          ],
        ),
      ),
    );
    await settleMocks(tester, rounds: 3);
  }

  /// The button is found by what it says before, and stays the same widget
  /// while it says nothing.
  AppButton button(WidgetTester tester) => tester.widget<AppButton>(
    find.byWidgetPredicate((w) => w is AppButton && w.text == 'Déconnexion'),
  );

  testWidgets('« Profil »: « Déconnexion » waits for the server', (
    tester,
  ) async {
    final provider = await signInConsumer(tester);
    await pump(tester, const ProfileScreen(), [
      ChangeNotifierProvider<AuthProvider>.value(value: provider),
      ChangeNotifierProvider<FavoritesProvider>(
        create: (_) => FavoritesProvider(),
      ),
    ]);
    expect(button(tester).isLoading, isFalse);
    await tester.ensureVisible(find.text('Déconnexion'));
    await tester.tap(find.text('Déconnexion'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Se déconnecter'));
    await settleMocks(tester, rounds: 2);

    expect(auth.signOuts, 1, reason: 'the scenario: asked, not answered');
    expect(provider.isAuthenticated, isTrue);
    expect(button(tester).isLoading, isTrue);

    auth.hold.complete();
    await settleMocks(tester, rounds: 3);
    expect(provider.isSigningOut, isFalse);
    expect(find.text('ACCUEIL'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('« Profil » (Pro): the same, and one sign-out for two taps', (
    tester,
  ) async {
    final provider = await signInPro(tester);
    await pump(tester, const ProProfileScreen(), [
      ChangeNotifierProvider<ProAuthProvider>.value(value: provider),
      ChangeNotifierProvider<ProTeamProvider>(create: (_) => ProTeamProvider()),
    ]);
    final target = find.byWidgetPredicate(
      (w) => w is AppButton && w.text == 'Déconnexion',
    );
    await tester.scrollUntilVisible(target, 200);
    expect(button(tester).isLoading, isFalse);
    await tester.tap(target);
    await settleMocks(tester, rounds: 2);
    expect(button(tester).isLoading, isTrue);

    await tester.tap(target, warnIfMissed: false);
    await settleMocks(tester, rounds: 2);
    expect(auth.signOuts, 1);

    auth.hold.complete();
    await settleMocks(tester, rounds: 3);
    expect(provider.isSigningOut, isFalse);
    expect(find.text('CONNEXION'), findsOneWidget);
  });

  // Both profiles are pushed over a tab. Left while the sign-out runs, they
  // took its end with them: no sign-in page (Pro), no word of it (client).
  testWidgets('« Profil » left meanwhile: the sign-out still lands, and says '
      'it', (tester) async {
    final provider = await signInConsumer(tester);
    await pump(tester, const ProfileScreen(), [
      ChangeNotifierProvider<AuthProvider>.value(value: provider),
      ChangeNotifierProvider<FavoritesProvider>(
        create: (_) => FavoritesProvider(),
      ),
    ]);
    await tester.ensureVisible(find.text('Déconnexion'));
    await tester.tap(find.text('Déconnexion'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Se déconnecter'));
    await settleMocks(tester, rounds: 2);
    router.go('/elsewhere');
    await settleMocks(tester, rounds: 2);
    expect(find.byType(ProfileScreen), findsNothing, reason: 'the scenario');

    auth.hold.complete();
    await settleMocks(tester, rounds: 3);

    expect(find.text('ACCUEIL'), findsOneWidget);
    expect(find.text('Vous êtes déconnecté·e.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('« Profil » (Pro) left meanwhile: the sign-in page all the '
      'same', (tester) async {
    final provider = await signInPro(tester);
    await pump(tester, const ProProfileScreen(), [
      ChangeNotifierProvider<ProAuthProvider>.value(value: provider),
      ChangeNotifierProvider<ProTeamProvider>(create: (_) => ProTeamProvider()),
    ]);
    final target = find.byWidgetPredicate(
      (w) => w is AppButton && w.text == 'Déconnexion',
    );
    await tester.scrollUntilVisible(target, 200);
    await tester.tap(target);
    await settleMocks(tester, rounds: 2);
    router.go('/elsewhere');
    await settleMocks(tester, rounds: 2);

    auth.hold.complete();
    await settleMocks(tester, rounds: 3);

    expect(find.text('CONNEXION'), findsOneWidget);
  });

  // A second one would run on once the first is done, and end the session of
  // whoever signed in between (consumer-account-scope.md §12.1).
  testWidgets('two sign-outs asked at once are one', (tester) async {
    final provider = await signInConsumer(tester);
    auth.hold = Completer();
    final both = [provider.logout(), provider.logout()];
    await tester.pump(const Duration(seconds: 1));
    expect(auth.signOuts, 1);
    auth.hold.complete();
    await settleMocks(tester, rounds: 3);
    await Future.wait(both);
    expect(provider.isAuthenticated, isFalse);
    expect(provider.isSigningOut, isFalse);
  });

  testWidgets('two sign-outs asked at once are one (Pro)', (tester) async {
    final provider = await signInPro(tester);
    auth.hold = Completer();
    final both = [provider.logout(), provider.logout()];
    await tester.pump(const Duration(seconds: 1));
    expect(auth.signOuts, 1);
    auth.hold.complete();
    await settleMocks(tester, rounds: 3);
    await Future.wait(both);
    expect(provider.isAuthenticated, isFalse);
    expect(provider.isSigningOut, isFalse);
  });

  // Offline is what this screen is for: the sign-out that takes longest.
  testWidgets('« Impossible de charger votre salon »: the way out waits too', (
    tester,
  ) async {
    final provider = await signInPro(tester);
    await pump(tester, ProSalonUnavailableScreen(onSignOut: provider.logout), [
      ChangeNotifierProvider<ProAuthProvider>.value(value: provider),
    ]);
    final out = find.ancestor(
      of: find.byIcon(Icons.logout),
      matching: find.byType(IconButton),
    );
    expect(tester.widget<IconButton>(out).onPressed, isNotNull);
    await tester.tap(out);
    await settleMocks(tester, rounds: 2);

    expect(auth.signOuts, 1);
    expect(tester.widget<IconButton>(out).onPressed, isNull);
    expect(find.byType(LoadingIndicator), findsOneWidget);

    auth.hold.complete();
    await settleMocks(tester, rounds: 3);
    expect(provider.isAuthenticated, isFalse);
  });
}
