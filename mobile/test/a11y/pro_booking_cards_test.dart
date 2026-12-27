import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:myweli/core/di/dependency_injection.dart';
import 'package:myweli/services/mock/mock_auth_service.dart';
import 'package:myweli/services/mock/mock_pro_team_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/booked_cards.dart';
import '../support/fonts.dart';
import '../support/frozen_clock.dart';
import '../support/sign_in.dart';
import '_a11y.dart';

/// A booking's card on « Ma journée », « Calendrier » and in the list, with
/// real services, at every width and at 200 % (docs/design/pro-cards-name-
/// services.md §3.3, §3.4).
///
/// **What was broken, measured on 2026-12-27 at 360 dp × 2×.** The status stood
/// beside the text of the two last and left it 100 dp: « 1 servic / e »,
/// « 180 00 / 0 FCFA », « Jean Kou… », and « Mariam Traoré » drawn as nothing
/// beside « · 1 absence ». `layout_test.dart` opens both screens and saw none
/// of it: the calendar on a day with no booking, the list with no client who
/// has an absence.
///
/// So every word of every card is asked about by name.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('fr_FR', null);
    await loadRealFonts();
    SharedPreferences.setMockInitialValues({'myweli_push_asked': true});
    serviceLocator
      ..authService = MockAuthService()
      ..proService = BookedCardsService()
      ..proTeamService = MockProTeamService();
  });

  for (final where in CardScreen.values) {
    for (final width in const <double>[360, 375, 390]) {
      for (final scale in const <double>[1, 2]) {
        final at = '${where.label}, ${width.toInt()}dp × ${scale.toInt()}×';

        testWidgets('$at: every word whole, nothing cut', (tester) async {
          freezeClock(kCardsNow);
          final auth = await signInPro(tester);
          await pumpPushedAtWidth(
            tester,
            width: width,
            scale: scale,
            height: 4000,
            providers: bookedCardsProviders(auth),
            subject: where.screen,
            rounds: 4,
          );
          await where.reach(tester);
          expect(where.cards, findsNWidgets(kBookedCards.length));
          expect(tester.takeException(), isNull, reason: at);

          expectNoLegibilityCrush(tester, context: at);
          expectNoUndeclaredTruncation(tester, context: at);
          expectNoVerticalClip(tester, context: at);
          expectNoGluedTokenBreaks(tester, context: at);

          for (var i = 0; i < kBookedCards.length; i++) {
            final card = where.cards.at(i);
            // The card is the target. Not the screen's guideline: a day of the
            // month is 46.9 dp wide at 360, which the calendar's own spec says.
            expect(tester.getSize(card).height, greaterThanOrEqualTo(48));
            expect(where.texts(tester, i), contains(kBookedCardServices[i]));
            for (final p in tester.renderObjectList<RenderParagraph>(
              find.descendant(of: card, matching: find.byType(RichText)),
            )) {
              final text = p.text.toPlainText();
              expect(p.didExceedMaxLines, isFalse, reason: '« $text », $at');
              // A chip's label is one line by design; the rest may wrap, and
              // only between its words.
              if (p.maxLines != 1 &&
                  p.softWrap &&
                  find.text(text).evaluate().isNotEmpty) {
                expectNoMidWordBreak(tester, text, at, within: card);
              }
            }
          }

          if (where != CardScreen.journal) return;
          // The time gives way to a word it leaves no room for, and to nothing
          // else: « Photorajeunissement » is 235 dp at 2×, beside a time that
          // leaves 195 at 360 and 225 at 390.
          for (final (i, a) in kBookedCards.indexed) {
            final card = where.cards.at(i);
            Rect rect(String text) => tester.getRect(
              find.descendant(of: card, matching: find.text(text)),
            );
            final name = rect(a.clientDisplayName!);
            final start = rect('${a.appointmentDate.hour}:00');
            if (scale == 2 && i == 3) {
              expect(start.bottom, lessThanOrEqualTo(name.top), reason: at);
            } else {
              expect(start.right, lessThanOrEqualTo(name.left), reason: at);
            }
          }
        });
      }
    }
  }
}
