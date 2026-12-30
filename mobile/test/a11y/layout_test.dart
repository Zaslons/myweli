import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:myweli/core/config/feature_flags.dart';
import 'package:myweli/core/di/dependency_injection.dart';
import 'package:myweli/core/theme/app_theme.dart';
import 'package:myweli/core/utils/app_clock.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/models/revenue_analytics.dart';
import 'package:myweli/models/team_invitation.dart';
import 'package:myweli/models/team_member.dart';
import 'package:myweli/providers/appointment_provider.dart';
import 'package:myweli/providers/favorites_provider.dart';
import 'package:myweli/providers/locality_provider.dart';
import 'package:myweli/providers/notifications_provider.dart';
import 'package:myweli/providers/pro_appointment_provider.dart';
import 'package:myweli/providers/pro_auth_provider.dart';
import 'package:myweli/providers/pro_availability_provider.dart';
import 'package:myweli/providers/pro_dashboard_provider.dart';
import 'package:myweli/providers/pro_journal_provider.dart';
import 'package:myweli/providers/pro_revenue_provider.dart';
import 'package:myweli/providers/pro_reviews_provider.dart';
import 'package:myweli/providers/pro_service_provider.dart';
import 'package:myweli/providers/pro_team_provider.dart';
import 'package:myweli/providers/provider_provider.dart';
import 'package:myweli/screens/appointments/my_bookings_screen.dart';
import 'package:myweli/screens/auth/otp_verify_screen.dart';
import 'package:myweli/screens/booking/booking_confirmation_screen.dart';
import 'package:myweli/screens/booking/booking_hub_screen.dart';
import 'package:myweli/screens/home/home_screen.dart';
import 'package:myweli/screens/missing/missing_page_screen.dart';
import 'package:myweli/screens/notifications/notifications_screen.dart';
import 'package:myweli/screens/provider/appointments/appointment_calendar_view.dart';
import 'package:myweli/screens/provider/appointments/appointment_list_screen.dart';
import 'package:myweli/screens/provider/appointments/pro_appointment_detail_screen.dart';
import 'package:myweli/screens/provider/appointments/pro_manual_booking_screen.dart';
import 'package:myweli/screens/provider/availability/availability_screen.dart';
import 'package:myweli/screens/provider/dashboard/dashboard_screen.dart';
import 'package:myweli/screens/provider/earnings/revenue_detail_screen.dart';
import 'package:myweli/screens/provider/earnings/revenue_ledger_screen.dart';
import 'package:myweli/screens/provider/earnings/revenue_screen.dart';
import 'package:myweli/screens/provider/reviews/reviews_screen.dart';
import 'package:myweli/screens/providers/provider_detail_screen.dart';
import 'package:myweli/screens/providers/provider_list_screen.dart';
import 'package:myweli/screens/providers/salon_reviews_screen.dart';
import 'package:myweli/services/mock/mock_data.dart';
import 'package:myweli/widgets/common/commune_pill.dart';
import 'package:myweli/widgets/common/legal_consent_text.dart';
import 'package:myweli/widgets/common/timed_cached_image.dart';
import 'package:myweli/widgets/home/announcement_stories.dart';
import 'package:myweli/widgets/notifications/notification_tile.dart';
import 'package:myweli/widgets/provider/provider_card.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fonts.dart';
import '../support/frozen_clock.dart';
import '../support/revenue_fixtures.dart';
import '../support/revenue_service.dart';
import '../support/secure_storage.dart';
import '../support/settle.dart';
import '../support/sign_in.dart';
import '../support/tab_flows.dart';
import '_a11y.dart';
import '_fixtures.dart' show useLargeAmounts;

