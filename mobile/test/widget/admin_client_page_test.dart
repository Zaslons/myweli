import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:myweli/core/theme/app_theme.dart';
import 'package:myweli/core/utils/client_labels.dart';
import 'package:myweli/core/utils/text_fit.dart';
import 'package:myweli/models/admin_client.dart';
import 'package:myweli/providers/admin/admin_users_provider.dart';
import 'package:myweli/screens/admin/admin_user_detail_screen.dart';
import 'package:myweli/screens/admin/admin_users_screen.dart';
import 'package:myweli/screens/admin/widgets/admin_bookings_card.dart';
import 'package:myweli/screens/admin/widgets/admin_client_card.dart';
import 'package:myweli/screens/admin/widgets/admin_detail_widgets.dart';
import 'package:myweli/screens/admin/widgets/admin_list_shared.dart';
import 'package:myweli/screens/admin/widgets/admin_owner_card.dart';
import 'package:myweli/screens/admin/widgets/admin_owner_contact.dart';
import 'package:myweli/screens/admin/widgets/status_chip.dart';
import 'package:myweli/widgets/common/app_button.dart';
import 'package:myweli/widgets/common/app_skeleton.dart';
import 'package:myweli/widgets/common/empty_state.dart';

import '../a11y/_a11y.dart';
import '../support/admin_clients_fixtures.dart';
import '../support/admin_console.dart';
import '../support/admin_salons_fixtures.dart';
import '../support/fonts.dart';
import '../support/frozen_clock.dart';
import '../support/pump_app.dart';
import '../support/surface.dart';

