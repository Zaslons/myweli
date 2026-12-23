import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/text_styles.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/status_labels.dart';
import '../../../core/utils/text_fit.dart';
import '../../../models/admin_salon_validation.dart';
import '../../../providers/admin/admin_provider_detail_provider.dart';
import 'admin_detail_widgets.dart';
import 'admin_owner_contact.dart';
import 'admin_read_card.dart';

/// The card's title, and its rows' labels.
const kOwnerCardTitle = 'Propriétaire';
const kOwnerCardEmail = 'E-mail';
const kOwnerCardPhone = 'Téléphone';
const kOwnerCardKyc = 'KYC';

/// The owner's read failed: the card says so and offers « Réessayer »; the
/// rest of the page stays.
const kOwnerNotLoaded = 'Propriétaire non chargé.';

/// An owner's KYC in one line: « aucun document », or « 3 documents ·
/// En attente ». The status waits for a document: almost every account reads
/// « pending » without having sent anything.
String adminKycLine(ValidationOwner owner) {
  final n = owner.kycDocCount;
  if (n <= 0) return 'aucun document';
  final status = StatusLabels.ofRaw(owner.kycStatus) ?? '—';
  return '${Formatters.count(n, 'document', 'documents')} · $status';
}

/// What each mark means, in full — the list's cell has the mark alone, and
/// here there is room (§2.3 « The marks », §2.9).
const kOwnerRelayMeaning =
    'Adresse masquée par Apple. Un message n’arrive que s’il part d’une '
    'adresse MyWeli.';
const kOwnerReviewMeaning =
    'Compte de démonstration des stores. Cette adresse ne reçoit aucun '
    'e-mail.';

/// The sentence under each mark's pill (`adminOwnerMarks`).
const kOwnerMarkMeanings = {
  kOwnerMarkRelay: kOwnerRelayMeaning,
  kOwnerMarkReview: kOwnerReviewMeaning,
};

/// « Propriétaire », on a salon's page, under the salon's card (B20.1 —
/// docs/design/admin-salons-list-owner.md §2.9; SYSTEM.md §11.2).
///
/// Read from the page store's second read (`AdminProviderDetailProvider
/// .viewRead`), which the salon's card and its bookings never wait for:
///
/// | [read] | The card shows |
/// |---|---|
/// | `idle`, `loading` | two skeleton bars |
/// | `loaded`, an owner | « E-mail »: the address with its copy button, or « Pas d’e-mail »; under a marked address its mark and what it means; « Téléphone »: the owner's, with its copy button; « KYC »: [adminKycLine], no link (the file's page has no way back here) |
/// | `loaded`, no owner | « sans propriétaire », muted |
/// | `failed` | [kOwnerNotLoaded] and « Réessayer » ([onRetry]) |
/// | `routeMissing` | nothing: the card is not drawn |
///
/// The address and the phone are drawn and copied as in the list's cell
/// ([AdminOwnerEmailRow], [AdminOwnerPhoneRow]).
///
/// The states, and where the focus waits while « Réessayer » reads, are
/// [AdminReadCard]'s.
class AdminOwnerCard extends StatelessWidget {
  const AdminOwnerCard({
    super.key,
    required this.read,
    this.owner,
    this.onRetry,
  });

  /// Where the owner's read stands.
  final AdminSalonViewRead read;

  /// The salon's active owner once [read] is `loaded`; null then is « sans
  /// propriétaire ».
  final ValidationOwner? owner;

  /// « Réessayer », after a failed read: that read alone.
  final VoidCallback? onRetry;

  /// A mark's sentence: smaller than the value above it, and grey.
  static final TextStyle meaningStyle = AppTextStyles.bodySmall.copyWith(
    color: AppColors.textSecondary,
  );

  /// Under an address: each of [marks] as its pill, then what it means. The
  /// client's page draws them the same way.
  static List<Widget> explained(List<String> marks) => [
    for (final mark in marks) ...[
      const SizedBox(height: AppTheme.spacingXS),
      AdminOwnerMark(mark),
      if (kOwnerMarkMeanings[mark] case final meaning?) ...[
        const SizedBox(height: AppTheme.spacingXS),
        Text(meaning, style: meaningStyle),
      ],
    ],
  ];

  /// Whether a card [cardWidth] wide draws [email] and [phone] whole
  /// (§2.9 « Narrow windows »): each seam piece of the address on a line —
  /// the pieces [Formatters.breakableEmail] marks — and the phone on ONE
  /// line, each in what the card's box and the copy button leave. Measured
  /// in the styles the rows draw them in, never a width constant: the page
  /// stacks its two columns when this is false of its left one.
  static bool holds(
    TextFit fit,
    double cardWidth, {
    required String? email,
    required String? phone,
  }) {
    final beside =
        cardWidth - AdminDetailCard.inset - AdminOwnerContact.buttonExtent;
    final address = _nonBlank(email);
    if (address != null &&
        !fit.holds(beside, [
          (
            text: Formatters.breakableEmail(address),
            style: AdminOwnerContact.addressStyle,
          ),
        ])) {
      return false;
    }
    final number = _nonBlank(phone);
    return number == null ||
        fit.lineWidth(adminPhoneShown(number), AdminOwnerContact.phoneStyle) +
                TextFit.slack <=
            beside;
  }

  /// Whether a card [cardWidth] wide draws « Réessayer » whole on ONE line
  /// under [kOwnerNotLoaded] ([AdminReadCard.holdsRetry]).
  static bool holdsRetry(BuildContext context, TextFit fit, double cardWidth) =>
      AdminReadCard.holdsRetry(context, fit, cardWidth);

  @override
  Widget build(BuildContext context) => AdminReadCard(
    title: kOwnerCardTitle,
    read: read,
    skeleton: const [0.7, 0.45],
    failed: kOwnerNotLoaded,
    onRetry: onRetry,
    content: (_) => _contact(owner),
  );

  static List<Widget> _contact(ValidationOwner? owner) {
    if (owner == null) {
      return [Text(kOwnerNone, style: AdminOwnerContact.mutedStyle)];
    }
    final email = _nonBlank(owner.email);
    final phone = _nonBlank(owner.phone);
    final marks = adminOwnerMarks(
      email: email,
      reviewAccount: owner.reviewAccount,
    );
    return [
      AdminCardRow(
        label: kOwnerCardEmail,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AdminOwnerEmailRow(email: email),
            ...explained(marks),
          ],
        ),
      ),
      const SizedBox(height: AppTheme.spacingSM),
      AdminCardRow(
        label: kOwnerCardPhone,
        child: phone == null
            ? Text(kOwnerUnknown, style: AdminOwnerContact.phoneStyle)
            : AdminOwnerPhoneRow(phone: phone),
      ),
      const SizedBox(height: AppTheme.spacingSM),
      AdminCardRow(
        label: kOwnerCardKyc,
        child: Text(adminKycLine(owner), style: AdminProfileCard.valueStyle),
      ),
    ];
  }
}

String? _nonBlank(String? value) =>
    value == null || value.trim().isEmpty ? null : value;
