import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myweli/core/constants/failure_messages.dart';
import 'package:myweli/core/theme/app_theme.dart';
import 'package:myweli/core/theme/text_styles.dart';
import 'package:myweli/screens/admin/widgets/admin_data_table.dart';
import 'package:myweli/screens/admin/widgets/status_chip.dart';

import '../support/golden.dart';

/// `AdminDataTable` in all four states (docs/design/SYSTEM.md §12), and a
/// fifth picture: rows that stay under the line that says a re-read failed
/// (B20.1 — docs/design/admin-salons-list-owner.md §2.5, §8 « Console »
/// item 12).
///
/// This is the ONE component in the repo that implements the four-state contract
/// completely — loading (skeleton) · empty · error (+ retry) · success — which is
/// why §12 promotes its shape as the reference every new async component copies.
///
/// The loading state is also the reason this component, and not a screen, carries
/// the "loading" golden: its skeleton is STATIC. The app's other loading state is
/// `BrandLoader`, an infinitely-repeating Lottie that no golden can pin.
///
/// Watch the skeleton row in A5: its `height: 52` is a hard height around content
/// (register row 15) and it is one of the sites that breaks at 200% text scale.
void main() {
  group('goldens', () {
    setUpAll(loadRealFonts);

    testWidgets('four states: loading', (tester) async {
      await pumpGolden(tester, _table(isLoading: true), size: _size);
      await expectGolden(tester, 'admin_table_loading');
    });

    testWidgets('four states: empty', (tester) async {
      await pumpGolden(tester, _table(), size: _size);
      await expectGolden(tester, 'admin_table_empty');
    });

    testWidgets('four states: error (+ retry)', (tester) async {
      // Taller than the others: the shared error (B9.8) — icon, title, the
      // sentence and « Réessayer » — is taller than the bare sentence it
      // replaced, and overflowed 420 by 5px. On the console the table sits
      // in a scroll view; this canvas is only the photo's.
      await pumpGolden(
        tester,
        _table(error: kNoConnectionMessage),
        size: const Size(720, 480),
      );
      await expectGolden(tester, 'admin_table_error');
    });

    testWidgets('four states: success', (tester) async {
      await pumpGolden(tester, _table(rows: _rows), size: _size);
      await expectGolden(tester, 'admin_table_success');
    });

    testWidgets('a re-read failed under rows: they stay, the line above '
        'them (+ retry)', (tester) async {
      // Opt-in (`refreshError`): the four pictures above pass none and must
      // not move. Taller, for the line: the failure's two sentences and
      // « Réessayer » above four rows.
      //
      // Until its baseline is authored on Linux (`goldens.yml`), CI's ubuntu
      // run fails this one with « Could not be compared against non-existent
      // file »: `test/golden/goldens/admin_table_refresh_error.png`.
      await pumpGolden(
        tester,
        _table(rows: _rows, refreshError: kNoConnectionMessage),
        size: const Size(720, 480),
      );
      expect(find.textContaining(kListNotRefreshed), findsOneWidget);
      expect(find.text('Réessayer'), findsOneWidget);
      await expectGolden(tester, 'admin_table_refresh_error');
    });
  }, skip: kGoldensSkip);
}

const _size = Size(720, 420);

Widget _table({
  bool isLoading = false,
  String? error,
  String? refreshError,
  List<AdminRow> rows = const [],
}) => Padding(
  padding: const EdgeInsets.all(AppTheme.spacingM),
  child: AdminDataTable(
    columns: const [
      AdminColumn('Salon', flex: 2),
      AdminColumn('Commune'),
      AdminColumn('Statut'),
    ],
    rows: rows,
    isLoading: isLoading,
    error: error,
    refreshError: refreshError,
    onRetry: _noop,
    emptyTitle: 'Aucune demande en attente',
    emptyIcon: Icons.inbox_outlined,
    emptyDescription: 'Les nouvelles demandes de vérification arriveront ici.',
  ),
);

final _rows = [
  _row('Beauté Divine', 'Cocody', 'verified'),
  _row('Salon Excellence', 'Plateau', 'pending'),
  _row('Institut Belle Vue', 'Yopougon', 'rejected'),
  _row('Barber Kings', 'Marcory', 'active'),
];

AdminRow _row(String name, String commune, String status) => AdminRow(
  cells: [
    Text(name, style: AppTextStyles.bodyMedium),
    Text(commune, style: AppTextStyles.bodyMedium),
    Align(alignment: Alignment.centerLeft, child: StatusChip.forStatus(status)),
  ],
);

void _noop() {}
