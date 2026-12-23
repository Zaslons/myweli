import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myweli/core/router/admin_router.dart';
import 'package:myweli/core/theme/app_theme.dart';
import 'package:myweli/models/admin_client.dart';
import 'package:myweli/screens/admin/admin_login_screen.dart';
import 'package:myweli/screens/admin/admin_provider_detail_screen.dart';
import 'package:myweli/screens/admin/admin_user_detail_screen.dart';
import 'package:myweli/screens/admin/widgets/admin_bookings_card.dart';
import 'package:myweli/screens/admin/widgets/admin_detail_widgets.dart';
import 'package:myweli/widgets/common/app_skeleton.dart';
import 'package:myweli/widgets/common/form_dialog.dart';

import '../support/admin_clients_fixtures.dart';
import '../support/admin_console.dart';
import '../support/admin_salons_fixtures.dart';
import '../support/fonts.dart';
import '../support/pump_app.dart';
import '../support/surface.dart';

/// The way between the Clients list, clients, salons, disputes and « Journal »
/// (docs/design/admin-clients-page-erase.md §2.1, §2.15 « Focus after each
/// action », §8.5 item 11), with the pages open counted at each step. After an
/// erase it is `admin_client_erase_test.dart`'s « erased ».
void main() {
  setUpAll(loadRealFonts);

  const list = '/admin/users';
  const a = '$list/user_1';
  const b = '$list/user_2';
  const salon = '/admin/providers/provider_9';
  const dispute = '/admin/disputes/d1';
  const journal = '/admin/audit';

  late FakeAdminServer server;

  /// Awa and Bintou, each with a booking at the salon, whose page has both.
  setUp(() {
    server = FakeAdminServer()
      ..users = jsonResponse(
        clientsPage(
          items: [
            clientRow(),
            clientRow(id: 'user_2', name: 'Bintou Traoré'),
          ],
        ),
      )
      ..clientDetail['user_2'] = jsonResponse(
        clientDetailJson(
          row: clientRow(
            id: 'user_2',
            name: 'Bintou Traoré',
            email: 'bintou.traore@example.com',
          ),
        ),
      )
      ..providerDetail['provider_9'] = jsonResponse({
        ...suspendedSalonRow(),
        'bookings': salonBookingsJson(
          upcoming: [
            bookingJson(client: bookingClientJson()),
            bookingJson(
              id: 'a2',
              at: '2027-01-13T09:00:00.000Z',
              client: bookingClientJson(id: 'user_2', name: 'Bintou Traoré'),
            ),
          ],
        ),
        'recentAppointments': <Object>[],
      });
  });

  Finder back() => find.byTooltip('Retour');
  Finder link(String name) => find
      .descendant(
        of: find.byType(AdminBookingsCard),
        matching: find.widgetWithText(TextButton, name),
      )
      .first;
  String? focused() => FocusManager.instance.primaryFocus?.debugLabel;

  Future<void> press(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    server.requests.clear();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  List<String> reads() => [for (final r in server.requests) r.url.path];

  testWidgets('list, client, salon, then « Retour » twice: each page reads '
      'itself again, and the focus is on what had opened the one left', (
    t,
  ) async {
    await pumpConsole(t, server, location: list, size: kConsoleWide);
    await press(t, find.text('Awa Koné'));
    expect(openPages(t), [list, a]);
    await press(t, link('Salon Belle Vue'));
    expect(openPages(t), [list, a, salon]);

    await press(t, back());
    expect(openPages(t), [list, a]);
    expect(reads(), [a]);
    expect(focused(), 'rendez-vous : fiche');
    expect(find.text('Awa Koné'), findsOneWidget);

    await press(t, back());
    expect(openPages(t), [list]);
    expect(reads(), [list]);
    expect(focused(), 'client');
    expect(
      Focus.of(t.element(find.text('Awa Koné'))).hasPrimaryFocus,
      isTrue,
      reason: 'the row that was opened',
    );
  });

  testWidgets('one client and one salon, to and fro: never a third page', (
    t,
  ) async {
    await pumpConsole(t, server, location: a, size: kConsoleWide);
    for (var i = 0; i < 2; i++) {
      await press(t, link('Salon Belle Vue'));
      expect(openPages(t), [a, salon]);
      await press(t, link('Awa Koné'));
      expect(openPages(t), [a]);
    }
  });

  testWidgets('client A, a salon, client B, then « Retour » twice: A’s page '
      'draws its skeleton, then A, and never B', (t) async {
    await pumpConsole(t, server, location: list, size: kConsoleWide);
    await press(t, find.text('Awa Koné'));
    await press(t, link('Salon Belle Vue'));
    await press(t, link('Bintou Traoré'));
    expect(openPages(t), [list, a, salon, b]);

    await press(t, back());
    expect(openPages(t), [list, a, salon]);
    expect(reads(), contains(salon));
    expect(focused(), 'rendez-vous : fiche');

    final held = Completer<void>();
    server.hold(a, held.future);
    await t.ensureVisible(back());
    await t.tap(back());
    final page = find.byWidgetPredicate(
      (w) => w is AdminUserDetailScreen && w.id == const ClientId('user_1'),
      skipOffstage: false,
    );
    Finder within(Finder f) =>
        find.descendant(of: page, matching: f, skipOffstage: false);
    for (var i = 0; i < 40; i++) {
      await t.pump(const Duration(milliseconds: 16));
      final at = 'frame $i';
      expect(
        within(find.text('Bintou Traoré', skipOffstage: false)),
        findsNothing,
        reason: at,
      );
      expect(
        within(find.byType(SkeletonDetail, skipOffstage: false)),
        findsOneWidget,
        reason: at,
      );
      expect(
        within(find.byType(AdminActionBar, skipOffstage: false)),
        findsNothing,
        reason: at,
      );
    }
    expect(openPages(t), [list, a]);
    held.complete();
    await t.pumpAndSettle();
    expect(find.byType(SkeletonDetail), findsNothing);
    expect(find.text('Awa Koné'), findsOneWidget);
    expect(find.byType(AdminActionBar), findsOneWidget);
  });

  /// Another salon, whose one booking is Awa's, and Awa with a booking at each
  /// salon.
  void otherSalon() => server
    ..providerDetail['provider_1'] = jsonResponse({
      ...suspendedSalonRow(id: 'provider_1'),
      'bookings': salonBookingsJson(
        upcoming: [bookingJson(id: 'a3', client: bookingClientJson())],
        past: [],
      ),
      'recentAppointments': <Object>[],
    })
    ..clientDetail['user_1'] = jsonResponse(
      clientDetailJson(
        bookings: bookingsJson(
          upcoming: [
            bookingJson(),
            bookingJson(
              id: 'a3',
              at: '2027-01-14T09:00:00.000Z',
              salon: bookingSalonJson(id: 'provider_1', name: 'Autre salon'),
            ),
          ],
          past: [],
        ),
      ),
    );

  /// Whether the focus is on the link [name] of a booking.
  void expectOn(WidgetTester t, String name) {
    expect(focused(), 'rendez-vous : fiche');
    expect(Focus.of(t.element(find.text(name))).hasPrimaryFocus, isTrue);
  }

  testWidgets('a salon, a client, another salon, then « Retour » twice: the '
      'focus is on the client’s name, then on the salon’s', (t) async {
    otherSalon();
    const other = '/admin/providers/provider_1';
    await pumpConsole(t, server, location: salon, size: kConsoleWide);
    await press(t, link('Awa Koné'));
    await press(t, link('Autre salon'));
    expect(openPages(t), [salon, a, other]);
    await press(t, back());
    expectOn(t, 'Autre salon');
    await press(t, back());
    expect(openPages(t), [salon]);
    expectOn(t, 'Awa Koné');
  });

  testWidgets('client A, a salon, client B, then « Retour » twice: the focus '
      'is on the salon’s name', (t) async {
    otherSalon();
    await pumpConsole(t, server, location: a, size: kConsoleWide);
    await press(t, link('Salon Belle Vue'));
    await press(t, link('Bintou Traoré'));
    await press(t, back());
    await press(t, back());
    expect(openPages(t), [a]);
    expectOn(t, 'Salon Belle Vue');
  });

  testWidgets('…that booking is not shown any more: the client’s card', (
    t,
  ) async {
    await pumpConsole(t, server, location: a, size: kConsoleWide);
    await press(t, link('Salon Belle Vue'));
    await press(t, link('Bintou Traoré'));
    server.clientDetail['user_1'] = jsonResponse(
      clientDetailJson(
        bookings: bookingsJson(upcoming: [], past: []),
      ),
    );
    await press(t, back());
    await press(t, back());
    expect(focused(), 'carte du client');
  });

  testWidgets('…that booking is not shown any more on the salon’s page: its '
      'first control', (t) async {
    otherSalon();
    await pumpConsole(t, server, location: salon, size: kConsoleWide);
    await press(t, link('Awa Koné'));
    await press(t, link('Autre salon'));
    server.providerDetail['provider_9'] = jsonResponse({
      ...suspendedSalonRow(),
      'bookings': salonBookingsJson(upcoming: [], past: []),
      'recentAppointments': <Object>[],
    });
    await press(t, back());
    await press(t, back());
    expect(openPages(t), [salon]);
    final at = FocusManager.instance.primaryFocus!;
    expect(at, isNot(isA<FocusScopeNode>()));
    expect(at.skipTraversal, isFalse);
    expect(
      find.descendant(
        of: find.byType(AdminProviderDetailScreen),
        matching: find.byWidget(at.context!.widget),
      ),
      findsOneWidget,
    );
  });

  for (final (what, page, over, under, name) in [
    ('client', a, 'Salon Belle Vue', 'Bintou Traoré', 'Awa Koné'),
    ('salon', salon, 'Awa Koné', 'Autre salon', 'Salon Suspendu'),
  ]) {
    testWidgets('a $what’s page read again from nothing: the focus the admin '
        'moved meanwhile is theirs', (t) async {
      otherSalon();
      await pumpConsole(t, server, location: page, size: kConsoleWide);
      await press(t, link(over));
      await press(t, link(under));
      await press(t, back());
      final held = Completer<void>();
      server.hold(page, held.future);
      await t.tap(back());
      for (var i = 0; i < 40; i++) {
        await t.pump(const Duration(milliseconds: 16));
      }
      expect(find.byType(SkeletonDetail), findsOneWidget);
      final way = Focus.of(t.element(find.byIcon(Icons.arrow_back)))
        ..requestFocus();
      await t.pump();
      expect(way.hasPrimaryFocus, isTrue, reason: 'the scenario');
      held.complete();
      await t.pumpAndSettle();
      expect(find.text(name), findsWidgets);
      expect(way.hasPrimaryFocus, isTrue);
    });
  }

  testWidgets('a salon pressed in a refused erase, then client B, then '
      '« Retour » twice: « Effacer le compte »', (t) async {
    server.erase = clientRefusal('future_bookings', {
      'bookings': [bookingJson()],
      'total': 1,
    });
    await pumpConsole(t, server, location: a, size: kConsoleWide);
    await press(t, find.text('Effacer le compte'));
    Finder inDialog(Finder f) =>
        find.descendant(of: find.byType(FormDialog), matching: f);
    await press(t, inDialog(find.text('Compte de test de MyWeli')));
    for (final (i, words) in [kClientEmail, 'mot-de-passe-de-test'].indexed) {
      await t.enterText(inDialog(find.byType(TextField)).at(i), words);
    }
    await press(t, inDialog(find.text('Effacer définitivement')));
    await press(t, inDialog(find.text('Salon Belle Vue')));
    expect(openPages(t), [a, salon]);
    await press(t, link('Bintou Traoré'));
    await press(t, back());
    await press(t, back());
    expect(openPages(t), [a]);
    expect(focused(), 'Effacer le compte');
  });

  testWidgets('« Journal », a client, a dispute, and back', (t) async {
    server
      ..audit = jsonResponse(
        auditPage(
          items: [
            auditEntry(
              action: 'user.ban',
              targetType: 'user',
              targetId: 'user_1',
            ),
          ],
        ),
      )
      ..clientDetail['user_1'] = jsonResponse(
        clientDetailJson(openDisputes: [openDisputeJson()]),
      );
    await pumpConsole(t, server, location: journal, size: kConsoleWide);
    await press(t, find.byTooltip('Ouvrir la fiche du client'));
    await press(t, find.text('Voir le litige'));
    expect(openPages(t), [journal, a, dispute]);
    await press(t, back());
    expect(openPages(t), [journal, a]);
    expect(reads(), [a]);
    expect(focused(), 'Voir le litige');
    await press(t, back());
    expect(openPages(t), [journal]);
    expect(reads(), [journal]);
    expect(focused(), 'Ouvrir la fiche du client');
  });

  testWidgets('a client’s page from its address: « Retour » goes to the '
      'list', (t) async {
    await pumpConsole(t, server, location: a, size: kConsoleWide);
    await press(t, back());
    expect(openPages(t), [list]);
    expect(find.text('Bintou Traoré'), findsOneWidget);
  });

  testWidgets('the session ends on a client’s page: signing in comes back to '
      'that client, read again', (t) async {
    final p = ConsoleProviders(server, await signedInStore());
    await p.auth.restore();
    final router = createAdminRouter(p.auth);
    addTearDown(router.dispose);
    pinSurface(t, size: kConsoleWide);
    await t.pumpWidget(
      wrapApp(
        providers: p.list(),
        routerConfig: router,
        theme: AppTheme.consoleTheme(fontFamily: kRealFont),
      ),
    );
    await t.pumpAndSettle();
    router.go(list);
    await t.pumpAndSettle();
    await press(t, find.text('Bintou Traoré'));
    expect(openPages(t), [list, b]);

    await p.auth.logout();
    await t.pumpAndSettle();
    expect(find.byType(AdminLoginScreen), findsOneWidget);
    expect(p.userDetail.detail, isNull);
    expect(p.users.items, isEmpty);

    server.requests.clear();
    expect(await p.auth.login('admin@example.com', 'secret'), isTrue);
    await t.pumpAndSettle();
    expect(openPages(t), [b]);
    expect(reads(), contains(b));
    expect(find.text('Bintou Traoré'), findsOneWidget);
  });
}
