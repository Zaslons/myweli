import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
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
///
/// Then what a line says of a payment, and of a client
/// (docs/design/admin-clients-page-erase.md §2.13, §8.5 item 10): why one was
/// erased, and the way to the page of one who was not.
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

  Future<ConsoleProviders> open(
    WidgetTester t,
    FakeAdminServer server,
    List<Map<String, dynamic>> items, {
    Size size = const Size(1400, 900),
    double scale = 1,
  }) {
    server.audit = jsonResponse(auditPage(items: items));
    return pumpConsole(t, server, location: path, size: size, scale: scale);
  }

  /// The texts of the table's one line: when, what, whom, why, by whom.
  List<String?> line(WidgetTester t) => [
    for (final w in t.widgetList<Text>(
      find.descendant(
        of: find.byType(AdminDataTable),
        matching: find.byType(Text),
      ),
    ))
      w.data,
  ].skip(5).toList();

  group('a client’s erase says why (admin-clients-page-erase.md §2.13)', () {
    const erased = 'Compte client effacé';
    for (final (what, reason, metadata, label, motif) in [
      (
        'at their request',
        'support_request',
        {'caseRef': 'MWC-4T7K2Q'},
        '$erased · Demande vérifiée, dossier MWC-4T7K2Q',
        '—',
      ),
      (
        'a test account',
        'test_account',
        <String, dynamic>{},
        '$erased · Compte de test',
        '—',
      ),
      (
        'a request whose case is not said',
        'support_request',
        <String, dynamic>{},
        erased,
        '—',
      ),
      (
        'an older line, its reason typed',
        'Demande par e-mail',
        <String, dynamic>{},
        erased,
        'Demande par e-mail',
      ),
      (
        'an older line without a reason',
        null,
        <String, dynamic>{},
        erased,
        '—',
      ),
    ]) {
      testWidgets('$what: « $label », « $motif »', (t) async {
        await open(t, FakeAdminServer(), [
          auditEntry(
            action: 'user.erase',
            targetType: 'user',
            targetId: 'user_1',
            reason: reason,
            metadata: metadata,
          ),
        ]);
        expect(line(t).sublist(1, 4), [label, 'user · user_1', motif]);
      });
    }

    testWidgets('only an erase: a ban’s reason stays as it was typed', (
      t,
    ) async {
      await open(t, FakeAdminServer(), [
        auditEntry(
          action: 'user.ban',
          targetType: 'user',
          targetId: 'user_1',
          reason: 'test_account',
          metadata: {'caseRef': 'MWC-4T7K2Q'},
        ),
      ]);
      expect(line(t).sublist(1, 4), [
        'Client banni',
        'user · user_1',
        'test_account',
      ]);
    });
  });

  group('the way from a line to its client', () {
    const shown = 'Ouvrir la fiche du client';
    const page = '/admin/users/user_1';

    // Without a zone: a date is drawn in the admin's own, this machine's.
    Map<String, dynamic> ban({
      String id = 'audit_1',
      String at = '2026-11-12T09:05:00.000',
      String user = 'user_1',
    }) => auditEntry(
      id: id,
      action: 'user.ban',
      targetType: 'user',
      targetId: user,
      createdAt: at,
    );

    Finder link() => find.byTooltip(shown);

    for (final (what, entry, has) in [
      ('a ban', ban(), true),
      (
        'a reactivation',
        auditEntry(
          action: 'user.unban',
          targetType: 'user',
          targetId: 'user_1',
        ),
        true,
      ),
      (
        'an erase, whose client has no page',
        auditEntry(
          action: 'user.erase',
          targetType: 'user',
          targetId: 'user_1',
          reason: 'test_account',
        ),
        false,
      ),
      ('a salon', auditEntry(), false),
      (
        'a booking',
        auditEntry(
          action: 'dispute.open',
          targetType: 'appointment',
          targetId: 'a1',
        ),
        false,
      ),
      (
        'a Pro account',
        auditEntry(
          action: 'provider_account.erase',
          targetType: 'provider_account',
          targetId: 'pro_1',
        ),
        false,
      ),
      ('a client nobody can point at', ban(user: ''), false),
    ]) {
      testWidgets('$what: ${has ? 'a link' : 'none'}', (t) async {
        await open(t, FakeAdminServer(), [entry]);
        expect(find.byType(AdminDataTable), findsOneWidget);
        expect(link(), has ? findsOneWidget : findsNothing);
      });
    }

    testWidgets('each is heard with the day and the hour of its line, once; '
        'one whose date cannot be read, by what it does', (t) async {
      final handle = t.ensureSemantics();
      await open(t, FakeAdminServer(), [
        ban(),
        ban(id: 'audit_2', at: '2026-11-13T18:40:00.000'),
        ban(id: 'audit_3', at: 'hier'),
      ]);
      final heard = [
        for (var i = 0; i < 3; i++)
          t
              .getSemantics(
                find.descendant(
                  of: link().at(i),
                  matching: find.byType(IconButton),
                ),
              )
              .getSemanticsData(),
      ];
      expect(
        [for (final node in heard) node.label],
        [
          '$shown, ligne du 12/11/2026 à 09:05',
          '$shown, ligne du 13/11/2026 à 18:40',
          shown,
        ],
      );
      expect(
        find.semantics.byPredicate(
          (node) => node.getSemanticsData().tooltip == shown,
          describeMatch: (_) => 'a link with a tooltip',
        ),
        findsNothing,
        reason: 'the tooltip’s words are in the name already',
      );
      expect(heard.every((node) => node.flagsCollection.isButton), isTrue);
      handle.dispose();
    });

    testWidgets('it opens the page over the log; « Retour » reads the log '
        'again, and the focus is on the link, where its line has moved to', (
      t,
    ) async {
      final server = FakeAdminServer();
      await open(t, server, [ban()]);
      await t.tap(link());
      await t.pumpAndSettle();
      expect(openPages(t), [path, page]);
      expect(find.text('Awa Koné'), findsOneWidget);

      server.audit = jsonResponse(
        auditPage(
          items: [
            auditEntry(
              id: 'audit_2',
              action: 'user.unban',
              targetType: 'user',
              targetId: 'user_1',
              createdAt: '2026-11-13T18:40:00.000',
            ),
            ban(),
          ],
        ),
      );
      server.requests.clear();
      await t.tap(find.byTooltip('Retour'));
      await t.pumpAndSettle();
      expect(openPages(t), [path]);
      expect(server.to(path), hasLength(1));
      expect(find.text('Client réactivé'), findsOneWidget);
      final focus = FocusManager.instance.primaryFocus!;
      expect(focus.debugLabel, shown);
      expect(
        t.getRect(link().last).contains(focus.rect.center),
        isTrue,
        reason: 'the line it was opened from is the second now',
      );
    });

    testWidgets('right over that client’s page, it goes back to it', (t) async {
      final server = FakeAdminServer()
        ..audit = jsonResponse(auditPage(items: [ban()]));
      await pumpConsole(t, server, location: page);
      unawaited(
        GoRouter.of(t.element(find.byType(Navigator).first)).push(path),
      );
      await t.pumpAndSettle();
      await t.tap(link());
      await t.pumpAndSettle();
      expect(openPages(t), [page]);
    });

    testWidgets('a client erased since: « Client introuvable »', (t) async {
      await open(t, FakeAdminServer(), [ban(user: 'user_9')]);
      await t.tap(link());
      await t.pumpAndSettle();
      expect(find.text('Client introuvable'), findsOneWidget);
    });

    for (final (width, scale) in [
      (840.0, 1.0),
      (840.0, 2.0),
      (1280.0, 1.0),
      (1280.0, 2.0),
    ]) {
      testWidgets('the raw target is whole beside the link, in $width dp at '
          '$scale', (t) async {
        const id = 'user_5f0c1e2a-7b7d-4a51-9c53-0d5d7f1a2b3c';
        final handler = FlutterError.onError;
        // The top bar overflows at 840 dp and 200 % (SYSTEM.md §21, row 103).
        FlutterError.onError = (_) {};
        await open(
          t,
          FakeAdminServer(),
          [ban(user: id)],
          size: Size(width, 1200),
          scale: scale,
        );
        FlutterError.onError = handler;
        expect(link(), findsOneWidget);
        final target = find.text('user · $id');
        final drawn = t.renderObject<RenderParagraph>(
          find.descendant(of: target, matching: find.byType(RichText)),
        );
        expect(drawn.didExceedMaxLines, isFalse);
        expect(drawn.overflow, isNot(TextOverflow.ellipsis));
      });
    }

    for (final (width, scale) in [(840.0, 1.0), (1280.0, 2.0)]) {
      testWidgets('a 48 dp target, and no word of the line’s action cut, in '
          '$width dp at $scale', (t) async {
        final handle = t.ensureSemantics();
        const label = 'Compte client effacé · Demande vérifiée, dossier';
        await open(
          t,
          FakeAdminServer(),
          [
            ban(),
            auditEntry(
              id: 'audit_2',
              action: 'user.erase',
              targetType: 'user',
              targetId: 'user_2',
              reason: 'support_request',
              metadata: {'caseRef': 'MWC-4T7K2Q'},
            ),
          ],
          size: Size(width, 1200),
          scale: scale,
        );
        expect(t.takeException(), isNull);
        final size = t.getSize(
          find.descendant(of: link(), matching: find.byType(IconButton)),
        );
        expect(size.width, greaterThanOrEqualTo(48));
        expect(size.height, greaterThanOrEqualTo(48));
        final drawn = find.textContaining(label);
        expect(
          t
              .renderObject<RenderParagraph>(
                find.descendant(of: drawn, matching: find.byType(RichText)),
              )
              .didExceedMaxLines,
          isFalse,
        );
        await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
        handle.dispose();
      });
    }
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
