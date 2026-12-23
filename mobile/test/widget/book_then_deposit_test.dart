import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:myweli/core/auth/open_sign_in.dart';
import 'package:myweli/core/di/dependency_injection.dart';
import 'package:myweli/core/push/push_registration.dart';
import 'package:myweli/core/theme/app_theme.dart';
import 'package:myweli/core/utils/app_clock.dart';
import 'package:myweli/core/utils/deposit.dart';
import 'package:myweli/core/utils/deposit_refusal.dart';
import 'package:myweli/core/utils/formatters.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/models/api_response.dart';
import 'package:myweli/models/appointment.dart';
import 'package:myweli/models/messaging.dart';
import 'package:myweli/models/provider.dart' as models;
import 'package:myweli/providers/appointment_provider.dart';
import 'package:myweli/providers/auth_provider.dart';
import 'package:myweli/providers/locality_provider.dart';
import 'package:myweli/providers/messaging_provider.dart';
import 'package:myweli/providers/provider_provider.dart';
import 'package:myweli/screens/booking/booking_confirmation_screen.dart';
import 'package:myweli/services/interfaces/push_notification_service_interface.dart';
import 'package:myweli/services/mock/mock_appointment_service.dart';
import 'package:myweli/services/mock/mock_auth_service.dart';
import 'package:myweli/services/mock/mock_data.dart';
import 'package:myweli/services/mock/mock_device_registration_service.dart';
import 'package:myweli/services/mock/mock_locality_service.dart';
import 'package:myweli/services/mock/mock_messaging_service.dart';
import 'package:myweli/services/mock/mock_provider_service.dart';
import 'package:myweli/services/mock/mock_push_notification_service.dart';
import 'package:myweli/widgets/booking/deposit_payment_sheet.dart';
import 'package:myweli/widgets/common/app_button.dart';
import 'package:myweli/widgets/common/app_snack_bar.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fonts.dart';
import '../support/pump_app.dart';
import '../support/settle.dart';
import '../support/sign_in.dart';
import '../support/surface.dart';

/// Decision 416 — docs/design/client-book-then-deposit.md.
///
/// **The defect.** At a salon that asks for a deposit, « Confirmer » opened a
/// sheet with « Payer avec Wave » BEFORE any booking existed, and sent the
/// booking only on « J’ai payé l’acompte ». A time taken while she paid, or
/// the app left in Wave, was money with the salon and no booking.
///
/// **Now**: « Confirmer la réservation » books. The deposit is asked for on the
/// booking the server made — its id, its figures — and can wait.
class _Server extends MockAppointmentService {
  /// What each booking request carried: its capture (none, since), and the
  /// deposit the page showed.
  final bookings = <({String? capture, double shown})>[];

  /// (booking, capture) of each « Envoyer l’acompte ».
  final proofs = <(String, String)>[];

  /// The refusal's code, when the booking is refused.
  String? refuse;

  /// The deposit the SERVER sets; null: the one the page showed.
  double? deposit;

  /// Held until completed: the booking is out, not answered.
  Completer<void>? gate;

  /// The code her capture is refused with, when it is.
  String? refuseProof;

  /// Held until completed: her capture is out, not answered.
  Completer<void>? proofGate;

  static const refusal =
      'Ce créneau n’est plus disponible. Choisissez un autre horaire.';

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
    bookings.add((capture: depositScreenshotUrl, shown: depositAmount));
    await gate?.future;
    if (refuse != null) return ApiResponse.error(refusal, code: refuse);
    final set = deposit ?? depositAmount;
    // As `POST /appointments` answers: no salon facts, so no Mobile Money
    // number — the sheet takes that from the salon the page loaded.
    return ApiResponse.success(
      Appointment(
        id: 'made-1',
        userId: 'user1',
        providerId: providerId,
        serviceIds: serviceIds,
        appointmentDate: appointmentDateTime,
        status: AppointmentStatus.pending,
        totalPrice: 15000,
        depositAmount: set,
        balanceDue: 15000 - set,
        currency: 'XOF',
        createdAt: AppClock.now(),
      ),
    );
  }

  @override
  Future<ApiResponse<String>> uploadDepositScreenshot({
    required String source,
  }) async => ApiResponse.success('deposit/awa/capture.jpg');

  @override
  Future<ApiResponse<Appointment>> submitDeposit({
    required String appointmentId,
    required String screenshotKey,
  }) async {
    proofs.add((appointmentId, screenshotKey));
    await proofGate?.future;
    if (refuseProof case final code?) {
      return ApiResponse.error(
        kDepositRefusedForGood[code] ?? 'Le stockage ne répond pas.',
        code: code,
      );
    }
    return ApiResponse.success(
      MockData.appointments.first.copyWith(
        id: appointmentId,
        depositScreenshotUrl: screenshotKey,
      ),
    );
  }
}