/// **A width is not all widths** (docs/design/mobile-a11-width.md, SYSTEM.md §10).
///
/// §10 defines `compact` as a RANGE. It said "everything under 600dp, with no floor" when this gate was written; C6 gave it one, so it now reads 360–599 —
/// and every rendering test in this repo measured a single point inside it:
/// `kGoldenPhone`, 390×844, an iPhone 14. The modal Android device in Côte
/// d'Ivoire is **360dp** (Tecno/Infinix/itel at 720×1600), and 375 is every
/// small iPhone. Two of the three widths §10 promises had never been rendered
/// once, by anything.
///
/// This file renders all three, at 1× and at 2× text (§13.3 — 200% is a
/// first-class input, not an edge case), and asserts three things per screen:
///
///  **A** nothing overflowed — `tester.takeException()`;
///  **B** no text is cut off without saying so — [expectNoUndeclaredTruncation];
///  **C** the screen actually rendered its content.
///
/// ## C is not a formality, and it is the assertion most likely to be deleted
///
/// A width gate that lands on an empty state measures the padding around
/// « Aucun rendez-vous » and reports green. Two subjects here reach their empty
/// state by default: `AppointmentListScreen`'s « Liste » tab opens on
/// « Aujourd'hui », whose bounds `MockData` never seeds (`provider1` sits at
/// `now + 2d`, `now - 10d`, `now - 7d` — never today), and `HomeScreen` hides
/// BOTH of the headings this slice is about behind `isAuthenticated`
/// (`home_screen.dart:234,330`), so the signed-out pump the goldens use never
/// rendered either one. §20 names this vacuity twice; C is what makes the
/// difference visible.
///
/// ## Why the loops are outside `testWidgets`, measured
///
/// `_overflowReportNeeded` latches false the first time a RenderFlex reports,
/// and only `reassemble()` resets it (`debug_overflow_indicator.dart:127,327`).
/// `pumpWidget` re-uses the render objects, so a width loop INSIDE one test
/// measures the first width and silently skips the rest.
///
/// This is not a reading of the source — it was run, on the OTP screen, which
/// overflows at 360 AND at 375:
///
/// ```text
///   PROBE outside 360.0 -> reported     one testWidgets per width
///   PROBE outside 375.0 -> reported
///   PROBE inside  360.0 -> reported     one testWidgets, looping
///   PROBE inside  375.0 -> NO REPORT    ← the bug is still there
/// ```
///
/// So the tidier-looking shape is green at 375 about a screen that is broken at
/// 375. One `testWidgets` per (width, scale) gives each configuration a fresh
/// binding, and names itself in the failure output. **Do not collapse it.**
///
/// DI note: this file calls `setupDependencyInjection()` and hand-assigns
/// nothing. The locator's fields are `late final` — assignable once per isolate
/// — so it is one or the other, never both.
void main() {
  /// The three points §10's `compact` range actually has to hold.
  const widths = <double>[360, 375, 390];

  /// 1× and the §13.3 floor. Not a sweep: 2× is where a layout that cannot grow
  /// gives up, and 1× is where it must already be correct.
  const scales = <double>[1, 2];

  setUpAll(() async {
    // Before `setupDependencyInjection()`: several mocks seed clock-relative
    // data in instance-field initialisers, which run at construction, and the
    // locator's fields are `late final`. `AppClock.freeze` directly rather than
    // `freezeClock`, which needs an `addTearDown` that `setUpAll` does not have.
    AppClock.freeze(kFixedNow);
    await initializeDateFormatting('fr_FR', null);
    // **The gate measures text, so it has to measure the REAL typeface.** With
    // nothing loaded, `flutter_test` draws every glyph as a square of the font
    // size: « Semaine », « À venir » and « Annulés » all come out 98.7dp, and
    // « Aujourd'hui » comes out 155.1dp against Roboto's 72.2. The first run of
    // this file used that fallback and reported three tab labels as clipped
    // that fit with room to spare. See test/support/fonts.dart.
    await loadRealFonts();
    _seedPrefs();
    stubSecureStorage(); // else the session read throws, ON SCREEN
    setupDependencyInjection();
  });

  tearDownAll(AppClock.restore);

  setUp(() {
    freezeClock(kFixedNow);
    // B7.10 — the amounts that can break: seven digits a booking, eight in a
    // total (SYSTEM §21 row 96). After `freezeClock`, which re-seeds the
    // bookings — applied once in setUpAll, it was wiped before every subject.
    useLargeAmounts();
    // Re-seeded per test as well: `HomeScreen` writes its selected commune
    // back through `SharedPreferences`, and the favourites below are read from
    // the same store — one screen's write is the next test's fixture otherwise.
    _seedPrefs();
  });

  for (final width in widths) {
    for (final scale in scales) {
      final at = '${width.toInt()}dp × ${scale.toInt()}× text';

      // ---- the two OTP screens ------------------------------------------
      //
      // Six 50dp boxes with 4dp gutters inside a 24dp page padding need 388dp,
      // and the padding is symmetric — so the row wants 388 + 48 = 436 and gets
      // the screen width. It is the cleanest arithmetic overflow in the app, and
      // it is invisible at 390 by 2dp of luck.
      //
      // Neither screen is routed today (`app_router.dart` declares no
      // `/verify-otp`), so this is the PROOF case rather than the headline —
      // recorded as such in the spec, because a gate justified by a story that
      // does not happen is worse than no gate.

      testWidgets('the consumer OTP screen fits $at', (tester) async {
        await pumpAtWidth(
          tester,
          width: width,
          scale: scale,
          home: OtpVerifyScreen(phoneNumber: kConsumerPhone),
          rounds: 1,
        );

        expect(
          find.byType(TextField),
          findsNWidgets(6),
          reason:
              'C: the six-box code row is the subject — without it this '
              'test is about an empty Scaffold',
        );
        _expectOtpRowFitsTheFloor(tester, width: width, at: at);
        expectNoUndeclaredTruncation(
          tester,
          context: 'the consumer OTP at $at',
        );
        expectNoLegibilityCrush(tester, context: 'the consumer OTP at $at');
        expectNoVerticalClip(tester, context: 'the consumer OTP at $at');
        expectNoGluedTokenBreaks(tester, context: 'the consumer OTP at $at');
        // **Unpushed, but not ungated.** A root bar draws no leading, so it is
        // 48dp WIDER than a pushed one — and then spends it on actions. The
        // device run found « Tableau de b… » here while the corpus run, which
        // pumps an action-less pushed bar, read it green.
        expectAppBarTitleWhole(tester, at: 'the consumer OTP at $at');
        expect(tester.takeException(), isNull, reason: 'A: $at');

        await _disposeTimers(tester);
      });

      // ---- « Revenus », its detail, its ledger (pro-revenue-analytics §4.12)
      //
      // The figures that can break — seven and eight digits, the longest
      // labels §3.3 prints — at every width and both scales: the grid goes
      // one per row when a tile's texts would not fit (measured, §4.5), the
      // chips wrap, an amount never breaks inside its number, every target
      // is 48dp, the chart included (one node).
      FakeRevenueService large() =>
          FakeRevenueService()..analytics = (_) => revenueLargeJson();

      Future<void> pumpRevenueAt(WidgetTester tester, Widget subject) async {
        final auth = await signInPro(tester);
        await pumpPushedAtWidth(
          tester,
          width: width,
          scale: scale,
          height: 2400,
          providers: [
            ChangeNotifierProvider<ProAuthProvider>.value(value: auth),
            ChangeNotifierProvider(
              create: (_) => ProRevenueProvider(service: large()),
            ),
          ],
          subject: subject,
        );
      }

      void expectRevenueWhole(WidgetTester tester, String where) {
        expectNoUndeclaredTruncation(tester, context: '$where at $at');
        expectNoLegibilityCrush(tester, context: '$where at $at');
        expectNoVerticalClip(tester, context: '$where at $at');
        expectNoGluedTokenBreaks(tester, context: '$where at $at');
        expectAppBarTitleWhole(tester, at: '$where at $at');
        expect(tester.takeException(), isNull, reason: 'A: $where at $at');
      }

      testWidgets('« Revenus » fits $at', (tester) async {
        await pumpRevenueAt(tester, const RevenueScreen());
        expect(find.text('Réalisé'), findsOneWidget, reason: 'C');
        expectNoMidWordBreak(tester, '12\u202F345\u202F678 FCFA', at);
        expectRevenueWhole(tester, 'Revenus');
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));

        // Further down: the chart, « Répartition », the ledger preview.
        await tester.scrollUntilVisible(
          find.text('Marie-Laure Kouassi-Ouattara'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expectRevenueWhole(tester, 'Revenus, its rows');
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      });

      testWidgets('a detail of « Revenus » fits $at', (tester) async {
        await pumpRevenueAt(
          tester,
          const RevenueDetailScreen(
            axis: RevenueAxis.service,
            rowKey: 'svc_tresses',
          ),
        );
        expect(find.text('Réalisé'), findsOneWidget, reason: 'C');
        expectRevenueWhole(tester, 'a revenue detail');
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      });

      testWidgets('the revenue ledger fits $at', (tester) async {
        await pumpRevenueAt(
          tester,
          const RevenueLedgerScreen(routeQuery: {'period': 'month'}),
        );
        expect(
          find.text('Fatou B. · Tresses · Awa Koné'),
          findsOneWidget,
          reason: 'C',
        );
        expectRevenueWhole(tester, 'the revenue ledger');
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      });

      // ---- the pro appointment list -------------------------------------
      //
      // The same four-tab shape, one screen over, plus the two taps that make
      // it exist at all. See [_openProList].

      testWidgets('the pro appointment tabs fit $at', (tester) async {
        final auth = await signInPro(tester);
        await pumpPushedAtWidth(
          tester,
          width: width,
          scale: scale,
          providers: [
            ChangeNotifierProvider<ProAuthProvider>.value(value: auth),
            ChangeNotifierProvider(create: (_) => ProAppointmentProvider()),
          ],
          // pushed the way the product enters it — pro_journal_screen.dart:89.
          subject: const AppointmentListScreen(),
        );
        await openProList(tester);

        expectNoUndeclaredTruncation(
          tester,
          context: 'the pro appointment list at $at',
        );
        expectNoLegibilityCrush(
          tester,
          context: 'the pro appointment list at $at',
        );
        expectNoVerticalClip(
          tester,
          context: 'the pro appointment list at $at',
        );
        expectNoGluedTokenBreaks(
          tester,
          context: 'the pro appointment list at $at',
        );
        expectAppBarTitleWhole(tester, at: 'the pro appointment list at $at');
        expect(tester.takeException(), isNull, reason: 'A: $at');
      });

      // ---- the pro CALENDAR tab (A14c §18) ------------------------------
      //
      // **The screen row 75 says nothing has ever measured, and the reason it
      // escaped is one line long.** Calendrier is `TabController` index 0 — the
      // default, what renders on first pump — and both instruments pointed at
      // this screen call `openProList(tester)` as their second statement, whose
      // entire job is to tap from Calendrier to Liste. The subject above and
      // `pro_screens_golden_test.dart:345` each navigate off the calendar
      // before measuring anything.
      //
      // So this subject is the one above **minus** a line, not plus one.
      //
      // Row 75's claim under test: `table_calendar` hard-codes
      // `daysOfWeekHeight: 16.0` around a ~20dp line and sums it into a
      // `SizedBox(height:)` — so « L M M J V S D » is clipped at 1×, today,
      // on a shipped pro screen.

      // ---- pro manual booking, with a date actually IN the field ---------
      //
      // A14b left this as an open question and said so rather than claiming
      // otherwise: *"Whether « 15/01/2024 » at 2× wraps or overflows depends on
      // the ICU break opportunity at `/`. **Not measured.**"*
      //
      // The subject has to pump a SELECTED date, and that is the whole trick:
      // the placeholders are « Date » and « Heure », four and five characters,
      // which fit at any scale and would pass vacuously — the exact failure
      // mode this campaign has hit four times. `initialDateTime` puts
      // « 15/01/2026 » in the field instead, ten characters with a padded
      // day AND month, in an `Expanded` half of a 360dp row beside an icon
      // that does not scale.
      testWidgets('the pro manual booking DATE row fits $at', (tester) async {
        final auth = await signInPro(tester);
        await pumpPushedAtWidth(
          tester,
          width: width,
          scale: scale,
          providers: [
            ChangeNotifierProvider<ProAuthProvider>.value(value: auth),
            ChangeNotifierProvider(create: (_) => ProServiceProvider()),
            ChangeNotifierProvider(create: (_) => ProAppointmentProvider()),
          ],
          // pushed the way the product enters it — pro_journal_screen.dart:107.
          subject: ProManualBookingScreen(
            initialDateTime: DateTime(2026, 1, 15, 14, 30),
          ),
        );

        // C — the date must actually be rendered, or this measures two
        // placeholders and certifies nothing.
        expect(
          find.text('15/01/2026'),
          findsOneWidget,
          reason: 'C: the selected date must be IN the field at $at',
        );

        // B7.10 — the date is one token with no glued space, so the glued
        // sweep cannot see it (SYSTEM §21 row 96): it is named.
        expectNoMidWordBreak(
          tester,
          '15/01/2026',
          'the pro manual booking date row at $at',
        );
        expectNoUndeclaredTruncation(
          tester,
          context: 'the pro manual booking date row at $at',
        );
        expectNoLegibilityCrush(
          tester,
          context: 'the pro manual booking date row at $at',
        );
        expectNoVerticalClip(
          tester,
          context: 'the pro manual booking date row at $at',
        );
        expectNoGluedTokenBreaks(
          tester,
          context: 'the pro manual booking date row at $at',
        );
        expectAppBarTitleWhole(
          tester,
          at: 'the pro manual booking date row at $at',
        );
        expect(tester.takeException(), isNull, reason: 'A: $at');
      });

      // ---- the pro availability screen, measured for the FIRST time ------
      //
      // A14d adds two preset rows to this screen and A14e rebuilds its
      // blocked-dates half — and until now it had **no golden and no subject
      // here**, on either instrument. Row 75's species exactly: a shipped pro
      // screen nobody had ever measured.
      //
      // It is a tall scroll of cards, so the risk is not the page overflowing
      // but a CARD's own row doing it — an icon that does not text-scale beside
      // a title that does (row 68), and now two `Wrap`s of chips whose labels
      // (« 1 mois », « Aucun ») grow while the chip padding does not.
      testWidgets('the pro AVAILABILITY screen fits $at', (tester) async {
        final auth = await signInPro(tester);
        await pumpPushedAtWidth(
          tester,
          width: width,
          scale: scale,
          providers: [
            ChangeNotifierProvider<ProAuthProvider>.value(value: auth),
            ChangeNotifierProvider(create: (_) => ProAvailabilityProvider()),
          ],
          // pushed the way the product enters it — dashboard_screen.dart:324.
          subject: const AvailabilityScreen(),
        );

        // C — something POSITIVE, per the calendar subject's own lesson: a
        // bare absence finder proved useless there. « Fenêtre de réservation »
        // is A14d's new card and « Temps de battement » the one beside it, so
        // both drawing means the screen assembled rather than erroring into an
        // empty scroll.
        expect(
          find.text('Fenêtre de réservation'),
          findsOneWidget,
          reason: 'C: A14d\'s window card must be on screen at $at',
        );

        // B7.2 — « Mard/i » broke in the pause rows at 2× on 360 dp: about
        // 60 dp left for a day beside an hours button and a switch.
        for (final day in const [
          'Lundi',
          'Mardi',
          'Mercredi',
          'Jeudi',
          'Vendredi',
          'Samedi',
          'Dimanche',
        ]) {
          expectNoMidWordBreak(
            tester,
            day,
            'the pro availability screen at $at',
          );
        }

        expectNoUndeclaredTruncation(
          tester,
          context: 'the pro availability screen at $at',
        );
        expectNoLegibilityCrush(
          tester,
          context: 'the pro availability screen at $at',
        );
        expectNoVerticalClip(
          tester,
          context: 'the pro availability screen at $at',
        );
        expectNoGluedTokenBreaks(
          tester,
          context: 'the pro availability screen at $at',
        );
        expectAppBarTitleWhole(
          tester,
          at: 'the pro availability screen at $at',
        );
        expect(tester.takeException(), isNull, reason: 'A: $at');
      });

      testWidgets('the pro appointment CALENDAR fits $at', (tester) async {
        final auth = await signInPro(tester);
        await pumpPushedAtWidth(
          tester,
          width: width,
          scale: scale,
          providers: [
            ChangeNotifierProvider<ProAuthProvider>.value(value: auth),
            ChangeNotifierProvider(create: (_) => ProAppointmentProvider()),
          ],
          // pushed the way the product enters it — pro_journal_screen.dart:89.
          subject: const AppointmentListScreen(),
        );

        // **C, and the first draft of it was wrong in a way worth keeping.**
        // It asserted « Aucun rendez-vous » was absent, on the theory that the
        // `appointments.isEmpty` branch replaces the whole calendar. That
        // string matched on all six configurations — and the calendar was
        // rendering perfectly. Two reasons, both of which make a bare text
        // finder useless here: the same inline empty block is **duplicated**
        // for the Liste page (`appointment_list_screen.dart:227-246`), whose
        // « Aujourd'hui » tab is empty by default and which `TabBarView`
        // builds anyway; and the calendar's own day list uses the **same
        // words** when the chosen day is free.
        //
        // So C asserts something POSITIVE instead: the month drew. « mars 2026 »
        // is the frozen clock's month, and it is the one string that survives
        // the A14c conversion unchanged — `table_calendar` formats its header
        // with `DateFormat.yMMMM` and `MyweliMonthBar` with
        // `Formatters.formatMonthYear`, and both render « mars 2026 ».
        expect(
          find.byType(AppointmentCalendarView),
          findsOneWidget,
          reason: 'C: the calendar itself must be on screen at $at',
        );
        expect(
          find.text('mars 2026'),
          findsWidgets,
          reason:
              'C: the month header must have drawn — otherwise this measures '
              'the chrome around a grid that never rendered, at $at',
        );

        expectNoUndeclaredTruncation(
          tester,
          context: 'the pro appointment calendar at $at',
        );
        expectNoLegibilityCrush(
          tester,
          context: 'the pro appointment calendar at $at',
        );
        expectNoVerticalClip(
          tester,
          context: 'the pro appointment calendar at $at',
        );
        expectNoGluedTokenBreaks(
          tester,
          context: 'the pro appointment calendar at $at',
        );
        expectAppBarTitleWhole(
          tester,
          at: 'the pro appointment calendar at $at',
        );
        expect(tester.takeException(), isNull, reason: 'A: $at');
      });

      // ---- the consumer bookings ----------------------------------------
      //
      // Three tabs and a four-item BottomNavigationBar. Signed IN, because
      // signed out this screen is not this screen: its post-frame callback
      // raises a snackbar and `context.go('/login')`
      // (`my_bookings_screen.dart:36-47`).

      testWidgets('the consumer bookings fit $at', (tester) async {
        final auth = await signInConsumer(tester);
        await pumpPushedAtWidth(
          tester,
          width: width,
          scale: scale,
          providers: [
            ChangeNotifierProvider.value(value: auth),
            ChangeNotifierProvider(create: (_) => AppointmentProvider()),
            ChangeNotifierProvider(create: (_) => ProviderProvider()),
          ],
          // pushed the way the product enters it — home_screen.dart:276.
          subject: const MyBookingsScreen(),
        );

        expect(
          find.text('Aucun rendez-vous'),
          findsNothing,
          reason:
              'C: user1 has a confirmed booking at now + 2d and a pending '
              'one at now + 5d — an empty « À venir » means the session or the '
              'load did not land',
        );
        // §13.3, A11 C8: the date rendered « 13/03/20 » / « 26 » at 2× until
        // the `Row` of two `Expanded`s became a `Wrap`. A date is one token.
        for (final d in ['13/03/2026', '16/03/2026']) {
          expectNoMidWordBreak(tester, d, at);
        }
        expectNoUndeclaredTruncation(
          tester,
          context: 'consumer bookings at $at',
        );
        expectNoLegibilityCrush(tester, context: 'consumer bookings at $at');
        expectNoVerticalClip(tester, context: 'consumer bookings at $at');
        expectNoGluedTokenBreaks(tester, context: 'consumer bookings at $at');
        expectAppBarTitleWhole(tester, at: 'consumer bookings at $at');
        expect(tester.takeException(), isNull, reason: 'A: $at');
      });

      // ---- the consumer home --------------------------------------------
      //
      // Two `spaceBetween` rows pairing a `titleLarge` heading with a
      // `TextButton`: « Derniers rendez-vous » / « Voir tout » (`:259`) and
      // « Mes favoris » / « Voir la carte » (`:352`). Neither can shrink and
      // neither wraps, so at 2× they are an arithmetic overflow.
      //
      // **Both are behind `isAuthenticated`**, which is why the signed-out
      // golden never saw them, and why this one signs in and seeds two
      // favourites into the prefs the mock reads.

      testWidgets('the consumer home fits $at', (tester) async {
        final auth = await signInConsumer(tester);
        await pumpAtWidth(
          tester,
          width: width,
          scale: scale,
          providers: [
            ChangeNotifierProvider.value(value: auth),
            ChangeNotifierProvider(create: (_) => ProviderProvider()),
            ChangeNotifierProvider(create: (_) => AppointmentProvider()),
            ChangeNotifierProvider(create: (_) => FavoritesProvider()),
          ],
          home: const HomeScreen(),
          rounds: 5,
        );

        expect(
          find.text('Derniers rendez-vous'),
          findsOneWidget,
          reason:
              'C: the heading this slice is about — it is behind '
              'isAuthenticated, so a signed-out pump measures nothing',
        );
        expect(find.text('Mes favoris'), findsOneWidget, reason: 'C');
        _expectHeadingIsWhole(tester, 'Derniers rendez-vous', at);
        _expectHeadingIsWhole(tester, 'Mes favoris', at);
        _expectActionIsTappable(tester, 'Voir tout', at);
        _expectActionIsTappable(tester, 'Voir la carte', at);
        // The row follows its flag (a wiring check: it stays true the day
        // real stories turn the flag on).
        expect(
          find.byType(AnnouncementStories),
          FeatureFlags.homeStories ? findsOneWidget : findsNothing,
          reason: 'the home stories ignore FeatureFlags.homeStories',
        );
        // The story cards are not on this home while they are hidden
        // (FeatureFlags.homeStories, decision 170): the next test pumps them
        // alone, so their gate still holds for the day the row comes back.
        expectNoUndeclaredTruncation(tester, context: 'consumer home at $at');
        expectNoLegibilityCrush(tester, context: 'consumer home at $at');
        expectNoVerticalClip(tester, context: 'consumer home at $at');
        expectNoGluedTokenBreaks(tester, context: 'consumer home at $at');
        expect(tester.takeException(), isNull, reason: 'A: $at');
      });

      // ---- the home stories, pumped alone ---------------------------------
      //
      // Hidden on the home (FeatureFlags.homeStories, off while the stories
      // are hard-coded demo content, decision 170), so the home pump above
      // cannot see them. Pumped alone, so the row's gate does not go quiet.

      testWidgets('the home stories fit $at', (tester) async {
        await pumpAtWidth(
          tester,
          width: width,
          scale: scale,
          home: const Scaffold(body: AnnouncementStories()),
        );
        // A13, §21 row 62 — **the story-card titles are CONTROL labels.** Each
        // card is `Semantics(button: true)` + `InkWell(onTap:)` and the title is
        // the control's accessible name (`announcement_stories.dart:133-137`),
        // so §13.3's "any control's label" already forbade the break. Row 62
        // filed both open items as "headings" and left them to a slice that
        // would decide whether a heading may break — one of them was never that
        // question.
        //
        // All three are named, not just the one C7 photographed: measured
        // against the SDK's Roboto, the 64dp unseen box loses `Week‑End` above
        // **1.20×**, `Nouveau` above 1.38× and `Dernière` above 1.43×. So a
        // 1.3× branch would arrive late, and replacing the U+2011 in
        // « Promo Week‑End » would fix one of three.
        //
        // The hyphen is U+2011 (NON-BREAKING) and `expectNoMidWordBreak` splits
        // on `\s+`, so `Week‑End` is correctly one 8-glyph token to the gate.
        for (final title in const [
          'Promo Week\u2011End',
          'Nouveau salon',
          'Dernière minute',
        ]) {
          expectNoMidWordBreak(tester, title, at);
        }
        expect(tester.takeException(), isNull, reason: 'A: $at');
      });

      // ---- the salon page ------------------------------------------------
      //
      // **A11 C5 added this subject, and it was never measured before.** The
      // screen carries SEVEN section headings through a private `_SectionCard`,
      // one of which pairs « Vos rendez-vous ici » with the same « Voir tout »
      // button the home screen overflows on — at `titleMedium` instead of
      // `titleLarge`, with a `Spacer` instead of `spaceBetween`, and with no
      // `Expanded` on the title either. Three copies of one layout, already
      // drifted apart, and only this one was outside every gate.

      testWidgets('the salon page fits $at', (tester) async {
        final auth = await signInConsumer(tester);
        await pumpPushedAtWidth(
          tester,
          width: width,
          scale: scale,
          providers: [
            ChangeNotifierProvider.value(value: auth),
            ChangeNotifierProvider(create: (_) => ProviderProvider()),
            ChangeNotifierProvider(create: (_) => AppointmentProvider()),
            ChangeNotifierProvider(create: (_) => FavoritesProvider()),
          ],
          // pushed the way the product enters it — home_screen.dart:228.
          subject: const ProviderDetailScreen(providerId: SalonId('provider1')),
          rounds: 5,
        );

        expect(
          find.text('Vos rendez-vous ici'),
          findsOneWidget,
          reason:
              'C: the heading with an action beside it — signed out (or '
              'without a visit here) the card is not rendered at all, and the '
              'subject would be missing',
        );
        _expectHeadingIsWhole(tester, 'Vos rendez-vous ici', at);
        // §13.3, A11 C8: « Appeler » is one word and a 1:2 split left it 81dp
        // against the ~105 it wants at 2×, so the button read « Appel » / « er ».
        expectNoMidWordBreak(tester, 'Appeler', at);
        // provider1 has photos, so this is the COVER header
        // (docs/design/salon-cover-photo.md §2.1) — the subject below this one
        // is the header without a photo.
        expect(
          find.descendant(
            of: find.byType(SliverAppBar),
            matching: find.byWidgetPredicate(
              (w) =>
                  w is TimedCachedImage &&
                  w.imageUrl ==
                      MockData.providers
                          .firstWhere((p) => p.id == 'provider1')
                          .imageUrls
                          .first,
            ),
          ),
          findsOneWidget,
          reason: 'C: the cover is the subject, and it did not render',
        );
        // A13, §21 row 62's other open item — and the one that IS the heading
        // question the row deferred. §13.3 named "a salon name" as a permitted
        // mid-word break; A13 decides otherwise, because a salon's name is what
        // identifies the business and « Salon Ex / cellence » is not a name.
        //
        // Under the cover the name has the whole padded row — `W − 24 − 24` =
        // **312dp at 360** — against the 224 it had beside the logo, and
        // `Excellence` wants 270.3 at 2×: it holds to 2.31×, with no stacking.
        expectNoMidWordBreak(tester, 'Salon Excellence', at);
        expectNoUndeclaredTruncation(tester, context: 'the salon page at $at');
        expectNoLegibilityCrush(tester, context: 'the salon page at $at');
        expectNoVerticalClip(tester, context: 'the salon page at $at');
        expectNoGluedTokenBreaks(tester, context: 'the salon page at $at');
        // No `expectAppBarTitleWhole` here, deliberately: the cover's bar
        // carries no text at all (back, heart, photo), so this screen is not
        // a caller — the helper says so itself. The name moved to the sliver
        // below, where the three sweeps above measure it.
        expect(tester.takeException(), isNull, reason: 'A: $at');
      });

      // ---- the salon page, WITHOUT photos -----------------------------------
      //
      // The other header branch (salon-cover-photo.md §2.2): the logo beside
      // the name, A13's stacking above 1.6× (1.45× verified) and a computed
      // `textScaledBound` height. It was this file's subject until the cover
      // took provider1's header, so it gets its own rather than none. The
      // owner preview is the cheap way to seed a salon without photos: it
      // reads nothing, and renders the logged-out client page.

      testWidgets('the salon page without photos fits $at', (tester) async {
        final salon = ProviderProvider()
          ..showPreloaded(
            MockData.providers
                .firstWhere((p) => p.id == 'provider1')
                .copyWith(imageUrls: const []),
          );
        await pumpPushedAtWidth(
          tester,
          width: width,
          scale: scale,
          providers: [ChangeNotifierProvider.value(value: salon)],
          subject: const ProviderDetailScreen(
            providerId: SalonId('provider1'),
            preview: true,
          ),
        );

        expect(
          find.byIcon(Icons.store_outlined),
          findsOneWidget,
          reason:
              'C: the no-photo header draws the logo disc (no logo → the '
              '« shop » glyph) — without it this is not the branch under test',
        );
        expect(find.text('Aucune photo pour le moment.'), findsOneWidget);
        expectNoMidWordBreak(tester, 'Salon Excellence', at);
        expectNoUndeclaredTruncation(
          tester,
          context: 'the salon page without photos at $at',
        );
        expectNoLegibilityCrush(
          tester,
          context: 'the salon page without photos at $at',
        );
        expectNoVerticalClip(
          tester,
          context: 'the salon page without photos at $at',
        );
        expectNoGluedTokenBreaks(
          tester,
          context: 'the salon page without photos at $at',
        );
        // Here the name IS inside the bar (its flexible space), so the bar's
        // text gate applies.
        expectAppBarTitleWhole(
          tester,
          at: 'the salon page without photos at $at',
        );
        expect(tester.takeException(), isNull, reason: 'A: $at');
      });

      // ---- the client's reviews screen (A5) -------------------------------
      //
      // salon-team-and-reviews.md §2.5, §2.9: the shared summary card stacks
      // its bars under the average above 1.3× text, so at 2× they keep a
      // length; the footer's « Afficher plus d’avis » and the bottom
      // « Réserver » wrap rather than clip.
      testWidgets('the client\'s reviews screen fits $at', (tester) async {
        final auth = await signInConsumer(tester);
        final providers = ProviderProvider()
          ..showPreloaded(
            MockData.providers.firstWhere((p) => p.id == 'provider1'),
          );
        await pumpPushedAtWidth(
          tester,
          width: width,
          scale: scale,
          providers: [
            ChangeNotifierProvider.value(value: auth),
            ChangeNotifierProvider.value(value: providers),
          ],
          // pushed the way the product enters it — « Voir les N avis ».
          subject: const SalonReviewsScreen(providerId: SalonId('provider1')),
          rounds: 3,
        );
        expect(
          find.byType(LinearProgressIndicator),
          findsNWidgets(5),
          reason: 'C: the whole salon\'s card is the subject',
        );
        for (var i = 0; i < 5; i++) {
          expect(
            tester.getSize(find.byType(LinearProgressIndicator).at(i)).width,
            greaterThanOrEqualTo(24),
            reason: 'bar $i has collapsed at $at',
          );
        }
        expectNoUndeclaredTruncation(tester, context: 'reviews at $at');
        expectNoLegibilityCrush(tester, context: 'reviews at $at');
        expectNoVerticalClip(tester, context: 'reviews at $at');
        expectNoGluedTokenBreaks(tester, context: 'reviews at $at');
        expectAppBarTitleWhole(tester, at: 'reviews at $at');
        expect(tester.takeException(), isNull, reason: 'A: $at');
      });

      // ---- « Page introuvable », the client's and Pro's ------------------
      //
      // salon-state-and-refusals.md §10.5: the two buttons the two routers
      // give it.
      for (final button in ['Découvrir des salons', 'Retour à l’accueil']) {
        testWidgets('« Page introuvable · $button » fits $at', (tester) async {
          await pumpPushedAtWidth(
            tester,
            width: width,
            scale: scale,
            // pushed the way the product enters it — `openMissingPage`.
            subject: MissingPageScreen(actionText: button, onAction: () {}),
          );
          final context = '« Page introuvable · $button » at $at';
          expect(find.text(button), findsOneWidget);
          expectNoUndeclaredTruncation(tester, context: context);
          expectNoLegibilityCrush(tester, context: context);
          expectNoVerticalClip(tester, context: context);
          expectNoGluedTokenBreaks(tester, context: context);
          expectAppBarTitleWhole(tester, at: context);
          expect(tester.takeException(), isNull, reason: 'A: $at');
        });
      }

      // ---- the pro reviews ----------------------------------------------
      //
      // The summary card is a `Row` of [rating column] + `Spacer` + [five
      // distribution rows], and each distribution row holds a HARD-CODED
      // `SizedBox(width: 100)` progress bar (`reviews_screen.dart:163`). The
      // text on both sides of it grows with the scale; the bar does not.

      testWidgets('the pro reviews summary fits $at', (tester) async {
        final auth = await signInPro(tester);
        await pumpPushedAtWidth(
          tester,
          width: width,
          scale: scale,
          providers: [
            ChangeNotifierProvider<ProAuthProvider>.value(value: auth),
            ChangeNotifierProvider(create: (_) => ProReviewsProvider()),
          ],
          // pushed the way the product enters it — dashboard_screen.dart:352.
          subject: const ReviewsScreen(),
        );

        expect(
          find.text('Aucun avis'),
          findsNothing,
          reason:
              'C: provider1 has three seeded reviews — the empty state '
              'has no summary card, which is the whole subject',
        );
        // The bar is about to become `Expanded`, and a flexed bar in a row that
        // wants more than it has is a bar of ZERO width — green on A, on B and
        // on C, and invisible to a user. Five of them, so measure all five.
        for (var i = 0; i < 5; i++) {
          expect(
            tester.getSize(find.byType(LinearProgressIndicator).at(i)).width,
            greaterThanOrEqualTo(24),
            reason:
                'distribution bar $i has collapsed at $at — a rating '
                'histogram whose bars carry no length is a column of numbers',
          );
        }
        expectNoUndeclaredTruncation(tester, context: 'pro reviews at $at');
        expectNoLegibilityCrush(tester, context: 'pro reviews at $at');
        expectNoVerticalClip(tester, context: 'pro reviews at $at');
        expectNoGluedTokenBreaks(tester, context: 'pro reviews at $at');
        expectAppBarTitleWhole(tester, at: 'pro reviews at $at');
        expect(tester.takeException(), isNull, reason: 'A: $at');
      });

      // ---- the salon list ------------------------------------------------
      //
      // A12, and §21 row 68's finding #2 — **device-confirmed before it was
      // gated**: « RIGHT OVERFLOWED BY 122 PIXELS » on a 360×780pt iPhone at
      // ≈1.95×. The subject is the filter row, and the trap is that the pill
      // looks safe: `CommunePill` carries its own `Flexible` + ellipsis, and
      // none of it binds while the pill is a NON-flex child of that row.
      //
      // `commune_pill_test.dart` and `text_scale_test.dart` both pump the pill
      // in isolation at 360×2× and pass — because in isolation its `Flexible`
      // IS bounded. The defect lives in the composition, so the composition is
      // the subject.
      testWidgets('the salon list filter row fits $at', (tester) async {
        final auth = await signInConsumer(tester);
        await pumpPushedAtWidth(
          tester,
          width: width,
          scale: scale,
          providers: [
            ChangeNotifierProvider(create: (_) => ProviderProvider()),
            // `ProviderCard` reads both — the heart is per-user.
            ChangeNotifierProvider(create: (_) => FavoritesProvider()),
            ChangeNotifierProvider.value(value: auth),
          ],
          // pushed the way the product enters it — home_screen.dart:113.
          subject: const ProviderListScreen(),
          rounds: 5,
        );

        expect(
          find.byType(CommunePill),
          findsOneWidget,
          reason: 'C: the pill is the subject',
        );
        // **A POSITIVE guard, and the adversarial review is why.** This was
        // `find.text('Aucun salon')` — a string `ProviderListScreen` cannot
        // render (its empty state says « Aucun salon trouvé »; the bare form
        // exists only in `admin_providers_screen.dart`), so it passed in all
        // four states. Correcting the string closes the EMPTY hole and not the
        // LOADING one, which is the state this guard's own reason names: while
        // the provider is still loading there is no count label and no empty
        // state, and a negative guard is green about a half-built row. Only
        // asserting the cards are there bites in every degenerate state.
        expect(
          find.byType(ProviderCard),
          findsWidgets,
          reason:
              'C: no salon has loaded, so the count label — half of what '
              'overflows — is not built and the row cannot overflow',
        );
        expectNoUndeclaredTruncation(tester, context: 'salon list at $at');
        expectNoLegibilityCrush(tester, context: 'salon list at $at');
        expectNoVerticalClip(tester, context: 'salon list at $at');
        expectNoGluedTokenBreaks(tester, context: 'salon list at $at');
        expectAppBarTitleWhole(tester, at: 'salon list at $at');
        expect(tester.takeException(), isNull, reason: 'A: $at');
      });

      // ---- the salon list, GRID -------------------------------------------
      //
      // The same screen behind a toggle, and it needs its own subject because
      // **the subject above cannot reach it**: `_isGrid` starts `false`, so
      // every assertion in this file measured the list branch and A12's grid
      // fix was never once executed by a test. The device found the miss —
      // « BOTTOM OVERFLOWED BY 55 PIXELS » on both cards at ≈1.95×, *after*
      // `ProviderCard.gridHeight` shipped.
      //
      // The mechanism is two formulas in one file that disagree.
      // `gridHeight` is `142 + 68 × scale`, derived from the COMPACT image
      // floor; `_buildGridCard` decides compact with `maxH < 260`, a raw dp
      // number. Above ≈1.74× the bound crosses 260, so the card draws the
      // 180dp ROOMY image inside a box measured for the 110dp compact one.
      // A11's lesson, one layer in: a constant that gates a text-dependent
      // branch has to move with the text too.
      testWidgets('the salon list grid fits $at', (tester) async {
        final auth = await signInConsumer(tester);
        await pumpPushedAtWidth(
          tester,
          width: width,
          scale: scale,
          providers: [
            ChangeNotifierProvider(create: (_) => ProviderProvider()),
            ChangeNotifierProvider(create: (_) => FavoritesProvider()),
            ChangeNotifierProvider.value(value: auth),
          ],
          // pushed the way the product enters it — home_screen.dart:113.
          subject: const ProviderListScreen(),
          rounds: 5,
        );

        await tester.tap(find.byTooltip('Afficher en grille'));
        await settleMocks(tester, rounds: 3);

        // C — without this the test is green about the list it was already
        // measuring, which is exactly the failure being fixed.
        // A `SliverGrid` since A4: « Afficher plus » goes after the grid
        // (consumer-search.md §2.6), and a `GridView` has no footer.
        expect(
          find.byType(SliverGrid),
          findsOneWidget,
          reason: 'C: the toggle did not switch to the grid',
        );
        expect(
          find.byType(ProviderCard),
          findsWidgets,
          reason: 'C: no card is in the grid to measure',
        );
        expectNoUndeclaredTruncation(tester, context: 'salon grid at $at');
        expectNoLegibilityCrush(tester, context: 'salon grid at $at');
        expectNoVerticalClip(tester, context: 'salon grid at $at');
        expectNoGluedTokenBreaks(tester, context: 'salon grid at $at');
        expectAppBarTitleWhole(tester, at: 'salon grid at $at');
        expect(tester.takeException(), isNull, reason: 'A: $at');
      });

      // ---- the two booking screens ----------------------------------------
      //
      // A12 shipped `LabelValueRow` and then wrote, in its own spec, that the
      // component test "proves the widget and not the wiring" because neither
      // screen is a subject and "two of them need a booking in progress to
      // reach". **That justification is false** — `consumer_screens_golden_test`
      // already pumps `BookingHubScreen(providerId: 'provider1')` standalone,
      // and the confirmation screen takes plain ids and a `DateTime`. The
      // adversarial review caught it, and the cost of the wrong excuse was a
      // live defect on the screen immediately before payment.
      //
      // **provider2 and `service4`, deliberately.** « Tissage » is the only
      // seeded service with a `priceMax`, so it is the only one that renders
      // « À partir de 15 000 FCFA » — the price-RANGE string, which is what
      // makes the service row's unflexed price wide enough to starve the
      // flexed name beside it. Seeding provider1 would gate the narrow case
      // and pass.
      testWidgets('the booking hub fits $at', (tester) async {
        final auth = await signInConsumer(tester);
        await pumpPushedAtWidth(
          tester,
          width: width,
          scale: scale,
          providers: [
            ChangeNotifierProvider(create: (_) => ProviderProvider()),
            ChangeNotifierProvider(create: (_) => AppointmentProvider()),
            // A14c: the hub renders `SalonTimeHint` now — the one picking
            // surface that lacked it — so it needs the locality tree for the
            // country name. A real dependency the screen gained with a real
            // feature, not a harness convenience.
            ChangeNotifierProvider(create: (_) => LocalityProvider()),
            ChangeNotifierProvider.value(value: auth),
          ],
          // pushed the way the product enters it — provider_detail_screen.dart:1169.
          subject: const BookingHubScreen(providerId: SalonId('provider2')),
          rounds: 5,
        );

        expect(
          find.text('Total'),
          findsWidgets,
          reason: 'C: the pinned summary bar is the subject',
        );
        expectNoUndeclaredTruncation(tester, context: 'booking hub at $at');
        expectNoLegibilityCrush(tester, context: 'booking hub at $at');
        expectNoVerticalClip(tester, context: 'booking hub at $at');
        expectNoGluedTokenBreaks(tester, context: 'booking hub at $at');
        expectAppBarTitleWhole(tester, at: 'booking hub at $at');
        expect(tester.takeException(), isNull, reason: 'A: $at');
      });

      testWidgets('the booking confirmation fits $at', (tester) async {
        final auth = await signInConsumer(tester);
        await pumpPushedAtWidth(
          tester,
          width: width,
          scale: scale,
          providers: [
            ChangeNotifierProvider(create: (_) => ProviderProvider()),
            ChangeNotifierProvider(create: (_) => AppointmentProvider()),
            ChangeNotifierProvider(create: (_) => LocalityProvider()),
            ChangeNotifierProvider.value(value: auth),
          ],
          // pushed the way the product enters it — booking_hub_screen.dart:400.
          subject: BookingConfirmationScreen(
            providerId: SalonId('provider2'),
            serviceIds: const ['service4'],
            appointmentDateTime: kFixedNow.add(const Duration(days: 3)),
          ),
          rounds: 5,
        );

        expect(
          find.text('Tissage'),
          findsWidgets,
          reason:
              'C: the service row is the subject, and it only renders '
              'once the provider has loaded',
        );
        expectNoUndeclaredTruncation(
          tester,
          context: 'booking confirmation at $at',
        );
        expectNoLegibilityCrush(tester, context: 'booking confirmation at $at');
        expectNoVerticalClip(tester, context: 'booking confirmation at $at');
        expectNoGluedTokenBreaks(
          tester,
          context: 'booking confirmation at $at',
        );
        expectAppBarTitleWhole(tester, at: 'booking confirmation at $at');
        expect(tester.takeException(), isNull, reason: 'A: $at');
      });

      // ---- the notification centre ---------------------------------------
      //
      // The thirteenth subject, and the one this file most owed. §21 row 68
      // named `NotificationTile`'s crushed title; A12 built
      // `expectNoLegibilityCrush` **for it** and cites it in the primitive's
      // own docstring; and then the slice fixed everything around it and never
      // made the screen a subject, so the register row was about to close over
      // a defect still shipping. The adversarial review caught that.
      //
      // The subject is the SCREEN, not the tile, for the `CommunePill` reason:
      // a tile pumped alone gets whatever width the fixture hands it, and the
      // crush is a fact about the 240dp row the list actually leaves it.
      testWidgets('the notification centre fits $at', (tester) async {
        final auth = await signInConsumer(tester);
        await pumpPushedAtWidth(
          tester,
          width: width,
          scale: scale,
          providers: [
            ChangeNotifierProvider(create: (_) => NotificationsProvider()),
            ChangeNotifierProvider.value(value: auth),
          ],
          // pushed the way the product enters it — home_screen.dart:469.
          subject: const NotificationsScreen(),
          rounds: 5,
        );

        // C — an empty feed would measure the padding around « Aucune
        // notification », which is §20's named vacuity and the exact trap two
        // other subjects in this file fell into.
        expect(
          find.byType(NotificationTile),
          findsWidgets,
          reason: 'C: no tile is on screen — this would measure an empty state',
        );
        expectNoUndeclaredTruncation(tester, context: 'notifications at $at');
        expectNoLegibilityCrush(tester, context: 'notifications at $at');
        expectNoVerticalClip(tester, context: 'notifications at $at');
        expectNoGluedTokenBreaks(tester, context: 'notifications at $at');
        expectAppBarTitleWhole(tester, at: 'notifications at $at');
        expect(tester.takeException(), isNull, reason: 'A: $at');
      });

      // ---- a booking in MyWeli Pro, with its client's number -------------
      //
      // Never measured before it carried one (client-phone-for-salon.md §3.5).
      // `appointment1` is an app client's booking: the mock reads the number
      // from their account, as the server does.
      testWidgets('a pro booking, with its client’s number, fits $at', (
        tester,
      ) async {
        // And with what they wrote, as long as the website lets it be
        // (salon-sees-booking-note.md §3.2): never cut, so never declared.
        final bookings = MockData.appointments;
        final i = bookings.indexWhere((a) => a.id == 'appointment1');
        bookings[i] = bookings[i].copyWith(
          notes: 'Allergie à l’ammoniaque, cheveux fragiles. ' * 11,
        );
        addTearDown(MockData.resetAppointments);
        final auth = await signInPro(tester);
        await pumpPushedAtWidth(
          tester,
          width: width,
          scale: scale,
          providers: [
            ChangeNotifierProvider<ProAuthProvider>.value(value: auth),
            ChangeNotifierProvider(create: (_) => ProAppointmentProvider()),
            ChangeNotifierProvider(create: (_) => ProJournalProvider()),
          ],
          // pushed the way the product enters it — pro_journal_screen.dart:330.
          subject: const ProAppointmentDetailScreen(
            appointmentId: 'appointment1',
          ),
        );
        expect(
          find.text('Donné par le client, non vérifié'),
          findsOneWidget,
          reason: 'C: the number is the subject, and only the read brings it',
        );
        expect(find.text('Note du client'), findsOneWidget);
        for (final label in ['Appeler', 'WhatsApp']) {
          expectNoMidWordBreak(tester, label, 'a pro booking at $at');
        }
        expectNoUndeclaredTruncation(tester, context: 'a pro booking at $at');
        expectNoLegibilityCrush(tester, context: 'a pro booking at $at');
        expectNoVerticalClip(tester, context: 'a pro booking at $at');
        expectNoGluedTokenBreaks(tester, context: 'a pro booking at $at');
        expectAppBarTitleWhole(tester, at: 'a pro booking at $at');
        expect(tester.takeException(), isNull, reason: 'A: $at');
      });

      // ---- the pro dashboard --------------------------------------------
      //
      // A12, and the tenth subject. §21 row 68's finding #3, **device-confirmed
      // before it was ever gated**: on a 360×780pt iPhone at ≈1.95× the four
      // `_StatCard`s show Flutter's striped banner at 16px / 2.6px / 16px, and
      // at ≈3.12× at 91px / 31px. The header row is
      // `Text(title, bodySmall)` beside `Icon(size: iconS)` with neither flexed
      // — and **an icon does not text-scale**, so at 2× a 20dp glyph sits in a
      // 126dp tile next to a label that has doubled.
      //
      // It is also where A12's grid fix gets tested rather than asserted: the
      // `childAspectRatio` pin proves the ratio is gone, and this proves the
      // tile actually grows.
      testWidgets('the pro dashboard fits $at', (tester) async {
        // With a pending invitation, from a long salon name: the card sits at
        // the top of « Accueil » (pro-app-batch7.md §2.6, B7.6), so it is
        // measured here with the rest.
        MockData.teamInvitations['jean@salon-excellence.test'] = [
          TeamInvitation(
            id: 'mem_layout',
            providerId: SalonId('provider2'),
            salonName: 'Institut de Beauté Cocody Riviera',
            role: TeamRole.reception,
            roleLabel: 'Réception',
            expiresAt: AppClock.now().add(const Duration(days: 6)),
          ),
        ];
        addTearDown(MockData.resetTeam);
        final auth = await signInPro(tester);
        await pumpAtWidth(
          tester,
          width: width,
          scale: scale,
          providers: [
            ChangeNotifierProvider<ProAuthProvider>.value(value: auth),
            ChangeNotifierProvider(create: (_) => ProDashboardProvider()),
            ChangeNotifierProvider(create: (_) => NotificationsProvider()),
            ChangeNotifierProvider(create: (_) => ProTeamProvider()),
          ],
          home: const DashboardScreen(),
          rounds: 5,
        );

        expect(
          find.text('Opérations quotidiennes'),
          findsOneWidget,
          reason:
              'C: the action grid is half the subject, and it renders '
              'below the stat cards — a screen that stopped at the header '
              'would measure neither',
        );
        // §13.3: an action card is a CONTROL, and a control's label may not
        // break inside a word. The golden at 360×2× read « Disponibil / ité »
        // once the tile started growing instead of clipping — which is the
        // defect the single-column branch above 1.3× exists to prevent, and
        // this is what holds it. By name, as §13.3 requires: a sweep would red
        // on the headings row 62 leaves open.
        // « Disponibilité » only, and both exclusions are deliberate.
        // « Rendez-vous » carries a HYPHEN, and breaking at one is legitimate
        // typography — `expectNoMidWordBreak` splits on whitespace, so it would
        // demand the whole hyphenated string on one line. It is also the stat
        // card's subtitle, so `find.text` matches twice and the helper takes a
        // single render object.
        expectNoMidWordBreak(tester, 'Disponibilité', 'the action grid at $at');
        expect(
          find.text('Invitations d’équipe'),
          findsOneWidget,
          reason: 'the invitations card is part of the subject (B7.6)',
        );
        expectNoMidWordBreak(tester, 'Rejoindre', 'the invitation at $at');
        expectNoUndeclaredTruncation(tester, context: 'pro dashboard at $at');
        expectNoLegibilityCrush(tester, context: 'pro dashboard at $at');
        expectNoVerticalClip(tester, context: 'pro dashboard at $at');
        expectNoGluedTokenBreaks(tester, context: 'pro dashboard at $at');
        // **Unpushed, but not ungated.** A root bar draws no leading, so it is
        // 48dp WIDER than a pushed one — and then spends it on actions. The
        // device run found « Tableau de b… » here while the corpus run, which
        // pumps an action-less pushed bar, read it green.
        expectAppBarTitleWhole(tester, at: 'pro dashboard at $at');
        expect(tester.takeException(), isNull, reason: 'A: $at');
      });

      // ---- the consent sentence -----------------------------------------
      //
      // The one COMPONENT here, and the only open question in the set: §21
      // row 49 records that this `Wrap` costs four lines at 390 and asks what
      // it does at 360 × 2. A `Wrap` is supposed to survive that. **Green is
      // the answer being recorded, not a failure to find a bug.**

      // ---- the consent sentence -----------------------------------------
      testWidgets('the legal consent sentence fits $at', (tester) async {
        await pumpAtWidth(
          tester,
          width: width,
          scale: scale,
          home: const Scaffold(
            body: Padding(
              padding: EdgeInsets.all(AppTheme.spacingL),
              child: Center(child: LegalConsentText()),
            ),
          ),
          rounds: 0,
        );

        expect(find.byType(LegalConsentText), findsOneWidget, reason: 'C');
        expectNoUndeclaredTruncation(tester, context: 'legal consent at $at');
        expectNoLegibilityCrush(tester, context: 'legal consent at $at');
        expectNoVerticalClip(tester, context: 'legal consent at $at');
        expectNoGluedTokenBreaks(tester, context: 'legal consent at $at');
        expect(tester.takeException(), isNull, reason: 'A: $at');
      });
    }
  }

  // ---- §13.3: the OTP box grows with the text scale ---------------------
  //
  // **This one loops inside a single test, and that does not contradict the
  // "do not collapse" rule above.** That rule is about `_overflowReportNeeded`,
  // which latches once per render object and so hides a SECOND pump's overflow.
  // This test never reads an overflow report — it reads `getRect`, and sizes are
  // whatever the tree currently says. Comparing two scales is the assertion, so
  // two pumps in one test is the only shape that can make it.
  //
  // It is the assertion that catches restoring `height: 64`. A fixed height
  // around text does not overflow; it CLIPS, silently. Measured at the moment it
  // was removed, the field wanted **66.0dp at 1×** and had 64 — so the row
  // shipped 2dp of clipping on every device — and **99.0dp at 2×**, clipping by
  // 35. Nothing in 825 tests had anything to say about it.
  testWidgets('the OTP box grows with the OS text scale (§13.3)', (
    tester,
  ) async {
    Future<double> boxHeightAt(double scale) async {
      await pumpAtWidth(
        tester,
        width: 360,
        scale: scale,
        home: OtpVerifyScreen(phoneNumber: kConsumerPhone),
        rounds: 1,
      );
      expect(find.byType(TextField), findsNWidgets(6), reason: 'C');
      final h = tester.getRect(find.byType(TextField).first).height;
      await _disposeTimers(tester);
      return h;
    }

    final atOne = await boxHeightAt(1);
    final atTwo = await boxHeightAt(2);

    expect(
      atTwo,
      greaterThan(atOne),
      reason:
          'the box is ${atOne}dp at 1× and ${atTwo}dp at 2× — it did not '
          'grow, so the digits are being clipped by a fixed bound (§13.3). '
          'This is what `height: 64` did, and takeException cannot see it.',
    );
  });
}

