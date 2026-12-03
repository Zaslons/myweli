import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/a11y/reduce_motion.dart';
import '../../../core/config/app_config.dart';
import '../../../core/constants/failure_messages.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/text_styles.dart';
import '../../../core/utils/salon_id.dart';
import '../../../providers/pro_auth_provider.dart';
import '../../../providers/pro_before_after_provider.dart';
import '../../../widgets/common/app_async_view.dart';
import '../../../widgets/common/app_button.dart';
import '../../../widgets/common/app_skeleton.dart';
import '../../../widgets/common/app_snack_bar.dart';
import '../../../widgets/common/confirm_dialog.dart';
import '../../../widgets/common/empty_state.dart';
import '../../../widgets/common/screen_title.dart';
import '../../../widgets/common/timed_cached_image.dart';
import '../../../widgets/provider/image_picker_sheet.dart';
import '../../../widgets/provider/mock_image_picker_sheet.dart';

/// Pro management of the salon's before/after pairs (FR-DISC-006). Add (two
/// uploads + optional caption), list, delete. Design: docs/design/provider-before-after.md.
class ProBeforeAfterScreen extends StatefulWidget {
  const ProBeforeAfterScreen({super.key});

  @override
  State<ProBeforeAfterScreen> createState() => _ProBeforeAfterScreenState();
}

