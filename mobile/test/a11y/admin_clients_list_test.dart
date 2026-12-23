import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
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

  /// Each contact of the list, on its first page of three.
  FakeAdminServer listServer() => FakeAdminServer()
    ..users = jsonResponse(
      clientsPage(
        total: 120,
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
          'Relais Apple',
          'Compte de revue',
          'E-mail et téléphone',
          'Actif',
          'Banni',
          'Bannis',
          kFindByEmail,
        ]) {
          expectNoMidWordBreak(t, words, at);
        }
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
