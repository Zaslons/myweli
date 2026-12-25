import 'package:flutter/material.dart';

import '../../../core/constants/unnamed_salon.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/text_styles.dart';
import '../../../core/utils/client_labels.dart';
import '../../../core/utils/text_fit.dart';
import '../../../models/admin_client.dart';
import 'account_lookup_dialog.dart' show kLookupSalonGone;
import 'admin_client_contact.dart';
import 'admin_detail_widgets.dart';
import 'admin_owner_card.dart';
import 'admin_owner_contact.dart';
import 'admin_read_card.dart';

/// What a client's page calls a booking's salon: its name, « Salon » when it
/// has none, « Salon introuvable » when it is gone.
String adminBookingSalonName(AdminBookingSalon? salon) => salon == null
    ? kLookupSalonGone
    : salonNameOr(salon.name, kUnnamedSalon).trim();

/// The client's card on their page
/// (docs/design/admin-clients-page-erase.md §2.4, §2.6): the name and the
/// status; the address, whether it is proven, its marks and what they mean;
/// the phone; the sign-up day; the ways to sign in; at the foot, the ban, or
/// the last one.
///
/// Under the phone, when other client accounts carry exactly that number
/// (docs/design/phone-number-one-account.md §3.4, decision 434): how many,
/// and « Voir ces comptes », which hands the number to [onSeePhoneAccounts].
///
/// **What the server did not say is not drawn.** One that predates the ways to
/// sign in ([AdminClient.knowsSignIn]) says neither which address is proven
/// nor which number, one that sends no bookings says nothing of a ban, and
/// one that does not count the accounts of a number says nothing of them.
class AdminClientCard extends StatelessWidget {
  const AdminClientCard({
    super.key,
    required this.detail,
    required this.onSeePhoneAccounts,
  });

  final AdminClientDetail detail;

  /// « Voir ces comptes », with the number the card draws.
  final ValueChanged<String> onSeePhoneAccounts;

  /// Whether a card [cardWidth] wide draws what may not break: the address at
  /// its seams and the phone on one line, each beside its button, the words
  /// of the name and of the ban, and « Voir ces comptes » on one line.
  ///
  /// The words of [alsoOn] are not asked: each is narrower than the number
  /// above it, which is already held on one line beside its button.
  static bool holds(
    BuildContext context,
    TextFit fit,
    double cardWidth,
    AdminClientDetail detail,
  ) =>
      AdminOwnerCard.holds(
        fit,
        cardWidth,
        email: detail.client.email,
        phone: detail.client.phoneNumber,
      ) &&
      fit.holds(cardWidth - AdminDetailCard.inset, [
        (
          text: ClientLabels.nameOr(detail.client.name),
          style: AppTextStyles.titleMedium,
        ),
        for (final line in suspensionOf(detail))
          (text: line, style: AdminProfileCard.valueStyle),
      ]) &&
      (alsoOn(detail) == null ||
          AdminReadCard.holdsButton(
            context,
            fit,
            cardWidth,
            ClientLabels.seePhoneAccounts,
            padded: false,
          ));

  /// What is said, under the client's number, of the other accounts that
  /// carry it. Null when nothing is: no number (a blank one is none: its
  /// link would search nothing), no other account, or a server that does not
  /// count them.
  static String? alsoOn(AdminClientDetail detail) =>
      (detail.client.phoneNumber ?? '').trim().isEmpty
      ? null
      : ClientLabels.phoneAlsoOn(detail.phoneAlsoOn);

  /// What is said of the client's ban, a line each. Nothing against a server
  /// that does not send [AdminClientDetail.bookings]: it sends no suspension
  /// either, and « unknown » would be its silence, not a fact.
  static List<String> suspensionOf(AdminClientDetail detail) =>
      detail.bookings == null
      ? const []
      : ClientLabels.suspension(
          banned: detail.client.isBanned,
          last: detail.lastSuspension,
        );

  @override
  Widget build(BuildContext context) {
    final client = detail.client;
    final joined = client.createdAt;
    return AdminProfileCard.widgets(
      title: ClientLabels.nameOr(client.name),
      status: client.status,
      rows: [
        (kOwnerCardEmail, _email(client)),
        (kOwnerCardPhone, _phone()),
        (
          'Inscrit le',
          Text(
            joined == null ? '—' : ClientLabels.day(joined),
            style: AdminProfileCard.valueStyle,
          ),
        ),
        if (client.knowsSignIn)
          (
            'Connexion',
            Text(
              ClientLabels.signInMethods(client.signInMethods),
              style: AdminProfileCard.valueStyle,
            ),
          ),
      ],
      footer: _ban(),
    );
  }

  static Widget _under(String words) =>
      Text(words, style: AdminOwnerCard.meaningStyle);

