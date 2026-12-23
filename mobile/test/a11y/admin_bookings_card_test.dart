import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myweli/core/theme/app_theme.dart';
import 'package:myweli/models/admin_client.dart';
import 'package:myweli/screens/admin/widgets/admin_bookings_card.dart';

import '../support/admin_clients_fixtures.dart';
import '../support/fonts.dart';
import '../support/pump_app.dart';
import '../support/surface.dart';
import '_a11y.dart';

/// « Rendez-vous » at the console's widths and at 200 % text
/// (docs/design/admin-clients-page-erase.md §2.15, §8.5 item 12;
/// docs/design/pro-app-batch7.md §2.10, SYSTEM §21 row 96): a date with its
/// hour and a seven-digit price stay on one line, no word breaks, every
/// control is 48 dp and has a name no other one has.
void main() {
  setUpAll(loadRealFonts);

  final bookings = AdminBookings.maybe(
    bookingsJson(
      upcoming: [
        bookingJson(
          price: 1250000,
          status: 'pending',
          dispute: bookingDisputeJson(status: 'resolved'),
          salon: bookingSalonJson(name: 'Institut de Beauté Cocody Riviera'),
        ),
        bookingJson(
          id: 'a2',
          at: '2027-02-28T18:45:00.000Z',
          dispute: bookingDisputeJson(id: 'd2'),
          salon: bookingSalonJson(name: 'B'),
        ),
        bookingJson(id: 'a3', at: '2027-03-01T08:00:00.000Z', salon: null),
      ],
      upcomingTotal: 25,
    ),
  );

  Future<void> pump(WidgetTester t, {required Size size, double scale = 1}) {
    pinSurface(t, size: size, scale: scale);
    return pumpApp(
      t,
      theme: AppTheme.consoleTheme(fontFamily: kRealFont),
      home: Scaffold(
        body: SingleChildScrollView(
          child: AdminBookingsCard(
            bookings: bookings,
            who: (b) => b.salon == null
                ? const AdminBookingWho('Salon introuvable', muted: true)
                : AdminBookingWho(b.salon!.name, onOpen: () {}),
            timezone: (_) => null,
            about:
                'Rendez-vous pris avec ce compte. Ceux qu’un salon a saisis '
                'lui-même n’y figurent pas.',
            counts: bookings!.counts,
            onOpenDispute: (_) {},
            onSeeDispute: (_) {},
          ),
        ),
      ),
    );
  }

  const dates = [
    '12 janv. 2027 à 09:00',
    '28 févr. 2027 à 18:45',
    '1 mars 2027 à 08:00',
    '5 oct. 2026 à 14:30',
  ];

  void expectWhole(WidgetTester t, String at) {
    expect(t.takeException(), isNull, reason: at);
    expectNoGluedTokenBreaks(t, context: at);
    expectNoUndeclaredTruncation(t, context: at);
    expectNoVerticalClip(t, context: at);
    for (final date in dates) {
      expect(linesOf(t, find.text(date)), [date], reason: at);
    }
    const price = '1\u202F250\u202F000 FCFA';
    expect(linesOf(t, find.text(price)), [price], reason: at);
    for (final words in [
      'Institut de Beauté Cocody Riviera',
      'Salon introuvable',
      'En attente',
      'Litige ouvert',
      'Litige résolu',
      'Passés ou annulés (1)',
      'Terminés : 3 ·',
    ]) {
      expectNoMidWordBreak(t, words, at);
    }
    for (final pill in ['En attente', 'Litige ouvert', 'Litige résolu']) {
      expect(linesOf(t, find.text(pill)), [pill], reason: at);
    }
  }

  for (final width in [360.0, 600.0, 800.0, 1024.0]) {
    for (final scale in [1.0, 2.0]) {
      final at = '${width.toInt()} dp × $scale×';
      testWidgets('whole, every target 48 dp and named, at $at', (t) async {
        final handle = t.ensureSemantics();
        await pump(t, size: Size(width, 3000), scale: scale);
        await t.pumpAndSettle();
        expectWhole(t, at);
        await expectLater(t, meetsGuideline(androidTapTargetGuideline));
        await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
        handle.dispose();
      });
    }
  }

  testWidgets('the widest shape that holds, swept over the widths: one line, '
      'two, then the dispute under them', (t) async {
    await pump(t, size: const Size(400, 3000));
    final shapes = <String>{};
    for (var width = 400.0; width <= 1200; width += 4) {
      t.view.physicalSize = Size(width, 3000);
      await t.pump();
      expectWhole(t, '$width dp');
      final date = t.getRect(find.text(dates.first));
      final price = t.getRect(find.text('1\u202F250\u202F000 FCFA'));
      final pill = t.getRect(find.text('Litige résolu'));
      shapes.add(
        price.top < date.bottom
            ? 'one line'
            : pill.top > price.bottom
            ? 'stacked'
            : 'two lines',
      );
    }
    expect(shapes, {'stacked', 'two lines', 'one line'});
  });

  testWidgets('no two controls have one name, and the titles are second-level '
      'headings', (t) async {
    final handle = t.ensureSemantics();
    await pump(t, size: const Size(800, 3000));
    await t.pumpAndSettle();
    final disputes = [
      for (final button in t.widgetList<IconButton>(find.byType(IconButton)))
        (button.icon as Icon).semanticLabel,
    ];
    expect(disputes, [
      'Ouvrir un litige pour le rendez-vous du 12 janv. 2027 à 09:00',
      'Ouvrir un litige pour le rendez-vous du 1 mars 2027 à 08:00',
      'Ouvrir un litige pour le rendez-vous du 5 oct. 2026 à 14:30',
    ]);
    for (final title in [
      'Rendez-vous',
      'À venir (25)',
      'Passés ou annulés (1)',
    ]) {
      expect(t.getSemantics(find.text(title)).headingLevel, 2, reason: title);
    }
    handle.dispose();
  });
}
