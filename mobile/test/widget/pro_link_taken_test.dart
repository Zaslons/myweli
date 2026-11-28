import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:myweli/core/constants/failure_messages.dart';
import 'package:myweli/core/di/dependency_injection.dart';
import 'package:myweli/core/push/push_registration.dart';
import 'package:myweli/models/provider.dart';
import 'package:myweli/models/provider_user.dart';
import 'package:myweli/services/mock/mock_data.dart';
import 'package:myweli/services/mock/mock_device_registration_service.dart';
import 'package:myweli/services/mock/mock_pro_service.dart';
import 'package:myweli/services/mock/mock_pro_team_service.dart';
import 'package:myweli/services/mock/mock_push_notification_service.dart';
import 'package:myweli/widgets/common/app_button.dart';
import 'package:myweli/widgets/common/inline_feedback.dart';
import 'package:myweli/widgets/common/phone_number_field.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/pro_sign_up.dart';

/// B16.4b (docs/design/auth-store-twins.md §5.6, decision 284): « relié à un
/// autre compte Google » on the two screens that meet it — the sign-in and
/// the Android sign-up — as the form's line, a live region, in view at 200 %
/// text on a small phone, with no sign-up nudge, and the sign-up never
/// registering after it. The mock's stand-in for « an account linked to
/// another Google account » is one address (`MockAuthService`), as its
/// no-account identity is a settable one (pro-android-signup.md §5.2).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final mock = ScriptedSignUpAuth();
  final h = SignUpHarness();
  late final List<ProviderUser> seededAccounts;
  late final List<Provider> seededSalons;

  const sentence =
      'Votre compte MyWeli Pro est relié à un autre compte Google. '
      'Connectez-vous avec celui-là, ou avec un code reçu par e-mail.';
  // The mock's linked-elsewhere identity (written out: it is the contract the
  // mock keeps).
  const linkedElsewhere = 'relie.ailleurs@salon.test';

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
    mock.proGoogleEmail = linkedElsewhere;
    await mock.logoutProvider();
  });

  /// 360 × 640 at 200 % text: the floor where a long sentence leaves the view.
  void smallAndLarge(WidgetTester tester) {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }

  Finder inFeedback(String text) => find.descendant(
    of: find.byType(InlineFeedback),
    matching: find.text(text),
  );

  void expectTheLine(WidgetTester tester) {
    expect(find.text(sentence), findsOneWidget, reason: 'the line, once');
    expect(
      inFeedback(sentence),
      findsOneWidget,
      reason: 'the form\'s line — a live region, read whole',
    );
    final feedback = tester.widget<InlineFeedback>(
      find.ancestor(
        of: find.text(sentence),
        matching: find.byType(InlineFeedback),
      ),
    );
    expect(feedback.kind.name, 'error');
    expect(
      find.text(kNoProAccountMessage),
      findsNothing,
      reason: 'an account exists: never « no account »',
    );
    final rect = tester.getRect(find.text(sentence));
    expect(rect.top, lessThan(640), reason: 'in view');
    expect(rect.bottom, greaterThan(0));
    expect(tester.takeException(), isNull, reason: 'no overflow at 200 %');
  }

  testWidgets('the sign-in with Google: « relié à un autre compte Google », '
      'the form\'s line, in view at 200 % text', (tester) async {
    smallAndLarge(tester);
    await tester.pumpWidget(h.app());
    await settle(tester);

    await tapOn(tester, find.text('Continuer avec Google'));
    await settle(tester);

    expect(h.auth.errorCode, 'social_link_taken');
    expectTheLine(tester);
    // The way in is one tap away: the e-mail code, on the same screen.
    expect(find.text('Continuer avec e-mail'), findsOneWidget);
  });

  testWidgets('the Android sign-up with Google: the same line, and the sign-up '
      'stops there — never a register', (tester) async {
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
    await tapOn(tester, find.text('Continuer avec Google'));
    await settle(tester);

    expect(mock.googleChecks, 1, reason: 'the premise: the check ran');
    expect(mock.registers, 0, reason: 'never a register after the refusal');
    expect(find.text(sentence), findsOneWidget);
    expect(inFeedback(sentence), findsOneWidget);
    expect(
      find.text('Créer mon compte'),
      findsWidgets,
      reason: 'still on the sign-up (its title)',
    );
    expect(
      find.widgetWithText(AppButton, 'Continuer avec Google'),
      findsOneWidget,
      reason: 'the identities are still offered, the e-mail code among them',
    );
  });
}
