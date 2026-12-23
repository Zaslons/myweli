import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myweli/core/di/dependency_injection.dart';
import 'package:myweli/core/theme/app_theme.dart';
import 'package:myweli/models/api_response.dart';
import 'package:myweli/models/appointment.dart';
import 'package:myweli/providers/appointment_provider.dart';
import 'package:myweli/providers/locality_provider.dart';
import 'package:myweli/services/mock/mock_appointment_service.dart';
import 'package:myweli/services/mock/mock_data.dart';
import 'package:myweli/services/mock/mock_locality_service.dart';
import 'package:myweli/widgets/booking/deposit_payment_sheet.dart';
import 'package:myweli/widgets/common/app_button.dart';
import 'package:provider/provider.dart';

import '../support/fonts.dart';
import '../support/pump_app.dart';
import '../support/settle.dart';
import '../support/surface.dart';

/// The deposit sheet (docs/design/client-book-then-deposit.md, decision 416).
///
/// It has ONE job since: attach the capture of a payment to a booking that
/// exists. It used to make the booking too, on « J’ai payé l’acompte », after
/// offering « Payer avec Wave » — and it could not scroll.
class _Server extends MockAppointmentService {
  /// (booking, capture) of each sending.
  final sent = <(String, String)>[];
  bool refuse = false;
  Completer<void>? gate;

  /// The upload of the capture: held, and refused, when asked to.
  bool refuseUpload = false;
  Completer<void>? uploadGate;

  @override
  Future<ApiResponse<String>> uploadDepositScreenshot({
    required String source,
  }) async {
    await uploadGate?.future;
    return refuseUpload
        ? ApiResponse.error('Capture refusée')
        : ApiResponse.success('deposit/awa/capture.jpg');
  }

  @override
  Future<ApiResponse<Appointment>> submitDeposit({
    required String appointmentId,
    required String screenshotKey,
  }) async {
    sent.add((appointmentId, screenshotKey));
    await gate?.future;
    return refuse
        ? ApiResponse.error('Refusé par le serveur', code: 'invalid_state')
        : ApiResponse.success(
            MockData.appointments.first.copyWith(
              depositScreenshotUrl: screenshotKey,
            ),
          );
  }
}

