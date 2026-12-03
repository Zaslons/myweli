import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:myweli/core/access/account_scope.dart';
import 'package:myweli/core/auth/open_sign_in.dart';
import 'package:myweli/core/di/dependency_injection.dart';
import 'package:myweli/core/push/push_registration.dart';
import 'package:myweli/core/router/app_router.dart';
import 'package:myweli/core/router/pro_router.dart';
import 'package:myweli/core/utils/app_clock.dart';
import 'package:myweli/core/utils/booking_error_cta.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/main.dart';
import 'package:myweli/models/api_response.dart';
import 'package:myweli/models/appointment.dart';
import 'package:myweli/models/provider.dart' as models;
import 'package:myweli/models/review_page.dart';
import 'package:myweli/providers/auth_provider.dart';
import 'package:myweli/providers/provider_provider.dart';
import 'package:myweli/screens/appointments/reschedule_screen.dart';
import 'package:myweli/screens/booking/booking_confirmation_screen.dart';
import 'package:myweli/screens/booking/booking_hub_screen.dart';
import 'package:myweli/screens/home/home_screen.dart';
import 'package:myweli/screens/provider/salon_preview_screen.dart';
import 'package:myweli/screens/providers/provider_detail_screen.dart';
import 'package:myweli/screens/providers/salon_reviews_screen.dart';
import 'package:myweli/services/interfaces/pro_service_interface.dart';
import 'package:myweli/services/mock/mock_appointment_service.dart';
import 'package:myweli/services/mock/mock_auth_service.dart';
import 'package:myweli/services/mock/mock_data.dart';
import 'package:myweli/services/mock/mock_device_registration_service.dart';
import 'package:myweli/services/mock/mock_favorites_service.dart';
import 'package:myweli/services/mock/mock_locality_service.dart';
import 'package:myweli/services/mock/mock_messaging_service.dart';
import 'package:myweli/services/mock/mock_notification_service.dart';
import 'package:myweli/services/mock/mock_pro_service.dart';
import 'package:myweli/services/mock/mock_provider_service.dart';
import 'package:myweli/services/mock/mock_push_notification_service.dart';
import 'package:myweli/services/mock/mock_review_service.dart';
import 'package:myweli/widgets/booking/slot_picker.dart';
import 'package:myweli/widgets/common/app_button.dart';
import 'package:myweli/widgets/common/consumer_bottom_nav.dart';
import 'package:myweli/widgets/provider/provider_card.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/pump_app.dart';
import '../support/secure_storage.dart';
import '../support/settle.dart';
import '../support/sign_in.dart';
import '../support/surface.dart';

const _label = 'Découvrir des salons';

/// The salon that left MyWeli: every public door answers 404.
const _gone = SalonId('gone');

/// The salon still read, whose booking doors answer [_refusal].
const _live = SalonId('provider1');
const _booking = 'rdv-discover';

class _Salons extends MockProviderService {
  @override
  Future<ApiResponse<models.Provider>> getProviderById(SalonId id) async =>
      id == _gone
      ? ApiResponse.error(kSalonUnavailableMessage, code: 'not_found')
      : ApiResponse.success(
          // No deposit: « Confirmer » books at once, and the refusal is said
          // by the bar of the confirmation.
          MockData.providers
              .firstWhere((p) => p.id == id)
              .copyWith(depositRequired: false),
        );
}

class _Reviews extends MockReviewService {
  @override
  Future<ApiResponse<ReviewPage>> getProviderReviews(
    SalonId providerId, {
    int page = 1,
    int pageSize = 20,
  }) async => ApiResponse.error(kSalonUnavailableMessage, code: 'not_found');
}

class _Appointments extends MockAppointmentService {
  /// What the booking doors answer: the code, its sentence.
  (String, String)? refusal;

  @override
  Future<ApiResponse<Appointment>> getAppointmentById(String id) async =>
      ApiResponse.success(MockData.appointments.firstWhere((a) => a.id == id));

  @override
  Future<ApiResponse<List<DateTime>>> getAvailableTimeSlots({
    required SalonId providerId,
    required DateTime date,
    List<String>? serviceIds,
    String? artistId,
    int? durationMinutes,
  }) async {
    final no = refusal;
    if (no != null) return ApiResponse.error(no.$2, code: no.$1);
    return ApiResponse.success([date.add(const Duration(hours: 10))]);
  }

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
    final (code, sentence) = refusal!;
    return ApiResponse.error(sentence, code: code);
  }
}