  static Widget _email(AdminClient client) {
    final address = client.email;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AdminOwnerEmailRow(email: address),
        if (address != null) ...[
          if (client.knowsSignIn)
            _under(
              client.emailVerified
                  ? ClientLabels.emailVerified
                  : ClientLabels.emailNotVerified,
            ),
          ...AdminOwnerCard.explained(adminClientMarks(client)),
        ],
      ],
    );
  }

  Widget _phone() {
    final client = detail.client;
    final number = client.phoneNumber;
    if (number == null) {
      return Text(ClientLabels.noPhone, style: AdminOwnerContact.mutedStyle);
    }
    final also = alsoOn(detail);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AdminOwnerPhoneRow(phone: number),
        if (adminClientPhoneUnproven(client))
          _under(ClientLabels.phoneUnverified),
        if (also != null) ...[
          _under(also),
          // No padding at its sides: no wider than its words, and flush with
          // the sentence it follows. Its 48 dp of height are the theme's.
          TextButton(
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: AppTheme.spacingS),
              alignment: Alignment.centerLeft,
            ),
            onPressed: () => onSeePhoneAccounts(number),
            child: const Text(
              ClientLabels.seePhoneAccounts,
              semanticsLabel: ClientLabels.seePhoneAccountsHeard,
            ),
          ),
        ],
      ],
    );
  }

  Widget? _ban() {
    final lines = suspensionOf(detail);
    final stuck =
        detail.client.isBanned && (detail.bookings?.upcoming.total ?? 0) > 0;
    if (lines.isEmpty && !stuck) return null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(height: AppTheme.spacingM, color: AppColors.divider),
        for (final line in lines)
          Text(line, style: AdminProfileCard.valueStyle),
        if (stuck)
          const AdminBarNote(
            icon: Icons.info_outline,
            text: ClientLabels.cannotCancelWhileBanned,
          ),
      ],
    );
  }
}

/// « Litiges en cours : {N} », on a client's page: each open dispute of any of
/// the client's bookings, those the bookings card does not show included, as
/// the server sorts them. The booking's day and hour, the salon, and the one
/// control, « Voir le litige ».
class AdminOpenDisputesCard extends StatelessWidget {
  const AdminOpenDisputesCard({
    super.key,
    required this.disputes,
    required this.onSee,
    required this.focusOf,
  });

  final List<AdminOpenDispute> disputes;
  final void Function(String disputeId) onSee;

  /// The node of a dispute's button, kept by the page: resolved, the dispute
  /// leaves this card, and the page sends the focus on.
  final FocusNode Function(String disputeId) focusOf;

  /// Whether a card [cardWidth] wide draws each day with its hour, and « Voir
  /// le litige », on one line.
  static bool holds(
    BuildContext context,
    TextFit fit,
    double cardWidth,
    List<AdminOpenDispute> disputes,
  ) =>
      disputes.isEmpty ||
      AdminReadCard.holdsButton(
            context,
            fit,
            cardWidth,
            ClientLabels.seeDispute,
          ) &&
          disputes.every(
            (d) =>
                fit.lineWidth(
                          AdminOpenDisputeLine.when(d) ?? '—',
                          AppTextStyles.bodyMedium,
                        ) +
                        TextFit.slack <=
                    cardWidth - AdminDetailCard.inset &&
                fit.holds(cardWidth - AdminDetailCard.inset, [
                  (
                    text: adminBookingSalonName(d.salon),
                    style: AdminOpenDisputeLine._salonStyle,
                  ),
                ]),
          );

  @override
  Widget build(BuildContext context) => AdminDetailCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          headingLevel: 2,
          child: Text(
            ClientLabels.openDisputes(disputes.length),
            style: AppTextStyles.titleSmall,
          ),
        ),
        for (final d in disputes)
          AdminOpenDisputeLine(
            key: ValueKey(d.id),
            dispute: d,
            focusNode: focusOf(d.id),
            onSee: () => onSee(d.id),
          ),
      ],
    ),
  );
}

/// One open dispute: its booking's day and hour, the salon as plain text, and
/// « Voir le litige », named by the booking. On the client's page, and in an
/// erase that a dispute refuses.
class AdminOpenDisputeLine extends StatelessWidget {
  const AdminOpenDisputeLine({
    super.key,
    required this.dispute,
    required this.onSee,
    this.focusNode,
  });

  final AdminOpenDispute dispute;
  final VoidCallback onSee;

  /// Takes the focus when the button is pressed, with the mouse too, so that
  /// « Retour » finds it there.
  final FocusNode? focusNode;

  /// The booking's day and hour, in its salon's zone.
  static String? when(AdminOpenDispute d) => switch (d.appointmentDate) {
    final at? => ClientLabels.bookingWhen(at, tz: d.salon?.timezone),
    null => null,
  };

  static final TextStyle _salonStyle = AppTextStyles.bodyMedium.copyWith(
    color: AppColors.textSecondary,
  );

  @override
  Widget build(BuildContext context) {
    final when = AdminOpenDisputeLine.when(dispute);
    return Padding(
      padding: const EdgeInsets.only(top: AppTheme.spacingS),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: AppTheme.spacingS,
        children: [
          MergeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(when ?? '—', style: AppTextStyles.bodyMedium),
                Text(adminBookingSalonName(dispute.salon), style: _salonStyle),
              ],
            ),
          ),
          TextButton(
            focusNode: focusNode,
            onPressed: () {
              focusNode?.requestFocus();
              onSee();
            },
            child: Text(
              ClientLabels.seeDispute,
              semanticsLabel: when == null
                  ? null
                  : ClientLabels.seeDisputeOf(when),
            ),
          ),
        ],
      ),
    );
  }
}
