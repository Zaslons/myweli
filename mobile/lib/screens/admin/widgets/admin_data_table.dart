import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/text_styles.dart';
import '../../../widgets/common/app_async_view.dart';
import '../../../widgets/common/app_skeleton.dart';
import '../../../widgets/common/app_snack_bar.dart';
import '../../../widgets/common/empty_state.dart';
import '../../../widgets/common/inline_feedback.dart';

class AdminColumn {
  const AdminColumn(this.label, {this.flex = 1});
  final String label;
  final int flex;
}

class AdminRow {
  const AdminRow({
    required this.cells,
    this.onTap,
    this.semanticsLabel,
    this.focusNode,
    this.key,
  });
  final List<Widget> cells;
  final VoidCallback? onTap;

  /// The row's one name to a screen reader, on a node that is a button when
  /// the row takes a tap. A cell this sentence already says leaves its own
  /// semantics out (`ExcludeSemantics`), or it is read twice; a cell that is
  /// its own node (a contact, a button) stays apart. Null: the row is named
  /// by its cells' texts.
  final String? semanticsLabel;

  /// The row's focus, for a screen that sends it there. Null: the row keeps
  /// its own.
  final FocusNode? focusNode;

  /// What the row is about, for a table that is read again under the focus:
  /// a row the new answer draws lower is moved, not drawn afresh, and keeps
  /// the focus inside it. Null: a row is its place.
  final LocalKey? key;
}

/// What the line above the rows says first, when a re-read failed under rows
/// that stay ([AdminDataTable.refreshError]); the failure's own sentence
/// follows it.
const kListNotRefreshed = 'La liste n’a pas été mise à jour.';

/// The admin queue table: header + comfortable (~52px) rows with hover + tap,
/// and built-in loading (skeleton) / empty / error states.
/// Design: docs/design/admin-console-ui.md §2.
///
/// **A re-read that fails under rows** is said only when the screen asks for
/// it ([refreshError], docs/design/admin-salons-list-owner.md §2.5). [error]
/// beside rows still says nothing: the stores of the tables that pass it keep
/// the rows of the LAST tab, search or page when a load fails, and the line
/// would read « La liste n’a pas été mise à jour. » above rows of another
/// query than the one selected. A screen passes [refreshError] once its rows
/// always belong to the query on screen.
class AdminDataTable extends StatelessWidget {
  const AdminDataTable({
    super.key,
    required this.columns,
    required this.rows,
    required this.emptyTitle,
    this.emptyIcon = Icons.inbox_outlined,
    this.emptyDescription,
    this.emptyActionText,
    this.onEmptyAction,
    this.emptyIsLive = false,
    this.isLoading = false,
    this.error,
    this.errorIsLive = false,
    this.refreshError,
    this.onRetry,
  });

  final List<AdminColumn> columns;
  final List<AdminRow> rows;
  final String emptyTitle;
  final IconData emptyIcon;
  final String? emptyDescription;

  /// The empty state's way out, when an action can fix it (SYSTEM.md §12):
  /// « Effacer la recherche » under « Aucun résultat ». Both or neither.
  final String? emptyActionText;
  final VoidCallback? onEmptyAction;

  /// The empty state is announced when it appears: a search's answer, away
  /// from the field that asked it (SYSTEM.md §13.4).
  final bool emptyIsLive;

  final bool isLoading;

  /// The load's failure, shown with no rows: the shared error and
  /// « Réessayer ». Beside rows it shows nothing (see the class).
  final String? error;

  /// [error] is announced when it appears: a failure that can take the place
  /// of rows, away from what asked for the read (SYSTEM.md §13.4) — the
  /// Clients list's answer that is not the list asked for
  /// (docs/design/admin-clients-shared-number-in-list.md §3.4, §15). False
  /// for an ordinary load's failure, which no table announces.
  final bool errorIsLive;

  /// The failure's sentence of a re-read that failed **while rows are
  /// shown**: the rows stay, and a line above them says [kListNotRefreshed],
  /// this sentence, and « Réessayer » when the screen passes [onRetry]. Null,
  /// or with no rows: no line.
  final String? refreshError;

