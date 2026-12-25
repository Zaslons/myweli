import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myweli/screens/admin/widgets/admin_bookings_card.dart';
import 'package:myweli/screens/admin/widgets/admin_detail_widgets.dart';
import 'package:myweli/widgets/common/app_text_field.dart';
import 'package:myweli/widgets/common/form_dialog.dart';

import '../support/admin_clients_fixtures.dart';
import '../support/admin_console.dart';
import '../support/admin_salons_fixtures.dart';
import '../support/frozen_clock.dart';
import '../support/golden.dart';

/// The Clients list, a client's page and the erase of an account, as the
/// admin sees them (docs/design/admin-clients-page-erase.md §2.2, §2.4–§2.6,
/// §2.9, §8.5 « Goldens »), in the console's frame.
///
/// **The baselines are authored on Linux** (`goldens.yml`, never on a Mac —
/// see test/support/golden.dart), in `test/golden/goldens/`:
/// `admin_clients_list.png`, `admin_clients_list_blocks.png`,
/// `admin_client_page_wide.png`, `admin_client_page_narrow.png`,
/// `admin_client_page_banned.png`, `admin_client_erase.png` and
/// `admin_client_erase_blocked.png`.
///
/// **The clock is frozen**, though every date drawn is a fixture's: what the
/// frame around a page reads of the time must not reach a picture.
///
/// **No real person's address or number**: `example.com`, `.test`, Apple's
/// relay domain under a made-up name, and made-up numbers (§6).
void main() {
  group('goldens', () {
    setUpAll(loadRealFonts);
    setUp(() => freezeClock(DateTime.utc(2026, 12, 23, 9)));

    const list = '/admin/users';
    const page = '$list/user_1';
    const window = Size(1440, 960);

    /// A row per case of a client's contact and marks. Two of them are on a
    /// number other accounts carry: one nobody proved (both grey lines), one
    /// proven (the line alone).
    FakeAdminServer clients() => FakeAdminServer()
      ..users = jsonResponse(
        clientsPage(
          total: 120,
          alsoOn: {'user_2': 2, 'user_4': 1},
          items: [
            clientRow(),
            clientRow(
              id: 'user_2',
              name: 'Bintou Traoré',
              email: kRelayAddress,
              phone: '+2250700000002',
              phoneVerified: false,
              status: 'banned',
            ),
            clientRow(
              id: 'user_3',
              name: 'Compte de revue',
              email: 'revue@example.com',
              phone: null,
              reviewAccount: true,
            ),
            clientRow(
              id: 'user_4',
              name: null,
              email: null,
              phone: '+2250700000004',
            ),
          ],
        ),
      );

    Future<void> pumpPage(
      WidgetTester t,
      Map<String, dynamic> detail, {
      Size size = window,
      double scale = 1,
      void Function(FakeAdminServer server)? script,
    }) {
      final server = FakeAdminServer()
        ..clientDetail['user_1'] = jsonResponse(detail);
      script?.call(server);
      return pumpConsole(t, server, location: page, size: size, scale: scale);
    }

    /// The last card stands whole over the action bar.
    void expectBookingsWhole(WidgetTester t) => expect(
      t.getBottomLeft(find.byType(AdminBookingsCard)).dy,
      lessThanOrEqualTo(t.getTopLeft(find.byType(AdminActionBar)).dy),
    );

    double left(WidgetTester t, Finder f) => t.getTopLeft(f).dx;

    testWidgets('the Clients list — its columns, each client’s contact, the '
        'count and the page', (t) async {
      await pumpConsole(t, clients(), location: list, size: window);
      // The picture is the TABLE: were it to become the blocks, this says so.
      expect(find.text('Statut'), findsOneWidget);
      expect(find.text('Client sans nom'), findsOneWidget);
      // What the picture is of: the fourth tab, and the line on two rows.
      expect(find.text('Numéro partagé'), findsOneWidget);
      expect(find.text('Aussi sur 2\u00a0autres comptes'), findsOneWidget);
      expect(find.text('Aussi sur 1\u00a0autre compte'), findsOneWidget);
      await expectGolden(t, 'admin_clients_list');
    });

    testWidgets('the Clients list, narrow at 200 % — blocks', (t) async {
      await pumpConsole(
        t,
        clients(),
        location: list,
        size: const Size(840, 1500),
        scale: 2,
      );
      // A block draws its row without the header: the picture is the blocks.
      expect(find.text('Statut'), findsNothing);
      expect(find.text('Awa Koné').hitTestable(), findsOneWidget);
      expect(find.text('Aussi sur 2\u00a0autres comptes'), findsOneWidget);
      await expectGolden(t, 'admin_clients_list_blocks');
    });

    testWidgets('a client’s page, two columns: an open dispute, bookings to '
        'come and past', (t) async {
      await pumpPage(
        t,
        clientDetailJson(
          openDisputes: [openDisputeJson()],
          bookings: bookingsJson(
            upcoming: [
              bookingJson(dispute: bookingDisputeJson()),
              bookingJson(
                id: 'a2',
                at: '2027-02-28T18:45:00.000Z',
                status: 'pending',
                price: 1250000,
                salon: bookingSalonJson(
                  id: 'provider_2',
                  name: 'Institut de Beauté Cocody Riviera',
                ),
              ),
            ],
            past: [
              bookingJson(
                id: 'a0',
                at: '2026-10-05T14:30:00.000Z',
                status: 'completed',
                dispute: bookingDisputeJson(id: 'd0', status: 'resolved'),
              ),
              bookingJson(
                id: 'a9',
                at: '2026-09-01T10:00:00.000Z',
                status: 'cancelled',
                price: null,
                salon: null,
              ),
            ],
          ),
        ),
      );
      expect(
        left(t, find.byType(AdminBookingsCard)),
        greaterThan(left(t, find.text('Litiges en cours : 1')) + 300),
        reason: 'the picture is the two columns',
      );
      expectBookingsWhole(t);
      await expectGolden(t, 'admin_client_page_wide');
    });

    testWidgets('a client’s page, narrow at 200 %: one column, no address, a '
        'number nobody proved that another account carries, and why the erase '
        'is disabled', (t) async {
      await pumpPage(
        t,
        clientDetailJson(
          row: clientRow(
            email: null,
            phoneVerified: false,
            signInMethods: const ['google'],
          ),
          phoneAlsoOn: 1,
        ),
        size: const Size(840, 1500),
        scale: 2,
      );
      expect(
        find.textContaining('Pas d’adresse e-mail sur ce compte'),
        findsOneWidget,
      );
      expect(
        find.text('Ce numéro figure aussi sur 1\u00a0autre compte client.'),
        findsOneWidget,
      );
      expectBookingsWhole(t);
      await expectGolden(t, 'admin_client_page_narrow');
    });

    testWidgets('a banned client’s page: when, why, the bookings they cannot '
        'cancel, « Réactiver »; their number is on three other accounts', (
      t,
    ) async {
      await pumpPage(
        t,
        clientDetailJson(
          row: clientRow(status: 'banned'),
          phoneAlsoOn: 3,
          suspension: suspensionJson(),
        ),
      );
      expect(
        find.textContaining('Ce client ne peut pas annuler'),
        findsOneWidget,
      );
      expect(find.text('Réactiver'), findsOneWidget);
      expect(
        find.text('Ce numéro figure aussi sur 3\u00a0autres comptes clients.'),
        findsOneWidget,
      );
      expect(find.text('Voir ces comptes'), findsOneWidget);
      expectBookingsWhole(t);
      await expectGolden(t, 'admin_client_page_banned');
    });

    Finder inDialog(Finder f) =>
        find.descendant(of: find.byType(FormDialog), matching: f);

    /// « Effacer le compte » open for a client's request, filled in. The
    /// focus is on the submit button: no caret in the picture.
    Future<void> openErase(WidgetTester t) async {
      await t.tap(find.text('Effacer le compte'));
      await t.pumpAndSettle();
      final request = inDialog(find.text('Demande vérifiée du client'));
      await t.tap(request);
      await t.pumpAndSettle();
      for (final (label, words) in [
        ('Numéro de dossier (obligatoire)', 'MWC-AB12CD'),
        ('Adresse e-mail du compte (obligatoire)', kClientEmail),
        ('Votre mot de passe admin (obligatoire)', 'mot-de-passe-de-test'),
      ]) {
        await t.enterText(
          inDialog(
            find.descendant(
              of: find.byWidgetPredicate(
                (w) => w is AppTextField && w.semanticsLabel == label,
              ),
              matching: find.byType(TextField),
            ),
          ),
          words,
        );
      }
      Focus.of(
        t.element(inDialog(find.text('Effacer définitivement'))),
      ).requestFocus();
      await t.pumpAndSettle();
    }

    testWidgets('« Effacer le compte », filled in for a client’s request', (
      t,
    ) async {
      await pumpPage(t, clientDetailJson());
      await openErase(t);
      expect(find.text('Effacer définitivement').hitTestable(), findsOneWidget);
      await expectGolden(t, 'admin_client_erase');
    });

    testWidgets('« Effacer le compte », refused: the bookings to come, in the '
        'dialog, with each salon’s link', (t) async {
      await pumpPage(
        t,
        clientDetailJson(),
        script: (s) => s.erase = refusal(409, 'future_bookings', {
          'bookings': [
            bookingJson(),
            bookingJson(id: 'a2', at: '2027-02-28T18:45:00.000Z'),
          ],
          'total': 2,
        }),
      );
      await openErase(t);
      await t.tap(find.text('Effacer définitivement'));
      await t.pumpAndSettle();
      expect(
        inDialog(find.text('Salon Belle Vue')).hitTestable(),
        findsNWidgets(2),
      );
      await expectGolden(t, 'admin_client_erase_blocked');
    });
  }, skip: kGoldensSkip);
}
