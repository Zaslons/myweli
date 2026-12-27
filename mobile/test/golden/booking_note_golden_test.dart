import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:myweli/core/di/dependency_injection.dart';
import 'package:myweli/core/utils/app_clock.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/models/api_response.dart';
import 'package:myweli/models/appointment.dart';
import 'package:myweli/models/journal_day.dart';
import 'package:myweli/providers/pro_appointment_provider.dart';
import 'package:myweli/providers/pro_auth_provider.dart';
import 'package:myweli/providers/pro_journal_provider.dart';
import 'package:myweli/screens/provider/appointments/pro_appointment_detail_screen.dart';
import 'package:myweli/screens/provider/journal/pro_journal_screen.dart';
import 'package:myweli/services/mock/mock_auth_service.dart';
import 'package:myweli/services/mock/mock_pro_service.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/golden.dart';
import '../support/sign_in.dart';

/// The note on a booking, where its salon reads it
/// (docs/design/salon-sees-booking-note.md §3): « Détails », and the mark and
/// the long press of « Ma journée ».
class _Salon extends MockProService {
  late Appointment booking;

  @override
  Future<ApiResponse<Appointment>> getAppointment(String appointmentId) async =>
      ApiResponse.success(booking);

  @override
  Future<ApiResponse<JournalDay>> getJournalDay(
    SalonId providerId,
    DateTime date,
  ) async => ApiResponse.success(
    JournalDay(date: '2026-03-11', artists: const [], appointments: [booking]),
  );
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
        ..proService = salon;
    });
    setUp(() => AppClock.freeze(now));
    tearDown(AppClock.restore);

    Appointment booking({
      String userId = 'u1',
      String notes =
          'Allergie à l’ammoniaque.\n'
          'Cheveux fragiles, merci de ne pas tirer. Je viens avec ma fille de '
          'huit ans.',
    }) => Appointment(
      id: 'b1',
      userId: userId,
      providerId: const SalonId('provider1'),
      serviceIds: const ['service1'],
      appointmentDate: DateTime.utc(2026, 3, 11, 14),
      status: AppointmentStatus.pending,
      totalPrice: 15000,
      depositAmount: 5000,
      clientDisplayName: 'Awa Koné',
      clientNoShowCount: 1,
      clientContact: userId == 'manual'
          ? null
          : const ClientContact(phone: '+2250700000101', verified: false),
      notes: notes,
      createdAt: DateTime.utc(2026, 3),
    );

    Future<void> pump(
      WidgetTester tester,
      Widget screen, {
      required Size size,
      required double scale,
    }) async {
      goldenSurface(tester, size: size, scale: scale);
      final auth = await signInPro(tester);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<ProAuthProvider>.value(value: auth),
            ChangeNotifierProvider(create: (_) => ProAppointmentProvider()),
            ChangeNotifierProvider(create: (_) => ProJournalProvider()),
          ],
          child: goldenApp(home: screen),
        ),
      );
      await settleMocks(tester, rounds: 4);
    }

    for (final (name, scale, userId) in [
      ('pro_booking_note_w360', 1.0, 'u1'),
      ('pro_booking_note_w360_x2', 2.0, 'u1'),
      ('pro_booking_note_salon_w360', 1.0, 'manual'),
    ]) {
      testWidgets(name, (tester) async {
        salon.booking = booking(userId: userId);
        await pump(
          tester,
          const ProAppointmentDetailScreen(appointmentId: 'b1'),
          size: Size(360, scale > 1 ? 2300 : 1100),
          scale: scale,
        );
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/$name.png'),
        );
      });
    }

    for (final (name, scale, pressed) in [
      ('pro_journal_note_w360', 1.0, false),
      ('pro_journal_note_w360_x2', 2.0, false),
      ('pro_journal_note_sheet_w360', 1.0, true),
      ('pro_journal_note_sheet_w360_x2', 2.0, true),
    ]) {
      testWidgets(name, (tester) async {
        salon.booking = booking();
        await pump(
          tester,
          const ProJournalScreen(),
          size: const Size(360, 780),
          scale: scale,
        );
        final card = find.text('Awa Koné');
        expect(card, findsOneWidget);
        if (pressed) {
          await tester.longPress(card);
          await settleMocks(tester, rounds: 2);
          expect(find.text('Note du client'), findsOneWidget);
        }
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/$name.png'),
        );
      });
    }
  }, skip: kGoldensSkip);
}
