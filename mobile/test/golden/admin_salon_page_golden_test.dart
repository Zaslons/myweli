import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myweli/screens/admin/widgets/admin_detail_widgets.dart';
import 'package:myweli/screens/admin/widgets/admin_request_card.dart';
import 'package:myweli/screens/admin/widgets/payment_dialog.dart';

import '../support/admin_clients_fixtures.dart';
import '../support/admin_console.dart';
import '../support/admin_salon_validation_fixtures.dart';
import '../support/frozen_clock.dart';
import '../support/golden.dart';

/// A salon's page with its offer and its request, and the payment's dialog,
/// as the admin sees them (docs/design/admin-salon-page-offer-payment.md §2.2,
/// §2.7, §8 « Console » item 10), in the console's frame.
///
/// **The baselines are authored on Linux** (`goldens.yml`, never on a Mac —
/// see test/support/golden.dart): `admin_salon_page_wide.png`,
/// `admin_salon_page_narrow.png` and `admin_payment_dialog.png`, in
/// `test/golden/goldens/`.
///
/// **The clock is frozen**: the dialog compares the server's date with it.
/// Every date drawn is a fixture's, in the salon's time.
void main() {
  group('goldens', () {
    setUpAll(loadRealFonts);
    setUp(() => freezeClock(DateTime.parse(kOfferNow)));

    const page = '/admin/providers/provider_9';
    // Tall enough for the last card, « Demande de mise en ligne », to stand
    // whole over the action bar.
    const window = Size(1440, 1250);
    const narrow = Size(840, 1900);

    void expectRequestWhole(WidgetTester t) => expect(
      t.getBottomLeft(find.byType(AdminRequestCard)).dy,
      lessThanOrEqualTo(t.getTopLeft(find.byType(AdminActionBar)).dy),
    );

    FakeAdminServer server({
      required String status,
      required Map<String, dynamic> offer,
      Map<String, dynamic>? owner,
      Map<String, dynamic>? validation,
    }) => FakeAdminServer()
      ..providerDetail['provider_9'] = jsonResponse({
        ...suspendedSalonRow(),
        'name': 'Beauté Divine',
        'slug': 'beaute-divine',
        'status': status,
        'bookings': salonBookingsJson(),
        'recentAppointments': <Object>[],
      })
      ..detail['provider_9'] = jsonResponse({
        ...salonPageValidationJson(offer: offer, owner: owner),
        'validation': ?validation,
      });

    /// Online, in its trial.
    FakeAdminServer online() => server(
      status: 'active',
      offer: trialOfferJson(),
      owner: {'kycDocCount': 3},
      validation: validationJson(state: 'approved', wentLive: true),
    );

    testWidgets('the salon’s page, two columns: online, in its trial, its '
        'public page', (t) async {
      await pumpConsole(t, online(), location: page, size: window);
      expect(find.text('Voir la page publique'), findsOneWidget);
      expect(find.text('Validé'), findsOneWidget);
      expectRequestWhole(t);
      await expectGolden(t, 'admin_salon_page_wide');
    });

    testWidgets('the salon’s page, narrow at 200 %, one column: never '
        'validated, no offer, and why « Marquer payé » is disabled', (t) async {
      final s = server(status: 'draft', offer: trialOfferJson());
      s.detail['provider_9'] = jsonResponse(
        salonPageValidationJson(offer: null),
      );
      await pumpConsole(t, s, location: page, size: narrow, scale: 2);
      expect(
        find.textContaining('Ce salon n’a pas encore d’offre'),
        findsOneWidget,
      );
      expectRequestWhole(t);
      await expectGolden(t, 'admin_salon_page_narrow');
    });

    testWidgets('« Marquer payé »: the salon, its offer, three months chosen '
        'and the date they give', (t) async {
      await pumpConsole(t, online(), location: page, size: window);
      await t.tap(find.text('Marquer payé'));
      await t.pumpAndSettle();
      await t.tap(find.text('3 mois'));
      await t.pumpAndSettle();
      expect(find.text(kPaymentDialogTitle), findsOneWidget);
      expect(find.text('Payé jusqu’au 11 mai 2027'), findsOneWidget);
      await expectGolden(t, 'admin_payment_dialog');
    });
  }, skip: kGoldensSkip);
}
