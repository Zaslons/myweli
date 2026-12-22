import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/text_styles.dart';
import '../../../core/utils/formatters.dart';

/// The line under a console table: how many there are, the page, and
/// « Précédent » / « Suivant » (docs/design/admin-salons-list-owner.md §2.2,
/// §2.11).
///
/// **The console's one pager.** « Salons à valider » and « Journal » each had
/// a private copy, already drifted (`Expanded(Text)` against `Text` and a
/// `Spacer`); this is the queue's, moved here box for box, and its golden
/// holds it to that.
///
/// **It only draws.** Each screen decides when it shows, and says so beside
/// its call: the queue keeps it mounted while a page loads (unmounting it
/// took the focus from the « Suivant » just pressed, SYSTEM.md §13.5);
/// « Journal » hides it while loading and with no rows.
///
/// - The count goes through [Formatters.count]: the plural asked of CLDR, the
///   figure glued to its noun (§13.3, §17.1). It takes what the buttons
///   leave, and wraps there.
/// - A button is disabled by [hasPrev] / [hasNext] false; a screen that wants
///   both off while a page loads passes false for both.
/// - Each button is an [IconButton]: 48 dp, and its tooltip is its name
///   (§13.2, §13.4).
class AdminPager extends StatelessWidget {
  const AdminPager({
    super.key,
    required this.total,
    required this.one,
    required this.other,
    required this.page,
    required this.hasPrev,
    required this.hasNext,
    required this.onPrev,
    required this.onNext,
  });

  /// How many there are in all, on every page.
  final int total;

  /// The noun for one (« demande ») and for several (« demandes »).
  final String one;
  final String other;

  /// The page shown, from 1.
  final int page;

  /// Whether there is a page before this one, and one after.
  final bool hasPrev;
  final bool hasNext;

  /// « Précédent » and « Suivant », pressed. Called only while [hasPrev] /
  /// [hasNext] holds.
  final VoidCallback onPrev;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: AppTheme.spacingM),
      child: Row(
        children: [
          Expanded(
            child: Text(
              Formatters.count(total, one, other),
              style: AppTextStyles.bodySmall.copyWith(
                color: AppColors.textTertiary,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Précédent',
            icon: const Icon(Icons.chevron_left, size: AppTheme.iconS),
            onPressed: hasPrev ? onPrev : null,
          ),
          Text('Page $page', style: AppTextStyles.bodyMedium),
          IconButton(
            tooltip: 'Suivant',
            icon: const Icon(Icons.chevron_right, size: AppTheme.iconS),
            onPressed: hasNext ? onNext : null,
          ),
        ],
      ),
    );
  }
}
