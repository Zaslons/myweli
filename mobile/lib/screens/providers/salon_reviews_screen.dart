import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/text_styles.dart';
import '../../core/utils/helpers.dart';
import '../../core/utils/salon_id.dart';
import '../../providers/provider_provider.dart';
import '../../providers/salon_reviews_controller.dart';
import '../../widgets/common/app_button.dart';
import '../../widgets/common/app_card.dart';
import '../../widgets/common/app_skeleton.dart';
import '../../widgets/common/brand_refresh.dart';
import '../../widgets/common/inline_feedback.dart';
import '../../widgets/common/salon_unavailable_view.dart';
import '../../widgets/common/screen_title.dart';
import '../../widgets/review/report_review_flow.dart';
import '../../widgets/review/review_summary_card.dart';
import '../../widgets/review/review_tile.dart';

/// Every review of one salon — `/provider/:id/avis`, pushed from the salon
/// page's « Voir les N avis » (docs/design/salon-team-and-reviews.md §2.5,
/// decision 279): the whole salon's summary, then the reviews newest first,
/// 20 at a time, « Afficher plus d’avis » at the end, and « Réserver » at the
/// bottom, always — whoever reads the reviews is deciding.
///
/// A client route only: MyWeli Pro's router has none, and the « Aperçu » never
/// shows the button that opens it (§2.3).
class SalonReviewsScreen extends StatefulWidget {
  const SalonReviewsScreen({
    super.key,
    required this.providerId,
    this.controller,
  });

  final SalonId providerId;

  /// For tests; the screen makes its own otherwise, and disposes only that.
  final SalonReviewsController? controller;

  @override
  State<SalonReviewsScreen> createState() => _SalonReviewsScreenState();
}

class _SalonReviewsScreenState extends State<SalonReviewsScreen> {
  late final SalonReviewsController _reviews =
      widget.controller ?? SalonReviewsController(salonId: widget.providerId);

  /// The salon's name and figures, COPIED when the screen opens, if the
  /// shared slot then holds this salon (§5). Never read again: « Réserver »
  /// opens the hub, whose failed read writes `null` into the slot
  /// (`ProviderProvider.loadProviderById`), and this screen would lose them.
  String? _salonName;
  double? _salonRating;
  int? _salonReviewCount;

  /// The later pages already announced (§2.5).
  int _announced = 0;

  @override
  void initState() {
    super.initState();
    final slot = context.read<ProviderProvider>().selectedProvider;
    if (slot != null && slot.id == widget.providerId) {
      _salonName = slot.name;
      _salonRating = slot.rating;
      _salonReviewCount = slot.reviewCount;
    }
    _reviews.addListener(_announceMore);
  }

  @override
  void dispose() {
    _reviews.removeListener(_announceMore);
    if (widget.controller == null) _reviews.dispose();
    super.dispose();
  }

