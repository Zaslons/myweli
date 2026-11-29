import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myweli/core/theme/text_styles.dart';

import '../support/fonts.dart';
import '_a11y.dart';

/// The gate's own gates (A12).
///
/// Every assertion in `_a11y.dart` is applied across the width matrix, where it
/// is expected to be **green**. Green is the right answer there and a useless
/// one here: a helper that cannot fail is indistinguishable from a helper that
/// passes, and this repo shipped six of those in a single slice (§21 row 67).
///
/// So each primitive gets one subject built to break it and one built not to.
/// A11's mutations proved the *fixes*; these prove the *instruments*.
void main() {
  setUpAll(loadRealFonts);

  // ---- expectNoVerticalClip ------------------------------------------------

  group('expectNoVerticalClip', () {
    testWidgets('fails on a fixed height that cuts the text off', (
      tester,
    ) async {
      await pumpAtWidth(
        tester,
        width: 360,
        scale: 1,
        // 20dp around three lines of `bodyLarge` — the shape §13.3 forbids by
        // name: "a box that contains text may not have a fixed height".
        home: const Scaffold(
          body: SizedBox(
            height: 20,
            child: Text(
              'Les paiements encaissés sur cette période apparaîtront ici, '
              'dès que le salon aura encaissé un acompte.',
              style: AppTextStyles.bodyLarge,
            ),
          ),
        ),
      );
      expect(
        () => expectNoVerticalClip(tester),
        throwsA(isA<TestFailure>()),
        reason:
            'a 20dp box around three lines is the defect this exists for; '
            'if it passes, the sweep is decoration',
      );
    });

    testWidgets('passes when the box can grow', (tester) async {
      await pumpAtWidth(
        tester,
        width: 360,
        scale: 1,
        home: Scaffold(
          // The §13.3 answer: a MINIMUM, which the text may exceed.
          // (`ConstrainedBox` is not a const constructor — its assert calls a
          // method — so this subtree cannot be `const`.)
          body: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 20),
            child: const Text(
              'Les paiements encaissés sur cette période apparaîtront ici, '
              'dès que le salon aura encaissé un acompte.',
              style: AppTextStyles.bodyLarge,
            ),
          ),
        ),
      );
      expectNoVerticalClip(tester);
    });

    testWidgets('ignores a laid-out branch that is never painted', (
      tester,
    ) async {
      // `IndexedStack` lays every child out at its own size and paints one.
      // `DropdownButton` builds all its items that way, which is how the three
      // form dropdowns first reported « Institut de manucure » clipped into a
      // 48dp box — true of a copy no user can see. Without `_isPainted` this
      // test fails, and the gate reports a defect that is not there.
      await pumpAtWidth(
        tester,
        width: 360,
        scale: 1,
        home: const Scaffold(
          body: SizedBox(
            // 30dp: one line of `bodyLarge` is 24, so the VISIBLE child fits
            // and only the hidden one would report a clip. (At 20 the visible
            // child is clipped too, and the test passes for the wrong reason —
            // which is what it did first.)
            height: 30,
            child: IndexedStack(
              index: 0,
              children: [
                Text('court', style: AppTextStyles.bodyLarge),
                Text(
                  'Une phrase bien plus longue qui ne tiendrait jamais dans '
                  'vingt pixels de hauteur, et que personne ne voit.',
                  style: AppTextStyles.bodyLarge,
                ),
              ],
            ),
          ),
        ),
      );
      expectNoVerticalClip(tester);
    });
  });

  // ---- expectNoLegibilityCrush ---------------------------------------------

  group('expectNoLegibilityCrush', () {
    testWidgets('fails when a flexed label is squeezed to a few characters', (
      tester,
    ) async {
      await pumpAtWidth(
        tester,
        width: 360,
        scale: 1,
        home: const Scaffold(
          body: Row(
            children: [
              Expanded(
                child: Text(
                  'Salon Excellence',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.titleSmall,
                ),
              ),
              // Unflexed and wide: the shape `CompactAppointmentTile` had.
              SizedBox(width: 320, child: Text('chip')),
            ],
          ),
        ),
      );
      expect(
        () => expectNoLegibilityCrush(tester),
        throwsA(isA<TestFailure>()),
        reason:
            'the label has ~30dp here. If this passes, the threshold is '
            'not measuring anything',
      );
    });

    testWidgets('ignores a flexed label that FITS — the CommunePill case', (
      tester,
    ) async {
      // The precondition that makes the whole primitive work: a `Flexible` in a
      // `mainAxisSize: min` row lays out at `min(intrinsic, available)`, so a
      // short label is narrow and entirely correct. Only `didExceedMaxLines`
      // separates that from a squeeze.
      await pumpAtWidth(
        tester,
        width: 360,
        scale: 1,
        home: const Scaffold(
          body: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  'Cocody',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.bodyMedium,
                ),
              ),
            ],
          ),
        ),
      );
      expectNoLegibilityCrush(tester);
    });

    testWidgets('ignores a multi-line label that uses both its lines', (
      tester,
    ) async {
      // The false positive this primitive shipped with for one commit: the
      // predicate measured a SINGLE line, so a `maxLines: 2` header showing ~14
      // characters across two was reported as showing 7 and called a crush.
      //
      // **270, not 40** — and the adversarial review is why. At 40 the label
      // gets a 320dp box, « Salon Excellence » fits on one line inside it, so
      // `didExceedMaxLines` is false and `expectNoLegibilityCrush` skips the
      // subject at its first guard: `_prefixFits` was never called, and this
      // test was green against the BUGGY predicate as happily as against the
      // fixed one. A regression test for a predicate that never runs the
      // predicate is §21 row 67's failure with a self-test's name on it.
      //
      // 270 leaves a 90dp box, which is the window that discriminates:
      // « Salon Ex… » is ~112dp on ONE line, so a single-line measurement
      // calls this a crush — and it wraps to « Salon » / « Ex… » well inside
      // 90dp, so the maxLines-aware one correctly does not.
      await pumpAtWidth(
        tester,
        width: 360,
        scale: 1,
        home: const Scaffold(
          body: Row(
            children: [
              Expanded(
                child: Text(
                  'Salon Excellence Beauté',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.headlineMedium,
                ),
              ),
              SizedBox(width: 270, child: Icon(Icons.verified)),
            ],
          ),
        ),
      );
      // C — without this the subject may simply not truncate, which is exactly
      // how the 40dp version passed.
      expect(
        tester
            .renderObject<RenderParagraph>(find.text('Salon Excellence Beauté'))
            .didExceedMaxLines,
        isTrue,
        reason:
            'the fixture does not truncate, so expectNoLegibilityCrush '
            'skips it before `_prefixFits` is ever called',
      );
      expectNoLegibilityCrush(tester);
    });

    // ---- An ellipsis with NO `maxLines` (2026-11-27) ----------------------
    //
    // The most common truncation shape in `lib/` — `Text(overflow: ellipsis)`
    // and nothing else — and this gate could not see it. PR #905 measured the
    // Pro « Équipe » roster drawing a member's address in 28dp at 360 × 200 %
    // as « a… », while the sweep in report mode said the row showed all 30
    // characters ([app-team-email-seams.md] §2, §7).
    //
    // The paragraph's own guard was never the problem: the engine draws an
    // ellipsised paragraph with no `maxLines` on ONE line and reports
    // `didExceedMaxLines` for it. The problem was `_prefixFits`, which laid the
    // prefix out with `maxLines: p.maxLines` — null — and no ellipsis, so the
    // prefix wrapped onto as many lines as it liked and always « fit ».

    /// The paragraph rendering [text], asserted to be the shape under test:
    /// no `maxLines`, an ellipsis, drawn on one line and truncated by it.
    ///
    /// C — without these the falsifier below could go red for a reason that
    /// is not this one (a fixture that wraps, or does not truncate, never
    /// reaches `_prefixFits` at all).
    RenderParagraph ellipsisWithoutMaxLines(WidgetTester tester, String text) {
      final p = tester.renderObject<RenderParagraph>(find.text(text));
      expect(p.maxLines, isNull, reason: 'the shape is « no maxLines »');
      expect(p.overflow, TextOverflow.ellipsis);
      expect(
        p.didExceedMaxLines,
        isTrue,
        reason:
            'the engine reports an ellipsised paragraph with no maxLines as '
            'exceeded once it truncates — if this ever reads false, the '
            'sweep skips the shape at its first guard and the falsifier '
            'below is red for that reason, not for _prefixFits',
      );
      final oneLine = TextPainter(
        text: TextSpan(text: 'M', style: p.text.style),
        textDirection: TextDirection.ltr,
        textScaler: p.textScaler,
      )..layout();
      final lineHeight = oneLine.height;
      oneLine.dispose();
      expect(
        p.size.height,
        lessThan(lineHeight * 1.5),
        reason:
            'the engine draws an ellipsised paragraph with no maxLines on '
            'ONE line (${p.size.height.toStringAsFixed(1)}dp tall, a line is '
            '${lineHeight.toStringAsFixed(1)}) — the behaviour the gate now '
            'measures by',
      );
      return p;
    }

    testWidgets('fails on an ellipsis with no maxLines, squeezed below the '
        'floor — the « Équipe » roster shape', (tester) async {
      await pumpAtWidth(
        tester,
        width: 360,
        scale: 1,
        home: const Scaffold(
          body: Row(
            children: [
              // `Flexible`, `bodyLarge`, ellipsis, no `maxLines`: the roster
              // row's address as #905 found it.
              Flexible(
                child: Text(
                  'aminata.kone@exemple.ci',
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.bodyLarge,
                ),
              ),
              // Unflexed and wide, the role chip's part: 40dp are left, and
              // eight characters of `bodyLarge` plus « … » need about 70.
              SizedBox(width: 320, child: Text('Collaborateur')),
            ],
          ),
        ),
      );
      ellipsisWithoutMaxLines(tester, 'aminata.kone@exemple.ci');
      expect(
        () => expectNoLegibilityCrush(tester),
        throwsA(isA<TestFailure>()),
        reason:
            'the address has ~40dp on one line and shows three or four '
            'characters. If this passes, the gate is measuring a paragraph '
            'that wraps — which the engine never drew',
      );
    });

    testWidgets('passes an ellipsis with no maxLines that keeps a readable '
        'prefix', (tester) async {
      // The twin: the same shape, truncated, with room for well over eight
      // characters on its one line. A gate that fired here would be counting
      // ellipses, not illegible ones.
      //
      // **Several words, on purpose.** The falsifier's address is one
      // unbreakable piece, so « drawn on one line » says nothing there about
      // words that COULD wrap. These could — « Institut de » fits 140dp —
      // and the engine still draws one line, which is the rule the gate now
      // measures by.
      await pumpAtWidth(
        tester,
        width: 360,
        scale: 1,
        home: const Scaffold(
          body: Row(
            children: [
              Flexible(
                child: Text(
                  'Institut de Beauté Cocody Riviera',
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.bodyLarge,
                ),
              ),
              // 140dp left: the name does not fit (it truncates — the guard
              // checks) but a dozen characters and « … » do.
              SizedBox(width: 220, child: Text('Collaborateur')),
            ],
          ),
        ),
      );
      ellipsisWithoutMaxLines(tester, 'Institut de Beauté Cocody Riviera');
      expectNoLegibilityCrush(tester);
    });
  });
  group('expectNoMidWordBreak', () {
    // A13. This helper took `tester.renderObject`, which throws
    // "Bad state: Too many elements" the moment its string renders twice — and
    // A13's own subject, « Salon Excellence », renders in the salon header AND
    // in every appointment tile on the same page. A11 C8 had dodged the same
    // edge by picking a string that appears once.
    //
    // Both renderings are here, and they are deliberately opposite: a WIDE
    // one-line tile that truncates, and a NARROW wrapping header that breaks.
    // If the helper checked only the first match it would pass; if it did not
    // skip one-line paragraphs it would red on the tile for the wrong reason.
    testWidgets('checks every rendering, not just the first', (tester) async {
      await pumpAtWidth(
        tester,
        width: 360,
        scale: 1,
        home: const Scaffold(
          body: Column(
            children: [
              // Renders first, cannot break (maxLines: 1), and is wide enough
              // to pass anyway — the decoy.
              SizedBox(
                width: 300,
                child: Text(
                  'Salon Excellence',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.bodySmall,
                ),
              ),
              // Renders second, wraps, and its box is far narrower than
              // « Excellence » — the real defect.
              SizedBox(
                width: 60,
                child: Text(
                  'Salon Excellence',
                  maxLines: 2,
                  style: AppTextStyles.headlineMedium,
                ),
              ),
            ],
          ),
        ),
      );
      expect(
        () => expectNoMidWordBreak(tester, 'Salon Excellence', '360dp × 1×'),
        throwsA(isA<TestFailure>()),
      );
    });

    // The mirror: a one-line label narrower than its longest word is NOT a
    // mid-word break — it truncates. Reporting it here would duplicate
    // `expectNoLegibilityCrush` and make this helper unusable as a by-name gate.
    testWidgets('ignores a one-line label that truncates instead of breaking', (
      tester,
    ) async {
      await pumpAtWidth(
        tester,
        width: 360,
        scale: 1,
        home: const Scaffold(
          body: Row(
            children: [
              SizedBox(
                width: 60,
                child: Text(
                  'Salon Excellence',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.headlineMedium,
                ),
              ),
              SizedBox(
                width: 200,
                child: Text(
                  'Salon Excellence',
                  maxLines: 2,
                  style: AppTextStyles.bodySmall,
                ),
              ),
            ],
          ),
        ),
      );
      // The 60dp one-liner is skipped; the 200dp wrapping one fits.
      expectNoMidWordBreak(tester, 'Salon Excellence', '360dp × 1×');
    });

    // ...and if EVERY rendering is one-line, the call measured nothing. A
    // helper that returns quietly in that case is §21 row 67's failure mode.
    testWidgets('fails loudly when every rendering is one-line', (
      tester,
    ) async {
      await pumpAtWidth(
        tester,
        width: 360,
        scale: 1,
        home: const Scaffold(
          body: SizedBox(
            width: 60,
            child: Text(
              'Salon Excellence',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.headlineMedium,
            ),
          ),
        ),
      );
      expect(
        () => expectNoMidWordBreak(tester, 'Salon Excellence', '360dp × 1×'),
        throwsA(isA<TestFailure>()),
      );
    });

    // docs/design/amounts-that-fit.md §1.2 — the instrument had never been
    // shown a NUMBER. French groups thousands with U+202F (narrow no-break
    // space), the helper split its text on `\s`, and Dart's `\s` matches
    // U+202F and U+00A0: « 180 000 » was measured as « 180 » and « 000 », so a
    // box narrower than the number and wider than each group passed. The
    // engine does the opposite — no-break spaces are glue — and what it draws
    // in that box was read off it, not assumed (2026-10-13, titleMedium, real
    // fonts): « 180 000 » is 58.9dp; in 60dp it stays whole and the unit
    // wraps; in 56dp it is « 180 00 » / « 0 FCFA ».
    group('a number grouped with no-break spaces is ONE token', () {
      Future<void> pumpAmount(WidgetTester tester, String amount, double box) =>
          pumpAtWidth(
            tester,
            width: 360,
            scale: 1,
            home: Scaffold(
              body: SizedBox(
                width: box,
                child: Text(amount, style: AppTextStyles.titleMedium),
              ),
            ),
          );

      // The falsifier. Red on the `\s` helper: its widest « word » was
      // « FCFA » (37.8dp), which fits 56.
      testWidgets('fails when the box is narrower than the number', (
        tester,
      ) async {
        const amount = '180\u202F000 FCFA';
        await pumpAmount(tester, amount, 56);
        expect(
          () => expectNoMidWordBreak(tester, amount, '56dp'),
          throwsA(isA<TestFailure>()),
        );
      });

      // The mirror: the number fits, the unit goes to the next line. That
      // break is at a plain space and is what every narrow tile relies on.
      testWidgets('passes when only the unit wraps', (tester) async {
        const amount = '180\u202F000 FCFA';
        await pumpAmount(tester, amount, 60);
        expectNoMidWordBreak(tester, amount, '60dp');
      });

      // Ordinary spaces ARE break opportunities: the same digits in a box far
      // narrower than « 180 000 » may legally wrap between the groups.
      testWidgets('ordinary spaces still separate words', (tester) async {
        const amount = '180 000 FCFA';
        await pumpAmount(tester, amount, 40);
        expectNoMidWordBreak(tester, amount, '40dp');
      });

      // A no-break space left at the END of a token (the currency pattern
      // leaves one before the unit) hangs past the box edge like any trailing
      // space: in 60dp the engine still draws « 180 000 » whole. Counting it
      // (63.0dp) would red on text that renders correctly.
      testWidgets('a trailing no-break space is not part of the width', (
        tester,
      ) async {
        const amount = '180\u202F000\u00A0 FCFA';
        await pumpAmount(tester, amount, 60);
        expectNoMidWordBreak(tester, amount, '60dp');
      });

      testWidgets('…and it does not hide a number that really breaks', (
        tester,
      ) async {
        const amount = '180\u202F000\u00A0 FCFA';
        await pumpAmount(tester, amount, 56);
        expect(
          () => expectNoMidWordBreak(tester, amount, '56dp'),
          throwsA(isA<TestFailure>()),
        );
      });
    });
  });

  // The sweep twin of the group above (docs/design/amounts-that-fit.md §8.1).
  group('gluedTokenBreaks', () {
    Future<void> pump(WidgetTester tester, Widget child) =>
        pumpAtWidth(tester, width: 360, scale: 1, home: Scaffold(body: child));

    testWidgets('finds an amount nobody named', (tester) async {
      await pump(
        tester,
        const SizedBox(
          width: 56,
          child: Text('180\u202F000 FCFA', style: AppTextStyles.titleMedium),
        ),
      );
      final found = gluedTokenBreaks(tester);
      expect(found, hasLength(1));
      expect(found.single, contains('« 180\u202F000 » needs'));
    });

    testWidgets('is silent when the number fits and only the unit wraps', (
      tester,
    ) async {
      await pump(
        tester,
        const SizedBox(
          width: 60,
          child: Text('180\u202F000 FCFA', style: AppTextStyles.titleMedium),
        ),
      );
      expect(gluedTokenBreaks(tester), isEmpty);
    });

    // §13.3 lets a heading wrap, even inside a word it cannot fit: that is
    // why this is a sweep over GLUED tokens and not over every word.
    testWidgets('ignores a broken word that has no glue in it', (tester) async {
      await pump(
        tester,
        const SizedBox(
          width: 60,
          child: Text('Salon Excellence', style: AppTextStyles.headlineMedium),
        ),
      );
      expect(gluedTokenBreaks(tester), isEmpty);
    });

    // The glue filter is per TOKEN: a paragraph that holds an amount AND a
    // long plain word reports the amount only if the amount is what broke.
    testWidgets('reports the glued token, not its plain neighbour', (
      tester,
    ) async {
      await pump(
        tester,
        const SizedBox(
          width: 100,
          child: Text(
            'Excellence 5\u202F000 FCFA',
            style: AppTextStyles.headlineMedium,
          ),
        ),
      );
      // « Excellence » at 28sp is wider than 100dp and breaks; « 5 000 » fits.
      expect(gluedTokenBreaks(tester), isEmpty);
    });

    testWidgets('ignores a one-line paragraph, which truncates', (
      tester,
    ) async {
      await pump(
        tester,
        const SizedBox(
          width: 56,
          child: Text(
            '180\u202F000 FCFA',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.titleMedium,
          ),
        ),
      );
      expect(gluedTokenBreaks(tester), isEmpty);
    });
  });

  group('expectTokensWhole', () {
    testWidgets('fails when a two-digit day is wider than its box', (
      tester,
    ) async {
      // 20dp around « 20 » at 2×: the shape row 73 measured, reproduced with a
      // `SizedBox` so the failure is arithmetic rather than Material's.
      await pumpAtWidth(
        tester,
        width: 360,
        scale: 2,
        home: const Scaffold(
          body: Center(
            child: SizedBox(
              width: 20,
              child: Text('20', style: AppTextStyles.bodyMedium),
            ),
          ),
        ),
      );
      expect(
        () => expectTokensWhole(tester, const ['20'], 'the falsifier'),
        throwsA(isA<TestFailure>()),
        reason:
            'a 20dp box cannot hold « 20 » at 2×. If this passes, the '
            'primitive is measuring nothing and row 67 has a seventh member',
      );
    });

    testWidgets(
      'ignores a day that FITS — the assertion is not "any narrow box"',
      (tester) async {
        await pumpAtWidth(
          tester,
          width: 360,
          scale: 2,
          home: const Scaffold(
            body: Center(
              child: SizedBox(
                width: 80,
                child: Text('20', style: AppTextStyles.bodyMedium),
              ),
            ),
          ),
        );
        expectTokensWhole(tester, const ['20'], 'the control');
      },
    );

    testWidgets('fails LOUDLY when the day is not on screen at all', (
      tester,
    ) async {
      // The vacuity guard. A picker that never opened would otherwise sweep
      // nothing and report clean — which is the failure mode `layout_test.dart`
      // calls "the assertion most likely to be deleted".
      await pumpAtWidth(
        tester,
        width: 360,
        scale: 1,
        home: const Scaffold(body: SizedBox.shrink()),
      );
      expect(
        () => expectTokensWhole(tester, const ['20'], 'the empty screen'),
        throwsA(isA<TestFailure>()),
        reason:
            'asserting about days that are not rendered must be an error, '
            'not a pass',
      );
    });
  });

  group('expectAppBarTitleWhole', () {
    testWidgets('fails on a title that does not fit its own bar', (
      tester,
    ) async {
      // The real defect, unplanted: « Nouveau rendez-vous » on a pushed bar at
      // 2×. Material clamps a title to 1.34×, so this is the worst the string
      // ever gets — and it still needs more than the bar has.
      await pumpPushedAtWidth(
        tester,
        width: 360,
        scale: 2,
        rounds: 0,
        subject: Scaffold(
          appBar: AppBar(title: const Text('Nouveau rendez-vous')),
        ),
      );
      expect(
        () => expectAppBarTitleWhole(tester, at: 'the falsifier'),
        throwsA(isA<TestFailure>()),
        reason:
            'if this passes, the gate is measuring nothing and row 79 stays '
            'open with a green suite on top of it',
      );
    });

    testWidgets('ignores a title that FITS — not "any pushed bar"', (
      tester,
    ) async {
      // The pair. Same bar, same scale, a shorter label.
      await pumpPushedAtWidth(
        tester,
        width: 360,
        scale: 2,
        rounds: 0,
        subject: Scaffold(appBar: AppBar(title: const Text('Réserver'))),
      );
      expectAppBarTitleWhole(tester, at: 'the control');
    });

    testWidgets('ignores a faded TAB and an icon ACTION — the bar is not only '
        'its title', (tester) async {
      // `find.byType(AppBar)` descends into `actions:` and `bottom:`. Every
      // `Tab` label is `softWrap: false, overflow: fade` (`tabs.dart:183`), so
      // without the ancestor filter this bar reds under a rule that is not
      // about it — the long tab below is deliberately unreadable.
      await pumpPushedAtWidth(
        tester,
        width: 360,
        scale: 2,
        rounds: 0,
        subject: DefaultTabController(
          length: 2,
          child: Scaffold(
            appBar: AppBar(
              title: const Text('Avis'),
              actions: [
                IconButton(
                  onPressed: () {},
                  icon: const Icon(Icons.done_all),
                  tooltip: 'Tout marquer comme lu',
                ),
              ],
              bottom: const TabBar(
                tabs: [
                  Tab(text: 'Un intitulé d’onglet vraiment très long'),
                  Tab(text: 'Deux'),
                ],
              ),
            ),
          ),
        ),
      );
      expectAppBarTitleWhole(tester, at: 'the neighbours');
    });

    testWidgets('a TEXT action can starve even a four-letter title', (
      tester,
    ) async {
      // Measured while writing the test above, and it is A15's sharpest
      // finding: an action's label is scaled by the FULL system scaler — the
      // 1.34 clamp wraps the TITLE alone (`app_bar.dart:1092`) — so a
      // `TextButton` reading « Tout marquer comme lu » leaves « Avis », four
      // characters, unable to fit. On an action-bearing bar the title is not
      // the defect, and no amount of shortening it would be.
      await pumpPushedAtWidth(
        tester,
        width: 360,
        scale: 2,
        rounds: 0,
        subject: Scaffold(
          appBar: AppBar(
            title: const Text('Avis'),
            actions: [
              TextButton(
                onPressed: () {},
                child: const Text('Tout marquer comme lu'),
              ),
            ],
          ),
        ),
      );
      expect(
        () => expectAppBarTitleWhole(tester, at: 'the starved title'),
        throwsA(isA<TestFailure>()),
        reason:
            'if a four-letter title fits beside that action, the width '
            'arithmetic in §4 is wrong and the three action conversions were '
            'unnecessary',
      );
    });

    testWidgets('fails LOUDLY when the subject has no AppBar at all', (
      tester,
    ) async {
      // The vacuity guard, and it is `bars > 0` rather than `paragraphs > 0`:
      // a caller that pumped the wrong screen must be an error, not a pass.
      await pumpPushedAtWidth(
        tester,
        width: 360,
        rounds: 0,
        subject: const Scaffold(body: SizedBox.shrink()),
        leadingIsCustom: true,
      );
      expect(
        () => expectAppBarTitleWhole(tester, at: 'the empty screen'),
        throwsA(isA<TestFailure>()),
        reason:
            'asserting about a bar that is not rendered must be an error, '
            'not a pass',
      );
    });
  });

  // ---- expectKeptTogether (docs/design/app-count-noun-glue.md §6) ---------

  group('expectKeptTogether', () {
    final style = AppTextStyles.bodyMedium.copyWith(fontFamily: kRealFont);

    double widthOf(String text) {
      final tp = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: TextDirection.ltr,
      )..layout();
      final w = tp.width;
      tp.dispose();
      return w;
    }

    /// [text] in a box that holds « Client · 12 » and not one letter more:
    /// at a plain space, the engine ends the line on « 12 ».
    Future<void> pump(WidgetTester tester, String text) => pumpAtWidth(
      tester,
      width: 360,
      scale: 1,
      home: Scaffold(
        body: SizedBox(
          width: widthOf('Client · 12') + 4,
          child: Text(text, style: style),
        ),
      ),
    );

    // The falsifier: the split the client list drew at 2× (« … · 12 » /
    // « visites »). Both halves fit, so no token gate fires on it.
    testWidgets('fails when the count ends one line and its noun starts the '
        'next', (tester) async {
      await pump(tester, 'Client · 12 visites');
      expect(
        () => expectKeptTogether(tester, '12 visites', 'the falsifier'),
        throwsA(isA<TestFailure>()),
      );
    });

    // The twin, and the engine's half of the claim: at U+00A0 it moves the
    // whole count to the next line, and the phrase is named with a space.
    testWidgets('passes when a no-break space glues them', (tester) async {
      await pump(tester, 'Client · 12\u00A0visites');
      expectKeptTogether(tester, '12 visites', 'the twin');
    });

    // The vacuity guard: a phrase nobody drew is an error, not a pass.
    testWidgets('fails LOUDLY when the phrase is not on screen', (
      tester,
    ) async {
      await pump(tester, 'Client · 12\u00A0visites');
      expect(
        () => expectKeptTogether(tester, '3 visites', 'the empty check'),
        throwsA(isA<TestFailure>()),
      );
    });

    // « 2 visites » inside « 12 visites » is not the phrase: checking it
    // there would pass a split « 1 » / « 2 visites » unseen.
    testWidgets('does not read a phrase inside a longer number', (
      tester,
    ) async {
      await pump(tester, 'Client · 12\u00A0visites');
      expect(
        () => expectKeptTogether(tester, '2 visites', 'inside « 12 »'),
        throwsA(isA<TestFailure>()),
      );
    });
  });
}