/// MyWeli Pro's own door for the « Aperçu », answering [code].
class _NoSalon extends MockProService {
  String code = 'not_found';

  @override
  Future<ApiResponse<MyProviderInfo>> getMyProvider({SalonId? salonId}) async =>
      ApiResponse.error(kSalonUnavailableMessage, code: code);
}

/// « Découvrir des salons » leads somewhere
/// (docs/design/salon-state-and-refusals.md §10).
///
/// **The app's OWN routes, not a test's.** The button went to `/`, the
/// website's home, which the app does not have: go_router's English « Page Not
/// Found », and its « Home » goes to `/` again. Every test that drew the button
/// stopped at `find.text`, two pinned `'/'` itself, and the routers the tests
/// wrote for these screens often had a `/` of their own — on which a tap would
/// have landed. So: the routes of [AppRouter], and the tap.
void main() {
  final appointments = _Appointments();
  final pro = _NoSalon();

  setUpAll(() async {
    await initializeDateFormatting('fr_FR', null);
    stubSecureStorage();
    final push = MockPushNotificationService();
    serviceLocator
      ..authService = MockAuthService()
      ..appointmentService = appointments
      ..favoritesService = MockFavoritesService()
      ..reviewService = _Reviews()
      ..notificationService = MockNotificationService()
      ..providerService = _Salons()
      ..proService = pro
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
    appointments.refusal = null;
    MockData.resetAppointments();
    MockData.appointments.add(
      Appointment(
        id: _booking,
        userId: 'user1',
        providerId: _live,
        serviceIds: const ['service1'],
        appointmentDate: AppClock.now().add(const Duration(days: 3)),
        status: AppointmentStatus.confirmed,
        totalPrice: 20000,
        depositAmount: 0,
        balanceDue: 20000,
        createdAt: AppClock.now().subtract(const Duration(days: 1)),
        providerName: 'Salon Excellence',
        providerStatus: 'active',
      ),
    );
  });
  tearDown(SignInGate.reset);

  late GoRouter router;

  /// The pages of the stack, the bottom one first.
  List<String> stack() => [
    for (final page in router.routerDelegate.currentConfiguration.matches)
      page.matchedLocation,
  ];

  Future<void> settle(WidgetTester tester) => settleMocks(tester, rounds: 4);

  /// The app as it runs, its client signed in, with [pages] opened over
  /// Accueil.
  Future<void> open(WidgetTester tester, List<String> pages) async {
    pinSurface(tester, size: const Size(800, 2400));
    final AuthProvider auth = await signInConsumer(tester);
    router = GoRouter(
      initialLocation: '/home',
      routes: AppRouter.router.configuration.routes,
    );
    await tester.pumpWidget(
      wrapApp(routerConfig: router, providers: consumerAppProviders(auth)),
    );
    await settle(tester);
    for (final page in pages) {
      unawaited(router.push(page));
      await settle(tester);
    }
  }

  /// « Découvrir des salons », then where the person is.
  Future<void> discover(WidgetTester tester, Type from) async {
    expect(find.byType(from), findsOneWidget, reason: 'the scenario');
    await tester.tap(find.text(_label));
    await settle(tester);

    expect(tester.takeException(), isNull);
    expect(
      find.text('Page Not Found'),
      findsNothing,
      reason: '« $_label » opened a page the app does not have',
    );
    // Accueil, alone: nothing of the salon that is gone under « Retour »,
    // and the tabs to go anywhere else.
    expect(stack(), ['/home']);
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.byType(from, skipOffstage: false), findsNothing);
    expect(find.byType(ConsumerBottomNav), findsOneWidget);
    expect(
      find.byType(ProviderCard),
      findsWidgets,
      reason: 'what the button says: salons',
    );
  }

  /// Android's « Retour », on the page the button opened.
  Future<void> expectRetourLeavesTheApp(WidgetTester tester) async {
    expect(router.canPop(), isFalse);
    expect(
      await tester.binding.handlePopRoute(),
      isFalse,
      reason:
          'Accueil is the first page: « Retour » leaves the app from it, '
          'as it always does',
    );
    await settle(tester);
    expect(stack(), ['/home']);
  }

  group('a salon that is gone', () {
    final confirm = Uri(
      path: '/booking/confirm',
      queryParameters: {
        'providerId': _gone.value,
        'serviceIds': 'service1',
        'dateTime': '2027-01-04T10:00:00.000',
      },
    ).toString();

    for (final (name, pages, screen) in [
      ('its page', ['/provider/$_gone'], ProviderDetailScreen),
      (
        'its reviews',
        ['/provider/$_live', '/provider/$_gone/avis'],
        SalonReviewsScreen,
      ),
      (
        'the booking',
        ['/provider/$_live', '/booking?providerId=$_gone'],
        BookingHubScreen,
      ),
      (
        'the confirmation',
        ['/booking?providerId=$_live', confirm],
        BookingConfirmationScreen,
      ),
    ]) {
      testWidgets('$name: the button opens Accueil', (tester) async {
        await open(tester, pages);
        expect(find.text(kSalonUnavailableMessage), findsOneWidget);
        await discover(tester, screen);
        await expectRetourLeavesTheApp(tester);
      });
    }

    testWidgets('its page with nothing beneath: the button still opens '
        'Accueil', (tester) async {
      await open(tester, const []);
      router.go('/provider/$_gone');
      await settle(tester);
      expect(stack(), ['/provider/$_gone'], reason: 'the scenario');
      await discover(tester, ProviderDetailScreen);
    });
  });

  // The three codes `bookingErrorCta` answers for.
  for (final (code, sentence) in [
    ('provider_not_found', kSalonUnavailableMessage),
    ('provider_not_published', salonStoppedMessage('draft')!),
    ('provider_suspended', salonStoppedMessage('suspended')!),
  ]) {
    group('$code, on the slots and on the booking', () {
      testWidgets('the slots of a booking', (tester) async {
        appointments.refusal = (code, sentence);
        await open(tester, ['/booking?providerId=$_live&serviceIds=service1']);
        expect(
          find.descendant(
            of: find.byType(SlotPicker),
            matching: find.text(sentence),
          ),
          findsOneWidget,
        );
        await discover(tester, BookingHubScreen);
      });

      testWidgets('the slots of « Reporter », a page above the router’s', (
        tester,
      ) async {
        appointments.refusal = (code, sentence);
        await open(tester, ['/bookings', '/appointment/$_booking']);
        await tester.tap(find.widgetWithText(AppButton, 'Reporter'));
        await settle(tester);
        expect(find.text(sentence), findsOneWidget);
        await discover(tester, RescheduleScreen);
      });

      testWidgets('the bar of a refused booking', (tester) async {
        appointments.refusal = (code, sentence);
        await open(tester, [
          '/provider/$_live',
          '/booking?providerId=$_live&serviceIds=service1',
          Uri(
            path: '/booking/confirm',
            queryParameters: {
              'providerId': _live.value,
              'serviceIds': 'service1',
              'dateTime': '2027-01-04T10:00:00.000',
            },
          ).toString(),
        ]);
        await tester.tap(
          find.widgetWithText(AppButton, 'Confirmer la réservation'),
        );
        await settle(tester);
        expect(
          find.descendant(
            of: find.byType(SnackBar),
            matching: find.text(sentence),
          ),
          findsOneWidget,
        );
        await discover(tester, BookingConfirmationScreen);
      });
    });
  }

  // MyWeli Pro draws the client's salon page (« Aperçu »), and with it could
  // draw the client's way out, to a page Pro does not have. Its own read is
  // what fails there, and it says so itself, with a retry.
  for (final code in ['not_found', 'provider_not_found', 'network']) {
    testWidgets('MyWeli Pro, « Aperçu », $code: a retry, never the client’s '
        'way out', (tester) async {
      pro.code = code;
      router = GoRouter(
        initialLocation: '/pro/apercu',
        routes: ProRouter.build(null).configuration.routes,
      );
      await tester.pumpWidget(
        wrapApp(
          routerConfig: router,
          providers: [
            ChangeNotifierProvider(create: (_) => ProviderProvider()),
          ],
        ),
      );
      await settle(tester);
      expect(find.byType(SalonPreviewScreen), findsOneWidget);
      expect(find.text(_label), findsNothing);
      await tester.tap(find.text('Réessayer'));
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(stack(), ['/pro/apercu']);
    });
  }
}