/// A section heading is WHOLE — not truncated, not squeezed (§13.3, A11 C5).
///
/// **This exists because the truncation walk cannot see the obvious wrong fix.**
/// `expectNoUndeclaredTruncation` skips any paragraph that declares
/// `TextOverflow.ellipsis`, by design — a declared ellipsis is §13.3-legal. So
/// adding `maxLines: 1, overflow: TextOverflow.ellipsis` to « Derniers
/// rendez-vous » turns every red in this file green **while shipping
/// « Derniers rendez… » to the user**, and nothing else here would object. C's
/// `find.text` would not either: it matches on the widget's string, not on what
/// was painted.
///
/// A heading may wrap. A heading may not be cut.
void _expectHeadingIsWhole(WidgetTester tester, String text, String at) {
  final p = tester.renderObject<RenderParagraph>(
    find.descendant(of: find.text(text), matching: find.byType(RichText)),
  );
  expect(
    p.overflow,
    isNot(TextOverflow.ellipsis),
    reason:
        '« $text » declares an ellipsis at $at. That is legal for body copy '
        'and wrong for a section heading — and it is the change that makes this '
        'file green without making the screen right.',
  );
  expect(
    p.didExceedMaxLines,
    isFalse,
    reason:
        '« $text » is cut off at $at — it wanted more lines than '
        '${p.maxLines} and did not get them',
  );
}

