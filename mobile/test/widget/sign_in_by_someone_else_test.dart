import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
import 'package:myweli/core/utils/app_clock.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/main.dart';
import 'package:myweli/models/api_response.dart';
import 'package:myweli/models/appointment.dart';
import 'package:myweli/models/provider.dart' as models;
import 'package:myweli/providers/auth_provider.dart';
import 'package:myweli/screens/appointments/appointment_detail_screen.dart';
import 'package:myweli/screens/appointments/my_bookings_screen.dart';
import 'package:myweli/screens/auth/login_screen.dart';
import 'package:myweli/screens/booking/booking_confirmation_screen.dart';
import 'package:myweli/screens/booking/booking_hub_screen.dart';
import 'package:myweli/screens/home/home_screen.dart';
import 'package:myweli/screens/profile/data_export_screen.dart';
import 'package:myweli/screens/profile/edit_profile_screen.dart';
import 'package:myweli/screens/providers/provider_detail_screen.dart';
import 'package:myweli/services/mock/mock_appointment_service.dart';
import 'package:myweli/services/mock/mock_auth_service.dart';
import 'package:myweli/services/mock/mock_data.dart';
import 'package:myweli/services/mock/mock_device_registration_service.dart';
import 'package:myweli/services/mock/mock_favorites_service.dart';
import 'package:myweli/services/mock/mock_image_upload_service.dart';
import 'package:myweli/services/mock/mock_locality_service.dart';
import 'package:myweli/services/mock/mock_messaging_service.dart';
import 'package:myweli/services/mock/mock_notification_service.dart';
import 'package:myweli/services/mock/mock_provider_service.dart';
import 'package:myweli/services/mock/mock_push_notification_service.dart';
import 'package:myweli/services/mock/mock_review_service.dart';
import 'package:myweli/widgets/booking/slot_picker.dart';
import 'package:myweli/widgets/common/account_loader.dart';
import 'package:myweli/widgets/common/app_button.dart';
import 'package:myweli/widgets/common/app_snack_bar.dart';
import 'package:myweli/widgets/common/session_ended_notice.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/pump_app.dart';
import '../support/secure_storage.dart';
import '../support/settle.dart';
import '../support/surface.dart';

const _awa = 'awa@myweli.test';
const _binta = 'binta@myweli.test';
const _rdv = 'rdv-awa';
const _visit = 'visit-awa';
const _salon = SalonId('provider1');

class _Appointments extends MockAppointmentService {
  /// A booking waits on this, then is refused: its session had ended.
  Completer<void>? refusal;

  @override
  Future<ApiResponse<Appointment>> bookAppointment({
    required SalonId providerId,
    required List<String> serviceIds,
    required DateTime appointmentDateTime,
    String? artistId,
    String? notes,
    double depositAmount = 0,
    String? depositScreenshotUrl,
    String? idempotencyKey,
  }) async {
    await refusal?.future;
    return ApiResponse.error(kSessionEndedMessage, code: 'unauthorized');
  }

  @override
  Future<ApiResponse<List<Appointment>>> getUserAppointments({
    AppointmentStatus? status,
  }) async => ApiResponse.success(const []);

  @override
  Future<ApiResponse<Appointment>> getAppointmentById(String id) async =>
      ApiResponse.success(MockData.appointments.firstWhere((a) => a.id == id));

  @override
  Future<ApiResponse<String>> depositScreenshotUrl({
    required String appointmentId,
  }) async => ApiResponse.success(
    'asset:assets/images/providers/salon_excellence_photo.png',
  );
}

class _Favorites extends MockFavoritesService {
  /// Who added which salon.
  final added = <String>[];

  @override
  Future<ApiResponse<List<models.Provider>>> getFavoriteProviders(
    String userId,
  ) async => ApiResponse.success(const []);

  @override
  Future<ApiResponse<bool>> addFavorite(
    String userId,
    SalonId providerId,
  ) async {
    added.add('$userId ${providerId.value}');
    return ApiResponse.success(true);
  }
}

