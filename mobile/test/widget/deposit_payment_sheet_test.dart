import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myweli/core/constants/failure_messages.dart';
import 'package:myweli/core/di/dependency_injection.dart';
import 'package:myweli/core/theme/app_theme.dart';
import 'package:myweli/core/utils/deposit_refusal.dart';
import 'package:myweli/models/api_response.dart';
import 'package:myweli/models/appointment.dart';
import 'package:myweli/providers/appointment_provider.dart';
import 'package:myweli/providers/locality_provider.dart';
import 'package:myweli/services/mock/mock_appointment_service.dart';
import 'package:myweli/services/mock/mock_data.dart';
import 'package:myweli/services/mock/mock_locality_service.dart';
import 'package:myweli/widgets/booking/deposit_payment_sheet.dart';
import 'package:myweli/widgets/common/app_button.dart';
import 'package:myweli/widgets/common/app_snack_bar.dart';
import 'package:myweli/widgets/common/inline_feedback.dart';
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

  /// The code of a refusal. One that sending again can fix, unless a test
  /// says otherwise: two codes are for good, and close the sheet.
  String? refuseCode = 'storage_unavailable';
  String refusedWords = 'Refusé par le serveur';
  Completer<void>? gate;

  /// The booking read again behind a refused sending: counted, never found.
  var readAgain = 0;

  @override
  Future<ApiResponse<Appointment>> getAppointmentById(String id) async {
    readAgain++;
    return ApiResponse.error('Rendez-vous non trouvé');
  }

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
        ? ApiResponse.error(refusedWords, code: refuseCode)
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
      ..refuseCode = 'storage_unavailable'
      ..refusedWords = 'Refusé par le serveur'
      ..readAgain = 0
      ..gate = null
      ..refuseUpload = false
      ..uploadGate = null;
  });

  /// How the sheet said it ended, each time it was opened.
  final answers = <DepositEnd>[];
  setUp(answers.clear);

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
      expect(answers, [const DepositEnd.notSent()]);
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
      expect(answers, [const DepositEnd.notSent()]);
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
      expect(sheet, findsOneWidget);
    });

    testWidgets('with one: it goes to THIS booking, the sheet closes, and '
        'answers « sent »', (tester) async {
      await open(tester, justBooked: true);
      await attachCapture(tester);
      await tester.tap(send);
      await settleMocks(tester, rounds: 2);

      expect(server.sent, [('rdv-1', 'deposit/awa/capture.jpg')]);
      expect(sheet, findsNothing);
      expect(answers, [const DepositEnd.sent()]);
    });

    testWidgets('refused by a failure another try can fix: said in the sheet, '
        'which stays as it is', (tester) async {
      await open(tester);
      await attachCapture(tester);
      server.refuse = true;
      await tester.tap(send);
      await settleMocks(tester, rounds: 2);

      expect(find.text('Refusé par le serveur'), findsOneWidget);
      expect(sheet, findsOneWidget);
      expect(tester.widget<AppButton>(send).isLoading, isFalse);
      expect(find.widgetWithText(AppButton, 'Payer avec Wave'), findsOneWidget);
      expect(find.text('Capture jointe'), findsOneWidget);
      expect(answers, isEmpty);

      // And the other try goes out: the same capture, to the same booking.
      server.refuse = false;
      await tester.tap(send);
      await settleMocks(tester, rounds: 2);
      expect(server.sent, hasLength(2));
      expect(server.sent.last, server.sent.first);
      expect(answers, [const DepositEnd.sent()]);
    });
  });

  // ---- refused for good ------------------------------------------------------
  //
  // docs/design/deposit-proof-late-or-not-due.md §3.3. The server answers that
  // the booking's time has come, or that it is no longer waiting: no second
  // sending can succeed, so the sheet stops offering the payment and the
  // sending, and says why and where to turn.
  group('refused for good', () {
    final rows =
        ((jsonDecode(
                      File(
                        '../docs/design/fixtures/deposit-refusals.json',
                      ).readAsStringSync(),
                    )
                    as Map<String, dynamic>)['rows']
                as List)
            .cast<Map<String, dynamic>>();
    final closing = [
      for (final r in rows)
        if (r['closes'] == true) r,
    ];
    final closeText = find.widgetWithText(AppButton, 'Fermer');

    /// Opens the sheet, attaches a capture, and has the server refuse it.
    ///
    /// [size]: the phone's, taken once the capture is attached — the sample
    /// picker is not this sheet's to fit, so it opens on a taller screen.
    Future<void> refuseWith(
      WidgetTester tester,
      String? code, {
      String words = 'Refusé par le serveur',
      bool justBooked = true,
      Size? size,
      double scale = 1,
    }) async {
      await open(tester, justBooked: justBooked, scale: scale);
      await attachCapture(tester);
      if (size != null) {
        tester.view.physicalSize = size;
        await tester.pump();
        expect(tester.takeException(), isNull, reason: 'the open sheet fits');
      }
      server
        ..refuse = true
        ..refuseCode = code
        ..refusedWords = words;
      await tester.ensureVisible(send);
      await tester.pump();
      await tester.tap(send);
      await settleMocks(tester, rounds: 2);
    }

    test('the table names the codes that close the sheet', () {
      expect(closing.map((r) => r['code']), [
        'appointment_passed',
        'invalid_state',
      ]);
    });

    for (final row in closing) {
      final code = row['code'] as String;
      final sentence = row['text'] as String;

      testWidgets('$code: the sheet holds its title, the sentence and '
          '« Fermer » — and nothing that pays or sends', (tester) async {
        await refuseWith(tester, code);

        expect(sheet, findsOneWidget);
        expect(find.text('Envoyer l’acompte'), findsOneWidget, reason: 'title');
        expect(close, findsOneWidget);
        expect(find.text(sentence), findsOneWidget);
        expect(closeText, findsOneWidget);
        expect(
          tester.widget<AppButton>(closeText).type,
          AppButtonType.text,
          reason: 'a way out, not a second primary action',
        );

        // Nothing that pays, nothing that sends, no way to put it off.
        expect(find.widgetWithText(AppButton, 'Payer avec Wave'), findsNothing);
        expect(find.text('Copier'), findsNothing);
        expect(find.text(_number), findsNothing);
        expect(attach, findsNothing);
        expect(find.text('Capture jointe'), findsNothing);
        expect(find.text('Retirer'), findsNothing);
        expect(send, findsNothing);
        expect(later, findsNothing);
        expect(find.text('Réessayer'), findsNothing);
        // None of the open sheet's other lines: the first would be false on
        // a booking that was cancelled meanwhile.
        expect(find.text(kDepositJustBooked), findsNothing);
        expect(
          find.text('Versé directement au salon. MyWeli ne prélève rien.'),
          findsNothing,
        );
        expect(
          find.text('Le salon confirmera après réception de l’acompte.'),
          findsNothing,
        );
        expect(find.textContaining('FCFA'), findsNothing, reason: 'no amount');
        expect(find.text('Refusé par le serveur'), findsNothing);

        // Sent once: the sheet did not try again by itself.
        expect(server.sent, hasLength(1));
      });

      testWidgets('$code: the sentence is read out as it appears, in the '
          'error style', (tester) async {
        final handle = tester.ensureSemantics();
        await refuseWith(tester, code);

        final feedback = find.ancestor(
          of: find.text(sentence),
          matching: find.byType(InlineFeedback),
        );
        expect(feedback, findsOneWidget);
        expect(tester.widget<InlineFeedback>(feedback).kind, SnackKind.error);
        expect(
          tester
              .getSemantics(feedback)
              .getSemanticsData()
              .flagsCollection
              .isLiveRegion,
          isTrue,
        );
        handle.dispose();
      });

      testWidgets('$code: the booking is read again behind it', (tester) async {
        await refuseWith(tester, code);
        expect(server.readAgain, 1);
      });

      for (final (name, shut)
          in <(String, Future<void> Function(WidgetTester))>[
            ('the « Fermer » under the sentence', (t) => t.tap(closeText)),
            ('the « Fermer » at the top', (t) => t.tap(close)),
            // The scrim: above the sheet, which sits at the bottom.
            ('a tap outside', (t) => t.tapAt(const Offset(20, 20))),
          ]) {
        testWidgets('$code, closed by $name: the page is told the sheet said '
            'why', (tester) async {
          await refuseWith(tester, code);
          await shut(tester);
          await settleMocks(tester);

          expect(sheet, findsNothing);
          expect(answers, [const DepositEnd.closed()]);
          expect(server.sent, hasLength(1));
        });
      }

      testWidgets('$code, after she closed the sheet with her capture still '
          'leaving: the page is handed the sentence to say', (tester) async {
        await open(tester, justBooked: true);
        await attachCapture(tester);
        server
          ..refuse = true
          ..refuseCode = code
          ..gate = Completer();
        await tester.tap(send);
        await tester.pump();
        await tester.tap(close);
        await settleMocks(tester);
        expect(sheet, findsNothing);
        expect(answers, isEmpty, reason: 'the capture is still out');

        server.gate!.complete();
        await settleMocks(tester, rounds: 2);
        expect(answers, [DepositEnd.refused(sentence)]);
      });
    }

    testWidgets('closed by hand with her capture still leaving, then sent: '
        'the page is told it was sent', (tester) async {
      await open(tester, justBooked: true);
      await attachCapture(tester);
      server.gate = Completer();
      await tester.tap(send);
      await tester.pump();
      await tester.tap(close);
      await settleMocks(tester);
      expect(answers, isEmpty);

      server.gate!.complete();
      await settleMocks(tester, rounds: 2);
      expect(answers, [const DepositEnd.sent()]);
    });

    testWidgets('closed by hand with her capture still leaving, then a '
        'failure another try can fix: the deposit is still to send', (
      tester,
    ) async {
      await open(tester, justBooked: true);
      await attachCapture(tester);
      server
        ..refuse = true
        ..gate = Completer();
      await tester.tap(send);
      await tester.pump();
      await tester.tap(close);
      await settleMocks(tester);

      server.gate!.complete();
      await settleMocks(tester, rounds: 2);
      expect(answers, [const DepositEnd.notSent()]);
    });

    // Every other refusal keeps the sheet as it is. `no_deposit_due` among
    // them: no screen reaches it, so it has no words of its own.
    for (final (code, words) in const <(String?, String)>[
      ('no_deposit_due', kGenericErrorMessage),
      ('storage_unavailable', 'Le stockage ne répond pas.'),
      ('upload_too_large', 'Image trop lourde.'),
      ('forbidden', 'Action non autorisée.'),
      (null, kGenericErrorMessage),
    ]) {
      testWidgets('${code ?? 'no code'}: not for good — the sheet stays, with '
          'what the service said', (tester) async {
        await refuseWith(tester, code, words: words);

        expect(find.text(words), findsOneWidget);
        expect(send, findsOneWidget);
        expect(later, findsOneWidget);
        expect(
          find.widgetWithText(AppButton, 'Payer avec Wave'),
          findsOneWidget,
        );
        expect(find.text('Capture jointe'), findsOneWidget);
        expect(closeText, findsNothing);
        for (final r in closing) {
          expect(find.text(r['text'] as String), findsNothing);
        }
      });
    }

    testWidgets('a phone whose clock says the time is far ahead still closes '
        'on the server’s word: the phone’s clock is not asked', (tester) async {
      // The booking this sheet is for has no time the sheet knows of: only the
      // server's answer can close it.
      await refuseWith(tester, 'appointment_passed', justBooked: false);
      expect(send, findsNothing);
      expect(closeText, findsOneWidget);
    });

    // Shorter than the sheet it replaces: it fits wherever that one did.
    for (final size in const [Size(360, 640), Size(375, 667)]) {
      for (final scale in const [1.0, 2.0]) {
        testWidgets('${size.width.round()} × ${size.height.round()} at '
            '${(scale * 100).round()} %: the closed sheet overflows nowhere, '
            'and both « Fermer » can be reached', (tester) async {
          await refuseWith(
            tester,
            'appointment_passed',
            size: size,
            scale: scale,
          );
          expect(tester.takeException(), isNull);

          final sentence = closing.first['text'] as String;
          expect(find.text(sentence).hitTestable(), findsOneWidget);
          for (final control in [close, closeText]) {
            await tester.ensureVisible(control);
            await tester.pump();
            final rect = tester.getRect(control);
            expect(rect.height, greaterThanOrEqualTo(48), reason: '§13.2');
            expect(rect.top, greaterThanOrEqualTo(-0.5));
            expect(rect.bottom, lessThanOrEqualTo(size.height + 0.5));
            expect(control.hitTestable(), findsOneWidget);
          }
          expect(tester.takeException(), isNull);
        });
      }
    }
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
