import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/text_styles.dart';
import '../../../core/utils/text_fit.dart';
import '../../../widgets/common/label_value_row.dart';
import 'admin_data_table.dart';

/// How one string of a table cell must hold for the table to stay a table
/// ([AdminCellText]).
enum _Hold { words, address, oneLine }

/// One string a table cell draws, the style it is drawn in, and how it must
/// hold in the cell (docs/design/admin-salons-list-owner.md §2.4):
///
/// - [AdminCellText.words] — text that wraps: its longest word stays whole
///   ([TextFit.holds]). A name, a place, a date, a pill's or a button's
///   label;
/// - [AdminCellText.address] — an e-mail address drawn through
///   `Formatters.breakableEmail`: each seam piece within the width, and the
///   marked address in [maxLines] lines at most ([TextFit.holdsEmail]). Give
///   the RAW address: the measure marks it itself, as the drawing does;
/// - [AdminCellText.oneLine] — a value that may not break at all: a phone
///   number, whose pairs are split at spaces and so pass [TextFit.holds] on
///   two lines.
///
/// [fixedWidth] is what the string's own controls and padding take from the
/// column before the text gets any: a pill's padding, the button beside an
/// address. Null takes the column's ([AdminStackedColumn.fixedWidth]). An
/// empty [text] asks only that the fixed width fits.
class AdminCellText {
  const AdminCellText.words(this.text, this.style, {this.fixedWidth})
    : _hold = _Hold.words,
      maxLines = 1;

  const AdminCellText.address(
    this.text,
    this.style, {
    this.fixedWidth,
    this.maxLines = 2,
  }) : _hold = _Hold.address,
       assert(maxLines >= 1);

  const AdminCellText.oneLine(this.text, this.style, {this.fixedWidth})
    : _hold = _Hold.oneLine,
      maxLines = 1;

  final String text;
  final TextStyle style;

  /// The width its controls and padding take; null for the column's.
  final double? fixedWidth;

  /// For an address: the lines it may take in the table.
  final int maxLines;

  final _Hold _hold;

  /// Whether a box [width] wide — the fixed width already taken off — draws
  /// it as its kind asks.
  bool holdsIn(TextFit fit, double width) => switch (_hold) {
    _Hold.words => fit.holds(width, [(text: text, style: style)]),
    _Hold.address => fit.holdsEmail(width, text, style, maxLines: maxLines),
    _Hold.oneLine => fit.lineWidth(text, style) + TextFit.slack <= width,
  };
}

/// One column of an [AdminStackedTable]: its header, its share of the row,
/// and every string its cells draw on this page.
class AdminStackedColumn {
  const AdminStackedColumn(
    this.label, {
    this.flex = 1,
    this.texts = const [],
    this.fixedWidth = 0,
  });

  /// The header. Measured as words, in the whole column: nothing sits beside
  /// a header.
  final String label;

  /// The column's share of the row's width.
  final int flex;

  /// The strings of this column's cells, all rows of the page together. A
  /// string left out is not asked: one drawn on a single line with a declared
  /// ellipsis holds at any width.
  final List<AdminCellText> texts;

  /// What this column's controls and padding take from each cell's width
  /// before its text gets any (§2.4, rule 1). Not taken from the header.
  final double fixedWidth;
}

/// One row of an [AdminStackedTable], in both of its shapes.
class AdminStackedRow {
  const AdminStackedRow({
    required this.cells,
    required this.block,
    this.onTap,
    this.semanticsLabel,
    this.focusNode,
    this.key,
  });

  /// The table's cells, one per column.
  final List<Widget> cells;

  /// The same facts as a block, top to bottom: widgets, so a cell that is
  /// more than text (a name with its pills, a contact with its button, a
  /// row's actions) is the same widget in both shapes. [AdminStackedFact]
  /// draws a labelled one.
  final List<Widget> block;

  final VoidCallback? onTap;

  /// [AdminRow.semanticsLabel], the same in both shapes: the widgets of
  /// [cells] and of [block] that it says leave their own semantics out.
  final String? semanticsLabel;

  /// [AdminRow.focusNode].
  final FocusNode? focusNode;

  /// [AdminRow.key].
  final LocalKey? key;
}

