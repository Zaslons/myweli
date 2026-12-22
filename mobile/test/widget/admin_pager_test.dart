import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myweli/core/theme/app_theme.dart';
import 'package:myweli/core/theme/colors.dart';
import 'package:myweli/core/theme/text_styles.dart';
import 'package:myweli/core/utils/formatters.dart';
import 'package:myweli/screens/admin/widgets/admin_pager.dart';

import '../support/fonts.dart';
import '../support/pump_app.dart';
import '../support/surface.dart';

/// `AdminPager` — the console's one pager (B20.1 —
/// docs/design/admin-salons-list-owner.md §2.2, §2.11).
///
/// It only draws: no store is read here, and none is in the tree. What each
/// screen does with it is that screen's test (the queue's
/// `admin_salon_validations_screen_test.dart`, « Journal »'s
/// `admin_audit_screen_test.dart`).
void main() {
  setUpAll(loadRealFonts);

  Future<_Presses> pumpPager(
    WidgetTester t, {
    int total = 120,
    int page = 2,
    bool hasPrev = true,
    bool hasNext = true,
    double width = 600,
    double scale = 1,
  }) async {
    final presses = _Presses();
    pinSurface(t, size: const Size(800, 600), scale: scale);
    await t.pumpWidget(
      wrapApp(
        theme: AppTheme.consoleTheme(fontFamily: kRealFont),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: AdminPager(
                total: total,
                one: 'demande',
                other: 'demandes',
                page: page,
                hasPrev: hasPrev,
                hasNext: hasNext,
                onPrev: () => presses.prev++,
                onNext: () => presses.next++,
              ),
            ),
          ),
        ),
      ),
    );
    return presses;
  }

  IconButton button(WidgetTester t, IconData icon) =>
      t.widget<IconButton>(find.widgetWithIcon(IconButton, icon));

  group('what it draws', () {
    testWidgets('the queue’s line, box for box: the count flexed, then '
        '« Précédent », the page, « Suivant »', (t) async {
      await pumpPager(t);

      // One padding, one row, four children — what « Salons à valider » drew
      // before the pager was shared, and what its golden holds.
      final padding = t.widget<Padding>(
        find
            .descendant(
              of: find.byType(AdminPager),
              matching: find.byType(Padding),
            )
            .first,
      );
      expect(padding.padding, const EdgeInsets.only(top: AppTheme.spacingM));
      final row = t.widget<Row>(
        find
            .descendant(of: find.byType(AdminPager), matching: find.byType(Row))
            .first,
      );
      expect(padding.child, same(row));
      expect(row.children, hasLength(4));

      final count = row.children[0];
      expect(count, isA<Expanded>(), reason: 'the count takes what is left');
      final countText = (count as Expanded).child as Text;
      expect(countText.data, '120\u00a0demandes');
      expect(
        countText.style,
        AppTextStyles.bodySmall.copyWith(color: AppColors.textTertiary),
      );
      expect(countText.maxLines, isNull, reason: 'it wraps, never cut');

      final prev = row.children[1] as IconButton;
      expect(prev.tooltip, 'Précédent');
      expect((prev.icon as Icon).icon, Icons.chevron_left);
      expect((prev.icon as Icon).size, AppTheme.iconS);

      final page = row.children[2] as Text;
      expect(page.data, 'Page 2');
      expect(page.style, AppTextStyles.bodyMedium);

      final next = row.children[3] as IconButton;
      expect(next.tooltip, 'Suivant');
      expect((next.icon as Icon).icon, Icons.chevron_right);
      expect((next.icon as Icon).size, AppTheme.iconS);
    });

    for (final (total, words) in [
      // French puts 0 in the singular (SYSTEM.md §17.1).
      (0, '0\u00a0demande'),
      (1, '1\u00a0demande'),
      (2, '2\u00a0demandes'),
      (50, '50\u00a0demandes'),
    ]) {
      testWidgets('the count of $total, through Formatters.count', (t) async {
        await pumpPager(t, total: total);
        expect(find.text(words), findsOneWidget);
        expect(words, Formatters.count(total, 'demande', 'demandes'));
      });
    }

    testWidgets('the page it is given', (t) async {
      await pumpPager(t, page: 7);
      expect(find.text('Page 7'), findsOneWidget);
    });
  });

  group('the two buttons', () {
    testWidgets('each calls its own callback, once a press', (t) async {
      final presses = await pumpPager(t);
      await t.tap(find.byTooltip('Suivant'));
      expect((presses.prev, presses.next), (0, 1));
      await t.tap(find.byTooltip('Précédent'));
      await t.tap(find.byTooltip('Précédent'));
      expect((presses.prev, presses.next), (2, 1));
    });

    testWidgets('no page before: « Précédent » is disabled, and calls '
        'nothing', (t) async {
      final presses = await pumpPager(t, page: 1, hasPrev: false);
      expect(button(t, Icons.chevron_left).onPressed, isNull);
      expect(button(t, Icons.chevron_right).onPressed, isNotNull);
      await t.tap(find.byTooltip('Précédent'), warnIfMissed: false);
      expect((presses.prev, presses.next), (0, 0));
    });

    testWidgets('no page after: « Suivant » is disabled, and calls nothing', (
      t,
    ) async {
      final presses = await pumpPager(t, hasNext: false);
      expect(button(t, Icons.chevron_right).onPressed, isNull);
      expect(button(t, Icons.chevron_left).onPressed, isNotNull);
      await t.tap(find.byTooltip('Suivant'), warnIfMissed: false);
      expect((presses.prev, presses.next), (0, 0));
    });

    // A screen that loads a page passes false for both (§2.2).
    testWidgets('both off: the line stays, and neither can be pressed', (
      t,
    ) async {
      await pumpPager(t, hasPrev: false, hasNext: false);
      expect(button(t, Icons.chevron_left).onPressed, isNull);
      expect(button(t, Icons.chevron_right).onPressed, isNull);
      expect(find.text('120\u00a0demandes'), findsOneWidget);
      expect(find.text('Page 2'), findsOneWidget);
    });

    testWidgets('48 dp targets, each named (§13.2, §13.4)', (t) async {
      final handle = t.ensureSemantics();
      await pumpPager(t);
      for (final icon in [Icons.chevron_left, Icons.chevron_right]) {
        final size = t.getSize(find.widgetWithIcon(IconButton, icon));
        expect(size.width, greaterThanOrEqualTo(48), reason: '$icon');
        expect(size.height, greaterThanOrEqualTo(48), reason: '$icon');
      }
      await expectLater(t, meetsGuideline(androidTapTargetGuideline));
      await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
    });
  });

  // The queue's layout, which « Journal » took (§2.11): the count is flexed,
  // so it gives way to the buttons. « Journal »'s own copy drew it at its
  // full width before a `Spacer`, and a count wider than what the buttons
  // left pushed « Suivant » off the row.
  testWidgets('a count wider than what the buttons leave gives way: nothing '
      'runs off the line, at 200 % text', (t) async {
    await pumpPager(t, total: 123456, width: 320, scale: 2);
    expect(t.takeException(), isNull, reason: 'no overflow');

    final line = t.getRect(find.byType(AdminPager));
    final count = t.getRect(find.textContaining('demandes'));
    final prev = t.getRect(find.widgetWithIcon(IconButton, Icons.chevron_left));
    final next = t.getRect(
      find.widgetWithIcon(IconButton, Icons.chevron_right),
    );
    expect(count.right, lessThanOrEqualTo(prev.left));
    expect(next.right, lessThanOrEqualTo(line.right));
    expect(next.width, greaterThanOrEqualTo(48));
    // The fixture does what it says: on one line the count would not fit.
    final oneLine = TextPainter(
      text: TextSpan(
        text: Formatters.count(123456, 'demande', 'demandes'),
        style: AppTextStyles.bodySmall.copyWith(fontFamily: kRealFont),
      ),
      textDirection: TextDirection.ltr,
      textScaler: const TextScaler.linear(2),
    )..layout();
    expect(oneLine.width, greaterThan(count.width));
    oneLine.dispose();
  });
}

/// How many times each button called back.
class _Presses {
  int prev = 0;
  int next = 0;
}
