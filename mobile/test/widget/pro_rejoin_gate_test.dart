import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:myweli/core/access/pro_access_guard.dart';
import 'package:myweli/core/access/pro_salon_scope.dart';
import 'package:myweli/core/di/dependency_injection.dart';
import 'package:myweli/core/push/push_registration.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/core/utils/team_error_messages.dart';
import 'package:myweli/models/api_response.dart';
import 'package:myweli/models/pro_membership.dart';
import 'package:myweli/models/provider_user.dart';
import 'package:myweli/models/team_member.dart';
import 'package:myweli/providers/pro_auth_provider.dart';
import 'package:myweli/providers/pro_team_provider.dart';
import 'package:myweli/screens/provider/auth/pro_login_screen.dart';
import 'package:myweli/screens/provider/team/pro_invitations_screen.dart';
import 'package:myweli/services/api/api_errors.dart';
import 'package:myweli/services/interfaces/pro_service_interface.dart';
import 'package:myweli/services/mock/mock_auth_service.dart';
import 'package:myweli/services/mock/mock_data.dart';
import 'package:myweli/services/mock/mock_device_registration_service.dart';
import 'package:myweli/services/mock/mock_pro_service.dart';
import 'package:myweli/services/mock/mock_pro_team_service.dart';
import 'package:myweli/services/mock/mock_push_notification_service.dart';
import 'package:myweli/widgets/common/app_button.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../a11y/_a11y.dart';
import '../support/fonts.dart';
import '../support/pump_app.dart';
import '../support/rejoin.dart';