/// A console table that becomes **one column of blocks** when its columns
/// cannot hold their content (docs/design/admin-salons-list-owner.md §2.4,
/// §2.11; SYSTEM.md §13.3).
///
/// Whether the columns fit is **measured, never a constant**. The table stays
/// a table only while, in the width the measure gives each column
/// ([columnWidth], the width its cells are drawn in):
///
/// 1. every header and every wrapping string keeps its longest word whole,
///    in what its controls and padding leave it;
/// 2. every address has each seam piece within its width, and lays out in
///    its lines at most;
/// 3. every one-line value is whole on one line.
///
/// Six columns do not fit beside the sidebar at 840 dp, and no window fits
/// them at 200 % text: a column narrower than a word broke « Pays »,
/// « Documents » and « aucun » inside the word.
///
/// The measure was private to « Salons à valider », where it read plain
/// strings and skipped the owner's column. It is the queue's measure — the
/// same shares, the same [TextFit] — with the three kinds of [AdminCellText]
/// and the fixed widths added, the table's frame taken off (decision 357),
/// and the queue's blocks moved here box for box (its golden and its layout
/// test hold them to that).
///
/// The four states are [AdminDataTable]'s; this widget only chooses its
/// columns and its rows.
class AdminStackedTable extends StatelessWidget {
  const AdminStackedTable({
    super.key,
    required this.columns,
    required this.rows,
    required this.stackedLabel,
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

  final List<AdminStackedColumn> columns;
  final List<AdminStackedRow> rows;

  /// The header of the one column of blocks: what a block is (« Salon »).
  final String stackedLabel;

  final String emptyTitle;
  final IconData emptyIcon;
  final String? emptyDescription;

  /// [AdminDataTable.emptyActionText] and its callback.
  final String? emptyActionText;
  final VoidCallback? onEmptyAction;

  /// [AdminDataTable.emptyIsLive].
  final bool emptyIsLive;

  final bool isLoading;
  final String? error;

  /// [AdminDataTable.errorIsLive].
  final bool errorIsLive;

  /// [AdminDataTable.refreshError]: the line above rows that stay.
  final String? refreshError;
  final VoidCallback? onRetry;

  /// The style [AdminDataTable] draws a header in — its colour apart, which
  /// no width depends on.
  static const TextStyle headerStyle = AppTextStyles.bodySmall;

  /// A block's labels (« Commune, ville ») and its values.
  static final TextStyle blockLabelStyle = AppTextStyles.bodySmall.copyWith(
    color: AppColors.textTertiary,
  );
  static final TextStyle blockValueStyle = AppTextStyles.bodyMedium.copyWith(
    color: AppColors.textSecondary,
  );

  /// The width the measure gives column [index] of a table [width] wide: its
  /// share of what [AdminDataTable]'s hairline frame and row padding leave —
  /// the width its cells are drawn in, which a test holds it to.
  ///
  /// Until decision 357 this was the queue's own formula, which forgot the
  /// frame and gave a column `2 × flex / shares` dp more than its cells got
  /// (0.53 dp for a 4/15 column, against [TextFit.slack]'s 0.5). With the
  /// frame off, a table becomes blocks up to 2 dp of window width earlier.
  static double columnWidth(
    double width,
    List<AdminStackedColumn> columns,
    int index,
  ) {
    final shares = columns.fold<int>(0, (n, c) => n + c.flex);
    final rows = width - 2 * AdminDataTable.frameWidth - 2 * AppTheme.spacingM;
    return rows / shares * columns[index].flex;
  }

  /// Whether a table [width] wide draws every column's header and strings
  /// the way each asks. False makes the table blocks.
  static bool columnsFit(
    TextFit fit,
    double width,
    List<AdminStackedColumn> columns,
  ) {
    const header = headerStyle;
    for (final (i, column) in columns.indexed) {
      final box = columnWidth(width, columns, i);
      if (!fit.holds(box, [(text: column.label, style: header)])) return false;
      for (final text in column.texts) {
        final taken = text.fixedWidth ?? column.fixedWidth;
        if (!text.holdsIn(fit, box - taken)) return false;
      }
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    // Read from the builder's context, so the shape is chosen again when the
    // width, the text size or the rows change.
    return LayoutBuilder(
      builder: (context, box) {
        final stacked = !columnsFit(TextFit.of(context), box.maxWidth, columns);
        return AdminDataTable(
          isLoading: isLoading,
          error: error,
          errorIsLive: errorIsLive,
          refreshError: refreshError,
          onRetry: onRetry,
          emptyIcon: emptyIcon,
          emptyTitle: emptyTitle,
          emptyDescription: emptyDescription,
          emptyActionText: emptyActionText,
          onEmptyAction: onEmptyAction,
          emptyIsLive: emptyIsLive,
          columns: stacked
              ? [AdminColumn(stackedLabel)]
              : [for (final c in columns) AdminColumn(c.label, flex: c.flex)],
          rows: [
            for (final row in rows)
              AdminRow(
                onTap: row.onTap,
                semanticsLabel: row.semanticsLabel,
                focusNode: row.focusNode,
                key: row.key,
                cells: stacked
                    ? [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: row.block,
                        ),
                      ]
                    : row.cells,
              ),
          ],
        );
      },
    );
  }
}

/// One labelled fact of a block ([AdminStackedRow.block]): a column's header
/// and its value, when the table's columns are too narrow to hold them.
///
/// - [AdminStackedFact.new] — two strings: the label at one end, the value at
///   the other, the value dropping under the label when both do not fit
///   ([LabelValueRow]);
/// - [AdminStackedFact.below] — the label, and a widget under it at the
///   block's whole width: a value with its own rules (one line and an
///   ellipsis, an address with its button).
class AdminStackedFact extends StatelessWidget {
  const AdminStackedFact({
    super.key,
    required this.label,
    required String this.value,
  }) : child = null,
       excludeLabelSemantics = false;

  const AdminStackedFact.below({
    super.key,
    required this.label,
    required Widget this.child,
    this.excludeLabelSemantics = false,
  }) : value = null;

  final String label;
  final String? value;
  final Widget? child;

  /// For a [child] that is its own node and names itself to a screen reader
  /// — the owner's contact, whose sentence starts « Propriétaire : ». The
  /// label is drawn and not read: in a row that takes a tap it joined the
  /// row's name with nothing after it, its value being the next node, and
  /// was then said again at the head of that node.
  ///
  /// False reads the label, which a child that is plain text needs: it is
  /// all that says what the value under it is.
  final bool excludeLabelSemantics;

  @override
  Widget build(BuildContext context) {
    final below = child;
    return Padding(
      padding: const EdgeInsets.only(top: AppTheme.spacingXS),
      child: below == null
          ? LabelValueRow(
              label: label,
              value: value!,
              labelStyle: AdminStackedTable.blockLabelStyle,
              valueStyle: AdminStackedTable.blockValueStyle,
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ExcludeSemantics(
                  excluding: excludeLabelSemantics,
                  child: Text(label, style: AdminStackedTable.blockLabelStyle),
                ),
                below,
              ],
            ),
    );
  }
}
