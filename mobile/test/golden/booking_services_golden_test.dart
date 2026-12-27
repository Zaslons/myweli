import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:myweli/core/di/dependency_injection.dart';
import 'package:myweli/core/utils/app_clock.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/models/api_response.dart';
import 'package:myweli/models/appointment.dart';
import 'package:myweli/providers/pro_appointment_provider.dart';
import 'package:myweli/providers/pro_auth_provider.dart';
import 'package:myweli/providers/pro_journal_provider.dart';
import 'package:myweli/screens/provider/appointments/pro_appointment_detail_screen.dart';
import 'package:myweli/services/mock/mock_auth_service.dart';
import 'package:myweli/services/mock/mock_pro_service.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/golden.dart';
import '../support/sign_in.dart';

/// What was booked, on « Détails » in MyWeli Pro
/// (docs/design/pro-booking-names-services.md §3, §8).
class _Salon extends MockProService {
  late Appointment booking;

  @override
  Future<ApiResponse<Appointment>> getAppointment(String appointmentId) async =>
      ApiResponse.success(booking);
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

    // `service1` is « Coupe Homme » in the mock salon; the other one was
    // deleted since, and its name is the one kept with the booking.
    for (final (name, scale, deleted) in [
      (
        'pro_booking_services_w360',
        1.0,
        'Tresses africaines avec rajouts et perles',
      ),
      (
        'pro_booking_services_w360_x2',
        2.0,
        'Tresses africaines avec rajouts et perles',
      ),
      // Wider than the card in the page's own size: the names take the next
      // one down, and the word stays whole.
      (
        'pro_booking_services_long_word_w360_x2',
        2.0,
        'Photorajeunissement du visage',
      ),
    ]) {
      testWidgets(name, (tester) async {
        salon.booking = Appointment(
          id: 'b1',
          userId: 'u1',
          providerId: const SalonId('provider1'),
          serviceIds: const ['gone', 'service1'],
          serviceLines: [
            BookedService(serviceId: 'gone', name: deleted),
            const BookedService(serviceId: 'service1', name: 'Coupe'),
          ],
          appointmentDate: DateTime.utc(2026, 3, 11, 14),
          status: AppointmentStatus.pending,
          totalPrice: 25000,
          clientDisplayName: 'Awa Koné',
          clientContact: const ClientContact(
            phone: '+2250700000101',
            verified: false,
          ),
          notes: 'Allergie à l’ammoniaque.',
          createdAt: DateTime.utc(2026, 3),
        );
        goldenSurface(
          tester,
          size: Size(360, scale > 1 ? 1700 : 900),
          scale: scale,
        );
        final auth = await signInPro(tester);
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<ProAuthProvider>.value(value: auth),
              ChangeNotifierProvider(create: (_) => ProAppointmentProvider()),
              ChangeNotifierProvider(create: (_) => ProJournalProvider()),
            ],
            child: goldenApp(
              home: const ProAppointmentDetailScreen(appointmentId: 'b1'),
            ),
          ),
        );
        await settleMocks(tester, rounds: 4);
        expect(find.text(deleted), findsOneWidget);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/$name.png'),
        );
      });
    }
  }, skip: kGoldensSkip);
}
