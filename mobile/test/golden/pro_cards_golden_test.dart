import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:myweli/core/di/dependency_injection.dart';
import 'package:myweli/core/utils/app_clock.dart';
import 'package:myweli/services/mock/mock_auth_service.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/booked_cards.dart';
import '../support/golden.dart';
import '../support/sign_in.dart';

/// The three screens of MyWeli Pro that name what was booked, on the day of
/// [kBookedCards] (docs/design/pro-cards-name-services.md §3, §8).
///
/// « Calendrier » had no picture with a booking in it: its card broke
/// « 180 00 / 0 FCFA » at 200 %, and nothing showed it.
void main() {
  group('goldens', () {
    setUpAll(() async {
      AppClock.freeze(kCardsNow);
      await loadRealFonts();
      await initializeDateFormatting('fr_FR', null);
      SharedPreferences.setMockInitialValues({'myweli_push_asked': true});
      serviceLocator
        ..authService = MockAuthService()
        ..proService = BookedCardsService();
    });
    setUp(() => AppClock.freeze(kCardsNow));
    tearDown(AppClock.restore);

    for (final (where, name, height, tall) in [
      (CardScreen.journal, 'pro_cards_journal', 920.0, 1700.0),
      (CardScreen.calendar, 'pro_cards_calendar', 1400.0, 2220.0),
      (CardScreen.list, 'pro_cards_list', 980.0, 1940.0),
    ]) {
      for (final scale in const [1.0, 2.0]) {
        final file = '${name}_w360${scale > 1 ? '_x2' : ''}';
        testWidgets(file, (tester) async {
          goldenSurface(
            tester,
            size: Size(360, scale > 1 ? tall : height),
            scale: scale,
          );
          final auth = await signInPro(tester);
          await tester.pumpWidget(
            MultiProvider(
              providers: bookedCardsProviders(auth),
              child: goldenApp(home: where.screen),
            ),
          );
          await settleMocks(tester, rounds: 4);
          await where.reach(tester);
          // The last one, whole: a picture that stops before it shows less
          // than it says.
          expect(where.cards, findsNWidgets(kBookedCards.length));
          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile('goldens/$file.png'),
          );
        });
      }
    }
  }, skip: kGoldensSkip);
}