/// The rejoin gate, as a person meets it (docs/design/pro-rejoin-gate.md §3–4):
/// a former member signs in and finds their invitation instead of being
/// thrown out — or, with none, stays on the sign-in screen under the banner —
/// and every way off the gate: « Rejoindre », « Refuser », « Déconnexion ».
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final team = _GateTeam();
  final storage = _HeldAuth();
  final probe = _HeldPro();

  setUpAll(() async {
    await initializeDateFormatting('fr_FR', null);
    await loadRealFonts(); // the 200% check measures text
    SharedPreferences.setMockInitialValues({});
    serviceLocator.authService = storage;
    serviceLocator.proService = probe;
    serviceLocator.proTeamService = team;
    serviceLocator.proPushRegistration = PushRegistration(
      push: MockPushNotificationService(),
      devices: MockDeviceRegistrationService(),
    );
  });

  setUp(() async {
    MockData.resetTeam();
    team.acceptAnswer = null;
    team.declineAnswer = null;
    team.holdAccept = null;
    team.holdDecline = null;
    storage
      ..holdMembershipClear = null
      ..holdCurrent = null;
    probe.hold = null;
    // The stores of earlier tests are disposed; a reset must not reach them.
    ProSalonScope.clear();
    await serviceLocator.authService.logoutProvider();
  });

  /// The app's routes the gate leads to — the shells as plain labels.
  GoRouter routerAt(String initial) => GoRouter(
    initialLocation: initial,
    routes: [
      GoRoute(path: '/pro/login', builder: (_, _) => const ProLoginScreen()),
      GoRoute(
        path: '/pro/invitations',
        builder: (_, _) => const ProInvitationsScreen(),
      ),
      for (final (path, label) in [
        ('/pro/dashboard', 'DASHBOARD'),
        ('/pro/staff', 'STAFF_SHELL'),
      ])
        GoRoute(
          path: path,
          builder: (_, _) => Scaffold(body: Text(label)),
        ),
    ],
  );

  /// The session navigates on its own (the gate, a sign-out) — on THIS
  /// router, as it does on the app's.
  Widget app() {
    final router = routerAt('/pro/login');
    return wrapApp(
      providers: [
        ChangeNotifierProvider(create: (_) => ProAuthProvider(router: router)),
        // Tracked, as main_pro.dart tracks it: the session's resets reach the
        // gate's cards here as they do in the app.
        ChangeNotifierProvider(
          create: (_) => ProSalonScope.track(ProTeamProvider()),
        ),
      ],
      routerConfig: router,
    );
  }

  /// [steps] × 400 ms of fake time: the mock calls chain (login, membership,
  /// invitations, the re-check, the sign-out), each a mock delay.
  Future<void> settle(WidgetTester tester, {int steps = 8}) async {
    for (var i = 0; i < steps; i++) {
      await tester.pump(const Duration(milliseconds: 400));
    }
  }

  Future<void> signInByEmail(WidgetTester tester, String email) async {
    await tester.pumpWidget(app());
    await settle(tester);
    await tester.enterText(find.byType(TextField).first, email);
    await tester.pump();
    await tester.tap(find.text('Continuer avec e-mail'));
    await settle(tester);
    await tester.enterText(
      find.byType(TextField).first,
      MockAuthService.demoOtp,
    );
    await tester.pump();
    await tester.tap(find.text('Se connecter'));
    await settle(tester);
  }

  /// Fatou revoked, invited again (as [role]), signing in: the gate.
  Future<void> reachGate(
    WidgetTester tester, {
    TeamRole role = TeamRole.reception,
    String? artistId,
    void Function()? alsoInvite,
  }) async {
    revokeMember(kFatouRow);
    await tester.runAsync(() => reinvite(team, role: role, artistId: artistId));
    alsoInvite?.call();
    await signInByEmail(tester, kFatou);
    expect(find.text('Vous êtes invité(e)'), findsOneWidget);
  }

  const banner = 'Votre accès à ce salon a été retiré.';

  // SYSTEM.md §13.4 « Titles are headings »: what a phone reads is
  // `headingLevel > 0` (docs/design/mobile-flutter-3.47-upgrade.md §3.1). The
  // gate's title is level 1; « Vous êtes invité(e) » sits under it, level 2.
  testWidgets('the gate\'s title and « Vous êtes invité(e) » are headings a '
      'phone reads, the second below the first', (tester) async {
    final handle = tester.ensureSemantics();
    await reachGate(tester);

    int level(String text) =>
        tester.getSemantics(find.text(text)).getSemanticsData().headingLevel;
    expect(level('Invitations'), 1);
    expect(level('Vous êtes invité(e)'), greaterThan(0));
    expect(level('Vous êtes invité(e)'), greaterThan(level('Invitations')));
    handle.dispose();
  });

  testWidgets('S11 — a revoked account with no invitation stays on the '
      'sign-in screen, the banner shown in place', (tester) async {
    revokeMember(kFatouRow);

    await signInByEmail(tester, kFatou);

    expect(find.text('DASHBOARD'), findsNothing);
    expect(find.text(banner), findsOneWidget);
    // Back on the options — the e-mail code was spent by the sign-in.
    expect(find.text('Continuer avec Google'), findsOneWidget);
    expect(find.text('Se connecter'), findsNothing);
  });

  testWidgets('S1 — a former member re-invited signs in onto « Invitations »: '
      'the card, no way back, « Déconnexion »', (tester) async {
    await reachGate(tester);

    expect(find.text('DASHBOARD'), findsNothing);
    expect(find.textContaining('Salon Excellence'), findsOneWidget);
    expect(find.textContaining('Réception'), findsOneWidget);
    expect(find.text('Rejoindre'), findsOneWidget);
    expect(find.text('Refuser'), findsOneWidget);
    expect(find.byType(BackButton), findsNothing);
    expect(find.byTooltip('Déconnexion'), findsOneWidget);
    // Signed in from nothing: no salon is known to have been lost, so no
    // banner above another salon's card.
    expect(find.textContaining('a été retiré'), findsNothing);
    expect(find.text('Aucune invitation en attente'), findsNothing);
  });

  testWidgets('S2 — « Rejoindre » as a Collaborateur: the staff shell, and '
      '« Vous avez rejoint Salon Excellence »', (tester) async {
    await reachGate(tester, role: TeamRole.staff, artistId: 'artist2');
    expect(find.textContaining('Collaborateur'), findsOneWidget);

    await tester.tap(find.text('Rejoindre'));
    await settle(tester, steps: 3);

    expect(find.text('STAFF_SHELL'), findsOneWidget);
    expect(find.text('Vous avez rejoint Salon Excellence'), findsOneWidget);
    expect(
      MockData.teamMembers.singleWhere((m) => m.id == kFatouRow).status,
      TeamMemberStatus.active,
    );
  });

  testWidgets('S2 — the seeded former member joins Beauté Divine as '
      'Réception: the dashboard', (tester) async {
    await signInByEmail(tester, 'ancien.membre@myweli.test');
    expect(find.textContaining('Beauté Divine'), findsOneWidget);

    await tester.tap(find.text('Rejoindre'));
    await settle(tester, steps: 3);

    expect(find.text('DASHBOARD'), findsOneWidget);
    expect(find.text('Vous avez rejoint Beauté Divine'), findsOneWidget);
  });

  testWidgets('S6 — « Refuser » on the last card: signed out, the sign-in '
      'banner, the row revoked again', (tester) async {
    await reachGate(tester);

    await tester.tap(find.text('Refuser'));
    await settle(tester);

    expect(find.text('Espace Pro'), findsWidgets, reason: 'the sign-in');
    expect(find.text(banner), findsOneWidget);
    expect(
      MockData.teamMembers.singleWhere((m) => m.id == kFatouRow).status,
      TeamMemberStatus.revoked,
    );
  });

  testWidgets('S7 — « Refuser » one card of two: the gate stays, with the '
      'other', (tester) async {
    await reachGate(tester, alsoInvite: inviteFromBeauteDivine);
    expect(find.text('Rejoindre'), findsNWidgets(2));

    await tester.tap(find.text('Refuser').first);
    await settle(tester, steps: 3);

    expect(find.text('Vous êtes invité(e)'), findsOneWidget);
    expect(find.textContaining('Beauté Divine'), findsOneWidget);
    expect(find.textContaining('Salon Excellence'), findsNothing);
    expect(find.text(banner), findsNothing);
  });

  testWidgets('S3 → S6 — « Rejoindre » on a card that expired meanwhile: '
      'signed out, the banner, and why', (tester) async {
    await reachGate(tester);
    expireInvitations();

    await tester.tap(find.text('Rejoindre'));
    await settle(tester, steps: 5);

    expect(find.text(banner), findsOneWidget);
    expect(find.text(teamErrorMessage('invitation_expired')), findsOneWidget);
    expect(find.text('Vous êtes invité(e)'), findsNothing);
  });

  testWidgets('S8 — « Déconnexion »: signed out to the sign-in banner', (
    tester,
  ) async {
    await reachGate(tester);

    await tester.tap(find.byTooltip('Déconnexion'));
    await settle(tester, steps: 3);

    expect(find.text(banner), findsOneWidget);
    expect(find.text('Continuer avec Google'), findsOneWidget);
  });

  testWidgets('S4 — « Rejoindre » offline: « Pas de connexion. Réessayez. », '
      'the card stays and answers again', (tester) async {
    await reachGate(tester);
    // What every API service answers offline — WITH its code. Scripted as
    // the bare sentence, this test passed while a phone said « Invitation
    // impossible à accepter. » (pro-app-batch7.md §11).
    team.acceptAnswer = networkError();

    await tester.tap(find.text('Rejoindre'));
    await settle(tester, steps: 2);

    expect(find.text('Pas de connexion. Réessayez.'), findsOneWidget);
    expect(find.text('Vous êtes invité(e)'), findsOneWidget);
    final rejoin = tester.widget<AppButton>(
      find.widgetWithText(AppButton, 'Rejoindre'),
    );
    expect(rejoin.onPressed, isNotNull, reason: 'the button answers again');
  });

  testWidgets('S5 — « Rejoindre » refused (forbidden): the invitee\'s '
      'sentence, not the owner\'s', (tester) async {
    await reachGate(tester);
    team.acceptAnswer = ApiResponse.error(
      teamErrorMessage('forbidden'),
      code: 'forbidden',
    );

    await tester.tap(find.text('Rejoindre'));
    await settle(tester, steps: 2);

    expect(find.text('Invitation impossible à accepter.'), findsOneWidget);
    expect(find.text(teamErrorMessage('forbidden')), findsNothing);
    expect(find.text('Vous êtes invité(e)'), findsOneWidget);
  });

  ProAuthProvider sessionOf(WidgetTester tester, Finder on) =>
      tester.element(on).read<ProAuthProvider>();

  Finder signOutButton() => find.widgetWithIcon(IconButton, Icons.logout);

  // ---- Review finding 1: the « no card left » exit re-checks first (§2.4) --

  testWidgets('S3 on the last card, already joined elsewhere — « Rejoindre » '
      'answers not_found because the row is ACTIVE: the joined salon, not a '
      'sign-out (§2.4)', (tester) async {
    await reachGate(tester, role: TeamRole.staff, artistId: 'artist2');
    // Accepted meanwhile — on the web, another device, or by a first
    // « Rejoindre » whose answer was lost: the row is active, the card gone.
    activateMember(kFatouRow);

    await tester.tap(find.text('Rejoindre'));
    await settle(tester, steps: 5);

    expect(find.text('STAFF_SHELL'), findsOneWidget);
    expect(find.textContaining('a été retiré'), findsNothing);
    expect(
      find.text(teamErrorMessage('not_found')),
      findsNothing,
      reason: '« Introuvable » over the salon she is in would contradict it',
    );
    final auth = sessionOf(tester, find.text('STAFF_SHELL'));
    expect(auth.isAuthenticated, isTrue, reason: 'not signed out');
    expect(auth.rejoinPending, isFalse);
    expect(auth.isStaff, isTrue);
  });

  testWidgets('S6 after joining another salon elsewhere — « Refuser » on the '
      'last card enters that salon, not a sign-out (§2.4)', (tester) async {
    await reachGate(tester);
    // Meanwhile Beauté Divine invited her, and she accepted on the web.
    inviteFromBeauteDivine();
    activateMember('mem_p2_second');

    await tester.tap(find.text('Refuser'));
    await settle(tester, steps: 5);

    expect(find.text('DASHBOARD'), findsOneWidget, reason: 'a Manager');
    expect(find.textContaining('a été retiré'), findsNothing);
    final auth = sessionOf(tester, find.text('DASHBOARD'));
    expect(auth.isAuthenticated, isTrue);
    expect(auth.salonName, 'Beauté Divine');
  });

  // ---- Review findings 2/15/9: « Déconnexion » and an accept in flight ------

  testWidgets('« Déconnexion » waits while « Rejoindre » is out — one answer '
      'at a time, the way out included', (tester) async {
    await reachGate(tester);
    final held = Completer<void>();
    team.holdAccept = held;

    await tester.tap(find.text('Rejoindre'));
    await settle(tester, steps: 2);

    expect(find.text('Vous êtes invité(e)'), findsOneWidget);
    expect(
      tester.widget<IconButton>(signOutButton()).onPressed,
      isNull,
      reason: 'a sign-out now is undone by the accept landing after it',
    );
    expect(find.byTooltip('Déconnexion'), findsOneWidget, reason: 'labelled');

    held.complete();
    await settle(tester, steps: 3);
    expect(find.text('DASHBOARD'), findsOneWidget);
  });

  testWidgets('« Déconnexion » waits while « Refuser » is out too', (
    tester,
  ) async {
    await reachGate(tester);

    await tester.tap(find.text('Refuser'));
    await tester.pump();

    expect(tester.widget<IconButton>(signOutButton()).onPressed, isNull);
    await settle(tester);
  });

  testWidgets('a sign-out that crosses an accept in flight stays signed out: '
      'the late answer neither enters the salon nor says « Vous avez '
      'rejoint »', (tester) async {
    await reachGate(tester);
    final held = Completer<void>();
    team.holdAccept = held;
    await tester.tap(find.text('Rejoindre'));
    await settle(tester, steps: 2);

    // Any way out while the answer is on its way (the button is held, but
    // the session can end by other paths).
    final auth = sessionOf(tester, find.byType(ProInvitationsScreen));
    // Not awaited here: its mock delays run on the test's fake clock.
    unawaited(auth.signOutRevoked());
    await settle(tester, steps: 3);
    expect(find.text(banner), findsOneWidget);

    held.complete();
    await settle(tester, steps: 3);

    expect(find.text('DASHBOARD'), findsNothing);
    expect(find.text('STAFF_SHELL'), findsNothing);
    expect(find.text('Vous avez rejoint Salon Excellence'), findsNothing);
    expect(find.text(banner), findsOneWidget, reason: 'still the sign-in');
    expect(auth.isAuthenticated, isFalse);
  });

  // ---- The answer that comes back to somebody else --------------------------
  // docs/design/pro-account-scope.md §13: the session ends under the gate (the
  // server refuses it), and the next person signs in on the salon's phone
  // before what the gate asked is answered. Each case holds another wait.
  for (final (name, script, hold) in [
    (
      '« Rejoindre », accepted',
      (WidgetTester t) async {},
      () => team.holdAccept = Completer<void>(),
    ),
    (
      '« Rejoindre » on a card that expired: the last look before the way out',
      (WidgetTester t) async => expireInvitations(),
      () => probe.hold = Completer<void>(),
    ),
    (
      '« Rejoindre » on a dead session: the look at what is stored',
      (WidgetTester t) async {
        team.acceptAnswer = ApiResponse.error(
          'Non connecté',
          code: 'unauthorized',
        );
        // What a refused refresh does: the STORED session is cleared.
        await t.runAsync(serviceLocator.authService.logoutProvider);
      },
      () => storage.holdCurrent = Completer<void>(),
    ),
  ]) {
    testWidgets('$name, answered to the next person: not a word', (
      tester,
    ) async {
      await reachGate(tester);
      final auth = sessionOf(tester, find.byType(ProInvitationsScreen));
      await script(tester);
      final answer = hold();
      await tester.tap(find.text('Rejoindre'));
      await settle(tester, steps: 3);

      unawaited(auth.signOutRevoked());
      await settle(tester, steps: 3);
      expect(auth.isAuthenticated, isFalse, reason: 'the scenario');
      unawaited(
        auth
            .requestEmailOtp('jean@salon-excellence.test')
            .then(
              (_) => auth.verifyEmailOtp(
                'jean@salon-excellence.test',
                MockAuthService.demoOtp,
              ),
            ),
      );
      await settle(tester, steps: 6);
      expect(
        auth.provider?.email,
        'jean@salon-excellence.test',
        reason: 'the scenario',
      );
      expect(find.byType(SnackBar), findsNothing, reason: 'the scenario');

      answer.complete();
      await settle(tester, steps: 4);

      expect(find.byType(SnackBar), findsNothing);
      expect(auth.provider?.email, 'jean@salon-excellence.test');
    });
  }

  testWidgets('« Refuser », refused once the gate is gone: breaks nothing, '
      'says nothing', (tester) async {
    await reachGate(tester);
    final auth = sessionOf(tester, find.byType(ProInvitationsScreen));
    team.declineAnswer = ApiResponse.error(
      'Non connecté',
      code: 'unauthorized',
    );
    final answer = team.holdDecline = Completer<void>();
    await tester.tap(find.text('Refuser'));
    await settle(tester, steps: 2);
    unawaited(auth.signOutRevoked());
    await settle(tester, steps: 3);
    expect(find.byType(ProInvitationsScreen), findsNothing, reason: 'gone');

    answer.complete();
    await settle(tester, steps: 3);

    expect(tester.takeException(), isNull);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text(banner), findsOneWidget, reason: 'still the sign-in');
  });

  // ---- Review finding 5: a session that died under the gate ----------------

  for (final (label, script) in <(String, void Function(_GateTeam))>[
    (
      '« Rejoindre »',
      (t) => t.acceptAnswer = ApiResponse.error(
        'Non connecté',
        code: 'unauthorized',
      ),
    ),
    (
      '« Refuser »',
      (t) => t.declineAnswer = ApiResponse.error(
        'Non connecté',
        code: 'unauthorized',
      ),
    ),
  ]) {
    testWidgets('$label on a session the server no longer accepts (a refused '
        'refresh cleared it): the sign-in, « Veuillez vous reconnecter. », '
        'never the same error forever', (tester) async {
      await reachGate(tester);
      script(team);
      // What a refused refresh does: RefreshingHttpClient clears the STORED
      // session, while the provider still holds the account in memory.
      await tester.runAsync(serviceLocator.authService.logoutProvider);

      await tester.tap(find.text(label.substring(2, label.length - 2)));
      await settle(tester, steps: 4);

      expect(find.text('Vous êtes invité(e)'), findsNothing);
      expect(find.text('Continuer avec Google'), findsOneWidget);
      expect(find.text('Veuillez vous reconnecter.'), findsOneWidget);
      expect(
        find.textContaining('a été retiré'),
        findsNothing,
        reason: 'the session expired; no access was withdrawn',
      );
      expect(
        sessionOf(tester, find.byType(ProLoginScreen)).isAuthenticated,
        isFalse,
      );
    });
  }

  // ---- The same 401 when the refresh failed in TRANSPORT ------------------
  // RefreshingHttpClient answers the original 401 both when the server
  // refuses the refresh (it clears the stored session) and when the refresh
  // POST never got an answer (it KEEPS the session). Only the first is a dead
  // session; the second is a bad network, and signing out would throw away a
  // valid session (found by the review of the fixes).
  for (final (label, script) in <(String, void Function(_GateTeam))>[
    (
      '« Rejoindre »',
      (t) => t.acceptAnswer = ApiResponse.error(
        'Non connecté',
        code: 'unauthorized',
      ),
    ),
    (
      '« Refuser »',
      (t) => t.declineAnswer = ApiResponse.error(
        'Non connecté',
        code: 'unauthorized',
      ),
    ),
  ]) {
    // Not « Pas de connexion »: a refresh nothing answered is no 401 any more
    // (RefreshingHttpClient answers null, and the card says that one itself).
    testWidgets('$label: a 401 while the session stands keeps it — « Une '
        'erreur est survenue. Réessayez. », the card stays', (tester) async {
      await reachGate(tester);
      script(team); // the stored session is NOT cleared

      final action = label.substring(2, label.length - 2);
      await tester.tap(find.text(action));
      await settle(tester, steps: 4);

      expect(find.text('Vous êtes invité(e)'), findsOneWidget);
      expect(find.text('Une erreur est survenue. Réessayez.'), findsOneWidget);
      expect(find.text('Veuillez vous reconnecter.'), findsNothing);
      expect(
        find.text(action),
        findsOneWidget,
        reason: 'the card answers again',
      );
      expect(
        sessionOf(tester, find.byType(ProInvitationsScreen)).isAuthenticated,
        isTrue,
      );
    });
  }

  // ---- Review finding 8: the failure lines are the web's and S5/S7's -------

  for (final (label, code, action, expected) in [
    ('decline 403', 'forbidden', 'Refuser', 'Refus impossible.'),
    ('decline 500', 'internal_error', 'Refuser', 'Refus impossible.'),
    (
      'accept 500',
      'internal_error',
      'Rejoindre',
      'Invitation impossible à accepter.',
    ),
  ]) {
    testWidgets('$label ($code): « $expected », the line the web shows', (
      tester,
    ) async {
      await reachGate(tester);
      if (action == 'Refuser') {
        team.declineAnswer = ApiResponse.error(
          teamErrorMessage(code),
          code: code,
        );
      } else {
        team.acceptAnswer = ApiResponse.error(
          teamErrorMessage(code),
          code: code,
        );
      }

      await tester.tap(find.text(action));
      await settle(tester, steps: 2);

      expect(find.text(expected), findsOneWidget);
      expect(find.text(teamErrorMessage(code)), findsNothing);
      expect(find.text('Vous êtes invité(e)'), findsOneWidget);
    });
  }

  // ---- Review finding 17: the splash opens the gate mid-entry (S9) ---------

  testWidgets('S9 — the splash opens the gate while the entry is still '
      'writing the session: the cards stay, never a spinner', (tester) async {
    final router = routerAt('/pro/dashboard');
    final held = Completer<void>();
    late ProAuthProvider auth;
    await tester.runAsync(() async {
      final mock = serviceLocator.authService as MockAuthService;
      await mock.requestProviderEmailOtp(kFatou);
      await mock.verifyProviderEmailOtp(kFatou, MockAuthService.demoOtp);
      auth = ProAuthProvider(router: router);
      await auth.ready;
      revokeMember(kFatouRow);
      await reinvite(team);
      // The entry's storage writes are slow — platform channels on a phone.
      storage.holdMembershipClear = held;
      ProAccessGuard.report('forbidden');
      for (var i = 0; i < 60 && !auth.rejoinPending; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    expect(auth.rejoinPending, isTrue, reason: 'the premise: mid-entry');
    final store = ProSalonScope.track(ProTeamProvider());
    await tester.pumpWidget(
      wrapApp(
        providers: [
          ChangeNotifierProvider<ProAuthProvider>.value(value: auth),
          ChangeNotifierProvider<ProTeamProvider>.value(value: store),
        ],
        routerConfig: router,
      ),
    );

    // The splash's spin ends inside the write: it reads rejoinPending and
    // goes to the gate (pro_splash_screen.dart), which seeds its cards.
    router.go('/pro/invitations');
    await tester.pump();
    await tester.pump();
    expect(find.text('Rejoindre'), findsOneWidget, reason: 'seeded');

    // The entry resumes.
    await tester.runAsync(() async {
      held.complete();
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();

    expect(
      find.text('Rejoindre'),
      findsOneWidget,
      reason: 'the reset of the lost salon must not empty the seeded cards',
    );
    expect(store.myInvitations.map((c) => c.id), [kFatouRow]);
  });

  /// Fatou, signed in and working, revoked and invited again — the guard's
  /// probe holds her on the gate. Built in real async (the mock delays),
  /// then mounted where the session already sent its router.
  Future<(ProAuthProvider, GoRouter)> gatedMidSession(
    WidgetTester tester,
  ) async {
    final router = routerAt('/pro/dashboard');
    late ProAuthProvider auth;
    await tester.runAsync(() async {
      final mock = serviceLocator.authService as MockAuthService;
      await mock.requestProviderEmailOtp(kFatou);
      await mock.verifyProviderEmailOtp(kFatou, MockAuthService.demoOtp);
      auth = ProAuthProvider(router: router);
      await auth.ready; // her membership: Salon Excellence
      revokeMember(kFatouRow);
      await reinvite(team);
      ProAccessGuard.report('forbidden'); // her next request, refused
      for (var i = 0; i < 60 && !auth.rejoinPending; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    expect(auth.rejoinPending, isTrue, reason: 'the premise: on the gate');
    return (auth, router);
  }

  testWidgets('mid-session — the gate names the salon that was lost', (
    tester,
  ) async {
    final (auth, router) = await gatedMidSession(tester);

    await tester.pumpWidget(
      wrapApp(
        providers: [
          ChangeNotifierProvider<ProAuthProvider>.value(value: auth),
          ChangeNotifierProvider(create: (_) => ProTeamProvider()),
        ],
        routerConfig: router,
      ),
    );
    // S1: the cards are there on the FIRST frame — the list the decision
    // fetched, not a load of its own (no spinner, no empty frame).
    expect(find.text('Rejoindre'), findsOneWidget);
    expect(find.text('Aucune invitation en attente'), findsNothing);
    await settle(tester, steps: 1);

    expect(
      find.text('Votre accès à Salon Excellence a été retiré.'),
      findsOneWidget,
    );
    expect(find.text('Vous êtes invité(e)'), findsOneWidget);
    expect(find.text('Rejoindre'), findsOneWidget);
  });

  testWidgets('the gate at 360dp and 200% text: whole, every target ≥48 and '
      'labelled', (tester) async {
    final semantics = tester.ensureSemantics();
    final (auth, router) = await gatedMidSession(tester);

    await pumpAtWidth(
      tester,
      width: 360,
      scale: 2,
      routerConfig: router,
      providers: [
        ChangeNotifierProvider<ProAuthProvider>.value(value: auth),
        ChangeNotifierProvider(create: (_) => ProTeamProvider()),
      ],
    );

    expect(find.text('Rejoindre'), findsOneWidget, reason: 'the gate is up');
    // §13.3: a control's label may wrap between words, never inside one. The
    // first Linux golden of this screen showed « Rejoind/re » — the card's
    // two actions side by side leave « Rejoindre » too little width at 2×.
    expectNoMidWordBreak(tester, 'Rejoindre', 'the gate at 360 × 2');
    expectNoMidWordBreak(tester, 'Refuser', 'the gate at 360 × 2');
    expectNoUndeclaredTruncation(tester, context: 'the gate at 360 × 2');
    expectAppBarTitleWhole(tester, at: 'the gate at 360 × 2');
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    semantics.dispose();
  });
}

/// The mock, with an accept and a decline a test can script (offline,
/// refused, a dead session) — and an accept a test can hold.
class _GateTeam extends MockProTeamService {
  ApiResponse<TeamMember>? acceptAnswer;
  ApiResponse<bool>? declineAnswer;

  /// Holds the accept's answer AFTER the mock served it: the server already
  /// joined the row (with the token the request was sent under), the answer
  /// is on its way.
  Completer<void>? holdAccept;
  Completer<void>? holdDecline;

  @override
  Future<ApiResponse<TeamMember>> acceptInvitation(String invitationId) async {
    final scripted = acceptAnswer;
    if (scripted == null) {
      final served = await super.acceptInvitation(invitationId);
      final hold = holdAccept;
      if (hold != null) await hold.future;
      return served;
    }
    await Future<void>.delayed(const Duration(milliseconds: 300));
    return scripted;
  }

  @override
  Future<ApiResponse<bool>> declineInvitation(String invitationId) async {
    final scripted = declineAnswer;
    if (scripted == null) return super.declineInvitation(invitationId);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final hold = holdDecline;
    if (hold != null) await hold.future;
    return scripted;
  }
}

/// The mock session store, with its « no salon cached » write held — the
/// secure-storage round trips the gate's entry awaits on a phone.
class _HeldAuth extends MockAuthService {
  Completer<void>? holdMembershipClear;

  /// The NEXT look at the stored account — that one only.
  Completer<void>? holdCurrent;

  @override
  Future<ProviderUser?> getCurrentProvider() async {
    final held = holdCurrent;
    holdCurrent = null;
    final answer = await super.getCurrentProvider();
    if (held != null) await held.future;
    return answer;
  }

  @override
  Future<void> cacheProviderMembership(ProMembership? membership) async {
    final hold = holdMembershipClear;
    if (membership == null && hold != null) {
      holdMembershipClear = null;
      await hold.future;
    }
    return super.cacheProviderMembership(membership);
  }
}

/// GET /me/provider, whose NEXT answer a test can hold — that one only: the
/// next person asks for theirs meanwhile.
class _HeldPro extends MockProService {
  Completer<void>? hold;

  @override
  Future<ApiResponse<MyProviderInfo>> getMyProvider({SalonId? salonId}) async {
    final held = hold;
    hold = null;
    final answer = await super.getMyProvider(salonId: salonId);
    if (held != null) await held.future;
    return answer;
  }
}
