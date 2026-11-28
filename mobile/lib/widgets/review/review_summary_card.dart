import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/text_styles.dart';
import '../../core/utils/formatters.dart';

/// Above this text scale the bars go under the average instead of beside it
/// (docs/design/salon-team-and-reviews.md §2.9): beside it at 200 % they have
/// a sliver of the width left, and a histogram whose bars carry no length is a
/// column of numbers. A TEXT-SCALE branch, as the salon page's bar
/// (`provider_detail_screen.dart`), not a width breakpoint.
const double kReviewSummaryStacksAbove = 1.3;

/// The « Avis » card's contents: the average, the count and the 5 → 1 bars —
/// MyWeli Pro's « Avis » (`ReviewsScreen`) and the client's reviews screen
/// (`SalonReviewsScreen`) draw the same card (§5). Taken out of Pro's screen
/// with its A11 C5 fixes: the bars flex, the numbers keep their width.
///
/// Its parent gives it the card (`AppCard`) and the padding, as Pro's screen
/// always did, so Pro renders exactly as before at 1×.
///
/// [countFor] null = no bars: a client app talking to a server before A5-api
/// has the average and the count from the salon, and no split — bars drawn from
/// one loaded page would describe the page (§2.5). Pro always passes one (its
/// `reviewCard` falls back to counting the loaded reviews).
class ReviewSummaryCard extends StatelessWidget {
  const ReviewSummaryCard({
    super.key,
    required this.average,
    required this.count,
    this.countFor,
  });

  final double average;
  final int count;
  final int Function(int star)? countFor;

  @override
  Widget build(BuildContext context) {
    final head = Semantics(
      label:
          'Note moyenne ${Formatters.formatRating(average)} sur 5, $count avis',
      excludeSemantics: true,
      // Its own node, so a screen reader steps through the average, then each
      // bar, rather than hearing the whole card as one block.
      container: true,
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const Icon(
                Icons.star,
                size: AppTheme.iconL,
                color: AppColors.starRating,
              ),
              const SizedBox(width: AppTheme.spacingS),
              Text(
                Formatters.formatRating(average),
                style: AppTextStyles.headlineMedium.copyWith(
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppTheme.spacingXS),
          Text(
            '$count avis',
            style: AppTextStyles.bodySmall.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
    final countFor = this.countFor;
    if (countFor == null) {
      return Row(children: [head]);
    }
    final bars = Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: List.generate(5, (index) {
        final rating = 5 - index;
        final n = countFor(rating);
        final percentage = count == 0 ? 0.0 : n / count;
        return Semantics(
          label: '$rating étoile${rating > 1 ? 's' : ''} : $n avis',
          excludeSemantics: true,
          // Its own node, so a screen reader steps through the average, then each
          // bar, rather than hearing the whole card as one block.
          container: true,
          child: Padding(
            padding: const EdgeInsets.only(bottom: AppTheme.spacingXS),
            child: Row(
              children: [
                Text(
                  '$rating',
                  style: AppTextStyles.bodySmall.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(width: AppTheme.spacingXS),
                const Icon(
                  Icons.star,
                  size: AppTheme.iconXS,
                  color: AppColors.starRating,
                ),
                const SizedBox(width: AppTheme.spacingS),
                // A11 C5: the bar flexes, the numbers keep their intrinsic
                // width; the `ClipRRect` + `minHeight` are the other three
                // bars' (pro-revenue-analytics.md §9.2).
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
                    child: LinearProgressIndicator(
                      value: percentage,
                      minHeight: AppTheme.spacingS,
                      backgroundColor: AppColors.surface,
                      valueColor: const AlwaysStoppedAnimation<Color>(
                        AppColors.gold,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: AppTheme.spacingS),
                Text(
                  '$n',
                  style: AppTextStyles.bodySmall.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        );
      }),
    );
    if (MediaQuery.textScalerOf(context).scale(1) > kReviewSummaryStacksAbove) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          head,
          const SizedBox(height: AppTheme.spacingM),
          bars,
        ],
      );
    }
    return Row(
      children: [
        head,
        const SizedBox(width: AppTheme.spacingM),
        // `Expanded`, not a `Spacer` before a hugging Column: the bars inside
        // are flexed, so this side needs a definite width to divide.
        Expanded(child: bars),
      ],
    );
  }
}
