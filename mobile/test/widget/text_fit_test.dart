import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myweli/core/theme/app_theme.dart';
import 'package:myweli/core/theme/text_styles.dart';
import 'package:myweli/core/utils/formatters.dart';
import 'package:myweli/core/utils/text_fit.dart';

import '../support/fonts.dart';

/// docs/design/amounts-that-fit.md §5 — the measure a layout decides by.
///
/// It is a second copy of what `Text.build` does to a style, so its first
/// duty is to AGREE with `Text`: the tests below draw a string and compare
/// the paragraph's width with the measure, under every condition `Text`
/// reads from the context.
void main() {
  setUpAll(loadRealFonts);

  const nnbsp = ' ';

  group('tokens — what the engine may not break', () {
    test('a grouped number is one token, its unit another', () {
      expect(TextFit.tokens('180${nnbsp}000 FCFA'), ['180${nnbsp}000', 'FCFA']);
      expect(TextFit.tokens('1${nnbsp}250${nnbsp}000 FCFA'), [
        '1${nnbsp}250${nnbsp}000',
        'FCFA',
      ]);
    });

    test('a range breaks around its dash, never inside an amount', () {
      expect(TextFit.tokens('15${nnbsp}000 – 25${nnbsp}000 FCFA'), [
        '15${nnbsp}000',
        '–',
        '25${nnbsp}000',
        'FCFA',
      ]);
    });

    test('a hyphen between letters is a legal break; between digits not', () {
      expect(TextFit.tokens('Rendez-vous'), ['Rendez-', 'vous']);
      expect(TextFit.tokens('2026-10-13'), ['2026-10-13']);
      expect(TextFit.tokens('-5${nnbsp}000 FCFA'), ['-5${nnbsp}000', 'FCFA']);
    });

    test('glue left at the end of a token is not part of it', () {
      expect(TextFit.tokens('180${nnbsp}000  FCFA'), [
        '180${nnbsp}000',
        'FCFA',
      ]);
    });

    test('words, dates and phone pairs split at their spaces', () {
      expect(TextFit.tokens('13 oct. 2026'), ['13', 'oct.', '2026']);
      expect(TextFit.tokens('+225 07 00 00 01 01'), [
        '+225',
        '07',
        '00',
        '00',
        '01',
        '01',
      ]);
      expect(TextFit.tokens('  '), isEmpty);
    });

    // docs/design/admin-salons-list-owner.md §2.4, §2.11: the split did not
    // know U+200B, so a marked address measured as one token, whole.
    test('an e-mail address splits at its break marks (U+200B)', () {
      expect(TextFit.tokens('awa\u200B@example.com'), ['awa', '@example.com']);
      expect(
        TextFit.tokens(Formatters.breakableEmail('aminata.kone@example.com')),
        ['aminata', '.kone', '@example.com'],
      );
      // Unmarked, it is one token: nothing tells the engine where to break.
      expect(TextFit.tokens('aminata.kone@example.com'), [
        'aminata.kone@example.com',
      ]);
      // No mark in the domain, and none is invented.
      expect(
        TextFit.tokens(Formatters.breakableEmail('awa@mail.example.com')),
        ['awa', '@mail.example.com'],
      );
    });

    test('a hyphen in an address stays the engine’s own break', () {
      expect(TextFit.tokens(Formatters.breakableEmail('awa@mon-salon.test')), [
        'awa',
        '@mon-',
        'salon.test',
      ]);
      expect(TextFit.tokens(Formatters.breakableEmail('a-2@example.com')), [
        'a-2',
        '@example.com',
      ]);
    });
  });

  /// Pumps [text] under [media], and hands back the width `Text` drew it at
  /// and the width [TextFit] measures from the same context.
  Future<({double drawn, double measured})> drawAndMeasure(
    WidgetTester tester,
    String text,
    TextStyle style, {
    MediaQueryData Function(MediaQueryData)? media,
  }) async {
    late TextFit fit;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(fontFamily: kRealFont),
        builder: (context, child) => MediaQuery(
          data: (media ?? (m) => m)(MediaQuery.of(context)),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) {
              fit = TextFit.of(context);
              // A Row gives its child an unbounded width: one line, as wide
              // as the text is.
              return Row(children: [Text(text, style: style)]);
            },
          ),
        ),
      ),
    );
    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(of: find.text(text), matching: find.byType(RichText)),
    );
    return (drawn: paragraph.size.width, measured: fit.lineWidth(text, style));
  }

  group('the measure is what Text draws', () {
    const amount = '180${nnbsp}000';

    testWidgets('a style that names no font — the theme supplies it', (
      tester,
    ) async {
      final r = await drawAndMeasure(tester, amount, AppTextStyles.titleMedium);
      expect(r.measured, closeTo(r.drawn, 0.01));
      // …and it is the real face, not the test placeholder (every glyph a
      // square of the font size would make this 112dp). A RANGE, not the
      // number: Roboto has no glyph for U+202F, so each platform draws the
      // grouping space at its own fallback width — « 180 000 » is 58.9dp on
      // macOS and 57.6 on the Linux runner, where an exact figure failed CI.
      expect(r.drawn, inExclusiveRange(50, 70));
    });

    testWidgets('at a larger text size', (tester) async {
      final r = await drawAndMeasure(
        tester,
        amount,
        AppTextStyles.titleMedium,
        media: (m) => m.copyWith(textScaler: const TextScaler.linear(1.3)),
      );
      expect(r.measured, closeTo(r.drawn, 0.01));
      expect(r.drawn, greaterThan(70));
    });

    testWidgets('with OS bold text', (tester) async {
      final plain = await drawAndMeasure(
        tester,
        amount,
        AppTextStyles.bodyMedium,
      );
      final bold = await drawAndMeasure(
        tester,
        amount,
        AppTextStyles.bodyMedium,
        media: (m) => m.copyWith(boldText: true),
      );
      expect(bold.measured, closeTo(bold.drawn, 0.01));
      expect(bold.drawn, greaterThan(plain.drawn), reason: 'bold is wider');
    });

    testWidgets('with a letter-spacing override', (tester) async {
      final plain = await drawAndMeasure(
        tester,
        amount,
        AppTextStyles.titleMedium,
      );
      final spaced = await drawAndMeasure(
        tester,
        amount,
        AppTextStyles.titleMedium,
        media: (m) => m.applyTextStyleOverrides(
          lineHeightScaleFactorOverride: null,
          letterSpacingOverride: 2,
          wordSpacingOverride: null,
          paragraphSpacingOverride: null,
        ),
      );
      expect(spaced.measured, closeTo(spaced.drawn, 0.01));
      expect(spaced.drawn, greaterThan(plain.drawn + 5));
    });
  });

  group('holds / columns', () {
    Future<TextFit> fitOf(WidgetTester tester) async {
      late TextFit fit;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeData(fontFamily: kRealFont),
          // A Scaffold, as on every real screen: it is what puts the themed
          // DefaultTextStyle (and so the font) above the measure. Without it
          // the fallback style applies and « 180 000 » measures another face.
          home: Scaffold(
            body: Builder(
              builder: (context) {
                fit = TextFit.of(context);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      return fit;
    }

    const price = (
      text: '180${nnbsp}000 FCFA',
      style: AppTextStyles.titleMedium,
    );

    testWidgets('a box holds an amount when its NUMBER fits, unit apart', (
      tester,
    ) async {
      final fit = await fitOf(tester);
      // « 180 000 » is 58.9dp; the whole « 180 000 FCFA » would be ~100.
      expect(fit.holds(60, [price]), isTrue);
      expect(fit.holds(56, [price]), isFalse);
    });

    testWidgets('on the edge, the narrower shape wins', (tester) async {
      final fit = await fitOf(tester);
      final exact = fit.widestToken(price.text, price.style);
      expect(fit.holds(exact, [price]), isFalse);
      expect(fit.holds(exact + TextFit.slack, [price]), isTrue);
    });

    testWidgets('columns: the first candidate that holds every text', (
      tester,
    ) async {
      final fit = await fitOf(tester);
      int pick(double width) => fit.columns(
        candidates: const [4, 2, 1],
        cellWidth: (n) => width / n,
        texts: [price, (text: 'Absences', style: AppTextStyles.labelSmall)],
      );
      expect(pick(400), 4); // 100dp cells
      expect(pick(200), 2); // 50dp cells are too narrow, 100dp are not
      expect(pick(100), 1);
      expect(pick(40), 1, reason: 'nothing wider is left to give');
    });
  });

  // docs/design/admin-salons-list-owner.md §2.4 rule 2, §8 « Console » item
  // 11 — the measure for an address drawn through `Formatters.breakableEmail`.
  group('lineCount / holdsEmail — an address, at its seams', () {
    const style = AppTextStyles.bodyMedium;
    const address = 'aminata.kouassi@example.com';
    final marked = Formatters.breakableEmail(address);

    Widget host(Widget body, {double scale = 1}) => MaterialApp(
      theme: AppTheme.themeData(fontFamily: kRealFont),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: Scaffold(body: body),
    );

    Future<TextFit> fitOf(WidgetTester tester, {double scale = 1}) async {
      late TextFit fit;
      await tester.pumpWidget(
        host(
          Builder(
            builder: (context) {
              fit = TextFit.of(context);
              return const SizedBox.shrink();
            },
          ),
          scale: scale,
        ),
      );
      return fit;
    }

    /// The lines `Text` really draws [text] on, in a box [width] wide.
    Future<List<String>> drawnLines(
      WidgetTester tester,
      String text,
      double width, {
      double scale = 1,
    }) async {
      await tester.pumpWidget(
        host(
          Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: Text(text, style: style),
            ),
          ),
          scale: scale,
        ),
      );
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: find.text(text), matching: find.byType(RichText)),
      );
      final lines = <int, StringBuffer>{};
      for (var i = 0; i < text.length; i++) {
        if (text[i] == '\u200B') continue;
        final top = paragraph
            .getBoxesForSelection(
              TextSelection(baseOffset: i, extentOffset: i + 1),
            )
            .first
            .top
            .round();
        (lines[top] ??= StringBuffer()).write(text[i]);
      }
      final tops = lines.keys.toList()..sort();
      return [for (final top in tops) '${lines[top]}'];
    }

    testWidgets('the pieces of the fixture, measured', (tester) async {
      final fit = await fitOf(tester);
      expect(TextFit.tokens(marked), ['aminata', '.kouassi', '@example.com']);
      // The domain is the widest piece, and two pieces together are wider
      // than it: what the cases below are built on.
      final domain = fit.lineWidth('@example.com', style);
      expect(fit.widestToken(marked, style), domain);
      expect(fit.lineWidth('aminata.kouassi', style), greaterThan(domain + 1));
    });

    testWidgets('a box as wide as the address holds it, on one line', (
      tester,
    ) async {
      final fit = await fitOf(tester);
      // The MARKED address is what is drawn, so it is what is measured. A
      // mark draws nothing, but it parts two letters the font would have
      // kerned: marked, this address is 0.5dp wider than raw (read on the
      // engine, 2026-12-21) — enough to tip a line that just fits.
      final whole = fit.lineWidth(marked, style);
      expect(whole, closeTo(fit.lineWidth(address, style), 2));
      expect(fit.lineCount(marked, style, whole + 1), 1);
      expect(fit.holdsEmail(whole + 1, address, style, maxLines: 1), isTrue);
      expect(await drawnLines(tester, marked, whole + 1), [address]);
    });

    testWidgets('a narrower box breaks it at a seam — and the measure counts '
        'the lines Text draws', (tester) async {
      final fit = await fitOf(tester);
      final whole = fit.lineWidth(marked, style);
      final name = fit.lineWidth('aminata\u200B.kouassi', style);

      // Room for the name part, not for the whole: two lines, cut at « @ ».
      final two = (name + whole) / 2;
      expect(fit.lineCount(marked, style, two), 2);
      expect(fit.holdsEmail(two, address, style, maxLines: 2), isTrue);
      expect(fit.holdsEmail(two, address, style, maxLines: 1), isFalse);
      expect(await drawnLines(tester, marked, two), [
        'aminata.kouassi',
        '@example.com',
      ]);
    });

    testWidgets('every piece fits, and it still takes too many lines', (
      tester,
    ) async {
      final fit = await fitOf(tester);
      // Just wide enough for the widest piece: each piece on a line of its
      // own. No piece is cut — and a table cell of two lines does not hold
      // it.
      final width = fit.widestToken(marked, style) + TextFit.slack + 0.1;
      expect(fit.holds(width, [(text: marked, style: style)]), isTrue);
      expect(fit.holdsEmail(width, address, style, maxLines: 3), isTrue);
      expect(fit.holdsEmail(width, address, style, maxLines: 2), isFalse);
      expect(await drawnLines(tester, marked, width), [
        'aminata',
        '.kouassi',
        '@example.com',
      ]);
    });

    testWidgets('a piece wider than the box: no number of lines makes it '
        'hold', (tester) async {
      final fit = await fitOf(tester);
      final widest = fit.widestToken(marked, style);
      expect(fit.holdsEmail(widest - 1, address, style, maxLines: 99), isFalse);
      // On the edge the narrower shape wins, as in `holds`.
      expect(fit.holdsEmail(widest, address, style, maxLines: 99), isFalse);
      expect(
        fit.holdsEmail(widest + TextFit.slack, address, style, maxLines: 99),
        isTrue,
      );
      // What the engine does there is the break the marks exist to prevent:
      // the domain cut where the line runs out.
      final drawn = await drawnLines(tester, marked, widest - 4);
      expect(drawn.length, greaterThan(3));
      expect(drawn, isNot(contains('@example.com')));
    });

    testWidgets('an address with no seam but its « @ » is two pieces', (
      tester,
    ) async {
      final fit = await fitOf(tester);
      const relay = 'relaistest01@privaterelay.appleid.com';
      final domain = fit.lineWidth('@privaterelay.appleid.com', style);
      final whole = fit.lineWidth(Formatters.breakableEmail(relay), style);
      expect(fit.widestToken(Formatters.breakableEmail(relay), style), domain);
      expect(fit.holdsEmail(domain + 1, relay, style, maxLines: 2), isTrue);
      expect(fit.holdsEmail(domain - 1, relay, style, maxLines: 2), isFalse);
      expect(fit.holdsEmail(whole + 1, relay, style, maxLines: 1), isTrue);
    });

    testWidgets('it follows the text size: held at 1×, not at 2×', (
      tester,
    ) async {
      final normal = await fitOf(tester);
      final width = normal.lineWidth(marked, style) + 1;
      expect(normal.holdsEmail(width, address, style, maxLines: 1), isTrue);

      final large = await fitOf(tester, scale: 2);
      expect(large.holdsEmail(width, address, style, maxLines: 1), isFalse);
      final lines = large.lineCount(marked, style, width);
      expect(lines, greaterThan(1));
      expect(
        (await drawnLines(tester, marked, width, scale: 2)).length,
        lines,
        reason: 'the measure counts the lines Text draws at 2× too',
      );
    });

    testWidgets('lineCount on plain text: the lines Text draws', (
      tester,
    ) async {
      final fit = await fitOf(tester);
      const text = 'Institut de beauté du Plateau';
      for (final width in [400.0, 120.0, 80.0]) {
        expect(
          fit.lineCount(text, style, width),
          (await drawnLines(tester, text, width)).length,
          reason: 'at $width dp',
        );
      }
      expect(fit.lineCount(text, style, 400), 1);
      expect(fit.lineCount(text, style, 80), greaterThan(1));
    });
  });
}
