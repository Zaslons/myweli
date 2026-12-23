import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myweli/core/theme/app_theme.dart';
import 'package:myweli/core/theme/colors.dart';
import 'package:myweli/models/admin_client.dart';
import 'package:myweli/screens/admin/widgets/admin_bookings_card.dart';
import 'package:myweli/screens/admin/widgets/status_chip.dart';

import '../support/admin_clients_fixtures.dart';
import '../support/admin_console.dart';
import '../support/fonts.dart';
import '../support/pump_app.dart';
import '../support/surface.dart';

/// « Rendez-vous », on a client's page and on a salon's
/// (docs/design/admin-clients-page-erase.md §2.5, §2.6, §8.5 item 7): the two
/// sections and what they say when they are empty, long, or not sent; each
/// part of a row; its two controls and the focus they take. What the pages
/// feed it is in `admin_client_page_test.dart`; how it holds at 200 % text is
/// in `test/a11y/admin_bookings_card_test.dart`.
void main() {
  setUpAll(loadRealFonts);

  const older = 'Le serveur ne donne pas encore cette liste.';

  late List<String> pressed;
  final card = GlobalKey<AdminBookingsCardState>();

  Future<void> pump(
    WidgetTester t,
    Object? bookings, {
    String? timezone,
    String? about,
    AdminBookingWho Function(AdminBooking b)? who,
  }) async {
    pressed = [];
    pinSurface(t, size: const Size(1000, 3200));
    final read = AdminBookings.maybe(bookings);
    await pumpApp(
      t,
      theme: AppTheme.consoleTheme(fontFamily: kRealFont),
      home: Scaffold(
        body: SingleChildScrollView(
          child: AdminBookingsCard(
            key: card,
            bookings: read,
            who:
                who ??
                (b) => AdminBookingWho(
                  b.salon?.name,
                  onOpen: () => pressed.add('who ${b.id}'),
                ),
            timezone: (_) => timezone,
            about: about,
            counts: read?.counts,
            onOpenDispute: (b) => pressed.add('open ${b.id}'),
            onSeeDispute: (id) => pressed.add('see $id'),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  List<Map<String, dynamic>> many(int count, {String prefix = 'b'}) => [
    for (var i = 0; i < count; i++) bookingJson(id: '$prefix$i'),
  ];

  List<String> texts(WidgetTester t) => [
    for (final w in t.widgetList<Text>(
      find.descendant(
        of: find.byType(AdminBookingsCard),
        matching: find.byType(Text),
      ),
    ))
      w.data!,
  ];

  Finder disputeButtons() => find.byIcon(Icons.gavel_outlined);

  group('the sections', () {
    testWidgets('one of each: titled with the totals, to come first', (
      t,
    ) async {
      await pump(t, bookingsJson());
      expect(texts(t).take(1), ['Rendez-vous']);
      final next = t.getTopLeft(find.text('À venir (1)')).dy;
      final past = t.getTopLeft(find.text('Passés ou annulés (1)')).dy;
      final first = t.getTopLeft(find.text('12 janv. 2027 à 09:00')).dy;
      final second = t.getTopLeft(find.text('5 oct. 2026 à 14:30')).dy;
      expect(
        [next, first, past, second],
        orderedEquals([
          ...[next, first, past, second]..sort(),
        ]),
      );
      expect(find.textContaining('sur 1'), findsNothing);
      expect(find.text('Aucun rendez-vous à venir.'), findsNothing);
      expect(find.text('Aucun rendez-vous passé.'), findsNothing);
      expect(find.text(older), findsNothing);
    });

    testWidgets('none: each section says it', (t) async {
      await pump(t, bookingsJson(upcoming: [], past: []));
      expect(find.text('À venir (0)'), findsOneWidget);
      expect(find.text('Aucun rendez-vous à venir.'), findsOneWidget);
      expect(find.text('Passés ou annulés (0)'), findsOneWidget);
      expect(find.text('Aucun rendez-vous passé.'), findsOneWidget);
      expect(disputeButtons(), findsNothing);
    });

    testWidgets('exactly twenty: all are there, nothing more is said', (
      t,
    ) async {
      await pump(t, bookingsJson(upcoming: many(20), past: []));
      expect(find.text('À venir (20)'), findsOneWidget);
      expect(disputeButtons(), findsNWidgets(20));
      expect(find.textContaining('premiers'), findsNothing);
    });

    testWidgets('twenty-five: twenty rows, the total, and which twenty', (
      t,
    ) async {
      await pump(
        t,
        bookingsJson(
          upcoming: many(20),
          upcomingTotal: 25,
          past: many(20, prefix: 'p'),
          pastTotal: 137,
        ),
      );
      expect(find.text('À venir (25)'), findsOneWidget);
      expect(find.text('Les 20 premiers sur 25.'), findsOneWidget);
      expect(find.text('Passés ou annulés (137)'), findsOneWidget);
      expect(find.text('Les 20 derniers sur 137.'), findsOneWidget);
      expect(disputeButtons(), findsNWidgets(40));
    });

    testWidgets('an older server: one sentence, and nothing of the rest', (
      t,
    ) async {
      await pump(t, null, about: 'ce qui est compté');
      expect(texts(t), ['Rendez-vous', older]);
    });

    testWidgets('bookings the server counts and nobody can read are not '
        '« none »', (t) async {
      await pump(
        t,
        bookingsJson(
          upcoming: [
            {'id': 'a1'},
          ],
          past: [],
        ),
      );
      expect(find.text('À venir (1)'), findsOneWidget);
      expect(find.text('Aucun rendez-vous à venir.'), findsNothing);
      expect(find.text('Une erreur est survenue. Réessayez.'), findsOneWidget);
      expect(find.text('Aucun rendez-vous passé.'), findsOneWidget);
    });
  });

  group('the counts', () {
    testWidgets('over all the bookings, not the rows shown; what is counted, '
        'and who cancels', (t) async {
      await pump(
        t,
        bookingsJson(
          past: many(20, prefix: 'p'),
          pastTotal: 25,
          counts: {'completed': 18, 'cancelled': 5, 'noShow': 2},
        ),
        about: 'ce qui est compté',
      );
      expect(texts(t).take(6), [
        'Rendez-vous',
        'ce qui est compté',
        'Terminés : 18 ·',
        'Annulés : 5 ·',
        'Absences : 2',
        'Annulés par le client ou par le salon.',
      ]);
    });

    testWidgets('heard as one line, its sentence after it', (t) async {
      final handle = t.ensureSemantics();
      await pump(t, bookingsJson());
      expect(
        find.semantics.byLabel(
          'Terminés : 3 · Annulés : 1 · Absences : 0\n'
          'Annulés par le client ou par le salon.',
        ),
        findsOne,
      );
      handle.dispose();
    });

    testWidgets('not sent: no line', (t) async {
      await pump(t, bookingsJson(counts: null));
      expect(find.textContaining('Terminés :'), findsNothing);
      expect(find.text('Annulés par le client ou par le salon.'), findsNothing);
    });
  });

  group('a row', () {
    Future<void> one(
      WidgetTester t,
      Map<String, dynamic> booking, {
      String? timezone,
      AdminBookingWho Function(AdminBooking b)? who,
    }) => pump(
      t,
      bookingsJson(upcoming: [booking], past: []),
      timezone: timezone,
      who: who,
    );

    for (final (status, word) in [
      ('pending', 'En attente'),
      ('confirmed', 'Confirmé'),
      ('completed', 'Terminé'),
      ('cancelled', 'Annulé'),
      ('noShow', 'Absent'),
      ('teleported', '—'),
    ]) {
      testWidgets('the status « $status » reads « $word »', (t) async {
        await one(t, bookingJson(status: status));
        expect(find.widgetWithText(StatusChip, word), findsOneWidget);
      });
    }

    testWidgets('the hour is the salon’s, whatever the machine’s', (t) async {
      await one(t, bookingJson(), timezone: 'Europe/Paris');
      expect(find.text('12 janv. 2027 à 10:00'), findsOneWidget);
      expect(
        iconButtonNamed(
          'Ouvrir un litige pour le rendez-vous du 12 janv. 2027 à 10:00',
        ),
        findsOneWidget,
      );
    });

    testWidgets('« Ouvrir un litige »: these words on hover; heard once, with '
        'its booking', (t) async {
      final handle = t.ensureSemantics();
      await one(t, bookingJson());
      final button = iconButtonNamed(
        'Ouvrir un litige pour le rendez-vous du 12 janv. 2027 à 09:00',
      );
      expect(find.byTooltip('Ouvrir un litige'), findsOneWidget);
      final node = t.getSemantics(button).getSemanticsData();
      expect(
        node.label,
        'Ouvrir un litige pour le rendez-vous du 12 janv. 2027 à 09:00',
      );
      expect(node.flagsCollection.isButton, isTrue);
      expect(
        find.semantics.byPredicate(
          (node) => node.getSemanticsData().tooltip.isNotEmpty,
          describeMatch: (_) => 'a control with a tooltip',
        ),
        findsNothing,
        reason: 'the tooltip’s words are in the name already',
      );
      final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(t.getCenter(button));
      await t.pumpAndSettle(const Duration(seconds: 1));
      expect(find.text('Ouvrir un litige'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('the price is grouped; without one, « — »', (t) async {
      await one(t, bookingJson());
      expect(find.text('15\u202F000 FCFA'), findsOneWidget);
      await one(t, bookingJson(price: null));
      expect(find.textContaining('FCFA'), findsNothing);
      expect(find.text('—'), findsOneWidget);
    });

    testWidgets('who: a link when it can be opened, plain words when not, '
        '« — » when nothing is known', (t) async {
      await one(t, bookingJson());
      await t.tap(find.widgetWithText(TextButton, 'Salon Belle Vue'));
      expect(pressed, ['who a1']);

      await one(
        t,
        bookingJson(),
        who: (_) => const AdminBookingWho('Mots', muted: true),
      );
      expect(find.byType(TextButton), findsNothing);
      expect(
        t.widget<Text>(find.text('Mots')).style!.color,
        AppColors.textTertiary,
      );

      await one(t, bookingJson(), who: (_) => const AdminBookingWho(null));
      expect(find.byType(TextButton), findsNothing);
      expect(find.text('—'), findsOneWidget);
    });

    for (final (what, dispute, pill, heard, opens) in [
      ('none', null, null, null, true),
      (
        'open',
        bookingDisputeJson(),
        'Litige ouvert',
        'Litige ouvert. Voir le litige du rendez-vous du 12 janv. 2027 à 09:00',
        false,
      ),
      (
        'resolved',
        bookingDisputeJson(status: 'resolved'),
        'Litige résolu',
        'Litige résolu. Voir le litige du rendez-vous du 12 janv. 2027 à 09:00',
        true,
      ),
      (
        'in a state this build does not know',
        bookingDisputeJson(status: 'frozen'),
        '—',
        'Voir le litige du rendez-vous du 12 janv. 2027 à 09:00',
        true,
      ),
    ]) {
      testWidgets('its dispute, $what', (t) async {
        final handle = t.ensureSemantics();
        await one(t, bookingJson(dispute: dispute));
        expect(find.textContaining('Litige'), switch (pill) {
          'Litige ouvert' || 'Litige résolu' => findsOneWidget,
          _ => findsNothing,
        });
        expect(disputeButtons(), opens ? findsOneWidget : findsNothing);
        if (pill != null) {
          final link = find.widgetWithText(TextButton, pill);
          expect(t.getSemantics(link).label, heard);
          await t.tap(link);
          expect(pressed, ['see d1']);
        }
        if (opens) {
          pressed.clear();
          await t.tap(disputeButtons());
          expect(pressed, ['open a1']);
        }
        handle.dispose();
      });
    }

    testWidgets('heard as one sentence, whose missing parts are not said', (
      t,
    ) async {
      final handle = t.ensureSemantics();
      await one(t, bookingJson(dispute: bookingDisputeJson()));
      expect(
        find.semantics.byLabel(
          'Rendez-vous du 12 janv. 2027 à 09:00. Confirmé. '
          '15\u202F000 FCFA. Salon Belle Vue. Litige ouvert.',
        ),
        findsOne,
      );
      // Drawn, and not said a second time on its own.
      expect(find.semantics.byLabel('12 janv. 2027 à 09:00'), findsNothing);
      expect(find.semantics.byLabel('Confirmé'), findsNothing);

      await one(
        t,
        bookingJson(
          status: 'teleported',
          price: null,
          dispute: bookingDisputeJson(status: 'frozen'),
        ),
        who: (_) => const AdminBookingWho(null),
      );
      expect(
        find.semantics.byLabel('Rendez-vous du 12 janv. 2027 à 09:00.'),
        findsOne,
      );
      expect(find.semantics.byLabel('—'), findsNothing);
      handle.dispose();
    });
  });

  group('the focus', () {
    Finder who(String name) => find.widgetWithText(TextButton, name);

    /// Whether the focus is inside [control].
    bool on(WidgetTester t, Finder control) {
      final wanted = t.element(control);
      var found = false;
      FocusManager.instance.primaryFocus!.context!.visitAncestorElements((e) {
        found = e == wanted;
        return !found;
      });
      return found;
    }

    final bookings = bookingsJson(
      upcoming: [
        bookingJson(
          dispute: bookingDisputeJson(status: 'resolved'),
          salon: bookingSalonJson(name: 'Premier'),
        ),
        bookingJson(
          id: 'a2',
          at: '2027-01-13T09:00:00.000Z',
          dispute: bookingDisputeJson(id: 'd2'),
          salon: bookingSalonJson(name: 'Second'),
        ),
      ],
      past: [],
    );
    Finder open(String day) => iconButtonNamed(
      'Ouvrir un litige pour le rendez-vous du $day janv. 2027 à 09:00',
    );

    for (final (shape, width) in [('one line', 1000.0), ('two lines', 540.0)]) {
      testWidgets('Tab, on $shape: for each booking who, the pill, « Ouvrir '
          'un litige »', (t) async {
        await pump(t, bookings);
        t.view.physicalSize = Size(width, 3200);
        await t.pumpAndSettle();
        final pill = find.widgetWithText(TextButton, 'Litige résolu');
        expect(
          t.getCenter(who('Premier')).dy,
          shape == 'one line'
              ? closeTo(t.getCenter(pill).dy, 1)
              : greaterThan(t.getCenter(pill).dy),
          reason: 'the scenario',
        );
        for (final control in [
          who('Premier'),
          pill,
          open('12'),
          who('Second'),
          find.widgetWithText(TextButton, 'Litige ouvert'),
        ]) {
          await t.sendKeyEvent(LogicalKeyboardKey.tab);
          await t.pump();
          expect(on(t, control), isTrue, reason: '$control');
        }
      });
    }

    testWidgets('a control pressed with the mouse takes it', (t) async {
      await pump(t, bookings);
      for (final control in [
        who('Second'),
        find.widgetWithText(TextButton, 'Litige résolu'),
        open('12'),
      ]) {
        await t.tap(control);
        await t.pump();
        expect(on(t, control), isTrue, reason: '$control');
      }
    });

    testWidgets('focusDispute: the pill of an open one, else « Ouvrir un '
        'litige »; a booking not shown moves nothing', (t) async {
      await pump(t, bookings);
      card.currentState!.focusDispute('a2');
      await t.pump();
      expect(on(t, find.widgetWithText(TextButton, 'Litige ouvert')), isTrue);
      card.currentState!.focusDispute('a1');
      await t.pump();
      expect(on(t, open('12')), isTrue);
      card.currentState!.focusDispute('elsewhere');
      await t.pump();
      expect(on(t, open('12')), isTrue);
    });

    testWidgets('focusDispute brings the booking into view', (t) async {
      await pump(t, bookingsJson(upcoming: many(20), past: []));
      t.view.physicalSize = const Size(1000, 400);
      await t.pumpAndSettle();
      expect(disputeButtons().last.hitTestable(), findsNothing);
      card.currentState!.focusDispute('b19');
      await t.pumpAndSettle();
      expect(disputeButtons().last.hitTestable(), findsOneWidget);
    });
  });
}
