import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/a11y/reduce_motion.dart';
import '../../../core/config/app_config.dart';
import '../../../core/constants/failure_messages.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/text_styles.dart';
import '../../../core/utils/gallery_batch.dart';
import '../../../core/utils/salon_id.dart';
import '../../../providers/pro_auth_provider.dart';
import '../../../providers/pro_gallery_provider.dart';
import '../../../widgets/common/app_async_view.dart';
import '../../../widgets/common/app_skeleton.dart';
import '../../../widgets/common/app_snack_bar.dart';
import '../../../widgets/common/confirm_dialog.dart';
import '../../../widgets/common/empty_state.dart';
import '../../../widgets/common/screen_title.dart';
import '../../../widgets/common/timed_cached_image.dart';
import '../../../widgets/provider/image_picker_sheet.dart';
import '../../../widgets/provider/mock_image_picker_sheet.dart';

class ProPhotosScreen extends StatefulWidget {
  const ProPhotosScreen({super.key});

  @override
  State<ProPhotosScreen> createState() => _ProPhotosScreenState();
}

class _ProPhotosScreenState extends State<ProPhotosScreen> {
  /// Held for [dispose]: leaving the screen stops a pick of several before
  /// its next photo (gallery-multi-select.md §2.3) — `context.read` is not
  /// safe once the element is deactivated.
  ProGalleryProvider? _galleryForDispose;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _galleryForDispose = context.read<ProGalleryProvider>();
  }

  @override
  void dispose() {
    _galleryForDispose?.stopBatch();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final id = context.read<ProAuthProvider>().activeSalonId;
      if (id != null && id.isNotEmpty) {
        context.read<ProGalleryProvider>().load(id);
      }
    });
  }

  // What a write came to is said wherever the person who asked is by then, and
  // to nobody else (docs/design/pro-account-scope.md §13.2).

  Future<void> _addPhoto(SalonId providerId, ProGalleryProvider gallery) async {
    final messenger = ScaffoldMessenger.of(context);
    final auth = context.read<ProAuthProvider>();
    final asked = auth.account;
    // Real camera/gallery picker against the backend; the sample-image sheet
    // in demo (mock) mode so previews still render without a device file.
    final String? source;
    if (AppConfig.useApiBackend) {
      // « Galerie » takes several at once (gallery-multi-select.md); the
      // camera still one.
      final sources = await showImagesPicker(
        context,
        limit: kMaxGalleryPhotos - gallery.photos.length,
      );
      if (sources.isEmpty) return;
      if (sources.length > 1) {
        final r = await gallery.addPhotos(providerId, sources);
        if (r.stopped) return; // the screen was left, or the salon changed
        if (r.total == 1 && r.added == 0) {
          AppSnackBar.showOn(
            messenger,
            gallery.error ?? 'Échec de l’envoi',
            kind: SnackKind.error,
          );
          return;
        }
        final summary = gallerySummary(
          total: r.total,
          added: r.added,
          dropped: r.dropped,
        );
        if (summary != null) {
          AppSnackBar.showOn(
            messenger,
            summary.message,
            kind: summary.isError
                ? SnackKind.error
                : r.total > 1
                ? SnackKind.success
                : SnackKind.info,
          );
        }
        return;
      }
      source = sources.single;
    } else {
      source = await showMockImagePicker(context);
    }
    if (source == null) return;
    final ok = await gallery.addPhoto(providerId, source);
    if (!ok && !auth.someoneElseSince(asked)) {
      AppSnackBar.showOn(
        messenger,
        gallery.error ?? 'Échec de l’envoi',
        kind: SnackKind.error,
      );
    }
  }

  Future<void> _removePhoto(
    SalonId providerId,
    ProGalleryProvider gallery,
    int index,
  ) async {
    // The removed photo and WHERE it was — undo re-inserts it into whatever
    // the gallery looks like when « Annuler » is tapped, so an upload or a
    // reorder during the 10s window survives (the review's catch). Read before
    // the question, and found again after it: the list can change under the
    // dialog (an earlier deletion lands, the salon changes).
    final removed = gallery.photos[index];
    final confirmed = await showConfirmDialog(
      context,
      title: 'Supprimer cette photo ?',
      message: 'Elle disparaîtra de votre galerie publique.',
      confirmLabel: 'Supprimer la photo',
    );
    if (!confirmed || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final auth = context.read<ProAuthProvider>();
    final asked = auth.account;
    final at = gallery.photos.indexOf(removed);
    final ok = await gallery.removePhoto(providerId, at);
    if (auth.someoneElseSince(asked)) return;
    if (!ok) {
      AppSnackBar.showOn(
        messenger,
        gallery.error ?? 'Suppression impossible.',
        kind: SnackKind.error,
      );
      return;
    }
    // Before A6 the photo simply disappeared: no confirmation, nothing
    // announced, no way back. The snackbar IS the only route back, so it
    // carries §15's 10s.
    AppSnackBar.showOn(
      messenger,
      'Photo supprimée',
      kind: SnackKind.success,
      action: SnackAction(
        label: 'Annuler',
        // A failed undo used to be silent — the Future was discarded.
        //
        // The bar outlives this page, the salon and the session: the next
        // person's tap does nothing, and the store refuses a gallery it does
        // not hold.
        onPressed: () async {
          if (auth.someoneElseSince(asked)) return;
          final restored = await gallery.restorePhotoAt(
            providerId,
            at,
            removed,
          );
          if (!restored && !auth.someoneElseSince(asked)) {
            AppSnackBar.showOn(
              messenger,
              gallery.error ?? 'Restauration impossible.',
              kind: SnackKind.error,
            );
          }
        },
      ),
    );
  }

  Future<void> _setCover(
    SalonId providerId,
    ProGalleryProvider gallery,
    int index,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final auth = context.read<ProAuthProvider>();
    final asked = auth.account;
    final ok = await gallery.setCover(providerId, index);
    // Unlike the arrows (which discard their future), a failed promotion says
    // so — nothing on the tile moves, so silence would read as a dead tap.
    if (!ok && !auth.someoneElseSince(asked)) {
      AppSnackBar.showOn(
        messenger,
        gallery.error ?? 'Échec du déplacement',
        kind: SnackKind.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const ScreenTitle('Photos du salon')),
      body: Consumer2<ProAuthProvider, ProGalleryProvider>(
        builder: (context, auth, gallery, _) {
          final providerId = auth.activeSalonId;
          if (providerId == null || providerId.isEmpty) {
            return const EmptyState(
              icon: Icons.storefront_outlined,
              title: 'Profil incomplet',
              description: 'Configurez votre profil pour gérer vos photos.',
            );
          }
          return AppAsyncView<ProGalleryProvider>(
            isLoading: gallery.isLoading,
            error: gallery.loadFailed
                ? gallery.error ?? kGenericErrorMessage
                : null,
            // Only a settled read: its actions change what it shows.
            data: gallery.loaded && !gallery.isLoading && !gallery.loadFailed
                ? gallery
                : null,
            isEmpty: (_) => false,
            loading: const SkeletonGrid(),
            empty: const SizedBox.shrink(),
            onRetry: () => gallery.load(providerId),
            builder: (context, g) => _gallery(g, providerId),
          );
        },
      ),
    );
  }

  Widget _gallery(ProGalleryProvider gallery, SalonId providerId) {
    return ListView(
      padding: const EdgeInsets.all(AppTheme.spacingM),
      children: [
        Text(
          'Ajoutez au moins 3 photos de qualité. La première sert de '
          'couverture. Les images sont optimisées automatiquement.',
          style: AppTextStyles.bodySmall.copyWith(
            color: AppColors.textTertiary,
          ),
        ),
        const SizedBox(height: AppTheme.spacingM),
        GridView.count(
          crossAxisCount: 3,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: AppTheme.spacingSM,
          crossAxisSpacing: AppTheme.spacingSM,
          children: [
            for (var i = 0; i < gallery.photos.length; i++)
              _PhotoTile(
                url: gallery.photos[i],
                isCover: i == 0,
                onRemove: () => _removePhoto(providerId, gallery, i),
                // gallery-set-cover.md: one gesture instead of i arrow
                // taps. No success snackbar — the « Couverture » badge
                // jumps onto this very tile.
                onSetCover: i > 0
                    ? () => _setCover(providerId, gallery, i)
                    : null,
                // Audit 3.6: reorder — the first photo is the cover.
                onMoveLeft: i > 0
                    ? () => gallery.movePhoto(providerId, i, -1)
                    : null,
                onMoveRight: i < gallery.photos.length - 1
                    ? () => gallery.movePhoto(providerId, i, 1)
                    : null,
              ),
            if (gallery.isUploading)
              _UploadingTile(
                progress: gallery.uploadProgress,
                at: gallery.batchAt,
                of: gallery.batchOf,
              ),
            // At the server's cap the tile goes: a 21st photo was refused
            // AFTER its upload (gallery-multi-select.md §2.3).
            if (gallery.photos.length < kMaxGalleryPhotos)
              _AddTile(
                onTap: gallery.isUploading
                    ? null
                    : () => _addPhoto(providerId, gallery),
              ),
          ],
        ),
      ],
    );
  }
}

