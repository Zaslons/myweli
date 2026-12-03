import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:myweli/core/constants/failure_messages.dart';
import 'package:myweli/core/di/dependency_injection.dart';
import 'package:myweli/core/utils/app_clock.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/models/api_response.dart';
import 'package:myweli/models/appointment.dart';
import 'package:myweli/providers/appointment_provider.dart';
import 'package:myweli/providers/auth_provider.dart';
import 'package:myweli/providers/locality_provider.dart';
import 'package:myweli/providers/messaging_provider.dart';
import 'package:myweli/providers/pro_appointment_provider.dart';
import 'package:myweli/providers/pro_auth_provider.dart';
import 'package:myweli/providers/pro_journal_provider.dart';
import 'package:myweli/providers/provider_provider.dart';
import 'package:myweli/screens/booking/booking_confirmation_screen.dart';
import 'package:myweli/screens/provider/appointments/pro_appointment_detail_screen.dart';
import 'package:myweli/services/mock/mock_appointment_service.dart';
import 'package:myweli/services/mock/mock_auth_service.dart';
import 'package:myweli/services/mock/mock_data.dart';
import 'package:myweli/services/mock/mock_locality_service.dart';
import 'package:myweli/services/mock/mock_messaging_service.dart';
import 'package:myweli/services/mock/mock_pro_service.dart';
import 'package:myweli/services/mock/mock_provider_service.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/golden.dart';
import '../support/sign_in.dart';

/// The number of the client who booked, where it is read
/// (docs/design/client-phone-for-salon.md §3.5): the booking's page in MyWeli
/// Pro, which had no picture at all, and « Confirmer » in the client app.
class _Salon extends MockProService {
  late Future<ApiResponse<Appointment>> Function() answer;
  List<Appointment> list = [];

  @override
  Future<ApiResponse<Appointment>> getAppointment(String appointmentId) =>
      answer();

  @override
  Future<ApiResponse<List<Appointment>>> getProviderAppointments(
    SalonId providerId, {
    AppointmentStatus? status,
    DateTime? startDate,
    DateTime? endDate,
  }) async => ApiResponse.success(List.of(list));
}

void main() {
  group('goldens', () {
    final now = DateTime.utc(2026, 3, 11, 10, 30);
    final salon = _Salon();

    setUpAll(() async {
      AppClock.freeze(now);
      await loadRealFonts();
      await initializeDateFormatting('fr_FR', null);
      SharedPreferences.setMockInitialValues({});
      serviceLocator
        ..authService = MockAuthService()
        ..proService = salon
        ..providerService = MockProviderService()
        ..appointmentService = MockAppointmentService()
        ..messagingService = MockMessagingService()
        ..localityService = MockLocalityService();
    });
    setUp(() => AppClock.freeze(now));
    tearDown(AppClock.restore);

    void scaled(WidgetTester tester, double scale) {
      if (scale == 1) return;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    }

    // ---- MyWeli Pro › Détails ----------------------------------------------

    Appointment booking({
      ClientContact? contact,
      String userId = 'u1',
      String? typed,
    }) => Appointment(
      id: 'b1',
      userId: userId,
      providerId: const SalonId('provider1'),
      serviceIds: const ['service1'],
      appointmentDate: DateTime.utc(2026, 3, 11, 14),
      status: AppointmentStatus.pending,
      totalPrice: 15000,
      clientDisplayName: 'Awa Koné',
      clientNoShowCount: 1,
      salonClientId: 'c1',
      clientPhone: typed,
      clientContact: contact,
      createdAt: DateTime.utc(2026, 3),
    );
    const given = ClientContact(phone: '+2250700000101', verified: false);
    final held = Completer<ApiResponse<Appointment>>();

    for (final (name, scale, known, answer) in [
      (
        'pro_booking_contact_w360',
        1.0,
        null,
        () async => ApiResponse.success(booking(contact: given)),
      ),
      (
        'pro_booking_contact_w360_x2',
        2.0,
        null,
        () async => ApiResponse.success(booking(contact: given)),
      ),
      (
        'pro_booking_walk_in_w360',
        1.0,
        null,
        () async => ApiResponse.success(
          booking(userId: 'manual', typed: '+2250700000202'),
        ),
      ),
      ('pro_booking_number_loading_w360', 1.0, booking(), () => held.future),
      (
        'pro_booking_number_failed_w360',
        1.0,
        booking(),
        () async => ApiResponse<Appointment>.error(
          kNoConnectionMessage,
          code: 'network',
        ),
      ),
      (
        'pro_booking_gone_w360',
        1.0,
        null,
        () async => ApiResponse<Appointment>.error('x', code: 'not_found'),
      ),
    ]) {
      testWidgets(name, (tester) async {
        salon
          ..answer = answer
          ..list = [?known];
        goldenSurface(tester, size: Size(360, scale > 1 ? 1900 : 900));
        scaled(tester, scale);
        final auth = await signInPro(tester);
        final appointments = ProAppointmentProvider();
        await appointments.loadAppointments(const SalonId('provider1'));
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<ProAuthProvider>.value(value: auth),
              ChangeNotifierProvider.value(value: appointments),
              ChangeNotifierProvider(create: (_) => ProJournalProvider()),
            ],
            child: goldenApp(
              home: const ProAppointmentDetailScreen(appointmentId: 'b1'),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/$name.png'),
        );
      });
    }

    // ---- MyWeli › Confirmer --------------------------------------------------

    for (final (name, scale, phone, pressed) in [
      ('confirm_number_w360', 1.0, '+2250700000101', false),
      ('confirm_number_w360_x2', 2.0, '+2250700000101', false),
      ('confirm_no_number_w360', 1.0, '', false),
      ('confirm_no_number_pressed_w360', 1.0, '', true),
      ('confirm_no_number_pressed_w360_x2', 2.0, '', true),
    ]) {
      testWidgets(name, (tester) async {
        goldenSurface(tester, size: Size(360, scale > 1 ? 2000 : 1000));
        scaled(tester, scale);
        final people = List.of(MockData.users);
        addTearDown(
          () => MockData.users
            ..clear()
            ..addAll(people),
        );
        final auth = await signInConsumer(tester);
        await tester.runAsync(() => auth.updateUser(phone: phone));
        final free = MockData.providers.firstWhere((p) => !p.depositRequired);
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthProvider>.value(value: auth),
              ChangeNotifierProvider(create: (_) => ProviderProvider()),
              ChangeNotifierProvider(create: (_) => AppointmentProvider()),
              ChangeNotifierProvider(create: (_) => LocalityProvider()),
              ChangeNotifierProvider(create: (_) => MessagingProvider()),
            ],
            child: goldenApp(
              home: BookingConfirmationScreen(
                providerId: free.id,
                serviceIds: [free.services.first.id],
                appointmentDateTime: DateTime.utc(2026, 3, 14, 9),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
        if (pressed) {
          await tester.tap(find.text('Confirmer la réservation'));
          await tester.pump();
          // The account read again, then the button’s text back from busy.
          await tester.pump(const Duration(milliseconds: 500));
          await tester.pump(const Duration(milliseconds: 500));
        }
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/$name.png'),
        );
      });
    }
  }, skip: kGoldensSkip);
}