/// docs/design/consumer-account-scope.md §13 (decision 315): the server ended
/// Awa's session under the page she is on, and the sign-in opened over it. Awa
/// again: back to her page (decision 213). Someone else: Accueil, and nothing
/// of hers is left open.
///
/// The app's own routes, stores, sign-in screen and root widgets. Every
/// sign-in here is typed on the screen, as a person does it.
void main() {
  final auth = MockAuthService();
  final appointments = _Appointments();
  final favorites = _Favorites();

  setUpAll(() async {
    await initializeDateFormatting('fr_FR', null);
    stubSecureStorage();
    // The salon page's pictures ask the phone for its cache: a temporary one.
    final cache = Directory.systemTemp.createTempSync('someone_else');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => cache.path,
        );
    final push = MockPushNotificationService();
    serviceLocator
      ..authService = auth
      ..appointmentService = appointments
      ..favoritesService = favorites
      ..reviewService = MockReviewService()
      ..notificationService = MockNotificationService()
      ..providerService = MockProviderService()
      ..localityService = MockLocalityService()
      ..messagingService = MockMessagingService()
      ..reviewImageUploadService = MockImageUploadService()
      ..avatarImageUploadService = MockImageUploadService()
      ..pushNotificationService = push
      ..pushRegistration = PushRegistration(
        push: push,
        devices: MockDeviceRegistrationService(),
      );
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AccountScope.clear();
    MockData.resetAppointments();
    for (final (id, status, days) in [
      (_rdv, AppointmentStatus.pending, 3),
      (_visit, AppointmentStatus.completed, -3),
    ]) {
      MockData.appointments.add(
        Appointment(
          id: id,
          userId: 'user1',
          providerId: _salon,
          serviceIds: const ['service1'],
          appointmentDate: AppClock.now().add(Duration(days: days)),
          status: status,
          totalPrice: 20000,
          depositAmount: 6000,
          balanceDue: 14000,
          depositScreenshotUrl: 'key',
          createdAt: AppClock.now().subtract(const Duration(days: 5)),
          providerName: 'Salon Excellence',
          providerStatus: 'active',
        ),
      );
    }
    favorites.added.clear();
    appointments.refusal = null;
  });
  tearDown(SignInGate.reset);

  late AuthProvider session;
  late GoRouter router;

  /// Where the person is: the stack's LAST route, pushed or not.
  String at() => router.state.uri.toString();

  /// The pages of the stack, the bottom one first.
  List<String> stack() => [
    for (final page in router.routerDelegate.currentConfiguration.matches)
      page.matchedLocation,
  ];

  Future<void> settle(WidgetTester tester) => settleMocks(tester, rounds: 4);

  /// The sign-in screen's own steps, the number's included for a new account —
  /// unless [untilTheNumber].
  Future<void> signInOnScreen(
    WidgetTester tester,
    String email, {
    bool untilTheNumber = false,
    void Function()? everyFrame,
  }) async {
    Future<void> tap(String label) async {
      await tester.tap(
        find.descendant(
          of: find.byType(LoginScreen),
          matching: find.widgetWithText(AppButton, label),
        ),
      );
      // Frame by frame, the sign-in's way out included: a page shown for one
      // frame is shown.
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 40));
        everyFrame?.call();
      }
    }

    expect(find.byType(LoginScreen), findsOneWidget, reason: 'the scenario');
    Finder field() => find.descendant(
      of: find.byType(LoginScreen),
      matching: find.byType(TextField),
    );
    await tester.enterText(field().first, email);
    await tap('Continuer avec e-mail');
    await tester.enterText(field().first, MockAuthService.demoOtp);
    await tap('Se connecter');
    expect(session.user?.email, email, reason: 'the scenario');
    if (find.text('Votre numéro de téléphone').evaluate().isEmpty) return;
    if (untilTheNumber) return;
    await tester.enterText(field().first, '0700000001');
    await tap('Continuer');
  }

  /// The app as it runs, with nobody in, on Accueil.
  Future<void> launch(WidgetTester tester) async {
    pinSurface(tester, size: const Size(800, 3000));
    await auth.expireSession(); // nobody, whoever the last test left in
    session = AuthProvider();
    router = GoRouter(
      initialLocation: '/home',
      routes: AppRouter.router.configuration.routes,
    );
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

  /// [email] signs in from « Profil », and is back on Accueil.
  Future<void> signInFromProfile(WidgetTester tester, String email) async {
    unawaited(router.push('/profile'));
    await settle(tester);
    await tester.tap(find.text('Se connecter'));
    await settle(tester);
    await signInOnScreen(tester, email);
    expect(at(), '/profile', reason: 'the scenario');
    router.pop();
    await settle(tester);
  }

  /// Awa, signed in, with [pages] opened over Accueil.
  Future<void> awaOn(WidgetTester tester, List<String> pages) async {
    await launch(tester);
    await signInFromProfile(tester, _awa);
    for (final page in pages) {
      unawaited(router.push(page));
      await settle(tester);
    }
    expect(session.user?.email, _awa, reason: 'the scenario');
  }

  /// The server ends her session, whatever the page.
  Future<void> theSessionEnds(WidgetTester tester) async {
    await auth.expireSession();
    await settle(tester);
    expect(session.isAuthenticated, isFalse, reason: 'the scenario');
  }

  /// « Se connecter », on the page or on the bar that says her session ended.
  Future<void> tapSignIn(WidgetTester tester, {bool onTheBar = false}) async {
    await tester.tap(
      onTheBar
          ? find.widgetWithText(SnackBarAction, 'Se connecter')
          : find.widgetWithText(AppButton, 'Se connecter'),
    );
    await settle(tester);
  }

  /// What a tap on a slot of the booking hub does.
  Future<void> pickASlot(WidgetTester tester) async {
    tester
        .widget<SlotPicker>(find.byType(SlotPicker))
        .onSlotSelected(DateTime.now().add(const Duration(days: 3)));
    await settle(tester);
  }

  /// « Confirmer » on the booking hub, as a guest.
  Future<void> confirmTheBooking(WidgetTester tester) async {
    // The bar that says the session ended is over the button while it lasts:
    // swiped away.
    if (find.byType(SnackBar).evaluate().isNotEmpty) {
      await tester.drag(find.byType(SnackBar), const Offset(0, 300));
      await settle(tester);
    }
    await tester.tap(find.text('Confirmer'));
    await settle(tester);
    expect(find.byType(LoginScreen), findsOneWidget, reason: 'the scenario');
  }

  /// « Signaler » on the salon page's first review.
  Future<void> tapReport(WidgetTester tester) async {
    final report = find.text('Signaler').first;
    await tester.scrollUntilVisible(
      report,
      400,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(report);
    await settle(tester);
  }

  /// Binta is on Accueil, signed in, with nothing beneath and no page of
  /// Awa's anywhere.
  void expectAccueil(WidgetTester tester, {required Type ofAwa}) {
    expect(tester.takeException(), isNull);
    expect(session.user?.email, _binta);
    expect(stack(), ['/home']);
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(
      find.byType(ofAwa, skipOffstage: false),
      findsNothing,
      reason: 'Awa’s page is still open',
    );
    expect(find.byType(LoginScreen, skipOffstage: false), findsNothing);
    expect(SignInGate.isOpen.value, isFalse);
  }

  const confirm =
      '/booking/confirm?providerId=provider1&serviceIds=service1'
      '&dateTime=2027-01-04T10:00:00.000';

  // Every kind of way to the sign-in, over a page she had open: opened by
  // itself on an account page, the bar, the page's own button.
  final pages =
      <
        ({
          String name,
          List<String> open,
          Type page,
          Future<void> Function(WidgetTester)? openSignIn,
        })
      >[
        (
          name: 'her booking',
          open: ['/bookings', '/appointment/$_rdv'],
          page: AppointmentDetailScreen,
          openSignIn: null,
        ),
        (
          name: 'her « Confirmer »',
          open: ['/booking?providerId=provider1', confirm],
          page: BookingConfirmationScreen,
          openSignIn: null,
        ),
        (
          name: '« Mes données »',
          open: ['/profile', '/profile/data'],
          page: DataExportScreen,
          openSignIn: null,
        ),
        (
          name: 'a salon’s page, from the bar',
          open: ['/provider/provider1'],
          page: ProviderDetailScreen,
          openSignIn: (t) => tapSignIn(t, onTheBar: true),
        ),
        (
          name: '« Rendez-vous », from its own button',
          open: ['/bookings'],
          page: MyBookingsScreen,
          openSignIn: tapSignIn,
        ),
        (
          name: '« Modifier le profil », from its own button',
          open: ['/profile', '/profile/edit'],
          page: EditProfileScreen,
          openSignIn: tapSignIn,
        ),
      ];

  for (final p in pages) {
    testWidgets('${p.name}: someone else signs in over it and lands on '
        'Accueil, without seeing it', (tester) async {
      await awaOn(tester, p.open);
      expect(find.byType(p.page), findsOneWidget, reason: 'the scenario');
      await theSessionEnds(tester);
      await p.openSignIn?.call(tester);

      await signInOnScreen(
        tester,
        _binta,
        everyFrame: () => expect(
          find.byType(p.page),
          findsNothing,
          reason: 'Awa’s page, seen on the way',
        ),
      );
      await settle(tester);
      expectAccueil(tester, ofAwa: p.page);
    });

    testWidgets('${p.name}: Awa signs in again and is back on it', (
      tester,
    ) async {
      await awaOn(tester, p.open);
      await theSessionEnds(tester);
      await p.openSignIn?.call(tester);

      await signInOnScreen(tester, _awa);
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(session.user?.email, _awa);
      expect(stack(), [
        '/home',
        for (final page in p.open) Uri.parse(page).path,
      ]);
      expect(find.byType(p.page), findsOneWidget);
    });
  }

  // §12.8 had left it open: the picture is a route of its own, over her page.
  group('« Voir ma capture », open in full', () {
    Future<void> openProof(WidgetTester tester) async {
      await awaOn(tester, ['/appointment/$_rdv']);
      await tester.tap(find.widgetWithText(AppButton, 'Voir ma capture'));
      await settle(tester);
      expect(find.byType(InteractiveViewer), findsOneWidget);
      await theSessionEnds(tester);
    }

    testWidgets('someone else does not find it', (tester) async {
      await openProof(tester);
      await signInOnScreen(
        tester,
        _binta,
        everyFrame: () => expect(find.byType(InteractiveViewer), findsNothing),
      );
      await settle(tester);
      expect(
        find.byType(InteractiveViewer, skipOffstage: false),
        findsNothing,
        reason: 'the previous person’s payment',
      );
      expectAccueil(tester, ofAwa: AppointmentDetailScreen);
    });

    testWidgets('Awa again does: it is hers', (tester) async {
      await openProof(tester);
      await signInOnScreen(tester, _awa);
      await settle(tester);
      expect(find.byType(InteractiveViewer), findsOneWidget);
    });
  });

  // ---- What is not hers ----------------------------------------------------

  testWidgets('a page opened SINCE her session ended is the next person’s: '
      'back on it, and their heart is set', (tester) async {
    await awaOn(tester, ['/bookings']);
    await theSessionEnds(tester);
    unawaited(router.push('/provider/provider1'));
    await settle(tester);

    await tester.tap(find.byTooltip('Ajouter aux favoris'));
    await settle(tester);
    await signInOnScreen(tester, _binta);
    await settle(tester);

    expect(session.user?.email, _binta);
    expect(at(), '/provider/provider1');
    expect(favorites.added, ['${session.user!.id} provider1']);
  });

  testWidgets('…a booking chosen since too: « Confirmer » opens the '
      'confirmation (decision 204)', (tester) async {
    await awaOn(tester, ['/bookings']);
    await theSessionEnds(tester);
    unawaited(router.push('/booking?providerId=provider1&serviceIds=service1'));
    await settle(tester);
    await pickASlot(tester);
    await confirmTheBooking(tester);

    await signInOnScreen(tester, _binta);
    await settle(tester);
    expect(session.user?.email, _binta);
    expect(stack(), ['/home', '/booking', '/booking/confirm']);
  });

  // The sign-in takes ≈ 300 ms to slide out, and their page takes taps
  // meanwhile: « Confirmer », touched again, opened a second confirmation.
  testWidgets('…and at once, as after any sign-in: not once the sign-in has '
      'slid out', (tester) async {
    await awaOn(tester, ['/bookings']);
    await theSessionEnds(tester);
    unawaited(router.push('/booking?providerId=provider1&serviceIds=service1'));
    await settle(tester);
    await pickASlot(tester);
    await confirmTheBooking(tester);
    var left = false;
    await signInOnScreen(
      tester,
      _binta,
      everyFrame: () {
        if (left || at().startsWith('/login')) return;
        left = true;
        expect(stack(), ['/home', '/booking', '/booking/confirm']);
        expect(
          find.byType(LoginScreen),
          findsOneWidget,
          reason: 'the scenario: still sliding out',
        );
      },
    );
    expect(left, isTrue, reason: 'the scenario');
  });

  testWidgets('…and « Signaler » opens its question, which stays', (
    tester,
  ) async {
    await awaOn(tester, ['/bookings']);
    await theSessionEnds(tester);
    unawaited(router.push('/provider/provider1'));
    await settle(tester);
    // The bar is over the foot of the page while it lasts: swiped away.
    if (find.byType(SnackBar).evaluate().isNotEmpty) {
      await tester.drag(find.byType(SnackBar), const Offset(0, 300));
      await settle(tester);
    }
    await tapReport(tester);
    await signInOnScreen(tester, _binta);
    await settle(tester);
    expect(stack(), ['/home', '/provider/provider1']);
    expect(find.text('Signaler cet avis ?'), findsOneWidget);
  });

  // Her pages can be under the one the next person opened since: a
  // notification covers what she was doing, then her session ends. Whoever
  // signs in from THEIR page keeps it, and « Retour » leads to Accueil.
  group('…and nothing of hers is left under it', () {
    /// Her session ends on a « Rendez-vous » that covers what she was doing;
    /// Binta opens a salon, and signs in from its heart.
    Future<void> bintaFromHerOwnPage(WidgetTester tester) async {
      unawaited(router.push('/bookings')); // the notification
      await settle(tester);
      await theSessionEnds(tester);
      unawaited(router.push('/provider/provider2'));
      await settle(tester);
      final theirs = tester.state(find.byType(ProviderDetailScreen));
      await tester.tap(find.byTooltip('Ajouter aux favoris'));
      await settle(tester);
      await signInOnScreen(
        tester,
        _binta,
        everyFrame: () => expect(
          find.byType(AppointmentDetailScreen),
          findsNothing,
          reason: 'Awa’s page, seen on the way',
        ),
      );
      await settle(tester);

      expect(tester.takeException(), isNull);
      expect(stack(), ['/home', '/provider/provider2']);
      expect(
        tester.state(find.byType(ProviderDetailScreen)),
        same(theirs),
        reason: 'their page, not built again: what they did on it is there',
      );
      expect(favorites.added, ['${session.user!.id} provider2']);
      expect(SignInGate.isOpen.value, isFalse);
      router.pop();
      await settle(tester);
      expect(stack(), ['/home']);
      expect(find.byType(HomeScreen), findsOneWidget);
    }

    testWidgets('the picture of her payment', (tester) async {
      await awaOn(tester, ['/appointment/$_rdv']);
      await tester.tap(find.widgetWithText(AppButton, 'Voir ma capture'));
      await settle(tester);
      expect(find.byType(InteractiveViewer), findsOneWidget);
      await bintaFromHerOwnPage(tester);
      expect(find.byType(InteractiveViewer, skipOffstage: false), findsNothing);
    });

    testWidgets('the review she was writing', (tester) async {
      await awaOn(tester, ['/appointment/$_visit']);
      await tester.tap(find.widgetWithText(AppButton, 'Donner mon avis'));
      await settle(tester);
      await tester.enterText(find.byType(TextField).last, 'Les mots d’Awa');
      await bintaFromHerOwnPage(tester);
      expect(find.text('Les mots d’Awa', skipOffstage: false), findsNothing);
    });

    // « Signaler » sent it, in the next person's session.
    testWidgets('the report she was writing', (tester) async {
      await awaOn(tester, ['/provider/provider1']);
      await tapReport(tester);
      await tester.enterText(find.byType(TextField).last, 'Les mots d’Awa');
      await bintaFromHerOwnPage(tester);
      expect(find.text('Les mots d’Awa', skipOffstage: false), findsNothing);
    });

    testWidgets('« Rendez-vous » at the bottom of the stack, as after a '
        'booking', (tester) async {
      await awaOn(tester, const []);
      router.go('/bookings');
      await settle(tester);
      await bintaFromHerOwnPage(tester);
    });
  });

  testWidgets('Awa herself, signed in again from a page opened since, keeps '
      'every page', (tester) async {
    await awaOn(tester, ['/appointment/$_visit', '/bookings']);
    await theSessionEnds(tester);
    unawaited(router.push('/provider/provider2'));
    await settle(tester);
    await tester.tap(find.byTooltip('Ajouter aux favoris'));
    await settle(tester);
    await signInOnScreen(tester, _awa);
    await settle(tester);
    expect(stack(), [
      '/home',
      '/appointment/$_visit',
      '/bookings',
      '/provider/provider2',
    ]);
  });

  testWidgets('the stack begun again since is the next person’s, its bottom '
      'included', (tester) async {
    await awaOn(tester, ['/bookings']);
    await theSessionEnds(tester);
    router.go('/provider/provider2');
    await settle(tester);
    await tester.tap(find.byTooltip('Ajouter aux favoris'));
    await settle(tester);
    await signInOnScreen(tester, _binta);
    await settle(tester);
    expect(session.user?.email, _binta);
    expect(stack(), ['/provider/provider2']);
  });

  testWidgets('her pages are the ones open at the LAST end: in again, on '
      'another page, ended again', (tester) async {
    await awaOn(tester, ['/bookings']);
    await theSessionEnds(tester);
    await tapSignIn(tester);
    await signInOnScreen(tester, _awa);
    await settle(tester);
    router.pop();
    await settle(tester);
    unawaited(router.push('/appointment/$_rdv'));
    await settle(tester);
    await theSessionEnds(tester);
    await signInOnScreen(tester, _binta);
    await settle(tester);
    expectAccueil(tester, ofAwa: AppointmentDetailScreen);
  });

  // ---- The bar that says her session ended ---------------------------------

  // With a screen reader on, a bar with an action never leaves by itself: what
  // takes it down here is the sign-in, not its duration.
  void turnAScreenReaderOn(WidgetTester tester) {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(accessibleNavigation: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }

  testWidgets('the bar goes as soon as someone signs in: it was about the '
      'session before', (tester) async {
    turnAScreenReaderOn(tester);
    await awaOn(tester, ['/bookings']);
    await theSessionEnds(tester);
    // Not before: a sign-in begun and left is not one.
    await tapSignIn(tester);
    await tester.enterText(find.byType(TextField).first, _binta);
    await tester.tap(find.widgetWithText(AppButton, 'Continuer avec e-mail'));
    await settle(tester);
    await tester.tap(find.byTooltip('Fermer'));
    await settle(tester);
    expect(find.text(kSessionEndedMessage), findsOneWidget);

    await tapSignIn(tester);
    await signInOnScreen(tester, _binta);
    expect(find.text(kSessionEndedMessage), findsNothing);
  });

  testWidgets('…and no other bar does: one that took its place stays', (
    tester,
  ) async {
    turnAScreenReaderOn(tester);
    await awaOn(tester, ['/bookings']);
    await theSessionEnds(tester);
    AppSnackBar.show(
      tester.element(find.byType(MyBookingsScreen)),
      'Une autre',
      action: SnackAction(label: 'Voir', onPressed: () {}),
    );
    await settle(tester);
    await tapSignIn(tester);
    expect(find.text('Une autre'), findsOneWidget, reason: 'the scenario');
    await signInOnScreen(tester, _awa);
    expect(tester.takeException(), isNull);
    expect(find.text('Une autre'), findsOneWidget);
  });

  testWidgets('after « Déconnexion », the next person comes back to the page '
      'they signed in from', (tester) async {
    await awaOn(tester, ['/profile']);
    await tester.tap(find.widgetWithText(AppButton, 'Déconnexion'));
    await settle(tester);
    await tester.tap(find.widgetWithText(TextButton, 'Se déconnecter'));
    await settle(tester);
    expect(stack(), ['/home'], reason: 'the scenario: decision 208');

    await signInFromProfile(tester, _binta);
    expect(session.user?.email, _binta);
  });

  testWidgets('a session that ended earlier is over: signed in again, signed '
      'out, and the next person’s page is theirs', (tester) async {
    await awaOn(tester, ['/profile']);
    await theSessionEnds(tester);
    await tapSignIn(tester);
    await signInOnScreen(tester, _awa);
    await settle(tester);
    await tester.tap(find.widgetWithText(AppButton, 'Déconnexion'));
    await settle(tester);
    await tester.tap(find.widgetWithText(TextButton, 'Se déconnecter'));
    await settle(tester);

    await signInFromProfile(tester, _binta);
    expect(session.user?.email, _binta);
  });

  testWidgets('each end is its own: the next person, whose session ends in '
      'turn, comes back to their page', (tester) async {
    await awaOn(tester, ['/bookings']);
    await theSessionEnds(tester);
    await tapSignIn(tester);
    await signInOnScreen(tester, _binta);
    await settle(tester);
    expect(stack(), ['/home'], reason: 'the scenario');

    unawaited(router.push('/profile'));
    await settle(tester);
    await theSessionEnds(tester);
    await tapSignIn(tester);
    await signInOnScreen(tester, _binta);
    await settle(tester);
    expect(session.user?.email, _binta);
    expect(stack(), ['/home', '/profile']);
  });

  testWidgets('a session that ends at the number’s step was over nobody’s '
      'page: whoever signs in next comes back to it', (tester) async {
    await launch(tester);
    unawaited(router.push('/profile'));
    await settle(tester);
    await tapSignIn(tester);
    await signInOnScreen(tester, 'fatou3@myweli.test', untilTheNumber: true);
    await theSessionEnds(tester);
    await tester.tap(find.byTooltip('Fermer'));
    await settle(tester);
    expect(at(), '/profile', reason: 'the scenario');

    await tapSignIn(tester);
    await signInOnScreen(tester, _binta);
    await settle(tester);
    expect(session.user?.email, _binta);
    expect(stack(), ['/home', '/profile']);
  });

  // A booking refused once its session had ended says so with a « Se
  // connecter » of its own, in place of that bar (§12.4).
  testWidgets('the « Se connecter » of a refused booking opens nothing once '
      'someone is in', (tester) async {
    turnAScreenReaderOn(tester);
    await awaOn(tester, ['/booking?providerId=provider1', confirm]);
    appointments.refusal = Completer<void>();
    await tester.tap(find.byType(AppButton).hitTestable().last);
    await settle(tester);
    router.pop(); // she leaves before the answer
    await settle(tester);
    await theSessionEnds(tester);
    appointments.refusal!.complete();
    await settle(tester);
    final action = find.widgetWithText(SnackBarAction, 'Se connecter');
    expect(action, findsOneWidget, reason: 'the scenario');

    unawaited(openSignIn(router));
    await settle(tester);
    await signInOnScreen(tester, _awa);
    await settle(tester);
    unawaited(router.push('/appointment/$_rdv'));
    await settle(tester);
    if (action.evaluate().isNotEmpty) await tester.tap(action);
    await settle(tester);
    expect(session.user?.email, _awa);
    expect(at(), '/appointment/$_rdv');
    expect(find.byType(LoginScreen), findsNothing);
  });

  // ---- What was asked before signing in (§13.2) ----------------------------

  testWidgets('a heart tapped on the page she left open is set, and said, on '
      'Accueil', (tester) async {
    await awaOn(tester, ['/provider/provider1']);
    await theSessionEnds(tester);
    await tester.tap(find.byTooltip('Ajouter aux favoris'));
    await settle(tester);
    await signInOnScreen(tester, _binta);
    await settle(tester);

    expectAccueil(tester, ofAwa: ProviderDetailScreen);
    expect(favorites.added, ['${session.user!.id} provider1']);
    expect(find.text('Ajouté aux favoris'), findsOneWidget);
  });

  testWidgets('« Confirmer » on the choice she left open: Accueil, and no '
      'confirmation over it', (tester) async {
    await awaOn(tester, ['/booking?providerId=provider1&serviceIds=service1']);
    await pickASlot(tester);
    await theSessionEnds(tester);
    await confirmTheBooking(tester);

    await signInOnScreen(tester, _binta);
    await settle(tester);
    expectAccueil(tester, ofAwa: BookingHubScreen);
  });

  // ---- The number's step ---------------------------------------------------

  // Accounts of their own: the mock keeps Binta's number from a test to the
  // next.

  testWidgets('« Fermer » at the number’s step signs out: nobody is sent to '
      'Accueil, and Awa’s booking is closed', (tester) async {
    await awaOn(tester, ['/bookings', '/appointment/$_rdv']);
    await theSessionEnds(tester);
    await signInOnScreen(tester, 'fatou1@myweli.test', untilTheNumber: true);
    expect(find.text('Votre numéro de téléphone'), findsOneWidget);
    expect(at(), '/login?reason=sessionEnded', reason: 'not before the number');

    await tester.tap(find.byTooltip('Fermer'));
    await settle(tester);
    expect(session.isAuthenticated, isFalse);
    expect(stack(), ['/home', '/bookings']);
  });

  testWidgets('…and whoever signs in next is someone else too, Awa included: '
      'another person was in since', (tester) async {
    await awaOn(tester, ['/bookings', '/appointment/$_rdv']);
    await theSessionEnds(tester);
    await signInOnScreen(tester, 'fatou2@myweli.test', untilTheNumber: true);
    await tester.tap(find.byTooltip('Fermer'));
    await settle(tester);

    await tapSignIn(tester);
    await signInOnScreen(tester, _awa);
    await settle(tester);
    expect(session.user?.email, _awa);
    expect(stack(), ['/home']);
  });

  // ---- A notification waiting for the sign-in ------------------------------

  testWidgets('a notification tapped meanwhile opens over Accueil, and stays', (
    tester,
  ) async {
    await awaOn(tester, ['/appointment/$_rdv']);
    // main.dart's wiring, without Firebase.
    final handler = PushMessageHandler(
      navigate: (route) async => router.push<Object?>(route),
      ready: SignInGate.whenClosed,
      allowedRoutePrefixes: kConsumerRoutePrefixes,
      isAuthenticated: () => session.isAuthenticated,
    );
    void flush() {
      if (session.isAuthenticated && !SignInGate.isOpen.value) {
        unawaited(handler.flushPending());
      }
    }

    session.addListener(flush);
    SignInGate.isOpen.addListener(flush);
    addTearDown(() => SignInGate.isOpen.removeListener(flush));

    await theSessionEnds(tester);
    unawaited(handler.handleData(const {'route': '/appointment/$_rdv'}));
    await signInOnScreen(tester, _binta);
    await settle(tester);
    expect(stack(), ['/home', '/appointment/$_rdv']);
  });
}
