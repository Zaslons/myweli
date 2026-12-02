import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants/unnamed_salon.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/text_styles.dart';
import '../../core/utils/team_error_messages.dart';
import '../../models/team_invitation.dart';
import '../../providers/pro_auth_provider.dart';
import '../../providers/pro_team_provider.dart';
import '../common/app_snack_bar.dart';
import 'invitation_card.dart';

/// « Invitations d’équipe » — the account's own pending invitations, at the
/// top of « Accueil » and of the Collaborateur's « Journée »
/// (docs/design/pro-app-batch7.md §2.6, B7.6, decision 23). The web's card
/// (`web/components/pro/ProInvitationsCard.tsx`): « Rejoindre » / « Refuser »
/// in place, where before only a row in Profil said an invitation waited.
///
/// - **Nothing at all** when there is none — no title, no room kept — and
///   when the list could not be read: silent, as on the web.
/// - **Read** on mount, and whenever the list was emptied and not read since
///   ([ProTeamProvider.invitationsAsked]): a salon switch empties it
///   ([ProTeamProvider.resetForSalonSwitch] — the rejoin gate leans on that
///   reset, so it stays) and does not remount the host. Following the reset
///   rather than the salon id: the id changes BEFORE the reset, and a read
///   in between would be wiped by it. The host's pull reads it again too.
/// - **One answer at a time**: every button waits while one is out.
/// - **What it came to is said to the person who asked** — the card gone from
///   the list, or « Accueil » left, changes nothing to that; the next person
///   signed in on the phone does (docs/design/pro-account-scope.md §13.2).
/// - « Profil » keeps its row and its count; both read the same list.
class ProInvitationsCard extends StatefulWidget {
  const ProInvitationsCard({super.key, this.padding = EdgeInsets.zero});

  /// Around the card when it shows — and only then: an empty card takes no
  /// room at all, its padding included (the host's own padding would keep a
  /// strip of it on every day without an invitation).
  final EdgeInsetsGeometry padding;

  @override
  State<ProInvitationsCard> createState() => _ProInvitationsCardState();
}

class _ProInvitationsCardState extends State<ProInvitationsCard> {
  /// A read is scheduled for after this frame — one at a time.
  bool _readScheduled = false;

  /// The card whose answer is out — null when none is.
  String? _busyId;

  @override
  void initState() {
    super.initState();
    _read();
  }

  /// Reads the list after this frame: a read notifies, and a build may not.
  void _read() {
    if (_readScheduled) return;
    _readScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _readScheduled = false;
      if (mounted) context.read<ProTeamProvider>().loadMyInvitations();
    });
  }

  String _error(ProTeamProvider team, String failed) => invitationActionError(
    code: team.actionErrorCode,
    message: team.actionError,
    failed: failed,
  );

  Future<void> _accept(TeamInvitation invitation) async {
    if (_busyId != null) return;
    final team = context.read<ProTeamProvider>();
    final auth = context.read<ProAuthProvider>();
    final asked = auth.account;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busyId = invitation.id);
    // Through the session: a join reloads « Mes salons ».
    final joined = await auth.acceptInvitation(
      () => team.acceptMyInvitation(invitation.id),
    );
    if (mounted) setState(() => _busyId = null);
    if (auth.someoneElseSince(asked)) return;
    // An expired or vanished card is already gone from the list; the
    // sentence says why.
    AppSnackBar.outcomeOn(
      messenger,
      ok: joined != null,
      success:
          'Vous avez rejoint '
          '${salonNameOr(invitation.salonName, kUnnamedSalonInSentence)}',
      error: _error(team, invitationAcceptFailedMessage),
    );
  }

  /// No confirmation — the web asks none either.
  Future<void> _decline(TeamInvitation invitation) async {
    if (_busyId != null) return;
    final team = context.read<ProTeamProvider>();
    final auth = context.read<ProAuthProvider>();
    final asked = auth.account;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busyId = invitation.id);
    final declined = await team.declineMyInvitation(invitation.id);
    if (mounted) setState(() => _busyId = null);
    if (!declined && !auth.someoneElseSince(asked)) {
      AppSnackBar.showOn(
        messenger,
        _error(team, invitationDeclineFailedMessage),
        kind: SnackKind.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!context.select<ProTeamProvider, bool>((t) => t.invitationsAsked)) {
      _read();
    }
    final cards = context.select<ProTeamProvider, List<TeamInvitation>>(
      (t) => t.myInvitations,
    );
    if (cards.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: widget.padding.add(
        const EdgeInsets.only(bottom: AppTheme.spacingL),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // A section under « Accueil » or « Ma journée »: level 2 (SYSTEM.md
          // §13.4). `header: true` alone makes a heading on no phone since
          // Flutter 3.47.
          Semantics(
            headingLevel: 2,
            child: Text(
              'Invitations d’équipe',
              style: AppTextStyles.titleLarge.copyWith(
                color: AppColors.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: AppTheme.spacingSM),
          for (final (i, invitation) in cards.indexed) ...[
            if (i > 0) const SizedBox(height: AppTheme.spacingM),
            InvitationCard(
              invitation: invitation,
              busy: _busyId == invitation.id,
              locked: _busyId != null,
              onAccept: () => _accept(invitation),
              onDecline: () => _decline(invitation),
            ),
          ],
        ],
      ),
    );
  }
}