  /// « 20 avis de plus, 40 sur 63 » once a later page has landed — new in the
  /// app; the sentence is the website's (`RechercheClient.tsx`).
  void _announceMore() {
    if (!mounted || _reviews.morePages == _announced) return;
    _announced = _reviews.morePages;
    final added = _reviews.lastAdded ?? 0;
    final shown = _reviews.items?.length ?? 0;
    Helpers.announce(
      context,
      added > 0
          ? '$added avis de plus, $shown sur ${_reviews.total}'
          : 'Aucun avis de plus, $shown sur ${_reviews.total}',
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const ScreenTitle('Avis')),
      body: ListenableBuilder(listenable: _reviews, builder: _body),
      // Not for a salon that is gone, as the salon page shows no bar then
      // (the build's review #3).
      bottomNavigationBar: ListenableBuilder(
        listenable: _reviews,
        builder: (context, child) => _reviews.errorCode == 'not_found'
            ? const SizedBox.shrink()
            : child!,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppTheme.spacingM,
              AppTheme.spacingS,
              AppTheme.spacingM,
              AppTheme.spacingM,
            ),
            child: AppButton(
              text: 'Réserver',
              icon: Icons.calendar_today,
              onPressed: () =>
                  context.push('/booking?providerId=${widget.providerId}'),
            ),
          ),
        ),
      ),
    );
  }

  Widget _body(BuildContext context, Widget? _) {
    final items = _reviews.items;
    // The salon stopped being public (Decision C), even under a list already
    // read: its reviews are not shown any more.
    if (_reviews.errorCode == 'not_found') {
      return const SalonUnavailableView(errorCode: 'not_found');
    }
    if (items == null) {
      if (_reviews.isLoading || _reviews.error == null) {
        return const _ReviewsSkeleton();
      }
      return SalonUnavailableView(
        errorCode: _reviews.errorCode,
        message: _reviews.error,
        onRetry: _reviews.refresh,
      );
    }
    return BrandRefresh(
      onRefresh: _reviews.refresh,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(child: _header()),
          if (items.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(AppTheme.spacingM),
                child: Text(
                  'Pas encore d’avis.',
                  style: AppTextStyles.bodyMedium.copyWith(
                    color: AppColors.textTertiary,
                  ),
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppTheme.spacingM,
              ),
              sliver: SliverList.builder(
                itemCount: items.length,
                itemBuilder: (context, i) => Padding(
                  padding: const EdgeInsets.only(bottom: AppTheme.spacingM),
                  child: ReviewTile(
                    review: items[i],
                    onReport: () =>
                        reportReviewFlow(context, reviewId: items[i].id),
                  ),
                ),
              ),
            ),
          if (_footer() case final footer?)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                AppTheme.spacingM,
                0,
                AppTheme.spacingM,
                AppTheme.spacingM,
              ),
              sliver: SliverToBoxAdapter(child: footer),
            ),
        ],
      ),
    );
  }

  /// The salon's name, then its card: the server's summary (A5-api); with
  /// none, the salon's own figures and no bars (§2.5). No card at 0 reviews
  /// — never « ★ 0,0 · 0 avis » (`app_rating.dart`).
  Widget _header() {
    final summary = _reviews.summary;
    // One source (the build's review #9): the server's summary; without it,
    // the salon's own figures, both of them; with neither, the list's total.
    final count = summary?.count ?? _salonReviewCount ?? _reviews.total;
    final average = summary?.average ?? _salonRating;
    final name = _salonName;
    if (count == 0 && name == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.all(AppTheme.spacingM),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (name != null)
              Text(
                name,
                style: AppTextStyles.titleMedium.copyWith(
                  color: AppColors.textPrimary,
                ),
              ),
            if (name != null && count > 0)
              const SizedBox(height: AppTheme.spacingM),
            if (count > 0 && average != null)
              ReviewSummaryCard(
                average: average,
                count: count,
                countFor: summary == null
                    ? null
                    : (star) => summary.distribution[star] ?? 0,
              )
            else if (count > 0)
              Text(
                '$count avis',
                style: AppTextStyles.bodyMedium.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// §2.5 — decision 231's pattern: « Afficher plus d’avis » while more exist,
  /// a loader in its place while the next page is out, the failure and
  /// « Réessayer » there if it fails. What was read stays.
  Widget? _footer() {
    if (!_reviews.hasMore) return null;
    final moreError = _reviews.moreError;
    if (moreError != null && !_reviews.isLoadingMore) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const InlineFeedback('Impossible d’afficher la suite.'),
          const SizedBox(height: AppTheme.spacingS),
          AppButton(
            text: 'Réessayer',
            type: AppButtonType.secondary,
            onPressed: _reviews.canLoadMore ? _reviews.loadMore : null,
          ),
        ],
      );
    }
    return AppButton(
      text: 'Afficher plus d’avis',
      type: AppButtonType.secondary,
      isLoading: _reviews.isLoadingMore,
      onPressed: _reviews.canLoadMore ? _reviews.loadMore : null,
    );
  }
}

class _ReviewsSkeleton extends StatelessWidget {
  const _ReviewsSkeleton();

  @override
  Widget build(BuildContext context) {
    // ONE label for the whole loading state (SYSTEM §12.1; the build's
    // review #5): each list is its own skeleton, so the outer one excludes
    // theirs.
    return const SingleChildScrollView(
      child: AppSkeleton(
        child: Column(
          children: [
            SkeletonCardList(count: 1, lines: [0.4, 0.7, 0.55]),
            SkeletonCardList(count: 3, lead: SkeletonLead.avatar),
          ],
        ),
      ),
    );
  }
}
