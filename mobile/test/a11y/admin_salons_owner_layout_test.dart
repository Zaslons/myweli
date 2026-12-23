import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myweli/core/utils/formatters.dart';
import 'package:myweli/screens/admin/widgets/account_lookup_dialog.dart';
import 'package:myweli/screens/admin/widgets/admin_owner_card.dart';
import 'package:myweli/screens/admin/widgets/admin_owner_contact.dart';
import 'package:myweli/widgets/common/form_dialog.dart';

import '../support/admin_clients_fixtures.dart';
import '../support/admin_console.dart';
import '../support/admin_salons_fixtures.dart';
import '../support/drawn_email.dart';
import '../support/fonts.dart';
import '_a11y.dart';

/// The owner's contact where the console draws it, at the console's widths
/// and at 200 % text (B20.1 — docs/design/admin-salons-list-owner.md §8
/// « Console » item 10; SYSTEM.md §10, §13.2, §13.3, §13.4): the Salons
/// list, a salon's page and « Trouver par e-mail » with a result — with a
/// long address, an Apple relay address and both phones.
///
/// The console lives at `expanded` (≥ 840 dp) beside a fixed 240 dp sidebar,
/// so its two points are that floor and a desktop window, at 1× and at 2×.
/// Each configuration is its own `testWidgets`: the overflow report latches
/// once per render object (`layout_test.dart`).
///
/// Per configuration, the repo's gate — **A** nothing overflowed, **B** no
/// text cut off without saying so, **D** no text clipped by a fixed height,
/// **C** the subject really rendered — and the three NAMED gates of item 10:
///
/// - **each phone**: the lines it is drawn on are read, and there is one,
///   equal to the formatted number ([expectPhoneOnOneLine]).
///   [expectNoMidWordBreak] cannot see a number on two lines — the last
///   group of this file shows it;
/// - **each address**: the drawn text found, its lines read, each break at a
///   seam ([expectEmailAddressOnItsOwnLine]);
/// - [expectNoMidWordBreak] on the words, and the tap-target and label
///   guidelines on the new buttons.
///
/// What each piece draws, case by case, is the widget tests'
/// (`test/widget/admin_owner_contact_test.dart`,
/// `admin_providers_screen_test.dart`, `admin_provider_detail_owner_test.dart`,
/// `admin_account_lookup_dialog_test.dart`); the width where a table becomes
/// blocks is swept there. This file is the picture as a whole, at the four
/// sizes a console window is asked about.
void main() {
  setUpAll(loadRealFonts);

  const list = '/admin/providers';
  const page = '/admin/providers/provider_9';

  // The fixture's made-up numbers (§6: no real person's number), as
  // `Formatters.formatPhoneNumber` writes them.
  const ownerPhone = kCaseOwnerPhone;
  const ownerShown = '+225 07 07 07 07 07';
  const salonPhone = kCaseSalonPhone;
  const salonShown = '+225 05 05 05 05 05';
  const relayPhone = kCaseRelayPhone;
  const relayShown = '+225 01 01 01 01 01';
  const reviewPhone = kCaseReviewPhone;
  const reviewShown = '+225 09 09 09 09 09';
  const lonePhone = kCaseLonePhone;
  const loneShown = '+225 03 03 03 03 03';

  const longName = kLongSalonName;

  test('the fixture’s numbers are written as the console writes them', () {
    for (final (stored, shown) in [
      (ownerPhone, ownerShown),
      (salonPhone, salonShown),
      (relayPhone, relayShown),
      (reviewPhone, reviewShown),
      (lonePhone, loneShown),
    ]) {
      expect(Formatters.formatPhoneNumber(stored), shown);
    }
  });

  /// The Salons list with every case of §2.3 that draws a contact
  /// ([ownerCaseRows]), on its first page of three.
  FakeAdminServer listServer() => FakeAdminServer()
    ..providers = jsonResponse(
      providersPage(items: ownerCaseRows(), total: 120),
    );

  /// The salon's page: its own phone, and an owner with [email] whose phone
  /// is another number.
  FakeAdminServer pageServer({
    required String email,
    bool reviewAccount = false,
  }) => FakeAdminServer()
    ..detail['provider_9'] = jsonResponse(
      salonPageValidationJson(
        owner: {
          'email': email,
          'phone': ownerPhone,
          'reviewAccount': reviewAccount,
        },
      ),
    )
    ..providerDetail['provider_9'] = jsonResponse({
      ...suspendedSalonRow(),
      'phoneNumber': salonPhone,
      'bookings': salonBookingsJson(),
      'recentAppointments': <Object>[],
    });

  /// What « Trouver par e-mail » finds ([lookupCasesJson]): a long name
  /// with its pill, a salon whose record is gone, and another access.
  FakeAdminServer lookupServer() =>
      listServer()..lookup = jsonResponse(lookupCasesJson());

  Finder dialog() => find.byType(FormDialog);

  /// The Salons list, « Trouver par e-mail », the long address, Enter.
  Future<void> openLookup(WidgetTester t) async {
    await t.tap(find.text(kFindByEmail));
    await t.pumpAndSettle();
    await t.enterText(
      find.descendant(of: dialog(), matching: find.byType(TextField)),
      kLongAddress,
    );
    await t.testTextInput.receiveAction(TextInputAction.search);
    await t.pumpAndSettle();
  }

  /// A, B, D, then C: [c] is a string only this subject draws.
  void expectWhole(WidgetTester t, String name, String at, Finder c) {
    expect(t.takeException(), isNull, reason: 'A: $name at $at');
    expectNoUndeclaredTruncation(t, context: '$name at $at');
    expectNoVerticalClip(t, context: '$name at $at');
    expect(c, findsWidgets, reason: 'C: $name at $at');
  }

  for (final size in [kConsoleNarrow, kConsoleWide]) {
    for (final scale in [1.0, 2.0]) {
      final at = '${size.width.toInt()}dp × $scale×';

      testWidgets('the Salons list — each phone on one line, each address '
          'broken only at a seam, no word broken, every target 48 dp and '
          'named — at $at', (t) async {
        final handle = t.ensureSemantics();
        await pumpConsole(
          t,
          listServer(),
          location: list,
          size: size,
          scale: scale,
        );
        expectWhole(t, 'the Salons list', at, drawnEmail(kLongAddress));

        // The table only where six columns hold all of this: a desktop
        // window at the default text size (§2.4, measured — the sweep across
        // the switch is the widget test's).
        final table = find.text('Action').evaluate().isNotEmpty;
        expect(table, size == kConsoleWide && scale == 1.0, reason: at);

        // Each phone: its drawn lines read, and there is one. The salon's
        // own differs on row 1 only (« Salon : … »), is the owner's on row
        // 2 (shown once), and stands alone on row 4.
        expectPhoneOnOneLine(t, ownerShown, at, count: 1);
        expectPhoneOnOneLine(t, salonShown, at, count: 1);
        expectPhoneOnOneLine(t, relayShown, at, count: 1);
        expectPhoneOnOneLine(t, reviewShown, at, count: 1);
        expectPhoneOnOneLine(t, loneShown, at, count: 1);
        expect(find.text(adminSalonPhoneLine(salonPhone)), findsOneWidget);
        expect(find.text(adminSalonPhoneLine(lonePhone)), findsOneWidget);
        expect(find.text(adminSalonPhoneLine(relayPhone)), findsNothing);

        // Each address: found as drawn, and each of its breaks at a seam.
        for (final address in [kLongAddress, kRelayAddress]) {
          expectEmailAddressOnItsOwnLine(t, address, at);
          if (table) {
            expect(
              linesOf(t, drawnEmail(address)).length,
              lessThanOrEqualTo(2),
              reason: '« $address » in the table at $at',
            );
          }
        }

        // The words: a value read as one, a pill's and a control's label.
        for (final words in [
          longName,
          'Salon Suspendu',
          'Propriétaire',
          kOwnerNoEmail,
          kOwnerNone,
          kOwnerMarkRelay,
          kOwnerMarkReview,
          'Lever la suspension',
          'Suspendre',
          kFindByEmail,
          'Brouillons',
        ]) {
          expectNoMidWordBreak(t, words, at);
        }

        // The new buttons, each there and named.
        expect(find.byTooltip(kCopyEmail), findsNWidgets(2));
        expect(find.byTooltip(kCopyPhone), findsOneWidget);
        expect(find.byTooltip('Précédent'), findsOneWidget);
        expect(find.byTooltip('Suivant'), findsOneWidget);
        await expectLater(t, meetsGuideline(androidTapTargetGuideline));
        await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
        handle.dispose();
      });

      for (final (which, email, review, marks) in [
        ('a long address', kLongAddress, false, <String>[]),
        (
          'an Apple relay address on the review account',
          kRelayAddress,
          true,
          [kOwnerMarkRelay, kOwnerMarkReview],
        ),
      ]) {
        testWidgets('a salon’s page, $which — both phones on one line, the '
            'address broken only at a seam, no word broken, every target '
            '48 dp and named — at $at', (t) async {
          final handle = t.ensureSemantics();
          await pumpConsole(
            t,
            pageServer(email: email, reviewAccount: review),
            location: page,
            size: size,
            scale: scale,
          );
          final card = find.byType(AdminOwnerCard);
          expectWhole(
            t,
            'a salon’s page',
            at,
            find.descendant(of: card, matching: drawnEmail(email)),
          );

          // The salon's own phone in its card, the owner's in the owner's.
          expectPhoneOnOneLine(t, salonShown, at, count: 1);
          expectPhoneOnOneLine(t, ownerShown, at, count: 1, within: card);

          expectEmailAddressOnItsOwnLine(t, email, at, within: card);

          for (final words in [
            'Salon Suspendu',
            kOwnerCardTitle,
            kOwnerCardEmail,
            ...marks,
            for (final mark in marks) kOwnerMarkMeanings[mark]!,
            'Lever la suspension',
            'Mettre en avant',
            'Marquer payé',
          ]) {
            expectNoMidWordBreak(t, words, at);
          }

          expect(find.byTooltip(kCopyEmail), findsOneWidget);
          expect(find.byTooltip(kCopyPhone), findsOneWidget);
          await expectLater(t, meetsGuideline(androidTapTargetGuideline));
          await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
          handle.dispose();
        });
      }

      testWidgets('« Trouver par e-mail » with a result — nothing cut, no '
          'word broken, every target 48 dp and named — at $at', (t) async {
        final handle = t.ensureSemantics();
        await pumpConsole(
          t,
          lookupServer(),
          location: list,
          size: size,
          scale: scale,
        );
        await openLookup(t);
        expectWhole(
          t,
          'the lookup dialog',
          at,
          find.descendant(
            of: dialog(),
            matching: find.text(kLookupOwnedSalons),
          ),
        );

        for (final words in [
          kLookupTitle,
          kLookupFieldHelp,
          'Compte créé le 12 nov. 2026',
          kLookupOwnedSalons,
          longName,
          kLookupSalonGone,
          kLookupOtherAccesses,
          'Coiffure Internationale du Plateau',
          'Collaborateur · Invitation en attente',
          kLookupClose,
        ]) {
          expectNoMidWordBreak(t, words, at, within: dialog());
        }

        // « Rechercher » and « Fermer » stay in the window, whatever the
        // result's height: the content scrolls, the buttons do not.
        final window = Offset.zero & size;
        for (final label in [kLookupSubmit, kLookupClose]) {
          final button = find.descendant(
            of: dialog(),
            matching: find.text(label),
          );
          expect(window.contains(t.getCenter(button)), isTrue, reason: label);
        }

        await expectLater(t, meetsGuideline(androidTapTargetGuideline));
        await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
        handle.dispose();
      });
    }
  }

  group('tap targets ≥ 48 × 48, each labelled, as in a desktop browser '
      '(§13.2, §13.4)', () {
    // Where the console runs: a desktop browser, whose OS Flutter Web reports
    // as the platform — compact density and shrink-wrapped targets by
    // default, which `flutter test` (Android) never renders.
    for (final platform in [TargetPlatform.macOS, TargetPlatform.windows]) {
      for (final (name, server, location, then)
          in <
            (
              String,
              FakeAdminServer Function(),
              String,
              Future<void> Function(WidgetTester)?,
            )
          >[
            ('the Salons list', listServer, list, null),
            (
              'a salon’s page',
              () => pageServer(email: kRelayAddress, reviewAccount: true),
              page,
              null,
            ),
            ('the lookup dialog, a result', lookupServer, list, openLookup),
          ]) {
        testWidgets('$name — on ${platform.name}', (t) async {
          final handle = t.ensureSemantics();
          debugDefaultTargetPlatformOverride = platform;
          try {
            await pumpConsole(t, server(), location: location);
            await then?.call(t);
            expect(t.takeException(), isNull);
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

  group('the phone gate sees what the word gate cannot (§8 item 10)', () {
    /// A number in a box too narrow for it: the engine breaks it between
    /// two pairs.
    Future<void> pumpPhone(WidgetTester t, double width) => pumpAtWidth(
      t,
      width: 360,
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: Text(ownerShown, style: AdminOwnerContact.phoneStyle),
          ),
        ),
      ),
    );

    testWidgets('a number forced onto two lines: every pair whole, so '
        '`expectNoMidWordBreak` passes — and `expectPhoneOnOneLine` fails', (
      t,
    ) async {
      await pumpPhone(t, 90);
      final lines = linesOf(t, find.text(ownerShown));
      expect(lines.length, greaterThan(1), reason: 'the scenario: $lines');
      expect(lines.join(' '), ownerShown, reason: 'broken between pairs');

      // The word gate: green on a number nobody can dial from.
      expectNoMidWordBreak(t, ownerShown, '90dp');

      expect(
        () => expectPhoneOnOneLine(t, ownerShown, '90dp'),
        throwsA(
          isA<TestFailure>().having(
            (f) => f.message,
            'message',
            contains('a phone number stays whole on one line'),
          ),
        ),
      );
    });

    testWidgets('the same number given its line passes', (t) async {
      await pumpPhone(t, 300);
      expect(linesOf(t, find.text(ownerShown)), [ownerShown]);
      expectPhoneOnOneLine(t, ownerShown, '300dp', count: 1);
    });

    testWidgets('a number after its label (« Salon : … »): the label may '
        'wrap before it, the number may not break', (t) async {
      final line = adminSalonPhoneLine(salonPhone);
      Future<void> at(double width) => pumpAtWidth(
        t,
        width: 360,
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: Text(line, style: AdminOwnerContact.phoneStyle),
            ),
          ),
        ),
      );

      await at(300);
      expect(linesOf(t, find.text(line)), [line]);
      expectPhoneOnOneLine(t, salonShown, '300dp', count: 1);

      await at(90);
      expect(
        () => expectPhoneOnOneLine(t, salonShown, '90dp'),
        throwsA(isA<TestFailure>()),
      );
    });

    testWidgets('a number that is not on screen is not a pass', (t) async {
      await pumpPhone(t, 300);
      expect(
        () => expectPhoneOnOneLine(t, salonShown, '300dp'),
        throwsA(
          isA<TestFailure>().having(
            (f) => f.message,
            'message',
            contains('is not on screen'),
          ),
        ),
      );
    });
  });
}
