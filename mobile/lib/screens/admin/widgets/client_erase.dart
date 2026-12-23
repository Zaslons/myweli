import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/text_styles.dart';
import '../../../core/utils/client_labels.dart';
import '../../../core/utils/salon_id.dart';
import '../../../core/utils/status_labels.dart';
import '../../../models/admin_client.dart';
import '../../../providers/admin/admin_client_outcome.dart';
import '../../../services/admin/admin_service.dart';
import '../../../widgets/common/app_snack_bar.dart';
import '../../../widgets/common/inline_feedback.dart';
import 'account_erase_dialog.dart';
import 'admin_client_card.dart';
import 'status_chip.dart';

/// What « Effacer le compte » is for a client
/// (docs/design/admin-clients-page-erase.md §2.9): the words, the reasons, the
/// case number's prefix, the lists of what blocks, and the bars.
const kClientCasePrefix = 'MWC-';

final kClientEraseReasons = [
  EraseChoice(
    EraseReason.supportRequest.code,
    ClientLabels.eraseSupportRequest,
    asksCase: true,
  ),
  EraseChoice(EraseReason.testAccount.code, ClientLabels.eraseTestAccount),
];

EraseWords clientEraseWords(AdminClient client) => EraseWords(
  title: ClientLabels.eraseTitle(client.name),
  what: ClientLabels.eraseEffect,
  warning: client.isBanned ? ClientLabels.eraseBanned : null,
  caseLabel: ClientLabels.eraseCase,
  caseHint: ClientLabels.eraseCaseHint,
  caseFault: ClientLabels.eraseCaseFault,
  addressLabel: ClientLabels.eraseAddress,
  addressMissing: ClientLabels.eraseAddressMissing,
  addressWrong: AdminService.clientSentenceFor('confirmation_mismatch'),
  passwordLabel: ClientLabels.erasePassword,
  notSeen: ClientLabels.eraseNotSeen,
  unanswered: ClientLabels.eraseUnanswered,
  confirm: ClientLabels.eraseSubmit,
);

/// The bar once an erase has ended, or null when nothing is to be said: the
/// dialog said it, or the session ended ([lateEraseBar] says it later).
///
/// [left]: the page in front is not the erased client's any more. The bar
/// then says which page it is about, with no name.
(String, SnackKind)? clientEraseBar(
  ClientEraseOutcome outcome, {
  required bool left,
}) {
  if (!left) {
    return switch (outcome) {
      EraseDone() => (ClientLabels.eraseDone, SnackKind.success),
      EraseFoundGone() => (ClientLabels.eraseFoundGone, SnackKind.info),
      _ => null,
    };
  }
  return switch (outcome.whenLeft) {
    AdminActionResult.done => (ClientLabels.leftEraseDone, SnackKind.success),
    AdminActionResult.refused => (
      ClientLabels.leftEraseRefused,
      SnackKind.error,
    ),
    AdminActionResult.unanswered => (
      ClientLabels.leftEraseUnanswered,
      SnackKind.error,
    ),
    null => null,
  };
}

/// The bar at the sign-in that follows an erase whose session ended.
(String, SnackKind) lateEraseBar(AdminActionResult result) => switch (result) {
  AdminActionResult.done => (ClientLabels.lateEraseDone, SnackKind.info),
  AdminActionResult.refused => (ClientLabels.lateEraseRefused, SnackKind.error),
  AdminActionResult.unanswered => (
    ClientLabels.lateEraseUnanswered,
    SnackKind.error,
  ),
};

/// Inside the erase dialog, what stands in the way: the bookings to come,
/// soonest first, each with a link to its salon; or the open disputes, oldest
/// first, each with « Voir le litige ».
///
/// Bookings the server counts and does not list, or that nobody can read, are
/// the number alone.
class ClientEraseBlocked extends StatelessWidget {
  const ClientEraseBlocked({
    super.key,
    required this.outcome,
    required this.banned,
    required this.onOpenSalon,
    required this.onSeeDispute,
  });

  final ClientEraseOutcome outcome;

  /// The client is banned, and cannot cancel a booking.
  final bool banned;
  final ValueChanged<SalonId> onOpenSalon;
  final ValueChanged<String> onSeeDispute;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: switch (outcome) {
      EraseBlockedByBookings(:final items, :final total) => [
        InlineFeedback(
          ClientLabels.eraseBlockedByBookings(total, banned: banned),
        ),
        for (final booking in items) _booking(booking),
        if (items.length > 1 && total > items.length) ...[
          const SizedBox(height: AppTheme.spacingS),
          Text(
            ClientLabels.firstOf(items.length, total),
            style: AppTextStyles.bodySmall.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ],
      EraseBlockedByDisputes(:final items) => [
        InlineFeedback(ClientLabels.eraseBlockedByDisputes(items.length)),
        for (final dispute in items)
          AdminOpenDisputeLine(
            dispute: dispute,
            onSee: () => onSeeDispute(dispute.id),
          ),
      ],
      _ => const [],
    },
  );

  /// One sentence for a screen reader, then the salon's link.
  Widget _booking(AdminBooking booking) {
    final when = ClientLabels.bookingWhen(
      booking.at,
      tz: booking.salon?.timezone,
    );
    final salon = adminBookingSalonName(booking.salon);
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: ClientLabels.bookingSentence(
        when: when,
        status: StatusLabels.ofRaw(booking.status),
        who: salon,
      ),
      child: Padding(
        padding: const EdgeInsets.only(top: AppTheme.spacingS),
        child: Wrap(
          spacing: AppTheme.spacingS,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ExcludeSemantics(
              child: Text(when, style: AppTextStyles.bodyMedium),
            ),
            ExcludeSemantics(child: StatusChip.forStatus(booking.status)),
            if (booking.salon case final AdminBookingSalon known)
              TextButton(
                onPressed: () => onOpenSalon(known.id),
                child: Text(salon),
              )
            else
              ExcludeSemantics(
                child: Text(salon, style: AppTextStyles.bodyMedium),
              ),
          ],
        ),
      ),
    );
  }
}
