import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:myweli/core/theme/app_theme.dart';
import 'package:provider/single_child_widget.dart';

import '../support/fonts.dart';
import '../support/pump_app.dart';
import '../support/settle.dart';
import '../support/surface.dart';

/// The accessibility gate (docs/design/SYSTEM.md §13.4 / §20). Flutter ships the
/// `AccessibilityGuideline`s — `androidTapTargetGuideline` (≥48×48),
/// `labeledTapTargetGuideline` (every tap target has a semantics label),
/// `textContrastGuideline` — we simply had not been calling them. Unlike the
/// goldens these are **platform-agnostic**, so they run everywhere (no
/// `kGoldensSkip`): the same assertion on macOS and on the CI runner.
///
/// Usage:
/// ```dart
/// final handle = await pumpForA11y(tester, const MyWidget());
/// await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
/// handle.dispose();
/// ```
/// The caller disposes the returned handle after the expect.
///
/// **It pins a phone (A12).** Until this slice it pinned nothing, so every
/// subject of `contrast_test`, `label_test` and `tap_target_test` was measured on
/// `flutter_test`'s default **800×600** — wider than any device this app ships
/// to, and the same defect A11 C8d found in `pumpAtTextScale`. §21 row 60 filed
/// it; this closes it. A tap target that is 48dp on a 800dp desktop and 44 on a
/// 360dp phone was green, and the guideline it was asserting is §13.2's floor.
///
/// 1600 tall, not 780, for `pumpAtWidth`'s reason: an overflow is reported from
/// **paint**, so a row scrolled out of a short viewport is a row the gate cannot
/// see. The short-surface question is `vertical_fit_test.dart`'s, deliberately
/// separate.
Future<SemanticsHandle> pumpForA11y(
  WidgetTester tester,
  Widget child, {
  List<SingleChildWidget>? providers,
}) async {
  pinSurface(tester, size: const Size(360, 1600));
  final handle = tester.ensureSemantics();
  await pumpApp(
    tester,
    home: Scaffold(body: child),
    providers: providers,
  );
  await tester.pumpAndSettle();
  return handle;
}

/// Pumps [child] with the OS text scale turned up (SYSTEM.md §13.3 — 200% is a
/// first-class input, not an edge case). The `Builder` sits UNDER the MaterialApp
/// so this MediaQuery overrides the app's own.
///
/// A layout that can't grow throws a `RenderFlex` overflow during layout, which
/// the test binding records — so the assertion is simply:
/// ```dart
/// await pumpAtTextScale(tester, const MyWidget());
/// expect(tester.takeException(), isNull);
/// ```
/// Pumps [child] at 1× and again at [scale], and asserts the laid-out height of
/// [finder] actually **grew**.
///
/// This is the assertion `takeException` cannot make. A box with a *fixed* height
/// around text (`SizedBox(height: 50)`) doesn't overflow — it **clips, silently**:
/// no `RenderFlex` error, no exception, just text the user can't read. The tell is
/// that its height is identical at 1× and 2×. So: text-bearing layouts must grow
/// with the OS text scale (§13.3).
///
/// Give [child] an **unbounded vertical axis** (wrap it in a `SingleChildScrollView`)
/// unless it already sizes to its content. A widget whose `Column` fills the
/// Scaffold body measures the 600px *viewport* at both scales, and this reports
/// "it did not grow" about the screen rather than the widget — a false alarm that
/// reads exactly like a real clip.
Future<void> expectGrowsWithTextScale(
  WidgetTester tester,
  Widget child,
  Finder finder, {
  double scale = 2.0,
  List<SingleChildWidget>? providers,
}) async {
  await pumpAtTextScale(tester, child, scale: 1, providers: providers);
  final baseline = tester.getSize(finder).height;
  await pumpAtTextScale(tester, child, scale: scale, providers: providers);
  final scaled = tester.getSize(finder).height;
  expect(
    scaled,
    greaterThan(baseline),
    reason:
        'height is $baseline at 1× and $scaled at $scale× — it did not '
        'grow, so the text is being clipped by a fixed bound (§13.3).',
  );
}

