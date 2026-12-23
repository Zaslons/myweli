import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:myweli/core/theme/colors.dart';
import 'package:myweli/core/utils/offer_labels.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/screens/admin/admin_provider_detail_screen.dart';
import 'package:myweli/screens/admin/widgets/admin_detail_widgets.dart';
import 'package:myweli/screens/admin/widgets/admin_offer_card.dart';
import 'package:myweli/screens/admin/widgets/payment_dialog.dart';
import 'package:myweli/services/admin/admin_service.dart';
import 'package:myweli/widgets/common/app_button.dart';
import 'package:myweli/widgets/common/app_snack_bar.dart';
import 'package:myweli/widgets/common/brand_loader.dart';
import 'package:myweli/widgets/common/form_dialog.dart';
import 'package:myweli/widgets/common/inline_feedback.dart';

import '../support/admin_clients_fixtures.dart';
import '../support/admin_console.dart';
import '../support/admin_salon_validation_fixtures.dart';
import '../support/fonts.dart';
import '../support/frozen_clock.dart';

/// « Marquer payé », click by click
/// (docs/design/admin-salon-page-offer-payment.md §2.7, §2.9, §8 « Console »
/// item 5), on the salon's real page and a scripted server. What the store
/// holds after each outcome is `test/unit/admin_salon_payment_test.dart`; the
/// session ending under the dialog is `admin_session_end_test.dart`; its
/// 200 % text is `test/a11y/admin_salon_page_offer_test.dart`.
void main() {
  setUpAll(loadRealFonts);

  const page = '/admin/providers/provider_9';
  const viewPath = '/admin/salons/provider_9/validation';
  const paidPath = '/admin/providers/provider_9/subscription/paid';
  const july = '2027-07-30T00:00:00.000Z';

  late FakeAdminServer server;
  late ConsoleProviders p;

  Finder dialog() => find.byType(FormDialog);
  Finder inDialog(Finder f) => find.descendant(of: dialog(), matching: f);
  Finder payButton() => find.widgetWithText(AppButton, 'Marquer payé');
  // By type: while it loads, the button draws its loader, not its label.
  Finder submit() => inDialog(find.byType(AppButton));
  Finder cancel() => inDialog(find.widgetWithText(TextButton, 'Annuler'));
  Finder radio(int months) => find.byWidgetPredicate(
    (w) => w is RadioListTile<int> && w.value == months,
  );
  Finder note() => inDialog(find.byType(TextField));

  void serveOffer(Object? offer) => server.detail['provider_9'] = jsonResponse(
    salonPageValidationJson(offer: offer),
  );

  void salonIs(String status) =>
      server.providerDetail['provider_9'] = jsonResponse({
        ...suspendedSalonRow(),
        'status': status,
        'bookings': salonBookingsJson(),
        'recentAppointments': <Object>[],
      });

  setUp(() {
    freezeClock(DateTime.parse(kOfferNow));
    server = FakeAdminServer();
    salonIs('active');
    serveOffer(paidOfferJson());
  });

  /// The page, over the Salons list, with its dialog open.
  Future<void> open(WidgetTester t) async {
    p = await pumpConsole(t, server, location: '/admin/providers');
    unawaited(t.element(find.byType(Scaffold).first).push(page));
    await t.pumpAndSettle();
    server.requests.clear();
    await t.tap(payButton());
    await t.pumpAndSettle();
    expect(dialog(), findsOneWidget, reason: 'the scenario');
  }

  Future<void> choose(WidgetTester t, int months) async {
    await t.tap(radio(months));
    await t.pumpAndSettle();
  }

  Future<void> press(WidgetTester t) async {
    await t.ensureVisible(submit());
    await t.tap(submit());
    await t.pumpAndSettle();
  }

  /// A few frames, where a loader turns for as long as an answer is out.
  Future<void> frames(WidgetTester t) async {
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  Finder live() => find.byWidgetPredicate(
    (w) =>
        w is Semantics &&
        (w.properties.label?.startsWith('Nouvelle date') ?? false),
  );
  String heard(WidgetTester t) => t.widget<Semantics>(live()).properties.label!;

  /// The value drawn under [label].
  String row(WidgetTester t, String label) {
    final texts = t.widgetList<Text>(
      find.descendant(
        of: find
            .ancestor(
              of: inDialog(find.text(label)),
              matching: find.byType(Column),
            )
            .first,
        matching: find.byType(Text),
      ),
    );
    return texts.last.data!;
  }

  bool focused(WidgetTester t, Finder f) {
    final at = FocusManager.instance.primaryFocus?.context;
    if (at == null) return false;
    final root = t.element(f);
    var inside = identical(at, root);
    at.visitAncestorElements((e) {
      inside = inside || identical(e, root);
      return !inside;
    });
    return inside;
  }

  Color? barColor(WidgetTester t) =>
      t.widget<SnackBar>(find.byType(SnackBar)).backgroundColor;

  http.Response refusal(String code, [int status = 409]) =>
      jsonResponse({'error': code}, status);

  group('what it shows (step 2)', () {
    for (final (name, offer, sentence, paid, start) in [
      (
        'a trial',
        trialOfferJson(),
        'Essai gratuit · Pro · jusqu’au 10 févr. 2027',
        'Aucun paiement enregistré',
        '10 févr. 2027, fin de l’essai gratuit',
      ),
      (
        'paid',
        paidOfferJson(),
        'Offre Pro active · jusqu’au 30 juin 2027',
        '30 juin 2027',
        '30 juin 2027, fin de la période déjà payée',
      ),
      (
        'its grace',
        graceOfferJson(),
        'Période de grâce · Pro · jusqu’au 26 déc. 2026',
        'Aucun paiement enregistré',
        '22 déc. 2026, aujourd’hui',
      ),
      (
        'expired and unpublished',
        unpublishedOfferJson(),
        'Offre expirée · salon dépublié pour impayé',
        'Aucun paiement enregistré',
        '22 déc. 2026, aujourd’hui',
      ),
    ]) {
      testWidgets('$name: its sentence, its paid-until date, and from when '
          'the months count', (t) async {
        serveOffer(offer);
        await open(t);
        expect(inDialog(find.text(kPaymentDialogTitle)), findsOneWidget);
        expect(inDialog(find.text('Salon Suspendu')), findsOneWidget);
        expect(row(t, 'Offre actuelle'), sentence);
        expect(row(t, 'Payé jusqu’au'), paid);
        expect(row(t, 'Les mois comptent à partir du'), start);
        expect(row(t, 'Nouvelle date'), '—');
        expect(heard(t), 'Nouvelle date : aucune durée choisie.');
        expect(inDialog(find.text(kPaymentNoteRules)), findsOneWidget);
        expect(inDialog(find.text(kPaymentNoMoney)), findsOneWidget);
        expect(inDialog(find.text('0 / 500')), findsOneWidget);
      });
    }

    testWidgets('the console’s clock is later than the server’s date: today', (
      t,
    ) async {
      serveOffer(graceOfferJson());
      freezeClock(DateTime.utc(2026, 12, 24, 9));
      await open(t);
      expect(
        row(t, 'Les mois comptent à partir du'),
        '24 déc. 2026, aujourd’hui',
      );
    });

    testWidgets('a salon with no name is « Salon »', (t) async {
      server.providerDetail['provider_9'] = jsonResponse({
        ...suspendedSalonRow(),
        'name': '',
        'bookings': salonBookingsJson(),
        'recentAppointments': <Object>[],
      });
      await open(t);
      expect(inDialog(find.text('Salon')), findsOneWidget);
    });

    testWidgets('four durations, none chosen, each with its length; the first '
        'has the focus', (t) async {
      await open(t);
      for (final (label, length) in [
        ('1 mois', '30 jours'),
        ('3 mois', '90 jours'),
        ('6 mois', '180 jours'),
        ('12 mois', '360 jours'),
      ]) {
        expect(inDialog(find.text(label)), findsOneWidget);
        expect(inDialog(find.text(length)), findsOneWidget);
      }
      expect(
        t.widget<RadioGroup<int>>(find.byType(RadioGroup<int>)).groupValue,
        isNull,
      );
      expect(focused(t, radio(1)), isTrue);
    });
  });

  group('the new date (steps 2 and 3)', () {
    // The rows the server's own suite reads: the date shown before the click
    // is the date it writes.
    final rows = [
      for (final r
          in (jsonDecode(
                    File(
                      '../docs/design/fixtures/subscription-paid-until.json',
                    ).readAsStringSync(),
                  )
                  as Map)['rows']
              as List)
        if (kPaymentMonths.contains((r as Map)['months'])) r,
    ];

    test('the fixture has every duration', () {
      expect({for (final r in rows) r['months']}, kPaymentMonths.toSet());
    });

    for (final r in rows) {
      final months = r['months'] as int;
      testWidgets('$months mois from ${r['nextPaymentFrom']}', (t) async {
        serveOffer(
          offerJson(
            status: 'paid',
            paidUntil: r['nextPaymentFrom'],
            nextPaymentFrom: r['nextPaymentFrom'],
          ),
        );
        await open(t);
        await choose(t, months);
        final date = OfferLabels.date(DateTime.parse('${r['paidUntil']}'));
        expect(row(t, 'Nouvelle date'), 'Payé jusqu’au $date');
        expect(heard(t), 'Nouvelle date : payé jusqu’au $date.');
      });
    }

    testWidgets('it is a live region, and an arrow chooses the next duration', (
      t,
    ) async {
      await open(t);
      expect(t.widget<Semantics>(live()).properties.liveRegion, isTrue);
      await t.sendKeyEvent(LogicalKeyboardKey.space);
      await t.pumpAndSettle();
      expect(row(t, 'Nouvelle date'), 'Payé jusqu’au 30 juil. 2027');
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pumpAndSettle();
      expect(row(t, 'Nouvelle date'), 'Payé jusqu’au 28 sept. 2027');
    });
  });

  group('confirming (step 4)', () {
    testWidgets('no duration: nothing is sent, « Choisissez une durée. », the '
        'focus on the first; a choice takes the error away', (t) async {
      await open(t);
      await t.tap(note());
      await t.pump();
      await press(t);
      expect(server.requests, isEmpty);
      expect(inDialog(find.text('Choisissez une durée.')), findsOneWidget);
      expect(focused(t, radio(1)), isTrue);
      await choose(t, 3);
      expect(inDialog(find.text('Choisissez une durée.')), findsNothing);
    });

    testWidgets('501 characters: refused under the note, which takes the '
        'focus; 500 once trimmed are sent', (t) async {
      await open(t);
      await choose(t, 1);
      await t.enterText(note(), 'é' * 501);
      await t.pump();
      expect(inDialog(find.text('501 / 500')), findsOneWidget);
      await press(t);
      expect(server.requests, isEmpty);
      expect(
        inDialog(find.text('La note dépasse 500 caractères.')),
        findsOneWidget,
      );
      expect(focused(t, note()), isTrue);

      await t.enterText(note(), '  ${'é' * 500}  ');
      await t.pump();
      expect(inDialog(find.text('500 / 500')), findsOneWidget);
      expect(
        inDialog(find.text('La note dépasse 500 caractères.')),
        findsNothing,
      );
      await press(t);
      expect(server.paidBodies.single['reason'], 'é' * 500);
    });

    testWidgets('the note is counted as the server counts it: code '
        'points', (t) async {
      // 250 « 👍🏽 »: 500 code points, 1000 UTF-16 units — the cap exactly.
      final thumbs = List.filled(250, '👍🏽').join();
      await open(t);
      await choose(t, 1);
      await t.enterText(note(), '$thumbs👍🏽');
      await t.pump();
      await press(t);
      expect(server.requests, isEmpty);
      expect(
        inDialog(find.text('La note dépasse 500 caractères.')),
        findsOneWidget,
      );
      await t.enterText(note(), thumbs);
      await t.pump();
      await press(t);
      expect(server.paidBodies.single['reason'], thumbs);
    });

    testWidgets('Entrée in the note is not a confirmation', (t) async {
      await open(t);
      await choose(t, 1);
      await t.tap(note());
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(server.requests, isEmpty);
      expect(dialog(), findsOneWidget);
    });
  });

  group('while the payment is out (step 5)', () {
    void expectBusy(WidgetTester t) {
      expect(t.widget<AppButton>(submit()).isLoading, isTrue);
      expect(
        find.descendant(of: submit(), matching: find.byType(BrandLoader)),
        findsOneWidget,
      );
      expect(t.widget<TextButton>(cancel()).onPressed, isNull);
      expect(t.widget<TextField>(note()).enabled, isFalse);
      for (final m in kPaymentMonths) {
        expect(t.widget<RadioListTile<int>>(radio(m)).enabled, isFalse);
      }
    }

    testWidgets('the loader, « Annuler », the durations and the note '
        'disabled, no dismissal; the page’s button loads too', (t) async {
      final answer = Completer<void>();
      server.hold(paidPath, answer.future);
      await open(t);
      await choose(t, 3);
      await t.tap(submit());
      await frames(t);
      expectBusy(t);
      // Under the dialog: a busy button draws its loader in the label's
      // place, so it is found by its own text.
      final bar = t
          .widgetList<AppButton>(
            find.descendant(
              of: find.byType(AdminActionBar),
              matching: find.byType(AppButton),
            ),
          )
          .toList();
      expect(
        [for (final b in bar) b.isLoading],
        [for (final b in bar) b.text == 'Marquer payé'],
      );
      expect(bar.map((b) => b.onPressed), everyElement(isNull));
      expect(server.paidBodies.single, {
        'months': 3,
        'expectedPaidUntil': '2027-06-30T00:00:00.000Z',
      });
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.tapAt(const Offset(5, 5));
      await frames(t);
      expect(dialog(), findsOneWidget);
      answer.complete();
      await t.pumpAndSettle();
      expect(dialog(), findsNothing);
    });

    testWidgets('also while the date is read again, and the dialog says it', (
      t,
    ) async {
      final read = Completer<void>();
      server.unreachable.add(paidPath);
      await open(t);
      await choose(t, 3);
      server.hold(viewPath, read.future);
      await t.tap(submit());
      await frames(t);
      expect(
        inDialog(
          find.text(
            'Le serveur n’a pas confirmé le paiement : la date est relue.',
          ),
        ),
        findsOneWidget,
      );
      expect(
        t
            .widgetList<InlineFeedback>(inDialog(find.byType(InlineFeedback)))
            .singleWhere((f) => f.message == kPaymentUnconfirmed)
            .kind,
        SnackKind.info,
        reason: 'nothing has failed yet',
      );
      expectBusy(t);
      read.complete();
      await t.pumpAndSettle();
      expect(t.widget<AppButton>(submit()).isLoading, isFalse);
    });
  });

  group('recorded (step 6, §2.9)', () {
    setUp(() => server.paid = jsonResponse(paidOfferJson(paidUntil: july)));

    testWidgets('an online salon: the dialog closes, the bar, the card’s new '
        'date before the reads answer, the list read again, the focus back '
        'on « Marquer payé »', (t) async {
      final read = Completer<void>();
      await open(t);
      await choose(t, 1);
      server.hold(viewPath, read.future);
      await press(t);
      expect(dialog(), findsNothing);
      expect(
        find.text('Paiement enregistré : payé jusqu’au 30 juil. 2027.'),
        findsOneWidget,
      );
      expect(barColor(t), AppColors.success);
      expect(
        find.descendant(
          of: find.byType(AdminOfferCard),
          matching: find.text('30 juil. 2027'),
        ),
        findsOneWidget,
      );
      expect(server.to('/admin/providers'), hasLength(1));
      expect(focused(t, payButton()), isTrue);
      read.complete();
      await t.pumpAndSettle();
    });

    testWidgets('the answer’s dates are not drawn in the dialog on its way '
        'out', (t) async {
      await open(t);
      await choose(t, 1);
      serveOffer(paidOfferJson(paidUntil: july));
      await t.tap(submit());
      var seen = 0;
      for (var i = 0; i < 40 && dialog().evaluate().isNotEmpty; i++) {
        if (p.providerDetail.offer!.paidUntilRaw == july) {
          seen++;
          expect(row(t, 'Payé jusqu’au'), '30 juin 2027');
        }
        await t.pump(const Duration(milliseconds: 10));
      }
      expect(seen, greaterThan(1), reason: 'the scenario');
      await t.pumpAndSettle();
    });

    for (final failed in [false, true]) {
      testWidgets('back online: the card does not say the salon is offline '
          '${failed ? 'when it could not be' : 'before it is'} read '
          'again', (t) async {
        const offline = 'Le salon est encore hors ligne';
        Map<String, dynamic> view(Object offer) => {
          ...salonPageValidationJson(offer: offer),
          'validation': validationJson(state: 'approved', wentLive: true),
        };
        salonIs('draft');
        server.detail['provider_9'] = jsonResponse(
          view(unpublishedOfferJson()),
        );
        await open(t);
        await choose(t, 1);
        final read = Completer<void>();
        server.hold(page, read.future);
        server.detail['provider_9'] = jsonResponse(
          view(paidOfferJson(paidUntil: july)),
        );
        await press(t);
        expect(find.textContaining('de nouveau en ligne'), findsOneWidget);
        expect(find.textContaining(offline), findsNothing);
        salonIs('active');
        if (failed) server.unreachable.add(page);
        read.complete();
        await t.pumpAndSettle();
        expect(find.textContaining(offline), findsNothing);

        // Read, and offline since: the line is the salon's.
        salonIs('draft');
        server.unreachable.clear();
        await p.providerDetail.load(const SalonId('provider_9'));
        await t.pumpAndSettle();
        expect(find.textContaining(offline), findsOneWidget);
      });
    }

    testWidgets('unpublished for non-payment, and back online', (t) async {
      salonIs('draft');
      serveOffer(unpublishedOfferJson());
      await open(t);
      await choose(t, 1);
      await press(t);
      expect(
        find.text(
          'Paiement enregistré : payé jusqu’au 30 juil. 2027. Le salon est de '
          'nouveau en ligne.',
        ),
        findsOneWidget,
      );
      expect(barColor(t), AppColors.success);
    });

    testWidgets('a suspended salon: the bar sends to the card, and is no '
        'success', (t) async {
      salonIs('suspended');
      await open(t);
      await choose(t, 1);
      await press(t);
      expect(
        find.text(
          'Paiement enregistré : payé jusqu’au 30 juil. 2027. Le salon n’est '
          'pas en ligne : la carte « Offre » dit pourquoi.',
        ),
        findsOneWidget,
      );
      expect(barColor(t), AppColors.textPrimary);
    });
  });

  group('the date had changed (step 7)', () {
    setUp(() => server.paid = refusal('paid_until_changed'));

    testWidgets('it stays, with the new dates and why; confirming again sends '
        'the date shown; the focus is back on the button', (t) async {
      await open(t);
      await choose(t, 1);
      serveOffer(paidOfferJson(paidUntil: july));
      await press(t);
      expect(
        inDialog(
          find.text(
            'La date de paiement de ce salon a changé depuis l’ouverture de '
            'cette fenêtre. Rien n’a été enregistré. Vérifiez les dates '
            'ci-dessus avant de confirmer.',
          ),
        ),
        findsOneWidget,
      );
      expect(row(t, 'Payé jusqu’au'), '30 juil. 2027');
      expect(row(t, 'Nouvelle date'), 'Payé jusqu’au 29 août 2027');
      expect(focused(t, submit()), isTrue);
      await press(t);
      expect(server.paidBodies.last['expectedPaidUntil'], july);
    });

    testWidgets('the new date cannot be read: the old dates, and the way out', (
      t,
    ) async {
      await open(t);
      await choose(t, 1);
      server.unreachable.add(viewPath);
      await press(t);
      expect(inDialog(find.text(kPaymentDateUnread)), findsOneWidget);
      expect(row(t, 'Payé jusqu’au'), '30 juin 2027');
      await t.tap(cancel());
      await t.pumpAndSettle();
      expect(find.text(kOfferDateInDoubt), findsOneWidget);
    });

    testWidgets('the offer read again cannot be paid from here: the bar says '
        'why, and the offer’s card takes the focus', (t) async {
      await open(t);
      await choose(t, 1);
      serveOffer(unknownStatusOfferJson());
      await press(t);
      expect(dialog(), findsNothing);
      expect(
        find.descendant(
          of: find.byType(SnackBar),
          matching: find.text(
            'Offre illisible par cette version de la console.',
          ),
        ),
        findsOneWidget,
      );
      expect(barColor(t), AppColors.error);
      expect(focused(t, find.byType(AdminOfferCard)), isTrue);
    });
  });

  group('no answer (step 8)', () {
    setUp(() => server.unreachable.add(paidPath));

    testWidgets('the date read again is another: a payment was recorded', (
      t,
    ) async {
      await open(t);
      await choose(t, 1);
      serveOffer(paidOfferJson(paidUntil: july));
      await press(t);
      expect(dialog(), findsNothing);
      expect(
        find.text(
          'Un paiement a été enregistré : payé jusqu’au 30 juil. 2027.',
        ),
        findsOneWidget,
      );
      expect(barColor(t), AppColors.textPrimary);
    });

    testWidgets('the same date: the dialog is given back and says so, the '
        'focus on the button; the doubt outlives « Annuler »', (t) async {
      await open(t);
      await choose(t, 1);
      await press(t);
      expect(inDialog(find.text(kPaymentNotSeen)), findsOneWidget);
      expect(focused(t, submit()), isTrue);
      await t.tap(cancel());
      await t.pumpAndSettle();
      expect(find.text(kOfferDateReadSame), findsOneWidget);
      expect(focused(t, payButton()), isTrue);
    });

    testWidgets('nor could the date be read', (t) async {
      await open(t);
      await choose(t, 1);
      server.unreachable.add(viewPath);
      await press(t);
      expect(inDialog(find.text(kPaymentUnansweredMessage)), findsOneWidget);
      await t.tap(cancel());
      await t.pumpAndSettle();
      expect(find.text(kOfferDateInDoubt), findsOneWidget);
    });

    for (final reopened in [false, true]) {
      testWidgets('then a 409${reopened ? ', the dialog cancelled and opened '
                    'again in between' : ''}: it closes, and « Rien n’a été '
          'enregistré » is never said', (t) async {
        await open(t);
        await choose(t, 1);
        await press(t);
        if (reopened) {
          await t.tap(cancel());
          await t.pumpAndSettle();
          await t.tap(payButton());
          await t.pumpAndSettle();
          await choose(t, 1);
        }
        // The first payment had landed.
        server.unreachable.clear();
        server.paid = refusal('paid_until_changed');
        serveOffer(paidOfferJson(paidUntil: july));
        await t.tap(submit());
        for (var i = 0; i < 40; i++) {
          await t.pump(const Duration(milliseconds: 20));
          expect(find.textContaining('Rien n’a été enregistré'), findsNothing);
        }
        expect(dialog(), findsNothing);
        expect(
          find.text(
            'Un paiement a été enregistré : payé jusqu’au 30 juil. 2027.',
          ),
          findsOneWidget,
        );
      });
    }

    testWidgets('then a 409 whose new date cannot be read: a payment was '
        'recorded, and that is what is said', (t) async {
      await open(t);
      await choose(t, 1);
      await press(t);
      server.unreachable
        ..clear()
        ..add(viewPath);
      server.paid = refusal('paid_until_changed');
      await press(t);
      expect(inDialog(find.text(kPaymentDateUnreadInDoubt)), findsOneWidget);
      expect(find.textContaining('Rien n’a été enregistré'), findsNothing);
    });

    testWidgets('and an offer that can no longer be paid from here: the bar '
        'names the salon', (t) async {
      await open(t);
      await choose(t, 1);
      serveOffer(unknownStatusOfferJson());
      await press(t);
      expect(
        find.text(
          'Pas de réponse pour Salon Suspendu : le paiement a peut-être été '
          'enregistré. Vérifiez la date sur sa fiche.',
        ),
        findsOneWidget,
      );
    });
  });

  group('the other refusals (steps 9 and 10)', () {
    testWidgets('no offer after all: the bar, and the card takes the focus', (
      t,
    ) async {
      server.paid = refusal('no_offer');
      await open(t);
      await choose(t, 1);
      serveOffer(null);
      await press(t);
      expect(
        find.text('Ce salon n’a pas encore d’offre : rien à marquer payé.'),
        findsOneWidget,
      );
      expect(focused(t, find.byType(AdminOfferCard)), isTrue);
    });

    testWidgets('the salon no longer exists: the bar, « Salon introuvable », '
        'and its way out takes the focus', (t) async {
      server.paid = refusal('not_found', 404);
      await open(t);
      await choose(t, 1);
      server.providerDetail.remove('provider_9');
      server.detail.remove('provider_9');
      await press(t);
      expect(find.text('Ce salon n’existe plus.'), findsOneWidget);
      expect(find.text('Salon introuvable'), findsOneWidget);
      expect(
        focused(t, find.widgetWithText(AppButton, 'Voir les salons')),
        isTrue,
      );
    });

    for (final (code, status, sentence) in [
      ('invalid_input', 400, 'Données invalides.'),
      ('forbidden', 403, 'Action non autorisée.'),
    ]) {
      testWidgets('$code: inside the dialog, the focus back on the button', (
        t,
      ) async {
        server.paid = refusal(code, status);
        await open(t);
        await choose(t, 1);
        await press(t);
        expect(inDialog(find.text(sentence)), findsOneWidget);
        expect(focused(t, submit()), isTrue);
        expect(find.byType(SnackBar), findsNothing);
      });
    }

    testWidgets('`note_too_long`: under the note, which takes the focus', (
      t,
    ) async {
      server.paid = refusal('note_too_long', 400);
      await open(t);
      await choose(t, 1);
      await t.enterText(note(), 'Wave');
      await press(t);
      expect(
        t.widget<TextField>(note()).decoration!.errorText,
        'La note dépasse 500 caractères.',
      );
      expect(focused(t, note()), isTrue);
    });
  });

  group('« Annuler » (step 11)', () {
    testWidgets('nothing is sent, and the focus goes back', (t) async {
      await open(t);
      await choose(t, 6);
      await t.tap(cancel());
      await t.pumpAndSettle();
      expect(dialog(), findsNothing);
      expect(server.requests, isEmpty);
      expect(focused(t, payButton()), isTrue);
    });

    testWidgets('Échap is the same', (t) async {
      await open(t);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(dialog(), findsNothing);
      expect(server.requests, isEmpty);
      expect(focused(t, payButton()), isTrue);
    });
  });

  testWidgets('the store’s date moves under an open dialog: it shows the one '
      'it will send', (t) async {
    await open(t);
    await choose(t, 1);
    serveOffer(paidOfferJson(paidUntil: july));
    await p.providerDetail.retryView();
    await t.pumpAndSettle();
    expect(row(t, 'Payé jusqu’au'), '30 juil. 2027');
    await press(t);
    expect(server.paidBodies.single['expectedPaidUntil'], july);
  });

  group('another page comes over the salon’s while the payment is out', () {
    for (final (name, script, sentence, date) in [
      (
        'recorded',
        () {
          server.paid = jsonResponse(paidOfferJson(paidUntil: july));
          serveOffer(paidOfferJson(paidUntil: july));
        },
        'Paiement enregistré pour Salon Suspendu : payé jusqu’au 30 juil. '
            '2027.',
        '30 juil. 2027',
      ),
      (
        'refused',
        () => server.paid = refusal('forbidden', 403),
        'Paiement non enregistré pour Salon Suspendu.',
        '30 juin 2027',
      ),
    ]) {
      testWidgets('$name: said there, naming the salon; the dialog is not '
          'waiting underneath', (t) async {
        final answer = Completer<void>();
        server.hold(paidPath, answer.future);
        await open(t);
        await choose(t, 1);
        await t.tap(submit());
        await frames(t);
        // The browser's « Suivant ».
        unawaited(
          t
              .element(find.byType(AdminProviderDetailScreen))
              .push('/admin/audit'),
        );
        await t.pumpAndSettle();
        expect(dialog(), findsNothing, reason: 'the scenario: covered');

        script();
        answer.complete();
        await t.pumpAndSettle();
        expect(find.text(sentence), findsOneWidget);
        expect(openPages(t).last, '/admin/audit');

        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
        expect(openPages(t).last, page);
        expect(dialog(), findsNothing);
        expect(
          find.descendant(
            of: find.byType(AdminOfferCard),
            matching: find.text(date),
          ),
          findsOneWidget,
        );
        expect(server.paidBodies, hasLength(1));
      });
    }
  });

  testWidgets('the same page shows another salon by the time the payment '
      'ends: said naming the salon, and no dialog stays over the '
      'other', (t) async {
    server.providerDetail['provider_1'] = jsonResponse({
      ...suspendedSalonRow(id: 'provider_1'),
      'name': 'Autre salon',
      'bookings': salonBookingsJson(),
      'recentAppointments': <Object>[],
    });
    p = await pumpConsole(t, server, location: page);
    await t.tap(payButton());
    await t.pumpAndSettle();
    await choose(t, 1);
    final answer = Completer<void>();
    server.hold(paidPath, answer.future);
    server.paid = refusal('forbidden', 403);
    await t.tap(submit());
    await frames(t);
    t
        .element(find.byType(AdminProviderDetailScreen))
        .go('/admin/providers/provider_1');
    await frames(t);
    answer.complete();
    await t.pumpAndSettle();
    expect(find.text('Autre salon'), findsOneWidget);
    expect(dialog(), findsNothing);
    expect(
      find.text('Paiement non enregistré pour Salon Suspendu.'),
      findsOneWidget,
    );
  });

  group('the page is left while the payment is out', () {
    const unanswered =
        'Pas de réponse pour Salon Suspendu : le paiement a peut-être été '
        'enregistré. Vérifiez la date sur sa fiche.';

    testWidgets('no answer, and the date read again is another: it may have '
        'been recorded, never « non enregistré »', (t) async {
      server.unreachable.add(paidPath);
      final answer = Completer<void>();
      server.hold(paidPath, answer.future);
      await open(t);
      await choose(t, 1);
      await t.tap(submit());
      await frames(t);
      serveOffer(paidOfferJson(paidUntil: july));
      t.element(find.byType(AdminProviderDetailScreen)).go('/admin/audit');
      await t.pumpAndSettle();
      answer.complete();
      await t.pumpAndSettle();
      expect(p.providerDetail.offer!.paidUntilRaw, july, reason: 'found');
      expect(find.text(unanswered), findsOneWidget);
    });

    testWidgets('refused for its date, with an earlier payment in doubt and '
        'another salon opened: the same', (t) async {
      server.providerDetail['provider_1'] = jsonResponse({
        ...suspendedSalonRow(id: 'provider_1'),
        'bookings': salonBookingsJson(),
        'recentAppointments': <Object>[],
      });
      server.unreachable.add(paidPath);
      await open(t);
      await choose(t, 1);
      await press(t);
      expect(inDialog(find.text(kPaymentNotSeen)), findsOneWidget);
      server.unreachable.clear();
      server.paid = refusal('paid_until_changed');
      final answer = Completer<void>();
      server.hold(paidPath, answer.future);
      await t.tap(submit());
      await frames(t);
      t
          .element(find.byType(AdminProviderDetailScreen))
          .go('/admin/providers/provider_1');
      await t.pumpAndSettle();
      answer.complete();
      await t.pumpAndSettle();
      expect(find.text(unanswered), findsOneWidget);
    });

    for (final (name, script, sentence, color) in [
      (
        'recorded',
        () => server.paid = jsonResponse(paidOfferJson(paidUntil: july)),
        'Paiement enregistré pour Salon Suspendu : payé jusqu’au 30 juil. '
            '2027.',
        AppColors.success,
      ),
      (
        'refused',
        () => server.paid = refusal('paid_until_changed'),
        'Paiement non enregistré pour Salon Suspendu.',
        AppColors.error,
      ),
      (
        'no answer',
        () => server.unreachable.add(paidPath),
        'Pas de réponse pour Salon Suspendu : le paiement a peut-être été '
            'enregistré. Vérifiez la date sur sa fiche.',
        AppColors.error,
      ),
    ]) {
      testWidgets('$name: said on the page in front, naming the salon', (
        t,
      ) async {
        script();
        final answer = Completer<void>();
        server.hold(paidPath, answer.future);
        await open(t);
        await choose(t, 1);
        await t.tap(submit());
        await frames(t);
        // The browser's back button: the address goes back to the list.
        t.element(find.byType(AdminProviderDetailScreen)).go('/admin/audit');
        await t.pumpAndSettle();
        expect(dialog(), findsNothing, reason: 'the scenario');
        expect(find.byType(AdminProviderDetailScreen), findsNothing);
        expect(find.byType(SnackBar), findsNothing);

        answer.complete();
        await t.pumpAndSettle();
        expect(find.text(sentence), findsOneWidget);
        expect(barColor(t), color);
        expect(find.byType(SnackBar), findsOneWidget);
      });
    }
  });
}
