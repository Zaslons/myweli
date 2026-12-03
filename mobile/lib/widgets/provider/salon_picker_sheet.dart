import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/constants/failure_messages.dart';
import '../../core/constants/salon_validation_copy.dart';
import '../../core/constants/unnamed_salon.dart';
import '../../core/router/pro_landing.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/text_styles.dart';
import '../../core/utils/pop_own_route.dart';
import '../../core/utils/salon_go_live.dart';
import '../../core/utils/salon_id.dart';
import '../../core/utils/team_error_messages.dart';
import '../../models/salon_membership_info.dart';
import '../../models/team_member.dart';
import '../../providers/pro_auth_provider.dart';
import '../common/brand_loader.dart';
import '../common/inline_feedback.dart';
import '../common/timed_cached_image.dart';

/// « Mes salons » (module `access` R6 — docs/design/
/// team-access-r6-multi-salons.md §6): the salon switcher bottom sheet.
/// Lists every membership (owned first) with the caller's role there and
/// the salon state; tapping switches the acting salon (per-salon state is
/// reset by [ProAuthProvider.switchSalon]). It lists and switches; it does
/// not add a salon — that is the web's (App Store 3.1.1,
/// docs/design/pro-app-login-only.md).
///
/// A switch that succeeds leads to that salon's « Accueil » — « Journée » for a
/// Collaborateur ([_SalonPickerSheetState._choose]): the caller has nothing to
/// do after it.
Future<void> showSalonPicker(BuildContext context) {
  // Refresh in place — the sheet opens on cached data instantly.
  context.read<ProAuthProvider>().loadMySalons();
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _SalonPickerSheet(),
  );
}

class _SalonPickerSheet extends StatefulWidget {
  const _SalonPickerSheet();

  @override
  State<_SalonPickerSheet> createState() => _SalonPickerSheetState();
}

class _SalonPickerSheetState extends State<_SalonPickerSheet> {
  /// A6: a failed switch keeps the user IN the sheet — they may want another
  /// salon — so the reason renders here. A snackbar would be pruned by the
  /// modal barrier and painted under the scrim.
  String? _error;

  /// The salon chosen, its answer out: tapped again, it is not asked again —
  /// the second answer would take away the page opened since the first.
  SalonId? _choosing;

  /// Switches to [salonId] — here, not on its row: the list builds only the
  /// rows it shows, and the tapped one can be scrolled away while the server
  /// answers.
  ///
  /// **Closing the sheet by hand does not cancel the switch**, and it ends where
  /// it always did: on the new salon's « Accueil » or « Journée ». Every other
  /// page was reading the salon just left — its stores are reset, it loads only
  /// as it opens, and what is typed there would be saved to the other one
  /// (docs/design/pro-account-scope.md §13.3).
  Future<void> _choose(SalonId salonId) async {
    final auth = context.read<ProAuthProvider>();
    if (salonId == auth.activeSalonId) {
      Navigator.of(context).pop();
      return;
    }
    if (salonId == _choosing) return;
    _choosing = salonId;
    final router = GoRouter.maybeOf(context);
    final outcome = await auth.switchSalonOutcome(salonId);
    if (salonId == _choosing) _choosing = null;
    if (outcome != SalonSwitchOutcome.switched) {
      if (!mounted) return;
      // No answer names the network, as every other screen does; a refusal
      // keeps its sentence (web-pro-no-connection-copy.md §5).
      setState(
        () => _error = outcome == SalonSwitchOutcome.offline
            ? kNoConnectionMessage
            : salonSwitchRefusedMessage,
      );
      return;
    }
    if (mounted) popOwnRoute(context);
    router?.go(proLandingRoute(auth, null));
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<ProAuthProvider>();
    final salons = auth.salons;
    final activeId = auth.activeSalonId;

    // Flutter 3.44 asserts on this (list_tile.dart `_findIntermediateWidget`): a
    // ListTile paints its ink on the nearest Material ANCESTOR, so a coloured box
    // between the two hides the ripple. The tap feedback on these rows has been
    // invisible for as long as the surface has existed — the assertion is new, the
    // defect is not.
    //
    // `MaterialType.transparency` paints nothing, so the surface above is untouched
    // and the goldens do not move; it exists only to give the ink somewhere to
    // land, above the background instead of behind it.
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.secondary,
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppTheme.radiusXXL),
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: AppTheme.spacingS),
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.divider,
                    borderRadius: BorderRadius.circular(AppTheme.radiusPill),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppTheme.spacingM,
                ),
                child: InlineFeedback(_error),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppTheme.spacingM,
                  AppTheme.spacingM,
                  AppTheme.spacingS,
                  AppTheme.spacingS,
                ),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Mes salons',
                        style: AppTextStyles.titleMedium,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Fermer',
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),
              if (auth.isLoading && salons.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(AppTheme.spacingL),
                  child: BrandLoader(size: AppTheme.iconL, fast: true),
                )
              else
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      ...salons.map(
                        (s) => _SalonTile(
                          salon: s,
                          isActive: s.salonId == activeId,
                          onTap: () => _choose(s.salonId),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: AppTheme.spacingS),
            ],
          ),
        ),
      ),
    );
  }
}

