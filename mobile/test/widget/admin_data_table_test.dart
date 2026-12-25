import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myweli/core/constants/failure_messages.dart';
import 'package:myweli/core/theme/app_theme.dart';
import 'package:myweli/core/theme/colors.dart';
import 'package:myweli/core/theme/text_styles.dart';
import 'package:myweli/screens/admin/widgets/admin_data_table.dart';
import 'package:myweli/screens/admin/widgets/admin_search_field.dart';
import 'package:myweli/screens/admin/widgets/admin_stacked_table.dart';
import 'package:myweli/widgets/common/app_async_view.dart';
import 'package:myweli/widgets/common/app_button.dart';
import 'package:myweli/widgets/common/app_skeleton.dart';
import 'package:myweli/widgets/common/empty_state.dart';
import 'package:myweli/widgets/common/inline_feedback.dart';

import '../a11y/_a11y.dart';
import '../support/fonts.dart';
import '../support/pump_app.dart';
import '../support/surface.dart';

/// `AdminDataTable` — what B20.1 adds to the console's table
/// (docs/design/admin-salons-list-owner.md §2.5, §2.11):
///
/// - **`refreshError`**, the line above rows that stay when a re-read
///   failed: « La liste n’a pas été mise à jour. », the failure's sentence,
///   « Réessayer ». **Opt-in**: `error` beside rows still says nothing, for
///   the seven tables whose stores keep another query's rows;
/// - **the empty state's action** (`emptyActionText`, `onEmptyAction`).
///
/// Its four states as pictures are `test/golden/admin_data_table_golden_test.dart`.
void main() {
  setUpAll(loadRealFonts);

  const notRefreshed = 'La liste n’a pas été mise à jour.';
  const line = '$notRefreshed $kNoConnectionMessage';

  final rows = [
    for (final name in ['Beauté Divine', 'Salon Excellence'])
      AdminRow(cells: [Text(name, style: AppTextStyles.bodyMedium)]),
  ];

  Future<void> pumpTable(
    WidgetTester t, {
    List<AdminRow>? withRows,
    bool isLoading = false,
    String? error,
    bool errorIsLive = false,
    String? refreshError,
    VoidCallback? onRetry,
    String? emptyActionText,
    VoidCallback? onEmptyAction,
    double width = 720,
    double scale = 1,
  }) async {
    pinSurface(t, size: const Size(1000, 900), scale: scale);
    await t.pumpWidget(
      wrapApp(
        theme: AppTheme.consoleTheme(fontFamily: kRealFont),
        home: Scaffold(
          body: SingleChildScrollView(
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: width,
                child: AdminDataTable(
                  columns: const [AdminColumn('Salon')],
                  rows: withRows ?? rows,
                  isLoading: isLoading,
                  error: error,
                  errorIsLive: errorIsLive,
                  refreshError: refreshError,
                  onRetry: onRetry,
                  emptyTitle: 'Aucun résultat',
                  emptyDescription: 'Aucun salon ne correspond à « divine ».',
                  emptyActionText: emptyActionText,
                  onEmptyAction: onEmptyAction,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  group('`refreshError`: the line above rows that stay (§2.5)', () {
    testWidgets('the rows stay, and above them: the sentence, the failure’s '
        'own, and « Réessayer »', (t) async {
      var retries = 0;
      await pumpTable(
        t,
        refreshError: kNoConnectionMessage,
        onRetry: () => retries++,
      );

      expect(kListNotRefreshed, notRefreshed);
      expect(find.text(line), findsOneWidget);
      expect(find.text('Beauté Divine'), findsOneWidget);
      expect(find.text('Salon Excellence'), findsOneWidget);
      // Above the rows, under the header.
      final header = t.getRect(find.text('Salon'));
      final said = t.getRect(find.text(line));
      final first = t.getRect(find.text('Beauté Divine'));
      expect(said.top, greaterThan(header.bottom));
      expect(said.bottom, lessThan(first.top));
      expect(
        t.getRect(find.text('Réessayer')).bottom,
        lessThan(first.top),
        reason: 'its way out is above the rows too',
      );
      // Not the page's error: that one replaces the rows.
      expect(find.byType(AppErrorView), findsNothing);

      await t.tap(find.text('Réessayer'));
      expect(retries, 1);
    });

    testWidgets('it is the shared in-page outcome: the error’s colour and '
        'glyph, announced when it appears', (t) async {
      final handle = t.ensureSemantics();
      await pumpTable(t, refreshError: kGenericErrorMessage, onRetry: () {});

      final feedback = t.widget<InlineFeedback>(find.byType(InlineFeedback));
      expect(feedback.message, '$notRefreshed $kGenericErrorMessage');
      expect(
        t.widget<Text>(find.text(feedback.message!)).style?.color,
        AppColors.error,
      );
      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(
        t
            .getSemantics(find.byType(InlineFeedback))
            .getSemanticsData()
            .flagsCollection
            .isLiveRegion,
        isTrue,
      );
      await expectLater(t, meetsGuideline(androidTapTargetGuideline));
      await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
    });

    testWidgets('with no `onRetry`: the sentence, and no button', (t) async {
      await pumpTable(t, refreshError: kNoConnectionMessage);
      expect(find.text(line), findsOneWidget);
      expect(find.text('Réessayer'), findsNothing);
    });

    testWidgets('OPT-IN: `error` beside rows says nothing, as before — the '
        'tables that pass it keep another query’s rows', (t) async {
      await pumpTable(t, error: kNoConnectionMessage, onRetry: () {});
      expect(find.text('Beauté Divine'), findsOneWidget);
      expect(find.textContaining(notRefreshed), findsNothing);
      expect(find.byType(InlineFeedback), findsNothing);
      expect(find.text(kNoConnectionMessage), findsNothing);
      expect(find.text('Réessayer'), findsNothing);
    });

    testWidgets('with no rows there is nothing to be stale: the page’s '
        'error, the skeleton or the empty state, and no line', (t) async {
      await pumpTable(
        t,
        withRows: const [],
        error: kNoConnectionMessage,
        refreshError: kNoConnectionMessage,
        onRetry: () {},
      );
      expect(find.byType(AppErrorView), findsOneWidget);
      expect(find.textContaining(notRefreshed), findsNothing);

      await pumpTable(
        t,
        withRows: const [],
        isLoading: true,
        refreshError: kNoConnectionMessage,
      );
      expect(find.byType(AppSkeleton), findsOneWidget);
      expect(find.textContaining(notRefreshed), findsNothing);

      await pumpTable(
        t,
        withRows: const [],
        refreshError: kNoConnectionMessage,
      );
      expect(find.byType(EmptyState), findsOneWidget);
      expect(find.textContaining(notRefreshed), findsNothing);
    });

    testWidgets('taken down when the screen says so, and the rows do not '
        'move while it is absent', (t) async {
      await pumpTable(t);
      final before = t.getRect(find.text('Beauté Divine'));
      expect(find.byType(InlineFeedback), findsNothing);

      await pumpTable(t, refreshError: kNoConnectionMessage, onRetry: () {});
      expect(
        t.getRect(find.text('Beauté Divine')).top,
        greaterThan(before.top),
      );

      await pumpTable(t);
      expect(find.byType(InlineFeedback), findsNothing);
      expect(t.getRect(find.text('Beauté Divine')), before);
    });

    for (final (width, scale) in [(720.0, 1.0), (360.0, 2.0)]) {
      testWidgets('at $width dp, $scale× text: nothing overflows, nothing '
          'is cut, no word of « Réessayer » broken', (t) async {
        await pumpTable(
          t,
          refreshError: kNoConnectionMessage,
          onRetry: () {},
          width: width,
          scale: scale,
        );
        expect(t.takeException(), isNull);
        expectNoUndeclaredTruncation(t, context: 'the line at $width dp');
        expectNoMidWordBreak(t, 'Réessayer', '$width dp, $scale×');
      });
    }

    testWidgets('`AdminStackedTable` passes it on, in both of its shapes', (
      t,
    ) async {
      var retries = 0;
      Widget table(double width) => wrapApp(
        theme: AppTheme.consoleTheme(fontFamily: kRealFont),
        home: Scaffold(
          body: SingleChildScrollView(
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: width,
                child: AdminStackedTable(
                  stackedLabel: 'Salon',
                  emptyTitle: 'Aucun salon',
                  refreshError: kNoConnectionMessage,
                  onRetry: () => retries++,
                  columns: const [
                    AdminStackedColumn(
                      'Salon',
                      texts: [
                        AdminCellText.words(
                          'Anticonstitutionnellement',
                          AppTextStyles.bodyMedium,
                        ),
                      ],
                    ),
                    AdminStackedColumn('Commune'),
                  ],
                  rows: const [
                    AdminStackedRow(
                      cells: [
                        Text('Anticonstitutionnellement'),
                        Text('Cocody'),
                      ],
                      block: [
                        Text('Anticonstitutionnellement'),
                        AdminStackedFact(label: 'Commune', value: 'Cocody'),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      pinSurface(t, size: const Size(1000, 900));
      await t.pumpWidget(table(720));
      expect(find.byType(AdminStackedFact), findsNothing, reason: 'a table');
      expect(find.text(line), findsOneWidget);

      await t.pumpWidget(table(240));
      expect(find.byType(AdminStackedFact), findsOneWidget, reason: 'blocks');
      expect(find.text(line), findsOneWidget);
      await t.tap(find.text('Réessayer'));
      expect(retries, 1);
    });
  });

  group('the empty state’s action (§2.5)', () {
    testWidgets('« Effacer la recherche » under « Aucun résultat »: a button '
        'that calls its callback', (t) async {
      var clears = 0;
      await pumpTable(
        t,
        withRows: const [],
        emptyActionText: kClearSearch,
        onEmptyAction: () => clears++,
      );
      expect(find.text('Aucun résultat'), findsOneWidget);
      expect(
        find.text('Aucun salon ne correspond à « divine ».'),
        findsOneWidget,
      );
      final button = find.widgetWithText(AppButton, 'Effacer la recherche');
      expect(button, findsOneWidget);
      expect(
        t.getRect(button).top,
        greaterThan(
          t
              .getRect(find.text('Aucun salon ne correspond à « divine ».'))
              .bottom,
        ),
      );

      await t.tap(button);
      expect(clears, 1);
    });

    testWidgets('none by default: the empty state of every other table is '
        'as it was', (t) async {
      await pumpTable(t, withRows: const []);
      expect(find.byType(EmptyState), findsOneWidget);
      expect(find.byType(AppButton), findsNothing);
    });

    testWidgets('only the EMPTY state has it: not the rows, the skeleton or '
        'the error', (t) async {
      for (final (isLoading, error, withRows) in [
        (false, null, rows),
        (true, null, const <AdminRow>[]),
        (false, kNoConnectionMessage, const <AdminRow>[]),
      ]) {
        await pumpTable(
          t,
          withRows: withRows,
          isLoading: isLoading,
          error: error,
          emptyActionText: kClearSearch,
          onEmptyAction: () {},
        );
        expect(find.text('Effacer la recherche'), findsNothing);
      }
    });

    testWidgets('a 48 dp target, named; whole at 200 % text in a narrow '
        'table', (t) async {
      final handle = t.ensureSemantics();
      await pumpTable(
        t,
        withRows: const [],
        emptyActionText: kClearSearch,
        onEmptyAction: () {},
        width: 360,
        scale: 2,
      );
      expect(t.takeException(), isNull);
      expect(
        t.getSize(find.byType(AppButton)).height,
        greaterThanOrEqualTo(48),
      );
      await expectLater(t, meetsGuideline(androidTapTargetGuideline));
      await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
      expect(
        t.getSemantics(find.byType(AppButton)),
        isSemantics(label: 'Effacer la recherche', isButton: true),
      );
      expectNoUndeclaredTruncation(t, context: 'the empty state at 360 dp');
      handle.dispose();
    });

    testWidgets('`AdminStackedTable` passes it on', (t) async {
      var clears = 0;
      pinSurface(t, size: const Size(1000, 900));
      await t.pumpWidget(
        wrapApp(
          theme: AppTheme.consoleTheme(fontFamily: kRealFont),
          home: Scaffold(
            body: SingleChildScrollView(
              child: AdminStackedTable(
                stackedLabel: 'Salon',
                emptyTitle: 'Aucun résultat',
                emptyActionText: kClearSearch,
                onEmptyAction: () => clears++,
                columns: const [AdminStackedColumn('Salon')],
                rows: const [],
              ),
            ),
          ),
        ),
      );
      await t.tap(find.widgetWithText(AppButton, 'Effacer la recherche'));
      expect(clears, 1);
    });
  });

  // B22.6 (docs/design/admin-clients-shared-number-in-list.md §3.4, §15):
  // one failure can take the place of rows, and is then said aloud.
  group('`errorIsLive`: a failure announced as it appears', () {
    bool live(WidgetTester t) => t
        .getSemantics(find.text(kNoConnectionMessage))
        .getSemanticsData()
        .flagsCollection
        .isLiveRegion;

    testWidgets('OPT-IN: the page’s error is announced only when the screen '
        'says so, and draws the same', (t) async {
      final handle = t.ensureSemantics();
      var retries = 0;
      await pumpTable(
        t,
        withRows: const [],
        error: kNoConnectionMessage,
        onRetry: () => retries++,
      );
      expect(live(t), isFalse, reason: 'as before, for every other table');
      final plain = t.getRect(find.text(kNoConnectionMessage));

      await pumpTable(
        t,
        withRows: const [],
        error: kNoConnectionMessage,
        errorIsLive: true,
        onRetry: () => retries++,
      );
      expect(live(t), isTrue);
      expect(t.getRect(find.text(kNoConnectionMessage)), plain);
      // « Réessayer » stays a button of its own under the sentence.
      await t.tap(find.text('Réessayer'));
      expect(retries, 1);
      await expectLater(t, meetsGuideline(androidTapTargetGuideline));
      await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
    });

    testWidgets('`AdminStackedTable` passes it on', (t) async {
      final handle = t.ensureSemantics();
      for (final announced in [false, true]) {
        pinSurface(t, size: const Size(1000, 900));
        await t.pumpWidget(
          wrapApp(
            theme: AppTheme.consoleTheme(fontFamily: kRealFont),
            home: Scaffold(
              body: SingleChildScrollView(
                child: AdminStackedTable(
                  stackedLabel: 'Salon',
                  emptyTitle: 'Aucun résultat',
                  error: kNoConnectionMessage,
                  errorIsLive: announced,
                  columns: const [AdminStackedColumn('Salon')],
                  rows: const [],
                ),
              ),
            ),
          ),
        );
        expect(live(t), announced, reason: 'errorIsLive: $announced');
      }
      handle.dispose();
    });
  });
}
