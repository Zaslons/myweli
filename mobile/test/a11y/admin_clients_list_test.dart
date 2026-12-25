import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myweli/screens/admin/widgets/account_lookup_dialog.dart';
import 'package:myweli/screens/admin/widgets/admin_client_contact.dart';
import 'package:myweli/screens/admin/widgets/admin_data_table.dart';
import 'package:myweli/widgets/common/form_dialog.dart';

import '../support/admin_clients_fixtures.dart';
import '../support/admin_console.dart';
import '../support/admin_salons_fixtures.dart';
import '../support/drawn_email.dart';
import '../support/fonts.dart';
import '_a11y.dart';

/// The Clients list and its lookup at the console's widths and at 200 % text
/// (docs/design/admin-clients-page-erase.md §2.15, §8.5 items 6 and 12;
/// SYSTEM.md §13), as `admin_salons_owner_layout_test.dart` does for the
/// Salons list. Each configuration is its own `testWidgets`: the overflow
/// report latches once per render object.
void main() {
  setUpAll(loadRealFonts);

  const list = '/admin/users';
  const longName = 'Marie-Aminata Kouassi Traoré Ouattara';

  /// Each contact of the list, on its first page of three. Two rows are on a
  /// number other accounts carry: the one with every other line and both
  /// marks, on twelve others; a proven one, on one other.
  FakeAdminServer listServer() => FakeAdminServer()
    ..users = jsonResponse(
      clientsPage(
        total: 120,
        alsoOn: {'user_2': 12, 'user_3': 1},
        items: [
          clientRow(name: longName, email: kLongAddress),
          clientRow(
            id: 'user_2',
            email: kRelayAddress,
            phone: '+2250700000002',
            phoneVerified: false,
            reviewAccount: true,
            status: 'banned',
          ),
          clientRow(
            id: 'user_3',
            name: null,
            email: null,
            phone: '+2250700000003',
          ),
          clientRow(id: 'user_4', email: null, phone: null),
        ],
      ),
    );

  FakeAdminServer lookupServer() => listServer()
    ..clientLookup = jsonResponse(
      clientLookupJson(
        email: kLongAddress,
        emailVerified: false,
        reviewAccount: true,
        status: 'banned',
      ),
    );

  Finder dialog() => find.byType(FormDialog);

  Future<void> openLookup(WidgetTester t) async {
    await t.ensureVisible(find.text(kFindByEmail));
    await t.tap(find.text(kFindByEmail));
    await t.pumpAndSettle();
    await t.enterText(
      find.descendant(of: dialog(), matching: find.byType(TextField)),
      kLongAddress,
    );
    await t.testTextInput.receiveAction(TextInputAction.search);
    await t.pumpAndSettle();
  }

  void expectWhole(WidgetTester t, String at, Finder c) {
    expect(t.takeException(), isNull, reason: 'overflow at $at');
    expectNoUndeclaredTruncation(t, context: at);
    expectNoVerticalClip(t, context: at);
    expect(c, findsWidgets, reason: 'rendered at $at');
  }

  Future<void> expectTargets(WidgetTester t) async {
    await expectLater(t, meetsGuideline(androidTapTargetGuideline));
    await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
  }

  for (final size in [kConsoleNarrow, const Size(1280, 1600), kConsoleWide]) {
    for (final scale in [1.0, 2.0]) {
      final at = '${size.width.toInt()} dp × $scale×';

      testWidgets('the list — each phone on one line, each address broken '
          'only at a seam, no word broken, every target 48 dp and named — at '
          '$at', (t) async {
        final handle = t.ensureSemantics();
        await pumpConsole(
          t,
          listServer(),
          location: list,
          size: size,
          scale: scale,
        );
        expectWhole(t, at, drawnEmail(kLongAddress));
        final table = find
            .descendant(
              of: find.byType(AdminDataTable),
              matching: find.text('Statut'),
            )
            .evaluate()
            .isNotEmpty;
        if (size == kConsoleWide && scale == 1) expect(table, isTrue);
        if (size == kConsoleNarrow || scale == 2) expect(table, isFalse);

        for (final phone in [
          '+225 07 00 00 00 01',
          '+225 07 00 00 00 02',
          '+225 07 00 00 00 03',
        ]) {
          expectPhoneOnOneLine(t, phone, at, count: 1);
        }
        for (final address in [kLongAddress, kRelayAddress]) {
          expectEmailAddressOnItsOwnLine(t, address, at);
        }
        for (final words in [
          longName,
          'Client sans nom',
          'Pas d’e-mail',
          'Pas de téléphone',
          'Numéro non vérifié',
          'Aussi sur 12\u00a0autres comptes',
          'Aussi sur 1\u00a0autre compte',
          'Relais Apple',
          'Compte de revue',
          'E-mail et téléphone',
          'Actif',
          'Banni',
          'Bannis',
          'Numéro partagé',
          kFindByEmail,
        ]) {
          expectNoMidWordBreak(t, words, at);
        }
        // The count stays with the word after it.
        expectKeptTogether(t, '12 autres', at);
        expectKeptTogether(t, '1 autre', at);
        expect(linesOf(t, find.text('12 nov. 2026').first), [
          '12 nov. 2026',
        ], reason: 'a date is one line at $at');
        expect(
          t.getSemantics(find.text('Clients').last).headingLevel,
          1,
          reason: 'the page’s title',
        );
        await expectTargets(t);
        handle.dispose();
      });
    }
  }

  // The table stays one only while its columns hold what they draw: swept
  // across the width where it becomes blocks, by the row that decides it.
  for (final (what, scale, row) in [
    ('the address beside its button', 1.0, clientRow(email: kLongAddress)),
    (
      'the phone beside its button',
      1.6,
      clientRow(name: 'Awa', email: null, phoneVerified: false),
    ),
    ('the day', 1.6, clientRow(name: 'Awa', email: null, phone: null)),
    ('the name', 1.0, clientRow(name: 'Anticonstitutionnellementaminata')),
  ]) {
    testWidgets('table or blocks, measured — $what', (t) async {
      await pumpConsole(
        t,
        FakeAdminServer()..users = jsonResponse(clientsPage(items: [row])),
        location: list,
        size: const Size(840, 1200),
        scale: scale,
      );
      final cell = find.byType(AdminClientContact);
      final shapes = <bool>{};
      for (var width = 840.0; width <= 1700; width += 4) {
        t.view.physicalSize = Size(width, 1200);
        await t.pump();
        final at = '$width dp × $scale×';
        expect(t.takeException(), isNull, reason: at);
        final table = find
            .descendant(
              of: find.byType(AdminDataTable),
              matching: find.text('Statut'),
            )
            .evaluate()
            .isNotEmpty;
        shapes.add(table);
        for (final text in t.widgetList<Text>(
          find.descendant(of: cell, matching: find.byType(Text)),
        )) {
          final drawn = find.byWidget(text);
          final lines = linesOf(t, drawn);
          final plain = text.data!.replaceAll('\u200B', '');
          if (plain.startsWith('+')) {
            expect(lines, [plain], reason: at);
          } else if (plain.contains('@')) {
            if (table) expect(lines.length, lessThan(3), reason: at);
          } else {
            expectNoMidWordBreak(t, plain, at, within: cell);
          }
        }
        expect(linesOf(t, find.text('12 nov. 2026')), ['12 nov. 2026']);
        expectNoMidWordBreak(t, row['name'] as String, at);
      }
      expect(shapes, {true, false}, reason: 'both shapes were seen');
    });
  }

  // The line under a shared number must not be what turns the table into
  // blocks (docs/design/admin-clients-shared-number-in-list.md §3.2): the
  // same row with the line and without it is a table at the same widths.
  // The hardest case is a count of three digits (« 120 autres » cannot
  // break) beside the shortest number the server accepts.
  //
  // The last field is the shapes the row takes WITHOUT the line, over the
  // widths swept: a case is told what it compares, so that a sweep which saw
  // less than it says compares less than its name and fails.
  for (final (what, scale, row, others, shapesWithout) in [
    (
      'a usual number nobody proved, on 2 others',
      1.0,
      clientRow(name: 'Awa', email: null, phoneVerified: false),
      2,
      {true, false},
    ),
    (
      'the same at 160 %',
      1.6,
      clientRow(name: 'Awa', email: null, phoneVerified: false),
      2,
      {true, false},
    ),
    (
      // A table at every width without the line: with it, it must stay one.
      'the shortest number, on 120 others',
      1.0,
      clientRow(name: 'Awa', email: null, phone: '+12025550'),
      120,
      {true},
    ),
    (
      'the shortest number, on 120 others, at 160 %',
      1.6,
      clientRow(name: 'Awa', email: null, phone: '+12025550'),
      120,
      {true, false},
    ),
    (
      'the shortest number, on 120 others, at 200 %',
      2.0,
      clientRow(name: 'Awa', email: null, phone: '+12025550'),
      120,
      {true, false},
    ),
    (
      'an address and a usual number, on 12 others',
      1.0,
      clientRow(name: 'Awa'),
      12,
      {true, false},
    ),
  ]) {
    testWidgets('table or blocks at the same widths with the line of a '
        'shared number as without it — $what', (t) async {
      final mark = others == 1
          ? 'Aussi sur 1\u00a0autre compte'
          : 'Aussi sur $others\u00a0autres comptes';
      final phone = row['phoneNumber'] == '+12025550'
          ? '+12025550'
          : '+225 07 00 00 00 01';

      /// Whether the list is a table, at each width.
      Future<Map<double, bool>> sweep({required bool marked}) async {
        await pumpConsole(
          t,
          FakeAdminServer()
            ..users = jsonResponse(
              clientsPage(items: [row], alsoOn: {if (marked) 'user_1': others}),
            ),
          location: list,
          size: const Size(840, 1200),
          scale: scale,
        );
        expect(find.text(mark), marked ? findsOneWidget : findsNothing);
        final shapes = <double, bool>{};
        for (var width = 840.0; width <= 1700; width += 4) {
          t.view.physicalSize = Size(width, 1200);
          await t.pump();
          final at = '$width dp × $scale×, ${marked ? 'with' : 'without'}';
          expect(t.takeException(), isNull, reason: at);
          shapes[width] = find
              .descendant(
                of: find.byType(AdminDataTable),
                matching: find.text('Statut'),
              )
              .evaluate()
              .isNotEmpty;
          expectPhoneOnOneLine(t, phone, at, count: 1);
          if (marked) {
            expectNoMidWordBreak(t, mark, at);
            expectKeptTogether(
              t,
              '$others ${others == 1 ? 'autre' : 'autres'}',
              at,
            );
          }
        }
        await t.pumpWidget(const SizedBox.shrink());
        return shapes;
      }

      final without = await sweep(marked: false);
      final withMark = await sweep(marked: true);
      expect(
        [
          for (final width in without.keys)
            if (without[width] != withMark[width])
              '$width: ${without[width]! ? 'table' : 'blocks'} without, '
                  '${withMark[width]! ? 'table' : 'blocks'} with',
        ],
        isEmpty,
        reason: 'the line changed where the table becomes blocks',
      );
      expect(without.length, 216, reason: 'every width was seen');
      expect(
        without.values.toSet(),
        shapesWithout,
        reason: 'the shapes this case says it compares (true: a table)',
      );
    });
  }

  testWidgets('the fourth tab comes into view when the keyboard reaches it: '
      '840 dp, text at 200 %', (t) async {
    await pumpConsole(
      t,
      listServer(),
      location: list,
      size: kConsoleNarrow,
      scale: 2,
    );
    // The segment, not its words: the words can be in view while the edge
    // of what is pressed is not.
    final tab = find.ancestor(
      of: find.text('Numéro partagé'),
      matching: find.byType(InkWell),
    );
    expect(tab, findsOneWidget);
    final port = find.ancestor(
      of: tab,
      matching: find.byWidgetPredicate(
        (w) =>
            w is SingleChildScrollView && w.scrollDirection == Axis.horizontal,
      ),
    );
    expect(port, findsOneWidget);
    bool whole() =>
        t.getRect(tab).left >= t.getRect(port).left - 0.5 &&
        t.getRect(tab).right <= t.getRect(port).right + 0.5;
    expect(
      whole(),
      isFalse,
      reason: 'the premise: at this size the fourth tab starts out of view',
    );

    Focus.of(t.element(find.text('Bannis'))).requestFocus();
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.pumpAndSettle();
    expect(
      Focus.of(t.element(find.text('Numéro partagé'))).hasPrimaryFocus,
      isTrue,
    );
    expect(whole(), isTrue, reason: 'in view once it has the focus');
    expect(t.takeException(), isNull);
  });

  for (final (size, scale) in [
    (kConsoleNarrow, 1.0),
    (kConsoleNarrow, 2.0),
    (const Size(1280, 1600), 1.0),
  ]) {
    final at = '${size.width.toInt()} dp × $scale×';
    testWidgets('the lookup with a result: whole, every target 48 dp and '
        'named, at $at', (t) async {
      final handle = t.ensureSemantics();
      await pumpConsole(
        t,
        lookupServer(),
        location: list,
        size: size,
        scale: scale,
      );
      await openLookup(t);
      expectWhole(t, at, find.text('Ouvrir la fiche'));
      expectEmailAddressOnItsOwnLine(t, kLongAddress, at, within: dialog());
      for (final words in [
        'Trouver un client par e-mail',
        'Adresse non vérifiée',
        'Compte de revue',
        'Compte créé le 12 nov. 2026',
        'Ouvrir la fiche',
      ]) {
        expectNoMidWordBreak(t, words, at, within: dialog());
      }
      await expectTargets(t);
      handle.dispose();
    });
  }

  testWidgets('the lookup in 360 dp at 200 %, a short window: whole, and the '
      'result is brought into view, its button included', (t) async {
    // The console's frame is not made for 360 dp: opened wide, narrowed under
    // the dialog, whose own layout is asked about.
    const small = Size(360, 780);
    // An address whose domain fits a line there: a longer domain has no seam
    // to break at.
    final server = FakeAdminServer()
      ..clientLookup = jsonResponse(
        clientLookupJson(
          emailVerified: false,
          reviewAccount: true,
          status: 'banned',
        ),
      );
    await pumpConsole(t, server, location: list, scale: 2);
    await t.tap(find.text(kFindByEmail));
    await t.pumpAndSettle();
    final handler = FlutterError.onError;
    FlutterError.onError = (_) {}; // the frame behind overflows
    t.view.physicalSize = small;
    await t.pumpAndSettle();
    FlutterError.onError = handler;

    await t.enterText(
      find.descendant(of: dialog(), matching: find.byType(TextField)),
      kClientEmail,
    );
    await t.testTextInput.receiveAction(TextInputAction.search);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    const at = '360 dp × 2×';
    expectEmailAddressOnItsOwnLine(t, kClientEmail, at, within: dialog());
    for (final words in [
      'Trouver un client par e-mail',
      'Adresse non vérifiée',
      'Compte de revue',
      'Compte créé le 12 nov. 2026',
      'Ouvrir la fiche',
      kLookupSubmit,
    ]) {
      expectNoMidWordBreak(t, words, at, within: dialog());
    }
    final result = find.descendant(
      of: dialog(),
      matching: drawnEmail(kClientEmail),
    );
    expect(result.hitTestable(), findsOneWidget);
    expect(find.text('Ouvrir la fiche').hitTestable(), findsOneWidget);
  });

  // Where the console runs: a desktop browser, whose OS Flutter Web reports
  // as the platform (compact density, shrink-wrapped targets).
  for (final platform in [TargetPlatform.macOS, TargetPlatform.windows]) {
    for (final (name, then) in <(String, Future<void> Function(WidgetTester)?)>[
      ('the list', null),
      ('the lookup, a result', openLookup),
    ]) {
      testWidgets('$name — targets on ${platform.name}', (t) async {
        final handle = t.ensureSemantics();
        debugDefaultTargetPlatformOverride = platform;
        try {
          await pumpConsole(t, lookupServer(), location: list);
          await then?.call(t);
          expect(t.takeException(), isNull);
          await expectTargets(t);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
        handle.dispose();
      });
    }
  }
}