/// A heading's action is still something a finger can hit (§13.2).
///
/// The other way to make the arithmetic work is to shrink the action until it
/// fits — « Voir tout » demoted to a 24dp glyph. That is green on every other
/// assertion in this file.
void _expectActionIsTappable(WidgetTester tester, String label, String at) {
  final size = tester.getSize(
    find.ancestor(of: find.text(label), matching: find.byType(TextButton)),
  );
  expect(
    size.width >= 48 && size.height >= 48,
    isTrue,
    reason:
        '« $label » is ${size.width}×${size.height} at $at — §13.2 says '
        'every touch target is ≥48×48',
  );
}

/// The six OTP boxes are equal, legal, and exactly as wide as the arithmetic
/// says (§13.2, and A11 C3).
///
/// `takeException` proves nothing here. The row's failure modes after C3 are all
/// **silent**: a `margin` left inside an `Expanded` makes the four middle boxes
/// 46.67dp while the ends are 50.67; the page padding left at `spacingL` makes
/// all six 45.33. Neither overflows. Both are under §13.2's 48 floor, and both
/// look like a working row in a picture nobody takes.
///
/// The `TextField` fills its box exactly, so one finder is both the box and the
/// tap target. **Every index is measured** — a `.first` would have passed on the
/// margin bug, whose first box is the one that is fine.
void _expectOtpRowFitsTheFloor(
  WidgetTester tester, {
  required double width,
  required String at,
}) {
  final boxes = [
    for (var i = 0; i < 6; i++) tester.getRect(find.byType(TextField).at(i)),
  ];

  // `(W − 2×spacingM − 5×spacingS)/6`, spelled out rather than named, so the
  // test states the contract instead of re-deriving it from the widget.
  final expected = (width - 2 * 16 - 5 * 8) / 6;

  for (var i = 0; i < 6; i++) {
    expect(
      boxes[i].width,
      closeTo(expected, 0.01),
      reason:
          'box $i is ${boxes[i].width}dp at $at, and the row promises '
          '$expected — (W − 2×spacingM − 5×spacingS)/6. A margin inside the '
          'Expanded is the usual cause: it is spent from the slot, so the four '
          'middle boxes shrink and the two ends do not.',
    );
    expect(
      boxes[i].width,
      greaterThanOrEqualTo(48),
      reason:
          'box $i is ${boxes[i].width}dp wide at $at — §13.2 says every '
          'touch target is ≥48×48, and this one is typed into',
    );
    expect(
      boxes[i].height,
      greaterThanOrEqualTo(48),
      reason: 'box $i is ${boxes[i].height}dp tall at $at (§13.2)',
    );
  }

  // **This one cannot fire while the assertion above holds, and it is kept
  // anyway.** The row's total width is fixed, so pinning each box to
  // `(W − 2×spacingM − 5×spacingS)/6` pins the gaps by subtraction: every
  // mutation tried against it — dropping `spacing:`, moving the margin back
  // inside the `Expanded`, widening the page padding — reddens the arithmetic
  // first, at 54.67dp, 50.67dp and 45.33dp respectively.
  //
  // What it is here for is the configuration the arithmetic would ALSO accept:
  // a smaller `spacing:` paid for with a wider padding still lands every box on
  // 48 while putting the targets 4dp apart. That is §13.2's other sentence, and
  // it would otherwise be expressed nowhere.
  for (var i = 1; i < 6; i++) {
    expect(
      boxes[i].left - boxes[i - 1].right,
      greaterThanOrEqualTo(8 - 0.01),
      reason:
          'boxes ${i - 1} and $i are '
          '${(boxes[i].left - boxes[i - 1].right).toStringAsFixed(2)}dp apart '
          'at $at — §13.2: "targets that are adjacent need ≥8px between them, '
          'or a fat finger hits the wrong one".',
    );
  }
}

/// The prefs two subjects read before they can render their subject.
///
/// `favorites_user1` is `MockFavoritesService`'s storage key
/// (`mock_favorites_service.dart:10`) — favourites are not in `MockData` at all,
/// they live in `SharedPreferences`, so a `HomeScreen` test that seeds nothing
/// renders no « Mes favoris » section and measures a heading that is not there.
void _seedPrefs() => SharedPreferences.setMockInitialValues({
  'favorites_user1': '["provider1","provider2"]',
  // The pro dashboard offers push on its FIRST visit
  // (`push_registration.dart`), and a modal sheet over the subject measures
  // the sheet. A12 added the dashboard as a subject; this makes it the
  // second visit.
  'myweli_push_asked': true,
});

/// Unmounts the tree so the OTP resend cooldown stops.
///
/// Both OTP screens run `Timer.periodic(const Duration(seconds: 1))` for a full
/// minute. `flutter_test` fails any test that ends with a live timer, and no
/// number of pumps will drain sixty of them — the screen has to go away. This is
/// the same two-line ending `otp_autofill_test.dart:27` uses.
Future<void> _disposeTimers(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump();
}
