import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:myweli/core/di/dependency_injection.dart';
import 'package:myweli/core/utils/app_clock.dart';
import 'package:myweli/core/utils/deposit_refusal.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/models/api_response.dart';
import 'package:myweli/models/appointment.dart';
import 'package:myweli/providers/appointment_provider.dart';
import 'package:myweli/providers/auth_provider.dart';
import 'package:myweli/providers/locality_provider.dart';
import 'package:myweli/screens/appointments/appointment_detail_screen.dart';
import 'package:myweli/services/mock/mock_appointment_service.dart';
import 'package:myweli/services/mock/mock_auth_service.dart';
import 'package:myweli/services/mock/mock_locality_service.dart';
import 'package:myweli/widgets/common/app_button.dart';
import 'package:myweli/widgets/common/app_snack_bar.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/pump_app.dart';
import '../support/settle.dart';
import '../support/surface.dart';
import '../support/write_answer.dart';

/// The server this page talks to: one booking, and what it answers a capture.
class _Server extends MockAppointmentService {
  /// What the server holds: what every read of the booking answers.
  late Appointment held;
  var reads = 0;

  /// The code her capture is refused with, when it is.
  String? refuse;

  /// What the server holds once it has refused: the salon acted meanwhile.
  Appointment? heldAfterRefusal;

  /// Held until completed: her capture is out, not answered.
  Completer<void>? gate;
  final sent = <(String, String)>[];

  /// Whether the reads after this point reach nobody.
  ///
  /// The store reads the booking again behind an accepted proof
  /// (docs/design/booking-reads-and-answers.md §3). The « sent » tests hold
  /// what the page shows from the proof's ANSWER, until that read is back
  /// and for good when it fails: answered, it would bring the salon back
  /// whatever the answer had done to it.
  var readsReachNobody = false;

  @override
  Future<ApiResponse<Appointment>> getAppointmentById(String id) async {
    reads++;
    if (readsReachNobody) throw const SocketException('no network');
    return ApiResponse.success(held);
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
    sent.add((appointmentId, screenshotKey));
    await gate?.future;
    if (refuse case final code?) {
      held = heldAfterRefusal ?? held;
      return ApiResponse.error(
        kDepositRefusedForGood[code] ?? 'Le stockage ne répond pas.',
        code: code,
      );
    }
    held = held.copyWith(depositScreenshotUrl: screenshotKey);
    // As `POST /appointments/{id}/deposit` answers: the stored row, WITHOUT
    // the salon's facts, which the server adds on its read routes only. A
    // double that answered the whole booking hid a page that lost them.
    return ApiResponse.success(asAWriteAnswers(held));
  }
}

