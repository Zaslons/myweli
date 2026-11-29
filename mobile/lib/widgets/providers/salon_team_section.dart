import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/text_styles.dart';
import '../../core/utils/booking_capability.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/timeout_cache_manager.dart';
import '../../models/artist.dart';
import '../../models/service.dart';
import '../common/app_button.dart';
import '../common/app_rating.dart';

/// Up to this many team members are all shown; from one more, the first
/// [kTeamShownBeforeMore] and « Voir toute l’équipe (N) »
/// (docs/design/salon-team-and-reviews.md §2.2): no button that hides one.
const int kTeamShownWhole = 6;
const int kTeamShownBeforeMore = 5;

/// Above this text scale a row puts « Réserver » under the name rather than
/// squeezing the name beside it (§2.9). A TEXT-SCALE branch, as the salon
/// page's bar.
const double kTeamRowStacksAbove = 1.3;

/// The avatar's diameter (§2.2): a layout dimension, like the cover's logo.
const double _avatarSize = 48;

/// « Équipe » on the salon page (§2.2, decision 277): who works there, each
/// person leading to the booking hub with them chosen.
///
/// [onBook] null = no row is a button: the owner's « Aperçu », where booking
/// is off, as its disabled bar. A person who does no active service is never
/// a button either ([artistDoesAnyService]).
class SalonTeamSection extends StatefulWidget {
  const SalonTeamSection({
    super.key,
    required this.artists,
    required this.services,
    this.onBook,
  });

  /// In the salon's own order (`artists[]`, as Pro keeps it).
  final List<Artist> artists;

  /// The salon's ACTIVE services (`Provider.activeServices`).
  final List<Service> services;
  final void Function(Artist artist)? onBook;

  @override
  State<SalonTeamSection> createState() => _SalonTeamSectionState();
}

class _SalonTeamSectionState extends State<SalonTeamSection> {
  bool _expanded = false;

  /// The first person the expansion reveals takes the focus (§2.2), so a
  /// keyboard or screen-reader user carries on where the new rows start.
  final FocusNode _firstRevealed = FocusNode(
    debugLabel: 'team: first revealed',
  );

  @override
  void dispose() {
    _firstRevealed.dispose();
    super.dispose();
  }

  void _expand() {
    setState(() => _expanded = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _firstRevealed.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    final artists = widget.artists;
    final folds = artists.length > kTeamShownWhole && !_expanded;
    final shown = folds ? artists.take(kTeamShownBeforeMore).toList() : artists;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < shown.length; i++)
          TeamMemberRow(
            artist: shown[i],
            focusNode: _expanded && i == kTeamShownBeforeMore
                ? _firstRevealed
                : null,
            onBook:
                widget.onBook == null ||
                    !artistDoesAnyService(widget.services, shown[i].id)
                ? null
                : () => widget.onBook!(shown[i]),
          ),
        if (folds) ...[
          const SizedBox(height: AppTheme.spacingS),
          AppButton(
            text: 'Voir toute l’équipe (${artists.length})',
            type: AppButtonType.secondary,
            onPressed: _expand,
          ),
        ],
      ],
    );
  }
}

/// One person of « Équipe » (§2.2): photo or initial, name, specialty, their
/// rating from one review, and « Réserver » when [onBook] is set — the whole
/// row is then the button.
class TeamMemberRow extends StatelessWidget {
  const TeamMemberRow({
    super.key,
    required this.artist,
    this.onBook,
    this.focusNode,
  });

  final Artist artist;
  final VoidCallback? onBook;
  final FocusNode? focusNode;

  String? get _specialization {
    final s = artist.specialization?.trim();
    return s == null || s.isEmpty ? null : s;
  }

  int get _reviewCount => artist.reviewCount ?? 0;

