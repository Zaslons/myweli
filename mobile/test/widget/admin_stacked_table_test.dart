import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myweli/core/theme/app_theme.dart';
import 'package:myweli/core/theme/text_styles.dart';
import 'package:myweli/core/utils/formatters.dart';
import 'package:myweli/core/utils/text_fit.dart';
import 'package:myweli/screens/admin/widgets/admin_data_table.dart';
import 'package:myweli/screens/admin/widgets/admin_stacked_table.dart';
import 'package:myweli/widgets/common/app_skeleton.dart';
import 'package:myweli/widgets/common/label_value_row.dart';

import '../support/fonts.dart';
import '../support/pump_app.dart';
import '../support/surface.dart';

/// `AdminStackedTable` — a console table that becomes one column of blocks
/// when its columns cannot hold their content (B20.1 —
/// docs/design/admin-salons-list-owner.md §2.4, §2.11, §8 « Console »
/// item 11).
///
/// **The measure first**, as unit tests of `columnsFit`: each kind of string
/// at the very width where it starts to hold, and a hair under it. Then the
/// widget: that it draws the shape the measure chose, and chooses again when
/// the width, the text size or the rows change.
///
/// What « Salons à valider » draws on it is that screen's own tests and
/// goldens (`admin_salon_validations_screen_test.dart`,
/// `test/a11y/admin_salon_validation_layout_test.dart`,
/// `test/golden/admin_salon_validation_golden_test.dart`).
void main() {
  setUpAll(loadRealFonts);

  const cell = AppTextStyles.bodyMedium;
  const header = AppTextStyles.bodySmall;

  /// Either side of an edge: far under [TextFit.slack], far over a rounding.
  const hair = 0.01;

  /// What a copy button and its gap take from a cell: a 48 dp target and
  /// `spacingS`.
  const button = kMinInteractiveDimension + AppTheme.spacingS;

  Widget host(Widget body) => wrapApp(
    theme: AppTheme.consoleTheme(fontFamily: kRealFont),
    home: Scaffold(body: body),
  );

  Future<TextFit> fitOf(WidgetTester t, {double scale = 1}) async {
    pinSurface(t, size: const Size(1600, 1200), scale: scale);
    late TextFit fit;
    await t.pumpWidget(
      host(
        Builder(
          builder: (context) {
            fit = TextFit.of(context);
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    return fit;
  }

  /// The table width at which the measure gives column [index] a [box].
  double tableWidth(
    double box,
    List<AdminStackedColumn> columns, [
    int index = 0,
  ]) {
    final shares = columns.fold<int>(0, (n, c) => n + c.flex);
    return box * shares / columns[index].flex +
        2 * AppTheme.spacingM +
        2 * AdminDataTable.frameWidth;
  }

  bool fitsAt(
    TextFit fit,
    double box,
    List<AdminStackedColumn> columns, [
    int index = 0,
  ]) => AdminStackedTable.columnsFit(
    fit,
    tableWidth(box, columns, index),
    columns,
  );

  /// Column [index] of [columns] holds from [needed] dp on: a table at
  /// [needed], blocks a hair under.
  void expectEdge(
    TextFit fit,
    List<AdminStackedColumn> columns,
    double needed, {
    int index = 0,
    String? reason,
  }) {
    expect(
      fitsAt(fit, needed + hair, columns, index),
      isTrue,
      reason: '${reason ?? ''} — holds at its width ($needed)',
    );
    expect(
      fitsAt(fit, needed - hair, columns, index),
      isFalse,
      reason: '${reason ?? ''} — not a hair under ($needed)',
    );
  }

  group('the measure — columnWidth', () {
    test('each column’s share of what the frame and the row padding '
        'leave', () {
      const columns = [
        AdminStackedColumn('Salon', flex: 3),
        AdminStackedColumn('Propriétaire', flex: 4),
        AdminStackedColumn('Commune', flex: 2),
        AdminStackedColumn('Note'),
      ];
      // 1034 − 2 × 1 (the frame) − 2 × 16 (the padding) = 1000, in ten
      // shares.
      expect(AdminStackedTable.columnWidth(1034, columns, 0), 300);
      expect(AdminStackedTable.columnWidth(1034, columns, 1), 400);
      expect(AdminStackedTable.columnWidth(1034, columns, 2), 200);
      expect(AdminStackedTable.columnWidth(1034, columns, 3), 100);
    });
  });

  group('the measure — words', () {
    testWidgets('a long word: a table at its width, blocks a hair under', (
      t,
    ) async {
      final fit = await fitOf(t);
      const name = 'Institut Anticonstitutionnellement';
      const columns = [
        AdminStackedColumn('Salon', texts: [AdminCellText.words(name, cell)]),
      ];
      final word = fit.lineWidth('Anticonstitutionnellement', cell);
      expect(fit.widestToken(name, cell), word, reason: 'the fixture');
      // The name wraps at its space: it is the WORD that must be whole.
      expect(fit.lineWidth(name, cell), greaterThan(word + 40));
      expectEdge(fit, columns, word + TextFit.slack);
    });

    testWidgets('the header is asked too, in the header’s style', (t) async {
      final fit = await fitOf(t);
      const columns = [AdminStackedColumn('Documents KYC')];
      final word = fit.lineWidth('Documents', header);
      expect(word, lessThan(fit.lineWidth('Documents', cell)), reason: '12 sp');
      expectEdge(fit, columns, word + TextFit.slack);
    });

    testWidgets('at 200 % text the same word needs nearly twice the width', (
      t,
    ) async {
      final once = (await fitOf(t)).lineWidth('Documents', header);
      final fit = await fitOf(t, scale: 2);
      const columns = [AdminStackedColumn('Documents KYC')];
      final word = fit.lineWidth('Documents', header);
      // Not twice to the pixel: a style's letter spacing does not scale.
      expect(word, greaterThan(1.9 * once));
      expectEdge(fit, columns, word + TextFit.slack);
    });

    testWidgets('every row of the page is asked, not the first', (t) async {
      final fit = await fitOf(t);
      const columns = [
        AdminStackedColumn(
          'Salon',
          texts: [
            AdminCellText.words('Chez Awa', cell),
            AdminCellText.words('Anticonstitutionnellement', cell),
            AdminCellText.words('Beauté', cell),
          ],
        ),
      ];
      expectEdge(
        fit,
        columns,
        fit.lineWidth('Anticonstitutionnellement', cell) + TextFit.slack,
      );
    });

    testWidgets('every column is asked, each in its own share', (t) async {
      final fit = await fitOf(t);
      // « Sénégal » in one share of four: the narrow column decides.
      const narrowDecides = [
        AdminStackedColumn(
          'Salon',
          flex: 3,
          texts: [AdminCellText.words('Beauté Divine', cell)],
        ),
        AdminStackedColumn(
          'Pays',
          texts: [AdminCellText.words('Sénégal', cell)],
        ),
      ];
      expectEdge(
        fit,
        narrowDecides,
        fit.lineWidth('Sénégal', cell) + TextFit.slack,
        index: 1,
        reason: 'the last column',
      );
      // And the first one, when it holds the long word.
      const wideDecides = [
        AdminStackedColumn(
          'Salon',
          flex: 3,
          texts: [AdminCellText.words('Anticonstitutionnellement', cell)],
        ),
        AdminStackedColumn('Pays', texts: [AdminCellText.words('CI', cell)]),
      ];
      final word = fit.lineWidth('Anticonstitutionnellement', cell);
      expect(
        word / 3,
        greaterThan(fit.lineWidth('Pays', header) + 1),
        reason: 'the fixture: « Pays » has room when the word just fits',
      );
      expectEdge(
        fit,
        wideDecides,
        word + TextFit.slack,
        reason: 'the first column',
      );
    });
  });

  group('the measure — an address (§2.4, rule 2)', () {
    const address = 'aminata.kouassi@example.com';

    testWidgets('a seam piece wider than the cell: blocks, however many '
        'lines it may take', (t) async {
      final fit = await fitOf(t);
      const columns = [
        AdminStackedColumn(
          'E-mail',
          texts: [AdminCellText.address(address, cell, maxLines: 9)],
        ),
      ];
      // Its widest piece is the domain: the engine may not break inside it.
      final domain = fit.lineWidth('@example.com', cell);
      expect(
        fit.widestToken(Formatters.breakableEmail(address), cell),
        domain,
        reason: 'the fixture',
      );
      expectEdge(fit, columns, domain + TextFit.slack);
    });

    testWidgets('it is not asked as a word: whole, it is one word as wide as '
        'itself', (t) async {
      final fit = await fitOf(t);
      final domain = fit.lineWidth('@example.com', cell);
      final box = domain + TextFit.slack + 1;
      expect(
        fitsAt(fit, box, const [
          AdminStackedColumn(
            'E-mail',
            texts: [AdminCellText.address(address, cell, maxLines: 9)],
          ),
        ]),
        isTrue,
      );
      expect(
        fitsAt(fit, box, const [
          AdminStackedColumn(
            'E-mail',
            texts: [AdminCellText.words(address, cell)],
          ),
        ]),
        isFalse,
      );
    });

    testWidgets('every piece fits, and it needs three lines: blocks. Two '
        'lines at most, unless the column says otherwise', (t) async {
      final fit = await fitOf(t);
      const twoLines = [
        AdminStackedColumn(
          'E-mail',
          texts: [AdminCellText.address(address, cell)],
        ),
      ];
      const threeLines = [
        AdminStackedColumn(
          'E-mail',
          texts: [AdminCellText.address(address, cell, maxLines: 3)],
        ),
      ];
      final marked = Formatters.breakableEmail(address);
      final domain = fit.lineWidth('@example.com', cell);
      // « aminata.kouassi » on the first line, the domain on the second.
      final firstLine = fit.lineWidth('aminata\u200B.kouassi', cell);
      expect(firstLine, greaterThan(domain + 4), reason: 'the fixture');

      // Wide enough for the two-line shape.
      final roomy = firstLine + TextFit.slack + 1;
      expect(fit.lineCount(marked, cell, roomy - TextFit.slack), 2);
      expect(fitsAt(fit, roomy, twoLines), isTrue);

      // A little narrower: every piece still fits, on three lines.
      final tight = firstLine - 1;
      expect(tight, greaterThan(domain + TextFit.slack), reason: 'pieces fit');
      expect(fit.lineCount(marked, cell, tight - TextFit.slack), 3);
      expect(fitsAt(fit, tight, twoLines), isFalse, reason: 'three lines');
      expect(fitsAt(fit, tight, threeLines), isTrue, reason: 'allowed three');
    });
  });

  group('the measure — one line (§2.4, rule 3)', () {
    testWidgets('a phone that would wrap: blocks. As words it would pass, '
        'on two lines', (t) async {
      final fit = await fitOf(t);
      final phone = Formatters.formatPhoneNumber('+2250707070707');
      expect(phone, '+225 07 07 07 07 07');
      final whole = fit.lineWidth(phone, cell);
      final oneLine = [
        AdminStackedColumn('Tél.', texts: [AdminCellText.oneLine(phone, cell)]),
      ];
      expectEdge(fit, oneLine, whole + TextFit.slack);

      // The same number asked as words holds in half its width: its pairs
      // are split at spaces, so each is « whole » on any line.
      final asWords = [
        AdminStackedColumn('Tél.', texts: [AdminCellText.words(phone, cell)]),
      ];
      expect(fitsAt(fit, whole / 2, asWords), isTrue);
      expect(fit.lineCount(phone, cell, whole / 2), greaterThan(1));
      expect(fitsAt(fit, whole / 2, oneLine), isFalse);
    });
  });

  group('the measure — the fixed widths taken off (§2.4, rule 1)', () {
    testWidgets('a column’s controls: its strings get what they leave', (
      t,
    ) async {
      final fit = await fitOf(t);
      final phone = Formatters.formatPhoneNumber('+2250707070707');
      final word = fit.lineWidth('Anticonstitutionnellement', cell);
      final domain = fit.lineWidth('@example.com', cell);
      final whole = fit.lineWidth(phone, cell);

      expectEdge(
        fit,
        const [
          AdminStackedColumn(
            'Salon',
            fixedWidth: button,
            texts: [AdminCellText.words('Anticonstitutionnellement', cell)],
          ),
        ],
        word + TextFit.slack + button,
        reason: 'words',
      );
      expectEdge(
        fit,
        const [
          AdminStackedColumn(
            'E-mail',
            fixedWidth: button,
            texts: [
              AdminCellText.address(
                'aminata.kouassi@example.com',
                cell,
                maxLines: 9,
              ),
            ],
          ),
        ],
        domain + TextFit.slack + button,
        reason: 'an address',
      );
      expectEdge(
        fit,
        [
          AdminStackedColumn(
            'Tél.',
            fixedWidth: button,
            texts: [AdminCellText.oneLine(phone, cell)],
          ),
        ],
        whole + TextFit.slack + button,
        reason: 'one line',
      );
    });

    testWidgets('an address beside its button takes its two lines in what '
        'the button leaves', (t) async {
      final fit = await fitOf(t);
      const columns = [
        AdminStackedColumn(
          'E-mail',
          fixedWidth: button,
          texts: [AdminCellText.address('aminata.kouassi@example.com', cell)],
        ),
      ];
      final firstLine = fit.lineWidth('aminata\u200B.kouassi', cell);
      expect(
        fitsAt(fit, firstLine + TextFit.slack + 1 + button, columns),
        isTrue,
      );
      // The cell is wide enough for two lines; the text beside the button
      // is not.
      expect(fitsAt(fit, firstLine + TextFit.slack + 1, columns), isFalse);
    });

    testWidgets('nothing is taken from the header: nothing sits beside it', (
      t,
    ) async {
      final fit = await fitOf(t);
      const columns = [AdminStackedColumn('Propriétaire', fixedWidth: button)];
      expectEdge(
        fit,
        columns,
        fit.lineWidth('Propriétaire', header) + TextFit.slack,
      );
    });

    testWidgets('a string’s own fixed width replaces the column’s', (t) async {
      final fit = await fitOf(t);
      final word = fit.lineWidth('Anticonstitutionnellement', cell);
      final pill = fit.lineWidth('Suspendu', header);

      // Drawn across the whole cell, under the button: nothing taken.
      expectEdge(
        fit,
        const [
          AdminStackedColumn(
            'Salon',
            fixedWidth: button,
            texts: [
              AdminCellText.words('Awa', cell),
              AdminCellText.words(
                'Anticonstitutionnellement',
                cell,
                fixedWidth: 0,
              ),
            ],
          ),
        ],
        word + TextFit.slack,
        reason: 'fixedWidth: 0',
      );

      // A pill in a column with no control: its own padding.
      const padding = 2 * AppTheme.spacingSM;
      expectEdge(
        fit,
        const [
          AdminStackedColumn(
            'Statut',
            texts: [
              AdminCellText.words('Suspendu', header, fixedWidth: padding),
            ],
          ),
        ],
        pill + TextFit.slack + padding,
        reason: 'a pill’s padding',
      );
    });

    testWidgets('an empty string asks only that its control fits', (t) async {
      final fit = await fitOf(t);
      const columns = [
        AdminStackedColumn(
          'N',
          texts: [
            AdminCellText.words('', cell, fixedWidth: kMinInteractiveDimension),
          ],
        ),
      ];
      expect(
        fit.lineWidth('N', header),
        lessThan(kMinInteractiveDimension - 1),
        reason: 'the fixture: the header is not what decides',
      );
      expectEdge(fit, columns, kMinInteractiveDimension + TextFit.slack);
    });
  });

  // -------------------------------------------------------------------------

  const name = 'Beauté Divine';

  List<AdminStackedColumn> columnsFor(String salon) => [
    AdminStackedColumn(
      'Salon',
      flex: 3,
      texts: [AdminCellText.words(salon, cell)],
    ),
    const AdminStackedColumn(
      'Commune',
      flex: 2,
      texts: [AdminCellText.words('Cocody', cell)],
    ),
  ];

  AdminStackedTable table({
    String salon = name,
    VoidCallback? onTap,
    bool noRows = false,
    bool isLoading = false,
    String? error,
    VoidCallback? onRetry,
  }) => AdminStackedTable(
    columns: columnsFor(salon),
    stackedLabel: 'Salon',
    emptyIcon: Icons.storefront_outlined,
    emptyTitle: 'Aucun salon',
    emptyDescription: 'Aucun salon ne correspond à ce filtre.',
    isLoading: isLoading,
    error: error,
    onRetry: onRetry,
    rows: [
      if (!noRows)
        AdminStackedRow(
          onTap: onTap,
          cells: [
            Text(salon, key: const Key('cell-salon'), style: cell),
            const Text('Cocody', key: Key('cell-commune'), style: cell),
          ],
          block: [
            Text(salon, key: const Key('block-salon'), style: cell),
            const AdminStackedFact(label: 'Commune', value: 'Cocody'),
            const AdminStackedFact.below(
              label: 'Propriétaire',
              child: Text('awa@example.com', key: Key('block-owner')),
            ),
          ],
        ),
    ],
  );

  Future<void> pumpTable(
    WidgetTester t,
    AdminStackedTable table, {
    required double width,
    double scale = 1,
  }) async {
    pinSurface(t, size: const Size(1600, 1200), scale: scale);
    await t.pumpWidget(
      host(
        SingleChildScrollView(
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: width, child: table),
          ),
        ),
      ),
    );
  }

  List<String> headers(WidgetTester t) => [
    for (final c
        in t.widget<AdminDataTable>(find.byType(AdminDataTable)).columns)
      c.label,
  ];

  void expectTable(WidgetTester t, {String? reason}) {
    expect(headers(t), ['Salon', 'Commune'], reason: reason);
    expect(find.byKey(const Key('cell-salon')), findsOneWidget, reason: reason);
    expect(find.byKey(const Key('block-salon')), findsNothing, reason: reason);
    expect(find.byType(AdminStackedFact), findsNothing, reason: reason);
  }

  void expectBlocks(WidgetTester t, {String? reason}) {
    expect(headers(t), ['Salon'], reason: reason);
    expect(
      find.byKey(const Key('block-salon')),
      findsOneWidget,
      reason: reason,
    );
    expect(find.byKey(const Key('cell-salon')), findsNothing, reason: reason);
    expect(find.byType(AdminStackedFact), findsNWidgets(2), reason: reason);
  }

  /// The table width from which [columnsFor] `salon` stays a table.
  Future<double> thresholdOf(WidgetTester t, String salon) async {
    final fit = await fitOf(t);
    final columns = columnsFor(salon);
    final needs = [
      for (final (i, word) in [
        fit.widestToken(salon, cell),
        fit.lineWidth('Commune', header),
      ].indexed)
        tableWidth(word + TextFit.slack, columns, i),
    ];
    return needs.reduce((a, b) => a > b ? a : b);
  }

  group('the widget — the shape the measure chose', () {
    testWidgets('columns that fit: the table, each header and each cell '
        'under its own', (t) async {
      await pumpTable(t, table(), width: 600);
      expectTable(t);
      final columns = t.widget<AdminDataTable>(find.byType(AdminDataTable));
      expect([for (final c in columns.columns) c.flex], [3, 2]);
      // Each cell starts where its header does.
      expect(
        t.getTopLeft(find.byKey(const Key('cell-salon'))).dx,
        t.getTopLeft(find.text('Salon')).dx,
      );
      expect(
        t.getTopLeft(find.byKey(const Key('cell-commune'))).dx,
        t.getTopLeft(find.text('Commune')).dx,
      );
    });

    testWidgets('columns that do not: one column of blocks under '
        '« stackedLabel », each block its widgets from top to bottom', (
      t,
    ) async {
      await pumpTable(t, table(), width: 150);
      expect(t.takeException(), isNull);
      expectBlocks(t);

      final salon = t.getRect(find.byKey(const Key('block-salon')));
      final commune = t.getRect(find.byType(LabelValueRow));
      final ownerLabel = t.getRect(find.text('Propriétaire'));
      final owner = t.getRect(find.byKey(const Key('block-owner')));
      // Top to bottom, in the order given, each from the block's left edge.
      expect(commune.top, salon.bottom + AppTheme.spacingXS);
      expect(ownerLabel.top, commune.bottom + AppTheme.spacingXS);
      expect(owner.top, ownerLabel.bottom);
      for (final r in [commune, ownerLabel, owner]) {
        expect(r.left, salon.left);
      }
    });

    testWidgets('it turns at the very width the measure says', (t) async {
      final threshold = await thresholdOf(t, name);
      expect(threshold, greaterThan(100), reason: 'the fixture');
      await pumpTable(t, table(), width: threshold + hair);
      expectTable(t, reason: 'at ${threshold + hair}');
      await pumpTable(t, table(), width: threshold - hair);
      expectBlocks(t, reason: 'at ${threshold - hair}');
    });

    testWidgets('chosen again when the text grows: the same width, 200 %', (
      t,
    ) async {
      final threshold = await thresholdOf(t, name);
      await pumpTable(t, table(), width: threshold + 20);
      expectTable(t, reason: '1×');
      await pumpTable(t, table(), width: threshold + 20, scale: 2);
      expectBlocks(t, reason: '2×');
    });

    testWidgets('chosen again when the rows change: a long word arrives', (
      t,
    ) async {
      final threshold = await thresholdOf(t, name);
      await pumpTable(t, table(), width: threshold + 20);
      expectTable(t);
      await pumpTable(
        t,
        table(salon: 'Anticonstitutionnellement'),
        width: threshold + 20,
      );
      expectBlocks(t);
    });

    testWidgets('a row’s press, in both shapes', (t) async {
      var presses = 0;
      await pumpTable(t, table(onTap: () => presses++), width: 600);
      await t.tap(find.byKey(const Key('cell-commune')));
      expect(presses, 1, reason: 'the table');
      await pumpTable(t, table(onTap: () => presses++), width: 150);
      await t.tap(find.byKey(const Key('block-owner')));
      expect(presses, 2, reason: 'the blocks');
    });
  });

  group('the widget — the four states are AdminDataTable’s', () {
    for (final (shape, width, labels) in [
      ('the table', 600.0, ['Salon', 'Commune']),
      ('the blocks', 150.0, ['Salon']),
    ]) {
      testWidgets('loading, $shape: the skeleton', (t) async {
        await pumpTable(t, table(noRows: true, isLoading: true), width: width);
        expect(find.byType(AppSkeleton), findsOneWidget);
        expect(headers(t), labels);
      });

      testWidgets('empty, $shape: the title, why, the icon', (t) async {
        await pumpTable(t, table(noRows: true), width: width);
        expect(t.takeException(), isNull);
        expect(find.text('Aucun salon'), findsOneWidget);
        expect(
          find.text('Aucun salon ne correspond à ce filtre.'),
          findsOneWidget,
        );
        expect(find.byIcon(Icons.storefront_outlined), findsOneWidget);
        expect(headers(t), labels);
      });

      testWidgets('error, $shape: the sentence, and « Réessayer »', (t) async {
        var retries = 0;
        await pumpTable(
          t,
          table(
            noRows: true,
            error: 'Une erreur est survenue. Réessayez.',
            onRetry: () => retries++,
          ),
          width: width,
        );
        expect(t.takeException(), isNull);
        expect(find.text('Chargement impossible'), findsOneWidget);
        expect(
          find.text('Une erreur est survenue. Réessayez.'),
          findsOneWidget,
        );
        await t.tap(find.text('Réessayer'));
        expect(retries, 1);
        expect(headers(t), labels);
      });
    }

    testWidgets('with no row, the headers alone decide the shape', (t) async {
      final fit = await fitOf(t);
      final columns = columnsFor(name);
      // « Commune » in its two shares of five.
      final threshold = tableWidth(
        fit.lineWidth('Commune', header) + TextFit.slack,
        columns,
        1,
      );
      await pumpTable(t, table(noRows: true), width: threshold + hair);
      expect(headers(t), ['Salon', 'Commune']);
      await pumpTable(t, table(noRows: true), width: threshold - hair);
      expect(headers(t), ['Salon']);
    });
  });

  group('AdminStackedFact', () {
    testWidgets('a label and its value: LabelValueRow in the block’s two '
        'styles, `spacingXS` above', (t) async {
      await t.pumpWidget(
        host(const AdminStackedFact(label: 'Pays', value: 'CI')),
      );
      final row = t.widget<LabelValueRow>(find.byType(LabelValueRow));
      expect(row.label, 'Pays');
      expect(row.value, 'CI');
      expect(row.labelStyle, AdminStackedTable.blockLabelStyle);
      expect(row.valueStyle, AdminStackedTable.blockValueStyle);
      final padding = t.widget<Padding>(
        find
            .descendant(
              of: find.byType(AdminStackedFact),
              matching: find.byType(Padding),
            )
            .first,
      );
      expect(padding.padding, const EdgeInsets.only(top: AppTheme.spacingXS));
      expect(padding.child, same(row));
    });

    testWidgets('`.below`: the label, then the widget under it, from the '
        'same left edge', (t) async {
      await t.pumpWidget(
        host(
          const AdminStackedFact.below(
            label: 'Propriétaire',
            child: Text('awa@example.com'),
          ),
        ),
      );
      expect(find.byType(LabelValueRow), findsNothing);
      final label = t.widget<Text>(find.text('Propriétaire'));
      expect(label.style, AdminStackedTable.blockLabelStyle);
      final labelBox = t.getRect(find.text('Propriétaire'));
      final child = t.getRect(find.text('awa@example.com'));
      expect(labelBox.top, AppTheme.spacingXS);
      expect(child.top, labelBox.bottom);
      expect(child.left, labelBox.left);
    });

    testWidgets('`.below` reads its label by default — the value under it '
        'does not say what it is (the queue’s « Propriétaire »)', (t) async {
      final handle = t.ensureSemantics();
      await t.pumpWidget(
        host(
          const AdminStackedFact.below(
            label: 'Propriétaire',
            child: Text('awa@example.com'),
          ),
        ),
      );
      expect(
        t.getSemantics(find.text('Propriétaire')),
        isSemantics(label: 'Propriétaire'),
      );
      expect(find.bySemanticsLabel('Propriétaire'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('`.below` with `excludeLabelSemantics`: the label is drawn '
        'as before and not read — its child names itself', (t) async {
      final handle = t.ensureSemantics();
      await t.pumpWidget(
        host(
          AdminStackedFact.below(
            label: 'Propriétaire',
            excludeLabelSemantics: true,
            child: Semantics(
              container: true,
              label: 'Propriétaire : awa@example.com.',
              child: const ExcludeSemantics(child: Text('awa@example.com')),
            ),
          ),
        ),
      );
      final label = t.widget<Text>(find.text('Propriétaire'));
      expect(label.style, AdminStackedTable.blockLabelStyle);
      expect(
        t.getRect(find.text('awa@example.com')).top,
        t.getRect(find.text('Propriétaire')).bottom,
      );
      expect(find.bySemanticsLabel('Propriétaire'), findsNothing);
      expect(
        find.bySemanticsLabel('Propriétaire : awa@example.com.'),
        findsOneWidget,
      );
      handle.dispose();
    });
  });

  // The measure takes off what the table takes before its columns: the row
  // padding and the hairline frame (`AdminDataTable.frameWidth` on each
  // side). Until decision 357 it kept the queue's own formula, which forgot
  // the frame and gave a column up to 0.53 dp more than its cells got,
  // against `TextFit.slack`'s 0.5. Held here to the drawn table, so a change
  // to the table's padding or frame cannot move the two apart unseen.
  group('the measure against the table it measures', () {
    const columns = [
      AdminStackedColumn('Salon', flex: 3),
      AdminStackedColumn('Propriétaire', flex: 4),
      AdminStackedColumn('Commune', flex: 2),
      AdminStackedColumn('Statut', flex: 2),
      AdminStackedColumn('Note'),
      AdminStackedColumn('Action', flex: 3),
    ];

    for (final width in [900.0, 1151.0]) {
      testWidgets('each column is drawn exactly its measured width — at '
          '${width.toInt()} dp', (t) async {
        await pumpTable(
          t,
          const AdminStackedTable(
            columns: columns,
            rows: [],
            stackedLabel: 'Salon',
            emptyTitle: 'Aucun salon',
          ),
          width: width,
        );
        expect(headers(t), hasLength(6), reason: 'the table, not blocks');
        for (final (i, column) in columns.indexed) {
          final drawn = t
              .getSize(
                find
                    .ancestor(
                      of: find.text(column.label),
                      matching: find.byType(Expanded),
                    )
                    .first,
              )
              .width;
          final measured = AdminStackedTable.columnWidth(width, columns, i);
          expect(
            measured,
            moreOrLessEquals(drawn, epsilon: 0.001),
            reason: column.label,
          );
        }
      });
    }
  });
}
