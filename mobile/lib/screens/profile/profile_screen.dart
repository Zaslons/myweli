import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/auth/open_sign_in.dart';
import '../../core/config/app_config.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/text_styles.dart';
import '../../core/utils/external_link.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/common/app_button.dart';
import '../../widgets/common/app_snack_bar.dart';
import '../../widgets/common/confirm_dialog.dart';
import '../../widgets/common/screen_title.dart';
import '../../widgets/common/settings_tile.dart';
import '../../widgets/common/timed_cached_image.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const ScreenTitle('Profil')),
      body: Consumer<AuthProvider>(
        builder: (context, authProvider, _) {
          final user = authProvider.user;

          return SingleChildScrollView(
            padding: const EdgeInsets.all(AppTheme.spacingL),
            child: Column(
              children: [
                const SizedBox(height: AppTheme.spacingL),
                // Avatar
                CircleAvatar(
                  radius: 40,
                  backgroundColor: AppColors.surface,
                  child: user?.avatarUrl == null
                      ? const Icon(
                          Icons.person,
                          size: AppTheme.iconL,
                          color: AppColors.textTertiary,
                        )
                      : ClipOval(
                          child: TimedCachedImage(
                            imageUrl: user!.avatarUrl!,
                            width: 80,
                            height: 80,
                            fit: BoxFit.cover,
                          ),
                        ),
                ),
                const SizedBox(height: AppTheme.spacingM),
                // Name
                Text(
                  user?.name ?? 'Utilisateur',
                  style: AppTextStyles.headlineMedium,
                ),
                const SizedBox(height: AppTheme.spacingS),
                // Phone
                Text(
                  user?.phoneNumber ?? '',
                  style: AppTextStyles.bodyMedium.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: AppTheme.spacingXL),
                // Settings List
                SettingsTile(
                  icon: Icons.edit,
                  title: 'Modifier le profil',
                  onTap: () async {
                    if (user == null) {
                      // Sign in over Profil, then on to the edit screen
                      // (consumer-signin-push.md §2.4).
                      final signedIn = await openSignIn(
                        GoRouter.of(context),
                        reason: SignInReason.profile,
                      );
                      if (!signedIn || !context.mounted) return;
                    }
                    await context.push('/profile/edit');
                  },
                ),
                if (user != null)
                  SettingsTile(
                    icon: Icons.favorite,
                    // « Mes favoris » alone read as a list; it opens the map,
                    // which IS the favourites view (FR-FAV-001). The home
                    // screen's own section already spells this out with
                    // « Voir la carte » — this tile now does too.
                    title: 'Mes favoris sur la carte',
                    onTap: () {
                      context.push('/carte');
                    },
                  ),
                if (user != null)
                  SettingsTile(
                    icon: Icons.notifications,
                    title: 'Préférences de notification',
                    onTap: () => context.push('/profile/notifications'),
                  ),
                // No « Langue » row: the app is French only
                // (CFBundleLocalizations = [fr]), and the row answered
                // « Fonctionnalité à venir », placeholder content for App
                // Review 2.1 (docs/design/consumer-app-truth.md §2.3).
                SettingsTile(
                  icon: Icons.help_outline,
                  title: 'Aide & Support',
                  // **This tile has never worked.** It opened WhatsApp with
                  // `AppConfig.supportWhatsApp`, which has no default and is
                  // passed by no build — so every artifact ever shipped showed
                  // « Contact bientôt disponible. » here, while the mentions
                  // légales told the public this was the contact of record.
                  //
                  // A page instead of a `wa.me` link: the number waits on
                  // company registration, and /support can gain a channel
                  // without an app release.
                  onTap: () => openExternalUrl(context, AppConfig.supportUrl),
                ),
                SettingsTile(
                  icon: Icons.info_outline,
                  title: 'À propos',
                  // L1: it rendered a chevron it did not honour since PR-0 —
                  // `onTap` was simply absent — and printed the version as a
                  // literal beside `AppConstants.appVersion`. Now it opens the
                  // legal surface, which is what a store reviewer taps it for.
                  onTap: () => context.push('/a-propos'),
                ),
                if (user != null) ...[
                  SettingsTile(
                    icon: Icons.download_outlined,
                    title: 'Exporter mes données',
                    onTap: () => context.push('/profile/data'),
                  ),
                  SettingsTile(
                    icon: Icons.delete_outline,
                    title: 'Supprimer mon compte',
                    danger: true,
                    isLoading: authProvider.isDeletingAccount,
                    onTap: () => _handleDelete(context, authProvider),
                  ),
                ],
                const SizedBox(height: AppTheme.spacingXL),
                // Logout Button (only show if authenticated)
                if (user != null)
                  AppButton(
                    text: 'Déconnexion',
                    type: AppButtonType.secondary,
                    isLoading: authProvider.isSigningOut,
                    onPressed: () async {
                      final confirmed = await showConfirmDialog(
                        context,
                        title: 'Déconnexion',
                        message:
                            'Vous devrez vous reconnecter pour '
                            'retrouver vos rendez-vous.',
                        confirmLabel: 'Se déconnecter',
                        // Reversible — you log back in. Red would be a lie.
                        isDestructive: false,
                      );

                      if (confirmed && context.mounted) {
                        // Taken now: the person may leave this page while the
                        // sign-out runs, and it still has an end to say.
                        final router = GoRouter.of(context);
                        final messenger = ScaffoldMessenger.of(context);
                        // Every store of the account is reset by the sign-out
                        // itself (AccountScope — consumer-account-scope.md).
                        await authProvider.logout();
                        // A guest can browse: signing out lands on Accueil,
                        // not on a sign-in (decision 208). Said only once it
                        // happened — a failed sign-out keeps the account.
                        if (!authProvider.isAuthenticated) {
                          router.go('/home');
                          AppSnackBar.showOn(
                            messenger,
                            'Vous êtes déconnecté·e.',
                          );
                        }
                      }
                    },
                  )
                else
                  AppButton(
                    text: 'Se connecter',
                    onPressed: () => openSignIn(GoRouter.of(context)),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// The answer may come once she has left this page, or signed out: hers all
  /// the same, wherever she is. Null: it is nobody's any more
  /// ([AuthProvider.deleteAccount]; consumer-account-scope.md §12.1).
  Future<void> _handleDelete(
    BuildContext context,
    AuthProvider authProvider,
  ) async {
    final router = GoRouter.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final asked = authProvider.account;
    final confirmed = await _confirmDeletion(context);
    // The question can outlive its account: the next person, handed it, would
    // delete theirs.
    if (!confirmed || authProvider.someoneElseSince(asked)) return;

    // The account's stores are reset by the deletion itself (AccountScope).
    final answer = await authProvider.deleteAccount();
    if (answer == null) return;
    if (answer.refusal case final refusal?) {
      AppSnackBar.showOn(messenger, refusal, kind: SnackKind.error);
      return;
    }
    // Accueil, as after a sign-out (decision 208). Signed out before the
    // answer, she is already where she went since.
    if (answer.signedOut) router.go('/home');
    AppSnackBar.showOn(messenger, 'Compte supprimé', kind: SnackKind.success);
  }

  /// A6: the hand-rolled StatefulBuilder + gating + its own controller became
  /// three arguments — the ladder's top rung expressed as parameters.
  Future<bool> _confirmDeletion(BuildContext context) => showConfirmDialog(
    context,
    title: 'Supprimer mon compte',
    // **This copy was false, and stayed false after the cascade landed.**
    // It promised that appointments and reviews « seront supprimés ». They
    // are not: the booking survives stripped of your name, phone and notes
    // (the salon needs it to reconcile takings) and the review survives
    // without its author (the rating is an aggregate the salon earned).
    // Saying « supprimés » of either would be describing an erasure the
    // backend deliberately does not perform.
    //
    // One transcription, three surfaces: this dialog, `openapi.yaml`'s
    // `/me` `delete:` description, and myweli.com/suppression-compte.
    message:
        'Cette action est définitive. Votre profil, vos favoris et '
        'vos notifications sont supprimés ; vos rendez-vous et vos avis '
        'restent chez le salon, sans votre nom. Pensez à exporter vos '
        'données avant.',
    confirmLabel: 'Supprimer définitivement',
    icon: Icons.warning_amber_rounded,
    confirmWord: 'SUPPRIMER',
  );
}