class _SalonTile extends StatelessWidget {
  const _SalonTile({
    required this.salon,
    required this.isActive,
    required this.onTap,
  });

  final SalonMembershipInfo salon;
  final bool isActive;

  final VoidCallback onTap;

  /// The salon's state, for its own line (B0.18 — salon-go-live-approval
  /// §6.1 « Badge / row line », decision 136 item 8): every row says it, a
  /// salon the account does not own included (« Plus en ligne » there when
  /// its offer is not the account's to read). A server from before B0.18
  /// keeps today's words: a draft says so, nothing else does (item 10).
  String? get _stateLine {
    final state = goLiveState(
      status: salon.salonStatus,
      validationSent: salon.validationSent,
      validation: salon.validation,
    );
    if (state == GoLiveState.legacy) {
      return salon.isDraft ? SalonValidationCopy.lineNeverAsked : null;
    }
    return goLiveLine(state);
  }

  @override
  Widget build(BuildContext context) {
    final stateLine = _stateLine;
    return ListTile(
      // The salon's mark, at last: `imageUrl` (the server prefers logoUrl,
      // falling back to the first gallery photo) was parsed and thrown away
      // here since R6 — the rows rendered an initial while the data sat on
      // the wire (salon-logo.md §"render"). The initial stays as the
      // fallback for salons with neither.
      leading: salon.imageUrl != null
          ? ClipOval(
              child: TimedCachedImage(
                imageUrl: salon.imageUrl!,
                width: 40,
                height: 40,
                fit: BoxFit.cover,
              ),
            )
          : CircleAvatar(
              backgroundColor: isActive
                  ? AppColors.primary
                  : AppColors.surfaceVariant,
              foregroundColor: isActive
                  ? AppColors.secondary
                  : AppColors.textPrimary,
              child: Text(
                salonNameOr(
                  salon.salonName,
                  kUnnamedSalon,
                ).characters.first.toUpperCase(),
                style: AppTextStyles.titleSmall.copyWith(
                  color: isActive ? AppColors.secondary : AppColors.textPrimary,
                ),
              ),
            ),
      title: Row(
        children: [
          Flexible(
            child: Text(
              salonNameOr(salon.salonName, kUnnamedSalon),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (salon.verified) ...[
            const SizedBox(width: AppTheme.spacingXS),
            const Icon(
              Icons.verified,
              size: AppTheme.iconXS,
              color: AppColors.info,
            ),
          ],
        ],
      ),
      // The role, and the state on a line of its own: at 200% text a
      // « role · state » line in one ellipsized `Text` cut the state off —
      // the very word the row is there to say (§6.2). Neither line is cut;
      // each wraps.
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(teamRoleLabel(salon.role), style: AppTextStyles.bodySmall),
          if (stateLine != null)
            Text(stateLine, style: AppTextStyles.bodySmall),
        ],
      ),
      trailing: isActive
          ? const Icon(Icons.check, color: AppColors.textPrimary)
          : null,
      selected: isActive,
      onTap: onTap,
    );
  }
}