/// **The font is pinned here for the same reason `pumpAtWidth` pins it** (A11
/// C5). With none loaded, `flutter_test` draws every glyph as a square of the
/// font size — up to 79% wider than Roboto — so a bounded subject that fits in
/// the product can report an overflow here. That is *conservative* for a
/// "did it overflow" assertion and therefore harmless for years, right up until
/// someone narrows a bound to a real shipping width: C5 narrowed
/// `CompactAppointmentTile` from 340 to its true 270 floor and got a 58dp
/// overflow that Roboto does not produce — the width gate pumps that exact
/// configuration and is green.
///
/// `loadRealFonts()` must have run in `setUpAll`; naming the family without
/// loading it silently falls back to the placeholder again.
Future<void> pumpAtTextScale(
  WidgetTester tester,
  Widget child, {
  double scale = 2.0,
  List<SingleChildWidget>? providers,
}) async {
  expect(
    realFontsLoaded,
    isTrue,
    reason:
        'pumpAtTextScale names Roboto in the theme, and nothing has loaded '
        'it — so every subject would silently render the placeholder square '
        'glyph again. Call `await loadRealFonts()` in setUpAll.',
  );
  pinSurface(tester, size: const Size(360, 1600));
  await pumpApp(
    tester,
    providers: providers,
    theme: AppTheme.themeData(fontFamily: kRealFont),
    home: Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: Scaffold(body: child),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

// ---------------------------------------------------------------------------
// A11 — the §10 width gate
// ---------------------------------------------------------------------------

/// Pumps a WHOLE SCREEN at a pinned width and OS text scale (SYSTEM.md §10).
///
/// **Why this is not `pumpAtTextScale` with a width argument**, though that is
/// the obvious refactor and the next reader will propose it:
///
/// 1. `pumpAtTextScale` wraps its subject in `Scaffold(body: child)`. That is
///    right for a component and wrong for a screen — every subject here already
///    has its own `Scaffold`, and nesting them gives the inner one a body inset
///    by the outer one's padding, i.e. a width the product never renders at.
/// 2. It injects the scale through a `MediaQuery` placed at `home:`, which
///    reaches a screen only when the screen was pumped that way. ⚠️ **An
///    earlier version of this note said "three of the eight subjects are built
///    by a `routerConfig`" — that is false**: `grep routerConfig
///    test/a11y/layout_test.dart` returns 0, and all nine are pumped with
///    `home:`. The mechanism is still the reason, and it is real: a
///    `MediaQuery` cannot reach a `routerConfig`-built screen, so a
///    `MediaQuery`-based helper is one refactor away from silently measuring
///    1× while its name says 2×. The gate should not depend on nobody making
///    that refactor.
///
/// So the scale goes in at the platform dispatcher instead, which
/// `MediaQueryData.fromView` reads through `SystemTextScaler`
/// (`media_query.dart:319-321`) no matter how the subtree was built.
///
/// [height] defaults to a tall 1600 on purpose. Overflow is reported from
/// `paint` (`flex.dart`), not from layout — so a row that never gets painted
/// because a short viewport scrolled it away is a row this gate cannot see. A
/// tall surface builds more of the screen and paints more of what it built.
///
/// The theme is [AppTheme.themeData] with the font PINNED, and the caller must
/// have run `loadRealFonts()` in `setUpAll` — asserted below rather than
/// assumed, because the failure mode is silent: with no font loaded Flutter
/// draws every glyph as a square of the font size, and this gate would measure
/// labels up to 79% too wide (test/support/fonts.dart carries the table).
/// `loadRealFonts` cannot be awaited from here — it does real file I/O, and a
/// `testWidgets` body runs in a fake-async zone where that never completes.
///
/// Never `pumpAndSettle`: see [settleMocks].
///
/// **It also asserts that every tap target on the screen has a name** (§13.4).
/// Here and not in each test, because the list of widgets that had that check
/// was where the gap was: the client home's « Profil » button, the review
/// photos and Pro's day switches were drawn by this function for months, and
/// nobody asked. It does not see a WRONG name, a slider, or a tap that a card
/// took with its own text: `control_names_test.dart` holds those.
Future<void> pumpAtWidth(
  WidgetTester tester, {
  required double width,
  double scale = 1.0,
  double height = 1600,
  Widget? home,
  RouterConfig<Object>? routerConfig,
  List<SingleChildWidget>? providers,
  int rounds = 3,
}) async {
  expect(
    realFontsLoaded,
    isTrue,
    reason:
        'pumpAtWidth measures text, and no real font is loaded — every '
        'width it reports would be the placeholder square glyph. Call '
        '`await loadRealFonts()` in setUpAll.',
  );

  final semantics = tester.ensureSemantics();
  pinSurface(tester, size: Size(width, height));
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

  await tester.pumpWidget(
    wrapApp(
      home: home,
      routerConfig: routerConfig,
      providers: providers,
      theme: AppTheme.themeData(fontFamily: kRealFont),
    ),
  );
  await settleMocks(tester, rounds: rounds);
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  semantics.dispose();
}

/// [pumpAtWidth], but on a **pushed route** — so the bar has its leading.
///
/// **The push is the gate, not a detail.** `home:` gives Material no parent
/// route, so `AppBar` builds no `BackButton` and the title measures ~48dp more
/// room than the product ever gives it. A15 found the matrix green about a bar
/// it never rendered: `ProManualBookingScreen` and `DashboardScreen` were
/// measuring 328dp of title width instead of the 264–312 they actually get.
///
/// **It LANDS on the child route; it does not tap into it.** GoRouter builds
/// the whole matched stack on the first frame and `Navigator` adds initial
/// routes with `didAdd` — animation already at 1.0 — so there is no transition
/// to settle. That is what keeps every caller's [rounds] the number of
/// sequential mock calls its subject chains, and nothing else; paying an extra
/// round for a route transition would make `settleMocks`' own docstring false.
///
/// **The host route is EMPTY, and that is measured rather than tidy.** An
/// offstage route's children stay in `allRenderObjects` and are **never laid
/// out**. So the failure mode is not a stale measurement — it is
/// `!debugNeedsLayout` tripping the moment a sweep reads `p.size`, which throws
/// an `AssertionError` rather than a `TestFailure` and reads like a broken test
/// instead of a caught defect. Measured on `a15_harness_test.dart`: a host with
/// one `Text` makes **`expectNoUndeclaredTruncation` and
/// `expectNoLegibilityCrush` both crash**; `expectNoVerticalClip` survives only
/// because its `_isPainted` filter happens to run first.
///
/// « No text » is not enough: a bare `IconButton` — with or without a tooltip —
/// still leaves one unlaid paragraph. `SizedBox.shrink()` leaves zero. The host
/// is never seen by anyone, so there is nothing to trade away.
///
/// **The router throws rather than routing.** With `home:` a stray `context.go`
/// threw and surfaced through assertion A; with a router in the tree GoRouter's
/// default `errorBuilder` would render an error page and silently replace the
/// subject. Two screens do redirect on build (`my_bookings_screen.dart:48`,
/// `dashboard_screen.dart:49`), so this is not hypothetical.
Future<void> pumpPushedAtWidth(
  WidgetTester tester, {
  required double width,
  required Widget subject,
  double scale = 1.0,
  double height = 1600,
  List<SingleChildWidget>? providers,
  int rounds = 3,
  bool leadingIsCustom = false,
}) async {
  final router = GoRouter(
    initialLocation: '/a15-host/subject',
    routes: [
      GoRoute(
        path: '/a15-host',
        builder: (_, _) => const Scaffold(body: SizedBox.shrink()),
        routes: [GoRoute(path: 'subject', builder: (_, _) => subject)],
      ),
    ],
    errorBuilder: (_, state) => throw StateError(
      'the A15 gate router was navigated to ${state.uri}; it declares two '
      'routes and the subject redirected out of them — which under `home:` '
      'would have thrown, and here would silently swap the subject for an '
      'error page',
    ),
  );
  addTearDown(router.dispose);

  await pumpAtWidth(
    tester,
    width: width,
    scale: scale,
    height: height,
    routerConfig: router,
    providers: providers,
    rounds: rounds,
  );

  // Asserted HERE so it cannot be forgotten at a call site: a subject that
  // somehow landed without its leading is measuring the bar this helper exists
  // to stop measuring.
  if (!leadingIsCustom) {
    expect(
      find.byType(BackButton),
      findsOneWidget,
      reason:
          'no leading was drawn, so the title measured ~48dp of room the '
          'product does not give it. `BackButton` and not the « Retour » '
          'tooltip: the tooltip is a `MaterialLocalizations` string and a '
          'gate should not depend on the locale',
    );
  }
}

/// Where the text engine MAY break a line: the breaking white space only.
///
/// Deliberately not `\s`. Dart's `\s` follows ECMAScript and also matches
/// U+00A0 (no-break space), U+2007 (figure space), U+202F (narrow no-break
/// space) and U+FEFF — the very characters whose job is to forbid a break.
/// French numbers are grouped with U+202F, so `\s` cut every amount into
/// three-digit « words ».
///
/// **U+200B, the zero-width space, is one** (UAX #14 LB8: the engine breaks
/// after it, and draws nothing). The app places it where an e-mail address may
/// break (`Formatters.breakableEmail`, §13.3); read on the engine 2026-11-27 —
/// « à a.kone@exemple.ci. », marked before each « . » and the « @ », broke at
/// « a.kone » / « @exemple.ci. ».
final RegExp _kBreakOpportunity = RegExp(
  '[\\u0009-\\u000D\\u0020\\u1680\\u2000-\\u2006\\u2008-\\u200B'
  '\\u2028\\u2029\\u205F\\u3000]+',
);

/// Glue left at the END of a token. It hangs past the box edge the way a
/// trailing space does — read off the engine on 2026-10-13: « 180 000 » +
/// U+00A0 (63.0dp) in a 60dp box is drawn whole, the number being 58.9dp.
final RegExp _kTrailingGlue = RegExp('[\\u00A0\\u2007\\u202F]+\$');

/// The pieces of [text] the engine may not break inside, in order.
///
/// Still an approximation, on the strict side: a hyphen is a legal break for
/// the engine (« Rendez- » / « vous » ships) and is NOT one here, which is why
/// hyphenated labels are simply not named to [expectNoMidWordBreak].
Iterable<String> unbreakableTokens(String text) => text
    .split(_kBreakOpportunity)
    .map((t) => t.replaceFirst(_kTrailingGlue, ''))
    .where((t) => t.isNotEmpty);

/// Fails if [text] is being broken INSIDE a word (§13.3, A11 C8).
///
/// **The gate could not see this, and could not have.**
/// `expectNoUndeclaredTruncation` permits wrapping *deliberately* — a heading
/// that wraps to two lines is C5's entire fix — and no overflow ever fires,
/// because wrapping is how the layout succeeds. So a date rendered
/// « 13/03/20 » / « 26 » and a button reading « Appel » / « er » both passed 846
/// tests. They were found by looking at C7's first 2× pictures.
///
/// The predicate is exact rather than heuristic: a paragraph breaks inside a
/// word **iff** its box is narrower than its widest single word. Measure the
/// widest word's intrinsic width with the paragraph's own style and compare.
///
/// **Applied by name, never as a sweep.** §13.3 says a *value the user reads as
/// one token* and a *control's label* may not break; a heading may. A blanket
/// walk would red on the headings the rule allows.
///
/// **EVERY match is checked, and A13 is why.** This took `tester.renderObject`,
/// which throws *"Bad state: Too many elements"* the moment a string renders
/// twice — and the subject A13 needed, « Salon Excellence », renders in the
/// salon header AND in every `CompactAppointmentTile` on the same page. A11 C8
/// dodged the same edge by narrowing « Rendez-vous » to « Disponibilité »;
/// here the repeated string IS the subject, so the helper had to grow up. A
/// string that renders three times must not break in any of the three.
///
/// **Paragraphs that cannot wrap are skipped, and that is exactness not
/// leniency.** `maxLines: 1` (or `softWrap: false`) truncates — it never breaks
/// a word across lines, so the box-vs-widest-word predicate is a FALSE POSITIVE
/// there. That case is [expectNoLegibilityCrush]'s, and conflating the two would
/// have made this helper red on every ellipsised one-line label narrower than
/// its longest word. Without this, A13's own subject reds on the tile it is not
/// about.
///
/// **A « word » is what the ENGINE may not break — not what `\s` separates.**
/// See [unbreakableTokens]: until 2026-10-13 this split on `\s+`, which in Dart
/// matches the no-break spaces, so « 180 000 » (grouped with U+202F) was
/// measured as « 180 » and « 000 » and a number broken in half passed
/// (docs/design/amounts-that-fit.md §1.2).
///
/// [within] narrows the check to the renderings under one subtree — a sheet,
/// a dialog — when the same string is also drawn behind it, and is being
/// asked about on its own (docs/design/app-team-email-seams.md §6).
void expectNoMidWordBreak(
  WidgetTester tester,
  String text,
  String at, {
  Finder? within,
}) {
  final rendered = within == null
      ? find.text(text)
      : find.descendant(of: within, matching: find.text(text));
  final paragraphs = tester
      .renderObjectList<RenderParagraph>(
        find.descendant(of: rendered, matching: find.byType(RichText)),
      )
      .toList();
  expect(
    paragraphs,
    isNotEmpty,
    reason: 'C: « $text » is not on screen at $at, so this asserts nothing',
  );

  var checked = 0;
  for (final p in paragraphs) {
    // A one-line paragraph truncates; it cannot break inside a word.
    if (p.maxLines == 1 || !p.softWrap) continue;
    checked += 1;

    final style = p.text.style;
    var widest = 0.0;
    var widestWord = '';
    for (final word in unbreakableTokens(text)) {
      final tp = TextPainter(
        text: TextSpan(text: word, style: style),
        textDirection: TextDirection.ltr,
        textScaler: p.textScaler,
      )..layout();
      if (tp.width > widest) {
        widest = tp.width;
        widestWord = word;
      }
      tp.dispose();
    }

    expect(
      p.size.width + _kWidthEpsilon,
      greaterThanOrEqualTo(widest),
      reason:
          '« $text » has ${p.size.width.toStringAsFixed(1)}dp at $at and its '
          'longest word « $widestWord » needs ${widest.toStringAsFixed(1)} — so it '
          'is being broken mid-word. §13.3: a value the user reads as one token, '
          'and a control\'s label, may wrap between words but never inside one.',
    );
  }

  // C — if every rendering of the string was one-line, this call measured
  // nothing at all and should not be read as a pass.
  expect(
    checked,
    greaterThan(0),
    reason:
        'every rendering of « $text » at $at is maxLines:1, so '
        'expectNoMidWordBreak asserted nothing — use expectNoLegibilityCrush',
  );
}

/// U+200B: where the app lets an e-mail address break ([_kBreakOpportunity]).
const String _kZeroWidthSpace = '\u200B';

/// Fails unless the e-mail [address] is drawn on a line of its own and breaks
/// only at its seams (SYSTEM.md §13.3): **before its « @ », or before a « . »
/// of its name part** — never inside the domain, never inside a name. A hyphen
/// stays the engine's own legal break (« @entreprise- » / « abidjan.ci »).
///
/// **Why [expectNoMidWordBreak] alone is not enough**, and it is run first, on
/// each paragraph that draws the address:
/// - it cannot see the wrong seam. Break points before EVERY « . » keep each
///   piece whole, and the engine, greedy, orphans the domain's end —
///   « koffi.yao@gmail » / « .com » (measured 2026-11-27);
/// - it cannot see where the address starts. Inline after « à », the engine
///   moves an address that fits a line to the next one whole — so a short
///   address was never broken — and starts one that does not fit on the line
///   the sentence began: « par e-mail à aminata. » / « kone@exemple.ci. ».
///
/// **Nothing is drawn after it**: the sentence's period belongs to what a
/// screen reader hears, not to the line a user reads the address from.
///
/// Found by what the user sees, not by widget: every painted paragraph whose
/// text, its U+200B removed, holds [address] — or, given [within], every such
/// paragraph under that subtree: the address on a sheet or in a dialog, while
/// the row it was opened from is drawn behind it and is asked about on its
/// own (docs/design/app-team-email-seams.md §6).
void expectEmailAddressOnItsOwnLine(
  WidgetTester tester,
  String address,
  String at, {
  Finder? within,
}) {
  final scope = within == null
      ? null
      : tester
            .renderObjectList<RenderParagraph>(
              find.descendant(of: within, matching: find.byType(RichText)),
            )
            .toSet();
  final drawn = [
    for (final p
        in tester.allRenderObjects.whereType<RenderParagraph>().toSet())
      if ((scope == null || scope.contains(p)) &&
          p.hasSize &&
          _isPainted(p) &&
          p.text
              .toPlainText()
              .replaceAll(_kZeroWidthSpace, '')
              .contains(address))
        p,
  ];
  expect(
    drawn,
    isNotEmpty,
    reason: 'C: « $address » is not on screen at $at, so this asserts nothing',
  );

  final atSign = address.lastIndexOf('@');
  for (final p in drawn) {
    final raw = p.text.toPlainText();
    expectNoMidWordBreak(tester, raw, at, within: within);

    // The drawn characters, U+200B left out, each with its line's top.
    final visible = [
      for (var i = 0; i < raw.length; i++)
        if (raw[i] != _kZeroWidthSpace) i,
    ];
    final shown = visible.map((i) => raw[i]).join();
    double lineOf(int k) => p
        .getBoxesForSelection(
          TextSelection(baseOffset: visible[k], extentOffset: visible[k] + 1),
        )
        .first
        .top;
    bool sameLine(int a, int b) => (lineOf(a) - lineOf(b)).abs() < 1;

    final from = shown.indexOf(address);
    final to = from + address.length;

    final before = shown.substring(0, from).trimRight();
    if (before.isNotEmpty) {
      expect(
        sameLine(before.length - 1, from),
        isFalse,
        reason:
            '« $address » starts on the line « $before » began, at $at: the '
            'address belongs on a line of its own (§13.3)',
      );
    }

    final after = shown.substring(to).trim();
    expect(
      after,
      isEmpty,
      reason:
          '« $after » is drawn after « $address » at $at: the address ends '
          'its line; the sentence\'s period is the screen reader\'s alone',
    );

    for (var k = from + 1; k < to; k++) {
      if (sameLine(k - 1, k)) continue;
      final inName = k - from < atSign;
      final seam =
          k - from == atSign ||
          (shown[k] == '.' && inName) ||
          shown[k - 1] == '-';
      expect(
        seam,
        isTrue,
        reason:
            '« $address » breaks between « ${shown.substring(from, k)} » and '
            '« ${shown.substring(k, to)} » at $at: an address breaks only '
            'before its « @ » or a « . » of its name part (§13.3)',
      );
    }
  }
}

/// The lines the ONE paragraph under [text] is drawn on, top to bottom, each
/// trimmed of the space it was broken at.
///
/// Read off the laid-out paragraph, character by character: each character's
/// box says which line it is on. So a value that « fits » only by breaking is
/// seen as two lines, whatever the box around it measures.
///
/// Moved here from `booking_contact_test.dart` (B20.1 —
/// docs/design/admin-salons-list-owner.md §8 « Console » item 10), where a
/// client's phone number was first read this way: the console's lists read an
/// owner's phones and address with it too.
List<String> linesOf(WidgetTester tester, Finder text) {
  final p = tester.renderObject<RenderParagraph>(
    find.descendant(of: text, matching: find.byType(RichText), matchRoot: true),
  );
  return _linesOfRange(p, 0, p.text.toPlainText().length);
}

/// The lines the characters `[from, to)` of [p] are drawn on.
List<String> _linesOfRange(RenderParagraph p, int from, int to) {
  final drawn = p.text.toPlainText();
  final lines = <int, String>{};
  for (var i = from; i < to; i++) {
    final boxes = p.getBoxesForSelection(
      TextSelection(baseOffset: i, extentOffset: i + 1),
    );
    if (boxes.isEmpty) continue;
    final top = boxes.first.top.round();
    lines[top] = (lines[top] ?? '') + drawn[i];
  }
  return [for (final l in lines.values) l.trim()];
}

/// Fails unless the phone number [shown] — as `Formatters.formatPhoneNumber`
/// writes it — is drawn **whole on ONE line** wherever it is on screen
/// (SYSTEM.md §13.3: a phone number may not break).
///
/// **Why [expectNoMidWordBreak] cannot be the gate.** It splits a value where
/// the engine may break it, and a formatted number is pairs of digits joined
/// by plain spaces: « +225 07 07 » / « 07 07 07 » keeps every pair whole and
/// passes it. A number on two lines is two half-numbers to the person who has
/// to dial it. So the drawn lines themselves are read ([linesOf]'s way), and
/// there must be exactly one, equal to the number.
///
/// Found by what the user sees, not by widget: every painted paragraph whose
/// text holds [shown] — the number alone, or after a label on the same line
/// (« Salon : +225 … »); given [within], only those under that subtree. Only
/// the number's own characters are read: a label that wraps before it is not
/// this gate's.
///
/// [count], when given, is how many paragraphs must draw it: a caller that
/// knows the number shows twice says so, and a rendering that went missing is
/// not a pass.
void expectPhoneOnOneLine(
  WidgetTester tester,
  String shown,
  String at, {
  Finder? within,
  int? count,
}) {
  final scope = within == null
      ? null
      : tester
            .renderObjectList<RenderParagraph>(
              find.descendant(of: within, matching: find.byType(RichText)),
            )
            .toSet();
  final drawn = [
    for (final p
        in tester.allRenderObjects.whereType<RenderParagraph>().toSet())
      if ((scope == null || scope.contains(p)) &&
          p.hasSize &&
          _isPainted(p) &&
          p.text.toPlainText().contains(shown))
        p,
  ];
  expect(
    drawn,
    count == null ? isNotEmpty : hasLength(count),
    reason: count == null
        ? 'C: « $shown » is not on screen at $at, so this asserts nothing'
        : 'C: « $shown » should be drawn $count time(s) at $at',
  );
  for (final p in drawn) {
    final from = p.text.toPlainText().indexOf(shown);
    final lines = _linesOfRange(p, from, from + shown.length);
    expect(
      lines,
      [shown],
      reason:
          '« $shown » is drawn on ${lines.length} lines at $at — $lines — in '
          'a box ${p.size.width.toStringAsFixed(1)}dp wide. §13.3: a phone '
          'number stays whole on one line; what is beside it moves first.',
    );
  }
}

/// U+00A0, the no-break space: [expectKeptTogether] reads it as a space.
const String _kNoBreakSpace = '\u00A0';

/// A letter or a digit: an occurrence of a phrase that runs into one is part
/// of a longer word or number (« 2 visites » inside « 12 visites »).
final RegExp _kWordChar = RegExp(r'[\p{L}\p{N}]', unicode: true);

/// Fails unless every painted paragraph that draws [phrase] draws all of it on
/// one line (§13.3): a count and the noun it counts, « 12 visites », and a
/// relative time, « il y a 25 min » (docs/design/app-count-noun-glue.md).
///
/// **Why the other checks cannot see it.** [expectNoMidWordBreak] and
/// [expectNoGluedTokenBreaks] measure tokens against their box. A count split
/// from its noun at a plain space is two tokens, each of which fits, at a break
/// the engine is allowed to take: « … · 12 » / « visites » passed both.
///
/// **U+00A0 in the drawn text is read as a space**, so [phrase] is named the
/// way a reader reads it, and the check means the same thing before the glue
/// (red) and after it (green). An occurrence that runs into a letter or a digit
/// is part of a longer word and is not this phrase.
///
/// **By name, never a sweep**, like [expectNoMidWordBreak]: a heading may
/// wrap. Fails, too, if no paragraph draws [phrase], so it never passes on
/// nothing.
void expectKeptTogether(WidgetTester tester, String phrase, String at) {
  var checked = 0;
  for (final p
      in tester.allRenderObjects.whereType<RenderParagraph>().toSet()) {
    if (!p.hasSize || !_isPainted(p)) continue;
    final shown = p.text.toPlainText().replaceAll(_kNoBreakSpace, ' ');
    for (
      var from = shown.indexOf(phrase);
      from >= 0;
      from = shown.indexOf(phrase, from + 1)
    ) {
      final to = from + phrase.length;
      if (from > 0 && _kWordChar.hasMatch(shown[from - 1])) continue;
      if (to < shown.length && _kWordChar.hasMatch(shown[to])) continue;
      checked += 1;

      double? lineOf(int i) {
        final boxes = p.getBoxesForSelection(
          TextSelection(baseOffset: i, extentOffset: i + 1),
        );
        return boxes.isEmpty ? null : boxes.first.top;
      }

      final first = lineOf(from);
      for (var k = from + 1; k < to; k++) {
        final line = lineOf(k);
        final apart =
            first == null || line == null || (line - first).abs() >= 1;
        expect(
          apart,
          isFalse,
          reason:
              '« $phrase » is drawn on two lines at $at: '
              '« ${shown.substring(from, k).trimRight()} » / '
              '« ${shown.substring(k, to).trimLeft()} », in « $shown ». '
              '§13.3: a count stays with its noun, a relative time stays '
              'whole (Formatters.count, Formatters.formatRelative)',
        );
        if (apart) break;
      }
    }
  }
  expect(
    checked,
    greaterThan(0),
    reason: 'C: « $phrase » is not on screen at $at, so this asserts nothing',
  );
}

/// Characters that glue their neighbours together: the engine never breaks a
/// line at them. A paragraph without one cannot have a broken « glued » token.
final RegExp _kGlue = RegExp('[\\u00A0\\u2007\\u202F\\u2011]');

/// Every painted, wrapping paragraph on screen that holds a glue character
/// and one of whose tokens is wider than its box — i.e. a number, a price or a
/// date the engine has had to break in the middle.
///
/// **A sweep, where [expectNoMidWordBreak] is by name** — and narrow enough to
/// be one: §13.3 lets a heading wrap, and a heading has no no-break space in
/// it. It walks what is on screen, so it can see an amount nobody thought to
/// name. Report-only for now (docs/design/amounts-that-fit.md §8.1): the count
/// it prints is what SYSTEM.md §21 registers.
List<String> gluedTokenBreaks(WidgetTester tester) =>
    _sweepGluedTokens(tester).broken;

({int examined, List<String> broken}) _sweepGluedTokens(WidgetTester tester) {
  final found = <String>[];
  var examined = 0;
  // `.toSet()`: `allRenderObjects` yields each render object TWICE (seen
  // 2026-10-13 — one paragraph, two identical entries), and this returns a
  // count that is read as a number of defects.
  for (final p
      in tester.allRenderObjects.whereType<RenderParagraph>().toSet()) {
    if (!p.hasSize || p.maxLines == 1 || !p.softWrap) continue;
    final text = p.text.toPlainText();
    if (!_kGlue.hasMatch(text)) continue;
    if (!_isPainted(p)) continue;
    examined += 1;
    for (final token in unbreakableTokens(text)) {
      if (!_kGlue.hasMatch(token)) continue;
      final tp = TextPainter(
        text: TextSpan(text: token, style: p.text.style),
        textDirection: TextDirection.ltr,
        textScaler: p.textScaler,
      )..layout();
      final needs = tp.width;
      tp.dispose();
      if (needs > p.size.width + _kWidthEpsilon) {
        found.add(
          '« $text » — « $token » needs ${needs.toStringAsFixed(1)}dp of '
          '${p.size.width.toStringAsFixed(1)}',
        );
      }
    }
  }
  return (examined: examined, broken: found);
}

/// Fails on any glued token — a value joined by a no-break space or hyphen,
/// « 1 250 000 FCFA » — that its box breaks (§13.3, SYSTEM §21 row 96).
///
/// It began as a report (it printed and asserted nothing) because the gate's
/// fixtures carried no amount large enough to break anything: 0 broken over
/// 19 subjects. The fixtures now carry seven-digit amounts (B7.10 —
/// docs/design/pro-app-batch7.md §2.10), so it asserts. A walk that examined
/// no glued paragraph passes — the subjects name their own values to
/// `expectNoMidWordBreak` where it matters.
void expectNoGluedTokenBreaks(WidgetTester tester, {required String context}) {
  final sweep = _sweepGluedTokens(tester);
  expect(
    sweep.broken,
    isEmpty,
    reason:
        '[$context] a glued value is broken inside its box '
        '(examined ${sweep.examined}): ${sweep.broken.join(' · ')}',
  );
}

/// How many characters a squeezed label must still show (§13.3, A12).
///
/// **8, and the two numbers either side of it are the whole justification.**
/// Measured by shipping this file report-only first (`0` prints the table and
/// asserts nothing) and running the width gate's six configurations:
///
/// | | shows | verdict |
/// |---|---|---|
/// | « Salon Excellence », salon page @360×2× | **0** | nothing but an ellipsis |
/// | « Beauté Divine », consumer home @360×2× | **2** | |
/// | « Salon Excellence », salon page app bar @390×2× | **7** | worst defect |
/// | « avec Kouassi Jean », review tile @360×2× | **9** | best legitimate |
/// | « Rechercher un salon… » @360×2× | 13 | declared, §21 row 56 |
///
/// So the data separates at **7 / 9** and 8 is the only value strictly between
/// them. **That is a one-character margin, which is tighter than a threshold
/// should be**, and it is recorded rather than smoothed over: if a future
/// legitimate site lands on 8, the answer is to re-measure and move the number,
/// not to widen `_kWidthEpsilon`.
///
/// The 7-char case is caught deliberately — a screen title showing 7 of 16
/// characters is a defect, not a tight fit. An earlier design pass proposed 12
/// without measuring; that would have reddened the review tile at 9.
///
/// **Re-read on 2026-11-27, once an ellipsis with no `maxLines` was measured**
/// (SYSTEM.md §21 row 100). The suite gained one legitimate site, the Pro
/// appointment list's client name at 360 × 2×, at **9**. Off the suite, two
/// sites landed exactly **on 8**: the client card at 390 × 1× and a member's
/// « Profil » at 390 × 2× (that one gone since #912). Both are below the floor
/// at 360, so neither is a legitimate site sitting on the threshold. The 7 / 9 separation holds, and
/// the number did not move.
///
/// Set to `0` to return to report-only mode when re-calibrating.
const int kMinLegibleChars = 8;

/// Is [o] flexed by its nearest enclosing `Flex`?
///
/// `Expanded` and `Flexible` create **no render object** — they are
/// `ParentDataWidget`s that write `FlexParentData.flex` onto the child's. So
/// this is a parent walk, not a widget lookup.
///
/// It stops at the FIRST `FlexParentData`, and that is the point: a paragraph
/// inside `Expanded(child: Column(child: Row(child: Text)))` is **unflexed**
/// with respect to the Row that actually squeezes it, and the Row is the
/// subject.
bool _isFlexed(RenderObject o) {
  for (RenderObject? n = o; n != null; n = n.parent) {
    final pd = n.parentData;
    if (pd is FlexParentData) return (pd.flex ?? 0) > 0;
  }
  return false;
}

/// Does `prefix…` fit [p]'s real box — its width, its `maxLines` AND its
/// ellipsis?
///
/// **`maxLines` is load-bearing, and leaving it out was a bug this gate caught
/// in itself.** The first version compared a single-line prefix width against
/// `p.size.width`, which silently treats every paragraph as one line. It is
/// right for the crush case (`maxLines: 1`) and wrong for anything taller: the
/// salon page's header is `maxLines: 2` at `headlineMedium`, so it shows ~14
/// characters across two lines while a one-line measure reported 7 and called
/// it a crush. The red was a false positive, and the fix is to ask the question
/// the way the framework answers it.
///
/// **So is the ellipsis, and leaving it out was the same bug the other way
/// round** (2026-11-27, SYSTEM.md §21 row 100). `Text(overflow: ellipsis)` with
/// no `maxLines` — the commonest truncation shape in `lib/` — is drawn on ONE
/// line: with `maxLines` null and an ellipsis set, dart:ui drops every line
/// after the first one that overflows (`ParagraphStyle`'s own contract). A
/// painter handed the paragraph's `maxLines` (null) and no ellipsis let the
/// prefix wrap onto as many lines as it liked, so every prefix « fit »: PR #905
/// measured the Pro « Équipe » roster drawing « a… » in 28dp while report mode
/// said all 30 characters showed. The painter now carries the paragraph's own
/// ellipsis, so the engine applies its rule to the measurement exactly as it
/// did to the drawing — rather than this file restating the rule as
/// `maxLines ?? 1` and drifting from it if the engine's rule ever moves. The
/// `maxLines` cases are unchanged: with a limit set, the ellipsis only
/// shortens the last line, and a prefix that needs more lines than the limit
/// exceeds it either way.
bool _prefixFits(RenderParagraph p, String text, int n) {
  final painter = TextPainter(
    text: TextSpan(text: '${text.substring(0, n)}…', style: p.text.style),
    textDirection: TextDirection.ltr,
    textScaler: p.textScaler,
    maxLines: p.maxLines,
    ellipsis: p.overflow == TextOverflow.ellipsis ? '…' : null,
  )..layout(maxWidth: p.size.width);
  final fits = !painter.didExceedMaxLines;
  painter.dispose();
  return fits;
}

/// Fails if a FLEXED label has been squeezed below legibility (§13.3, A12).
///
/// **The truncating twin of [expectNoMidWordBreak].** That one asks whether a
/// *wrapping* paragraph was given a box narrower than its widest word; this asks
/// whether a *truncating* one was given a box narrower than a readable prefix.
/// Between them they cover both ways a flex slot collapses — and neither can be
/// expressed by [expectNoUndeclaredTruncation], which skips a declared ellipsis
/// **by design** (`ellipsisIsFine`). That is why `NotificationTile`'s title,
/// crushed to ~86dp of a 240dp row by an unflexed timestamp, passed every
/// assertion this repo had (§21 row 68).
///
/// ## Two preconditions, and the second is the whole design
///
/// A subject must be **flexed** ([_isFlexed]) *and* have **`didExceedMaxLines`**.
/// Without the second, every framing of this rule fires on `CommunePill`: a
/// `Flexible` in a `mainAxisSize: min` row lays out at `min(intrinsic,
/// available)`, so « Cocody » is narrow and entirely correct. The question is
/// not "is this label narrow" but "did this label spend an ellipsis on a squeeze
/// it did not choose".
///
/// ## No `maxLines`: it depends on the ellipsis
///
/// A paragraph with no `maxLines` and **no ellipsis** wraps rather than
/// truncates, so `didExceedMaxLines` is false and the sweep skips it — its
/// crush belongs to [expectNoMidWordBreak]. One **with an ellipsis** truncates:
/// the engine draws it on one line, drops the rest, and reports
/// `didExceedMaxLines` true, so it is a subject like any `maxLines: 1` label.
///
/// ⚠️ **This paragraph used to say the opposite**, « said rather than
/// assumed », and it was neither: it claimed `didExceedMaxLines` is false
/// whenever `maxLines` is null, and so that `client_list_screen.dart`'s name
/// (ellipsis, no `maxLines`) was out of reach. Nobody had read the flag. The
/// guard let that shape through all along. It was [_prefixFits] that measured
/// it as if it wrapped and passed every one, until PR #905 read « a… » off the
/// Pro « Équipe » roster while report mode said all 30 characters showed
/// (2026-11-27, SYSTEM.md §21 row 100). `primitives_test.dart` now holds a
/// falsifier for the shape, which checks the flag and the single line before
/// it trusts the verdict.
///
/// ## Applied as a SWEEP, unlike [expectNoMidWordBreak]
///
/// That one is applied by name because §13.3 gives it a **role exception** — a
/// date may not break, a heading may. Legibility has none: three characters and
/// an ellipsis is illegible in a heading too. [except] exists for a different
/// reason — a shape where the ellipsis *is* the design, e.g. `AppSearchBar`'s
/// placeholder in a fixed-shape pill (§21 row 56) — and each entry should cite
/// its register row on the line.
void expectNoLegibilityCrush(
  WidgetTester tester, {
  int minChars = kMinLegibleChars,
  String? context,
  Iterable<String> except = const <String>[],
}) {
  final crushed = <String>[];
  final report = <String>[];

  // `.toSet()`, as in [_sweepGluedTokens], and for its reason: the walk
  // reaches one paragraph through several elements (every `Text` printed
  // three times, measured 2026-11-27), and both lists below are read as a
  // count of labels.
  for (final p
      in tester.allRenderObjects.whereType<RenderParagraph>().toSet()) {
    if (!p.didExceedMaxLines) continue;
    if (!_isFlexed(p)) continue;
    final text = p.text.toPlainText();
    if (text.isEmpty || except.contains(text)) continue;

    if (minChars <= 0) {
      // Report mode: how many characters DO fit?
      var fits = 0;
      for (var n = 1; n <= text.length; n++) {
        if (_prefixFits(p, text, n)) {
          fits = n;
        } else {
          break;
        }
      }
      report.add(
        '    « $text »  ${p.size.width.toStringAsFixed(1)}dp '
        '→ $fits chars + …',
      );
      continue;
    }

    final n = minChars < text.length ? minChars : text.length;
    if (!_prefixFits(p, text, n)) {
      crushed.add(
        '    « $text » has ${p.size.width.toStringAsFixed(1)}dp × '
        '${p.maxLines ?? 1} line(s) and cannot show $n characters',
      );
    }
  }

  if (minChars <= 0) {
    if (report.isNotEmpty) {
      // ignore: avoid_print
      print(
        'LEGIBILITY${context == null ? '' : ' ($context)'}:\n'
        '${report.join('\n')}',
      );
    }
    return;
  }

  expect(
    crushed,
    isEmpty,
    reason:
        'a flexed label was squeezed below $minChars characters'
        '${context == null ? '' : ' at $context'}:\n${crushed.join('\n')}\n'
        'The ellipsis is declared, so nothing else in this suite can see it — '
        'but a label showing three characters says nothing. §13.3: the fix is '
        'more width (flex the sibling, or wrap the row), never a smaller font.',
  );
}

/// Half a logical pixel — below anything a reader can see, above the rounding
/// noise between two `TextPainter` passes.
///
/// NOT `precisionErrorTolerance` (1e-10): the laid-out width and the intrinsic
/// width are measured by *different* painters, so they disagree in the last
/// couple of decimal places on text that fits perfectly well. At 1e-10 that
/// disagreement is a failure. The defects this gate exists to catch overrun by
/// tens of pixels.
const double _kWidthEpsilon = 0.5;

/// The vertical twin of [_kWidthEpsilon], and deliberately its own constant.
///
/// Sharing one is how a tolerance chosen for two `TextPainter` passes silently
/// becomes the tolerance for a line-height comparison. Same value today, same
/// reasoning, separate name so either can move without the other.
const double _kHeightEpsilon = 0.5;

/// Is [o] on a branch that actually gets PAINTED?
///
/// `tester.allRenderObjects` walks everything that was laid out, and layout is
/// not visibility. `DropdownButton` is the case that found this: it builds
/// **every** item so the button can show the selected one, inside an
/// `IndexedStack`. So the three form dropdowns reported « Institut de
/// manucure » clipped into a 48dp box — true of a copy no user can see, and
/// false of the one they can.
///
/// **Two questions, because one is not enough.** `RenderObject.paintsChild`
/// (`rendering/object.dart:3512`) is the framework's own answer and is
/// overridden by `RenderOpacity`, `RenderOffstage` and `RenderFittedBox` — but
/// **not** by the `_RenderVisibility` that `IndexedStack` actually uses
/// (`basic.dart:4813` wraps each child in `Visibility(maintainSize: true)`, and
/// `visibility.dart:269` builds a `_Visibility` that simply skips `paint`).
/// Asking only `paintsChild` finds nothing here; asking only the widget misses
/// opacity and offstage. Both, then.
///
/// The widget half reads `debugCreator`, which is debug-only — fine, because
/// every test runs in debug, and stated so the next reader does not reach for
/// it in product code.
bool _isPainted(RenderObject o) {
  var child = o;
  for (RenderObject? n = o.parent; n != null; child = n, n = n.parent) {
    if (!n.paintsChild(child)) return false;
  }

  // The widget half: `Visibility.of`, which reads the scope both hiders set —
  // a `Visibility(visible: false)` and, from Flutter 3.47, an `IndexedStack`'s
  // unselected child. Up to 3.44.9 `IndexedStack` wrapped each child in a
  // `Visibility`, so looking for that widget was enough; 3.47 wraps it in the
  // private scope only, and `RenderIndexedStack` keeps answering `paintsChild`
  // true, so a hidden child read as painted (primitives_test.dart's
  // « ignores a laid-out branch that is never painted » went red on 3.47.9).
  // It reads ELEMENTS, because the render objects are private.
  final creator = o.debugCreator;
  if (creator is DebugCreator && !Visibility.of(creator.element)) {
    return false;
  }
  return true;
}

/// Fails if any text is being CLIPPED VERTICALLY by a bound (§13.3, A12).
///
/// §13.3 has said *"a box that contains text may not have a fixed height"* since
/// A5 and has never had an expression. [expectGrowsWithTextScale] is the
/// hand-applied, two-pump form of the same idea, wired per widget; this is its
/// sweep, and it needs only one pump because the question is not "did the box
/// move between 1× and 2×" but "does the box give the text less than it needs".
///
/// The predicate is the framework's own arithmetic:
///
/// ```
/// getMaxIntrinsicHeight(size.width) > size.height   ⟺  text is cut off the
///                                                      bottom of its own box
/// ```
///
/// **Vertical only, and that is not an oversight.** The horizontal twin —
/// intrinsic width against laid-out width — is true of almost every sentence on
/// a 360dp phone, because wrapping is *how the layout succeeds*. That is the
/// rejected first draft [expectNoUndeclaredTruncation] records. Height has no
/// such escape: a paragraph that needs three lines and is given two loses the
/// third, silently, with nothing thrown.
///
/// **Few false positives by construction.** `RenderParagraph` lays out at the
/// given width *with its own `maxLines`*, so a `maxLines: 1` ellipsised label
/// reports one line and equals its size — the 47 declared-ellipsis sites in
/// `lib/` are silent. A paragraph that fits reports what it occupies.
///
/// **Its gap, stated:** it is paragraph-local, so a box clipping a *group*
/// (icon + label) rather than a paragraph is invisible to it. That case
/// generally throws, and assertion A owns it. The two together cover the class;
/// neither alone does.
void expectNoVerticalClip(WidgetTester tester, {String? context}) {
  final cut = <String>[];
  for (final p in tester.allRenderObjects.whereType<RenderParagraph>()) {
    if (!_isPainted(p)) continue;
    final need = p.getMaxIntrinsicHeight(p.size.width);
    if (need <= p.size.height + _kHeightEpsilon) continue;
    final text = p.text.toPlainText();
    cut.add(
      '    « ${text.length > 40 ? '${text.substring(0, 40)}…' : text} » '
      'needs ${need.toStringAsFixed(1)}dp in a '
      '${p.size.height.toStringAsFixed(1)}dp box',
    );
  }
  expect(
    cut,
    isEmpty,
    reason:
        'text is clipped by a fixed height'
        '${context == null ? '' : ' at $context'}:\n${cut.join('\n')}\n'
        '§13.3: a box that contains text may not have a fixed height — use '
        '`minHeight`, or let it grow. A clip inside a bounded box throws '
        'nothing and truncates nothing declared, so this is the only assertion '
        'that can see it.',
  );
}

/// Fails if any text in the tree is being CUT OFF without saying so (§13.3).
///
/// **This is the assertion `takeException` cannot make.** A `RenderFlex`
/// overflow throws and paints the yellow-and-black stripes; text that runs out
/// of room inside its own box does neither — it is silently clipped or faded,
/// and the test stays green about a label the user cannot finish reading. The
/// pro earnings bar clipped « Aujourd'hui » at every compact width — including
/// the 390 its golden was taken at — and 777 tests and 26 goldens had nothing to
/// say about it. This walk is what found it; A11 C4 is what fixed it.
///
/// The predicate is Flutter's own, from `RenderParagraph.performLayout`
/// (`paragraph.dart:921-922`), split into the two cases that can actually occur:
///
/// * **`didExceedMaxLines`** — the paragraph had a line budget and blew it. This
///   is the public getter the framework itself uses; it is true only when text
///   was really dropped.
/// * **`!softWrap` and the box is narrower than one line** — a paragraph that is
///   forbidden to wrap cannot spend its overflow on a second line, so an
///   intrinsic width wider than the box is text that is gone. `Tab` is the only
///   shape in `lib/` that reaches here (`tabs.dart:183` — `softWrap: false`,
///   `overflow: fade`); the app declares `TextOverflow.ellipsis` at all **47**
///   of its own overflow sites and `softWrap` at none. (46 on `main`; A11 added
///   the 47th itself — `AppSearchBar`'s declared ellipsis, §21 row 56.)
///
/// **What is deliberately NOT flagged: wrapping.** An earlier draft compared
/// `size.width` against `getMaxIntrinsicWidth` for every paragraph. That is a
/// measure of "does this sentence fit on one line", which on a 360dp phone is
/// false for most sentences and desirable for all of them — `LegalConsentText`
/// says in its own docstring that it costs four lines at 390. A gate that is red
/// on correct behaviour gets deleted, and takes the true positives with it.
///
/// [ellipsisIsFine] declares that clipping is intentional (SYSTEM.md §13.3
/// allows a declared ellipsis); pass `false` only to audit those too.
///
/// [within] scopes the walk to the paragraphs under what it finds (B0.18):
/// the audit with `ellipsisIsFine: false` on ONE line — the salon picker's
/// state — without reddening the row's own declared ellipsis beside it (the
/// salon's name), as the app-bar gate scopes it to the bar. A scope that
/// finds nothing is a caller error, not a pass.
void expectNoUndeclaredTruncation(
  WidgetTester tester, {
  bool ellipsisIsFine = true,
  String? context,
  Finder? within,
}) {
  final cut = <String>[];
  final Iterable<RenderParagraph> paragraphs;
  if (within == null) {
    paragraphs = tester.allRenderObjects.whereType<RenderParagraph>();
  } else {
    final scoped = <RenderParagraph>[];
    void collect(RenderObject o) {
      if (o is RenderParagraph) scoped.add(o);
      o.visitChildren(collect);
    }

    for (final e in within.evaluate()) {
      final o = e.renderObject;
      if (o != null) collect(o);
    }
    expect(
      scoped,
      isNotEmpty,
      reason: '$within holds no text — the scope measured nothing',
    );
    paragraphs = scoped;
  }

  for (final p in paragraphs) {
    final why = _truncationReason(p, ellipsisIsFine: ellipsisIsFine);
    if (why == null) continue;
    cut.add('  · « ${_label(p)} » — $why (overflow: ${p.overflow.name})');
  }

  expect(
    cut,
    isEmpty,
    reason:
        '${context ?? 'this layout'} cuts text off without declaring it '
        '(SYSTEM.md §13.3 — a label the user cannot finish reading is not a '
        'label):\n${cut.join('\n')}',
  );
}

/// Why this paragraph is cut, or null if it is whole.
///
/// **Extracted in A15 so the app-bar gate is a SCOPE of this rule rather than a
/// second one.** Two predicates for one question drift, and the drift is
/// invisible because both are green — §21 row 67's species. The second arm
/// matters more than it looks: an `AppBar` title is `softWrap: false` (Material
/// wraps it in a `DefaultTextStyle(softWrap: false, overflow: ellipsis)`), so
/// the arithmetic arm applies to it even on a day `didExceedMaxLines` changes
/// its mind about an ellipsized paragraph. One is a Skia behaviour; the other
/// is subtraction.
String? _truncationReason(RenderParagraph p, {required bool ellipsisIsFine}) {
  if (ellipsisIsFine && p.overflow == TextOverflow.ellipsis) return null;
  if (p.didExceedMaxLines) return 'exceeded maxLines: ${p.maxLines}';
  if (!p.softWrap &&
      p.size.width + _kWidthEpsilon < p.getMaxIntrinsicWidth(double.infinity)) {
    return 'softWrap: false, needs '
        '${p.getMaxIntrinsicWidth(double.infinity).toStringAsFixed(1)}dp '
        'in a ${p.size.width.toStringAsFixed(1)}dp box';
  }
  return null;
}

/// The plain text, one line, short enough to read in a failure message.
String _label(RenderParagraph p) {
  final text = p.text.toPlainText().replaceAll('\n', ' ');
  return text.length > 60 ? '${text.substring(0, 57)}…' : text;
}

/// **An `AppBar` title renders whole, or declares that it does not**
/// (SYSTEM.md §13.3, A15, §21 row 79).
///
/// §13.3 says text reflows rather than truncates. The app-bar title is the one
/// place in the product that structurally cannot: Material gives it one line,
/// an ellipsis and a fixed height. So the rule is satisfied by **length** — a
/// title is a label, not a sentence — and this is the gate that says so.
///
/// **It is [expectNoUndeclaredTruncation] with `ellipsisIsFine: false`, scoped
/// to the bar.** Flipping that flag on the whole sweep is not an option and the
/// reason is arithmetic: `lib/` declares `TextOverflow.ellipsis` at 47 sites, so
/// the sweep would redden all 47 at once. Web hit the same wall and had to ship
/// `clip-ok` *before* it could flip its equivalent switch.
///
/// **Three things it must not measure, each found by measuring:**
///
/// 1. `find.byType(AppBar)` descends into `actions:` and `bottom:`. Every `Tab`
///    label is `softWrap: false, overflow: fade` (`tabs.dart:183`) and a faded
///    tab would red this helper under a rule that is not about it. Paragraphs
///    under a `ButtonStyleButton` or a `Tab` are dropped.
/// 2. `find.byType(AppBar)` **matches `SliverAppBar`**, which builds one
///    internally. `provider_detail_screen.dart:184` sets no `title:`; it is
///    simply not a caller, and the guard below says so rather than passing.
/// 3. The vacuity guard is **bars > 0**, not paragraphs > 0. A subject with no
///    `AppBar` is a caller error — the shape `expectTokensWhole` uses per token.
void expectAppBarTitleWhole(WidgetTester tester, {required String at}) {
  expect(
    find.byType(AppBar),
    findsWidgets,
    reason:
        'no AppBar at $at, so expectAppBarTitleWhole asserted nothing — this '
        'is a caller error, not a pass (§21 row 70)',
  );

  final titles = tester
      .renderObjectList<RenderParagraph>(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.byType(RichText),
        ),
      )
      .where(
        (p) =>
            !_hasAncestorOfType<ButtonStyleButton>(p) &&
            !_hasAncestorOfType<Tab>(p),
      )
      .toList();

  expect(
    titles,
    isNotEmpty,
    reason:
        'the AppBar at $at has actions or tabs but no title paragraph — if '
        'that is deliberate (a SliverAppBar with a flexibleSpace, say), this '
        'screen is not a caller',
  );

  final cut = <String>[];
  for (final p in titles) {
    final why = _truncationReason(p, ellipsisIsFine: false);
    if (why != null) cut.add('  · « ${_label(p)} » — $why');
  }

  expect(
    cut,
    isEmpty,
    reason:
        'the app-bar title at $at does not fit its own bar (SYSTEM.md §13.3 — '
        'a title is a label, and a label the user cannot finish reading is not '
        'one). Shorten the TITLE, or take width back from the actions; if the '
        'string carries data the product does not own, declare it with a '
        '`// clip-ok:` saying where that information appears '
        'instead:\n${cut.join('\n')}',
  );
}

bool _hasAncestorOfType<T extends Widget>(RenderObject o) {
  final creator = o.debugCreator;
  if (creator is! DebugCreator) return false;
  var found = false;
  creator.element.visitAncestorElements((e) {
    if (e.widget is T) {
      found = true;
      return false;
    }
    return true;
  });
  return found;
}

/// **Every named token renders whole** (A14, SYSTEM.md §21 row 73).
///
/// **Renamed TO `expectTokensWhole` from `expectDayNumbersWhole` in A14b**, because the mechanism was
/// never about days: it takes arbitrary strings and asserts each one's paragraph
/// is at least as wide as the glyphs it must paint. A14b's time picker needs
/// exactly that for « 09 » and « 23 », and a second near-identical helper is how
/// A13 found four spellings of one plural rule coexisting. One predicate, one
/// name, two callers.
///
/// The defect this exists for was found on hardware, not by any of the six
/// assertions above: at `accessibility-large` (≈1.95×) on a 360×780pt iPhone,
/// Material's `showDatePicker` rendered **20, 22, 23, 24, 25 and 26 as a single
/// digit** — « 2 21 2 2 2 2 2 ». Only 21 survived, because « 1 » is narrow.
///
/// **Why nothing in this file could see it.**
///
/// - [expectNoUndeclaredTruncation] flags `didExceedMaxLines`, or a `!softWrap`
///   paragraph narrower than its intrinsic width. A day number has no
///   `maxLines` to exceed, and the general `size.width < intrinsicWidth` test is
///   true of every correctly-wrapping sentence — which is why that helper is
///   guarded and cannot be pointed here.
/// - [expectNoLegibilityCrush] has an **8-character floor**. A two-character
///   label is below it by construction.
/// - [expectNoMidWordBreak] has the right predicate — *a paragraph whose box is
///   narrower than its widest word cannot render that word* — but skips
///   `maxLines == 1 || !softWrap` paragraphs, handing that case to the crush
///   gate. For a two-character token that hand-off goes nowhere.
///
/// So the predicate is borrowed and the skip is deliberately dropped: a day
/// number — or an hour, or a minute — is a **single unbreakable token**, so
/// `maxLines: 1` does not save it: there is no second line for the digit to move
/// to, and the excess is simply not painted.
///
/// Applied **by name**, like [expectNoMidWordBreak] and for the same reason: it
/// asserts about a value the user reads as one token, and a sweep would have no
/// way to tell a day number from a heading.
void expectTokensWhole(
  WidgetTester tester,
  Iterable<String> tokens,
  String at,
) {
  // **The vacuity guard is PER TOKEN, and it was not always.** The first version
  // accumulated one `checked` counter across the whole list, so a caller could
  // pass three tokens, have two of them absent from the screen, and still pass
  // on the strength of the third. A14b's review found exactly that: the range
  // picker opens at 09:00, so « 01 » and « 02 » were nowhere on it, and six of
  // eighteen gate runs were measuring a single paragraph while the comment above
  // them claimed both columns.
  //
  // A token you asked about and that is not there is the caller's mistake, and
  // it should read as one.
  for (final token in tokens) {
    final paragraphs = tester
        .renderObjectList<RenderParagraph>(
          find.descendant(
            of: find.text(token),
            matching: find.byType(RichText),
          ),
        )
        .toList();
    expect(
      paragraphs,
      isNotEmpty,
      reason:
          'C: « $token » is not on screen at $at, so asking about it '
          'asserted nothing. Name tokens the subject actually renders.',
    );
    for (final p in paragraphs) {
      final needs = p.getMaxIntrinsicWidth(double.infinity);
      expect(
        p.size.width + _kWidthEpsilon,
        greaterThanOrEqualTo(needs),
        reason:
            '« $token » has ${p.size.width.toStringAsFixed(1)}dp and '
            'needs ${needs.toStringAsFixed(1)} at $at — it renders clipped, '
            'which is the shape of §21 row 73',
      );
    }
  }
}