/// The « booking confirmation » the app sends in sample mode.
class _Messages extends MockMessagingService {
  final sentTo = <String>[];

  @override
  Future<ApiResponse<OutboundMessage>> send({
    required String recipientPhone,
    required MessageTemplate template,
    Map<String, String> params = const {},
    MessageChannel preferred = MessageChannel.whatsApp,
  }) {
    sentTo.add(recipientPhone);
    return super.send(
      recipientPhone: recipientPhone,
      template: template,
      params: params,
      preferred: preferred,
    );
  }
}

void main() {
  final server = _Server();
  final messages = _Messages();
  final push = MockPushNotificationService(
    initial: PushPermissionStatus.granted,
  );

  setUpAll(() async {
    await loadRealFonts();
    await initializeDateFormatting('fr_FR', null);
    SharedPreferences.setMockInitialValues({});
    serviceLocator
      ..authService = MockAuthService()
      ..providerService = MockProviderService()
      ..appointmentService = server
      ..messagingService = messages
      ..localityService = MockLocalityService()
      // Already allowed: the offer of notifications is not this file's.
      ..pushNotificationService = push
      ..pushRegistration = PushRegistration(
        push: push,
        devices: MockDeviceRegistrationService(),
      );
  });

  setUp(() {
    server
      ..bookings.clear()
      ..proofs.clear()
      ..refuse = null
      ..deposit = null
      ..gate = null
      ..refuseProof = null
      ..proofGate = null;
    messages.sentTo.clear();
  });

  tearDown(SignInGate.reset);

  final free = MockData.providers.firstWhere((p) => !p.depositRequired);
  final paid = MockData.providers.firstWhere((p) => p.depositRequired);

  /// What the page shows for [paid]'s first service, by the salon's own rule.
  final shown = computeDeposit(
    total: paid.services.first.price,
    depositRequired: true,
    percentage: paid.depositPercentage,
  );

  late GoRouter router;

  Future<void> open(WidgetTester tester, models.Provider salon) async {
    pinSurface(tester, size: const Size(400, 1800));
    final auth = await signInConsumer(tester);
    router = GoRouter(
      initialLocation: '/hub',
      routes: [
        GoRoute(
          path: '/hub',
          builder: (_, _) => const Scaffold(body: Text('HUB')),
        ),
        GoRoute(
          path: '/confirm',
          builder: (_, _) => BookingConfirmationScreen(
            providerId: salon.id,
            serviceIds: [salon.services.first.id],
            appointmentDateTime: AppClock.now().add(const Duration(days: 3)),
          ),
        ),
        GoRoute(
          path: '/bookings',
          builder: (_, _) => const Scaffold(body: Text('RENDEZ-VOUS')),
        ),
        GoRoute(
          path: '/other',
          builder: (_, _) => const Scaffold(body: Text('AUTRE PAGE')),
        ),
      ],
    );
    await tester.pumpWidget(
      wrapApp(
        routerConfig: router,
        theme: AppTheme.themeData(fontFamily: kRealFont),
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
          ChangeNotifierProvider(create: (_) => ProviderProvider()),
          ChangeNotifierProvider(create: (_) => AppointmentProvider()),
          ChangeNotifierProvider(create: (_) => LocalityProvider()),
          ChangeNotifierProvider(create: (_) => MessagingProvider()),
        ],
      ),
    );
    unawaited(router.push('/confirm'));
    await settleMocks(tester, rounds: 4);
  }

  String at() => router.state.uri.toString();
  String money(double amount) => Formatters.formatCurrency(amount);

  final confirm = find.widgetWithText(AppButton, 'Confirmer la réservation');
  final sheet = find.byType(BottomSheet);
  final send = find.widgetWithText(AppButton, 'Envoyer l’acompte');

  /// Everything a person could pay or « have paid » with.
  void expectNothingToPayWith() {
    expect(sheet, findsNothing);
    for (final text in ['Payer avec Wave', 'Copier', 'J’ai payé l’acompte']) {
      expect(find.text(text), findsNothing, reason: '« $text »');
    }
    expect(find.textContaining('Payer l’acompte'), findsNothing);
    expect(find.text(paid.depositMobileMoneyNumber!), findsNothing);
  }

  Future<void> book(WidgetTester tester) async {
    await tester.tap(confirm);
    await settleMocks(tester, rounds: 3);
  }

  const sent = 'Réservation envoyée · en attente de confirmation du salon';
  const sentPaid = 'Acompte envoyé · en attente de confirmation du salon';

  group('before « Confirmer »', () {
    testWidgets('a salon with a deposit: the same button as any other, the '
        'line that says when the deposit is paid, and nothing to pay with', (
      tester,
    ) async {
      await open(tester, paid);

      expect(confirm, findsOneWidget);
      expect(find.text(kDepositComesAfter), findsOneWidget);
      // Shown as the salon's rule gives it (twice at 50 %: it is the rest too).
      expect(find.text(money(shown)), findsWidgets);
      expectNothingToPayWith();
      expect(server.bookings, isEmpty);
    });

    testWidgets('a salon without one: no line about a deposit', (tester) async {
      await open(tester, free);

      expect(confirm, findsOneWidget);
      expect(find.text(kDepositComesAfter), findsNothing);
    });
  });

  group('« Confirmer la réservation » at a salon with a deposit', () {
    testWidgets('books first, with no capture — and only then is there '
        'anything to pay with, on the booking made', (tester) async {
      await open(tester, paid);
      await book(tester);

      expect(server.bookings, [(capture: null, shown: shown)]);
      expect(sheet, findsOneWidget);
      expect(find.text(kDepositJustBooked), findsOneWidget);
      // The salon's account, which the booking's answer does not carry.
      expect(find.text(paid.depositMobileMoneyNumber!), findsOneWidget);
      expect(find.text('Copier'), findsOneWidget);
      expect(find.text('Payer avec Wave'), findsOneWidget);
      expect(find.widgetWithText(AppButton, 'Plus tard'), findsOneWidget);
      expect(at(), '/confirm', reason: 'the sheet is over her page');
    });

    // The defect itself: this refusal used to come AFTER « Payer avec Wave ».
    for (final code in ['slot_unavailable', 'provider_suspended']) {
      testWidgets('refused ($code): the sentence, one request, and no payment '
          'was ever offered', (tester) async {
        await open(tester, paid);
        server.refuse = code;
        await book(tester);

        expectNothingToPayWith();
        expect(find.widgetWithText(SnackBar, _Server.refusal), findsOneWidget);
        expect(server.bookings, hasLength(1));
        expect(server.proofs, isEmpty);
        expect(at(), '/confirm');
        expect(tester.widget<AppButton>(confirm).isLoading, isFalse);
      });
    }

    testWidgets('the deposit asked is the SERVER’s, not the page’s: the sheet '
        'shows the booking’s own figures', (tester) async {
      await open(tester, paid);
      server.deposit = 4500;
      expect(shown, isNot(4500), reason: 'the scenario');
      await book(tester);

      final onSheet = find.descendant(
        of: sheet,
        matching: find.text(money(4500)),
      );
      expect(onSheet, findsOneWidget);
      expect(
        find.descendant(
          of: sheet,
          matching: find.text('Solde ${money(10500)} à régler au salon'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sheet, matching: find.text(money(shown))),
        findsNothing,
      );
    });

    // A notification's page, opened over this one while the booking is out.
    testWidgets('made while another page is over this one: the deposit is not '
        'asked over a page that is not its own, and she is told', (
      tester,
    ) async {
      await open(tester, paid);
      server.gate = Completer();
      await tester.tap(confirm);
      await tester.pump();
      unawaited(router.push('/other'));
      await settleMocks(tester, rounds: 2);
      expect(find.text('AUTRE PAGE'), findsOneWidget, reason: 'the scenario');
      server.gate!.complete();
      await settleMocks(tester, rounds: 3);

      expect(sheet, findsNothing);
      expect(find.text('Payer avec Wave'), findsNothing);
      expect(find.widgetWithText(SnackBar, kBookedDepositOwed), findsOneWidget);
      expect(server.bookings, hasLength(1));
    });

    // A confirmation is not sent while the deposit is still owed.
    testWidgets('no « booking confirmation » message leaves with a deposit '
        'owed; without one, it does', (tester) async {
      await open(tester, paid);
      await book(tester);
      expect(sheet, findsOneWidget, reason: 'the scenario');
      expect(messages.sentTo, isEmpty);
    });

    testWidgets('…and the control: at a salon without a deposit, it leaves', (
      tester,
    ) async {
      await open(tester, free);
      await book(tester);
      expect(messages.sentTo, [kConsumerPhone]);
    });

    // The salon began asking for one after her page loaded: the page knows no
    // account to pay to, and the sheet would say the salon has none.
    testWidgets('the server set a deposit this page never showed, and knows no '
        'account for: no sheet, and she is sent to her appointment, which has '
        'it', (tester) async {
      await open(tester, free);
      expect(free.depositMobileMoneyNumber, isNull, reason: 'the scenario');
      server.deposit = 3000;
      await book(tester);

      expect(sheet, findsNothing);
      expect(at(), '/bookings');
      expect(find.widgetWithText(SnackBar, kBookedDepositOwed), findsOneWidget);
      expect(server.bookings, hasLength(1));
    });

    // The salon turned deposits off between her page and her press.
    testWidgets('the server set no deposit after all: no sheet, and the '
        'sentence of a booking without one', (tester) async {
      await open(tester, paid);
      server.deposit = 0;
      await book(tester);

      expect(sheet, findsNothing);
      expect(at(), '/bookings');
      expect(find.widgetWithText(SnackBar, sent), findsOneWidget);
    });
  });

  group(
    'after the sheet: « Mes rendez-vous », one booking, and what is true',
    () {
      Future<void> opened(WidgetTester tester) async {
        await open(tester, paid);
        await book(tester);
        expect(sheet, findsOneWidget, reason: 'the scenario');
      }

      void expectBookedOnce(String said) {
        expect(sheet, findsNothing);
        expect(at(), '/bookings');
        expect(find.widgetWithText(SnackBar, said), findsOneWidget);
        expect(server.bookings, hasLength(1));
      }

      testWidgets('« Plus tard »: the deposit is still to send', (
        tester,
      ) async {
        await opened(tester);
        await tester.tap(find.widgetWithText(AppButton, 'Plus tard'));
        await settleMocks(tester, rounds: 3);

        expectBookedOnce(kBookedDepositOwed);
        expect(server.proofs, isEmpty);
      });

      testWidgets('« Fermer »: the same', (tester) async {
        await opened(tester);
        await tester.tap(find.byTooltip('Fermer'));
        await settleMocks(tester, rounds: 3);

        expectBookedOnce(kBookedDepositOwed);
        expect(server.proofs, isEmpty);
      });

      // While it fits. Once it scrolls a drag scrolls it, hence « Fermer ».
      testWidgets('swiped away: the same', (tester) async {
        await opened(tester);
        await tester.fling(
          find.text(kDepositJustBooked),
          const Offset(0, 600),
          2000,
        );
        await settleMocks(tester, rounds: 3);

        expectBookedOnce(kBookedDepositOwed);
        expect(server.proofs, isEmpty);
      });

      testWidgets('closed by a touch outside it: the same', (tester) async {
        await opened(tester);
        await tester.tapAt(const Offset(200, 20));
        await settleMocks(tester, rounds: 3);

        expectBookedOnce(kBookedDepositOwed);
        expect(server.proofs, isEmpty);
      });

      testWidgets('her capture sent: it is attached to the booking just made, '
          'and she is told the deposit is with the salon', (tester) async {
        await opened(tester);
        await tester.tap(find.text('Joindre une capture du paiement'));
        await settleMocks(tester);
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
        await settleMocks(tester, rounds: 2);
        await tester.tap(send);
        await settleMocks(tester, rounds: 3);

        expect(server.proofs, [('made-1', 'deposit/awa/capture.jpg')]);
        expectBookedOnce(sentPaid);
      });

      // ---- her capture refused for good -----------------------------------
      // docs/design/deposit-proof-late-or-not-due.md §3.3.

      /// Her capture attached, and « Envoyer l’acompte » pressed.
      Future<void> sendCapture(WidgetTester tester) async {
        await tester.tap(find.text('Joindre une capture du paiement'));
        await settleMocks(tester);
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
        await settleMocks(tester, rounds: 2);
        await tester.tap(send);
        await tester.pump();
      }

      for (final code in kDepositRefusedForGood.keys) {
        final sentence = kDepositRefusedForGood[code]!;

        testWidgets('her capture refused for good ($code): the sheet says '
            'why and stays; closed, she is on « Mes rendez-vous » under no '
            'message — least of all « Envoyez l’acompte »', (tester) async {
          await opened(tester);
          server.refuseProof = code;
          await sendCapture(tester);
          await settleMocks(tester, rounds: 3);

          // Still on the page she booked from, the reason in front of her.
          expect(sheet, findsOneWidget);
          expect(find.text(sentence), findsOneWidget);
          expect(send, findsNothing);
          expect(at(), '/confirm');

          await tester.tap(find.widgetWithText(AppButton, 'Fermer'));
          await settleMocks(tester, rounds: 3);

          expect(sheet, findsNothing);
          expect(at(), '/bookings');
          expect(find.byType(SnackBar), findsNothing);
          expect(find.text(kBookedDepositOwed), findsNothing);
          expect(server.bookings, hasLength(1));
          expect(server.proofs, hasLength(1));
        });

        testWidgets('she closed the sheet with her capture still leaving, and '
            'it is refused for good ($code): the bar under « Mes rendez-vous » '
            'says why, as an error', (tester) async {
          await opened(tester);
          server
            ..refuseProof = code
            ..proofGate = Completer();
          await sendCapture(tester);
          await tester.tap(find.byTooltip('Fermer'));
          await settleMocks(tester, rounds: 3);
          expect(sheet, findsNothing);
          expect(at(), '/confirm', reason: 'her capture is still out');
          expect(find.byType(SnackBar), findsNothing);

          server.proofGate!.complete();
          await settleMocks(tester, rounds: 3);

          expect(at(), '/bookings');
          final bar = find.widgetWithText(SnackBar, sentence);
          expect(bar, findsOneWidget);
          expect(
            tester.widget<SnackBar>(bar).backgroundColor,
            SnackKind.error.color,
          );
          expect(find.text(kBookedDepositOwed), findsNothing);
          expect(server.bookings, hasLength(1));
        });
      }

      testWidgets('refused by a failure another try can fix, then « Plus '
          'tard »: the deposit is still to send (the control)', (tester) async {
        await opened(tester);
        server.refuseProof = 'storage_unavailable';
        await sendCapture(tester);
        await settleMocks(tester, rounds: 3);
        expect(sheet, findsOneWidget);
        expect(send, findsOneWidget, reason: 'she can send again');

        await tester.tap(find.widgetWithText(AppButton, 'Plus tard'));
        await settleMocks(tester, rounds: 3);
        expectBookedOnce(kBookedDepositOwed);
      });
    },
  );
}