  /// What a screen reader says (§2.9): « Réserver avec Awa Koné, Coiffeuse,
  /// note 4,8 sur 5, 12 avis ». The photo is decoration.
  String get semanticsLabel => [
    if (onBook != null) 'Réserver avec ${artist.name}' else artist.name,
    ?_specialization,
    if (_reviewCount > 0)
      'note ${Formatters.formatRating(artist.rating ?? 0)} sur 5, '
          '$_reviewCount avis',
  ].join(', ');

  @override
  Widget build(BuildContext context) {
    final stacked =
        MediaQuery.textScalerOf(context).scale(1) > kTeamRowStacksAbove;
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          artist.name,
          style: AppTextStyles.titleSmall.copyWith(
            color: AppColors.textPrimary,
          ),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        if (_specialization != null) ...[
          const SizedBox(height: AppTheme.spacingXS),
          Text(
            _specialization!,
            style: AppTextStyles.bodySmall.copyWith(
              color: AppColors.textSecondary,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
        // Only from one review: at 0 the salon's « Nouveau » would call a
        // ten-year stylist new (§2.2).
        if (_reviewCount > 0) ...[
          const SizedBox(height: AppTheme.spacingXS),
          AppRating(
            rating: artist.rating ?? 0,
            reviewCount: _reviewCount,
            size: AppRatingSize.compact,
          ),
        ],
      ],
    );
    final action = Text(
      'Réserver',
      style: AppTextStyles.labelLarge.copyWith(color: AppColors.textPrimary),
    );
    final row = Row(
      children: [
        _Avatar(artist: artist),
        const SizedBox(width: AppTheme.spacingSM),
        Expanded(child: details),
        if (onBook != null && !stacked) ...[
          const SizedBox(width: AppTheme.spacingS),
          action,
        ],
      ],
    );
    final body = onBook != null && stacked
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              row,
              const SizedBox(height: AppTheme.spacingXS),
              Align(alignment: Alignment.centerRight, child: action),
            ],
          )
        : row;
    // One node: the label, the button flag and the InkWell's tap and focus,
    // merged. The parts below are excluded — the label already says them.
    final button = MergeSemantics(
      child: Semantics(
        button: onBook != null,
        child: InkWell(
          onTap: onBook,
          focusNode: onBook == null ? null : focusNode,
          borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: 48,
            ), // §13.2 touch target
            child: Semantics(
              label: semanticsLabel,
              excludeSemantics: true,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: AppTheme.spacingS,
                ),
                child: body,
              ),
            ),
          ),
        ),
      ),
    );
    // A row that cannot book still takes the focus it is handed: the
    // expansion moves the focus to the sixth person, and focus sent to a
    // disabled `InkWell` goes nowhere (the build's review #6).
    if (onBook == null && focusNode != null) {
      return Focus(focusNode: focusNode, child: button);
    }
    return button;
  }
}

/// The photo, cropped to a circle, or — with none, or one that fails — the
/// name's first letter on `surfaceVariant`, as `ReviewTile` draws a reviewer.
/// Through the app's image cache and transport, like every other photo.
class _Avatar extends StatelessWidget {
  const _Avatar({required this.artist});

  final Artist artist;

  @override
  Widget build(BuildContext context) {
    final initial = Container(
      width: _avatarSize,
      height: _avatarSize,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        color: AppColors.surfaceVariant,
        shape: BoxShape.circle,
      ),
      child: Text(
        artist.name.trim().isEmpty
            ? '?'
            : artist.name.trim().characters.first.toUpperCase(),
        style: AppTextStyles.titleMedium.copyWith(
          color: AppColors.textSecondary,
        ),
      ),
    );
    final url = artist.imageUrl;
    if (url == null || url.isEmpty) return initial;
    return ClipOval(
      child: CachedNetworkImage(
        imageUrl: url,
        cacheManager: TimeoutCacheManager.images,
        width: _avatarSize,
        height: _avatarSize,
        fit: BoxFit.cover,
        placeholder: (_, _) => initial,
        errorWidget: (_, _, _) => initial,
      ),
    );
  }
}
