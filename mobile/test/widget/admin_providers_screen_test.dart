import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:myweli/core/constants/failure_messages.dart';
import 'package:myweli/screens/admin/admin_provider_detail_screen.dart';
import 'package:myweli/screens/admin/widgets/admin_data_table.dart';
import 'package:myweli/screens/admin/widgets/admin_owner_contact.dart';
import 'package:myweli/screens/admin/widgets/admin_scaffold.dart';
import 'package:myweli/screens/admin/widgets/admin_segmented_control.dart';
import 'package:myweli/screens/admin/widgets/status_chip.dart';
import 'package:myweli/widgets/common/app_skeleton.dart';
import 'package:myweli/widgets/common/inline_feedback.dart';

import '../support/admin_console.dart';
import '../support/admin_salons_fixtures.dart';
import '../support/drawn_email.dart';
import '../support/fonts.dart';

/// The Salons list (B20.1 — docs/design/admin-salons-list-owner.md §2.1–§2.6,
/// §8 « Console » items 2 to 6): the table and its « Propriétaire » cell,
/// « Copier », the tabs, the total and the pager, every state of §2.5, and
/// the search field — on the console's real screens and a scripted server.
///
/// The store's own rules (sequence numbers, pages, the merge) are
/// `test/unit/admin_salons_store_test.dart`; the cell's are
/// `admin_owner_contact_test.dart`; the measure's are
/// `admin_stacked_table_test.dart`. Here: that the screen asks, draws and
/// says what §2 writes.
void main() {
  setUpAll(loadRealFonts);

  const path = '/admin/providers';
  const phoneShown = '+225 07 07 07 07 07';
  const otherPhone = '+2250505050505';
  const otherShown = '+225 05 05 05 05 05';
  const zeroWidthSpace = '\u200B';

  /// The console's sentence for a 500 (`AdminService`): the failure's own.
  const serverFailed = 'Une erreur est survenue.';

  /// A server whose list is [rows], whatever is asked.
  FakeAdminServer listOf(List<Map<String, dynamic>> rows, {int? total}) =>
      FakeAdminServer()
        ..providers = jsonResponse(providersPage(items: rows, total: total));

  ProvidersQuery query({String? status, String q = '', int page = 1}) =>
      (status: status, q: q, page: page);

  bool isList(http.Request r) => r.url.path == path;

  /// Six headers: the table. One « Salon » header: the blocks.
  bool isTable() => find.text('Action').evaluate().isNotEmpty;

  TextField field(WidgetTester t) =>
      t.widget<TextField>(find.byType(TextField));
  String typed(WidgetTester t) => field(t).controller!.text;
  bool fieldFocused(WidgetTester t) => field(t).focusNode!.hasPrimaryFocus;

  Future<void> submit(WidgetTester t, String text) async {
    await t.enterText(find.byType(TextField), text);
    await t.testTextInput.receiveAction(TextInputAction.search);
    await t.pumpAndSettle();
  }

  Future<void> go(WidgetTester t, String location) async {
    GoRouter.of(t.element(find.byType(AdminScaffold))).go(location);
    await t.pumpAndSettle();
  }

  IconButton iconButton(WidgetTester t, IconData icon) =>
      t.widget<IconButton>(find.widgetWithIcon(IconButton, icon));

  /// The focus node of the icon button that draws [icon].
  FocusNode focusOf(WidgetTester t, IconData icon) =>
      Focus.of(t.element(find.byIcon(icon)));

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

  void expectNoPager(String why) {
    expect(find.textContaining('Page '), findsNothing, reason: why);
    expect(find.byTooltip('Suivant'), findsNothing, reason: why);
    expect(find.byTooltip('Précédent'), findsNothing, reason: why);
  }

  // ---------------------------------------------------------------- item 2

  group('the table (§2.2)', () {
    testWidgets('six columns — Salon (3) · Propriétaire (4) · Commune (2) · '
        'Statut (2) · Note (1) · Action (3) — and a row under them', (t) async {
      await pumpConsole(t, listOf([salonRow()]), location: path);

      final headers = [
        for (final label in [
          'Salon',
          'Propriétaire',
          'Commune',
          'Statut',
          'Note',
          'Action',
        ])
          t.getRect(
            find
                .ancestor(
                  of: find.descendant(
                    of: find.byType(AdminDataTable),
                    matching: find.text(label),
                  ),
                  matching: find.byType(Expanded),
                )
                .first,
          ),
      ];
      final share = headers[4].width; // « Note », one share
      for (final (i, flex) in [3, 4, 2, 2, 1, 3].indexed) {
        expect(headers[i].width, closeTo(share * flex, 0.01), reason: '$i');
        if (i > 0) expect(headers[i].left, closeTo(headers[i - 1].right, 0.01));
      }

      expect(find.text('Beauté Divine'), findsOneWidget);
      expect(drawnEmail('awa@example.com'), findsOneWidget);
      expect(find.text(phoneShown), findsOneWidget);
      expect(find.text('Cocody'), findsOneWidget);
      expect(find.widgetWithText(StatusChip, 'Actif'), findsOneWidget);
      expect(find.text('4,5'), findsOneWidget);
      expect(find.byTooltip('Mettre en avant'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Suspendre'), findsOneWidget);
    });

    for (final (what, name) in [('no name', null), ('a blank name', '  ')]) {
      testWidgets('a salon with $what reads « Salon », in the table and in '
          'the blocks', (t) async {
        final server = listOf([salonRow(name: name, status: 'draft')]);
        await pumpConsole(t, server, location: path, size: kConsoleWide);
        expect(isTable(), isTrue);
        final table = find.byType(AdminDataTable);
        // The header, and the row's name.
        expect(
          find.descendant(of: table, matching: find.text('Salon')),
          findsNWidgets(2),
        );
        expect(find.text('—'), findsNothing);
        expect(find.widgetWithText(StatusChip, 'Brouillon'), findsOneWidget);

        await pumpConsole(t, server, location: path, size: kConsoleNarrow);
        expect(isTable(), isFalse);
        expect(
          find.descendant(
            of: find.byType(AdminDataTable),
            matching: find.text('Salon'),
          ),
          findsNWidgets(2),
        );
      });
    }

    testWidgets('a row opens the salon’s page', (t) async {
      final server = listOf([salonRow()]);
      await pumpConsole(t, server, location: path);
      await t.tap(find.text('Beauté Divine'));
      await t.pumpAndSettle();
      expect(find.byType(AdminProviderDetailScreen), findsOneWidget);
      expect(server.to('/admin/providers/provider_1'), hasLength(1));
    });
  });

  group('the « Propriétaire » cell, each case of §2.3', () {
    testWidgets('an owner with an address: the address, the owner’s phone, '
        '« Copier l’e-mail » — and the salon’s phone once, being the same', (
      t,
    ) async {
      await pumpConsole(t, listOf([salonRow()]), location: path);
      expect(drawnEmail('awa@example.com'), findsOneWidget);
      expect(find.text(phoneShown), findsOneWidget);
      expect(find.textContaining('Salon :'), findsNothing);
      expect(find.byTooltip('Copier l’e-mail'), findsOneWidget);
      expect(find.byTooltip('Copier le numéro'), findsNothing);
    });

    testWidgets('the salon’s own phone when it differs: « Salon : » and the '
        'number', (t) async {
      await pumpConsole(
        t,
        listOf([salonRow(phoneNumber: otherPhone)]),
        location: path,
      );
      expect(find.text(phoneShown), findsOneWidget);
      expect(find.text('Salon : $otherShown'), findsOneWidget);
    });

    testWidgets('« +225… » and the local form are one number: shown once', (
      t,
    ) async {
      await pumpConsole(
        t,
        listOf([salonRow(phoneNumber: '07 07 07 07 07')]),
        location: path,
      );
      expect(find.text(phoneShown), findsOneWidget);
      expect(find.textContaining('Salon :'), findsNothing);
    });

    testWidgets('no address, a phone: « Pas d’e-mail », the phone, and '
        '« Copier le numéro »', (t) async {
      await pumpConsole(
        t,
        listOf([salonRow(owner: ownerJson(email: null))]),
        location: path,
      );
      expect(find.text('Pas d’e-mail'), findsOneWidget);
      expect(find.text(phoneShown), findsOneWidget);
      expect(find.byTooltip('Copier le numéro'), findsOneWidget);
      expect(find.byTooltip('Copier l’e-mail'), findsNothing);
    });

    testWidgets('neither: « Pas d’e-mail », no button, and the salon’s phone '
        'under it', (t) async {
      await pumpConsole(
        t,
        listOf([salonRow(owner: ownerJson(email: null, phone: null))]),
        location: path,
      );
      expect(find.text('Pas d’e-mail'), findsOneWidget);
      expect(find.text('Salon : $phoneShown'), findsOneWidget);
      expect(find.byTooltip('Copier l’e-mail'), findsNothing);
      expect(find.byTooltip('Copier le numéro'), findsNothing);
    });

    testWidgets('an Apple relay address: as stored, and « Relais Apple »', (
      t,
    ) async {
      await pumpConsole(
        t,
        listOf([salonRow(owner: ownerJson(email: kRelayAddress))]),
        location: path,
      );
      expect(drawnEmail(kRelayAddress), findsOneWidget);
      expect(find.widgetWithText(StatusChip, 'Relais Apple'), findsOneWidget);
      expect(find.text('Compte de revue'), findsNothing);
    });

    testWidgets('the store-review account: « Compte de revue », and the copy '
        'button stays', (t) async {
      await pumpConsole(
        t,
        listOf([salonRow(owner: ownerJson(reviewAccount: true))]),
        location: path,
      );
      expect(
        find.widgetWithText(StatusChip, 'Compte de revue'),
        findsOneWidget,
      );
      expect(find.text('Relais Apple'), findsNothing);
      expect(find.byTooltip('Copier l’e-mail'), findsOneWidget);
    });

    testWidgets('no active owner: « sans propriétaire », no button, the '
        'salon’s phone under it', (t) async {
      await pumpConsole(t, listOf([salonRow(owner: null)]), location: path);
      expect(find.text('sans propriétaire'), findsOneWidget);
      expect(find.text('Salon : $phoneShown'), findsOneWidget);
      expect(find.byTooltip('Copier l’e-mail'), findsNothing);
      expect(find.byTooltip('Copier le numéro'), findsNothing);
    });

    testWidgets('an older server (no `owner` key): « — », never « sans '
        'propriétaire », and no phone of the salon beside it', (t) async {
      await pumpConsole(t, FakeAdminServer(oldBackend: true), location: path);
      expect(find.text('Salon Suspendu'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AdminOwnerContact),
          matching: find.text('—'),
        ),
        findsOneWidget,
      );
      expect(find.text('sans propriétaire'), findsNothing);
      expect(find.textContaining('Salon :'), findsNothing);
      expect(find.byTooltip('Copier l’e-mail'), findsNothing);
    });
  });

  group('table or blocks, measured (§2.4)', () {
    final longRow = salonRow(
      owner: ownerJson(email: kLongAddress),
      phoneNumber: otherPhone,
    );

    testWidgets('a long address at 1440 dp: the table, the address on two '
        'lines broken at a seam, each phone on one', (t) async {
      await pumpConsole(
        t,
        listOf([longRow]),
        location: path,
        size: kConsoleWide,
      );
      expect(isTable(), isTrue);
      final lines = linesOf(t, drawnEmail(kLongAddress));
      expect(lines, hasLength(2));
      expect(
        lines[1].replaceAll(zeroWidthSpace, ''),
        anyOf(startsWith('@'), startsWith('.')),
        reason: 'broken before its « @ » or a « . » of its name: $lines',
      );
      expect(linesOf(t, find.text(phoneShown)), [phoneShown]);
      expect(linesOf(t, find.text('Salon : $otherShown')), [
        'Salon : $otherShown',
      ]);
      expect(t.takeException(), isNull);
    });

    for (final (size, scale) in [
      (kConsoleNarrow, 1.0),
      (kConsoleNarrow, 2.0),
      (kConsoleWide, 2.0),
    ]) {
      testWidgets('blocks at ${size.width.toInt()} dp × $scale×: the name '
          'and status, « Propriétaire » with its lines and its button, '
          '« Commune », « Note », then the actions', (t) async {
        await pumpConsole(
          t,
          listOf([longRow]),
          location: path,
          size: size,
          scale: scale,
        );
        expect(t.takeException(), isNull);
        expect(isTable(), isFalse);
        final table = find.byType(AdminDataTable);
        Finder inTable(Finder f) => find.descendant(of: table, matching: f);
        expect(find.text('Statut'), findsNothing);

        final tops = [
          t.getTopLeft(find.text('Beauté Divine')).dy,
          t.getTopLeft(find.widgetWithText(StatusChip, 'Actif')).dy,
          t.getTopLeft(inTable(find.text('Propriétaire'))).dy,
          t.getTopLeft(drawnEmail(kLongAddress)).dy,
          t.getTopLeft(find.text(phoneShown)).dy,
          t.getTopLeft(find.text('Salon : $otherShown')).dy,
          t.getTopLeft(inTable(find.text('Commune'))).dy,
          t.getTopLeft(inTable(find.text('Note'))).dy,
          t.getTopLeft(find.widgetWithText(OutlinedButton, 'Suspendre')).dy,
        ];
        for (var i = 1; i < tops.length; i++) {
          expect(tops[i], greaterThan(tops[i - 1]), reason: 'fact $i: $tops');
        }
        expect(find.text('Cocody'), findsOneWidget);
        expect(find.text('4,5'), findsOneWidget);
        expect(find.byTooltip('Copier l’e-mail'), findsOneWidget);
        expect(find.byTooltip('Mettre en avant'), findsOneWidget);
        // Each phone whole on one line, in the blocks too.
        expect(linesOf(t, find.text(phoneShown)), [phoneShown]);
        expect(linesOf(t, find.text('Salon : $otherShown')), [
          'Salon : $otherShown',
        ]);
      });
    }

    testWidgets('while a page loads, the headers alone decide: no row is '
        'measured, and the skeleton stands under them', (t) async {
      // Page 1 holds a commune of one word that no 2/15 column keeps whole
      // at 1440 dp: it is drawn as blocks. Were its row still measured
      // while page 2 loads, the skeleton would stand under « Salon » alone.
      final server = FakeAdminServer()
        ..providersResponder = (q) => jsonResponse(
          providersPage(
            items: q.page == 1
                ? [salonRow(commune: 'Attécoubéattécoubéattécoubéattécoubé')]
                : salonRows(2, from: 51),
            total: 120,
            page: q.page,
          ),
        );
      await pumpConsole(t, server, location: path, size: kConsoleWide);
      expect(isTable(), isFalse, reason: 'the fixture: page 1 is blocks');

      final gate = Completer<void>();
      server.holdWhere(
        (r) => isList(r) && FakeAdminServer.queryOf(r.url).page == 2,
        gate.future,
      );
      await t.tap(find.byTooltip('Suivant'));
      await t.pump();
      await t.pump();
      expect(server.providersQueries.last, query(page: 2));
      expect(isTable(), isTrue, reason: 'no row of page 1 is measured');
      expect(find.byType(AppSkeleton), findsOneWidget);

      gate.complete();
      await t.pumpAndSettle();
      expect(find.text('Salon 51'), findsOneWidget);
      expect(isTable(), isTrue);
    });

    testWidgets('in the blocks, « Propriétaire » is drawn above the contact '
        'and is not part of the row’s name: the contact’s own sentence '
        'starts with it', (t) async {
      final handle = t.ensureSemantics();
      await pumpConsole(
        t,
        listOf([salonRow()]),
        location: path,
        size: kConsoleNarrow,
      );
      expect(isTable(), isFalse);
      // Drawn, as every other label of the block.
      expect(
        find.descendant(
          of: find.byType(AdminDataTable),
          matching: find.text('Propriétaire'),
        ),
        findsOneWidget,
      );

      // The row's name: its own texts, each label followed by its value.
      final row = t.getSemantics(find.text('Beauté Divine')).label.split('\n');
      expect(
        row,
        containsAllInOrder(['Beauté Divine', 'Commune', 'Cocody', 'Note']),
        reason: 'the control: this IS the row’s node',
      );
      expect(
        row,
        isNot(contains('Propriétaire')),
        reason: 'a label with nothing after it: its value is the next node',
      );
      // And the next node says it, once: the contact's own sentence.
      expect(
        find.bySemanticsLabel(
          'Propriétaire : awa@example.com, téléphone $phoneShown.',
        ),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel(RegExp('Propriétaire')), findsOneWidget);
      handle.dispose();
    });
  });

  group('whatever the width, nothing the table draws is broken (§2.4)', () {
    /// Every paragraph under the table, read line by line:
    ///
    /// - a phone number is on ONE line;
    /// - an address breaks only at a seam (its break mark, or a hyphen) —
    ///   and, in the table, takes two lines at most;
    /// - anything else — a name, a pill's or a button's label, a header —
    ///   breaks only between words.
    void expectWhole(WidgetTester t, String at, {required bool table}) {
      final paragraphs = t.renderObjectList<RenderParagraph>(
        find.descendant(
          of: find.byType(AdminDataTable),
          matching: find.byType(RichText),
        ),
      );
      final phone = RegExp(r'^(Salon : )?\+[0-9 ]+$');
      final seam = RegExp(r'[\s\u200B\-]');
      var read = 0;
      for (final p in paragraphs) {
        final text = p.text.toPlainText();
        read++;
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
            // From the last character drawn on the line to the first of the
            // next: a legal break has white space, a break mark or a hyphen
            // in between.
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
          expect(lines, 1, reason: 'the phone « $text » at $at');
        }
        if (table && text.contains('@')) {
          expect(lines, lessThanOrEqualTo(2), reason: '« $text » at $at');
        }
      }
      expect(read, greaterThan(6), reason: 'the table was read at $at');
    }

    /// Draws [rows] at each of [widths] and asks [expectWhole] of both
    /// shapes. The sweep must cross the width where the table becomes
    /// blocks: on one side only it would prove nothing about the measure.
    Future<void> sweep(
      WidgetTester t, {
      required List<Map<String, dynamic>> rows,
      required double scale,
      required Iterable<double> widths,
    }) async {
      await pumpConsole(
        t,
        listOf(rows),
        location: path,
        size: Size(widths.first, 1600),
        scale: scale,
      );
      var tables = 0;
      var blocks = 0;
      for (final width in widths) {
        t.view.physicalSize = Size(width, 1600);
        await t.pump();
        final at = '$width dp × $scale×';
        expect(t.takeException(), isNull, reason: at);
        final table = isTable();
        table ? tables++ : blocks++;
        expectWhole(t, at, table: table);
      }
      expect(tables, greaterThan(5), reason: 'the table was seen');
      expect(blocks, greaterThan(5), reason: 'the blocks were seen');
    }

    Iterable<double> from(double start, double end, double step) sync* {
      for (var w = start; w <= end; w += step) {
        yield w;
      }
    }

    testWidgets('the status pill is never narrower than its word '
        '(« Suspendu », and « Lever la suspension » beside it)', (t) async {
      await sweep(
        t,
        rows: [suspendedSalonRow()],
        scale: 1.3,
        widths: from(840, 1240, 4),
      );
    });

    testWidgets('the action button is never narrower than a word of its '
        'label (« Suspendre »)', (t) async {
      await sweep(
        t,
        rows: [salonRow(owner: kNoOwnerKey)],
        scale: 1.3,
        widths: from(840, 1240, 4),
      );
    });

    testWidgets('the address has two lines at most beside its button, each '
        'phone one line, a mark its words', (t) async {
      await sweep(
        t,
        rows: [
          salonRow(
            owner: ownerJson(email: kLongAddress, reviewAccount: true),
            phoneNumber: otherPhone,
          ),
          salonRow(
            id: 'provider_2',
            name: 'Deux',
            owner: ownerJson(email: kRelayAddress),
          ),
        ],
        scale: 1,
        widths: from(1000, 1480, 6),
      );
    });
  });

  // ---------------------------------------------------------------- item 3

  group('« Copier » (§2.3)', () {
    testWidgets('puts the RAW address on the clipboard — no break mark — '
        'says « E-mail copié », and does not open the salon', (t) async {
      final clipboard = mockClipboard(t);
      final server = listOf([salonRow(owner: ownerJson(email: kLongAddress))]);
      await pumpConsole(t, server, location: path);
      // What is drawn does hold the marks: the control.
      expect(
        t.widget<Text>(drawnEmail(kLongAddress)).data,
        contains(zeroWidthSpace),
      );

      await t.tap(find.byTooltip('Copier l’e-mail'));
      await t.pump();
      await t.pump();

      expect(clipboard.writes, [kLongAddress]);
      expect(clipboard.text, isNot(contains(zeroWidthSpace)));
      expect(find.text('E-mail copié'), findsOneWidget);
      expect(find.byType(AdminProviderDetailScreen), findsNothing);
      expect(server.to('/admin/providers/provider_1'), isEmpty);
      await t.pumpAndSettle();
    });

    testWidgets('the phone, as stored, when there is no address: « Numéro '
        'copié »', (t) async {
      final clipboard = mockClipboard(t);
      await pumpConsole(
        t,
        listOf([salonRow(owner: ownerJson(email: null))]),
        location: path,
      );
      await t.tap(find.byTooltip('Copier le numéro'));
      await t.pump();
      await t.pump();
      expect(clipboard.writes, ['+2250707070707']);
      expect(find.text('Numéro copié'), findsOneWidget);
      expect(find.byType(AdminProviderDetailScreen), findsNothing);
      await t.pumpAndSettle();
    });

    testWidgets('in the blocks too: copied, and the salon not opened', (
      t,
    ) async {
      final clipboard = mockClipboard(t);
      final server = listOf([salonRow()]);
      await pumpConsole(t, server, location: path, size: kConsoleNarrow);
      expect(isTable(), isFalse);
      await t.tap(find.byTooltip('Copier l’e-mail'));
      await t.pump();
      await t.pump();
      expect(clipboard.writes, ['awa@example.com']);
      expect(find.byType(AdminProviderDetailScreen), findsNothing);
      await t.pumpAndSettle();
    });

    testWidgets('a refused write: « La copie a échoué. Réessayez. », an '
        'error bar, and nothing on the clipboard', (t) async {
      final clipboard = mockClipboard(t)..refuse = true;
      await pumpConsole(t, listOf([salonRow()]), location: path);
      await t.tap(find.byTooltip('Copier l’e-mail'));
      await t.pump();
      await t.pump();
      expect(find.text('La copie a échoué. Réessayez.'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(SnackBar),
          matching: find.byIcon(Icons.error_outline),
        ),
        findsOneWidget,
      );
      expect(find.text('E-mail copié'), findsNothing);
      expect(clipboard.writes, isEmpty);
      await t.pumpAndSettle();
    });

    testWidgets('no button when there is nothing to copy: no owner, an owner '
        'with neither, an older server', (t) async {
      final server = listOf([
        salonRow(id: 'provider_1', name: 'Un', owner: null),
        salonRow(
          id: 'provider_2',
          name: 'Deux',
          owner: ownerJson(email: null, phone: null),
        ),
        salonRow(id: 'provider_3', name: 'Trois', owner: kNoOwnerKey),
      ]);
      await pumpConsole(t, server, location: path);
      expect(find.byType(AdminOwnerContact), findsNWidgets(3));
      expect(find.byType(AdminCopyButton), findsNothing);
    });
  });

  // ---------------------------------------------------------------- item 4

  group('the tabs (§2.2)', () {
    testWidgets('« Tous » · « Brouillons » · « Actifs » · « Suspendus », '
        'each asking by its status', (t) async {
      final server = FakeAdminServer();
      await pumpConsole(t, server, location: path);
      expect(
        t
            .widget<AdminSegmentedControl>(find.byType(AdminSegmentedControl))
            .labels,
        ['Tous', 'Brouillons', 'Actifs', 'Suspendus'],
      );
      expect(server.providersQueries, [query()]);

      for (final (label, status) in [
        ('Brouillons', 'draft'),
        ('Actifs', 'active'),
        ('Suspendus', 'suspended'),
        ('Tous', null),
      ]) {
        await t.tap(find.text(label));
        await t.pumpAndSettle();
        expect(server.providersQueries.last, query(status: status));
        final control = t.widget<AdminSegmentedControl>(
          find.byType(AdminSegmentedControl),
        );
        expect(control.labels[control.selected], label);
      }
      expect(server.providersQueries, hasLength(5));
    });

    testWidgets('the tab already shown asks nothing', (t) async {
      final server = FakeAdminServer();
      await pumpConsole(t, server, location: path);
      await t.tap(find.text('Tous'));
      await t.pumpAndSettle();
      expect(server.providersQueries, hasLength(1));
    });

    testWidgets('at 840 dp × 2× « Trouver par e-mail » goes under the tabs, '
        'at the line’s start', (t) async {
      await pumpConsole(
        t,
        FakeAdminServer(),
        location: path,
        size: kConsoleNarrow,
        scale: 2,
      );
      expect(t.takeException(), isNull);
      final tabs = t.getRect(find.byType(AdminSegmentedControl));
      final table = t.getRect(find.byType(AdminDataTable));
      final lookup = t.getRect(
        find.widgetWithText(OutlinedButton, 'Trouver par e-mail'),
      );
      expect(lookup.top, greaterThanOrEqualTo(tabs.bottom));
      expect(lookup.left, table.left);
      expect(lookup.right, lessThanOrEqualTo(table.right));
    });

    testWidgets('the row scrolls sideways when it does not fit: four labels '
        'at 2× in a window narrower than them', (t) async {
      await pumpConsole(
        t,
        FakeAdminServer(),
        location: path,
        size: const Size(760, 1600),
        scale: 2,
      );
      final scroller = find
          .ancestor(
            of: find.byType(AdminSegmentedControl),
            matching: find.byType(SingleChildScrollView),
          )
          .first;
      expect(
        t.widget<SingleChildScrollView>(scroller).scrollDirection,
        Axis.horizontal,
      );
      final tabs = t.getRect(find.byType(AdminSegmentedControl));
      final table = t.getRect(find.byType(AdminDataTable));
      expect(tabs.width, greaterThan(table.width), reason: 'it must scroll');
      expect(t.getRect(scroller).width, table.width);
      // « Suspendus » is past the edge, and a drag brings it in.
      final last = find.text('Suspendus');
      expect(t.getRect(last).right, greaterThan(table.right));
      await t.drag(scroller, const Offset(-400, 0));
      await t.pump();
      expect(t.getRect(last).right, lessThanOrEqualTo(table.right));
    });

    testWidgets('« Trouver par e-mail »: a secondary button on the tabs’ '
        'line, at its end, 48 dp tall', (t) async {
      await pumpConsole(t, FakeAdminServer(), location: path);
      final button = find.widgetWithText(OutlinedButton, 'Trouver par e-mail');
      expect(button, findsOneWidget);
      expect(t.widget<OutlinedButton>(button).onPressed, isNotNull);
      final lookup = t.getRect(button);
      final tabs = t.getRect(find.byType(AdminSegmentedControl));
      final table = t.getRect(find.byType(AdminDataTable));
      expect(lookup.height, greaterThanOrEqualTo(48));
      expect(lookup.right, table.right);
      expect(tabs.left, table.left);
      expect(lookup.center.dy, closeTo(tabs.center.dy, 0.01));
      expect(lookup.left, greaterThan(tabs.right));
    });
  });

  group('the total and the pager (§2.2)', () {
    /// Three pages of 120 salons, two rows drawn a page: enough to tell the
    /// pages apart.
    FakeAdminServer paged() =>
        FakeAdminServer()
          ..providersResponder = (q) => jsonResponse(
            providersPage(
              items: salonRows(2, from: (q.page - 1) * 50 + 1),
              total: 120,
              page: q.page,
            ),
          );

    testWidgets('« 120 salons », « Page 1 »; « Suivant » asks page 2, '
        '« Précédent » page 1 again', (t) async {
      final server = paged();
      await pumpConsole(t, server, location: path);
      expect(find.text('120\u00a0salons'), findsOneWidget);
      expect(find.text('Page 1'), findsOneWidget);
      expect(iconButton(t, Icons.chevron_left).onPressed, isNull);
      expect(find.text('Salon 1'), findsOneWidget);

      await t.tap(find.byTooltip('Suivant'));
      await t.pumpAndSettle();
      expect(server.providersQueries.last, query(page: 2));
      expect(find.text('Page 2'), findsOneWidget);
      expect(find.text('Salon 51'), findsOneWidget);
      expect(find.text('Salon 1'), findsNothing);

      await t.tap(find.byTooltip('Précédent'));
      await t.pumpAndSettle();
      expect(server.providersQueries.last, query(page: 1));
      expect(find.text('Page 1'), findsOneWidget);
      expect(find.text('Salon 1'), findsOneWidget);
    });

    testWidgets('the page is asked with the tab and the search', (t) async {
      final server = paged();
      await pumpConsole(t, server, location: path);
      await t.tap(find.text('Brouillons'));
      await t.pumpAndSettle();
      await submit(t, 'salon');
      await t.tap(find.byTooltip('Suivant'));
      await t.pumpAndSettle();
      expect(
        server.providersQueries.last,
        query(status: 'draft', q: 'salon', page: 2),
      );
    });

    testWidgets('one salon is « 1 salon »; the last page has no « Suivant »', (
      t,
    ) async {
      await pumpConsole(t, listOf([salonRow()]), location: path);
      expect(find.text('1\u00a0salon'), findsOneWidget);
      expect(find.textContaining('salons'), findsNothing);
      expect(iconButton(t, Icons.chevron_right).onPressed, isNull);
      expect(iconButton(t, Icons.chevron_left).onPressed, isNull);
    });

    testWidgets('the total is the server’s, for the tab and the search', (
      t,
    ) async {
      final server = FakeAdminServer()
        ..providersFor[query()] = jsonResponse(
          providersPage(items: salonRows(2), total: 73),
        )
        ..providersFor[query(status: 'draft')] = jsonResponse(
          providersPage(items: salonRows(1), total: 12),
        );
      await pumpConsole(t, server, location: path);
      expect(find.text('73\u00a0salons'), findsOneWidget);
      await t.tap(find.text('Brouillons'));
      await t.pumpAndSettle();
      expect(find.text('12\u00a0salons'), findsOneWidget);
    });

    testWidgets('while a page loads: the line stays, the count keeps the '
        'last total, both buttons are disabled — and the focus stays on the '
        '« Suivant » just pressed', (t) async {
      final server = paged();
      await pumpConsole(t, server, location: path);
      final gate = Completer<void>();
      server.holdWhere(
        (r) => isList(r) && FakeAdminServer.queryOf(r.url).page == 2,
        gate.future,
      );

      final next = focusOf(t, Icons.chevron_right)..requestFocus();
      await t.pump();
      expect(next.hasPrimaryFocus, isTrue);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pump();
      await t.pump();

      // Page 2 is out: the rows left, the skeleton stands, the line stays.
      expect(server.providersQueries.last, query(page: 2));
      expect(find.byType(AppSkeleton), findsOneWidget);
      expect(find.text('Salon 1'), findsNothing);
      expect(find.text('120\u00a0salons'), findsOneWidget);
      expect(find.text('Page 2'), findsOneWidget);
      expect(iconButton(t, Icons.chevron_left).onPressed, isNull);
      expect(iconButton(t, Icons.chevron_right).onPressed, isNull);
      expect(
        identical(focusOf(t, Icons.chevron_right), next),
        isTrue,
        reason: 'the same button, not one mounted again',
      );
      expect(next.hasPrimaryFocus, isTrue, reason: 'while page 2 loads');

      // A second Enter while it loads asks nothing.
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pump();
      expect(server.to(path), hasLength(2));

      gate.complete();
      await t.pumpAndSettle();
      expect(find.text('Salon 51'), findsOneWidget);
      expect(iconButton(t, Icons.chevron_right).onPressed, isNotNull);
      expect(next.hasPrimaryFocus, isTrue, reason: 'once page 2 landed');

      // And the keyboard goes on from there.
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(server.providersQueries.last, query(page: 3));
      expect(
        next.hasPrimaryFocus,
        isTrue,
        reason:
            'on the last page « Suivant » is disabled, and still holds '
            'the focus',
      );
    });

    testWidgets('hidden before the first answer, and on page 1 with a total '
        'of 0', (t) async {
      final server = paged();
      final gate = Completer<void>();
      server.hold(path, gate.future);
      await pumpConsole(t, server, location: path, settle: false);
      await t.pump();
      await t.pump();
      expectNoPager('before the first answer');
      gate.complete();
      await t.pumpAndSettle();
      expect(find.text('Page 1'), findsOneWidget);

      await pumpConsole(t, listOf([]), location: path);
      expect(find.text('Aucun salon'), findsOneWidget);
      expectNoPager('nothing to count, no page to leave');
    });

    testWidgets('another tab: hidden until that tab has answered — its '
        'total is not known yet', (t) async {
      final server = paged();
      await pumpConsole(t, server, location: path);
      final gate = Completer<void>();
      server.hold(path, gate.future);
      await t.tap(find.text('Actifs'));
      await t.pump();
      await t.pump();
      expectNoPager('the total shown would be « Tous »’s');
      gate.complete();
      await t.pumpAndSettle();
      expect(find.text('120\u00a0salons'), findsOneWidget);
    });

    testWidgets('a late answer does not overwrite a newer one', (t) async {
      final server = FakeAdminServer()
        ..providersFor[query(status: 'draft')] = jsonResponse(
          providersPage(items: [salonRow(name: 'Le Brouillon')]),
        )
        ..providersFor[query(status: 'active')] = jsonResponse(
          providersPage(items: [salonRow(name: 'L’Actif')], total: 7),
        );
      await pumpConsole(t, server, location: path);
      final late = Completer<void>();
      server.holdWhere(
        (r) => isList(r) && FakeAdminServer.queryOf(r.url).status == 'draft',
        late.future,
      );
      await t.tap(find.text('Brouillons'));
      await t.pump();
      await t.tap(find.text('Actifs'));
      await t.pumpAndSettle();
      expect(find.text('L’Actif'), findsOneWidget);

      late.complete();
      await t.pumpAndSettle();
      expect(find.text('L’Actif'), findsOneWidget);
      expect(find.text('Le Brouillon'), findsNothing);
      expect(find.text('7\u00a0salons'), findsOneWidget);
    });

    testWidgets('a page past the last (salons left meanwhile): the last '
        'page that holds rows is read instead', (t) async {
      var total = 51;
      final server = FakeAdminServer()
        ..providersResponder = (q) => jsonResponse(
          providersPage(
            items: q.page == 1
                ? salonRows(2)
                : total > 50
                ? salonRows(1, from: 51)
                : [],
            total: total,
            page: q.page,
          ),
        );
      await pumpConsole(t, server, location: path);
      await t.tap(find.byTooltip('Suivant'));
      await t.pumpAndSettle();
      expect(find.text('Salon 51'), findsOneWidget);

      total = 50; // the one salon of page 2 is gone
      await t.tap(find.byTooltip('Rafraîchir'));
      await t.pumpAndSettle();
      expect(server.providersQueries.sublist(2), [
        query(page: 2),
        query(page: 1),
      ]);
      expect(find.text('Page 1'), findsOneWidget);
      expect(find.text('Salon 1'), findsOneWidget);
      expect(find.text('50\u00a0salons'), findsOneWidget);
      expect(find.text('Aucun salon'), findsNothing);
    });

    testWidgets('a page past the last, and the read of the last page '
        'fails: the error on THAT page with the answer’s count — no row of '
        'the page that is gone under a line', (t) async {
      var total = 51;
      final server = FakeAdminServer()
        ..providersResponder = (q) => q.page == 1 && total == 50
            ? jsonResponse({'error': 'internal_error'}, 500)
            : jsonResponse(
                providersPage(
                  items: q.page == 1
                      ? salonRows(2)
                      : total > 50
                      ? salonRows(1, from: 51)
                      : [],
                  total: total,
                  page: q.page,
                ),
              );
      await pumpConsole(t, server, location: path);
      await t.tap(find.byTooltip('Suivant'));
      await t.pumpAndSettle();
      expect(find.text('Salon 51'), findsOneWidget);

      total = 50; // the one salon of page 2 is gone, and page 1 answers 500
      await t.tap(find.byTooltip('Rafraîchir'));
      await t.pumpAndSettle();
      expect(server.providersQueries.sublist(2), [
        query(page: 2),
        query(page: 1),
      ]);
      expect(find.text('Salon 51'), findsNothing);
      expect(find.textContaining(kListNotRefreshed), findsNothing);
      expect(find.text('Chargement impossible'), findsOneWidget);
      expect(find.text(serverFailed), findsOneWidget);
      expect(find.text('Page 1'), findsOneWidget);
      expect(find.text('50\u00a0salons'), findsOneWidget);
      expect(
        iconButton(t, Icons.chevron_right).onPressed,
        isNull,
        reason: 'no way on to the page that is gone',
      );
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('past page 1 the line shows whatever the total — it holds '
        '« Précédent », the only way back: a page 2 whose answer counts 0', (
      t,
    ) async {
      final server = FakeAdminServer()
        ..providersResponder = (q) => jsonResponse(
          providersPage(
            items: salonRows(2, from: (q.page - 1) * 50 + 1),
            total: q.page == 1 ? 120 : 0,
            page: q.page,
          ),
        );
      await pumpConsole(t, server, location: path);
      await t.tap(find.byTooltip('Suivant'));
      await t.pumpAndSettle();
      expect(find.text('Salon 51'), findsOneWidget);
      expect(find.text('Page 2'), findsOneWidget);
      expect(iconButton(t, Icons.chevron_left).onPressed, isNotNull);
      await t.tap(find.byTooltip('Précédent'));
      await t.pumpAndSettle();
      expect(find.text('Salon 1'), findsOneWidget);
    });

    testWidgets('a page’s read fails: the line stays with « Précédent », '
        'the way out', (t) async {
      final server = FakeAdminServer()
        ..providersResponder = (q) => q.page == 1
            ? jsonResponse(providersPage(items: salonRows(2), total: 120))
            : jsonResponse({'error': 'internal_error'}, 500);
      await pumpConsole(t, server, location: path);
      await t.tap(find.byTooltip('Suivant'));
      await t.pumpAndSettle();
      expect(find.text('Chargement impossible'), findsOneWidget);
      expect(find.text('Salon 1'), findsNothing);
      expect(find.text('Page 2'), findsOneWidget);
      expect(iconButton(t, Icons.chevron_left).onPressed, isNotNull);
      await t.tap(find.byTooltip('Précédent'));
      await t.pumpAndSettle();
      expect(find.text('Salon 1'), findsOneWidget);
    });
  });

  // ---------------------------------------------------------------- item 5

  group('the states (§2.5)', () {
    testWidgets('loading, nothing to show yet: the skeleton — never « Aucun '
        'salon » for a list nobody has read', (t) async {
      final server = FakeAdminServer();
      final gate = Completer<void>();
      server.hold(path, gate.future);
      await pumpConsole(t, server, location: path, settle: false);
      // The very first frame: the read is not even asked yet.
      expect(find.byType(AppSkeleton), findsOneWidget);
      expect(find.text('Aucun salon'), findsNothing);
      await t.pump();
      await t.pump();
      expect(find.byType(AppSkeleton), findsOneWidget);
      expect(find.text('Aucun salon'), findsNothing);
      gate.complete();
      await t.pumpAndSettle();
      expect(find.byType(AppSkeleton), findsNothing);
      expect(find.text('Salon Suspendu'), findsOneWidget);
    });

    testWidgets('the tab changes: the rows of the tab before are removed '
        'and the skeleton shows, before the answer', (t) async {
      final server = FakeAdminServer();
      await pumpConsole(t, server, location: path);
      expect(find.text('Salon Suspendu'), findsOneWidget);
      final gate = Completer<void>();
      server.hold(path, gate.future);
      await t.tap(find.text('Brouillons'));
      await t.pump();
      await t.pump();
      expect(find.text('Salon Suspendu'), findsNothing);
      expect(find.byType(AppSkeleton), findsOneWidget);
      gate.complete();
      await t.pumpAndSettle();
    });

    testWidgets('the tab changes and the read fails: the rows are gone, the '
        'error stands alone, and « Réessayer » reads the tab again', (t) async {
      final server = FakeAdminServer();
      await pumpConsole(t, server, location: path);
      expect(find.text('Salon Suspendu'), findsOneWidget);

      server.unreachable.add(path);
      await t.tap(find.text('Brouillons'));
      await t.pumpAndSettle();
      expect(find.text('Salon Suspendu'), findsNothing);
      expect(find.text('Chargement impossible'), findsOneWidget);
      expect(find.text(kNoConnectionMessage), findsOneWidget);
      // Not the line of a failed refresh: there is no row it could be above.
      expect(find.textContaining(kListNotRefreshed), findsNothing);

      server.unreachable.clear();
      server.providersFor[query(status: 'draft')] = jsonResponse(
        providersPage(
          items: [salonRow(name: 'Le Brouillon', status: 'draft')],
        ),
      );
      await t.tap(find.text('Réessayer'));
      await t.pumpAndSettle();
      expect(server.providersQueries.last, query(status: 'draft'));
      expect(find.text('Le Brouillon'), findsOneWidget);
      expect(find.text('Chargement impossible'), findsNothing);
    });

    testWidgets('a search that fails removes the rows too', (t) async {
      final server = FakeAdminServer();
      await pumpConsole(t, server, location: path);
      server.providersFor[query(q: 'zzz')] = jsonResponse({
        'error': 'internal_error',
      }, 500);
      await submit(t, 'zzz');
      expect(find.text('Salon Suspendu'), findsNothing);
      expect(find.text('Chargement impossible'), findsOneWidget);
      expect(find.text(serverFailed), findsOneWidget);
    });

    for (final (tab, title, description) in [
      ('Tous', 'Aucun salon', 'Aucun salon n’est encore inscrit.'),
      (
        'Brouillons',
        'Aucun brouillon',
        'Aucun salon ne correspond à ce filtre.',
      ),
      ('Actifs', 'Aucun salon actif', 'Aucun salon ne correspond à ce filtre.'),
      (
        'Suspendus',
        'Aucun salon suspendu',
        'Aucun salon ne correspond à ce filtre.',
      ),
    ]) {
      testWidgets('empty, « $tab »: « $title » · « $description », and no '
          'button', (t) async {
        await pumpConsole(t, listOf([]), location: path);
        if (tab != 'Tous') {
          await t.tap(find.text(tab));
          await t.pumpAndSettle();
        }
        expect(find.text(title), findsOneWidget);
        expect(find.text(description), findsOneWidget);
        expect(find.text('Effacer la recherche'), findsNothing);
        expect(find.byType(ElevatedButton), findsNothing);
      });
    }

    testWidgets('empty, with a search — on any tab: « Aucun résultat », the '
        'search in the sentence, and « Effacer la recherche »', (t) async {
      final server = listOf([]);
      await pumpConsole(t, server, location: path);
      await t.tap(find.text('Actifs'));
      await t.pumpAndSettle();
      await submit(t, '  onglerie  ');
      expect(find.text('Aucun résultat'), findsOneWidget);
      expect(
        find.text('Aucun salon ne correspond à « onglerie ».'),
        findsOneWidget,
      );
      expect(find.text('Aucun salon actif'), findsNothing);
      expect(
        find.widgetWithText(ElevatedButton, 'Effacer la recherche'),
        findsOneWidget,
      );
    });

    testWidgets('error, nothing to show: « Chargement impossible », the '
        'failure’s sentence, « Réessayer »', (t) async {
      final server = FakeAdminServer()
        ..providers = jsonResponse({'error': 'internal_error'}, 500);
      await pumpConsole(t, server, location: path);
      expect(find.text('Chargement impossible'), findsOneWidget);
      expect(find.text(serverFailed), findsOneWidget);
      expectNoPager('nothing was ever counted');

      server.providers = jsonResponse(providersPage());
      await t.tap(find.text('Réessayer'));
      await t.pumpAndSettle();
      expect(find.text('Beauté Divine'), findsOneWidget);
      expect(
        find.byType(SnackBar),
        findsNothing,
        reason: 'a load: the rows are its answer, nothing is said',
      );
    });
  });

  group('« Rafraîchir » (§2.5)', () {
    testWidgets('under way: disabled until the answer, the rows stay; then '
        'a success bar « Liste mise à jour » — and the focus stays on it', (
      t,
    ) async {
      final server = FakeAdminServer();
      await pumpConsole(t, server, location: path);
      final gate = Completer<void>();
      server.hold(path, gate.future);

      final refresh = focusOf(t, Icons.refresh)..requestFocus();
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pump();
      await t.pump();
      expect(iconButton(t, Icons.refresh).tooltip, 'Rafraîchir');
      expect(iconButton(t, Icons.refresh).onPressed, isNull);
      expect(find.text('Salon Suspendu'), findsOneWidget);
      expect(find.byType(AppSkeleton), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      expect(refresh.hasPrimaryFocus, isTrue, reason: 'while it waits');
      expect(server.to(path), hasLength(2));

      gate.complete();
      await t.pump();
      await t.pump();
      expect(iconButton(t, Icons.refresh).onPressed, isNotNull);
      expect(find.text('Liste mise à jour'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(SnackBar),
          matching: find.byIcon(Icons.check_circle_outline),
        ),
        findsOneWidget,
      );
      expect(refresh.hasPrimaryFocus, isTrue, reason: 'once answered');
      await t.pumpAndSettle();
    });

    testWidgets('it fails while rows are shown: the rows stay, and a line '
        'above them says so, with « Réessayer »', (t) async {
      final server = FakeAdminServer();
      await pumpConsole(t, server, location: path);
      server.unreachable.add(path);
      await t.tap(find.byTooltip('Rafraîchir'));
      await t.pumpAndSettle();

      expect(find.text('Salon Suspendu'), findsOneWidget);
      final line = find.text(
        'La liste n’a pas été mise à jour. $kNoConnectionMessage',
      );
      expect(line, findsOneWidget);
      expect(
        find.ancestor(of: line, matching: find.byType(InlineFeedback)),
        findsOneWidget,
      );
      expect(
        t.getBottomLeft(line).dy,
        lessThan(t.getTopLeft(find.text('Salon Suspendu')).dy),
        reason: 'above the rows',
      );
      expect(find.text('Chargement impossible'), findsNothing);
      expect(find.text('Liste mise à jour'), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      expect(iconButton(t, Icons.refresh).onPressed, isNotNull);

      server.unreachable.clear();
      await t.tap(find.text('Réessayer'));
      await t.pumpAndSettle();
      expect(server.to(path), hasLength(3));
      expect(find.textContaining(kListNotRefreshed), findsNothing);
      expect(find.text('Salon Suspendu'), findsOneWidget);
    });

    testWidgets('« Réessayer » on that line, from the keyboard: the line '
        'and its button leave as the read starts, so the focus goes to '
        '« Rafraîchir », which waits as for its own press; a second failure '
        'draws the line again, and a success says « Liste mise à jour »', (
      t,
    ) async {
      final server = FakeAdminServer();
      await pumpConsole(t, server, location: path);
      server.unreachable.add(path);
      await t.tap(find.byTooltip('Rafraîchir'));
      await t.pumpAndSettle();
      expect(find.textContaining(kListNotRefreshed), findsOneWidget);

      final retry = Focus.of(t.element(find.text('Réessayer')))..requestFocus();
      await t.pump();
      expect(retry.hasPrimaryFocus, isTrue, reason: 'the fixture');

      // The retry's answer is HELD: an answer that comes at once lands
      // before the next frame, the button is never unmounted, and it keeps
      // the focus whatever the screen does.
      final gate = Completer<void>();
      server.hold(path, gate.future);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pump();
      await t.pump();
      expect(server.to(path), hasLength(3), reason: 'the retry is out');
      expect(find.text('Réessayer'), findsNothing, reason: 'the fixture');
      expect(find.textContaining(kListNotRefreshed), findsNothing);
      expect(find.text('Salon Suspendu'), findsOneWidget);
      final refresh = focusOf(t, Icons.refresh);
      expect(
        refresh.hasPrimaryFocus,
        isTrue,
        reason:
            'the button pressed is gone: on '
            '${FocusManager.instance.primaryFocus}',
      );
      expect(
        iconButton(t, Icons.refresh).onPressed,
        isNull,
        reason: 'it waits for its answer, as after its own press',
      );

      // It fails again: the line, and the focus still on a control.
      gate.complete();
      await t.pumpAndSettle();
      expect(find.textContaining(kListNotRefreshed), findsOneWidget);
      expect(find.text('Réessayer'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      expect(refresh.hasPrimaryFocus, isTrue, reason: 'after a 2nd failure');
      expect(iconButton(t, Icons.refresh).onPressed, isNotNull);

      // And it works: said, as « Rafraîchir » says it.
      server.unreachable.clear();
      Focus.of(t.element(find.text('Réessayer'))).requestFocus();
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pump();
      await t.pump();
      expect(server.to(path), hasLength(4));
      expect(find.textContaining(kListNotRefreshed), findsNothing);
      expect(find.text('Liste mise à jour'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(SnackBar),
          matching: find.byIcon(Icons.check_circle_outline),
        ),
        findsOneWidget,
      );
      expect(focusOf(t, Icons.refresh).hasPrimaryFocus, isTrue);
      await t.pumpAndSettle();
    });

    testWidgets('« Réessayer » reads even while « Rafraîchir » still waits '
        'for an older read: that button’s own press would ask nothing', (
      t,
    ) async {
      final server = FakeAdminServer();
      await pumpConsole(t, server, location: path);

      // « Rafraîchir » is out, and its answer does not come.
      final stale = Completer<void>();
      server.hold(path, stale.future);
      await t.tap(find.byTooltip('Rafraîchir'));
      await t.pump();
      expect(server.to(path), hasLength(2));

      // A row's action overtakes it, and the action's re-read fails.
      server.unreachable.add(path);
      await t.tap(find.text('Lever la suspension'));
      await t.pumpAndSettle();
      expect(server.to(path), hasLength(3));
      expect(find.textContaining(kListNotRefreshed), findsOneWidget);
      expect(
        iconButton(t, Icons.refresh).onPressed,
        isNull,
        reason: 'the fixture: « Rafraîchir » still waits',
      );

      server.unreachable.clear();
      await t.tap(find.text('Réessayer'));
      await t.pumpAndSettle();
      expect(server.to(path), hasLength(4), reason: 'the retry did read');
      expect(find.textContaining(kListNotRefreshed), findsNothing);
      expect(focusOf(t, Icons.refresh).hasPrimaryFocus, isTrue);

      stale.complete();
      await t.pumpAndSettle();
      expect(iconButton(t, Icons.refresh).onPressed, isNotNull);
      expect(
        find.text('Liste mise à jour'),
        findsNothing,
        reason: 'a refresh that was overtaken says nothing',
      );
    });

    testWidgets('the line and the blocks at 840 dp × 2×: whole', (t) async {
      final server = FakeAdminServer();
      await pumpConsole(
        t,
        server,
        location: path,
        size: kConsoleNarrow,
        scale: 2,
      );
      server.unreachable.add(path);
      await t.tap(find.byTooltip('Rafraîchir'));
      await t.pumpAndSettle();
      expect(find.textContaining(kListNotRefreshed), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('with no row held and a failure: the error, not the line', (
      t,
    ) async {
      final server = listOf([]);
      await pumpConsole(t, server, location: path);
      server.unreachable.add(path);
      await t.tap(find.byTooltip('Rafraîchir'));
      await t.pumpAndSettle();
      expect(find.text('Chargement impossible'), findsOneWidget);
      expect(find.textContaining(kListNotRefreshed), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
    });
  });

  group('a quiet re-read (§2.5)', () {
    testWidgets('arriving on the list again with rows held: they stay, the '
        'page is read again, and nothing is said', (t) async {
      final server = FakeAdminServer();
      await pumpConsole(t, server, location: path);
      await go(t, '/admin/users');
      expect(find.text('Salon Suspendu'), findsNothing);

      final gate = Completer<void>();
      server.hold(path, gate.future);
      GoRouter.of(t.element(find.byType(AdminScaffold))).go(path);
      await t.pump();
      await t.pump();
      await t.pump();
      // The re-read is out, and the rows are already there: no skeleton.
      expect(server.to(path), hasLength(2));
      expect(find.text('Salon Suspendu'), findsOneWidget);
      expect(find.byType(AppSkeleton), findsNothing);

      server.providers = jsonResponse(
        providersPage(items: [salonRow(name: 'Relu')]),
      );
      gate.complete();
      await t.pumpAndSettle();
      expect(find.text('Relu'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      expect(find.text('Liste mise à jour'), findsNothing);
    });

    testWidgets('it fails: the rows stay under the line of a failed '
        '« Rafraîchir »', (t) async {
      final server = FakeAdminServer();
      await pumpConsole(t, server, location: path);
      await go(t, '/admin/users');
      server.providers = jsonResponse({'error': 'internal_error'}, 500);
      await go(t, path);
      expect(find.text('Salon Suspendu'), findsOneWidget);
      expect(
        find.text('La liste n’a pas été mise à jour. $serverFailed'),
        findsOneWidget,
      );
      expect(find.text('Chargement impossible'), findsNothing);
    });

    testWidgets('coming back from a salon’s page: the page is read again, '
        'quietly', (t) async {
      final server = FakeAdminServer();
      await pumpConsole(t, server, location: path);
      await t.tap(find.text('Salon Suspendu'));
      await t.pumpAndSettle();
      expect(find.byType(AdminProviderDetailScreen), findsOneWidget);
      expect(server.to(path), hasLength(1), reason: 'not on the way there');

      server.providers = jsonResponse(
        providersPage(
          items: [
            {...suspendedSalonRow(owner: kUsualOwner), 'status': 'active'},
          ],
        ),
      );
      final gate = Completer<void>();
      server.hold(path, gate.future);
      await t.tap(find.byTooltip('Retour'));
      await t.pumpAndSettle();
      expect(find.byType(AdminProviderDetailScreen), findsNothing);
      expect(server.to(path), hasLength(2));
      // Still the row it held, and no skeleton, while the re-read is out.
      expect(find.byType(AppSkeleton), findsNothing);
      expect(find.text('Lever la suspension'), findsOneWidget);

      gate.complete();
      await t.pumpAndSettle();
      expect(find.text('Suspendre'), findsOneWidget);
      expect(find.text('Lever la suspension'), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('an emptied store (the session ended on the salon’s page) '
        'is not read again on the way back', (t) async {
      final server = FakeAdminServer();
      final p = await pumpConsole(t, server, location: path);
      await t.tap(find.text('Salon Suspendu'));
      await t.pumpAndSettle();
      p.providers.clear();
      await t.tap(find.byTooltip('Retour'));
      await t.pumpAndSettle();
      expect(server.to(path), hasLength(1));
      expect(p.providers.items, isEmpty);
    });

    testWidgets('coming back, and the re-read fails: the line', (t) async {
      final server = FakeAdminServer();
      await pumpConsole(t, server, location: path);
      await t.tap(find.text('Salon Suspendu'));
      await t.pumpAndSettle();
      server.unreachable.add(path);
      await t.tap(find.byTooltip('Retour'));
      await t.pumpAndSettle();
      expect(find.text('Salon Suspendu'), findsOneWidget);
      expect(find.textContaining(kListNotRefreshed), findsOneWidget);
    });
  });

  group('after a row’s action (§2.5)', () {
    testWidgets('the row takes the answer at once and keeps its owner; then '
        'the page is read again, and nothing more is said', (t) async {
      final server = FakeAdminServer();
      await pumpConsole(t, server, location: path);
      final reread = Completer<void>();
      server.hold(path, reread.future);
      await t.tap(find.text('Lever la suspension'));
      await t.pump();
      await t.pump();

      expect(find.text('Salon remis en ligne'), findsOneWidget);
      expect(find.text('Suspendre'), findsOneWidget);
      expect(find.widgetWithText(StatusChip, 'Actif'), findsOneWidget);
      expect(drawnEmail('awa@example.com'), findsOneWidget);
      expect(server.to(path), hasLength(2), reason: 'the re-read is out');
      expect(find.byType(AppSkeleton), findsNothing);

      reread.complete();
      await t.pumpAndSettle();
      expect(find.text('Liste mise à jour'), findsNothing);
      expect(find.textContaining(kListNotRefreshed), findsNothing);
    });

    testWidgets('under « Suspendus » the lifted salon leaves the list, and '
        'the total follows', (t) async {
      final server = FakeAdminServer();
      await pumpConsole(t, server, location: path);
      await t.tap(find.text('Suspendus'));
      await t.pumpAndSettle();
      expect(find.text('1\u00a0salon'), findsOneWidget);

      server.providers = jsonResponse(providersPage(items: []));
      await t.tap(find.text('Lever la suspension'));
      await t.pumpAndSettle();
      expect(find.text('Salon Suspendu'), findsNothing);
      expect(find.text('Aucun salon suspendu'), findsOneWidget);
      expectNoPager('page 1, a total of 0');
    });

    testWidgets('a read asked before the action is dropped when its answer '
        'comes: the row keeps what the action made it', (t) async {
      final server = FakeAdminServer();
      await pumpConsole(t, server, location: path);

      // « Rafraîchir » is out, and will answer the row as it WAS.
      final stale = Completer<void>();
      server.hold(path, stale.future);
      await t.tap(find.byTooltip('Rafraîchir'));
      await t.pump();
      final asked = server.to(path).last;
      server.respond = (r) => identical(r, asked)
          ? jsonResponse(
              providersPage(items: [suspendedSalonRow(owner: kUsualOwner)]),
            )
          : null;
      // Every later read answers the salon as the lift left it.
      server.providers = jsonResponse(
        providersPage(
          items: [
            {...suspendedSalonRow(owner: kUsualOwner), 'status': 'active'},
          ],
        ),
      );

      await t.tap(find.text('Lever la suspension'));
      await t.pumpAndSettle();
      expect(find.text('Suspendre'), findsOneWidget);
      expect(server.to(path), hasLength(3), reason: 'the action’s re-read');

      stale.complete();
      await t.pumpAndSettle();
      expect(find.text('Suspendre'), findsOneWidget);
      expect(find.text('Lever la suspension'), findsNothing);
      expect(
        find.text('Liste mise à jour'),
        findsNothing,
        reason: 'a refresh that was overtaken says nothing',
      );
      expect(iconButton(t, Icons.refresh).onPressed, isNotNull);
    });
  });

  group('tap targets ≥ 48 × 48, each labelled (§13.2, §13.4)', () {
    /// Every kind of row: a copy button for an address and for a number, a
    /// star, both action buttons, the marks.
    FakeAdminServer everyRow() => FakeAdminServer()
      ..providers = jsonResponse(
        providersPage(
          total: 120,
          items: [
            salonRow(owner: ownerJson(email: kRelayAddress)),
            salonRow(
              id: 'provider_2',
              name: 'Deux',
              status: 'suspended',
              featured: true,
              owner: ownerJson(email: null, reviewAccount: true),
            ),
            salonRow(id: 'provider_3', name: 'Trois', owner: null),
          ],
        ),
      );

    for (final (shape, size) in [
      ('the table', kConsoleWide),
      ('the blocks', kConsoleNarrow),
    ]) {
      testWidgets(shape, (t) async {
        final handle = t.ensureSemantics();
        await pumpConsole(t, everyRow(), location: path, size: size);
        await submit(t, 'a@b');
        expect(isTable(), size == kConsoleWide);
        expect(find.byTooltip('Effacer la recherche'), findsOneWidget);
        await expectLater(t, meetsGuideline(androidTapTargetGuideline));
        await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
        handle.dispose();
      });

      // Where the console runs: a desktop browser, whose OS Flutter Web
      // reports as the platform (compact density, shrink-wrapped targets).
      for (final platform in [TargetPlatform.macOS, TargetPlatform.windows]) {
        testWidgets('$shape — on ${platform.name}, as in a desktop browser', (
          t,
        ) async {
          final handle = t.ensureSemantics();
          debugDefaultTargetPlatformOverride = platform;
          try {
            await pumpConsole(t, everyRow(), location: path, size: size);
            await expectLater(t, meetsGuideline(androidTapTargetGuideline));
            await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
          } finally {
            debugDefaultTargetPlatformOverride = null;
          }
          handle.dispose();
        });
      }
    }
  });

  // ---------------------------------------------------------------- item 6

  group('the search field (§2.6)', () {
    testWidgets('its hint says what the server matches; Enter applies, '
        'trimmed', (t) async {
      final server = FakeAdminServer();
      await pumpConsole(t, server, location: path);
      expect(field(t).decoration!.hintText, 'Nom ou adresse du salon…');
      await submit(t, '  plateau ');
      expect(server.providersQueries.last, query(q: 'plateau'));
      expect(typed(t), 'plateau');
    });

    testWidgets('an accepted Enter that changes nothing but spaces shows '
        'the applied query again: spaces over no search empty the field, '
        '« plateau  » over « plateau » shows « plateau »', (t) async {
      final server = FakeAdminServer();
      await pumpConsole(t, server, location: path);
      await submit(t, '   ');
      expect(server.providersQueries, [query(), query()], reason: 'read again');
      expect(typed(t), '');
      expect(find.byTooltip('Effacer la recherche'), findsNothing);

      await submit(t, 'plateau');
      await submit(t, 'plateau  ');
      expect(server.providersQueries.sublist(2), [
        query(q: 'plateau'),
        query(q: 'plateau'),
      ]);
      expect(typed(t), 'plateau');
      expect(find.byTooltip('Effacer la recherche'), findsOneWidget);
    });

    testWidgets('it shows its query after leaving the page and coming back', (
      t,
    ) async {
      final server = FakeAdminServer();
      await pumpConsole(t, server, location: path);
      await submit(t, 'plateau');
      await go(t, '/admin/audit');
      expect(find.byType(TextField), findsNothing);
      await go(t, path);
      expect(typed(t), 'plateau');
      expect(server.providersQueries.last, query(q: 'plateau'));
      expect(find.byTooltip('Effacer la recherche'), findsOneWidget);
    });

    testWidgets('« Rechercher un salon » to a screen reader, kept when the '
        'field holds a search', (t) async {
      final handle = t.ensureSemantics();
      await pumpConsole(t, FakeAdminServer(), location: path);
      final empty = t.getSemantics(find.byType(TextField));
      expect(empty.label, startsWith('Rechercher un salon'));
      expect(empty.label, contains('Nom ou adresse du salon…'));
      await submit(t, 'plateau');
      final filled = t.getSemantics(find.byType(TextField));
      expect(filled.label, 'Rechercher un salon');
      expect(filled.value, 'plateau');
      expect(filled.getSemanticsData().flagsCollection.isTextField, isTrue);
      handle.dispose();
    });

    testWidgets('its clear button empties it, reloads at once, and the '
        'focus is in the field', (t) async {
      final server = FakeAdminServer();
      await pumpConsole(t, server, location: path);
      await submit(t, 'plateau');
      expect(fieldFocused(t), isFalse, reason: 'Enter left the field');
      final before = server.to(path).length;

      final clear = find.byTooltip('Effacer la recherche');
      expect(t.getSize(clear).width, greaterThanOrEqualTo(48));
      expect(t.getSize(clear).height, greaterThanOrEqualTo(48));
      await t.tap(clear);
      await t.pumpAndSettle();
      expect(typed(t), '');
      expect(server.to(path), hasLength(before + 1));
      expect(server.providersQueries.last, query());
      expect(fieldFocused(t), isTrue);
      expect(find.byTooltip('Effacer la recherche'), findsNothing);
    });

    testWidgets('the empty state’s « Effacer la recherche » empties the '
        'field, reloads, and puts the focus in the field', (t) async {
      final server = FakeAdminServer()
        ..providersFor[query(q: 'zzz')] = jsonResponse(
          providersPage(items: []),
        );
      await pumpConsole(t, server, location: path);
      await submit(t, 'zzz');
      expect(find.text('Aucun résultat'), findsOneWidget);
      expect(fieldFocused(t), isFalse);

      await t.tap(find.widgetWithText(ElevatedButton, 'Effacer la recherche'));
      await t.pumpAndSettle();
      expect(server.providersQueries.last, query());
      expect(typed(t), '');
      expect(find.text('Salon Suspendu'), findsOneWidget);
      expect(find.text('Aucun résultat'), findsNothing);
      expect(fieldFocused(t), isTrue);
    });

    testWidgets('a tab change puts the applied query back: what was typed '
        'and not sent is dropped', (t) async {
      final server = FakeAdminServer();
      await pumpConsole(t, server, location: path);
      await submit(t, 'plateau');
      await t.enterText(find.byType(TextField), 'plateau et autre chose');
      await t.pump();
      expect(typed(t), 'plateau et autre chose');

      await t.tap(find.text('Actifs'));
      await t.pumpAndSettle();
      expect(typed(t), 'plateau');
      expect(
        server.providersQueries.last,
        query(status: 'active', q: 'plateau'),
      );
    });
  });

  group('a query that holds an « @ » is not sent (§2.6)', () {
    const address = 'awa@example.com';
    const sentence =
        'Pour chercher une adresse e-mail, utilisez « Trouver par e-mail ».';

    void expectNoAddressAsked(FakeAdminServer server) {
      for (final uri in server.uris) {
        final asked = uri.toString();
        expect(asked, isNot(contains('@')), reason: asked);
        expect(asked.toLowerCase(), isNot(contains('%40')), reason: asked);
        expect(asked, isNot(contains('example.com')), reason: asked);
      }
    }

    testWidgets('no request to /admin/providers carries it; the field keeps '
        'what was typed, the list is left as it is, and the sentence shows '
        'under the field', (t) async {
      final server = FakeAdminServer();
      await pumpConsole(t, server, location: path);
      await submit(t, 'plateau');
      final asked = server.to(path).length;
      expect(find.text(sentence), findsNothing);

      await submit(t, address);
      expect(
        fieldFocused(t),
        isTrue,
        reason: 'the focus follows the field’s fault (§14)',
      );
      expect(server.to(path), hasLength(asked), reason: 'nothing was asked');
      expectNoAddressAsked(server);
      expect(typed(t), address);
      expect(find.text('Salon Suspendu'), findsOneWidget);
      expect(find.byType(AppSkeleton), findsNothing);
      final said = find.text(sentence);
      expect(said, findsOneWidget);
      expect(
        find.ancestor(of: said, matching: find.byType(TextField)),
        findsOneWidget,
        reason: 'the field’s own fault, under the field',
      );
      expect(find.byType(SnackBar), findsNothing);

      // The store still applies « plateau »: leaving and coming back shows it.
      await go(t, '/admin/audit');
      await go(t, path);
      expect(typed(t), 'plateau');
      expect(find.text(sentence), findsNothing);
      expectNoAddressAsked(server);
    });

    testWidgets('not while typing: on Enter only', (t) async {
      await pumpConsole(t, FakeAdminServer(), location: path);
      await t.enterText(find.byType(TextField), address);
      await t.pump();
      expect(find.text(sentence), findsNothing);
    });

    testWidgets('the sentence leaves once the « @ » is edited away, and the '
        'query is then sent', (t) async {
      final server = FakeAdminServer();
      await pumpConsole(t, server, location: path);
      await submit(t, address);
      expect(find.text(sentence), findsOneWidget);

      await t.enterText(find.byType(TextField), 'awa@');
      await t.pump();
      expect(find.text(sentence), findsOneWidget, reason: 'still an « @ »');
      await t.enterText(find.byType(TextField), 'awa');
      await t.pump();
      expect(find.text(sentence), findsNothing);

      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pumpAndSettle();
      expect(server.providersQueries.last, query(q: 'awa'));
      expectNoAddressAsked(server);
    });

    testWidgets('a tab change drops the typed address and its sentence; no '
        'tab, page, refresh or clear ever sends it', (t) async {
      final server = FakeAdminServer()
        ..providersResponder = (q) => jsonResponse(
          providersPage(items: salonRows(2), total: 120, page: q.page),
        );
      await pumpConsole(t, server, location: path);
      await submit(t, address);
      expect(find.text(sentence), findsOneWidget);

      await t.tap(find.byTooltip('Rafraîchir'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Suivant'));
      await t.pumpAndSettle();
      expect(typed(t), address, reason: 'neither touches the field');
      expect(find.text(sentence), findsOneWidget);

      await t.tap(find.text('Brouillons'));
      await t.pumpAndSettle();
      expect(typed(t), '');
      expect(find.text(sentence), findsNothing);

      await submit(t, address);
      await t.tap(find.byTooltip('Effacer la recherche'));
      await t.pumpAndSettle();
      expect(typed(t), '');
      expect(find.text(sentence), findsNothing);
      expectNoAddressAsked(server);
      expect(server.to(path).length, greaterThan(3), reason: 'the control');
    });

    testWidgets('the sentence is whole at 840 dp × 2×', (t) async {
      await pumpConsole(
        t,
        FakeAdminServer(),
        location: path,
        size: kConsoleNarrow,
        scale: 2,
      );
      await submit(t, address);
      expect(find.text(sentence), findsOneWidget);
      expect(t.takeException(), isNull);
      final p = t.renderObject<RenderParagraph>(
        find.descendant(
          of: find.text(sentence),
          matching: find.byType(RichText),
          matchRoot: true,
        ),
      );
      expect(p.didExceedMaxLines, isFalse);
    });
  });
}
