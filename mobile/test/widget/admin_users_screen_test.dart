import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:myweli/core/constants/failure_messages.dart';
import 'package:myweli/core/theme/colors.dart';
import 'package:myweli/models/admin_client.dart';
import 'package:myweli/screens/admin/admin_user_detail_screen.dart';
import 'package:myweli/screens/admin/admin_users_screen.dart';
import 'package:myweli/screens/admin/widgets/admin_client_contact.dart';
import 'package:myweli/screens/admin/widgets/admin_data_table.dart';
import 'package:myweli/screens/admin/widgets/admin_list_shared.dart';
import 'package:myweli/screens/admin/widgets/admin_owner_contact.dart';
import 'package:myweli/screens/admin/widgets/admin_scaffold.dart';
import 'package:myweli/screens/admin/widgets/admin_segmented_control.dart';
import 'package:myweli/screens/admin/widgets/status_chip.dart';
import 'package:myweli/widgets/common/app_skeleton.dart';
import 'package:myweli/widgets/common/inline_feedback.dart';

import '../support/admin_clients_fixtures.dart';
import '../support/admin_console.dart';
import '../support/admin_salons_fixtures.dart';
import '../support/drawn_email.dart';
import '../support/fonts.dart';

/// The Clients list (docs/design/admin-clients-page-erase.md §2.2, §2.14,
/// §2.15, §8.5 item 6), on the console's real screens and a scripted server.
///
/// The store's rules are `test/unit/admin_users_store_test.dart`'s; the
/// lookup is `admin_client_lookup_test.dart`; the picture at the console's
/// four sizes is `test/a11y/admin_clients_list_test.dart`.
void main() {
  setUpAll(loadRealFonts);

  const path = '/admin/users';
  const phoneShown = '+225 07 00 00 00 01';
  const serverFailed = 'Une erreur est survenue. Réessayez.';

  /// A server whose list is [rows], whatever is asked. [alsoOn] and [counts]
  /// are `clientsPage`'s: each row's count of the other accounts on its
  /// number, or no count at all.
  FakeAdminServer listOf(
    List<Map<String, dynamic>> rows, {
    int? total,
    Map<String, int> alsoOn = const {},
    bool counts = true,
  }) => FakeAdminServer()
    ..users = jsonResponse(
      clientsPage(items: rows, total: total, alsoOn: alsoOn, counts: counts),
    );

  bool isList(http.Request r) => r.url.path == path;
  bool asksShared(http.Request r) => r.url.queryParameters['phone'] == 'shared';

  /// A server that narrows the list as B22.5's does: under `phone=shared`,
  /// the three accounts of one number, each on two others; otherwise those
  /// three and two more, with their counts.
  FakeAdminServer narrowing({int sharedTotal = 3, int allTotal = 5}) {
    const alsoOn = {'user_1': 2, 'user_2': 2, 'user_3': 2};
    return FakeAdminServer()
      ..respond = (r) {
        if (!isList(r)) return null;
        return jsonResponse(
          asksShared(r)
              ? clientsPage(
                  items: clientRows(3),
                  total: sharedTotal,
                  alsoOn: alsoOn,
                )
              : clientsPage(
                  items: clientRows(5),
                  total: allTotal,
                  alsoOn: alsoOn,
                ),
        );
      };
  }

  const tabShared = 'Numéro partagé';
  const olderServer = 'Le serveur ne gère pas encore cette liste.';
  int pageOf(http.Request r) => int.parse(r.url.queryParameters['page'] ?? '1');

  /// Answers each page of a list of [total] clients, 50 a page.
  FakeAdminServer paged(int Function() total) {
    final server = FakeAdminServer();
    return server
      ..respond = (r) {
        if (!isList(r)) return null;
        final first = (pageOf(r) - 1) * 50;
        return jsonResponse(
          clientsPage(
            items: clientRows((total() - first).clamp(0, 2), from: first + 1),
            total: total(),
            page: pageOf(r),
          ),
        );
      };
  }

  TextField field(WidgetTester t) =>
      t.widget<TextField>(find.byType(TextField));
  String typed(WidgetTester t) => field(t).controller!.text;
  bool fieldFocused(WidgetTester t) => field(t).focusNode!.hasPrimaryFocus;

  /// The `?q=` of the last read of the list; null when it sent none.
  String? lastSearch(FakeAdminServer server) =>
      server.to(path).last.url.queryParameters['q'];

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
  FocusNode focusOf(WidgetTester t, IconData icon) =>
      Focus.of(t.element(find.byIcon(icon)));
  Finder inTable(Finder f) =>
      find.descendant(of: find.byType(AdminDataTable), matching: f);
  Finder bar(IconData icon) =>
      find.descendant(of: find.byType(SnackBar), matching: find.byIcon(icon));

  /// What the table measures is what the one contact cell on screen draws.
  void expectMeasuredAsDrawn(WidgetTester t) {
    final contact = t.widget<AdminClientContact>(
      find.byType(AdminClientContact),
    );
    expect(
      [for (final cell in contact.cellTexts) cell.text]..sort(),
      [
        for (final drawn in t.widgetList<Text>(
          find.descendant(
            of: find.byType(AdminClientContact),
            matching: find.byType(Text),
          ),
        ))
          drawn.data!.replaceAll('\u200B', ''),
      ]..sort(),
    );
  }

  // ------------------------------------------------------------ the rows

  group('a row', () {
    testWidgets('four columns and no action: the name, the contact, the day '
        'of the sign-up in Abidjan’s time, the pill', (t) async {
      await pumpConsole(
        t,
        listOf([clientRow(createdAt: '2026-11-12T23:30:00.000Z')]),
        location: path,
      );
      expect(
        t
            .widget<AdminDataTable>(find.byType(AdminDataTable))
            .columns
            .map((c) => c.label),
        ['Client', 'E-mail et téléphone', 'Inscrit le', 'Statut'],
      );
      expect(find.text('Awa Koné'), findsOneWidget);
      expect(drawnEmail(kClientEmail), findsOneWidget);
      expect(find.text(phoneShown), findsOneWidget);
      expect(find.text('12 nov. 2026'), findsOneWidget);
      expect(find.widgetWithText(StatusChip, 'Actif'), findsOneWidget);
      expect(find.text('Bannir'), findsNothing);
      expect(find.text('Réactiver'), findsNothing);
      expect(find.text('Action'), findsNothing);
      // The proven phone and address carry no line, no mark.
      expect(find.byType(AdminOwnerMark), findsNothing);
      expect(find.text('Numéro non vérifié'), findsNothing);
    });

    testWidgets('no name: « Client sans nom », muted; banned: « Banni »; a '
        'status this build does not know: « — »', (t) async {
      await pumpConsole(
        t,
        listOf([
          clientRow(name: null, status: 'banned'),
          clientRow(id: 'user_2', name: 'Koffi', status: 'frozen'),
        ]),
        location: path,
      );
      expect(
        t.widget<Text>(find.text('Client sans nom')).style?.color,
        AppColors.textTertiary,
      );
      expect(find.widgetWithText(StatusChip, 'Banni'), findsOneWidget);
      expect(find.widgetWithText(StatusChip, '—'), findsOneWidget);
    });

    for (final (what, row, texts, absent, heard)
        in <(String, Map<String, dynamic>, List<String>, List<String>, String)>[
          (
            'an address and a proven phone',
            clientRow(),
            [phoneShown],
            ['Pas d’e-mail', 'Pas de téléphone', 'Numéro non vérifié'],
            'Client : Awa Koné. E-mail : $kClientEmail. '
                'Téléphone : $phoneShown.',
          ),
          (
            'no address',
            clientRow(email: null),
            ['Pas d’e-mail', phoneShown],
            ['Pas de téléphone'],
            'Client : Awa Koné. Pas d’e-mail. Téléphone : $phoneShown.',
          ),
          (
            'no phone',
            clientRow(phone: null, phoneVerified: false),
            ['Pas de téléphone'],
            ['Pas d’e-mail', 'Numéro non vérifié'],
            'Client : Awa Koné. E-mail : $kClientEmail. Pas de téléphone.',
          ),
          (
            'neither, and no name',
            clientRow(name: null, email: null, phone: null),
            ['Pas d’e-mail', 'Pas de téléphone'],
            [],
            'Client : Client sans nom. Pas d’e-mail. Pas de téléphone.',
          ),
          (
            'a phone nobody proved',
            clientRow(phoneVerified: false),
            [phoneShown, 'Numéro non vérifié'],
            [],
            'Client : Awa Koné. E-mail : $kClientEmail. '
                'Téléphone : $phoneShown. Numéro non vérifié.',
          ),
          (
            'both marks, and a phone nobody proved',
            clientRow(
              email: kRelayAddress,
              reviewAccount: true,
              phoneVerified: false,
            ),
            [
              phoneShown,
              'Numéro non vérifié',
              'Relais Apple',
              'Compte de revue',
            ],
            [],
            'Client : Awa Koné. E-mail : $kRelayAddress. '
                'Téléphone : $phoneShown. Relais Apple. Compte de revue. '
                'Numéro non vérifié.',
          ),
          (
            'an older server, which says none of it',
            {...clientRow(old: true), 'email': kRelayAddress},
            [phoneShown],
            ['Numéro non vérifié', 'Relais Apple', 'Compte de revue'],
            'Client : Awa Koné. E-mail : $kRelayAddress. '
                'Téléphone : $phoneShown.',
          ),
        ]) {
      testWidgets('the contact — $what', (t) async {
        final handle = t.ensureSemantics();
        // The older server's row carries no count either.
        await pumpConsole(
          t,
          listOf([row], counts: !what.startsWith('an older server')),
          location: path,
        );
        for (final text in texts) {
          expect(find.text(text), findsOneWidget, reason: text);
        }
        for (final text in absent) {
          expect(find.text(text), findsNothing, reason: text);
        }
        expect(find.bySemanticsLabel(heard), findsOneWidget);
        expect(find.textContaining('Aussi sur'), findsNothing);
        expectMeasuredAsDrawn(t);
        handle.dispose();
      });
    }

    group('under a number other client accounts carry', () {
      const one = 'Aussi sur 1\u00a0autre compte';
      const two = 'Aussi sur 2\u00a0autres comptes';
      const heardOne = 'Ce numéro figure aussi sur 1\u00a0autre compte client.';
      const heardTwo =
          'Ce numéro figure aussi sur 2\u00a0autres comptes clients.';

      for (final (what, row, others, texts, absent, heard)
          in <
            (
              String,
              Map<String, dynamic>,
              int,
              List<String>,
              List<String>,
              String,
            )
          >[
            (
              'one other, a number nobody proved',
              clientRow(phoneVerified: false),
              1,
              [phoneShown, 'Numéro non vérifié', one],
              [two],
              'Client : Awa Koné. E-mail : $kClientEmail. '
                  'Téléphone : $phoneShown. Numéro non vérifié. $heardOne',
            ),
            (
              'several, a proven number: the line without « Numéro non '
                  'vérifié »',
              clientRow(),
              2,
              [phoneShown, two],
              ['Numéro non vérifié', one],
              'Client : Awa Koné. E-mail : $kClientEmail. '
                  'Téléphone : $phoneShown. $heardTwo',
            ),
            (
              'both marks and a number nobody proved: said last',
              clientRow(
                email: kRelayAddress,
                reviewAccount: true,
                phoneVerified: false,
              ),
              2,
              [
                phoneShown,
                'Numéro non vérifié',
                two,
                'Relais Apple',
                'Compte de revue',
              ],
              [one],
              'Client : Awa Koné. E-mail : $kRelayAddress. '
                  'Téléphone : $phoneShown. Relais Apple. Compte de revue. '
                  'Numéro non vérifié. $heardTwo',
            ),
            (
              'no address: beside the button that copies the number',
              clientRow(email: null),
              1,
              ['Pas d’e-mail', phoneShown, one],
              [two],
              'Client : Awa Koné. Pas d’e-mail. Téléphone : $phoneShown. '
                  '$heardOne',
            ),
          ]) {
        testWidgets(what, (t) async {
          final handle = t.ensureSemantics();
          await pumpConsole(
            t,
            listOf([row], alsoOn: {'user_1': others}),
            location: path,
          );
          for (final text in texts) {
            expect(find.text(text), findsOneWidget, reason: text);
          }
          for (final text in absent) {
            expect(find.text(text), findsNothing, reason: text);
          }
          // Drawn in this order, top to bottom.
          final tops = [
            for (final text in texts) t.getTopLeft(find.text(text)).dy,
          ];
          expect(tops, [...tops]..sort(), reason: 'the order drawn');
          // One sentence, the page's last, and no full stop twice.
          final said = t.getSemantics(find.bySemanticsLabel(heard));
          expect(said.label, isNot(contains('..')));
          // Words, not a control: the sentence is no button and takes no
          // focus. A press handler under it is not seen from here: « pressed
          // on the line… », below, holds that.
          final data = said.getSemanticsData();
          expect(data.flagsCollection.isButton, isFalse);
          expect(data.hasAction(SemanticsAction.tap), isFalse);
          expect(
            data.flagsCollection.isFocused,
            Tristate.none,
            reason: 'no stop of its own: it cannot take the focus',
          );
          expectMeasuredAsDrawn(t);
          handle.dispose();
        });
      }

      testWidgets('in the grey of « Numéro non vérifié », with no colour, no '
          'icon and no pill of its own', (t) async {
        await pumpConsole(
          t,
          listOf([clientRow(phoneVerified: false)], alsoOn: {'user_1': 2}),
          location: path,
        );
        final mark = t.widget<Text>(find.text(two));
        final unproven = t.widget<Text>(find.text('Numéro non vérifié'));
        expect(mark.style, unproven.style);
        expect(mark.style, AdminOwnerContact.mutedStyle);
        expect(mark.style?.color, AppColors.textTertiary);
        expect(find.byType(AdminOwnerMark), findsNothing);
        expect(
          find.descendant(
            of: find.byType(AdminClientContact),
            matching: find.byType(Icon),
          ),
          findsOneWidget,
          reason: 'the copy button’s, and no other',
        );
      });

      for (final (what, server) in <(String, FakeAdminServer Function())>[
        ('a count of 0', () => listOf([clientRow(phoneVerified: false)])),
        (
          'a server that sends none',
          () => listOf([clientRow(phoneVerified: false)], counts: false),
        ),
        (
          'what is not a count',
          () => listOf([
            {...clientRow(phoneVerified: false), 'phoneAlsoOn': '2'},
          ]),
        ),
        (
          'no number, whatever the count',
          () => listOf(
            [clientRow(phone: null, phoneVerified: false)],
            alsoOn: {'user_1': 2},
          ),
        ),
        (
          'a blank number, whatever the count',
          () => listOf(
            [clientRow(phone: '  ', phoneVerified: false)],
            alsoOn: {'user_1': 2},
          ),
        ),
      ]) {
        testWidgets('nothing more — $what', (t) async {
          final handle = t.ensureSemantics();
          await pumpConsole(t, server(), location: path);
          expect(find.text('Awa Koné'), findsOneWidget, reason: 'the row');
          expect(find.textContaining('Aussi sur'), findsNothing);
          expect(find.bySemanticsLabel(RegExp('figure aussi')), findsNothing);
          expectMeasuredAsDrawn(t);
          handle.dispose();
        });
      }

      testWidgets('each row its own count, under each of the four tabs: a '
          'row of « Actifs » or of « Bannis » carries its line too', (t) async {
        await pumpConsole(t, narrowing(), location: path);
        for (final (tab, rows) in [
          ('Tous', 5),
          ('Actifs', 5),
          ('Bannis', 5),
          (tabShared, 3),
        ]) {
          await t.tap(find.text(tab));
          await t.pumpAndSettle();
          expect(
            t
                .widget<AdminSegmentedControl>(
                  find.byType(AdminSegmentedControl),
                )
                .selected,
            ['Tous', 'Actifs', 'Bannis', tabShared].indexOf(tab),
            reason: tab,
          );
          expect(find.text(two), findsNWidgets(3), reason: tab);
          final marked = [
            for (final contact in t.widgetList<AdminClientContact>(
              find.byType(AdminClientContact),
            ))
              (contact.client.id, contact.phoneAlsoOn),
          ];
          expect(marked, [
            ('user_1', 2),
            ('user_2', 2),
            ('user_3', 2),
            if (rows == 5) ...[('user_4', 0), ('user_5', 0)],
          ], reason: tab);
        }
      });

      for (final (shape, size, scale) in [
        ('the table', const Size(1400, 900), 1.0),
        ('blocks', kConsoleNarrow, 2.0),
      ]) {
        testWidgets('pressed on the line, the row opens the client’s page: '
            'the line takes no press of its own — $shape', (t) async {
          final server = listOf(
            [clientRow(phoneVerified: false)],
            alsoOn: {'user_1': 2},
          );
          await pumpConsole(
            t,
            server,
            location: path,
            size: size,
            scale: scale,
          );
          expect(
            inTable(find.text('Statut')),
            shape == 'the table' ? findsOneWidget : findsNothing,
            reason: 'the scenario: $shape',
          );
          await t.ensureVisible(find.text(two));
          await t.pumpAndSettle();
          await t.tap(find.text(two));
          await t.pumpAndSettle();
          expect(find.byType(AdminUserDetailScreen), findsOneWidget);
          expect(openPages(t), [path, '/admin/users/user_1']);
          expect(server.to('/admin/users/user_1'), hasLength(1));
        });
      }
    });

    testWidgets('it opens the client’s page wherever it is pressed: the '
        'name, the day, the pill, the contact', (t) async {
      final server = FakeAdminServer();
      await pumpConsole(t, server, location: path);
      for (final (i, at) in [
        find.text('Awa Koné'),
        find.text('12 nov. 2026'),
        find.widgetWithText(StatusChip, 'Actif'),
        drawnEmail(kClientEmail),
      ].indexed) {
        await t.tap(at);
        await t.pumpAndSettle();
        expect(find.byType(AdminUserDetailScreen), findsOneWidget);
        expect(openPages(t), [path, '/admin/users/user_1']);
        expect(server.to('/admin/users/user_1'), hasLength(i + 1));
        await t.tap(find.byTooltip('Retour'));
        await t.pumpAndSettle();
      }
    });

    testWidgets('its copy button copies the RAW address, says « E-mail '
        'copié », and stays on the list', (t) async {
      final clipboard = mockClipboard(t);
      final server = listOf([clientRow(email: kLongAddress)]);
      await pumpConsole(t, server, location: path);
      expect(find.byType(AdminCopyButton), findsOneWidget);
      await t.tap(find.byTooltip('Copier l’e-mail'));
      await t.pump();
      await t.pump();
      expect(clipboard.writes, [kLongAddress]);
      expect(find.text('E-mail copié'), findsOneWidget);
      expect(bar(Icons.check_circle_outline), findsOneWidget);
      expect(openPages(t), [path]);
      expect(server.to('/admin/users/user_1'), isEmpty);
      await t.pumpAndSettle();
    });

    testWidgets('no address: the phone as stored, « Numéro copié »; a '
        'refused write: « La copie a échoué. Réessayez. », an error', (
      t,
    ) async {
      final clipboard = mockClipboard(t);
      await pumpConsole(t, listOf([clientRow(email: null)]), location: path);
      await t.tap(find.byTooltip('Copier le numéro'));
      await t.pump();
      await t.pump();
      expect(clipboard.writes, ['+2250700000001']);
      expect(find.text('Numéro copié'), findsOneWidget);
      await t.pumpAndSettle();

      clipboard.refuse = true;
      await t.tap(find.byTooltip('Copier le numéro'));
      await t.pumpAndSettle();
      expect(find.text('La copie a échoué. Réessayez.'), findsOneWidget);
      expect(bar(Icons.error_outline), findsOneWidget);
      expect(openPages(t), [path]);
    });

    testWidgets('nothing to copy: no button', (t) async {
      await pumpConsole(
        t,
        listOf([clientRow(email: null, phone: null)]),
        location: path,
      );
      expect(find.byType(AdminClientContact), findsOneWidget);
      expect(find.byType(AdminCopyButton), findsNothing);
    });
  });

  group('what a screen reader hears of a row', () {
    for (final (shape, size) in [
      ('the table', const Size(1400, 900)),
      ('the blocks', kConsoleNarrow),
    ]) {
      testWidgets('$shape: one button named by the name, the day and the '
          'status; the contact and its button apart; nothing twice', (t) async {
        final handle = t.ensureSemantics();
        await pumpConsole(t, listOf([clientRow()]), location: path, size: size);
        expect(
          inTable(find.text('Statut')).evaluate().isNotEmpty,
          size != kConsoleNarrow,
          reason: 'the shape',
        );

        final row = t
            .getSemantics(
              find.bySemanticsLabel(
                'Awa Koné. Inscrit le 12 nov. 2026. Actif.',
              ),
            )
            .getSemanticsData();
        expect(row.label, 'Awa Koné. Inscrit le 12 nov. 2026. Actif.');
        expect(row.flagsCollection.isButton, isTrue);
        expect(row.hasAction(SemanticsAction.tap), isTrue);

        expect(find.bySemanticsLabel(RegExp('Awa Koné')), findsNWidgets(2));
        expect(find.bySemanticsLabel(RegExp(kClientEmail)), findsOneWidget);
        expect(find.bySemanticsLabel(RegExp('12 nov')), findsOneWidget);
        expect(
          find.bySemanticsLabel(
            'Client : Awa Koné. E-mail : $kClientEmail. '
            'Téléphone : $phoneShown.',
          ),
          findsOneWidget,
        );
        final copy = t
            .getSemantics(find.byTooltip('Copier l’e-mail'))
            .getSemanticsData();
        expect(copy.flagsCollection.isButton, isTrue);

        t.semantics.tap(
          find.semantics.byLabel('Awa Koné. Inscrit le 12 nov. 2026. Actif.'),
        );
        await t.pumpAndSettle();
        expect(find.byType(AdminUserDetailScreen), findsOneWidget);
        handle.dispose();
      });
    }

    testWidgets('no name, no day and a status this build does not know: '
        'only what is known is said', (t) async {
      final handle = t.ensureSemantics();
      await pumpConsole(
        t,
        listOf([
          {...clientRow(old: true, name: null), 'status': 'frozen'},
        ]),
        location: path,
      );
      expect(find.bySemanticsLabel('Client sans nom.'), findsOneWidget);
      handle.dispose();
    });
  });

  // ---------------------------------------------------- table and blocks

  testWidgets('blocks: « Client » above, the name and the pill on the first '
      'line, then the contact, then « Inscrit le »', (t) async {
    await pumpConsole(
      t,
      FakeAdminServer(),
      location: path,
      size: kConsoleNarrow,
    );
    expect(inTable(find.text('Statut')), findsNothing);
    final name = t.getRect(find.text('Awa Koné'));
    final pill = t.getRect(find.widgetWithText(StatusChip, 'Actif'));
    expect(pill.center.dy, closeTo(name.center.dy, 1));
    final tops = [
      t.getTopLeft(inTable(find.text('Client'))).dy,
      name.top,
      t.getTopLeft(find.text('E-mail et téléphone')).dy,
      t.getTopLeft(drawnEmail(kClientEmail)).dy,
      t.getTopLeft(find.text(phoneShown)).dy,
      t.getTopLeft(find.text('Inscrit le')).dy,
    ];
    expect(tops, [...tops]..sort());
    expect(find.text('12 nov. 2026'), findsOneWidget);
  });

  // ------------------------------------------------------------ the tabs

  group('the tabs', () {
    testWidgets('« Tous · Actifs · Bannis · Numéro partagé », each by what '
        'it asks, at page 1, with the search kept', (t) async {
      final server = narrowing(allTotal: 120);
      await pumpConsole(t, server, location: path);
      expect(
        t
            .widget<AdminSegmentedControl>(find.byType(AdminSegmentedControl))
            .labels,
        ['Tous', 'Actifs', 'Bannis', tabShared],
      );
      await submit(t, 'awa');
      await t.tap(find.byTooltip('Suivant'));
      await t.pumpAndSettle();
      for (final (label, asks) in <(String, Map<String, String>)>[
        ('Bannis', {'status': 'banned'}),
        (tabShared, {'phone': 'shared'}),
        ('Actifs', {'status': 'active'}),
        (tabShared, {'phone': 'shared'}),
        ('Tous', {}),
      ]) {
        await t.tap(find.text(label));
        await t.pumpAndSettle();
        expect(server.to(path).last.url.queryParameters, {
          'page': '1',
          'pageSize': '50',
          'q': 'awa',
          ...asks,
        }, reason: label);
        expect(typed(t), 'awa', reason: label);
        expect(
          t
              .widget<AdminSegmentedControl>(find.byType(AdminSegmentedControl))
              .selected,
          ['Tous', 'Actifs', 'Bannis', tabShared].indexOf(label),
          reason: label,
        );
      }
    });

    testWidgets('« Numéro partagé »: the shared accounts and no other, the '
        'status pill of each, its own count under the table, and no count on '
        'the tab', (t) async {
      final server = FakeAdminServer()
        ..respond = (r) {
          if (!isList(r)) return null;
          return jsonResponse(
            asksShared(r)
                ? clientsPage(
                    items: [
                      clientRow(name: 'La Première'),
                      clientRow(
                        id: 'user_2',
                        name: 'Le Banni',
                        status: 'banned',
                      ),
                      clientRow(id: 'user_3', name: 'La Troisième'),
                    ],
                    alsoOn: {'user_1': 2, 'user_2': 2, 'user_3': 2},
                  )
                : clientsPage(items: clientRows(5), total: 11),
          );
        };
      await pumpConsole(t, server, location: path);
      expect(find.text('11\u00a0clients'), findsOneWidget);
      await t.tap(find.text(tabShared));
      await t.pumpAndSettle();
      expect(find.byType(AdminClientContact), findsNWidgets(3));
      expect(find.text('Aussi sur 2\u00a0autres comptes'), findsNWidgets(3));
      expect(find.widgetWithText(StatusChip, 'Banni'), findsOneWidget);
      expect(find.widgetWithText(StatusChip, 'Actif'), findsNWidgets(2));
      expect(find.text('3\u00a0clients'), findsOneWidget);
      expect(find.text('11\u00a0clients'), findsNothing);
      expect(find.text(tabShared), findsOneWidget);
      expect(find.textContaining(RegExp(r'Numéro partagé.*\d')), findsNothing);
      expect(find.text(olderServer), findsNothing);
    });

    testWidgets('another tab: the rows leave at once for the skeleton, and '
        'what was typed and not sent is dropped — what was said of it '
        'too', (t) async {
      final server = FakeAdminServer();
      await pumpConsole(t, server, location: path);
      await submit(t, 'awa');
      await submit(t, kClientEmail);
      expect(typed(t), kClientEmail);
      final gate = Completer<void>();
      server.hold(path, gate.future);
      await t.tap(find.text('Bannis'));
      await t.pump();
      await t.pump();
      expect(find.text('Awa Koné'), findsNothing);
      expect(find.byType(AppSkeleton), findsOneWidget);
      expect(find.textContaining('Aucun client'), findsNothing);
      expect(typed(t), 'awa');
      expect(find.textContaining('Pour chercher une adresse'), findsNothing);
      gate.complete();
      await t.pumpAndSettle();
    });

    testWidgets('a tab’s late answer does not overwrite the next one’s', (
      t,
    ) async {
      final server = FakeAdminServer()
        ..respond = (r) => switch (r.url.queryParameters['status']) {
          'banned' => jsonResponse(
            clientsPage(items: [clientRow(name: 'La Bannie')]),
          ),
          'active' => jsonResponse(
            clientsPage(items: [clientRow(name: 'L’Active')], total: 7),
          ),
          _ => null,
        };
      await pumpConsole(t, server, location: path);
      final late = Completer<void>();
      server.holdWhere(
        (r) => r.url.queryParameters['status'] == 'banned',
        late.future,
      );
      await t.tap(find.text('Bannis'));
      await t.pump();
      await t.tap(find.text('Actifs'));
      await t.pumpAndSettle();
      late.complete();
      await t.pumpAndSettle();
      expect(find.text('L’Active'), findsOneWidget);
      expect(find.text('La Bannie'), findsNothing);
      expect(find.text('7\u00a0clients'), findsOneWidget);
    });

    testWidgets('« Trouver par e-mail » at the end of their line; under them '
        'at 840 dp × 2×', (t) async {
      await pumpConsole(t, FakeAdminServer(), location: path);
      final button = find.widgetWithText(OutlinedButton, 'Trouver par e-mail');
      final tabs = find.byType(AdminSegmentedControl);
      final table = t.getRect(find.byType(AdminDataTable));
      expect(t.getRect(button).right, table.right);
      expect(
        t.getRect(button).center.dy,
        closeTo(t.getRect(tabs).center.dy, 1),
      );

      await pumpConsole(
        t,
        FakeAdminServer(),
        location: path,
        size: kConsoleNarrow,
        scale: 2,
      );
      expect(
        t.getRect(button).top,
        greaterThanOrEqualTo(t.getRect(tabs).bottom),
      );
      expect(t.takeException(), isNull);
    });
  });

  // ---------------------------------------------------------- the search

  group('the search', () {
    testWidgets('the hint is unchanged, and Enter applies, at page 1', (
      t,
    ) async {
      final server = paged(() => 120);
      await pumpConsole(t, server, location: path);
      expect(field(t).decoration!.hintText, 'Nom ou téléphone…');
      expect(typed(t), '');
      expect(find.byTooltip('Effacer la recherche'), findsNothing);
      await t.tap(find.byTooltip('Suivant'));
      await t.pumpAndSettle();

      await submit(t, ' mariam ');
      expect(lastSearch(server), 'mariam');
      expect(pageOf(server.to(path).last), 1);
      expect(typed(t), 'mariam');
    });

    testWidgets('« Rechercher un client » to a screen reader, kept when the '
        'field holds a search — and the search with spaces around it shows '
        'the search again', (t) async {
      final handle = t.ensureSemantics();
      final server = FakeAdminServer();
      await pumpConsole(t, server, location: path);
      final empty = t.getSemantics(find.byType(TextField));
      expect(empty.label, startsWith('Rechercher un client'));
      expect(empty.label, contains('Nom ou téléphone…'));

      await submit(t, 'mariam');
      final filled = t.getSemantics(find.byType(TextField));
      expect(filled.label, 'Rechercher un client');
      expect(filled.value, 'mariam');
      expect(filled.getSemanticsData().flagsCollection.isTextField, isTrue);

      await submit(t, ' mariam  ');
      expect(typed(t), 'mariam');
      handle.dispose();
    });

    testWidgets('it shows its query after leaving the page and coming back', (
      t,
    ) async {
      final server = FakeAdminServer();
      await pumpConsole(t, server, location: path);
      await submit(t, 'mariam');

      await go(t, '/admin/audit');
      expect(find.byType(TextField), findsNothing);
      await go(t, path);
      expect(
        lastSearch(server),
        'mariam',
        reason: 'the list is still filtered',
      );
      expect(typed(t), 'mariam', reason: 'and the box says so');
    });

    testWidgets('its clear button — 48 dp — empties it, reloads at once with '
        'no search, and the focus is in the field', (t) async {
      final server = FakeAdminServer();
      await pumpConsole(t, server, location: path);
      await submit(t, 'mariam');
      expect(fieldFocused(t), isFalse);
      final before = server.to(path).length;

      final clear = find.byTooltip('Effacer la recherche');
      expect(clear, findsOneWidget);
      expect(t.getSize(clear).width, greaterThanOrEqualTo(48));
      expect(t.getSize(clear).height, greaterThanOrEqualTo(48));
      await t.tap(clear);
      await t.pumpAndSettle();

      expect(typed(t), '');
      expect(server.to(path), hasLength(before + 1));
      expect(lastSearch(server), isNull);
      expect(fieldFocused(t), isTrue);
      expect(find.byTooltip('Effacer la recherche'), findsNothing);
    });

    testWidgets('an « @ » sends nothing: the list stays, the field keeps the '
        'text and the focus, and the sentence under it names the other box; '
        'it leaves with the « @ », and never appears while typing', (t) async {
      final handle = t.ensureSemantics();
      final server = FakeAdminServer();
      await pumpConsole(t, server, location: path);
      final before = server.to(path).length;
      const sentence =
          'Pour chercher une adresse e-mail, utilisez '
          '« Trouver par e-mail ».';

      await t.enterText(find.byType(TextField), 'mariam@example.com');
      await t.pump();
      expect(find.text(sentence), findsNothing, reason: 'while typing');

      await submit(t, 'mariam@example.com');
      expect(server.to(path), hasLength(before));
      expect(server.uris.where((u) => '$u'.contains('mariam')), isEmpty);
      expect(find.text('Awa Koné'), findsOneWidget);
      expect(typed(t), 'mariam@example.com');
      expect(fieldFocused(t), isTrue);
      expect(find.text(sentence), findsOneWidget);
      expect(
        t
            .getSemantics(find.text(sentence))
            .getSemanticsData()
            .flagsCollection
            .isLiveRegion,
        isTrue,
      );

      await t.enterText(find.byType(TextField), 'mariam@');
      await t.pump();
      expect(find.text(sentence), findsOneWidget);
      await t.enterText(find.byType(TextField), 'mariam');
      await t.pump();
      expect(find.text(sentence), findsNothing);
      expect(server.to(path), hasLength(before));
      handle.dispose();
    });
  });

  // ---------------------------------------------------- count and pager

  group('the count and the pager', () {
    testWidgets('« 120 clients », « Page 1 »; « Suivant », « Précédent »; '
        'one is « 1 client »', (t) async {
      final server = paged(() => 120);
      await pumpConsole(t, server, location: path);
      expect(find.text('120\u00a0clients'), findsOneWidget);
      expect(find.text('Page 1'), findsOneWidget);
      expect(iconButton(t, Icons.chevron_left).onPressed, isNull);
      await t.tap(find.byTooltip('Suivant'));
      await t.pumpAndSettle();
      expect(find.text('Page 2'), findsOneWidget);
      expect(find.text('Client 51'), findsOneWidget);
      await t.tap(find.byTooltip('Précédent'));
      await t.pumpAndSettle();
      expect(find.text('Client 1'), findsOneWidget);

      await pumpConsole(t, listOf([clientRow()]), location: path);
      expect(find.text('1\u00a0client'), findsOneWidget);
    });

    testWidgets('while a page loads: the line stays, both buttons are '
        'disabled, and the focus stays on the « Suivant » pressed', (t) async {
      final server = paged(() => 120);
      await pumpConsole(t, server, location: path);
      final gate = Completer<void>();
      server.holdWhere((r) => isList(r) && pageOf(r) == 2, gate.future);
      final next = focusOf(t, Icons.chevron_right)..requestFocus();
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pump();
      await t.pump();
      expect(find.byType(AppSkeleton), findsOneWidget);
      expect(find.text('120\u00a0clients'), findsOneWidget);
      expect(iconButton(t, Icons.chevron_left).onPressed, isNull);
      expect(iconButton(t, Icons.chevron_right).onPressed, isNull);
      expect(next.hasPrimaryFocus, isTrue);
      gate.complete();
      await t.pumpAndSettle();
      expect(find.text('Client 51'), findsOneWidget);
      expect(next.hasPrimaryFocus, isTrue);
    });

    testWidgets('a page past the last: the last that exists is read and '
        'shown', (t) async {
      var total = 51;
      final server = paged(() => total);
      await pumpConsole(t, server, location: path);
      await t.tap(find.byTooltip('Suivant'));
      await t.pumpAndSettle();
      expect(find.text('Client 51'), findsOneWidget);
      total = 50;
      await t.tap(find.byTooltip('Rafraîchir'));
      await t.pumpAndSettle();
      expect(server.to(path).map(pageOf), [1, 2, 2, 1]);
      expect(find.text('Page 1'), findsOneWidget);
      expect(find.text('Client 1'), findsOneWidget);
      expect(find.text('Aucun client'), findsNothing);
    });

    testWidgets('hidden before the first answer, and with nothing to '
        'count', (t) async {
      final server = listOf([]);
      final gate = Completer<void>();
      server.hold(path, gate.future);
      await pumpConsole(t, server, location: path, settle: false);
      await t.pump();
      expect(find.byTooltip('Suivant'), findsNothing);
      gate.complete();
      await t.pumpAndSettle();
      expect(find.byTooltip('Suivant'), findsNothing);
    });
  });

  // ---------------------------------------------------------- the states

  group('the states', () {
    testWidgets('nothing asked, then asked: the skeleton, never « Aucun '
        'client »', (t) async {
      final server = listOf([]);
      final gate = Completer<void>();
      server.hold(path, gate.future);
      await pumpConsole(t, server, location: path, settle: false);
      expect(find.byType(AppSkeleton), findsOneWidget);
      expect(find.text('Aucun client'), findsNothing);
      await t.pump();
      await t.pump();
      expect(find.byType(AppSkeleton), findsOneWidget);
      gate.complete();
      await t.pumpAndSettle();
      expect(find.text('Aucun client'), findsOneWidget);
    });

    const emptySentences = [
      'Aucun client n’est encore inscrit.',
      'Aucun numéro ne figure sur plusieurs comptes clients.',
    ];
    for (final (tab, title, sentence) in [
      ('Tous', 'Aucun client', emptySentences[0]),
      ('Actifs', 'Aucun client actif', null),
      ('Bannis', 'Aucun client banni', null),
      (tabShared, 'Aucun numéro partagé', emptySentences[1]),
    ]) {
      testWidgets('empty, « $tab »: « $title », no button', (t) async {
        await pumpConsole(t, listOf([]), location: path);
        await t.tap(find.text(tab));
        await t.pumpAndSettle();
        // The icon, the title, and the tab's own sentence if it has one.
        expect(find.text(title), findsOneWidget);
        for (final other in emptySentences) {
          expect(
            find.text(other),
            other == sentence ? findsOneWidget : findsNothing,
            reason: other,
          );
        }
        expect(find.textContaining('filtre'), findsNothing);
        expect(find.text('Effacer la recherche'), findsNothing);
        expect(find.text(olderServer), findsNothing);
        expect(find.text('Chargement impossible'), findsNothing);
      });
    }

    testWidgets('« Numéro partagé » searched and empty: « Aucun résultat », '
        'as on the other tabs, never « Aucun numéro partagé »', (t) async {
      await pumpConsole(t, listOf([]), location: path);
      await t.tap(find.text(tabShared));
      await t.pumpAndSettle();
      await submit(t, 'zoé');
      expect(find.text('Aucun résultat'), findsOneWidget);
      expect(
        find.text('Aucun client ne correspond à « zoé ».'),
        findsOneWidget,
      );
      expect(find.text('Aucun numéro partagé'), findsNothing);
      expect(find.text(emptySentences[1]), findsNothing);
    });

    group('« Numéro partagé » on a server that does not narrow the list', () {
      /// Every client under the fourth tab, as a server from before the
      /// filter answers; [counts] false as one from before the count too.
      FakeAdminServer older({bool counts = true}) => FakeAdminServer()
        ..users = jsonResponse(
          clientsPage(items: clientRows(5), total: 11, counts: counts),
        );

      void expectSaid(WidgetTester t, String reason) {
        expect(find.text(olderServer), findsOneWidget, reason: reason);
        expect(find.text('Chargement impossible'), findsOneWidget);
        expect(find.byType(AdminClientContact), findsNothing, reason: reason);
        expect(find.textContaining('Client '), findsNothing, reason: reason);
        // Neither « 11 clients » nor a page to turn stays under the sentence.
        expect(find.textContaining('clients'), findsNothing, reason: reason);
        expect(find.textContaining('Page'), findsNothing, reason: reason);
        expect(find.byTooltip('Suivant'), findsNothing, reason: reason);
        expect(find.text(kListNotRefreshed), findsNothing, reason: reason);
        expect(find.byType(InlineFeedback), findsNothing, reason: reason);
        // Said aloud as it appears: rows may have just left for it, away
        // from what asked for the read. With « Chargement impossible ».
        final said = t.getSemantics(find.text(olderServer)).getSemanticsData();
        expect(said.flagsCollection.isLiveRegion, isTrue, reason: reason);
        expect(said.label, contains('Chargement impossible'), reason: reason);
        expect(said.hasAction(SemanticsAction.tap), isFalse, reason: reason);
      }

      for (final counts in [true, false]) {
        testWidgets(
          'choosing the tab, the rows ${counts ? 'at 0' : 'with no '
                    'count'}: the sentence where a load’s failure goes, no row, no '
          'count, no pager',
          (t) async {
            final handle = t.ensureSemantics();
            await pumpConsole(t, older(counts: counts), location: path);
            expect(find.text('11\u00a0clients'), findsOneWidget);
            await t.tap(find.text(tabShared));
            await t.pumpAndSettle();
            expectSaid(t, 'the tab chosen');
            // The three other tabs still list.
            await t.tap(find.text('Tous'));
            await t.pumpAndSettle();
            expect(find.text(olderServer), findsNothing);
            expect(find.byType(AdminClientContact), findsNWidgets(5));
            handle.dispose();
          },
        );
      }

      testWidgets('« Rafraîchir » over the right rows, answered by an older '
          'server: the rows leave, and « Liste mise à jour » is not '
          'said', (t) async {
        final handle = t.ensureSemantics();
        final server = narrowing();
        await pumpConsole(t, server, location: path);
        await t.tap(find.text(tabShared));
        await t.pumpAndSettle();
        expect(find.byType(AdminClientContact), findsNWidgets(3));
        expect(find.text('3\u00a0clients'), findsOneWidget);

        server.respond = null;
        server.users = jsonResponse(
          clientsPage(items: clientRows(5), total: 11),
        );
        await t.tap(find.byTooltip('Rafraîchir'));
        await t.pumpAndSettle();
        expectSaid(t, 'after « Rafraîchir »');
        expect(find.byType(SnackBar), findsNothing);
        expect(find.text(kListRefreshed), findsNothing);
        handle.dispose();
      });

      testWidgets('coming back from a client’s page to an older server: the '
          'rows leave too', (t) async {
        final handle = t.ensureSemantics();
        final server = narrowing();
        await pumpConsole(t, server, location: path);
        await t.tap(find.text(tabShared));
        await t.pumpAndSettle();
        await t.tap(find.text('Client 1'));
        await t.pumpAndSettle();
        expect(find.byType(AdminUserDetailScreen), findsOneWidget);

        server.respond = null;
        server.users = jsonResponse(
          clientsPage(items: clientRows(5), total: 11),
        );
        final reads = server.to(path).length;
        await t.tap(find.byTooltip('Retour'));
        await t.pumpAndSettle();
        expect(find.byType(AdminUserDetailScreen), findsNothing);
        expect(server.to(path), hasLength(reads + 1), reason: 'read again');
        expectSaid(t, 'back from a page');
        handle.dispose();
      });

      testWidgets('« Réessayer » asks again, with the focus on '
          '« Rafraîchir »; a server that narrows is then listed', (t) async {
        final handle = t.ensureSemantics();
        final server = older();
        await pumpConsole(t, server, location: path);
        await t.tap(find.text(tabShared));
        await t.pumpAndSettle();
        expectSaid(t, 'the scenario');

        final asked = server.to(path).length;
        server.users = jsonResponse(
          clientsPage(
            items: clientRows(3),
            alsoOn: {'user_1': 2, 'user_2': 2, 'user_3': 2},
          ),
        );
        await t.tap(find.text('Réessayer'));
        await t.pumpAndSettle();
        expect(server.to(path), hasLength(asked + 1));
        expect(server.to(path).last.url.queryParameters, {
          'page': '1',
          'pageSize': '50',
          'phone': 'shared',
        });
        expect(focusOf(t, Icons.refresh).hasPrimaryFocus, isTrue);
        expect(find.text(olderServer), findsNothing);
        expect(find.byType(AdminClientContact), findsNWidgets(3));
        expect(find.text('3\u00a0clients'), findsOneWidget);
        handle.dispose();
      });
    });

    testWidgets('a search that finds nothing, on any tab: « Aucun '
        'résultat », announced; « Effacer la recherche » reads the whole '
        'list and gives the field the focus', (t) async {
      final handle = t.ensureSemantics();
      final server = listOf([]);
      await pumpConsole(t, server, location: path);
      await t.tap(find.text('Bannis'));
      await t.pumpAndSettle();
      await submit(t, ' zoé ');
      expect(find.text('Aucun résultat'), findsOneWidget);
      expect(
        find.text('Aucun client ne correspond à « zoé ».'),
        findsOneWidget,
      );
      final said = t
          .getSemantics(find.text('Aucun résultat'))
          .getSemanticsData();
      expect(said.flagsCollection.isLiveRegion, isTrue);
      expect(said.label, contains('« zoé »'));
      expect(said.hasAction(SemanticsAction.tap), isFalse);

      await t.tap(find.widgetWithText(ElevatedButton, 'Effacer la recherche'));
      await t.pumpAndSettle();
      expect(lastSearch(server), isNull);
      expect(typed(t), '');
      expect(fieldFocused(t), isTrue);
      expect(find.text('Aucun client banni'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('the first read fails: « Chargement impossible », the cause, '
        '« Réessayer », which gives the focus to « Rafraîchir »', (t) async {
      final handle = t.ensureSemantics();
      final server = FakeAdminServer()..unreachable.add(path);
      await pumpConsole(t, server, location: path);
      expect(find.text('Chargement impossible'), findsOneWidget);
      expect(find.text(kNoConnectionMessage), findsOneWidget);
      expect(
        t
            .getSemantics(find.text(kNoConnectionMessage))
            .getSemanticsData()
            .flagsCollection
            .isLiveRegion,
        isFalse,
        reason: 'an ordinary load’s failure is not announced, as before',
      );
      server.unreachable.clear();
      final gate = Completer<void>();
      server.hold(path, gate.future);
      await t.tap(find.text('Réessayer'));
      await t.pump();
      await t.pump();
      expect(focusOf(t, Icons.refresh).hasPrimaryFocus, isTrue);
      gate.complete();
      await t.pumpAndSettle();
      expect(find.text('Awa Koné'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      handle.dispose();
    });

    testWidgets('« Rafraîchir »: disabled until its answer, the focus on it, '
        'the rows there; then « Liste mise à jour »', (t) async {
      final server = paged(() => 120);
      await pumpConsole(t, server, location: path);
      await t.tap(find.text('Bannis'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Suivant'));
      await t.pumpAndSettle();
      final asked = server.to(path).last.url;

      final gate = Completer<void>();
      server.hold(path, gate.future);
      final refresh = focusOf(t, Icons.refresh)..requestFocus();
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pump();
      await t.pump();
      expect(server.to(path).last.url, asked, reason: 'tab, search and page');
      expect(iconButton(t, Icons.refresh).onPressed, isNull);
      expect(find.text('Client 51'), findsOneWidget);
      expect(refresh.hasPrimaryFocus, isTrue);
      gate.complete();
      await t.pumpAndSettle();
      expect(find.text('Liste mise à jour'), findsOneWidget);
      expect(bar(Icons.check_circle_outline), findsOneWidget);
      expect(refresh.hasPrimaryFocus, isTrue);
    });

    testWidgets('it fails: the rows stay under « La liste n’a pas été mise à '
        'jour. » and the cause, announced; « Réessayer » there gives the '
        'focus to « Rafraîchir » and says the success', (t) async {
      final handle = t.ensureSemantics();
      final server = FakeAdminServer();
      await pumpConsole(t, server, location: path);
      server.users = jsonResponse({'error': 'internal_error'}, 500);
      await t.tap(find.byTooltip('Rafraîchir'));
      await t.pumpAndSettle();
      final line = find.text('La liste n’a pas été mise à jour. $serverFailed');
      expect(line, findsOneWidget);
      expect(
        t
            .getSemantics(find.byType(InlineFeedback))
            .getSemanticsData()
            .flagsCollection
            .isLiveRegion,
        isTrue,
      );
      expect(find.text('Awa Koné'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);

      server.users = jsonResponse(clientsPage());
      final gate = Completer<void>();
      server.hold(path, gate.future);
      await t.tap(find.text('Réessayer'));
      await t.pump();
      await t.pump();
      expect(line, findsNothing);
      expect(focusOf(t, Icons.refresh).hasPrimaryFocus, isTrue);
      gate.complete();
      await t.pumpAndSettle();
      expect(find.text('Liste mise à jour'), findsOneWidget);
      handle.dispose();
    });
  });

  // -------------------------------------------------------- the way back

  group('« Retour »', () {
    testWidgets('the list keeps its tab, its search and its page, reads '
        'itself again without a word, and the focus is on the row that '
        'opened the page', (t) async {
      final server = paged(() => 120);
      await pumpConsole(t, server, location: path);
      await t.tap(find.text('Actifs'));
      await t.pumpAndSettle();
      await submit(t, 'client');
      await t.tap(find.byTooltip('Suivant'));
      await t.pumpAndSettle();
      final asked = server.to(path).last.url;
      final reads = server.to(path).length;

      // A press of the mouse, which gives a row no focus by itself.
      await t.tap(find.text('Client 52'));
      await t.pumpAndSettle();
      expect(server.to(path), hasLength(reads), reason: 'not on the way there');
      final gate = Completer<void>();
      server.hold(path, gate.future);
      await t.tap(find.byTooltip('Retour'));
      await t.pumpAndSettle();
      expect(server.to(path), hasLength(reads + 1));
      expect(server.to(path).last.url, asked);
      expect(find.text('Client 52'), findsOneWidget, reason: 'rows held');
      expect(find.byType(AppSkeleton), findsNothing);
      gate.complete();
      await t.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      expect(
        Focus.of(t.element(find.text('Client 52'))).hasPrimaryFocus,
        isTrue,
      );
    });

    for (final (where, moved) in [
      (
        'up: a client above has gone',
        (List<Map<String, dynamic>> r) {
          return r.sublist(1);
        },
      ),
      (
        'down: a client has just signed up',
        (List<Map<String, dynamic>> r) {
          return [clientRow(id: 'user_9', name: 'Client 9'), ...r];
        },
      ),
    ]) {
      testWidgets('the re-read moves the row $where. The focus goes with its '
          'client', (t) async {
        final rows = clientRows(3);
        final server = listOf(rows);
        await pumpConsole(t, server, location: path);
        await t.tap(find.text('Client 2'));
        await t.pumpAndSettle();
        final now = moved(rows);
        server.users = jsonResponse(clientsPage(items: now));
        await t.tap(find.byTooltip('Retour'));
        await t.pumpAndSettle();
        expect(find.textContaining('Client '), findsNWidgets(now.length));
        expect(
          Focus.of(t.element(find.text('Client 2'))).hasPrimaryFocus,
          isTrue,
        );
      });
    }

    testWidgets('an emptied store — the session ended on the client’s page '
        '— is not read again', (t) async {
      final server = FakeAdminServer();
      final p = await pumpConsole(t, server, location: path);
      await t.tap(find.text('Awa Koné'));
      await t.pumpAndSettle();
      p.users.clear();
      await t.tap(find.byTooltip('Retour'));
      await t.pumpAndSettle();
      expect(server.to(path), hasLength(1));
    });

    /// The client whose page is open is erased, then [leave].
    Future<void> erased(
      WidgetTester t,
      ConsoleProviders p,
      void Function(GoRouter router) leave,
    ) async {
      p.users.forget(const ClientId('user_2'));
      leave(GoRouter.of(t.element(find.byType(AdminUserDetailScreen))));
      await t.pumpAndSettle();
      expect(find.byType(AdminUsersScreen), findsOneWidget);
      expect(find.text('Client 2'), findsNothing);
      expect(focusOf(t, Icons.refresh).hasPrimaryFocus, isTrue);
      expect(p.users.takeForgotten(), isFalse, reason: 'taken once');
    }

    for (final (way, leave) in <(String, void Function(GoRouter))>[
      ('popped', (router) => router.pop()),
      ('replaced by the list', (router) => router.go(path)),
    ]) {
      testWidgets('from an erase, the page $way: the row is gone, and the '
          'focus is on « Rafraîchir »', (t) async {
        final server = listOf(clientRows(3));
        final p = await pumpConsole(t, server, location: path);
        await t.tap(find.text('Client 2'));
        await t.pumpAndSettle();
        server.users = jsonResponse(
          clientsPage(items: [clientRows(3).first, clientRows(3).last]),
        );
        await erased(t, p, leave);
      });
    }

    testWidgets('from an erase on an address typed by hand: the same, on a '
        'list drawn for the first time', (t) async {
      final server = listOf([clientRow(id: 'user_9', name: 'Autre')]);
      server.clientDetail['user_2'] = jsonResponse(
        clientDetailJson(row: clientRow(id: 'user_2')),
      );
      final p = await pumpConsole(t, server, location: '/admin/users/user_2');
      await erased(t, p, (router) => router.go(path));
    });
  });

  // -------------------------------------------------------- the keyboard

  testWidgets('Tab: the whole menu, then the page', (t) async {
    await pumpConsole(t, FakeAdminServer(), location: path);
    final edge = t.getTopLeft(find.byType(VerticalDivider)).dx;
    bool inMenu() => FocusManager.instance.primaryFocus!.rect.center.dx < edge;

    Focus.of(t.element(find.text('Vue d’ensemble'))).requestFocus();
    await t.pump();
    final walk = <bool>[];
    while (!fieldFocused(t) && walk.length < 30) {
      walk.add(inMenu());
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pump();
    }
    expect(fieldFocused(t), isTrue);
    expect(walk.length, greaterThan(5), reason: 'the menu’s own stops');
    expect(walk, everyElement(isTrue), reason: 'the menu, unbroken');
  });

  testWidgets('Tab: the search, « Rafraîchir », the tabs, « Trouver par '
      'e-mail », then for each row the row and its button; Enter on a row '
      'opens it', (t) async {
    // Each row under a number others carry: its line is no stop.
    await pumpConsole(
      t,
      listOf(clientRows(2), alsoOn: {'user_1': 1, 'user_2': 1}),
      location: path,
    );
    expect(find.text('Aussi sur 1\u00a0autre compte'), findsNWidgets(2));
    field(t).focusNode!.requestFocus();
    await t.pump();

    /// What has the focus: the tooltip or the first text of its control.
    String focused() {
      final context = FocusManager.instance.primaryFocus!.context!;
      final tip = context.findAncestorWidgetOfExactType<IconButton>()?.tooltip;
      if (tip != null) return tip;
      final texts = <String>[];
      void visit(Element e) {
        if (e.widget case Text(:final data?)) texts.add(data);
        e.visitChildren(visit);
      }

      (context as Element).visitChildren(visit);
      return texts.first;
    }

    final order = <String>[];
    for (var i = 0; i < 10; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pump();
      order.add(focused());
    }
    // The menu is before all of it, never in between.
    expect(order, [
      'Rafraîchir',
      'Tous',
      'Actifs',
      'Bannis',
      'Numéro partagé',
      'Trouver par e-mail',
      'Client 1',
      'Copier l’e-mail',
      'Client 2',
      'Copier l’e-mail',
    ]);

    Future<void> back() async {
      await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await t.pump();
    }

    await back();
    expect(focused(), 'Client 2');
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(
      t.widget<AdminUserDetailScreen>(find.byType(AdminUserDetailScreen)).id,
      'user_2',
    );
  });
}