  /// « Réessayer »: under the error with no rows, and on [refreshError]'s
  /// line.
  final VoidCallback? onRetry;

  /// The table's hairline frame, on each side. Named because what measures a
  /// column (`AdminStackedTable.columnWidth`) must take it off: the frame is
  /// inside the width the table is given.
  static const double frameWidth = 1;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.secondary,
        borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
        border: Border.all(color: AppColors.border, width: frameWidth),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _headerRow(),
          const Divider(height: 1, color: AppColors.divider),
          _body(),
        ],
      ),
    );
  }

  Widget _headerRow() {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppTheme.spacingM,
        vertical: 11,
      ),
      child: Row(
        children: [
          for (final c in columns)
            Expanded(
              flex: c.flex,
              child: Text(
                c.label,
                style: AppTextStyles.bodySmall.copyWith(
                  color: AppColors.textTertiary,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _body() {
    if (isLoading && rows.isEmpty) {
      // One « Chargement… » for the rows: they said nothing to a screen
      // reader before (B9.8).
      return AppSkeleton(
        child: Column(children: List.generate(4, (_) => _skeletonRow())),
      );
    }
    if (error != null && rows.isEmpty) {
      // The shared error (B9.8, Q9): it was the bare sentence and a button.
      final failure = AppErrorView(message: error!, onRetry: onRetry);
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: AppTheme.spacingXL),
        child: errorIsLive
            ? Semantics(container: true, liveRegion: true, child: failure)
            : failure,
      );
    }
    if (rows.isEmpty) {
      final empty = EmptyState(
        icon: emptyIcon,
        title: emptyTitle,
        description: emptyDescription,
        actionText: emptyActionText,
        onAction: onEmptyAction,
      );
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: AppTheme.spacingXL),
        child: emptyIsLive
            ? Semantics(container: true, liveRegion: true, child: empty)
            : empty,
      );
    }
    return Column(
      children: [
        if (refreshError case final failure?) ...[
          _refreshLine(failure),
          const Divider(height: 1, color: AppColors.divider),
        ],
        for (var i = 0; i < rows.length; i++) ...[
          if (i > 0) const Divider(height: 1, color: AppColors.divider),
          _dataRow(rows[i]),
        ],
      ],
    );
  }

  /// The rows are older than what was asked for: said above them, in the
  /// words every in-page outcome uses ([InlineFeedback]: the error's colour
  /// and glyph, a live region, the way out under the sentence).
  Widget _refreshLine(String failure) {
    final retry = onRetry;
    return Padding(
      padding: const EdgeInsets.only(
        left: AppTheme.spacingM,
        right: AppTheme.spacingM,
        bottom: AppTheme.spacingS,
      ),
      child: InlineFeedback(
        '$kListNotRefreshed $failure',
        action: retry == null
            ? null
            : SnackAction(label: 'Réessayer', onPressed: retry),
      ),
    );
  }

  Widget _dataRow(AdminRow row) {
    final well = InkWell(
      focusNode: row.focusNode,
      onTap: row.onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 52),
        padding: const EdgeInsets.symmetric(
          horizontal: AppTheme.spacingM,
          vertical: AppTheme.spacingS,
        ),
        child: Row(
          children: [
            for (var c = 0; c < columns.length; c++)
              Expanded(
                flex: columns[c].flex,
                child: c < row.cells.length
                    ? row.cells[c]
                    : const SizedBox.shrink(),
              ),
          ],
        ),
      ),
    );
    final name = row.semanticsLabel;
    return Material(
      key: row.key,
      color: Colors.transparent,
      child: name == null
          ? well
          : Semantics(
              container: true,
              button: row.onTap != null,
              label: name,
              child: well,
            ),
    );
  }

  Widget _skeletonRow() {
    return Container(
      height: 52,
      padding: const EdgeInsets.symmetric(
        horizontal: AppTheme.spacingM,
        vertical: AppTheme.spacingM,
      ),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.divider)),
      ),
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.surfaceVariant,
          borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
        ),
      ),
    );
  }
}
