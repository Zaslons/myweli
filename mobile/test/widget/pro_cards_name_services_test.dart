import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:myweli/core/di/dependency_injection.dart';
import 'package:myweli/core/theme/app_theme.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/models/appointment.dart';
import 'package:myweli/models/service.dart';
import 'package:myweli/providers/pro_auth_provider.dart';
import 'package:myweli/services/mock/mock_auth_service.dart';
import 'package:myweli/services/mock/mock_data.dart';
import 'package:myweli/services/mock/mock_pro_team_service.dart';
import 'package:myweli/widgets/pro/pro_booking_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/booked_cards.dart';
import '../support/fonts.dart';
import '../support/frozen_clock.dart';
import '../support/pump_app.dart';
import '../support/settle.dart';
import '../support/sign_in.dart';
import '../support/surface.dart';

/// « Ma journée », « Calendrier » and the list of MyWeli Pro name what was
/// booked (docs/design/pro-cards-name-services.md §3, §8). They counted it:
/// « 1 prestation » on the first, « 1 service » on the two others — and a
/// booking can be accepted from the first without being opened.
void main() {
  final salon = BookedCardsService();

  setUpAll(() async {
    await initializeDateFormatting('fr_FR', null);
    await loadRealFonts();
    SharedPreferences.setMockInitialValues({'myweli_push_asked': true});
    serviceLocator
      ..authService = MockAuthService()
      ..proService = salon
      ..proTeamService = MockProTeamService();
  });

  setUp(
    () => salon
      ..cards = kBookedCards
      ..catalogueReads = 0,
  );

  Future<({ProAuthProvider auth, GoRouter router})> open(
    WidgetTester tester,
    CardScreen where, {
    String email = 'jean@salon-excellence.test',
  }) async {
    pinSurface(tester, size: const Size(360, 3000));
    freezeClock(kCardsNow);
    final auth = await signInPro(tester, email: email);
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => where.screen),
        GoRoute(
          path: '/pro/appointment/:id',
          builder: (_, state) =>
              Scaffold(body: Text('Ouvert : ${state.pathParameters['id']}')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      wrapApp(
        theme: AppTheme.themeData(fontFamily: kRealFont),
        providers: bookedCardsProviders(auth),
        routerConfig: router,
      ),
    );
    await settleMocks(tester, rounds: 4);
    await where.reach(tester);
    return (auth: auth, router: router);
  }

  for (final where in CardScreen.values) {
    group(where.label, () {
      testWidgets('every service of each booking, in the order it was '
          'booked, and no count', (tester) async {
        await open(tester, where);
        expect(where.cards, findsNWidgets(kBookedCards.length));
        for (final (i, services) in kBookedCardServices.indexed) {
          expect(
            where.texts(tester, i),
            contains(services),
            reason: kBookedCards[i].clientDisplayName,
          );
          expect(
            where.texts(tester, i),
            isNot(contains(matches(RegExp(r'^\d+\s(prestation|service)s?$')))),
          );
        }
      });

      // « service1 » was « Le nom d'avant » when it was booked: today's name
      // comes first. The rest is the rule of « Détails », case by case.
      testWidgets('a name for each: today’s, the one kept, or that it was '
          'deleted', (tester) async {
        salon.cards = [
          bookedCard(0, 'A', ['service1', 'Tresses']),
          bookedCard(1, 'B', ['service1', 'x9'], kept: false),
          bookedCard(2, 'C', []),
        ];
        await open(tester, where);
        expect(where.texts(tester, 0), contains('Coupe Homme, Tresses'));
        expect(
          where.texts(tester, 1),
          contains('Coupe Homme, Prestation supprimée'),
        );
        // No service, no line: not an empty one, which would be a gap.
        expect(where.texts(tester, 2), isNot(contains('')));
      });

      testWidgets('another salon’s booking: this one’s names are not used; '
          'with none kept, « prestation » is the word', (tester) async {
        const other = SalonId('provider2');
        salon.cards = [
          bookedCard(0, 'A', ['service1', 'Tresses'], salon: other),
          bookedCard(1, 'B', ['service1', 'x9'], kept: false, salon: other),
        ];
        await open(tester, where);
        expect(where.texts(tester, 0), contains('Le nom d’avant, Tresses'));
        expect(where.texts(tester, 1), contains('2\u00a0prestations'));
      });

      testWidgets('renamed in « Services »: the card follows', (tester) async {
        final at = MockData.providers.indexWhere((p) => p.id == 'provider1');
        final before = MockData.providers[at];
        addTearDown(() => MockData.providers[at] = before);

        final page = await open(tester, where);
        MockData.providers[at] = before.copyWith(
          services: [
            for (final Service s in before.services)
              s.id == 'service1' ? s.copyWith(name: 'Coupe et brushing') : s,
          ],
        );
        await tester.runAsync(page.auth.refreshMembership);
        await settleMocks(tester);
        expect(where.texts(tester, 0), contains('Coupe et brushing'));
      });

      testWidgets('a tap opens the booking', (tester) async {
        await open(tester, where);
        await tester.tap(find.text('Mariam Traoré'));
        await settleMocks(tester);
        expect(find.text('Ouvert : card2'), findsOneWidget);
      });
    });
  }

  // The two cards say the same, but for their title. « Calendrier » had no
  // client.
  for (final (where, title) in [
    (CardScreen.calendar, '12:00'),
    (CardScreen.list, 'mercredi 11 mars 2026 à 12:00'),
  ]) {
    testWidgets('${where.label}: when, who, what, for how much, and where it '
        'stands', (tester) async {
      await open(tester, where);
      expect(where.texts(tester, 2), [
        title,
        'Mariam Traoré',
        'Tresses africaines avec rajouts et perles, Manucure',
        '45\u202f000 FCFA',
        'En attente',
        '1\u00a0absence',
      ]);
    });

    testWidgets('${where.label}: a card is one button, read in the order it '
        'is drawn', (tester) async {
      final semantics = tester.ensureSemantics();
      await open(tester, where);
      final node = tester.getSemantics(
        find.descendant(
          of: find.byType(ProBookingCard).at(2),
          matching: find.text('Mariam Traoré'),
        ),
      );
      final data = node.getSemanticsData();
      expect(data.flagsCollection.isButton, isTrue);
      expect(data.hasAction(SemanticsAction.tap), isTrue);
      expect(data.label.split('\n'), where.texts(tester, 2));
      semantics.dispose();
    });
  }

  // The server refuses them the catalogue's own read
  // (`GET /providers/{id}/services`): the day asks for none.
  testWidgets('a Collaborateur’s own day names them too, and reads no '
      'catalogue', (tester) async {
    final page = await open(
      tester,
      CardScreen.journal,
      email: 'sonia.staff@myweli.test',
    );
    expect(page.auth.isStaff, isTrue, reason: 'or this is the owner again');
    expect(find.text('Votre planning'), findsOneWidget);
    for (final (i, services) in kBookedCardServices.indexed) {
      expect(CardScreen.journal.texts(tester, i), contains(services));
    }
    expect(salon.catalogueReads, 0);
  });

  // The names come from the card itself, whoever draws it.
  testWidgets('the card alone follows a rename', (tester) async {
    final at = MockData.providers.indexWhere((p) => p.id == 'provider1');
    final before = MockData.providers[at];
    addTearDown(() => MockData.providers[at] = before);
    freezeClock(kCardsNow);
    final auth = await signInPro(tester);
    await tester.pumpWidget(
      wrapApp(
        providers: bookedCardsProviders(auth),
        home: Scaffold(
          body: ProBookingCard(
            booking: kBookedCards.first,
            title: '10:00',
            onTap: () {},
          ),
        ),
      ),
    );
    expect(find.text('Coupe Homme'), findsOneWidget);
    MockData.providers[at] = before.copyWith(services: const []);
    await tester.runAsync(auth.refreshMembership);
    await tester.pump();
    expect(find.text('Le nom d’avant'), findsOneWidget);
  });

  test('five bookings, one line of services each', () {
    expect(kBookedCardServices, hasLength(kBookedCards.length));
    expect({
      for (final Appointment a in kBookedCards) a.serviceIds.length,
    }, containsAll(<int>[1, 2, 5]));
  });
}
