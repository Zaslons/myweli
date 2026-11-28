import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:myweli/core/constants/failure_messages.dart';
import 'package:myweli/core/di/dependency_injection.dart';
import 'package:myweli/core/push/push_registration.dart';
import 'package:myweli/models/provider.dart';
import 'package:myweli/models/provider_user.dart';
import 'package:myweli/providers/pro_auth_provider.dart';
import 'package:myweli/screens/provider/auth/pro_login_screen.dart';
import 'package:myweli/services/mock/mock_auth_service.dart';
import 'package:myweli/services/mock/mock_data.dart';
import 'package:myweli/services/mock/mock_device_registration_service.dart';
import 'package:myweli/services/mock/mock_pro_service.dart';
import 'package:myweli/services/mock/mock_pro_team_service.dart';
import 'package:myweli/services/mock/mock_push_notification_service.dart';
import 'package:myweli/widgets/common/app_button.dart';
import 'package:myweli/widgets/common/inline_feedback.dart';
import 'package:myweli/widgets/common/phone_number_field.dart';
import 'package:provider/provider.dart' show ChangeNotifierProvider;
import 'package:shared_preferences/shared_preferences.dart';

import '../support/pro_sign_up.dart';
import '../support/pump_app.dart';

/// B16.4b (docs/design/auth-store-twins.md §5.6, decision 284): « relié à un
/// autre compte Google » (or « identifiant Apple ») on the screens that meet
/// it — the sign-in, Android and iOS, and the Android sign-up — as the form's
/// line, a live region, wholly in view at 200 % text on a small phone after a
/// tap where the button sits, with no « Pas encore de compte ? » under it, and
/// the way in it names one tap away: the e-mail code, which then signs the
/// account in. The mock's stand-in for « an account linked to another Google
/// account » is one address (`MockAuthService.mockProLinkedElsewhereEmail`),
/// with an account seeded behind it (`MockData.providerUsers`).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final mock = ScriptedSignUpAuth();
  final h = SignUpHarness();
  late final List<ProviderUser> seededAccounts;
  late final List<Provider> seededSalons;

  const google =
      'Votre compte MyWeli Pro est relié à un autre compte Google. '
      'Connectez-vous avec celui-là, ou avec un code reçu par e-mail.';
  const apple =
      'Votre compte MyWeli Pro est relié à un autre identifiant Apple. '
      'Connectez-vous avec celui-là, ou avec un code reçu par e-mail.';
  const linkedElsewhere = MockAuthService.mockProLinkedElsewhereEmail;
  const height = 640.0;

  setUpAll(() async {
    await initializeDateFormatting('fr_FR', null);
    SharedPreferences.setMockInitialValues({});
    seededAccounts = List.of(MockData.providerUsers);
    seededSalons = List.of(MockData.providers);
    serviceLocator
      ..authService = mock
      ..proService = MockProService()
      ..proTeamService = MockProTeamService()
      ..proPushRegistration = PushRegistration(
        push: MockPushNotificationService(),
        devices: MockDeviceRegistrationService(),
      );
  });

  setUp(() async {
    MockData.resetTeam();
    MockData.providerUsers
      ..clear()
      ..addAll(seededAccounts);
    MockData.providers
      ..clear()
      ..addAll(seededSalons);
    mock.reset();
    mock
      ..proGoogleEmail = linkedElsewhere
      ..proAppleEmail = linkedElsewhere;
    await mock.logoutProvider();
  });

  /// 360 × 640 at 200 % text: the floor where a long sentence leaves the view.
  void smallAndLarge(WidgetTester tester) {
    tester.view.physicalSize = const Size(360, height);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }

  /// A tap where a person finds the button: scrolled up from below only as
  /// far as it takes to show it — never snapped to the top of the view, as
  /// `ensureVisible` would — so the line's place after the tap is the one
  /// the person gets.
  Future<void> tapWhereItSits(WidgetTester tester, Finder button) async {
    await tester.scrollUntilVisible(
      button,
      60,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump();
    await tester.tap(button);
  }

  Finder inFeedback(String text) => find.descendant(
    of: find.byType(InlineFeedback),
    matching: find.text(text),
  );

  /// The line: once, the form's error, a live region, wholly in view.
  void expectTheLine(WidgetTester tester, String sentence) {
    expect(find.text(sentence), findsOneWidget, reason: 'the line, once');
    expect(inFeedback(sentence), findsOneWidget, reason: 'the form\'s line');
    final feedback = find.ancestor(
      of: find.text(sentence),
      matching: find.byType(InlineFeedback),
    );
    expect(tester.widget<InlineFeedback>(feedback).kind.name, 'error');
    // Announced: the live-region flag on the node that holds the sentence,
    // or on one of its ancestors.
    var node = tester.getSemantics(find.text(sentence));
    var live = false;
    for (SemanticsNode? n = node; n != null; n = n.parent) {
      if (n.getSemanticsData().flagsCollection.isLiveRegion) {
        live = true;
        break;
      }
    }
    expect(live, isTrue, reason: 'a live region: TalkBack reads it whole');
    final rect = tester.getRect(find.text(sentence));
    expect(rect.top, greaterThanOrEqualTo(0), reason: 'wholly in view: top');
    expect(
      rect.bottom,
      lessThanOrEqualTo(height),
      reason: 'wholly in view: bottom (${rect.bottom})',
    );
    expect(
      find.text(kNoProAccountMessage),
      findsNothing,
      reason: 'an account exists: never « no account »',
    );
  }

  testWidgets('the Android sign-in with Google: the line, wholly in view at '
      '200 % text, and no « Pas encore de compte ? » under it', (tester) async {
    final handle = tester.ensureSemantics();
    smallAndLarge(tester);
    await tester.pumpWidget(h.app());
    await settle(tester);

    await tapWhereItSits(tester, find.text('Continuer avec Google'));
    await settle(tester);

    expect(h.auth.errorCode, 'social_link_taken');
    expectTheLine(tester, google);
    expect(
      find.text('Pas encore de compte ?'),
      findsNothing,
      reason: 'the account exists: no sign-up nudge under the line',
    );
    expect(find.text('Créer le compte de mon salon'), findsNothing);
    expect(
      find.text('Continuer avec e-mail'),
      findsOneWidget,
      reason: 'the way in the line names, on the same screen',
    );
    handle.dispose();
  });

  testWidgets('following the line: the e-mail code signs the account in', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(h.app());
    await settle(tester);
    await tapOn(tester, find.text('Continuer avec Google'));
    await settle(tester);
    expect(find.text(google), findsOneWidget, reason: 'the premise');

    await tester.enterText(input('Votre e-mail'), linkedElsewhere);
    await tapOn(tester, find.text('Continuer avec e-mail'));
    await settle(tester);
    await tester.enterText(input('Code à 6 chiffres'), MockAuthService.demoOtp);
    await tapOn(tester, find.text('Se connecter'));
    await settle(tester);

    expect(h.auth.provider?.email, linkedElsewhere);
  });

  testWidgets('the Android sign-up with Google at 200 % text: the line, in '
      'view; « Se connecter »; the e-mail code still offered; never a '
      'register', (tester) async {
    // Filled on a tall surface (every tap a real one), then the floor phone
    // at 200 % text for the tap and what follows it.
    tester.view.physicalSize = const Size(800, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(h.app());
    await settle(tester);
    await tapOn(tester, find.text('Créer le compte de mon salon'));
    await settle(tester);
    await tester.enterText(input('Nom de l’entreprise'), 'Salon Awa');
    await tapOn(tester, find.text('Institut de manucure'));
    await tester.enterText(
      find.descendant(
        of: find.byType(PhoneNumberField),
        matching: find.byType(TextField),
      ),
      '0707010101',
    );
    await tester.enterText(input('Adresse'), 'Rue des Jardins, Cocody');
    await tester.pump();
    smallAndLarge(tester);
    await tester.pump();
    final handle = tester.ensureSemantics();
    await tapWhereItSits(
      tester,
      find.widgetWithText(AppButton, 'Continuer avec Google'),
    );
    await settle(tester);

    expect(mock.googleChecks, 1, reason: 'the premise: the check ran');
    expect(mock.registers, 0, reason: 'never a register after the refusal');
    expectTheLine(tester, google);
    expect(
      find.widgetWithText(AppButton, 'Se connecter'),
      findsOneWidget,
      reason: '« Connectez-vous » has a button on this screen',
    );
    expect(
      find.text('Continuer avec e-mail'),
      findsOneWidget,
      reason: 'the e-mail code is still offered',
    );
    handle.dispose();
  });

  testWidgets('the iOS sign-in with Apple: « relié à un autre identifiant '
      'Apple », the form\'s line', (tester) async {
    // `flutter test` reports android, where the Apple button does not exist.
    // Reset in a `finally`: the framework checks the debug variables at the
    // end of the body, before tearDowns run.
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      final handle = tester.ensureSemantics();
      smallAndLarge(tester);
      final router = GoRouter(
        initialLocation: '/pro/login',
        routes: [
          GoRoute(
            path: '/pro/login',
            builder: (_, _) => const ProLoginScreen(),
          ),
        ],
      );
      await tester.pumpWidget(
        wrapApp(
          providers: [ChangeNotifierProvider(create: (_) => ProAuthProvider())],
          routerConfig: router,
        ),
      );
      await settle(tester);

      await tapWhereItSits(tester, find.text('Continuer avec Apple'));
      await settle(tester);

      expectTheLine(tester, apple);
      handle.dispose();
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
