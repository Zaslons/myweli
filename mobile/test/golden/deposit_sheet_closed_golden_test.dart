import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myweli/core/di/dependency_injection.dart';
import 'package:myweli/core/utils/deposit_refusal.dart';
import 'package:myweli/models/api_response.dart';
import 'package:myweli/models/appointment.dart';
import 'package:myweli/providers/appointment_provider.dart';
import 'package:myweli/providers/locality_provider.dart';
import 'package:myweli/services/mock/mock_appointment_service.dart';
import 'package:myweli/services/mock/mock_locality_service.dart';
import 'package:myweli/widgets/booking/deposit_payment_sheet.dart';
import 'package:myweli/widgets/common/app_button.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/golden.dart';

/// A server that refuses every capture with [code].
class _Server extends MockAppointmentService {
  String code = kDepositTimePassedCode;

  @override
  Future<ApiResponse<Appointment>> getAppointmentById(String id) async =>
      ApiResponse.error('Rendez-vous non trouvé');

  @override
  Future<ApiResponse<String>> uploadDepositScreenshot({
    required String source,
  }) async => ApiResponse.success('deposit/awa/capture.jpg');

  @override
  Future<ApiResponse<Appointment>> submitDeposit({
    required String appointmentId,
    required String screenshotKey,
  }) async => ApiResponse.error(kDepositRefusedForGood[code]!, code: code);
}

/// The deposit sheet once the server has refused the proof for good
/// (docs/design/deposit-proof-late-or-not-due.md §3.3): its title, the
/// sentence, « Fermer » — and nothing that pays or sends.
///
/// On a phone's own height, at 100 % and at 200 %: the sentence is the longest
/// thing this sheet ever says, and it has to be read whole.
void main() {
  group('goldens', () {
    final server = _Server();

    setUpAll(() async {
      await loadRealFonts();
      SharedPreferences.setMockInitialValues({});
      serviceLocator
        ..appointmentService = server
        ..localityService = MockLocalityService();
    });

    Future<void> refused(
      WidgetTester tester, {
      required String code,
      required double scale,
    }) async {
      server.code = code;
      // Opened and filled on a tall screen: the sample picker is not this
      // sheet's to fit. The phone's own height once the capture is attached.
      goldenSurface(tester, size: const Size(360, 2400), scale: scale);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => LocalityProvider()),
            ChangeNotifierProvider(create: (_) => AppointmentProvider()),
          ],
          child: goldenApp(
            home: Scaffold(
              appBar: AppBar(title: const Text('Confirmer')),
              body: Builder(
                builder: (context) => Center(
                  child: TextButton(
                    onPressed: () => showDepositSheet(
                      context,
                      appointmentId: 'rdv-1',
                      depositAmount: 6000,
                      balanceDue: 14000,
                      providerName: 'Beauté Divine',
                      depositOperator: 'wave',
                      depositCountryCode: 'CI',
                      depositNumber: '+2250700000001',
                      justBooked: true,
                    ),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
      await tester.tap(find.text('Joindre une capture du paiement'));
      for (var i = 0; i < 2; i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
      await tester.tap(
        find
            .descendant(
              of: find.ancestor(
                of: find.text('Choisir une image'),
                matching: find.byType(BottomSheet),
              ),
              matching: find.byType(GestureDetector),
            )
            .first,
      );
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
      expect(find.text('Capture jointe'), findsOneWidget, reason: 'scenario');

      tester.view.physicalSize = const Size(360, 780);
      await tester.pump();
      final send = find.widgetWithText(AppButton, 'Envoyer l’acompte');
      await tester.ensureVisible(send);
      await tester.pump();
      await tester.tap(send);
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }

      // ASSERT it: a golden cannot tell it photographed the wrong thing.
      expect(find.text(kDepositRefusedForGood[code]!), findsOneWidget);
      expect(send, findsNothing);
      expect(find.widgetWithText(AppButton, 'Fermer'), findsOneWidget);
    }

    for (final (name, code, scale) in const [
      ('deposit_sheet_closed_time_w360', 'appointment_passed', 1.0),
      ('deposit_sheet_closed_time_w360_x2', 'appointment_passed', 2.0),
      ('deposit_sheet_closed_state_w360', 'invalid_state', 1.0),
      ('deposit_sheet_closed_state_w360_x2', 'invalid_state', 2.0),
    ]) {
      testWidgets(name, (tester) async {
        await refused(tester, code: code, scale: scale);
        await expectGolden(tester, name);
      });
    }
  }, skip: kGoldensSkip);
}
