import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:myweli/core/theme/app_theme.dart';
import 'package:myweli/core/utils/offer_labels.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/core/utils/text_fit.dart';
import 'package:myweli/models/admin_salon_offer.dart';
import 'package:myweli/models/salon_validation.dart';
import 'package:myweli/screens/admin/widgets/admin_bookings_card.dart';
import 'package:myweli/screens/admin/widgets/admin_detail_widgets.dart';
import 'package:myweli/screens/admin/widgets/admin_offer_card.dart';
import 'package:myweli/screens/admin/widgets/admin_read_card.dart';
import 'package:myweli/screens/admin/widgets/admin_request_card.dart';
import 'package:myweli/screens/admin/widgets/payment_dialog.dart';
import 'package:myweli/screens/admin/widgets/status_chip.dart';
import 'package:myweli/widgets/common/app_button.dart';
import 'package:myweli/widgets/common/form_dialog.dart';

import '../support/admin_clients_fixtures.dart';
import '../support/admin_console.dart';
import '../support/admin_salon_validation_fixtures.dart';
import '../support/fonts.dart';
import '../support/frozen_clock.dart';
import '../support/pump_app.dart';
import '../support/surface.dart';
import '_a11y.dart';

/// The salon's page and « Marquer payé » for everyone who reads them large,
/// by keyboard or by ear (docs/design/admin-salon-page-offer-payment.md §2.2,
/// §8 « Console » items 6 and 7; SYSTEM.md §13): 200 % text at both console
/// widths, 48 px targets, the headings, the live line, the disabled button's
/// reason, and the left column, which stacks before it breaks a label.
void main() {
  setUpAll(loadRealFonts);
  setUp(() => freezeClock(DateTime.parse(kOfferNow)));

  const page = '/admin/providers/provider_9';
  const paidPath = '$page/subscription/paid';
  const never = 'Aucune demande de mise en ligne';
  const link = 'Voir la page publique';

  Map<String, dynamic> neverAsked({Object? offer = kUsualOffer}) => {
    ...salonPageValidationJson(offer: offer),
    'validation': null,
    'events': <Object>[],
  };

  FakeAdminServer serve({
    Map<String, dynamic>? view,
    String status = 'active',
    String? slug = 'salon-awa-2',
    http.Response? viewResponse,
  }) => FakeAdminServer()
    ..detail['provider_9'] = viewResponse ?? jsonResponse(view ?? neverAsked())
    ..providerDetail['provider_9'] = jsonResponse({
      ...suspendedSalonRow(),
      'status': status,
      'slug': slug,
      'bookings': salonBookingsJson(),
      'recentAppointments': <Object>[],
    });

  Finder dialog() => find.byType(FormDialog);
  Finder inDialog(Finder f) => find.descendant(of: dialog(), matching: f);

  Future<void> openDialog(WidgetTester t) async {
    await t.tap(find.widgetWithText(AppButton, 'Marquer payé'));
    await t.pumpAndSettle();
    expect(dialog(), findsOneWidget, reason: 'the scenario');
  }

  /// Two columns: the bookings start to the right of the cards.
  bool twoColumns(WidgetTester t) =>
      t.getTopLeft(find.byType(AdminBookingsCard)).dx >=
      t.getTopRight(find.byType(AdminProfileCard)).dx;

  void expectWhole(WidgetTester t, String at) {
    expect(t.takeException(), isNull, reason: at);
    expectNoUndeclaredTruncation(t, context: at);
    expectNoVerticalClip(t, context: at);
  }

  for (final size in [kConsoleNarrow, kConsoleWide]) {
    for (final scale in [1.0, 2.0]) {
      final at = '${size.width.toInt()}dp × $scale×';

      for (final (name, server, words) in [
        (
          'an online salon that never asked',
          serve,
          [
            link,
            never,
            'Ouvrir la demande',
            'Essai gratuit · Pro · jusqu’au 10 févr. 2027',
            'Aucun paiement enregistré',
            'Fin de la période de grâce',
          ],
        ),
        (
          'a suspended salon whose offer is paid',
          () => serve(
            status: 'suspended',
            view: salonPageValidationJson(offer: paidUnpublishedOfferJson()),
          ),
          [
            'Aucune : le salon n’est pas en ligne.',
            'En attente de validation',
            'Offre Pro active · jusqu’au 30 juin 2027 · salon dépublié pour '
                'impayé',
            kOfferPaidSuspended,
          ],
        ),
        (
          'no offer: the reason above the buttons',
          () => serve(view: neverAsked(offer: null)),
          [
            'Aucune offre : l’essai démarrera à la validation',
            'Ce salon n’a pas encore d’offre : son essai démarrera quand '
                'MyWeli validera sa mise en ligne.',
          ],
        ),
        (
          'the read failed',
          () => serve(
            viewResponse: jsonResponse({'error': 'internal_error'}, 500),
          ),
          [
            kOfferNotLoaded,
            kRequestNotLoaded,
            'Offre non chargée : aucun paiement ne peut être enregistré.',
          ],
        ),
      ]) {
        testWidgets('the page, $name — nothing cut, no word broken, every '
            'target 48 dp and named — at $at', (t) async {
          final handle = t.ensureSemantics();
          await pumpConsole(
            t,
            server(),
            location: page,
            size: size,
            scale: scale,
          );
          expectWhole(t, '$name at $at');
          for (final w in [
            ...words,
            'Marquer payé',
            'Mettre en avant',
            kOfferCardTitle,
            kRequestCardTitle,
          ]) {
            expectNoMidWordBreak(t, w, at);
          }
          // A control's label and a pill's: on one line, wherever they are.
          for (final label in [link, never, 'Ouvrir la demande']) {
            if (find.text(label).evaluate().isEmpty) continue;
            expect(linesOf(t, find.text(label)), hasLength(1), reason: label);
          }
          for (var i = 0; i < find.text('Réessayer').evaluate().length; i++) {
            expect(linesOf(t, find.text('Réessayer').at(i)), hasLength(1));
          }
          await expectLater(t, meetsGuideline(androidTapTargetGuideline));
          await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
          handle.dispose();
        });
      }

      testWidgets('the dialog — nothing cut, no word broken, its buttons in '
          'the window, a failure in view when it appears — at $at', (t) async {
        final handle = t.ensureSemantics();
        final server = serve();
        // A laptop's height: the content scrolls.
        final window = Size(size.width, 700);
        await pumpConsole(
          t,
          server,
          location: page,
          size: window,
          scale: scale,
        );
        await openDialog(t);
        expectWhole(t, 'the dialog at $at');
        for (final w in [
          kPaymentDialogTitle,
          kPaymentMonthsHeading,
          '12 mois',
          '360 jours',
          kPaymentStart,
          '10 févr. 2027, fin de l’essai gratuit',
          kPaymentNoteRules,
          kPaymentNoMoney,
        ]) {
          expectNoMidWordBreak(t, w, at, within: dialog());
        }
        await expectLater(t, meetsGuideline(androidTapTargetGuideline));
        await expectLater(t, meetsGuideline(labeledTapTargetGuideline));

        final submit = inDialog(find.byType(AppButton));
        final cancel = inDialog(find.text('Annuler'));
        final screen = Offset.zero & window;
        for (final b in [submit, cancel]) {
          expect(screen.contains(t.getCenter(b)), isTrue);
        }

        // No duration, from the bottom of the content: its error in view.
        await t.ensureVisible(inDialog(find.text(kPaymentNoMoney)));
        await t.tap(submit);
        await t.pumpAndSettle();
        final content = t.getRect(
          inDialog(find.byType(SingleChildScrollView)).first,
        );
        bool inView(Finder f) =>
            t.getRect(f).top >= content.top - 0.5 &&
            t.getRect(f).bottom <= content.bottom + 0.5;
        expect(inView(inDialog(find.text(kPaymentMonthsRequired))), isTrue);

        // A failure that is no field's, from the top of it.
        await t.ensureVisible(find.text('1 mois'));
        await t.tap(find.text('1 mois'));
        await t.pumpAndSettle();
        server.unreachable.add(paidPath);
        await t.tap(submit);
        await t.pumpAndSettle();
        final failure = inDialog(find.text(kPaymentNotSeen));
        expect(inView(failure), isTrue, reason: '${t.getRect(failure)}');
        expectNoMidWordBreak(t, kPaymentNotSeen, at, within: dialog());
        expectWhole(t, 'the dialog after a failure at $at');
        handle.dispose();
      });
    }
  }

  testWidgets('« $kPaymentDialogTitle » is whole at 200 % on 360 dp', (
    t,
  ) async {
    // As `dialog_titles_test.dart` sweeps the other dialogs' titles.
    pinSurface(t, size: const Size(360, 780), scale: 2);
    await t.pumpWidget(
      wrapApp(
        theme: AppTheme.consoleTheme(fontFamily: kRealFont),
        home: Scaffold(
          body: FormDialog(
            title: kPaymentDialogTitle,
            submitLabel: kPaymentSubmit,
            onSubmit: () async => false,
            child: const SizedBox.shrink(),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expectNoMidWordBreak(t, kPaymentDialogTitle, 'the dialog at 200 %, 360 dp');
    expect(t.takeException(), isNull);
  });

  group('tap targets ≥ 48 × 48, as in a desktop browser (§13.2)', () {
    for (final platform in [TargetPlatform.macOS, TargetPlatform.windows]) {
      testWidgets('the page, then its dialog — on ${platform.name}', (t) async {
        final handle = t.ensureSemantics();
        debugDefaultTargetPlatformOverride = platform;
        try {
          await pumpConsole(t, serve(), location: page, size: kConsoleWide);
          await expectLater(t, meetsGuideline(androidTapTargetGuideline));
          await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
          await openDialog(t);
          await expectLater(t, meetsGuideline(androidTapTargetGuideline));
          await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
        handle.dispose();
      });
    }
  });

  group('what a screen reader is given (§13.4)', () {
    /// Every node's data, in the whole tree.
    List<SemanticsData> nodes(WidgetTester t) {
      final found = <SemanticsData>[];
      bool visit(SemanticsNode n) {
        found.add(n.getSemanticsData());
        n.visitChildren(visit);
        return true;
      }

      visit(
        t.binding.renderViews.single.owner!.semanticsOwner!.rootSemanticsNode!,
      );
      return found;
    }

    testWidgets('the two cards’ titles are level-2 headings', (t) async {
      final handle = t.ensureSemantics();
      await pumpConsole(t, serve(), location: page);
      for (final title in [kOfferCardTitle, kRequestCardTitle]) {
        final n = nodes(t).where((d) => d.label == title).single;
        expect(n.headingLevel, 2, reason: title);
      }
      handle.dispose();
    });

    testWidgets('the disabled button’s reason is in the tree, and the button '
        'is said disabled', (t) async {
      final handle = t.ensureSemantics();
      await pumpConsole(
        t,
        serve(view: neverAsked(offer: null)),
        location: page,
      );
      final reason = OfferLabels.paymentBlocked(AdminPaymentBlock.noOffer)!;
      expect([for (final d in nodes(t)) d.label], contains(contains(reason)));
      expect(
        t.getSemantics(find.widgetWithText(OutlinedButton, 'Marquer payé')),
        isSemantics(
          label: 'Marquer payé',
          isButton: true,
          hasEnabledState: true,
          isEnabled: false,
        ),
      );
      handle.dispose();
    });

    testWidgets('the dialog’s group is under a level-2 heading; the new date '
        'is a live region, said whole', (t) async {
      final handle = t.ensureSemantics();
      await pumpConsole(t, serve(), location: page);
      await openDialog(t);
      expect(
        nodes(
          t,
        ).where((d) => d.label == kPaymentMonthsHeading).single.headingLevel,
        2,
      );
      SemanticsData line() =>
          nodes(t).where((d) => d.label.startsWith('Nouvelle date')).single;
      expect(line().label, 'Nouvelle date : aucune durée choisie.');
      expect(line().flagsCollection.isLiveRegion, isTrue);
      await t.tap(find.text('3 mois'));
      await t.pumpAndSettle();
      expect(line().label, 'Nouvelle date : payé jusqu’au 11 mai 2027.');
      handle.dispose();
    });

    testWidgets('a busy button keeps its name, beside « Chargement… »', (
      t,
    ) async {
      final handle = t.ensureSemantics();
      final server = serve();
      final answer = Completer<void>();
      server.hold(paidPath, answer.future);
      await pumpConsole(t, server, location: page);
      await openDialog(t);
      await t.tap(find.text('3 mois'));
      await t.pump();
      await t.tap(inDialog(find.byType(AppButton)));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
      final names = nodes(t).map((d) => d.label).toList();
      expect(names, contains(startsWith(kPaymentSubmit)));
      expect(names, contains(contains('Chargement…')));
      answer.complete();
      await t.pumpAndSettle();
      handle.dispose();
    });
  });

  group('two columns, or one: a label is never broken (§2.2)', () {
    /// The page at every 20 dp from 1600 down to the console's floor
    /// (SYSTEM.md §10).
    Future<void> sweep(
      WidgetTester t,
      FakeAdminServer server, {
      required double scale,
      required void Function(bool two) check,
      Future<void> Function(ConsoleProviders p)? then,
    }) async {
      final p = await pumpConsole(
        t,
        server,
        location: page,
        size: const Size(1600, 1600),
        scale: scale,
      );
      await then?.call(p);
      await t.pumpAndSettle();
      final shapes = <bool>{};
      for (var width = 1600.0; width >= 840; width -= 20) {
        t.view.physicalSize = Size(width, 1600);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull, reason: 'at $width');
        final two = twoColumns(t);
        shapes.add(two);
        check(two);
      }
      expect(shapes, {true, false}, reason: 'the switch is in the sweep');
    }

    testWidgets('an online salon that never asked, at 2×: the link, the '
        'longest pill and « Ouvrir la demande » on one line at every width '
        'from 1600 to 840', (t) async {
      await sweep(
        t,
        serve(),
        scale: 2,
        check: (two) {
          for (final label in [link, never, 'Ouvrir la demande']) {
            final lines = linesOf(t, find.text(label));
            expect(
              lines,
              hasLength(1),
              reason: '« $label » at ${t.view.physicalSize.width}: $lines',
            );
          }
        },
      );
    });

    testWidgets('the public page’s link alone, at 2×, a server without the '
        'other cards', (t) async {
      await sweep(
        t,
        serve(viewResponse: routeNotFound()),
        scale: 2,
        check: (two) =>
            expect(linesOf(t, find.text(link)), hasLength(1), reason: '$two'),
      );
    });

    // Not in the measure: « Ouvrir la demande », beside it, is wider.
    testWidgets('a date in doubt, at 2×: its « Réessayer » too', (t) async {
      final server = serve(
        view: salonPageValidationJson(offer: paidOfferJson()),
      );
      await sweep(
        t,
        server,
        scale: 2,
        then: (p) async {
          server.unreachable.add(paidPath);
          await p.providerDetail.markPaid(
            const SalonId('provider_9'),
            months: 1,
          );
        },
        check: (two) {
          expect(find.text(kOfferDateReadSame), findsOneWidget);
          expect(linesOf(t, find.text('Réessayer')), hasLength(1));
          expect(
            t.getSize(find.text('Réessayer')).width,
            lessThan(t.getSize(find.text('Ouvrir la demande')).width),
            reason: 'why the page does not measure it',
          );
        },
      );
    });

    for (final scale in [1.0, 1.3, 2.0]) {
      testWidgets('the measure is what the card draws, at $scale×', (t) async {
        late BuildContext context;
        double? width;
        Future<void> pump(double cardWidth) => t.pumpWidget(
          wrapApp(
            theme: AppTheme.consoleTheme(fontFamily: kRealFont),
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: cardWidth,
                  child: Builder(
                    builder: (c) {
                      context = c;
                      return AdminRequestCard(
                        read: .loaded,
                        validation: null,
                        onOpen: () {},
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        );
        pinSurface(t, size: const Size(1200, 900), scale: scale);
        await pump(1000);
        bool holds(double w, [SalonValidation? v]) =>
            AdminRequestCard.holds(context, TextFit.of(context), w, v);
        for (var w = 100.0; w < 1000 && width == null; w += 1) {
          if (holds(w)) width = w;
        }
        // The widest thing the card draws, and its box: no more, no less
        // than a dp.
        final pill = t.getSize(find.byType(StatusChip)).width;
        final open = t.getSize(find.byType(AppButton)).width;
        final widest = pill > open ? pill : open;
        expect(width, closeTo(widest + AdminDetailCard.inset, 1.6));
        await pump(width!);
        expect(linesOf(t, find.text(never)), hasLength(1));
        expect(linesOf(t, find.text(kOpenRequest)), hasLength(1));
        await pump(width - 6);
        expect(
          linesOf(t, find.text(never)).length +
              linesOf(t, find.text(kOpenRequest)).length,
          greaterThan(2),
          reason: 'narrower, a label breaks: the measure is not generous',
        );
        expect(
          AdminReadCard.holdsButton(
            context,
            TextFit.of(context),
            width,
            kOpenRequest,
          ),
          isTrue,
        );
      });
    }
  });

  testWidgets('a date breaks between its words only, in the narrowest '
      'column', (t) async {
    await pumpConsole(
      t,
      serve(view: salonPageValidationJson(offer: paidOfferJson())),
      location: page,
      size: const Size(620, 2400),
      scale: 2,
    );
    for (final date in ['10 févr. 2027', '30 juin 2027', '7 juil. 2027']) {
      expectNoMidWordBreak(t, date, '620dp × 2×');
    }
  });
}
