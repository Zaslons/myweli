import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myweli/core/theme/app_theme.dart';
import 'package:myweli/core/theme/colors.dart';
import 'package:myweli/core/theme/text_styles.dart';
import 'package:myweli/screens/admin/widgets/admin_data_table.dart';
import 'package:myweli/widgets/common/app_skeleton.dart';

import '../support/admin_console.dart';
import '../support/admin_salons_fixtures.dart';
import '../support/fonts.dart';

/// « Journal » — the line under its table: the count, the page, « Précédent »
/// and « Suivant », and when the line shows (B20.1 —
/// docs/design/admin-salons-list-owner.md §2.11, §8 « Console » item 12).
///
/// **Written before the line moved onto the console's shared pager**
/// (`AdminPager`), on the screen's own copy, and green there first: no test
/// and no golden drew this screen. Everything here is true of both, so the
/// move may not change it. What the move does change — how a long count
/// wraps beside the buttons — is not asked here.
void main() {
  setUpAll(loadRealFonts);

  const path = '/admin/audit';

  /// Page 2 of 120 entries: one row, told apart by its reason.
  void scriptPageTwo(FakeAdminServer server) {
    server.audit = jsonResponse(auditPage(total: 120));
    server.auditFor[2] = jsonResponse(
      auditPage(
        total: 120,
        page: 2,
        items: [auditEntry(id: 'audit_51', reason: 'Page deux')],
      ),
    );
  }

  IconButton previous(WidgetTester t) =>
      t.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.chevron_left));
  IconButton next(WidgetTester t) => t.widget<IconButton>(
    find.widgetWithIcon(IconButton, Icons.chevron_right),
  );

  void expectNoPager(WidgetTester t, String why) {
    expect(find.textContaining('Page '), findsNothing, reason: why);
    expect(find.byTooltip('Précédent'), findsNothing, reason: why);
    expect(find.byTooltip('Suivant'), findsNothing, reason: why);
    // A figure and its noun: « Aucune entrée » is the empty state's title.
    expect(
      find.textContaining(RegExp('[0-9]\\u00a0entrée')),
      findsNothing,
      reason: why,
    );
  }

  group('the line', () {
    testWidgets('the count, in the plural, glued to its noun; the page', (
      t,
    ) async {
      final server = FakeAdminServer()
        ..audit = jsonResponse(auditPage(total: 120));
      await pumpConsole(t, server, location: path);

      // U+00A0 between the number and the noun: `Formatters.count`.
      final count = t.widget<Text>(find.text('120\u00a0entrées'));
      expect(
        count.style,
        AppTextStyles.bodySmall.copyWith(color: AppColors.textTertiary),
      );
      final page = t.widget<Text>(find.text('Page 1'));
      expect(page.style, AppTextStyles.bodyMedium);
    });

    testWidgets('one entry is « 1 entrée »', (t) async {
      await pumpConsole(t, FakeAdminServer(), location: path);
      expect(find.text('1\u00a0entrée'), findsOneWidget);
      expect(find.textContaining('entrées'), findsNothing);
    });

    testWidgets('both buttons, each named, each a 48 dp target', (t) async {
      final server = FakeAdminServer()
        ..audit = jsonResponse(auditPage(total: 120));
      await pumpConsole(t, server, location: path);

      expect(previous(t).tooltip, 'Précédent');
      expect(next(t).tooltip, 'Suivant');
      for (final icon in [Icons.chevron_left, Icons.chevron_right]) {
        expect(t.widget<Icon>(find.byIcon(icon)).size, AppTheme.iconS);
        final target = t.getSize(find.widgetWithIcon(IconButton, icon));
        expect(target.width, greaterThanOrEqualTo(48), reason: '$icon');
        expect(target.height, greaterThanOrEqualTo(48), reason: '$icon');
      }
    });

    testWidgets('under the table: the count at its left edge, then '
        '« Précédent », the page, « Suivant » at its right edge', (t) async {
      final server = FakeAdminServer()
        ..audit = jsonResponse(auditPage(total: 120));
      await pumpConsole(t, server, location: path);

      final table = t.getRect(find.byType(AdminDataTable));
      final count = t.getRect(find.text('120\u00a0entrées'));
      final prev = t.getRect(
        find.widgetWithIcon(IconButton, Icons.chevron_left),
      );
      final page = t.getRect(find.text('Page 1'));
      final nxt = t.getRect(
        find.widgetWithIcon(IconButton, Icons.chevron_right),
      );

      expect(count.left, table.left);
      expect(nxt.right, table.right);
      expect(count.right, lessThanOrEqualTo(prev.left));
      expect(prev.right, page.left);
      expect(page.right, nxt.left);
      // `spacingM` between the table and the line; the buttons are its
      // tallest children, and everything is centred on them.
      expect(prev.top, table.bottom + AppTheme.spacingM);
      expect(count.center.dy, moreOrLessEquals(prev.center.dy, epsilon: 0.5));
      expect(page.center.dy, moreOrLessEquals(prev.center.dy, epsilon: 0.5));
    });
  });

  group('the two buttons', () {
    testWidgets('one page only: neither can be pressed', (t) async {
      final server = FakeAdminServer()
        ..audit = jsonResponse(auditPage(total: 50));
      await pumpConsole(t, server, location: path);
      expect(previous(t).onPressed, isNull);
      expect(next(t).onPressed, isNull, reason: '50 entries are one page');
    });

    testWidgets('51 entries: « Suivant » can be pressed, « Précédent » not', (
      t,
    ) async {
      final server = FakeAdminServer()
        ..audit = jsonResponse(auditPage(total: 51));
      await pumpConsole(t, server, location: path);
      expect(previous(t).onPressed, isNull, reason: 'page 1');
      expect(next(t).onPressed, isNotNull);
    });

    testWidgets('« Suivant » reads page 2, « Précédent » page 1 again', (
      t,
    ) async {
      final server = FakeAdminServer();
      scriptPageTwo(server);
      final p = await pumpConsole(t, server, location: path);
      expect(server.to(path).last.url.queryParameters['page'], '1');

      await t.tap(find.byTooltip('Suivant'));
      await t.pumpAndSettle();
      expect(server.to(path).last.url.queryParameters['page'], '2');
      expect(p.audit.page, 2);
      expect(find.text('Page 2'), findsOneWidget);
      expect(find.text('Page 1'), findsNothing);
      expect(find.text('Page deux'), findsOneWidget, reason: 'page 2’s row');
      expect(find.text('120\u00a0entrées'), findsOneWidget);
      expect(previous(t).onPressed, isNotNull);
      expect(next(t).onPressed, isNotNull, reason: '120 entries: a page 3');

      await t.tap(find.byTooltip('Précédent'));
      await t.pumpAndSettle();
      expect(server.to(path).last.url.queryParameters['page'], '1');
      expect(p.audit.page, 1);
      expect(find.text('Page 1'), findsOneWidget);
      expect(find.text('Page deux'), findsNothing);
      expect(server.to(path), hasLength(3), reason: 'one read per press');
    });

    testWidgets('the last page: « Suivant » cannot be pressed', (t) async {
      final server = FakeAdminServer()
        ..audit = jsonResponse(auditPage(total: 51))
        ..auditFor[2] = jsonResponse(
          auditPage(
            total: 51,
            page: 2,
            items: [auditEntry(id: 'audit_51', reason: 'Page deux')],
          ),
        );
      await pumpConsole(t, server, location: path);
      await t.tap(find.byTooltip('Suivant'));
      await t.pumpAndSettle();
      expect(find.text('Page 2'), findsOneWidget);
      expect(next(t).onPressed, isNull);
      expect(previous(t).onPressed, isNotNull);
    });
  });

  // « Journal » as today (§2.11): hidden while loading and with no rows.
  group('when the line shows', () {
    testWidgets('not before the first answer', (t) async {
      final server = FakeAdminServer();
      final gate = Completer<void>();
      server.hold(path, gate.future);
      await pumpConsole(t, server, location: path, settle: false);
      await t.pump();
      await t.pump();
      expect(find.byType(AppSkeleton), findsOneWidget);
      expectNoPager(t, 'the first read is out');

      gate.complete();
      await t.pumpAndSettle();
      expect(find.text('Page 1'), findsOneWidget);
      expect(find.text('1\u00a0entrée'), findsOneWidget);
    });

    testWidgets('not while a page loads; back when it lands', (t) async {
      final server = FakeAdminServer();
      scriptPageTwo(server);
      await pumpConsole(t, server, location: path);
      expect(find.text('Page 1'), findsOneWidget);

      final gate = Completer<void>();
      server.hold(path, gate.future);
      await t.tap(find.byTooltip('Suivant'));
      await t.pump();
      expect(server.to(path).last.url.queryParameters['page'], '2');
      expectNoPager(t, 'page 2 is out');

      gate.complete();
      await t.pumpAndSettle();
      expect(find.text('Page 2'), findsOneWidget);
      expect(find.byTooltip('Précédent'), findsOneWidget);
      expect(find.byTooltip('Suivant'), findsOneWidget);
    });

    testWidgets('not with no rows: the empty state stands alone', (t) async {
      final server = FakeAdminServer()
        ..audit = jsonResponse(auditPage(items: [], total: 0));
      await pumpConsole(t, server, location: path);
      expect(find.text('Aucune entrée'), findsOneWidget);
      expectNoPager(t, 'no rows');
    });

    testWidgets('not on a failed read', (t) async {
      final server = FakeAdminServer()
        ..audit = jsonResponse({'error': 'internal_error'}, 500);
      await pumpConsole(t, server, location: path);
      expect(find.text('Chargement impossible'), findsOneWidget);
      expectNoPager(t, 'the read failed');
    });

    // Today's behaviour, held so the move cannot change it: not a rule. The
    // store keeps page 1's rows when page 2's read fails
    // (admin_audit_provider.dart), and the line leaves with the error. The
    // round that gives « Journal » the « rows removed » rule (§2.5) rewrites
    // this test.
    testWidgets('not after a page’s read failed, the earlier rows still '
        'shown', (t) async {
      final server = FakeAdminServer()
        ..audit = jsonResponse(auditPage(total: 120))
        ..auditFor[2] = jsonResponse({'error': 'internal_error'}, 500);
      await pumpConsole(t, server, location: path);
      await t.tap(find.byTooltip('Suivant'));
      await t.pumpAndSettle();
      expect(find.text('Signalements répétés'), findsOneWidget);
      expectNoPager(t, 'page 2’s read failed');
    });
  });

  group('a payment’s line (admin-salon-page-offer-payment.md §2.12)', () {
    for (final (metadata, label) in [
      ({'months': 3}, 'Abonnement marqué payé · 3\u00a0mois'),
      ({'months': 1}, 'Abonnement marqué payé · 1\u00a0mois'),
      (<String, dynamic>{}, 'Abonnement marqué payé'),
      ({'months': '3'}, 'Abonnement marqué payé'),
    ]) {
      testWidgets('$metadata reads « $label »', (t) async {
        final server = FakeAdminServer()
          ..audit = jsonResponse(
            auditPage(
              items: [
                auditEntry(action: 'subscription.paid', metadata: metadata),
              ],
            ),
          );
        await pumpConsole(t, server, location: path);
        expect(find.text(label), findsOneWidget);
      });
    }

    testWidgets('another action’s metadata adds nothing to its label', (
      t,
    ) async {
      final server = FakeAdminServer()
        ..audit = jsonResponse(
          auditPage(
            items: [
              auditEntry(metadata: {'months': 3}),
            ],
          ),
        );
      await pumpConsole(t, server, location: path);
      expect(find.text('Salon suspendu'), findsOneWidget);
    });
  });

  for (final action in ['subscription.paid', 'provider.suspend']) {
    testWidgets('$action: a 500-character « Motif » is drawn whole', (t) async {
      final note = List.filled(100, 'note').join(' ').padRight(500, 'x');
      final server = FakeAdminServer()
        ..audit = jsonResponse(
          auditPage(
            items: [auditEntry(action: action, reason: note)],
          ),
        );
      await pumpConsole(t, server, location: path);
      final text = find.text(note);
      expect(text, findsOneWidget);
      final drawn = t.renderObject<RenderParagraph>(
        find.descendant(of: text, matching: find.byType(RichText)),
      );
      expect(drawn.didExceedMaxLines, isFalse);
      expect(drawn.maxLines, isNull);
      // The row grew with it.
      expect(
        t.getRect(find.byType(AdminDataTable)).bottom,
        greaterThanOrEqualTo(t.getRect(text).bottom),
      );
    });
  }
}