class _ProBeforeAfterScreenState extends State<ProBeforeAfterScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final id = context.read<ProAuthProvider>().activeSalonId;
      if (id != null && id.isNotEmpty) {
        context.read<ProBeforeAfterProvider>().load(id);
      }
    });
  }

  Future<String?> _pick() async => AppConfig.useApiBackend
      ? showImagePicker(context)
      : showMockImagePicker(context);

  // What a write came to is said wherever the person who asked is by then, and
  // to nobody else (docs/design/pro-account-scope.md §13.2).

  Future<void> _addPair(SalonId providerId, ProBeforeAfterProvider p) async {
    final messenger = ScaffoldMessenger.of(context);
    final auth = context.read<ProAuthProvider>();
    final asked = auth.account;
    final before = await _pick();
    if (before == null || !mounted) return;
    final after = await _pick();
    if (after == null || !mounted) return;
    final caption = await _askCaption();
    if (!mounted) return;
    final ok = await p.addPair(
      providerId,
      beforeSource: before,
      afterSource: after,
      caption: caption,
    );
    if (!ok && !auth.someoneElseSince(asked)) {
      AppSnackBar.showOn(
        messenger,
        p.error ?? 'Échec de l’envoi',
        kind: SnackKind.error,
      );
    }
  }

  Future<String?> _askCaption() async {
    // Not destructive — a prompt, so `showInputDialog` rather than a confirm
    // (§15: the friction must match the damage; here there is none).
    return showInputDialog(
      context,
      title: 'Légende (optionnel)',
      confirmLabel: 'Ajouter',
      cancelLabel: 'Passer',
      field: const ConfirmField(
        hint: 'Ex. Tresses collées',
        isRequired: false,
        maxLength: 120,
        maxLines: 1,
      ),
    );
  }

  Future<void> _removePair(
    SalonId providerId,
    ProBeforeAfterProvider p,
    int index,
  ) async {
    // Read before the question, and found again after it: the list can change
    // under the dialog — see `pro_photos_screen.dart`.
    final removed = p.pairs[index];
    final confirmed = await showConfirmDialog(
      context,
      title: 'Supprimer cette paire ?',
      message: 'L’avant/après disparaîtra de votre galerie publique.',
      confirmLabel: 'Supprimer la paire',
    );
    if (!confirmed || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final auth = context.read<ProAuthProvider>();
    final asked = auth.account;
    final at = p.pairs.indexOf(removed);
    final ok = await p.removePair(providerId, at);
    if (auth.someoneElseSince(asked)) return;
    if (!ok) {
      AppSnackBar.showOn(
        messenger,
        p.error ?? 'Suppression impossible.',
        kind: SnackKind.error,
      );
      return;
    }
    AppSnackBar.showOn(
      messenger,
      'Avant/après supprimé',
      kind: SnackKind.success,
      action: SnackAction(
        label: 'Annuler',
        // The bar outlives this page — see `pro_photos_screen.dart`.
        onPressed: () async {
          if (auth.someoneElseSince(asked)) return;
          final restored = await p.restorePairAt(providerId, at, removed);
          if (!restored && !auth.someoneElseSince(asked)) {
            AppSnackBar.showOn(
              messenger,
              p.error ?? 'Restauration impossible.',
              kind: SnackKind.error,
            );
          }
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const ScreenTitle('Avant / Après')),
      body: Consumer2<ProAuthProvider, ProBeforeAfterProvider>(
        builder: (context, auth, p, _) {
          final providerId = auth.activeSalonId;
          if (providerId == null || providerId.isEmpty) {
            return const EmptyState(
              icon: Icons.storefront_outlined,
              title: 'Profil incomplet',
              description:
                  'Configurez votre profil pour gérer vos réalisations.',
            );
          }
          return AppAsyncView<ProBeforeAfterProvider>(
            isLoading: p.isLoading,
            error: p.loadFailed ? p.error ?? kGenericErrorMessage : null,
            // Only a settled read: its actions change what it shows.
            data: p.loaded && !p.isLoading && !p.loadFailed ? p : null,
            isEmpty: (_) => false,
            loading: const SkeletonGrid(crossAxisCount: 2, count: 4),
            empty: const SizedBox.shrink(),
            onRetry: () => p.load(providerId),
            builder: (context, pairs) => _pairs(pairs, providerId),
          );
        },
      ),
    );
  }

  Widget _pairs(ProBeforeAfterProvider p, SalonId providerId) {
    return ListView(
      padding: const EdgeInsets.all(AppTheme.spacingM),
      children: [
        Text(
          'Montrez vos plus belles transformations. Choisissez la photo '
          'avant puis la photo après ; les images sont optimisées '
          'automatiquement.',
          style: AppTextStyles.bodySmall.copyWith(
            color: AppColors.textTertiary,
          ),
        ),
        const SizedBox(height: AppTheme.spacingM),
        if (p.pairs.isEmpty && !p.isUploading)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppTheme.spacingXL),
            child: Text(
              'Aucune réalisation pour le moment.',
              textAlign: TextAlign.center,
              style: AppTextStyles.bodyMedium.copyWith(
                color: AppColors.textTertiary,
              ),
            ),
          ),
        for (var i = 0; i < p.pairs.length; i++)
          _PairCard(
            before: p.pairs[i].before,
            after: p.pairs[i].after,
            caption: p.pairs[i].caption,
            onRemove: () => _removePair(providerId, p, i),
          ),
        if (p.isUploading)
          Padding(
            padding: const EdgeInsets.all(AppTheme.spacingM),
            child: Row(
              children: [
                SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 3,
                    // A track, because the arc at 0 % draws NOTHING:
                    // `progress_indicator.dart:673` sweeps `value * _sweep`
                    // and `:1130` leaves `trackColor` null unless one is
                    // given. Under reduced motion this box holds still at 0,
                    // so "a still arc" had to become true rather than stay
                    // a comment about an empty rectangle.
                    backgroundColor: AppColors.border,
                    // §9/A8: the null fallback is an INDETERMINATE
                    // spinner, and `repeat()` is exactly what the
                    // framework scale cannot reach. Under the flag it
                    // holds a still 0 % arc — and the « Envoi… 0 % »
                    // beside it already carries what the spin was saying.
                    value: p.uploadProgress == 0 && !reduceMotionOf(context)
                        ? null
                        : p.uploadProgress,
                  ),
                ),
                const SizedBox(width: AppTheme.spacingM),
                Text(
                  'Envoi… ${(p.uploadProgress * 100).round()}%',
                  style: AppTextStyles.bodySmall.copyWith(
                    color: AppColors.textTertiary,
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: AppTheme.spacingM),
        AppButton(
          text: 'Ajouter une paire',
          onPressed: p.isUploading ? null : () => _addPair(providerId, p),
        ),
      ],
    );
  }
}

class _PairCard extends StatelessWidget {
  const _PairCard({
    required this.before,
    required this.after,
    required this.caption,
    required this.onRemove,
  });

  final String before;
  final String after;
  final String? caption;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: AppTheme.spacingM),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: _labelled('Avant', before, true)),
              Expanded(child: _labelled('Après', after, false)),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppTheme.spacingM,
              AppTheme.spacingS,
              AppTheme.spacingS,
              AppTheme.spacingS,
            ),
            child: Row(
              children: [
                // No caption, no line — « — » read as a placeholder nobody
                // chose (pro-screenshot-shoot-fixes.md §1.7). The Expanded
                // stays so « Supprimer » keeps its place on the right.
                Expanded(
                  child: caption == null || caption!.isEmpty
                      ? const SizedBox.shrink()
                      : Text(
                          caption!,
                          style: AppTextStyles.bodySmall.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                ),
                TextButton.icon(
                  onPressed: onRemove,
                  style: TextButton.styleFrom(foregroundColor: AppColors.error),
                  icon: const Icon(Icons.delete_outline, size: AppTheme.iconS),
                  label: const Text('Supprimer'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _labelled(String label, String url, bool left) {
    return Stack(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.only(
            topLeft: Radius.circular(left ? AppTheme.radiusMedium : 0),
            topRight: Radius.circular(left ? 0 : AppTheme.radiusMedium),
          ),
          child: AspectRatio(
            aspectRatio: 1,
            child: TimedCachedImage(imageUrl: url, fit: BoxFit.cover),
          ),
        ),
        Positioned(
          top: 6,
          left: 6,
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
              label,
              style: AppTextStyles.labelSmall.copyWith(color: Colors.white),
            ),
          ),
        ),
      ],
    );
  }
}