/// A deposit proof refused for good, seen from the booking's own page
/// (docs/design/deposit-proof-late-or-not-due.md §3.3).
///
/// The page judges « ahead or past » with the PHONE's clock. A phone that is
/// late still showed « Envoyer l’acompte » after the server had refused a
/// proof because the booking's time had come: the same button, the same
/// refusal, for as long as the phone stayed late.
void main() {
  final server = _Server();

  setUpAll(() async {
    await initializeDateFormatting('fr_FR', null);
    SharedPreferences.setMockInitialValues({});
    serviceLocator
      ..appointmentService = server
      ..authService = MockAuthService()
      ..localityService = MockLocalityService();
  });

  /// Pending, two days ahead BY THE PHONE'S CLOCK, a deposit due, no proof.
  Appointment booking({
    AppointmentStatus status = AppointmentStatus.pending,
    String? proof,
  }) => Appointment(
    id: 'a1',
    userId: 'u1',
    providerId: const SalonId('p1'),
    serviceIds: const ['s1'],
    appointmentDate: AppClock.now().add(const Duration(days: 2)),
    status: status,
    totalPrice: 20000,
    depositAmount: 5000,
    balanceDue: 15000,
    depositScreenshotUrl: proof,
    depositMobileMoneyOperator: 'wave',
    depositMobileMoneyNumber: '+2250700000001',
    providerCountryCode: 'CI',
    currency: 'XOF',
    // The salon's facts, as a read of the booking carries them.
    providerName: 'Beauté Divine',
    providerStatus: 'active',
    providerPhone: '+2250700000002',
    providerAddress: 'Rue des Jardins, Cocody',
    providerLatitude: 5.35,
    providerLongitude: -3.99,
    createdAt: AppClock.now(),
  );

  setUp(() {
    server
      ..held = booking()
      ..reads = 0
      ..readsReachNobody = false
      ..refuse = null
      ..heldAfterRefusal = null
      ..gate = null
      ..sent.clear();
  });

  final sheet = find.byType(BottomSheet);
  // The page's own button; the sheet has one of the same name.
  final offer = find.descendant(
    of: find.byType(AppointmentDetailScreen),
    matching: find.widgetWithText(AppButton, 'Envoyer l’acompte'),
  );
  final sendInSheet = find.descendant(
    of: sheet,
    matching: find.widgetWithText(AppButton, 'Envoyer l’acompte'),
  );
  final cancel = find.widgetWithText(AppButton, 'Annuler le rendez-vous');
  final move = find.widgetWithText(AppButton, 'Reporter');
  // The same button whatever it shows: busy, its words give way to a loader.
  final offerButton = find.byWidgetPredicate(
    (w) => w is AppButton && w.text == 'Envoyer l’acompte' && w.icon != null,
  );

  AppointmentProvider providerOf(WidgetTester tester) =>
      tester.element(find.byType(AppointmentDetailScreen)).read();

  Future<void> open(WidgetTester tester) async {
    pinSurface(tester, size: const Size(400, 2400));
    await tester.pumpWidget(
      wrapApp(
        providers: [
          ChangeNotifierProvider(create: (_) => AuthProvider()),
          ChangeNotifierProvider(create: (_) => AppointmentProvider()),
          ChangeNotifierProvider(create: (_) => LocalityProvider()),
        ],
        home: const AppointmentDetailScreen(appointmentId: 'a1'),
      ),
    );
    await settleMocks(tester, rounds: 3);
  }

  /// « Envoyer l’acompte » on the page, a capture attached, and sent.
  Future<void> sendCapture(WidgetTester tester) async {
    await tester.tap(offer);
    await settleMocks(tester);
    expect(sheet, findsOneWidget, reason: 'the scenario: the sheet is open');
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
    await tester.tap(sendInSheet);
    await tester.pump();
  }

  testWidgets('the control: pending, ahead by the phone’s clock, no proof — '
      'the page offers the sending, and the two moves', (tester) async {
    await open(tester);
    expect(find.text('Acompte à envoyer'), findsOneWidget);
    expect(offer, findsOneWidget);
    expect(cancel, findsOneWidget);
    expect(move, findsOneWidget);
  });

  testWidgets('refused because the booking’s time has come: the sheet says '
      'why; closed, the page offers no sending any more — though the phone '
      'still says « ahead » and the booking read again is unchanged', (
    tester,
  ) async {
    await open(tester);
    server.refuse = 'appointment_passed';
    await sendCapture(tester);
    await settleMocks(tester, rounds: 3);

    final sentence = kDepositRefusedForGood['appointment_passed']!;
    expect(sheet, findsOneWidget);
    expect(find.text(sentence), findsOneWidget);
    expect(sendInSheet, findsNothing);
    expect(server.reads, 2, reason: 'read again behind the refusal');
    expect(
      server.held.appointmentDate.isAfter(AppClock.now()),
      isTrue,
      reason: 'the scenario: by the phone’s clock the booking is ahead',
    );

    await tester.tap(find.widgetWithText(AppButton, 'Fermer'));
    await settleMocks(tester, rounds: 2);

    expect(sheet, findsNothing);
    expect(offer, findsNothing);
    expect(find.text('Acompte à envoyer'), findsNothing);
    expect(find.text('Aucun justificatif envoyé'), findsOneWidget);
    // The whole page takes the server's word, not the deposit row alone: the
    // move the page offers only AHEAD of the time is withdrawn too. (« Annuler
    // le rendez-vous » is offered on any open booking, whatever the time.)
    expect(move, findsNothing);
    expect(cancel, findsOneWidget);
    // She has just read the reason: nothing repeats it.
    expect(find.byType(SnackBar), findsNothing);
    expect(server.sent, hasLength(1));
  });

  testWidgets('refused because the salon answered meanwhile: the sheet says '
      'why, and the page under it shows the booking as the server holds it', (
    tester,
  ) async {
    await open(tester);
    server
      ..refuse = 'invalid_state'
      ..heldAfterRefusal = booking(
        status: AppointmentStatus.confirmed,
        proof: 'deposit/awa/first.jpg',
      );
    await sendCapture(tester);
    await settleMocks(tester, rounds: 3);

    expect(find.text(kDepositRefusedForGood['invalid_state']!), findsOneWidget);
    await tester.tap(find.widgetWithText(AppButton, 'Fermer'));
    await settleMocks(tester, rounds: 2);

    expect(sheet, findsNothing);
    expect(offer, findsNothing);
    expect(find.text('Acompte — justificatif envoyé'), findsOneWidget);
    expect(find.widgetWithText(AppButton, 'Voir ma capture'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    // Not the server's word on the TIME: a confirmed booking ahead keeps its
    // move.
    expect(move, findsOneWidget);
  });

  for (final code in kDepositRefusedForGood.keys) {
    testWidgets('she closed the sheet with her capture still leaving, and it '
        'is refused for good ($code): the page says why, as an error', (
      tester,
    ) async {
      await open(tester);
      server
        ..refuse = code
        ..gate = Completer();
      await sendCapture(tester);
      await tester.tap(find.byTooltip('Fermer'));
      await settleMocks(tester, rounds: 2);
      expect(sheet, findsNothing);
      expect(find.byType(SnackBar), findsNothing);

      server.gate!.complete();
      await settleMocks(tester, rounds: 3);

      final bar = find.widgetWithText(SnackBar, kDepositRefusedForGood[code]!);
      expect(bar, findsOneWidget);
      expect(
        tester.widget<SnackBar>(bar).backgroundColor,
        SnackKind.error.color,
      );
      expect(
        offer,
        code == kDepositTimePassedCode ? findsNothing : findsOneWidget,
        reason:
            'only the server’s word on the TIME withdraws the offer; the '
            'booking read again here is still pending and ahead',
      );
    });
  }

  testWidgets('the server’s word is on the TIME it refused: the salon moves '
      'the booking to a later day, and the page offers the sending and the '
      'move again', (tester) async {
    await open(tester);
    server.refuse = 'appointment_passed';
    await sendCapture(tester);
    await settleMocks(tester, rounds: 3);
    await tester.tap(find.widgetWithText(AppButton, 'Fermer'));
    await settleMocks(tester, rounds: 2);
    expect(offer, findsNothing, reason: 'the scenario: past, by the server');
    expect(move, findsNothing);

    // The control: read again unchanged, it stays past.
    await providerOf(tester).loadAppointmentById('a1');
    await settleMocks(tester, rounds: 2);
    expect(offer, findsNothing);

    // Still waiting for the salon's answer, and now three days later.
    server
      ..refuse = null
      ..held = server.held.copyWith(
        appointmentDate: server.held.appointmentDate.add(
          const Duration(days: 3),
        ),
      );
    await providerOf(tester).loadAppointmentById('a1');
    await settleMocks(tester, rounds: 2);

    expect(find.text('Acompte à envoyer'), findsOneWidget);
    expect(offer, findsOneWidget);
    expect(move, findsOneWidget);
    expect(find.text('Aucun justificatif envoyé'), findsNothing);
  });

  testWidgets('her capture still leaving after she closed the sheet: the '
      'page’s button is busy, and opens no second sheet over what the first '
      'one comes to', (tester) async {
    await open(tester);
    server
      ..refuse = 'appointment_passed'
      ..gate = Completer();
    await sendCapture(tester);
    await tester.tap(find.byTooltip('Fermer'));
    await settleMocks(tester, rounds: 2);
    expect(sheet, findsNothing, reason: 'the scenario: closed by hand');

    expect(tester.widget<AppButton>(offerButton).isLoading, isTrue);
    await tester.tap(offerButton, warnIfMissed: false);
    await settleMocks(tester, rounds: 2);
    expect(sheet, findsNothing);
    expect(server.sent, hasLength(1));

    server.gate!.complete();
    await settleMocks(tester, rounds: 3);
    expect(sheet, findsNothing);
    expect(
      find.widgetWithText(
        SnackBar,
        kDepositRefusedForGood['appointment_passed']!,
      ),
      findsOneWidget,
    );
  });

  testWidgets('another action still out, and no capture leaving: the button '
      'is busy like « Reporter » and « Annuler le rendez-vous » beside it', (
    tester,
  ) async {
    await open(tester);
    expect(tester.widget<AppButton>(offerButton).isLoading, isFalse);

    final provider = providerOf(tester);
    final reading = provider.loadAppointments();
    await tester.pump();
    expect(provider.isLoading, isTrue, reason: 'the scenario');
    expect(provider.depositLeaving('a1'), isFalse, reason: 'the scenario');
    expect(tester.widget<AppButton>(offerButton).isLoading, isTrue);
    // Busy, a button's words give way to a loader: found by what it is.
    for (final beside in ['Reporter', 'Annuler le rendez-vous']) {
      final button = find.byWidgetPredicate(
        (w) => w is AppButton && w.text == beside,
      );
      expect(tester.widget<AppButton>(button).isLoading, isTrue);
    }

    await settleMocks(tester, rounds: 3);
    await reading;
    await tester.pump();
    expect(tester.widget<AppButton>(offerButton).isLoading, isFalse);
  });

  testWidgets('her capture still leaving, the page left and OPENED AGAIN: '
      'the new page has read its booking, and its button is busy all the '
      'same — one sending, one outcome said', (tester) async {
    await open(tester);
    server.gate = Completer();
    await sendCapture(tester);
    await tester.tap(find.byTooltip('Fermer'));
    await settleMocks(tester, rounds: 2);
    expect(sheet, findsNothing, reason: 'the scenario: closed by hand');

    // The same booking's page again, a new one: it reads the booking.
    final readsBefore = server.reads;
    unawaited(
      tester
          .state<NavigatorState>(find.byType(Navigator))
          .pushReplacement(
            MaterialPageRoute<void>(
              builder: (_) =>
                  const AppointmentDetailScreen(appointmentId: 'a1'),
            ),
          ),
    );
    await settleMocks(tester, rounds: 3);
    expect(server.reads, readsBefore + 1, reason: 'the scenario: read again');
    expect(
      providerOf(tester).isLoading,
      isFalse,
      reason: 'the scenario: that read ended, and gave the one flag back',
    );

    expect(tester.widget<AppButton>(offerButton).isLoading, isTrue);
    await tester.tap(offerButton, warnIfMissed: false);
    await settleMocks(tester, rounds: 2);
    expect(sheet, findsNothing);
    expect(server.sent, hasLength(1));

    // The read behind the proof reaches nobody: what the new page then shows
    // is the proof's ANSWER. Answered, that read repainted the page, and the
    // lines below passed with the answer not taken.
    server.readsReachNobody = true;
    server.gate!.complete();
    await settleMocks(tester, rounds: 3);
    expect(server.sent, hasLength(1));
    expect(offerButton, findsNothing);
    expect(find.widgetWithText(AppButton, 'Voir ma capture'), findsOneWidget);
    expect(
      find.widgetWithText(
        SnackBar,
        'Acompte envoyé. En attente de confirmation du salon.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('she left the page with her capture still leaving, and it is '
      'refused for good: she is told all the same, where she is', (
    tester,
  ) async {
    await open(tester);
    server
      ..refuse = 'invalid_state'
      ..gate = Completer();
    await sendCapture(tester);
    await tester.tap(find.byTooltip('Fermer'));
    await settleMocks(tester, rounds: 2);

    // Another page takes this one's place.
    unawaited(
      tester
          .state<NavigatorState>(find.byType(Navigator))
          .pushReplacement(
            MaterialPageRoute<void>(
              builder: (_) => const Scaffold(body: Text('Ailleurs')),
            ),
          ),
    );
    await settleMocks(tester, rounds: 2);
    expect(find.byType(AppointmentDetailScreen), findsNothing);

    server.gate!.complete();
    await settleMocks(tester, rounds: 3);
    final bar = find.widgetWithText(
      SnackBar,
      kDepositRefusedForGood['invalid_state']!,
    );
    expect(bar, findsOneWidget);
    expect(tester.widget<SnackBar>(bar).backgroundColor, SnackKind.error.color);
  });

  testWidgets('« Annuler » after the server’s word on the time: the question '
      'does not promise the deposit back « car vous annulez … avant », on a '
      'phone that still says « ahead »', (tester) async {
    await open(tester);
    // A first proof was recorded meanwhile (another phone, a lost answer): the
    // salon's rule then depends on the time.
    server
      ..refuse = 'appointment_passed'
      ..heldAfterRefusal = server.held.copyWith(
        depositScreenshotUrl: 'deposit/awa/first.jpg',
      );
    await sendCapture(tester);
    await settleMocks(tester, rounds: 3);
    await tester.tap(find.widgetWithText(AppButton, 'Fermer'));
    await settleMocks(tester, rounds: 2);
    expect(
      server.held.appointmentDate.isAfter(AppClock.now()),
      isTrue,
      reason: 'the scenario: by the phone’s clock the booking is ahead',
    );

    await tester.tap(cancel);
    await settleMocks(tester, rounds: 2);
    final dialog = find.byType(AlertDialog);
    expect(dialog, findsOneWidget);
    expect(
      find.descendant(
        of: dialog,
        matching: find.textContaining('l’heure du rendez-vous est passée.'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: dialog,
        matching: find.textContaining('vous revient'),
      ),
      findsNothing,
    );
  });

  testWidgets('refused by a failure another try can fix: the sheet stays as '
      'it is; closed, the page still offers the sending and says nothing', (
    tester,
  ) async {
    await open(tester);
    server.refuse = 'storage_unavailable';
    await sendCapture(tester);
    await settleMocks(tester, rounds: 3);

    expect(sheet, findsOneWidget);
    expect(find.text('Le stockage ne répond pas.'), findsOneWidget);
    expect(sendInSheet, findsOneWidget);

    // No « Plus tard » here: that is the sheet of a booking just made.
    await tester.tap(find.byTooltip('Fermer'));
    await settleMocks(tester, rounds: 2);
    expect(sheet, findsNothing);
    expect(offer, findsOneWidget);
    expect(move, findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('sent: the page says so and its row shows the proof at once, '
      'from the answer, the read behind it reaching nobody — it kept '
      '« Acompte à envoyer »', (tester) async {
    await open(tester);
    server.readsReachNobody = true;
    await sendCapture(tester);
    await settleMocks(tester, rounds: 3);

    expect(sheet, findsNothing);
    expect(
      find.widgetWithText(
        SnackBar,
        'Acompte envoyé. En attente de confirmation du salon.',
      ),
      findsOneWidget,
    );
    expect(server.reads, 2, reason: 'read once more, and nobody answered');
    expect(find.text('Acompte à envoyer'), findsNothing);
    expect(offer, findsNothing);
    expect(find.text('Acompte — en attente de confirmation'), findsOneWidget);
    expect(find.widgetWithText(AppButton, 'Voir ma capture'), findsOneWidget);
  });

  testWidgets('sent: the page keeps the salon — its name, its address, « '
      'Appeler » and « Itinéraire » — though the server’s answer to a proof '
      'carries none of them', (tester) async {
    await open(tester);
    // Each of these is drawn from a fact the server's answer to a proof does
    // not carry. « Voir le salon » and « Reporter » are not asserted: a
    // booking with no salon status reads as a live salon's, so both stay
    // whatever the answer holds.
    final call = find.widgetWithText(AppButton, 'Appeler');
    final route = find.widgetWithText(AppButton, 'Itinéraire');
    expect(find.text('Beauté Divine'), findsWidgets, reason: 'the scenario');
    expect(find.textContaining('Rue des Jardins'), findsWidgets);
    expect(call, findsOneWidget, reason: 'the scenario');
    expect(route, findsOneWidget, reason: 'the scenario');

    server.readsReachNobody = true;
    await sendCapture(tester);
    await settleMocks(tester, rounds: 3);
    expect(sheet, findsNothing);
    expect(find.text('Acompte — en attente de confirmation'), findsOneWidget);

    expect(find.text('Beauté Divine'), findsWidgets);
    expect(find.text('Salon'), findsNothing);
    expect(find.textContaining('Rue des Jardins'), findsWidgets);
    expect(call, findsOneWidget);
    expect(route, findsOneWidget);
  });
}