class _PhotoTile extends StatelessWidget {
  final String url;
  final bool isCover;
  final VoidCallback onRemove;
  final VoidCallback? onSetCover;
  final VoidCallback? onMoveLeft;
  final VoidCallback? onMoveRight;

  const _PhotoTile({
    required this.url,
    required this.isCover,
    required this.onRemove,
    this.onSetCover,
    this.onMoveLeft,
    this.onMoveRight,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
          child: TimedCachedImage(imageUrl: url, fit: BoxFit.cover),
        ),
        // The ✕'s mirror twin at the free corner: top-left is the only spot
        // the tile has left (✕ top-right, arrows bottom, badge bottom-left on
        // the cover only — and this control renders only OFF the cover).
        if (onSetCover != null)
          Positioned(
            top: 4,
            left: 4,
            child: Semantics(
              button: true,
              label: 'Définir comme photo principale',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onSetCover,
                child: SizedBox(
                  width: 48,
                  height: 48,
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: Container(
                      padding: const EdgeInsets.all(AppTheme.spacingXS),
                      decoration: const BoxDecoration(
                        color: Colors.black54,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.star_outline,
                        size: AppTheme.iconXS,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        Positioned(
          top: 4,
          right: 4,
          child: Semantics(
            button: true,
            label: 'Supprimer la photo',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onRemove,
              child: SizedBox(
                // §13.2 48 hit area; Align keeps the × at the (4,4) corner, the
                // transparent box leaves the photo visible.
                width: 48,
                height: 48,
                child: Align(
                  alignment: Alignment.topRight,
                  child: Container(
                    padding: const EdgeInsets.all(AppTheme.spacingXS),
                    decoration: const BoxDecoration(
                      color: Colors.black54,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.close,
                      size: AppTheme.iconXS,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        // Reorder arrows as a full-width bottom bar split into two ≥48 halves
        // (§13.2): two 48px targets can't sit side-by-side in a ~90-112px grid
        // tile, and a bottom-left/bottom-right split reads more clearly than a
        // clustered pair. Each half fills its side; the visible circle centres.
        Positioned(
          bottom: 0,
          left: 0,
          right: 0,
          child: Row(
            children: [
              Expanded(
                child: onMoveLeft != null
                    ? _ArrowButton(
                        icon: Icons.chevron_left,
                        semanticLabel: 'Déplacer vers la gauche',
                        onTap: onMoveLeft!,
                      )
                    : const SizedBox.shrink(),
              ),
              Expanded(
                child: onMoveRight != null
                    ? _ArrowButton(
                        icon: Icons.chevron_right,
                        semanticLabel: 'Déplacer vers la droite',
                        onTap: onMoveRight!,
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ),
        if (isCover)
          Positioned(
            bottom: 4,
            left: 4,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppTheme.spacingS,
                vertical: AppTheme.spacingXS,
              ),
              decoration: BoxDecoration(
                color: Colors.black54,
                borderRadius: BorderRadius.circular(AppTheme.radiusPill),
              ),
              child: Text(
                'Couverture',
                style: AppTextStyles.labelSmall.copyWith(color: Colors.white),
              ),
            ),
          ),
      ],
    );
  }
}

class _UploadingTile extends StatelessWidget {
  final double progress;

  /// Which photo of a pick of several — « Envoi 2 sur 5… »; [of] is 0 for one.
  final int at;
  final int of;

  const _UploadingTile({required this.progress, this.at = 0, this.of = 0});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            width: 28,
            height: 28,
            child: CircularProgressIndicator(
              strokeWidth: 3,
              // A track, because the arc at 0 % draws NOTHING:
              // `progress_indicator.dart:673` sweeps `value * _sweep`
              // and `:1130` leaves `trackColor` null unless one is
              // given. Under reduced motion this box holds still at 0,
              // so "a still arc" had to become true rather than stay
              // a comment about an empty rectangle.
              backgroundColor: AppColors.border,
              // §9/A8: the null fallback is an INDETERMINATE spinner, and
              // `repeat()` is exactly what the framework scale cannot reach.
              // Under the flag it holds a still 0 % arc — and the
              // « Envoi… 0 % » below already carries what the spin was saying.
              value: progress == 0 && !reduceMotionOf(context)
                  ? null
                  : progress,
            ),
          ),
          const SizedBox(height: AppTheme.spacingS),
          Text(
            of > 1
                ? 'Envoi $at sur $of… ${(progress * 100).round()}%'
                : 'Envoi… ${(progress * 100).round()}%',
            style: AppTextStyles.labelSmall.copyWith(
              color: AppColors.textTertiary,
            ),
          ),
        ],
      ),
    );
  }
}

class _AddTile extends StatelessWidget {
  final VoidCallback? onTap;

  const _AddTile({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: DottedBorderBox(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.add_a_photo_outlined,
              color: AppColors.textSecondary,
              size: AppTheme.iconM,
            ),
            const SizedBox(height: AppTheme.spacingXS),
            Text(
              'Ajouter',
              style: AppTextStyles.labelSmall.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class DottedBorderBox extends StatelessWidget {
  final Widget child;

  const DottedBorderBox({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
        border: Border.all(color: AppColors.borderStrong),
      ),
      child: child,
    );
  }
}

class _ArrowButton extends StatelessWidget {
  final IconData icon;
  final String semanticLabel;
  final VoidCallback onTap;

  const _ArrowButton({
    required this.icon,
    required this.semanticLabel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        // §13.2 touch target ≥48 tall; width comes from the Expanded half. The
        // box is transparent — only the 24px circle paints.
        height: 48,
        child: Center(
          child: Container(
            padding: const EdgeInsets.all(AppTheme.spacingXS),
            decoration: const BoxDecoration(
              color: Colors.black54,
              shape: BoxShape.circle,
            ),
            child: Icon(
              icon,
              size: AppTheme.iconXS,
              color: Colors.white,
              semanticLabel: semanticLabel,
            ),
          ),
        ),
      ),
    );
  }
}