/// A client's page, and what a salon's page says of its bookings' clients
/// (docs/design/admin-clients-page-erase.md §2.4–§2.6, §2.10, §2.11, §8.5
/// item 7): the card and the ban, the open disputes, whose data is drawn, the
/// states, the bar, and the way to a salon, to a dispute and back. The
/// bookings card alone is in `admin_bookings_card_test.dart`.
void main() {
  setUpAll(loadRealFonts);

  const list = '/admin/users';
  const page = '$list/user_1';
  const other = '$list/user_2';
  const salon = '/admin/providers/provider_9';
  const dispute = '/admin/disputes/d1';

  late FakeAdminServer server;
  setUp(() => server = FakeAdminServer());

  void answer(Map<String, dynamic> detail, {String id = 'user_1'}) =>
      server.clientDetail[id] = jsonResponse(detail);

  Future<ConsoleProviders> open(
    WidgetTester t, {
    Map<String, dynamic>? detail,
    String location = page,
    Size size = kConsoleWide,
    double scale = 1,
    bool settle = true,
  }) {
    if (detail != null) answer(detail);
    return pumpConsole(
      t,
      server,
      location: location,
      size: size,
      scale: scale,
      settle: settle,
    );
  }

  void push(WidgetTester t, String over) => unawaited(
    GoRouter.of(t.element(find.byType(Navigator).first)).push(over),
  );

  Future<void> press(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  Finder inCard(Finder f) =>
      find.descendant(of: find.byType(AdminClientCard), matching: f);
  Finder inDisputes(Finder f) =>
      find.descendant(of: find.byType(AdminOpenDisputesCard), matching: f);
  Finder inBookings(Finder f) =>
      find.descendant(of: find.byType(AdminBookingsCard), matching: f);
  Finder back() => find.byTooltip('Retour');

  /// By its label, also while a loader stands in place of it.
  Finder button(String label) =>
      find.byWidgetPredicate((w) => w is AppButton && w.text == label);
  bool enabled(WidgetTester t, String label) =>
      t.widget<AppButton>(button(label)).onPressed != null;
  String? focused() => FocusManager.instance.primaryFocus?.debugLabel;

  /// Every text of the client's card, in order, an address without its break
  /// points.
  List<String> card(WidgetTester t) => [
    for (final w in t.widgetList<Text>(inCard(find.byType(Text))))
      (w.data ?? '').replaceAll('\u200B', ''),
  ];

  List<String> reads() => [
    for (final r in server.requests)
      if (r.method == 'GET') r.url.path,
  ];

  group('the card', () {
    testWidgets('the name, the status, and each row with its state', (t) async {
      await open(t);
      expect(find.text('Client'), findsOneWidget);
      expect(card(t), [
        'Awa Koné',
        'Actif',
        'E-mail',
        'awa.kone@example.com',
        'Adresse vérifiée',
        'Téléphone',
        '+225 07 00 00 00 01',
        'Inscrit le',
        '12 nov. 2026',
        'Connexion',
        'Google · Code par e-mail · Numéro vérifié',
      ]);
      expect(inCard(find.byTooltip('Copier l’e-mail')), findsOneWidget);
      expect(inCard(find.byTooltip('Copier le numéro')), findsOneWidget);
    });

    testWidgets('nothing given: each row says so, and copies nothing', (
      t,
    ) async {
      await open(
        t,
        detail: clientDetailJson(
          row: clientRow(
            name: null,
            email: null,
            emailVerified: false,
            phone: null,
            phoneVerified: false,
            signInMethods: [],
            createdAt: 'hier',
          ),
        ),
      );
      expect(card(t), [
        'Client sans nom',
        'Actif',
        'E-mail',
        'Pas d’e-mail',
        'Téléphone',
        'Pas de téléphone',
        'Inscrit le',
        '—',
        'Connexion',
        'Aucun moyen de connexion vérifié',
      ]);
      expect(inCard(find.byType(IconButton)), findsNothing);
    });

    testWidgets('an address and a number nobody proved say it', (t) async {
      await open(
        t,
        detail: clientDetailJson(
          row: clientRow(emailVerified: false, phoneVerified: false),
        ),
      );
      expect(card(t), contains('Adresse non vérifiée'));
      expect(card(t), contains('Numéro non vérifié'));
    });

    testWidgets('the marks, each with what it means', (t) async {
      await open(
        t,
        detail: clientDetailJson(
          row: clientRow(email: kRelayAddress, reviewAccount: true),
        ),
      );
      expect(card(t).skip(3).take(6), [
        kRelayAddress,
        'Adresse vérifiée',
        'Relais Apple',
        kOwnerRelayMeaning,
        'Compte de revue',
        kOwnerReviewMeaning,
      ]);
    });

    for (final (methods, drawn) in [
      (
        ['phone', 'email', 'apple', 'google'],
        'Google · Apple · Code par e-mail · Numéro vérifié',
      ),
      (['carrier-pigeon', 'apple'], 'Apple'),
      (['carrier-pigeon'], 'Aucun moyen de connexion vérifié'),
    ]) {
      testWidgets('ways to sign in $methods read « $drawn »', (t) async {
        await open(
          t,
          detail: clientDetailJson(row: clientRow(signInMethods: methods)),
        );
        expect(card(t).last, drawn);
      });
    }
  });

  // docs/design/phone-number-one-account.md §3.4 (decision 434).
  group('« Ce numéro figure aussi sur … »', () {
    const number = '+2250700000001';
    const one = 'Ce numéro figure aussi sur 1\u00a0autre compte client.';
    const three = 'Ce numéro figure aussi sur 3\u00a0autres comptes clients.';

    Finder see() => inCard(find.widgetWithText(TextButton, 'Voir ces comptes'));

    /// What the card says from « Téléphone » to the row after it.
    List<String> phoneRow(WidgetTester t) {
      final words = card(t);
      return words.sublist(
        words.indexOf('Téléphone') + 1,
        words.indexOf('Inscrit le'),
      );
    }

    /// The query of each read of the list since the last `clear`.
    List<Map<String, String>> searches() => [
      for (final r in server.to(list)) r.url.queryParameters,
    ];
    const searched = {'page': '1', 'pageSize': '50', 'q': number};

    TextField field(WidgetTester t) =>
        t.widget<TextField>(find.byType(TextField));

    for (final (what, detail, said) in [
      (
        'nobody else has the number',
        clientDetailJson(),
        ['+225 07 00 00 00 01'],
      ),
      (
        'a server that does not count them',
        clientDetailJson(phoneAlsoOn: null),
        ['+225 07 00 00 00 01'],
      ),
      (
        'a server from before the page’s bookings',
        clientDetailJson(old: true),
        ['+225 07 00 00 00 01'],
      ),
      (
        'no number, whatever the server counts',
        clientDetailJson(
          row: clientRow(phone: null, phoneVerified: false),
          phoneAlsoOn: 3,
        ),
        ['Pas de téléphone'],
      ),
    ]) {
      testWidgets('$what: nothing more under the number', (t) async {
        await open(t, detail: detail);
        expect(phoneRow(t), said);
        expect(find.textContaining('figure aussi'), findsNothing);
        expect(find.text('Voir ces comptes'), findsNothing);
      });
    }

    test('what is said is one rule, for the card and for its measure: '
        'nothing without a number, whatever the count', () {
      String? said(Map<String, dynamic> json) =>
          AdminClientCard.alsoOn(AdminClientDetail.fromJson(json));
      expect(said(clientDetailJson(phoneAlsoOn: 3)), three);
      expect(said(clientDetailJson(phoneAlsoOn: 1)), one);
      expect(said(clientDetailJson()), isNull);
      // A blank number is none: its link would search nothing.
      for (final blank in ['', '   ']) {
        expect(
          said(clientDetailJson(row: clientRow(phone: blank), phoneAlsoOn: 3)),
          isNull,
          reason: '«$blank»',
        );
      }
      expect(
        said(
          clientDetailJson(
            row: clientRow(phone: null, phoneVerified: false),
            phoneAlsoOn: 3,
          ),
        ),
        isNull,
      );
    });

    testWidgets('one other account: the sentence, then the link, under the '
        'number', (t) async {
      await open(t, detail: clientDetailJson(phoneAlsoOn: 1));
      expect(phoneRow(t), ['+225 07 00 00 00 01', one, 'Voir ces comptes']);
      expect(see(), findsOneWidget);
    });

    testWidgets('several, and nobody proved the number: under « Numéro non '
        'vérifié »', (t) async {
      await open(
        t,
        detail: clientDetailJson(
          row: clientRow(phoneVerified: false),
          phoneAlsoOn: 3,
        ),
      );
      expect(phoneRow(t), [
        '+225 07 00 00 00 01',
        'Numéro non vérifié',
        three,
        'Voir ces comptes',
      ]);
    });

    testWidgets('the link is heard with what it leads to, and Tab reaches it '
        'after the number’s copy button', (t) async {
      final handle = t.ensureSemantics();
      await open(t, detail: clientDetailJson(phoneAlsoOn: 1));
      expect(
        t.getSemantics(find.text('Voir ces comptes')),
        isSemantics(
          label: 'Voir ces comptes qui ont le même numéro',
          isButton: true,
        ),
      );
      Focus.of(
        t.element(
          find.descendant(
            of: inCard(find.byTooltip('Copier le numéro')),
            matching: find.byType(Icon),
          ),
        ),
      ).requestFocus();
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pump();
      expect(
        Focus.of(t.element(find.text('Voir ces comptes'))).hasPrimaryFocus,
        isTrue,
      );
      handle.dispose();
    });

    testWidgets('pressed over the list: back to it, « Tous », the number '
        'searched in ONE read, shown in the field, which has the focus', (
      t,
    ) async {
      answer(clientDetailJson(phoneAlsoOn: 1));
      final p = await open(t, location: list);
      // The list as the admin left it: another tab, another search.
      p.users.setTab(AdminUsersTab.banned);
      p.users.search('awa');
      await t.pumpAndSettle();
      await press(t, find.text('Awa Koné'));
      expect(openPages(t), [list, page]);

      server.requests.clear();
      await press(t, see());
      expect(openPages(t), [list]);
      expect(searches(), [searched]);
      expect((p.users.tab, p.users.query), (AdminUsersTab.all, number));
      expect(field(t).controller!.text, number);
      expect(field(t).focusNode!.hasPrimaryFocus, isTrue);
      expect(focused(), 'recherche des clients');
    });

    testWidgets('…over a list that is itself over another page: what is '
        'under the list stays', (t) async {
      answer(clientDetailJson(phoneAlsoOn: 1));
      await open(t, location: '/admin/providers');
      push(t, list);
      await t.pumpAndSettle();
      push(t, page);
      await t.pumpAndSettle();
      server.requests.clear();
      await press(t, see());
      expect(openPages(t), ['/admin/providers', list]);
      expect(searches(), [searched]);
    });

    testWidgets('the list had refused an address typed in its field: the '
        'field shows the number, and that sentence is gone', (t) async {
      answer(clientDetailJson(phoneAlsoOn: 1));
      await open(t, location: list);
      await t.enterText(find.byType(TextField), kClientEmail);
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pumpAndSettle();
      expect(find.text(kSearchHoldsAddress), findsOneWidget, reason: 'set up');
      expect(field(t).controller!.text, kClientEmail, reason: 'set up');

      await press(t, find.text('Awa Koné'));
      await press(t, see());
      expect(openPages(t), [list]);
      expect(field(t).controller!.text, number);
      expect(find.text(kSearchHoldsAddress), findsNothing);
    });

    // The tab and the search are then the ones the list already applies:
    // nothing changes that the field follows, and it must still go back to
    // the number.
    for (final (what, sent) in [
      ('typed and not sent', false),
      ('an address, sent and refused', true),
    ]) {
      testWidgets('asked again for the same number, from another visit of '
          'the page, with something else in the field ($what): the field '
          'shows the number again', (t) async {
        answer(clientDetailJson(phoneAlsoOn: 1));
        final p = await open(t, location: list);
        await press(t, find.text('Awa Koné'));
        await press(t, see());
        expect(
          (p.users.tab, p.users.query, field(t).controller!.text),
          (AdminUsersTab.all, number, number),
          reason: 'set up: the list is already searched on the number',
        );

        await t.enterText(find.byType(TextField), sent ? kClientEmail : 'zzz');
        if (sent) await t.testTextInput.receiveAction(TextInputAction.search);
        await t.pumpAndSettle();
        expect(
          find.text(kSearchHoldsAddress),
          sent ? findsOneWidget : findsNothing,
          reason: 'set up',
        );
        expect(p.users.query, number, reason: 'set up: nothing was applied');

        await press(t, find.text('Awa Koné'));
        server.requests.clear();
        await press(t, see());
        expect(openPages(t), [list]);
        expect(searches(), [searched]);
        expect(field(t).controller!.text, number);
        expect(find.text(kSearchHoldsAddress), findsNothing);
        expect(focused(), 'recherche des clients');
      });
    }

    testWidgets('a stored number the list would refuse to send (it holds an '
        '« @ »): the press moves nothing and sends nothing', (t) async {
      answer(
        clientDetailJson(
          row: clientRow(phone: '+225@0700000001'),
          phoneAlsoOn: 1,
        ),
      );
      final p = await open(t, location: list);
      await press(t, find.text('Awa Koné'));
      server.requests.clear();
      await press(t, see());
      expect(openPages(t), [list, page]);
      expect(searches(), isEmpty);
      expect((p.users.query, p.users.arrivesSearched), ('', false));
    });

    testWidgets('pressed with no list underneath: the list takes the place '
        'of the pages open, searched on the number in ONE read', (t) async {
      answer(clientDetailJson(phoneAlsoOn: 2));
      final p = await open(t, location: salon);
      push(t, page);
      await t.pumpAndSettle();
      expect(openPages(t), [salon, page]);

      server.requests.clear();
      await press(t, see());
      expect(openPages(t), [list]);
      // The list that opens does not read again what its store is reading:
      // the number is sent once.
      expect(searches(), [searched]);
      expect((p.users.tab, p.users.query), (AdminUsersTab.all, number));
      expect(field(t).controller!.text, number);
      expect(focused(), 'recherche des clients');
    });

    testWidgets('pressed twice in the same instant, with no list '
        'underneath: one search, the number sent once', (t) async {
      answer(clientDetailJson(phoneAlsoOn: 2));
      await open(t, location: salon);
      push(t, page);
      await t.pumpAndSettle();
      server.requests.clear();

      // After `go` the page is in front until the router has rebuilt: the
      // second press arrives before that.
      final link = t.widget<TextButton>(see());
      link.onPressed!();
      link.onPressed!();
      await t.pumpAndSettle();
      expect(openPages(t), [list]);
      expect(searches(), [searched]);
    });

    testWidgets('a list further down, with another client’s page between: '
        'that list is the one shown, read once', (t) async {
      answer(clientDetailJson(phoneAlsoOn: 1));
      answer(
        clientDetailJson(
          row: clientRow(id: 'user_2', name: 'Bintou Traoré'),
          phoneAlsoOn: 1,
        ),
        id: 'user_2',
      );
      await open(t, location: list);
      push(t, page);
      await t.pumpAndSettle();
      push(t, salon);
      await t.pumpAndSettle();
      push(t, other);
      await t.pumpAndSettle();
      expect(openPages(t), [list, page, salon, other]);
      final kept = t.state(find.byType(AdminUsersScreen, skipOffstage: false));

      server.requests.clear();
      await press(t, see());
      expect(openPages(t), [list]);
      // The same list, not a new one in its place.
      expect(t.state(find.byType(AdminUsersScreen)), same(kept));
      expect(searches(), [searched]);
      expect(field(t).controller!.text, number);
      expect(focused(), 'recherche des clients');
    });

    testWidgets('a press that arrives while another page is over this one '
        'moves nothing and searches nothing', (t) async {
      answer(clientDetailJson(phoneAlsoOn: 1));
      final p = await open(t, location: list);
      push(t, page);
      await t.pumpAndSettle();
      final link = t.widget<TextButton>(see());
      push(t, salon);
      await t.pumpAndSettle();
      server.requests.clear();

      link.onPressed!();
      await t.pumpAndSettle();
      expect(openPages(t), [list, page, salon]);
      expect(searches(), isEmpty);
      expect(p.users.query, '');
    });

    testWidgets('after a ban, whose answer has no count, the line stays', (
      t,
    ) async {
      final p = await open(t, detail: clientDetailJson(phoneAlsoOn: 3));
      await p.userDetail.ban(
        const ClientId('user_1'),
        reason: null,
        isHere: () => true,
      );
      await t.pumpAndSettle();
      expect(card(t), contains('Banni'), reason: 'the scenario');
      expect(phoneRow(t), ['+225 07 00 00 00 01', three, 'Voir ces comptes']);
    });
  });

  group('the ban', () {
    const none = 'Date et motif non disponibles.';
    const banned = 'Banni le 1 déc. 2026.';
    const lifted = 'Banni le 1 déc. 2026, réactivé le 2 déc. 2026.';
    const why = 'Motif : Rendez-vous non honorés';
    const noWhy = 'Aucun motif écrit.';
    const liftedAt = '2026-12-02T10:00:00.000Z';

    for (final (what, status, suspension, lines) in [
      ('never banned', 'active', null, <String>[]),
      ('banned', 'banned', suspensionJson(), [banned, why]),
      (
        'banned without a reason',
        'banned',
        suspensionJson(reason: null),
        [banned, noWhy],
      ),
      ('banned, and nothing found of it', 'banned', null, [none]),
      (
        'banned, the last ban found lifted: another one is on',
        'banned',
        suspensionJson(liftedAt: liftedAt),
        [none],
      ),
      (
        'banned, its date unreadable',
        'banned',
        suspensionJson(at: 'hier'),
        [none],
      ),
      (
        'reactivated',
        'active',
        suspensionJson(liftedAt: liftedAt),
        [lifted, why],
      ),
      (
        'active, and the last ban never seen lifted',
        'active',
        suspensionJson(),
        [banned, why],
      ),
      (
        'active, and a date nobody can read',
        'active',
        suspensionJson(at: 'hier'),
        <String>[],
      ),
    ]) {
      testWidgets('$what: $lines', (t) async {
        await open(
          t,
          detail: clientDetailJson(
            row: clientRow(status: status),
            bookings: bookingsJson(upcoming: []),
            suspension: suspension,
          ),
        );
        expect(card(t).skip(11), lines);
        expect(
          inCard(
            find.widgetWithText(
              StatusChip,
              status == 'banned' ? 'Banni' : 'Actif',
            ),
          ),
          findsOneWidget,
        );
      });
    }

    testWidgets('a banned client with bookings to come cannot cancel them: '
        'said only then', (t) async {
      final stuck = find.text(
        'Ce client ne peut pas annuler ses rendez-vous à venir tant qu’il est '
        'banni. Réactivez le compte pour qu’il puisse le faire.',
      );
      final p = await open(
        t,
        detail: clientDetailJson(
          row: clientRow(status: 'banned'),
          suspension: suspensionJson(),
        ),
      );
      expect(inCard(stuck), findsOneWidget);
      answer(
        clientDetailJson(
          row: clientRow(status: 'banned'),
          bookings: bookingsJson(upcoming: []),
          suspension: suspensionJson(),
        ),
      );
      await p.userDetail.refresh();
      await t.pumpAndSettle();
      expect(stuck, findsNothing);
      answer(clientDetailJson(suspension: suspensionJson(liftedAt: liftedAt)));
      await p.userDetail.refresh();
      await t.pumpAndSettle();
      expect(stuck, findsNothing);
    });
  });

  group('« Litiges en cours »', () {
    testWidgets('none: no card', (t) async {
      await open(t);
      expect(find.byType(AdminOpenDisputesCard), findsNothing);
      expect(find.textContaining('Litiges en cours'), findsNothing);
    });

    testWidgets('each with its hour where the salon is, the salon, and a '
        'button that says which', (t) async {
      final handle = t.ensureSemantics();
      await open(
        t,
        detail: clientDetailJson(
          openDisputes: [
            openDisputeJson(salon: bookingSalonJson(timezone: 'Europe/Paris')),
            openDisputeJson(
              id: 'd2',
              appointmentId: 'far',
              at: '2026-03-02T09:00:00.000Z',
              salon: null,
            ),
          ],
        ),
      );
      expect(
        [
          for (final w in t.widgetList<Text>(inDisputes(find.byType(Text))))
            w.data,
        ],
        [
          'Litiges en cours : 2',
          '12 janv. 2027 à 10:00',
          'Salon Belle Vue',
          'Voir le litige',
          '2 mars 2026 à 09:00',
          'Salon introuvable',
          'Voir le litige',
        ],
      );
      for (final when in ['12 janv. 2027 à 10:00', '2 mars 2026 à 09:00']) {
        expect(
          find.semantics.byLabel('Voir le litige du rendez-vous du $when'),
          findsOne,
        );
      }
      handle.dispose();
    });
  });

  group('its bookings', () {
    testWidgets('what is counted, the counts, the salon as a link, and the '
        'hour in its zone', (t) async {
      freezeClock(DateTime.utc(2026, 12, 23, 9));
      await open(
        t,
        detail: clientDetailJson(
          bookings: bookingsJson(
            upcoming: [
              bookingJson(salon: bookingSalonJson(timezone: 'Europe/Paris')),
              bookingJson(
                id: 'a2',
                salon: bookingSalonJson(name: '  '),
              ),
              bookingJson(id: 'a3', salon: null),
            ],
            pastTotal: 25,
          ),
        ),
      );
      expect(
        inBookings(
          find.text(
            'Rendez-vous pris avec ce compte. Ceux qu’un salon a saisis '
            'lui-même n’y figurent pas.',
          ),
        ),
        findsOneWidget,
      );
      expect(inBookings(find.text('Terminés : 3 ·')), findsOneWidget);
      expect(inBookings(find.text('Passés ou annulés (25)')), findsOneWidget);
      expect(find.text('12 janv. 2027 à 10:00'), findsOneWidget);
      expect(find.text('12 janv. 2027 à 09:00'), findsNWidgets(2));
      expect(
        inBookings(find.widgetWithText(TextButton, 'Salon')),
        findsOneWidget,
      );
      expect(inBookings(find.text('Salon introuvable')), findsOneWidget);
      expect(
        inBookings(find.widgetWithText(TextButton, 'Salon introuvable')),
        findsNothing,
      );
    });
  });

  group('whose data', () {
    void second() => answer(
      clientDetailJson(
        row: clientRow(
          id: 'user_2',
          name: 'Fatou Bamba',
          email: 'fatou.bamba@example.com',
        ),
      ),
      id: 'user_2',
    );

    /// Every frame while a page opens or is left, in the page of [id]: under
    /// another one, or not on screen yet, it counts too.
    Future<void> eachFrame(
      WidgetTester t,
      String id,
      void Function(Finder page, String at) check,
    ) async {
      var frames = 0;
      for (var i = 0; i < 40; i++) {
        await t.pump(const Duration(milliseconds: 16));
        final shown = find.byWidgetPredicate(
          (w) => w is AdminUserDetailScreen && w.id == id,
          skipOffstage: false,
        );
        if (shown.evaluate().isEmpty) continue;
        frames++;
        check(shown, 'frame $i');
      }
      expect(frames, greaterThan(1));
    }

    Finder inPage(Finder page, Finder f) =>
        find.descendant(of: page, matching: f, skipOffstage: false);
    Finder words(String text) => find.text(text, skipOffstage: false);
    Finder skeleton() => find.byType(SkeletonDetail, skipOffstage: false);

    testWidgets('another client’s data is never drawn, not even for a frame: '
        'the skeleton is', (t) async {
      second();
      await open(t);
      expect(find.text('Awa Koné'), findsOneWidget);
      var held = Completer<void>();
      server.hold('/admin/users/user_2', held.future);
      push(t, other);
      await eachFrame(t, 'user_2', (page, at) {
        expect(inPage(page, words('Awa Koné')), findsNothing, reason: at);
        expect(inPage(page, skeleton()), findsOneWidget, reason: at);
      });
      held.complete();
      await t.pumpAndSettle();
      expect(find.text('Fatou Bamba'), findsOneWidget);

      held = Completer<void>();
      server.hold('/admin/users/user_1', held.future);
      await t.tap(back());
      await eachFrame(t, 'user_1', (page, at) {
        expect(inPage(page, words('Fatou Bamba')), findsNothing, reason: at);
        expect(inPage(page, skeleton()), findsOneWidget, reason: at);
      });
      held.complete();
      await t.pump();
    });

    testWidgets('another client’s failure is not this page’s', (t) async {
      second();
      server.unreachable.add('/admin/users/user_1');
      await open(t);
      expect(find.text('Réessayer'), findsOneWidget);
      final held = Completer<void>();
      server.hold('/admin/users/user_2', held.future);
      push(t, other);
      await eachFrame(t, 'user_2', (page, at) {
        expect(inPage(page, words('Réessayer')), findsNothing, reason: at);
        expect(inPage(page, skeleton()), findsOneWidget, reason: at);
      });
      held.complete();
      await t.pumpAndSettle();
    });

    testWidgets('an address that goes from one client to another reads the '
        'other', (t) async {
      second();
      await open(t);
      GoRouter.of(t.element(find.byType(Navigator).first)).go(other);
      await t.pumpAndSettle();
      expect(find.text('Fatou Bamba'), findsOneWidget);
      expect(reads().last, '/admin/users/user_2');
    });
  });

  group('the states', () {
    testWidgets('loading: the skeleton, and no action', (t) async {
      final held = Completer<void>();
      server.hold('/admin/users/user_1', held.future);
      await open(t, settle: false);
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(find.byType(SkeletonDetail), findsOneWidget);
      expect(find.byType(AppButton), findsNothing);
      held.complete();
      await t.pumpAndSettle();
      expect(find.byType(SkeletonDetail), findsNothing);
    });

    testWidgets('no client behind the link: said, with the way to the list '
        'and no « Réessayer »', (t) async {
      server.clientDetail.clear();
      await open(t);
      final gone = t.widget<EmptyState>(find.byType(EmptyState));
      expect(gone.title, 'Client introuvable');
      expect(gone.description, 'Aucun client ne correspond à ce lien.');
      expect(find.text('Réessayer'), findsNothing);
      expect(find.byType(SkeletonDetail), findsNothing);
      await press(t, find.text('Voir les clients'));
      expect(openPages(t), [list]);
    });

    testWidgets('…which goes back to the list underneath, and leaves what is '
        'under it', (t) async {
      server.clientDetail.clear();
      await open(t, location: '/admin/providers');
      push(t, list);
      await t.pumpAndSettle();
      push(t, page);
      await t.pumpAndSettle();
      await press(t, find.text('Voir les clients'));
      expect(openPages(t), ['/admin/providers', list]);
    });

    testWidgets('a failure: « Réessayer », the focus goes to the first '
        'control of the answer', (t) async {
      server.unreachable.add('/admin/users/user_1');
      await open(t);
      expect(find.text('Pas de connexion. Réessayez.'), findsOneWidget);
      server.unreachable.clear();
      final held = Completer<void>();
      server.hold('/admin/users/user_1', held.future);
      await t.tap(find.text('Réessayer'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 200));
      expect(focused(), 'client', reason: 'while it is read');
      held.complete();
      await t.pumpAndSettle();
      expect(find.text('Awa Koné'), findsOneWidget);
      expect(
        FocusManager.instance.primaryFocus!.context!
            .findAncestorWidgetOfExactType<IconButton>()!
            .tooltip,
        'Copier l’e-mail',
      );
    });

    testWidgets('« Réessayer » that fails again keeps the focus on itself; '
        'that finds nobody sends it to « Voir les clients »', (t) async {
      server.unreachable.add('/admin/users/user_1');
      await open(t);
      await t.tap(find.text('Réessayer'));
      await t.pumpAndSettle();
      expect(
        FocusManager.instance.primaryFocus!.context!
            .findAncestorWidgetOfExactType<AppButton>()!
            .text,
        'Réessayer',
      );
      server.unreachable.clear();
      server.clientDetail.clear();
      await t.tap(find.text('Réessayer'));
      await t.pumpAndSettle();
      expect(focused(), 'Voir les clients');
    });

    testWidgets('read again and failed: the page stays, one line says it, and '
        'its « Réessayer » reads it', (t) async {
      final p = await open(t);
      server.unreachable.add('/admin/users/user_1');
      await p.userDetail.refresh();
      await t.pumpAndSettle();
      final line = find.text(
        'La fiche n’a pas été mise à jour. '
        'Pas de connexion. Réessayez.',
      );
      expect(line, findsOneWidget);
      expect(find.text('Awa Koné'), findsOneWidget);
      server.unreachable.clear();
      await press(t, find.text('Réessayer'));
      expect(line, findsNothing);
      expect(focused(), 'carte du client');
    });
  });

  group('the bar', () {
    const review =
        'Compte de revue des stores : il ne peut être ni banni ni effacé ici.';
    const older =
        'Le serveur ne gère pas encore l’effacement depuis cette page.';
    const noAddress =
        'Pas d’adresse e-mail sur ce compte : l’effacement ne peut pas être '
        'confirmé ici.';
    const underway = 'Un effacement de ce compte est en cours.';

    for (final (what, detail, note, erase, move) in [
      ('usual', clientDetailJson(), null, true, ('Bannir', true)),
      (
        'banned',
        clientDetailJson(row: clientRow(status: 'banned')),
        null,
        true,
        ('Réactiver', true),
      ),
      (
        'the stores’ review account',
        clientDetailJson(row: clientRow(reviewAccount: true)),
        review,
        false,
        ('Bannir', false),
      ),
      (
        'the review account, banned: it may come back',
        clientDetailJson(row: clientRow(reviewAccount: true, status: 'banned')),
        review,
        false,
        ('Réactiver', true),
      ),
      (
        'no address to confirm with',
        clientDetailJson(row: clientRow(email: null)),
        noAddress,
        false,
        ('Bannir', true),
      ),
      (
        'an older server',
        clientDetailJson(old: true),
        older,
        false,
        ('Bannir', true),
      ),
    ]) {
      testWidgets('$what: « Effacer le compte » and « ${move.$1} »', (t) async {
        await open(t, detail: detail);
        expect(
          [
            for (final b in t.widgetList<AppButton>(find.byType(AppButton)))
              b.text,
          ],
          ['Effacer le compte', move.$1],
        );
        expect(enabled(t, 'Effacer le compte'), erase);
        expect(enabled(t, move.$1), move.$2);
        for (final sentence in [review, older, noAddress, underway]) {
          expect(
            find.text(sentence),
            sentence == note ? findsOneWidget : findsNothing,
            reason: sentence,
          );
        }
      });
    }

    testWidgets('« Effacer le compte » is quiet and in the error colour; '
        '« Bannir » an outline, « Réactiver » filled', (t) async {
      final p = await open(t);
      final erase = t.widget<AppButton>(button('Effacer le compte'));
      expect(erase.type, AppButtonType.text);
      expect(erase.isDestructive, isTrue);
      expect(
        t.widget<AppButton>(button('Bannir')).type,
        AppButtonType.secondary,
      );
      answer(clientDetailJson(row: clientRow(status: 'banned')));
      await p.userDetail.refresh();
      await t.pumpAndSettle();
      expect(
        t.widget<AppButton>(button('Réactiver')).type,
        AppButtonType.primary,
      );
    });

    testWidgets('the reason is heard before the button it is about', (t) async {
      final handle = t.ensureSemantics();
      await open(t, detail: clientDetailJson(row: clientRow(email: null)));
      final heard = [
        for (final node in t.semantics.simulatedAccessibilityTraversal())
          node.label,
      ];
      final reason = heard.indexWhere((l) => l.contains(noAddress));
      expect(reason, isNonNegative);
      expect(reason, lessThan(heard.indexOf('Effacer le compte')));
      handle.dispose();
    });

    testWidgets('while an action is out both are disabled, and the one '
        'pressed shows the loader', (t) async {
      await open(
        t,
        detail: clientDetailJson(row: clientRow(status: 'banned')),
      );
      final held = Completer<void>();
      server.hold('/admin/users/user_1/unban', held.future);
      await t.tap(find.text('Réactiver'));
      await t.pumpAndSettle();
      await t.tap(find.text('Réactiver').last);
      await t.pump();
      final inBar = [
        for (final b in t.widgetList<AppButton>(
          find.descendant(
            of: find.byType(AdminActionBar),
            matching: find.byType(AppButton),
          ),
        ))
          (b.text, b.onPressed != null, b.isLoading),
      ];
      expect(inBar, [
        ('Effacer le compte', false, false),
        ('Réactiver', false, true),
      ]);
      expect(find.text(underway), findsNothing);
      held.complete();
      await t.pumpAndSettle();
      expect(t.widget<AppButton>(button('Bannir')).isLoading, isFalse);
      expect(enabled(t, 'Effacer le compte'), isTrue);
    });

    testWidgets('an erase that is out: its loader, and the line that says it', (
      t,
    ) async {
      final p = await open(t);
      final held = Completer<void>();
      server.hold('/admin/users/user_1/erase', held.future);
      final out = p.userDetail.erase(
        p.userDetail.id!,
        reason: EraseReason.values.first,
        isHere: () => true,
        confirmEmail: kClientEmail,
        password: 'not-a-real-one',
      );
      await t.pump();
      expect(find.text(underway), findsOneWidget);
      expect(
        [
          for (final b in t.widgetList<AppButton>(find.byType(AppButton)))
            (b.isLoading, b.onPressed != null),
        ],
        [(true, false), (false, false)],
      );
      held.complete();
      await out;
      await t.pumpAndSettle();
    });

    testWidgets('an older server: no bookings, no ban, no way to sign in, and '
        'nothing said of what is missing but once', (t) async {
      await open(
        t,
        detail: clientDetailJson(
          row: clientRow(old: true, status: 'banned')..['email'] = kClientEmail,
          old: true,
        ),
      );
      expect(card(t), [
        'Awa Koné',
        'Banni',
        'E-mail',
        'awa.kone@example.com',
        'Téléphone',
        '+225 07 00 00 00 01',
        'Inscrit le',
        '—',
      ]);
      expect(
        find.text('Le serveur ne donne pas encore cette liste.'),
        findsOneWidget,
      );
      expect(find.text('Aucun rendez-vous à venir.'), findsNothing);
      expect(find.byType(AdminOpenDisputesCard), findsNothing);
    });
  });

  group('the way there and back', () {
    testWidgets('a salon opens over the page; « Retour » reads the client '
        'again and finds the focus on its name', (t) async {
      await open(t);
      server.requests.clear();
      final name = inBookings(
        find.widgetWithText(TextButton, 'Salon Belle Vue'),
      );
      await press(t, name.first);
      expect(openPages(t), [page, salon]);
      answer(clientDetailJson(row: clientRow(name: 'Awa Traoré')));
      server.requests.clear();
      await press(t, back());
      expect(openPages(t), [page]);
      expect(reads(), ['/admin/users/user_1']);
      expect(find.text('Awa Traoré'), findsOneWidget);
      expect(focused(), 'rendez-vous : fiche');
    });

    testWidgets('a client’s page reached over the salon’s goes back to it', (
      t,
    ) async {
      await open(t, location: salon);
      push(t, page);
      await t.pumpAndSettle();
      await press(
        t,
        inBookings(find.widgetWithText(TextButton, 'Salon Belle Vue')).first,
      );
      expect(openPages(t), [salon]);
    });

    testWidgets('a pill opens its dispute; resolved there, it is read on the '
        'way back', (t) async {
      await open(
        t,
        detail: clientDetailJson(
          bookings: bookingsJson(
            upcoming: [bookingJson(dispute: bookingDisputeJson())],
          ),
          // As the server sends it: the same dispute has a line on the left,
          // which leaves once it is resolved.
          openDisputes: [openDisputeJson()],
        ),
      );
      await press(t, find.text('Litige ouvert'));
      expect(openPages(t), [page, dispute]);
      answer(
        clientDetailJson(
          bookings: bookingsJson(
            upcoming: [
              bookingJson(dispute: bookingDisputeJson(status: 'resolved')),
            ],
          ),
        ),
      );
      await press(t, back());
      expect(find.text('Litige résolu'), findsOneWidget);
      expect(focused(), 'rendez-vous : litige');
    });

    for (final (what, left, lands) in [
      ('still open: the focus is where it was', true, 'Voir le litige'),
      (
        'resolved: its line is gone, the focus is on the card',
        false,
        'carte du client',
      ),
    ]) {
      testWidgets('« Voir le litige », $what', (t) async {
        await open(
          t,
          detail: clientDetailJson(openDisputes: [openDisputeJson()]),
        );
        await press(t, find.text('Voir le litige'));
        expect(openPages(t), [page, dispute]);
        answer(clientDetailJson(openDisputes: [if (left) openDisputeJson()]));
        await press(t, back());
        expect(focused(), lands);
      });
    }

    for (final (what, link, name) in [
      ('booking', 'Litige ouvert', 'rendez-vous : litige'),
      ('dispute', 'Voir le litige', 'Voir le litige'),
    ]) {
      testWidgets('another $what above it by then: the focus goes down with '
          'the one that was opened', (t) async {
        final booking = bookingJson(dispute: bookingDisputeJson());
        await open(
          t,
          detail: clientDetailJson(
            bookings: bookingsJson(upcoming: [booking], past: []),
            openDisputes: [openDisputeJson()],
          ),
        );
        await press(t, find.text(link));
        expect(openPages(t), [page, dispute]);
        const sooner = '2027-01-02T09:00:00.000Z';
        answer(
          clientDetailJson(
            bookings: bookingsJson(
              upcoming: [
                bookingJson(
                  id: 'a9',
                  at: sooner,
                  dispute: bookingDisputeJson(id: 'd0'),
                ),
                booking,
              ],
              past: [],
            ),
            openDisputes: [
              openDisputeJson(id: 'd0', at: sooner),
              openDisputeJson(),
            ],
          ),
        );
        await press(t, back());
        expect(find.text('Litiges en cours : 2'), findsOneWidget);
        expect(focused(), name);
      });
    }

    testWidgets('gone meanwhile: the state, and the focus on its way out', (
      t,
    ) async {
      await open(t);
      await press(
        t,
        inBookings(find.widgetWithText(TextButton, 'Salon Belle Vue')).first,
      );
      server.clientDetail.clear();
      await press(t, back());
      expect(find.text('Client introuvable'), findsOneWidget);
      expect(focused(), 'Voir les clients');
    });

    testWidgets('left from two pages up, a page reads its own client', (
      t,
    ) async {
      server.providerDetail['provider_9'] = jsonResponse({
        ...suspendedSalonRow(),
        'bookings': salonBookingsJson(
          upcoming: [
            bookingJson(
              client: bookingClientJson(id: 'user_2', name: 'Fatou'),
            ),
          ],
        ),
        'recentAppointments': <Object>[],
      });
      answer(
        clientDetailJson(
          row: clientRow(id: 'user_2', name: 'Fatou'),
        ),
        id: 'user_2',
      );
      await open(t);
      await press(
        t,
        inBookings(find.widgetWithText(TextButton, 'Salon Belle Vue')).first,
      );
      await press(t, inBookings(find.widgetWithText(TextButton, 'Fatou')));
      expect(openPages(t), [page, salon, other]);
      await press(t, back());
      await press(t, back());
      expect(openPages(t), [page]);
      expect(find.text('Awa Koné'), findsOneWidget);
    });
  });

  group('the layout', () {
    double left(WidgetTester t) =>
        t.getTopLeft(find.byType(AdminClientCard)).dx;
    double right(WidgetTester t) =>
        t.getTopLeft(find.byType(AdminBookingsCard)).dx;

    testWidgets('two columns in a wide window, one in a narrow one, the cards '
        'first', (t) async {
      await open(t);
      expect(right(t), greaterThan(left(t)));
      t.view.physicalSize = kConsoleNarrow;
      await t.pumpAndSettle();
      expect(right(t), left(t));
      expect(
        t.getTopLeft(find.byType(AdminBookingsCard)).dy,
        greaterThan(t.getBottomLeft(find.byType(AdminClientCard)).dy),
      );
    });

    testWidgets('the focus stays on its control when the columns become one', (
      t,
    ) async {
      await open(t);
      await t.tap(inCard(find.byTooltip('Copier le numéro')));
      final node = Focus.of(
        t.element(
          find.descendant(
            of: inCard(find.byTooltip('Copier le numéro')),
            matching: find.byType(Icon),
          ),
        ),
      )..requestFocus();
      await t.pump();
      t.view.physicalSize = kConsoleNarrow;
      await t.pumpAndSettle();
      expect(node.hasPrimaryFocus, isTrue);
    });

    testWidgets('swept over the widths, at 100 % and 200 % text: the address, '
        'the number, a dispute’s date and a booking’s stay whole', (t) async {
      final counts = <double, Set<int>>{1: {}, 2: {}};
      for (final scale in [1.0, 2.0]) {
        await open(
          t,
          size: const Size(840, 4000),
          scale: scale,
          detail: clientDetailJson(
            row: clientRow(
              name: 'Marie-Emmanuelle Kouadio-Assoumou',
              email: 'marie-emmanuelle.kouadio@example.com',
              phoneVerified: false,
              status: 'banned',
            ),
            phoneAlsoOn: 12,
            suspension: suspensionJson(),
            openDisputes: [openDisputeJson(at: '2027-02-28T18:45:00.000Z')],
          ),
        );
        for (var width = 840.0; width <= 1920; width += 24) {
          final at = '$width dp × $scale';
          t.view.physicalSize = Size(width, 4000);
          await t.pumpAndSettle();
          expect(t.takeException(), isNull, reason: at);
          expectNoGluedTokenBreaks(t, context: at);
          expectNoUndeclaredTruncation(t, context: at);
          expectNoVerticalClip(t, context: at);
          expectPhoneOnOneLine(t, '+225 07 00 00 00 01', at);
          expectEmailAddressOnItsOwnLine(
            t,
            'marie-emmanuelle.kouadio@example.com',
            at,
          );
          for (final date in [
            '28 févr. 2027 à 18:45',
            '12 janv. 2027 à 09:00',
          ]) {
            expect(linesOf(t, find.text(date)), [date], reason: at);
          }
          for (final label in [
            'Effacer le compte',
            'Réactiver',
            'Voir ces comptes',
            'Ce numéro figure aussi sur 12\u00a0autres comptes clients.',
          ]) {
            expectNoMidWordBreak(t, label, at);
          }
          // The count stays with the word after it, at every width.
          expectKeptTogether(t, '12 autres', at);
          counts[scale]!.add(right(t) > left(t) ? 2 : 1);
        }
        await t.pumpWidget(const SizedBox.shrink());
      }
      expect(counts[1], {1, 2});
      expect(counts[2], contains(1));
    });

    testWidgets('« Voir ces comptes » stays on one line: the columns become '
        'one before its words would break (a short number, 200 % text)', (
      t,
    ) async {
      // A number shorter than the link: the link is what the left column
      // must hold.
      await open(
        t,
        size: const Size(840, 4000),
        scale: 2,
        detail: clientDetailJson(
          row: clientRow(
            name: 'Awa',
            email: null,
            emailVerified: false,
            phone: '+12025550',
            signInMethods: const ['google'],
          ),
          phoneAlsoOn: 3,
          bookings: bookingsJson(upcoming: [], past: []),
        ),
      );
      final shapes = <int>{};
      for (var width = 840.0; width <= 1100; width += 4) {
        final at = '$width dp × 2';
        t.view.physicalSize = Size(width, 4000);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull, reason: at);
        expectNoMidWordBreak(t, 'Voir ces comptes', at);
        expect(linesOf(t, find.text('Voir ces comptes')), [
          'Voir ces comptes',
        ], reason: at);
        expectNoGluedTokenBreaks(t, context: at);
        expectNoUndeclaredTruncation(t, context: at);
        shapes.add(right(t) > left(t) ? 2 : 1);
      }
      expect(shapes, {1, 2}, reason: 'the sweep crosses the change of shape');
    });

    // As `AdminOwnerCard.holdsRetry` is asked
    // (admin_provider_detail_owner_test.dart): under both themes, because a
    // button's label is drawn in the theme's `TextButton` style alone.
    for (final (theme, named) in [
      (AppTheme.consoleTheme(fontFamily: kRealFont), 'the family pinned'),
      (AppTheme.consoleTheme(), 'no family named, as production builds it'),
    ]) {
      testWidgets('`holds`, $named: the width asked is exactly what the '
          'card’s box leaves « Voir ces comptes », which has no padding at '
          'its sides — and the card drawn a dp on either side agrees', (
        t,
      ) async {
        pinSurface(t, size: const Size(1400, 900), scale: 2);
        // A number shorter than the link: the link is what the card must
        // hold.
        final detail = AdminClientDetail.fromJson(
          clientDetailJson(
            row: clientRow(
              name: 'Awa',
              email: null,
              emailVerified: false,
              phone: '+12025550',
              signInMethods: const ['google'],
            ),
            phoneAlsoOn: 3,
          ),
        );
        Future<void> draw(double width) => t.pumpWidget(
          wrapApp(
            theme: theme,
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: width,
                  child: SingleChildScrollView(
                    child: AdminClientCard(
                      detail: detail,
                      onSeePhoneAccounts: (_) {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        final link = find.text('Voir ces comptes');

        // The label as it is DRAWN, with all the room it wants.
        await draw(900);
        final label = t.getSize(link).width;
        expect(linesOf(t, link), ['Voir ces comptes']);
        final floor = label + TextFit.slack + AdminDetailCard.inset;

        final context = t.element(find.byType(AdminClientCard));
        final fit = TextFit.of(context);
        expect(
          AdminClientCard.holds(context, fit, floor + 0.01, detail),
          isTrue,
        );
        expect(AdminClientCard.holds(context, fit, floor - 1, detail), isFalse);

        await draw(floor + 0.01);
        expect(linesOf(t, link), ['Voir ces comptes']);
        await draw(floor - 1);
        expect(linesOf(t, link), hasLength(2));
        expect(t.takeException(), isNull);
      });
    }

    testWidgets('each word of the sentence is narrower than the shortest '
        'number with its copy button: the card’s measure need not ask about '
        'them', (t) async {
      // `+` and eight digits: the shortest number the server stores.
      const shortest = '+12025550';
      for (final scale in [1.0, 2.0]) {
        await open(
          t,
          scale: scale,
          detail: clientDetailJson(
            row: clientRow(phone: shortest),
            phoneAlsoOn: 1,
          ),
        );
        final fit = TextFit.of(t.element(find.byType(AdminClientCard)));
        for (final others in [1, 2, 9999999]) {
          expect(
            fit.widestToken(
              ClientLabels.phoneAlsoOn(others)!,
              AdminOwnerCard.meaningStyle,
            ),
            lessThan(
              fit.lineWidth(
                    adminPhoneShown(shortest),
                    AdminOwnerContact.phoneStyle,
                  ) +
                  AdminOwnerContact.buttonExtent,
            ),
            reason: '$others at $scale',
          );
        }
        await t.pumpWidget(const SizedBox.shrink());
      }
    });

    testWidgets('Tab: the card, its disputes, the bookings, then the bar', (
      t,
    ) async {
      await open(
        t,
        detail: clientDetailJson(
          bookings: bookingsJson(past: []),
          openDisputes: [openDisputeJson()],
        ),
      );
      final order = <String>[];
      for (var i = 0; i < 60 && !order.contains('Bannir'); i++) {
        await t.sendKeyEvent(LogicalKeyboardKey.tab);
        await t.pump();
        final at = FocusManager.instance.primaryFocus!.context!;
        if (at.findAncestorWidgetOfExactType<AdminClientCard>() != null) {
          order.add('card');
        } else if (at.findAncestorWidgetOfExactType<AdminOpenDisputesCard>() !=
            null) {
          order.add('disputes');
        } else if (at.findAncestorWidgetOfExactType<AdminBookingsCard>() !=
            null) {
          order.add('bookings');
        } else if (at.findAncestorWidgetOfExactType<AppButton>()
            case final button?) {
          order.add(button.text);
        }
      }
      expect(order, [
        'card',
        'card',
        'disputes',
        'bookings',
        'bookings',
        'Effacer le compte',
        'Bannir',
      ]);
    });
  });

  group('a salon’s page: who each booking is for', () {
    Future<void> openSalon(
      WidgetTester t,
      Map<String, dynamic>? client, {
      String? timezone,
      Map<String, dynamic>? dispute,
    }) {
      final booking = bookingJson(client: client ?? {}, dispute: dispute);
      if (client == null) booking.remove('client');
      server.providerDetail['provider_9'] = jsonResponse({
        ...suspendedSalonRow(),
        'bookings': salonBookingsJson(upcoming: [booking], past: []),
        'recentAppointments': <Object>[],
      });
      if (timezone != null) {
        // The page reads the salon's zone from its validation.
        final view =
            jsonDecode(server.detail['provider_9']!.body)
                as Map<String, dynamic>;
        (view['salon'] as Map<String, dynamic>)['timezone'] = timezone;
        server.detail['provider_9'] = jsonResponse(view);
      }
      return open(t, location: salon);
    }

    for (final (what, client, drawn, link) in [
      ('an account', bookingClientJson(), 'Awa Koné', true),
      (
        'an account without a name',
        bookingClientJson(name: null),
        'Client sans nom',
        true,
      ),
      (
        'an account nobody can point at',
        bookingClientJson(id: null),
        'Awa Koné',
        false,
      ),
      (
        'written down by the salon',
        bookingClientJson(kind: 'manual', name: 'Mme Test'),
        'Mme Test',
        false,
      ),
      (
        'written down without a name',
        bookingClientJson(kind: 'manual', name: null),
        'Client sans compte',
        false,
      ),
      ('since erased', bookingClientJson(kind: 'gone'), 'Compte effacé', false),
      (
        'a kind this build does not know, named',
        {'kind': 'robot', 'id': null, 'name': 'Zed'},
        'Zed',
        false,
      ),
      ('a kind this build does not know', {'kind': 'robot'}, '—', false),
      ('not said: never « erased »', null, '—', false),
    ]) {
      testWidgets('$what: « $drawn »', (t) async {
        await openSalon(t, client);
        expect(inBookings(find.text(drawn)), findsOneWidget);
        expect(
          inBookings(find.widgetWithText(TextButton, drawn)),
          link ? findsOneWidget : findsNothing,
        );
        expect(
          inBookings(find.text('Compte effacé')),
          drawn == 'Compte effacé' ? findsOneWidget : findsNothing,
        );
      });
    }

    testWidgets('the hour is the salon’s, and the client’s page’s words are '
        'not there', (t) async {
      await openSalon(t, bookingClientJson(), timezone: 'Europe/Paris');
      expect(inBookings(find.text('12 janv. 2027 à 10:00')), findsOneWidget);
      expect(find.textContaining('Rendez-vous pris avec'), findsNothing);
      expect(find.textContaining('Terminés :'), findsNothing);
    });

    // The zone comes with the bookings: the validation's read, beside them,
    // may be late, may fail, and does not exist on an older server.
    for (final (what, set) in <(String, void Function())>[
      (
        'fails',
        () => server.unreachable.add('/admin/salons/provider_9/validation'),
      ),
      ('has no route', () => server.detail['provider_9'] = routeNotFound()),
    ]) {
      testWidgets('the hour is the salon’s, on its row and in the dispute’s '
          'dialog, when the read of its validation $what', (t) async {
        set();
        server.providerDetail['provider_9'] = jsonResponse({
          ...suspendedSalonRow(),
          'timezone': 'Africa/Douala',
          'bookings': salonBookingsJson(past: []),
          'recentAppointments': <Object>[],
        });
        await open(t, location: salon);
        expect(inBookings(find.text('12 janv. 2027 à 10:00')), findsOneWidget);
        await press(
          t,
          iconButtonNamed(
            'Ouvrir un litige pour le rendez-vous du 12 janv. 2027 à 10:00',
          ),
        );
        expect(find.text('12 janv. 2027 à 10:00 ·'), findsOneWidget);
      });
    }

    testWidgets('an older server: one sentence, never « none »', (t) async {
      server.providerDetail['provider_9'] = jsonResponse({
        ...suspendedSalonRow(),
        'recentAppointments': <Object>[],
      });
      await open(t, location: salon);
      expect(
        inBookings(find.text('Le serveur ne donne pas encore cette liste.')),
        findsOneWidget,
      );
      expect(find.text('Aucun rendez-vous à venir.'), findsNothing);
    });

    testWidgets('the name opens the client; « Retour » reads the salon again', (
      t,
    ) async {
      await openSalon(t, bookingClientJson());
      await press(t, inBookings(find.widgetWithText(TextButton, 'Awa Koné')));
      expect(openPages(t), [salon, page]);
      server.requests.clear();
      await press(t, back());
      expect(openPages(t), [salon]);
      expect(reads(), contains('/admin/providers/provider_9'));
    });

    testWidgets('a pill opens its dispute; « Retour » reads the salon again', (
      t,
    ) async {
      await openSalon(t, bookingClientJson(), dispute: bookingDisputeJson());
      await press(t, find.text('Litige ouvert'));
      expect(openPages(t), [salon, dispute]);
      server.requests.clear();
      await press(t, back());
      expect(reads(), contains('/admin/providers/provider_9'));
    });
  });
}
