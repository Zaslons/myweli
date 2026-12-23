import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myweli/core/theme/app_theme.dart';
import 'package:myweli/core/utils/formatters.dart';
import 'package:myweli/core/utils/text_fit.dart';
import 'package:myweli/providers/admin/admin_provider_detail_provider.dart';
import 'package:myweli/screens/admin/widgets/admin_bookings_card.dart';
import 'package:myweli/screens/admin/widgets/admin_detail_widgets.dart';
import 'package:myweli/screens/admin/widgets/admin_owner_card.dart';
import 'package:myweli/screens/admin/widgets/admin_owner_contact.dart';
import 'package:myweli/widgets/common/app_skeleton.dart';

import '../support/admin_clients_fixtures.dart';
import '../support/admin_console.dart';
import '../support/admin_salons_fixtures.dart';
import '../support/drawn_email.dart';
import '../support/fonts.dart';
import '../support/pump_app.dart';
import '../support/surface.dart';

/// The salon's page (B20.1 — docs/design/admin-salons-list-owner.md §2.9,
/// §8 « Console » item 8): the « Propriétaire » card under the salon's card,
/// in each of its states; the marks and what they mean; both phones written
/// as the list writes them; « Réessayer », which reads the owner alone; no
/// card against a server without the route; and the two columns, which
/// stack when the left one cannot hold the address at its seams or a phone
/// on one line — measured, on both sides of the width where it changes.
///
/// On the console's real screen and a scripted server. The store's two
/// reads are `test/unit/admin_detail_providers_test.dart`; the address, the
/// phone and their copy buttons, piece by piece, are
/// `admin_owner_contact_test.dart`; what is left once the session ended is
/// `admin_session_end_test.dart`.
void main() {
  setUpAll(loadRealFonts);

  const page = '/admin/providers/provider_9';
  const salonRoute = '/admin/providers/provider_9';
  const ownerRoute = '/admin/salons/provider_9/validation';
  const usual = 'awa@example.com';
  const phoneShown = '+225 07 07 07 07 07';
  const otherPhone = '+2250505050505';
  const otherPhoneShown = '+225 05 05 05 05 05';

  Finder card() => find.byType(AdminOwnerCard);
  Finder inCard(Finder f) => find.descendant(of: card(), matching: f);
  Finder salonCard() => find.byType(AdminProfileCard);
  Finder inSalonCard(Finder f) => find.descendant(of: salonCard(), matching: f);
  Finder bookings() => find.byType(AdminBookingsCard);

  /// A server whose salon page has [owner] (a map of the fields that
  /// differ from the usual owner), or no owner.
  FakeAdminServer withOwner({
    Map<String, dynamic>? owner,
    bool noOwner = false,
    String? salonPhone = '+2250707070707',
  }) {
    final server = FakeAdminServer();
    server.detail['provider_9'] = jsonResponse(
      salonPageValidationJson(owner: owner, noOwner: noOwner),
    );
    server.providerDetail['provider_9'] = jsonResponse({
      ...suspendedSalonRow(),
      'phoneNumber': salonPhone,
      'bookings': salonBookingsJson(),
      'recentAppointments': <Object>[],
    });
    return server;
  }

  /// The value drawn under [label] in the salon's card.
  String salonRowValue(WidgetTester t, String label) {
    final row = find.ancestor(
      of: inSalonCard(find.text(label)),
      matching: find.byType(Column),
    );
    final texts = t.widgetList<Text>(
      find.descendant(of: row.first, matching: find.byType(Text)),
    );
    return texts.last.data!;
  }

  /// Two columns: the bookings start to the right of the cards.
  bool twoColumns(WidgetTester t) =>
      t.getTopLeft(bookings()).dx >= t.getTopRight(salonCard()).dx;

  /// « Réessayer », the button of the card's failed line.
  Finder retry() => inCard(find.widgetWithText(TextButton, 'Réessayer'));

  /// A server whose owner read answers 500, on [server] or a usual one.
  FakeAdminServer ownerFails([FakeAdminServer? server]) =>
      (server ?? FakeAdminServer())
        ..detail['provider_9'] = jsonResponse({'error': 'internal'}, 500);

  /// Whether the keyboard focus is on [within] or on something under it.
  bool focusIn(WidgetTester t, Finder within) {
    final at = FocusManager.instance.primaryFocus?.context;
    if (at == null || within.evaluate().isEmpty) return false;
    final root = t.element(within);
    var inside = identical(at, root);
    at.visitAncestorElements((e) {
      inside = inside || identical(e, root);
      return !inside;
    });
    return inside;
  }

  /// What holds the keyboard focus, for a failure's sentence.
  String focusNow() {
    final node = FocusManager.instance.primaryFocus;
    final texts = <String>[];
    void visit(Element e) {
      final w = e.widget;
      if (w is Text && w.data != null) texts.add(w.data!);
      e.visitChildren(visit);
    }

    (node?.context as Element?)?.visitChildren(visit);
    return '${node?.runtimeType}(${node?.debugLabel}) over $texts';
  }

  /// Tab, [atMost] times, until the focus is on [control].
  Future<void> tabTo(WidgetTester t, Finder control, {int atMost = 40}) async {
    for (var tabs = 0; !focusIn(t, control); tabs++) {
      if (tabs == atMost) {
        fail('$atMost Tab from there do not reach $control: ${focusNow()}');
      }
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pump();
    }
  }

  /// The lines the paragraph found by [text] is drawn on.
  List<String> linesOf(WidgetTester t, Finder text) {
    final p = t.renderObject<RenderParagraph>(
      find.descendant(
        of: text,
        matching: find.byType(RichText),
        matchRoot: true,
      ),
    );
    final drawn = p.text.toPlainText();
    final lines = <int, String>{};
    for (var i = 0; i < drawn.length; i++) {
      final boxes = p.getBoxesForSelection(
        TextSelection(baseOffset: i, extentOffset: i + 1),
      );
      if (boxes.isEmpty) continue;
      final top = boxes.first.top.round();
      lines[top] = (lines[top] ?? '') + drawn[i];
    }
    return [for (final l in lines.values) l.trim()];
  }

  // ---------------------------------------------------------------- states

  group('the « Propriétaire » card, each state of §2.9', () {
    testWidgets('an owner: « Propriétaire », « E-mail » with the address and '
        'its copy button, « Téléphone » with the number and its own', (
      t,
    ) async {
      await pumpConsole(t, FakeAdminServer(), location: page);

      expect(card(), findsOneWidget);
      expect(inCard(find.text('Propriétaire')), findsOneWidget);
      expect(inCard(find.text('E-mail')), findsOneWidget);
      expect(inCard(drawnEmail(usual)), findsOneWidget);
      expect(inCard(find.byTooltip(kCopyEmail)), findsOneWidget);
      expect(inCard(find.text('Téléphone')), findsOneWidget);
      expect(inCard(find.text(phoneShown)), findsOneWidget);
      expect(inCard(find.byTooltip(kCopyPhone)), findsOneWidget);
      // No mark, and no sentence of one.
      expect(inCard(find.byType(AdminOwnerMark)), findsNothing);
      expect(find.text(kOwnerRelayMeaning), findsNothing);
      expect(find.text(kOwnerReviewMeaning), findsNothing);
      // The validation view's other fields are nowhere on the page: the one
      // such name is a client's, in the bookings.
      expect(
        find.text('Awa Koné').evaluate().length,
        find
            .descendant(
              of: find.byType(AdminBookingsCard),
              matching: find.text('Awa Koné'),
            )
            .evaluate()
            .length,
      );
    });

    testWidgets('the title is a heading', (t) async {
      final handle = t.ensureSemantics();
      await pumpConsole(t, FakeAdminServer(), location: page);
      expect(
        t.getSemantics(inCard(find.text('Propriétaire'))),
        isSemantics(isHeader: true, label: 'Propriétaire'),
      );
      handle.dispose();
    });

    testWidgets('it is under the salon’s card, as wide, and the bookings do '
        'not wait for it', (t) async {
      final server = FakeAdminServer();
      final answer = Completer<void>();
      server.hold(ownerRoute, answer.future);
      final p = await pumpConsole(t, server, location: page, settle: false);
      await t.pump();
      await t.pump();

      // The salon and its bookings are drawn while the owner is still out.
      expect(p.providerDetail.viewRead, AdminSalonViewRead.loading);
      expect(inSalonCard(find.text('Salon Suspendu')), findsOneWidget);
      expect(bookings(), findsOneWidget);
      expect(card(), findsOneWidget);
      expect(inCard(find.text('Propriétaire')), findsOneWidget);
      expect(inCard(find.byType(AppSkeleton)), findsOneWidget);
      expect(inCard(find.byType(SkeletonBar)), findsNWidgets(2));
      expect(inCard(find.text('E-mail')), findsNothing);
      expect(inCard(find.text(kOwnerNone)), findsNothing);

      final salon = t.getRect(salonCard());
      final owner = t.getRect(card());
      expect(owner.top, greaterThan(salon.bottom));
      expect(owner.left, salon.left);
      expect(owner.width, salon.width);

      answer.complete();
      await t.pumpAndSettle();
      expect(inCard(find.byType(AppSkeleton)), findsNothing);
      expect(inCard(drawnEmail(usual)), findsOneWidget);
    });

    testWidgets('no address: « Pas d’e-mail », no button for it; the phone '
        'and its button stay', (t) async {
      await pumpConsole(
        t,
        withOwner(owner: {'email': null, 'contact': '+2250707070707'}),
        location: page,
      );

      expect(inCard(find.text('Pas d’e-mail')), findsOneWidget);
      expect(inCard(find.byTooltip(kCopyEmail)), findsNothing);
      expect(inCard(find.text(phoneShown)), findsOneWidget);
      expect(inCard(find.byTooltip(kCopyPhone)), findsOneWidget);
    });

    testWidgets('no phone: « — », and no button for it', (t) async {
      await pumpConsole(t, withOwner(owner: {'phone': null}), location: page);

      expect(inCard(drawnEmail(usual)), findsOneWidget);
      expect(inCard(find.text('—')), findsOneWidget);
      expect(inCard(find.byTooltip(kCopyPhone)), findsNothing);
    });

    testWidgets('an Apple relay address: as stored, « Relais Apple », and '
        'what it means, in one sentence', (t) async {
      await pumpConsole(
        t,
        withOwner(owner: {'email': kRelayAddress}),
        location: page,
      );

      expect(inCard(drawnEmail(kRelayAddress)), findsOneWidget);
      expect(
        inCard(find.widgetWithText(AdminOwnerMark, 'Relais Apple')),
        findsOneWidget,
      );
      expect(
        inCard(
          find.text(
            'Adresse masquée par Apple. Un message n’arrive que s’il part '
            'd’une adresse MyWeli.',
          ),
        ),
        findsOneWidget,
      );
      expect(find.text(kOwnerReviewMeaning), findsNothing);
      // The mark and its sentence are under the address.
      expect(
        t.getTopLeft(inCard(find.byType(AdminOwnerMark))).dy,
        greaterThan(t.getBottomLeft(inCard(drawnEmail(kRelayAddress))).dy - 1),
      );
      expect(
        t.getTopLeft(inCard(find.text(kOwnerRelayMeaning))).dy,
        greaterThan(t.getBottomLeft(inCard(find.byType(AdminOwnerMark))).dy),
      );
    });

    testWidgets('the store-review account: « Compte de revue », and what it '
        'means', (t) async {
      await pumpConsole(
        t,
        withOwner(owner: {'reviewAccount': true}),
        location: page,
      );

      expect(
        inCard(find.widgetWithText(AdminOwnerMark, 'Compte de revue')),
        findsOneWidget,
      );
      expect(
        inCard(
          find.text(
            'Compte de démonstration des stores. Cette adresse ne reçoit '
            'aucun e-mail.',
          ),
        ),
        findsOneWidget,
      );
      expect(find.text(kOwnerRelayMeaning), findsNothing);
      // Still copied: the address is the account's.
      expect(inCard(find.byTooltip(kCopyEmail)), findsOneWidget);
    });

    testWidgets('no active owner: « sans propriétaire », no row, no button', (
      t,
    ) async {
      final p = await pumpConsole(t, withOwner(noOwner: true), location: page);

      expect(
        p.providerDetail.viewRead,
        AdminSalonViewRead.loaded,
        reason: 'read',
      );
      expect(inCard(find.text('Propriétaire')), findsOneWidget);
      expect(inCard(find.text('sans propriétaire')), findsOneWidget);
      expect(inCard(find.text('E-mail')), findsNothing);
      expect(inCard(find.text('Téléphone')), findsNothing);
      expect(inCard(find.byType(IconButton)), findsNothing);
    });

    testWidgets('the read failed: « Propriétaire non chargé. » and '
        '« Réessayer », which reads the owner ALONE; the rest of the page '
        'stays', (t) async {
      final server = FakeAdminServer();
      server.detail['provider_9'] = jsonResponse({'error': 'internal'}, 500);
      final p = await pumpConsole(t, server, location: page);

      expect(p.providerDetail.viewRead, AdminSalonViewRead.failed);
      expect(inCard(find.text('Propriétaire')), findsOneWidget);
      expect(inCard(find.text('Propriétaire non chargé.')), findsOneWidget);
      expect(inCard(find.text('Réessayer')), findsOneWidget);
      expect(inCard(find.text('E-mail')), findsNothing);
      // Never the service's own sentence.
      expect(find.text(p.providerDetail.viewError!), findsNothing);
      // The salon and its bookings are untouched.
      expect(inSalonCard(find.text('Salon Suspendu')), findsOneWidget);
      expect(bookings(), findsOneWidget);
      expect(find.text('Lever la suspension'), findsOneWidget);

      server.detail['provider_9'] = jsonResponse(salonPageValidationJson());
      final salonReads = server.to(salonRoute).length;
      final ownerReads = server.to(ownerRoute).length;
      await t.tap(inCard(find.text('Réessayer')));
      await t.pumpAndSettle();

      expect(server.to(ownerRoute), hasLength(ownerReads + 1));
      expect(server.to(salonRoute), hasLength(salonReads));
      expect(find.text('Propriétaire non chargé.'), findsNothing);
      expect(inCard(drawnEmail(usual)), findsOneWidget);
    });

    testWidgets('no connection for the owner’s read: the same line', (t) async {
      final server = FakeAdminServer()..unreachable.add(ownerRoute);
      await pumpConsole(t, server, location: page);

      expect(inCard(find.text('Propriétaire non chargé.')), findsOneWidget);
      expect(inCard(find.text('Réessayer')), findsOneWidget);
      expect(inSalonCard(find.text('Salon Suspendu')), findsOneWidget);
    });

    testWidgets('« Réessayer » from the keyboard: the button leaves under '
        'its own press, and the focus stays in the card — while the read is '
        'out, when it fails again, and when the owner comes', (t) async {
      final server = ownerFails();
      await pumpConsole(t, server, location: page);
      await tabTo(t, retry());

      // The read is out: the line and its button made way for the skeleton.
      final answer = Completer<void>();
      server.hold(ownerRoute, answer.future);
      var ownerReads = server.to(ownerRoute).length;
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pump();
      await t.pump();
      expect(server.to(ownerRoute), hasLength(ownerReads + 1));
      expect(inCard(find.byType(AppSkeleton)), findsOneWidget);
      expect(retry(), findsNothing);
      expect(focusIn(t, card()), isTrue, reason: 'read out: ${focusNow()}');

      // Enter again while it is out: nothing is asked, of any control.
      final asked = server.requests.length;
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pump();
      expect(server.requests, hasLength(asked));
      expect(card(), findsOneWidget, reason: 'still the salon’s page');

      // It fails again: the new « Réessayer » is one Tab away at most.
      answer.complete();
      await t.pumpAndSettle();
      expect(retry(), findsOneWidget);
      expect(focusIn(t, card()), isTrue, reason: 'failed: ${focusNow()}');
      await tabTo(t, retry(), atMost: 1);

      // And Enter is that button's: the owner is read, alone, and comes.
      server.detail['provider_9'] = jsonResponse(salonPageValidationJson());
      ownerReads = server.to(ownerRoute).length;
      final salonReads = server.to(salonRoute).length;
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(server.to(ownerRoute), hasLength(ownerReads + 1));
      expect(server.to(salonRoute), hasLength(salonReads));
      expect(inCard(drawnEmail(usual)), findsOneWidget);
      expect(focusIn(t, card()), isTrue, reason: 'read: ${focusNow()}');
      // On the card's first control, or just before it.
      await tabTo(t, inCard(find.byTooltip(kCopyEmail)), atMost: 1);

      // The card itself is never a stop: back from its first control is out
      // of the card.
      await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await t.pump();
      expect(focusIn(t, card()), isFalse, reason: 'back: ${focusNow()}');
    });

    testWidgets('a server without the route: the card is not drawn at all — '
        'no title, no « — », no error — and the page is whole', (t) async {
      final p = await pumpConsole(
        t,
        FakeAdminServer(oldBackend: true),
        location: page,
      );

      expect(p.providerDetail.viewRead, AdminSalonViewRead.routeMissing);
      expect(card(), findsNothing);
      expect(find.text('Propriétaire'), findsNothing);
      expect(find.text('Propriétaire non chargé.'), findsNothing);
      expect(find.text(kOwnerNone), findsNothing);
      expect(inSalonCard(find.text('Salon Suspendu')), findsOneWidget);
      expect(bookings(), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  });

  // ------------------------------------------------------------------ copy

  group('« Copier », on the page as in the list (§2.9)', () {
    testWidgets('the address, RAW — no break mark — and « E-mail copié »', (
      t,
    ) async {
      final clipboard = mockClipboard(t);
      await pumpConsole(
        t,
        withOwner(owner: {'email': kLongAddress}),
        location: page,
      );

      await t.tap(inCard(find.byTooltip(kCopyEmail)));
      await t.pump();
      await t.pump();

      expect(clipboard.writes, [kLongAddress]);
      expect(find.text('E-mail copié'), findsOneWidget);
      expect(kEmailCopied, 'E-mail copié');
      await t.pumpAndSettle();
    });

    testWidgets('the phone, as stored, and « Numéro copié »', (t) async {
      final clipboard = mockClipboard(t);
      await pumpConsole(t, FakeAdminServer(), location: page);

      await t.tap(inCard(find.byTooltip(kCopyPhone)));
      await t.pump();
      await t.pump();

      expect(clipboard.writes, ['+2250707070707']);
      expect(find.text('Numéro copié'), findsOneWidget);
      await t.pumpAndSettle();
    });
  });

  // ------------------------------------------------------------ the phones

  group('both phones are written as the list writes them (§2.9)', () {
    testWidgets('the salon’s own « Téléphone » row: « +225 07 07 07 07 07 », '
        'never the stored digits', (t) async {
      await pumpConsole(t, FakeAdminServer(), location: page);

      expect(salonRowValue(t, 'Téléphone'), phoneShown);
      expect(
        salonRowValue(t, 'Téléphone'),
        Formatters.formatPhoneNumber('+2250707070707'),
      );
      expect(find.text('+2250707070707'), findsNothing);
    });

    testWidgets('the salon’s and the owner’s differ: each its own, each '
        'formatted', (t) async {
      await pumpConsole(
        t,
        withOwner(owner: {'phone': otherPhone}),
        location: page,
      );

      expect(salonRowValue(t, 'Téléphone'), phoneShown);
      expect(inCard(find.text(otherPhoneShown)), findsOneWidget);
      expect(inCard(find.text(phoneShown)), findsNothing);
    });

    testWidgets('a salon with no phone: « — »', (t) async {
      await pumpConsole(t, withOwner(salonPhone: null), location: page);
      expect(salonRowValue(t, 'Téléphone'), '—');

      await pumpConsole(t, withOwner(salonPhone: '  '), location: page);
      expect(salonRowValue(t, 'Téléphone'), '—');
    });
  });

  // ---------------------------------------------------------- the columns

  group('two columns, or one: measured (§2.9 « Narrow windows »)', () {
    /// Every paragraph of the two cards, line by line: a phone is on ONE
    /// line; anything else — the address too — breaks only at a seam (white
    /// space, a break mark, a hyphen).
    void expectWhole(WidgetTester t, String at, {int phones = 2}) {
      final paragraphs = [
        ...t.renderObjectList<RenderParagraph>(
          find.descendant(of: salonCard(), matching: find.byType(RichText)),
        ),
        ...t.renderObjectList<RenderParagraph>(
          find.descendant(of: card(), matching: find.byType(RichText)),
        ),
      ];
      final phone = RegExp(r'^\+[0-9 ]+$');
      final seam = RegExp(r'[\s\u200B\-]');
      var seen = 0;
      for (final p in paragraphs) {
        final text = p.text.toPlainText();
        var lines = 1;
        int? last;
        double? lastTop;
        for (var i = 0; i < text.length; i++) {
          final boxes = p.getBoxesForSelection(
            TextSelection(baseOffset: i, extentOffset: i + 1),
          );
          if (boxes.isEmpty) continue;
          final top = boxes.first.top;
          if (lastTop != null && (top - lastTop).abs() > 1) {
            lines++;
            final between = text.substring(last!, i);
            expect(
              seam.hasMatch(between),
              isTrue,
              reason: '« $text » is broken inside « $between… » at $at',
            );
          }
          last = i;
          lastTop = top;
        }
        if (phone.hasMatch(text)) {
          seen++;
          expect(lines, 1, reason: 'the phone « $text » at $at');
        }
      }
      expect(seen, phones, reason: 'the phones read at $at');
    }

    /// Draws the page at each of [widths], asks [expectWhole] of each, and
    /// counts the shapes: the sweep must cross the width where the columns
    /// stack, or it proves nothing about the measure.
    Future<({int two, int one})> sweep(
      WidgetTester t,
      FakeAdminServer server, {
      required double scale,
      required Iterable<double> widths,
      int phones = 2,
      void Function(String at)? each,
    }) async {
      await pumpConsole(
        t,
        server,
        location: page,
        size: Size(widths.first, 1600),
        scale: scale,
      );
      var two = 0;
      var one = 0;
      bool? before;
      for (final width in widths) {
        t.view.physicalSize = Size(width, 1600);
        await t.pump();
        final at = '$width dp × $scale×';
        expect(t.takeException(), isNull, reason: at);
        final columns = twoColumns(t);
        columns ? two++ : one++;
        // Narrowing never goes back to two columns.
        if (before == false) expect(columns, isFalse, reason: at);
        before = columns;
        expectWhole(t, at, phones: phones);
        each?.call(at);
        if (!columns) {
          // One column: the cards at full width, the bookings under them.
          expect(
            t.getTopLeft(bookings()).dy,
            greaterThan(t.getBottomLeft(card()).dy),
            reason: at,
          );
          expect(t.getRect(card()).width, t.getRect(bookings()).width);
        }
      }
      return (two: two, one: one);
    }

    Iterable<double> down(double from, double to, double step) sync* {
      for (var w = from; w >= to; w -= step) {
        yield w;
      }
    }

    testWidgets('a long address: two columns while each of its pieces holds '
        'beside the button, one column under that — nothing broken on '
        'either side', (t) async {
      final seen = await sweep(
        t,
        withOwner(owner: {'email': kLongAddress, 'phone': otherPhone}),
        scale: 1,
        widths: down(1000, 840, 2),
      );
      expect(seen.two, greaterThan(5), reason: 'two columns were seen');
      expect(seen.one, greaterThan(5), reason: 'one column was seen');
    });

    testWidgets('a relay address and its sentence, at 1.3×', (t) async {
      final seen = await sweep(
        t,
        withOwner(owner: {'email': kRelayAddress}),
        scale: 1.3,
        widths: down(1640, 840, 8),
      );
      expect(seen.two, greaterThan(5), reason: 'two columns were seen');
      expect(seen.one, greaterThan(5), reason: 'one column was seen');
    });

    testWidgets('no address: the phone alone decides', (t) async {
      final seen = await sweep(
        t,
        withOwner(owner: {'email': null}),
        scale: 1.3,
        widths: down(1440, 840, 8),
      );
      expect(seen.two, greaterThan(5), reason: 'two columns were seen');
      expect(seen.one, greaterThan(5), reason: 'one column was seen');
    });

    testWidgets('no owner at all: the salon’s own phone decides, in its '
        'card — which has no button beside it', (t) async {
      final seen = await sweep(
        t,
        withOwner(noOwner: true),
        scale: 2,
        widths: down(1440, 840, 8),
        phones: 1,
      );
      expect(seen.two, greaterThan(5), reason: 'two columns were seen');
      expect(seen.one, greaterThan(5), reason: 'one column was seen');
    });

    for (final (size, scale) in [
      (kConsoleWide, 1.0),
      (kConsoleNarrow, 1.0),
      (kConsoleWide, 2.0),
      (kConsoleNarrow, 2.0),
    ]) {
      final at = '${size.width.toInt()} dp × $scale×';
      testWidgets('$at: the layout is the one the measure gives; nothing '
          'overflows; every target is 48 dp and named', (t) async {
        await pumpConsole(
          t,
          withOwner(owner: {'email': kLongAddress, 'reviewAccount': true}),
          location: page,
          size: size,
          scale: scale,
        );
        expect(t.takeException(), isNull);
        expectWhole(t, at);

        // The measure, asked again from the test, of the left column as it
        // is drawn — or, stacked, as it would have been: 2/5 of what the
        // gap between the columns leaves of the cards' full width.
        const gap = 24.0; // AppTheme.spacingL
        final drawn = t.getSize(salonCard()).width;
        final shown = twoColumns(t);
        final left = shown ? drawn : (drawn - gap) * 2 / 5;
        final holds = AdminOwnerCard.holds(
          TextFit.of(t.element(card())),
          left,
          email: kLongAddress,
          phone: '+2250707070707',
        );
        expect(shown, holds, reason: at);

        await expectLater(t, meetsGuideline(androidTapTargetGuideline));
        await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
      });
    }

    testWidgets('the owner arriving can stack the page; the salon’s card '
        'and the bookings were already drawn', (t) async {
      final server = withOwner(owner: {'email': kLongAddress});
      final answer = Completer<void>();
      server.hold(ownerRoute, answer.future);
      await pumpConsole(
        t,
        server,
        location: page,
        size: const Size(850, 1600),
        settle: false,
      );
      await t.pump();
      await t.pump();
      expect(inCard(find.byType(AppSkeleton)), findsOneWidget);
      expect(twoColumns(t), isTrue, reason: 'nothing to hold yet');

      answer.complete();
      await t.pumpAndSettle();
      expect(inCard(drawnEmail(kLongAddress)), findsOneWidget);
      expect(twoColumns(t), isFalse);
      expect(t.takeException(), isNull);
    });

    testWidgets('« Réessayer » from the keyboard, and the owner’s answer '
        'stacks the page: the focus is still in the card', (t) async {
      final server = ownerFails();
      await pumpConsole(t, server, location: page, size: const Size(850, 1600));
      expect(twoColumns(t), isTrue, reason: '« Réessayer » holds at 1×');
      await tabTo(t, retry());

      server.detail['provider_9'] = jsonResponse(
        salonPageValidationJson(owner: {'email': kLongAddress}),
      );
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();

      expect(inCard(drawnEmail(kLongAddress)), findsOneWidget);
      expect(twoColumns(t), isFalse);
      expect(focusIn(t, card()), isTrue, reason: 'stacked: ${focusNow()}');
      await tabTo(t, inCard(find.byTooltip(kCopyEmail)), atMost: 1);
      expect(t.takeException(), isNull);
    });

    testWidgets('840 dp × 2×, the read failed, a salon with no phone of its '
        'own: « Réessayer » is whole on one line, so the page is stacked', (
      t,
    ) async {
      await pumpConsole(
        t,
        ownerFails(withOwner(salonPhone: null)),
        location: page,
        size: kConsoleNarrow,
        scale: 2,
      );
      expect(t.takeException(), isNull);
      expect(salonRowValue(t, 'Téléphone'), '—');
      expect(inCard(find.text('Propriétaire non chargé.')), findsOneWidget);

      expect(linesOf(t, inCard(find.text('Réessayer'))), ['Réessayer']);
      expect(twoColumns(t), isFalse);
      expectWhole(t, '840 dp × 2×, failed', phones: 0);
      expect(
        t.getTopLeft(bookings()).dy,
        greaterThan(t.getBottomLeft(card()).dy),
      );
      await expectLater(t, meetsGuideline(androidTapTargetGuideline));
      await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
    });

    testWidgets('the read failed, at 2×: two columns while the left one '
        'holds « Réessayer » on one line, one column under that — the label '
        'never cut on either side', (t) async {
      final seen = await sweep(
        t,
        ownerFails(withOwner(salonPhone: null)),
        scale: 2,
        widths: down(1100, 840, 4),
        phones: 0,
        each: (at) => expect(linesOf(t, inCard(find.text('Réessayer'))), [
          'Réessayer',
        ], reason: at),
      );
      expect(seen.two, greaterThan(5), reason: 'two columns were seen');
      expect(seen.one, greaterThan(5), reason: 'one column was seen');
    });

    testWidgets('that page, « Réessayer » from the keyboard: two columns '
        'again while the read is out, stacked again when it fails — and the '
        'focus stays in the card through both', (t) async {
      final server = ownerFails(withOwner(salonPhone: null));
      await pumpConsole(
        t,
        server,
        location: page,
        size: kConsoleNarrow,
        scale: 2,
      );
      expect(twoColumns(t), isFalse, reason: 'stacked for « Réessayer »');
      await tabTo(t, retry());

      final answer = Completer<void>();
      server.hold(ownerRoute, answer.future);
      final ownerReads = server.to(ownerRoute).length;
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pump();
      await t.pump();
      expect(server.to(ownerRoute), hasLength(ownerReads + 1));
      expect(inCard(find.byType(AppSkeleton)), findsOneWidget);
      expect(twoColumns(t), isTrue, reason: 'nothing to hold while it loads');
      expect(focusIn(t, card()), isTrue, reason: 'read out: ${focusNow()}');

      answer.complete();
      await t.pumpAndSettle();
      expect(twoColumns(t), isFalse);
      expect(focusIn(t, card()), isTrue, reason: 'failed: ${focusNow()}');
      await tabTo(t, retry(), atMost: 1);
      expect(t.takeException(), isNull);
    });
  });

  group('AdminOwnerCard, alone', () {
    testWidgets('`routeMissing` draws nothing, whatever it is handed', (
      t,
    ) async {
      await t.pumpWidget(
        wrapApp(
          home: const Scaffold(
            body: Column(
              children: [AdminOwnerCard(read: AdminSalonViewRead.routeMissing)],
            ),
          ),
        ),
      );
      expect(t.getSize(card()), Size.zero);
      expect(find.text('Propriétaire'), findsNothing);
      expect(find.byType(AdminDetailCard), findsNothing);
    });

    testWidgets('`idle` is `loading`: the skeleton, before the read has '
        'even left', (t) async {
      await t.pumpWidget(
        wrapApp(
          home: const Scaffold(
            body: Column(
              children: [AdminOwnerCard(read: AdminSalonViewRead.idle)],
            ),
          ),
        ),
      );
      expect(inCard(find.text('Propriétaire')), findsOneWidget);
      expect(inCard(find.byType(SkeletonBar)), findsNWidgets(2));
    });

    testWidgets('`failed` with nothing to retry with: the line, no button', (
      t,
    ) async {
      await t.pumpWidget(
        wrapApp(
          home: const Scaffold(
            body: Column(
              children: [AdminOwnerCard(read: AdminSalonViewRead.failed)],
            ),
          ),
        ),
      );
      expect(inCard(find.text('Propriétaire non chargé.')), findsOneWidget);
      expect(find.text('Réessayer'), findsNothing);
    });
  });

  group('AdminOwnerCard.holds: the measure itself', () {
    testWidgets('the width asked is exactly what the card’s box and the '
        'copy button leave the widest piece', (t) async {
      await pumpConsole(t, FakeAdminServer(), location: page);
      final fit = TextFit.of(t.element(card()));

      final phoneWidth = fit.lineWidth(
        phoneShown,
        AdminOwnerContact.phoneStyle,
      );
      final floor =
          phoneWidth +
          TextFit.slack +
          AdminDetailCard.inset +
          AdminOwnerContact.buttonExtent;
      bool phoneAt(double w) =>
          AdminOwnerCard.holds(fit, w, email: null, phone: '+2250707070707');
      expect(phoneAt(floor + 0.01), isTrue);
      expect(phoneAt(floor - 1), isFalse);

      // An address: its widest seam piece, in the same room.
      bool addressAt(double w) =>
          AdminOwnerCard.holds(fit, w, email: kLongAddress, phone: null);
      var w = 600.0;
      while (addressAt(w)) {
        w -= 1;
      }
      final room =
          w + 1 - AdminDetailCard.inset - AdminOwnerContact.buttonExtent;
      expect(
        fit.holds(room, [
          (
            text: Formatters.breakableEmail(kLongAddress),
            style: AdminOwnerContact.addressStyle,
          ),
        ]),
        isTrue,
      );
      // Far narrower than the whole address on one line: pieces, not lines.
      expect(
        room,
        lessThan(
          fit.lineWidth(kLongAddress, AdminOwnerContact.addressStyle) / 2,
        ),
      );
      // Nothing to hold: any width does.
      expect(AdminOwnerCard.holds(fit, 1, email: ' ', phone: null), isTrue);
    });

    // The label is drawn in the theme's `TextButton` style ALONE: under a
    // theme that names no family there (production's), in another face than
    // the text around it. The measure is asked of both.
    for (final (theme, named) in [
      (AppTheme.consoleTheme(fontFamily: kRealFont), 'the family pinned'),
      (AppTheme.consoleTheme(), 'no family named, as production builds it'),
    ]) {
      testWidgets('`holdsRetry`, $named: the width asked is exactly what '
          'the card’s box, the line’s icon and gap, and the button’s own '
          'padding leave « Réessayer » — and the card drawn a dp on either '
          'side agrees', (t) async {
        pinSurface(t, size: const Size(1400, 900), scale: 2);
        Future<void> draw(double width) => t.pumpWidget(
          wrapApp(
            theme: theme,
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: width,
                  child: AdminOwnerCard(
                    read: AdminSalonViewRead.failed,
                    onRetry: () {},
                  ),
                ),
              ),
            ),
          ),
        );

        // The label as it is DRAWN, with all the room it wants.
        await draw(900);
        final label = t.getSize(inCard(find.text('Réessayer'))).width;
        expect(linesOf(t, inCard(find.text('Réessayer'))), ['Réessayer']);
        const padding = 2 * 16.0; // the theme's TextButton: spacingM a side
        const before = 20.0 + 8.0; // InlineFeedback: iconS, then spacingS
        final floor =
            label + padding + TextFit.slack + AdminDetailCard.inset + before;

        final context = t.element(card());
        final fit = TextFit.of(context);
        expect(AdminOwnerCard.holdsRetry(context, fit, floor + 0.01), isTrue);
        expect(AdminOwnerCard.holdsRetry(context, fit, floor - 1), isFalse);

        await draw(floor + 0.01);
        expect(linesOf(t, inCard(find.text('Réessayer'))), ['Réessayer']);
        await draw(floor - 1);
        expect(linesOf(t, inCard(find.text('Réessayer'))), hasLength(2));
        expect(t.takeException(), isNull);
      });
    }
  });
}