const _number = '+2250707123456';
const _missingProof = 'Ajoutez la capture d’écran du paiement pour l’envoyer.';
const _noAccount =
    'Ce salon n’a pas encore configuré de compte pour l’acompte. '
    'Contactez-le directement.';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final server = _Server();

  setUpAll(() async {
    // The sizes below are read as a phone draws them.
    await loadRealFonts();
    serviceLocator
      ..appointmentService = server
      ..localityService = MockLocalityService();
  });

  setUp(() {
    server
      ..sent.clear()
      ..refuse = false
      ..gate = null
      ..refuseUpload = false
      ..uploadGate = null;
  });

  /// What the sheet answered when it closed, and each sending it handed over.
  final answers = <bool?>[];
  final handed = <Future<bool>>[];
  setUp(() {
    answers.clear();
    handed.clear();
  });

  // Multi-pays MP2: the sheet resolves the operator's label + deep link from
  // the salon COUNTRY's catalog (LocalityProvider), never a client enum.
  Widget host({
    String operator = 'wave',
    String? number = _number,
    bool justBooked = false,
  }) => wrapApp(
    theme: AppTheme.themeData(fontFamily: kRealFont),
    providers: [
      ChangeNotifierProvider(create: (_) => LocalityProvider()),
      ChangeNotifierProvider(create: (_) => AppointmentProvider()),
    ],
    home: Scaffold(
      body: Builder(
        builder: (context) => ElevatedButton(
          onPressed: () async => answers.add(
            await showDepositSheet(
              context,
              appointmentId: 'rdv-1',
              depositAmount: 6000,
              balanceDue: 14000,
              providerName: 'Beauté Divine',
              depositOperator: operator,
              depositCountryCode: 'CI',
              depositNumber: number,
              justBooked: justBooked,
              onAsked: handed.add,
            ),
          ),
          child: const Text('open'),
        ),
      ),
    ),
  );

  /// [size]: null for the tests of what it does — tall enough for the sample
  /// image picker, which is not this sheet's to fit.
  Future<void> open(
    WidgetTester tester, {
    String operator = 'wave',
    String? number = _number,
    bool justBooked = false,
    Size? size,
    double scale = 1,
  }) async {
    pinSurface(tester, size: size ?? const Size(400, 1800), scale: scale);
    await tester.pumpWidget(
      host(operator: operator, number: number, justBooked: justBooked),
    );
    await tester.tap(find.text('open'));
    await settleMocks(tester, rounds: 2);
  }

  final sheet = find.byType(BottomSheet);
  final send = find.widgetWithText(AppButton, 'Envoyer l’acompte');
  final later = find.widgetWithText(AppButton, 'Plus tard');
  // The button, not its tooltip: the tooltip wraps the 40dp it draws, the
  // button is the 48dp a finger gets.
  final close = find.ancestor(
    of: find.byTooltip('Fermer'),
    matching: find.byType(IconButton),
  );
  final attach = find.text('Joindre une capture du paiement');

  Future<void> attachCapture(WidgetTester tester) async {
    await tester.ensureVisible(attach);
    await tester.tap(attach);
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
    expect(find.text('Capture jointe'), findsOneWidget, reason: 'the scenario');
  }

  testWidgets('Wave handle shows the Wave button + copyable number', (
    tester,
  ) async {
    await open(tester);

    expect(find.text('Payer avec Wave'), findsOneWidget);
    expect(find.text(_number), findsOneWidget);
    expect(find.text('Copier'), findsOneWidget);
    expect(send, findsOneWidget);
  });

  testWidgets('a non-Wave operator shows copy only (no Wave button)', (
    tester,
  ) async {
    await open(tester, operator: 'orangeMoney');

    expect(find.text('Payer avec Wave'), findsNothing);
    expect(find.text('Copier'), findsOneWidget);
    // The label comes from the catalog.
    expect(find.textContaining('Orange Money'), findsOneWidget);
  });

  // Decision 416. Each of these words meant « the booking is not made yet ».
  testWidgets('it books nothing: no « J’ai payé l’acompte », no « Payer '
      'l’acompte », and the capture is not « optionnel »', (tester) async {
    await open(tester, justBooked: true);

    expect(find.text('J’ai payé l’acompte'), findsNothing);
    expect(find.text('Payer l’acompte'), findsNothing);
    expect(find.textContaining('optionnel'), findsNothing);
    // Its title, and its button.
    expect(find.text('Envoyer l’acompte'), findsNWidgets(2));
  });

  testWidgets('its title is a heading, as a sheet’s is (SYSTEM §13.4)', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await open(tester);
    expect(
      tester
          .getSemantics(find.text('Envoyer l’acompte').first)
          .getSemanticsData()
          .headingLevel,
      1,
    );
    semantics.dispose();
  });

  group('opened as the booking is made', () {
    testWidgets('it says first that the time is hers — before the deposit, '
        'and before any way to pay', (tester) async {
      await open(tester, justBooked: true);

      final booked = tester.getRect(find.text(kDepositJustBooked));
      for (final after in [
        'Versé directement au salon. MyWeli ne prélève rien.',
        'Acompte',
        'Payer avec Wave',
        'Copier',
      ]) {
        expect(
          booked.bottom,
          lessThanOrEqualTo(tester.getRect(find.text(after)).top),
          reason: '« $after » is read before the booking is said',
        );
      }
    });

    testWidgets('« Plus tard » closes it, with nothing sent', (tester) async {
      await open(tester, justBooked: true);
      await tester.tap(later);
      await settleMocks(tester);

      expect(sheet, findsNothing);
      expect(answers, [null]);
      expect(server.sent, isEmpty);
    });

    testWidgets('« Plus tard » is off while her capture is leaving; « Fermer » '
        'stays', (tester) async {
      await open(tester, justBooked: true);
      await attachCapture(tester);
      server.gate = Completer();
      await tester.tap(send);
      await tester.pump();

      expect(tester.widget<AppButton>(later).onPressed, isNull);
      expect(tester.widget<IconButton>(close).onPressed, isNotNull);
      server.gate!.complete();
      await settleMocks(tester);
    });
  });

  group('opened from her appointment', () {
    testWidgets('nothing says a booking was just made, and no « Plus tard »', (
      tester,
    ) async {
      await open(tester);

      expect(find.text(kDepositJustBooked), findsNothing);
      expect(later, findsNothing);
    });

    testWidgets('« Fermer » closes it, with nothing sent', (tester) async {
      await open(tester);
      await tester.tap(close);
      await settleMocks(tester);

      expect(sheet, findsNothing);
      expect(answers, [null]);
      expect(server.sent, isEmpty);
    });
  });

  group('« Envoyer l’acompte »', () {
    testWidgets('without a capture: it says so, and sends nothing', (
      tester,
    ) async {
      await open(tester);
      await tester.tap(send);
      await settleMocks(tester);

      expect(find.text(_missingProof), findsOneWidget);
      expect(server.sent, isEmpty);
      expect(handed, isEmpty);
      expect(sheet, findsOneWidget);
    });

    testWidgets('with one: it goes to THIS booking, is handed to the page '
        'that opened the sheet, and the sheet answers true', (tester) async {
      await open(tester, justBooked: true);
      await attachCapture(tester);
      await tester.tap(send);
      await settleMocks(tester, rounds: 2);

      expect(server.sent, [('rdv-1', 'deposit/awa/capture.jpg')]);
      expect(handed, hasLength(1));
      expect(await handed.single, isTrue);
      expect(sheet, findsNothing);
      expect(answers, [true]);
    });

    testWidgets('refused: said in the sheet, which stays for another try', (
      tester,
    ) async {
      await open(tester);
      await attachCapture(tester);
      server.refuse = true;
      await tester.tap(send);
      await settleMocks(tester, rounds: 2);

      expect(find.text('Refusé par le serveur'), findsOneWidget);
      expect(sheet, findsOneWidget);
      expect(tester.widget<AppButton>(send).isLoading, isFalse);
      expect(answers, isEmpty);
    });
  });

  // The server refuses a required deposit without an account, so a NEW booking
  // never meets this. A salon that turned deposits off and cleared its number
  // while she still owed one does (client-book-then-deposit.md §1).
  testWidgets('a salon with no account for the deposit any more: the sentence, '
      'nothing to pay with, and her capture can still be sent', (tester) async {
    await open(tester, number: null);

    expect(find.text(_noAccount), findsOneWidget);
    expect(find.text('Payer avec Wave'), findsNothing);
    expect(find.text('Copier'), findsNothing);
    await attachCapture(tester);
    await tester.tap(send);
    await settleMocks(tester, rounds: 2);
    expect(server.sent, hasLength(1));
  });

  // ---- it fits ---------------------------------------------------------------
  //
  // Measured on 2026-12-23, before the sheet could scroll: at 200 % text its
  // button ended at 936 on a 360 × 780 screen; at 130 % it already overflowed
  // on 360 × 640 (35 px) and 375 × 667 (8 px). No test drew it at any size.
  group('it fits', () {
    const sizes = [Size(360, 640), Size(375, 667), Size(360, 780)];
    const scales = [1.0, 1.3, 2.0];

    Future<void> openAt(
      WidgetTester tester,
      Size size,
      double scale, {
      bool justBooked = true,
    }) async {
      await open(tester, justBooked: justBooked, size: size, scale: scale);
      expect(tester.takeException(), isNull, reason: 'as it opens');
    }

    /// On screen, whole, and the thing a tap there reaches.
    void expectReachable(WidgetTester tester, Finder control, Size size) {
      final rect = tester.getRect(control);
      expect(
        Offset.zero & size,
        predicate<Rect>(
          (screen) =>
              rect.top >= screen.top - 0.5 &&
              rect.bottom <= screen.bottom + 0.5 &&
              rect.left >= screen.left - 0.5 &&
              rect.right <= screen.right + 0.5,
          'holds $rect',
        ),
      );
      expect(
        control.hitTestable(),
        findsOneWidget,
        reason: 'something is drawn over it',
      );
      expect(rect.height, greaterThanOrEqualTo(48), reason: 'SYSTEM §13.2');
    }

    for (final size in sizes) {
      for (final scale in scales) {
        final at =
            '${size.width.round()} × ${size.height.round()} at '
            '${(scale * 100).round()} %';

        testWidgets('$at: nothing overflows, « Fermer » is in view as it '
            'opens, and every control can be reached', (tester) async {
          await openAt(tester, size, scale);

          // The way out, without a scroll: at 200 % a drag scrolls the sheet.
          expectReachable(tester, close, size);
          expect(tester.getRect(close).width, greaterThanOrEqualTo(48));
          expect(
            find.text(kDepositJustBooked).hitTestable(),
            findsOneWidget,
            reason: 'what it says first is in view as it opens',
          );

          for (final control in [
            find.widgetWithText(AppButton, 'Payer avec Wave'),
            find.ancestor(
              of: find.text('Copier'),
              matching: find.byType(InkWell),
            ),
            find.ancestor(of: attach, matching: find.byType(InkWell)),
            send,
            later,
          ]) {
            await tester.ensureVisible(control);
            await tester.pump();
            expectReachable(tester, control, size);
          }
          expect(tester.takeException(), isNull);
        });

        // Raised where the button was, so in view by its place alone: what
        // this holds is that the sheet takes one more line at every size.
        testWidgets('$at: the fault of a missing capture is in view, and '
            'nothing overflows with it', (tester) async {
          await openAt(tester, size, scale);
          await tester.ensureVisible(send);
          await tester.pump();
          await tester.tap(send);
          await settleMocks(tester);

          expect(tester.takeException(), isNull);
          expect(
            find.text(_missingProof).hitTestable(),
            findsOneWidget,
            reason: 'raised out of sight, the button would look dead',
          );
          final fault = tester.getRect(find.text(_missingProof));
          expect(fault.top, greaterThanOrEqualTo(0));
          expect(fault.bottom, lessThanOrEqualTo(size.height + 0.5));
        });
      }
    }

    // ---- what it says is seen ------------------------------------------------
    //
    // A sheet that scrolls can say something above or below what is on screen.
    // « Envoyer » raises its fault where the button was, so that one is in
    // view either way: these two are the lines that are not.

    ScrollPosition position(WidgetTester tester) => tester
        .state<ScrollableState>(
          find.descendant(of: sheet, matching: find.byType(Scrollable)),
        )
        .position;

    testWidgets('« Numéro copié » is raised above « Copier »: with the top of '
        'the sheet scrolled away, it is brought into view', (tester) async {
      await openAt(tester, const Size(360, 640), 2);
      final copy = find.ancestor(
        of: find.text('Copier'),
        matching: find.byType(InkWell),
      );
      // « Copier » at the top of what is on screen.
      await Scrollable.ensureVisible(tester.element(copy));
      await tester.pump();
      expect(position(tester).pixels, greaterThan(0), reason: 'the scenario');
      await tester.tap(copy);
      await settleMocks(tester);

      expect(find.text('Numéro copié').hitTestable(), findsOneWidget);
    });

    testWidgets('a capture that could not be uploaded is said under its row: '
        'with « Envoyer » below the screen, it is brought into view', (
      tester,
    ) async {
      const phone = Size(360, 640);
      await openAt(tester, phone, 2);
      server
        ..refuseUpload = true
        ..uploadGate = Completer();
      await tester.ensureVisible(attach);
      await tester.pump();
      await tester.tap(attach);
      // The sample picker is not this sheet's to fit: a taller screen while it
      // is open, the phone's own again once it has closed.
      tester.view.physicalSize = const Size(360, 2400);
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
      await settleMocks(tester);
      tester.view.physicalSize = phone;
      await tester.pump();
      // « Envoyer » just under what is on screen: its row is the last thing
      // seen, and the fault is raised between the two.
      await Scrollable.ensureVisible(tester.element(send), alignment: 1);
      await tester.pump();
      position(
        tester,
      ).jumpTo(position(tester).pixels - tester.getSize(send).height - 32);
      await tester.pump();
      expect(send.hitTestable(), findsNothing, reason: 'the scenario');

      server.uploadGate!.complete();
      await settleMocks(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('Capture refusée').hitTestable(), findsOneWidget);
    });

    // As tall as the screen at 200 %: not under the clock, where « Fermer »
    // could not be touched.
    testWidgets('a phone with a notch, at 200 %: the sheet starts under it', (
      tester,
    ) async {
      tester.view.padding = const FakeViewPadding(top: 47, bottom: 34);
      addTearDown(tester.view.resetPadding);
      await openAt(tester, const Size(375, 667), 2);

      expect(tester.getRect(close).top, greaterThanOrEqualTo(47));
      expect(tester.getRect(sheet).top, greaterThanOrEqualTo(47));
      await tester.ensureVisible(later);
      await tester.pump();
      expect(tester.getRect(later).bottom, lessThanOrEqualTo(667 - 34));
    });

    // Short enough to fit: it must not grow to fill the screen for nothing.
    testWidgets('at 100 % on a tall phone it is only as tall as what it holds, '
        'and nothing scrolls', (tester) async {
      await openAt(tester, const Size(393, 852), 1);

      expect(tester.getRect(sheet).top, greaterThan(100));
      final scroll = tester.state<ScrollableState>(
        find.descendant(of: sheet, matching: find.byType(Scrollable)),
      );
      expect(scroll.position.maxScrollExtent, 0);
    });
  });
}
