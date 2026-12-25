import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/client_labels.dart';
import '../../../models/admin_client.dart';
import 'admin_owner_contact.dart';
import 'admin_stacked_table.dart';

/// The marks of a client's address and account, in the order they are drawn
/// and read ([adminOwnerMarks]). None from a server that predates them
/// ([AdminClient.knowsSignIn]).
List<String> adminClientMarks(AdminClient client) => client.knowsSignIn
    ? adminOwnerMarks(email: client.email, reviewAccount: client.reviewAccount)
    : const [];

/// Whether « Numéro non vérifié » is true of [client]: a number, and a server
/// that says it is not proven.
bool adminClientPhoneUnproven(AdminClient client) =>
    client.knowsSignIn && client.phoneNumber != null && !client.phoneVerified;

/// « E-mail et téléphone » on the admin's Clients list
/// (docs/design/admin-clients-page-erase.md §2.2).
///
/// The address, or « Pas d’e-mail »; the phone, or « Pas de téléphone »;
/// under a number nobody proved, « Numéro non vérifié »; under a number other
/// client accounts carry too, « Aussi sur n autres comptes »
/// (docs/design/admin-clients-shared-number-in-list.md §3.2: words in the
/// same grey, no colour and no icon, and not a control); the marks. **One
/// copy button**: the address's, else the phone's, else none.
///
/// It is drawn as [AdminOwnerContact] is — the address breaks only at its
/// seams, a phone is one line, the button copies the raw value and takes its
/// own press — and cannot be that widget, whose sentence says
/// « Propriétaire : ». **One sentence for a screen reader** ([sentence]),
/// which starts with the client's name, so that the button after it has an
/// owner.
class AdminClientContact extends StatelessWidget {
  const AdminClientContact(this.client, {this.phoneAlsoOn = 0, super.key});

  final AdminClient client;

  /// How many OTHER client accounts carry this client's number, as the list
  /// was answered; 0 says nothing. Beside the client, not in it
  /// (`AdminClientsPage.phoneAlsoOn`).
  final int phoneAlsoOn;

  /// How many other accounts the cell speaks of: none without a number to
  /// speak of (a blank one is none, as on the client's page).
  int get _others =>
      (client.phoneNumber ?? '').trim().isEmpty ? 0 : phoneAlsoOn;

  AdminCopyButton? get _button {
    if (client.email case final address?) return AdminCopyButton.email(address);
    if (client.phoneNumber case final number?) {
      return AdminCopyButton.phone(number);
    }
    return null;
  }

  /// What a screen reader hears, before the button.
  String get sentence => [
    for (final part in [
      'Client : ${ClientLabels.nameOr(client.name)}',
      switch (client.email) {
        final address? => 'E-mail : $address',
        null => kOwnerNoEmail,
      },
      switch (client.phoneNumber) {
        final number? => 'Téléphone : ${adminPhoneShown(number)}',
        null => ClientLabels.noPhone,
      },
      ...adminClientMarks(client),
      if (adminClientPhoneUnproven(client)) ClientLabels.phoneUnverified,
    ])
      '$part.',
    // The page's sentence, which ends with its own full stop: « Aussi sur 2
    // autres comptes », heard alone, would not say what is on them.
    ?ClientLabels.phoneAlsoOn(_others),
  ].join(' ');

  /// Every string the cell draws, with what the button and a mark's pill take
  /// beside it, for the table's measure ([AdminStackedColumn.texts]).
  List<AdminCellText> get cellTexts {
    final side = _button == null ? 0.0 : AdminOwnerContact.buttonExtent;
    final muted = AdminOwnerContact.mutedStyle;
    return [
      if (client.email case final address?)
        AdminCellText.address(
          address,
          AdminOwnerContact.addressStyle,
          fixedWidth: side,
        )
      else
        AdminCellText.words(kOwnerNoEmail, muted, fixedWidth: side),
      if (client.phoneNumber case final number?)
        AdminCellText.oneLine(
          adminPhoneShown(number),
          AdminOwnerContact.phoneStyle,
          fixedWidth: side,
        )
      else
        AdminCellText.words(ClientLabels.noPhone, muted, fixedWidth: side),
      if (adminClientPhoneUnproven(client))
        AdminCellText.words(
          ClientLabels.phoneUnverified,
          muted,
          fixedWidth: side,
        ),
      if (ClientLabels.alsoOnMark(_others) case final also?)
        AdminCellText.words(also, muted, fixedWidth: side),
      for (final mark in adminClientMarks(client))
        AdminCellText.words(
          mark,
          AdminOwnerMark.labelStyle,
          fixedWidth: side + AdminOwnerContact.markPadding,
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final muted = AdminOwnerContact.mutedStyle;
    final marks = adminClientMarks(client);
    return AdminCopyRow(
      button: _button,
      // `container` keeps the sentence apart from the row, which takes a tap
      // and has its own.
      child: Semantics(
        container: true,
        label: sentence,
        child: ExcludeSemantics(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (client.email case final address?)
                AdminEmailText(address)
              else
                Text(kOwnerNoEmail, style: muted),
              if (client.phoneNumber case final number?)
                Text(
                  adminPhoneShown(number),
                  style: AdminOwnerContact.phoneStyle,
                )
              else
                Text(ClientLabels.noPhone, style: muted),
              if (adminClientPhoneUnproven(client))
                Text(ClientLabels.phoneUnverified, style: muted),
              if (ClientLabels.alsoOnMark(_others) case final also?)
                Text(also, style: muted),
              if (marks.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: AppTheme.spacingXS),
                  child: Wrap(
                    spacing: AppTheme.spacingXS,
                    runSpacing: AppTheme.spacingXS,
                    children: [for (final mark in marks) AdminOwnerMark(mark)],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
