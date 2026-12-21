import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/text_styles.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/text_fit.dart';
import '../../../models/admin_salon_validation.dart';
import '../../../providers/admin/admin_provider_detail_provider.dart';
import '../../../widgets/common/app_skeleton.dart';
import '../../../widgets/common/app_snack_bar.dart';
import '../../../widgets/common/inline_feedback.dart';
import 'admin_detail_widgets.dart';
import 'admin_owner_contact.dart';

/// The card's title, and its two rows' labels.
const kOwnerCardTitle = 'Propriétaire';
const kOwnerCardEmail = 'E-mail';
const kOwnerCardPhone = 'Téléphone';

/// The owner's read failed: the card says so and offers « Réessayer »; the
/// rest of the page stays.
const kOwnerNotLoaded = 'Propriétaire non chargé.';
const kOwnerRetry = 'Réessayer';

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
/// .ownerRead`), which the salon's card and its bookings never wait for:
///
/// | [read] | The card shows |
/// |---|---|
/// | `idle`, `loading` | two skeleton bars |
/// | `loaded`, an owner | « E-mail »: the address with its copy button, or « Pas d’e-mail »; under a marked address its mark and what it means; « Téléphone »: the owner's, with its copy button |
/// | `loaded`, no owner | « sans propriétaire », muted |
/// | `failed` | [kOwnerNotLoaded] and « Réessayer » ([onRetry]) |
/// | `routeMissing` | nothing: the card is not drawn |
///
/// The address and the phone are drawn and copied as in the list's cell
/// ([AdminOwnerEmailRow], [AdminOwnerPhoneRow]).
///
/// **« Réessayer » leaves the tree under its own press** — the line makes
/// way for the skeleton — and a focused control that leaves hands the focus
/// to whatever held it before: a sidebar entry, on which the next Enter left
/// the salon's page. So the card has a focus node of its own, never a Tab
/// stop, which takes the focus the button held: Enter does nothing there,
/// and Tab goes on to the card's first control — the new « Réessayer » after
/// a second failure, the address's copy button once the owner is read
/// (SYSTEM.md §13.5). The page keeps this card's element when its columns
/// stack, or the node would be lost with it.
class AdminOwnerCard extends StatefulWidget {
  const AdminOwnerCard({
    super.key,
    required this.read,
    this.owner,
    this.onRetry,
  });

  /// Where the owner's read stands.
  final AdminOwnerRead read;

  /// The salon's active owner once [read] is `loaded`; null then is « sans
  /// propriétaire ».
  final ValidationOwner? owner;

  /// « Réessayer », after a failed read: the owner's read alone.
  final VoidCallback? onRetry;

  /// A mark's sentence: smaller than the value above it, and grey.
  static final TextStyle meaningStyle = AppTextStyles.bodySmall.copyWith(
    color: AppColors.textSecondary,
  );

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
  /// under [kOwnerNotLoaded] (§2.4 rule 1: a control's label may not break;
  /// SYSTEM.md §13.3). The button is in the line's text column, after the
  /// line's icon and gap ([InlineFeedback]), and its label has what the
  /// button's own padding leaves. Measured as the button draws it: in the
  /// theme's `TextButton` style alone — a button's label inherits nothing
  /// from the text around it — and with the theme's padding. The page stacks
  /// its two columns when this is false of its left one.
  static bool holdsRetry(BuildContext context, TextFit fit, double cardWidth) {
    final button = TextButtonTheme.of(context).style;
    final label =
        button?.textStyle?.resolve(const {}) ?? AppTextStyles.labelLarge;
    final padding =
        button?.padding?.resolve(const {}) ??
        const EdgeInsets.symmetric(horizontal: AppTheme.spacingM);
    final room =
        cardWidth - AdminDetailCard.inset - AppTheme.iconS - AppTheme.spacingS;
    return fit.lineWidth(kOwnerRetry, label.copyWith(inherit: false)) +
            padding.horizontal +
            TextFit.slack <=
        room;
  }

  @override
  State<AdminOwnerCard> createState() => _AdminOwnerCardState();
}

class _AdminOwnerCardState extends State<AdminOwnerCard> {
  /// The card's own node: where the focus waits once « Réessayer » has left.
  /// Never a Tab stop itself — it is not a control.
  final _focus = FocusNode(
    debugLabel: 'carte Propriétaire',
    skipTraversal: true,
  );

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  /// « Réessayer »: the focus it holds goes to the card before the button
  /// leaves. A press that did not have the focus (a click) moves none.
  void _retry(VoidCallback retry) {
    if (_focus.hasFocus) _focus.requestFocus();
    retry();
  }

  @override
  Widget build(BuildContext context) {
    final read = widget.read;
    if (read == AdminOwnerRead.routeMissing) return const SizedBox.shrink();
    return Focus(
      focusNode: _focus,
      // The card's own node in the tree a screen reader walks; the title,
      // the rows and the buttons under it stay the nodes they were.
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        child: _card(read),
      ),
    );
  }

  Widget _card(AdminOwnerRead read) {
    return AdminDetailCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            headingLevel: 2,
            child: Text(kOwnerCardTitle, style: AppTextStyles.titleSmall),
          ),
          ...switch (read) {
            AdminOwnerRead.idle || AdminOwnerRead.loading => const [
              _gap,
              AppSkeleton(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SkeletonBar(widthFactor: 0.7),
                    SizedBox(height: AppTheme.spacingS),
                    SkeletonBar(widthFactor: 0.45),
                  ],
                ),
              ),
            ],
            // The line brings its own gap above it.
            AdminOwnerRead.failed => [
              InlineFeedback(
                kOwnerNotLoaded,
                action: switch (widget.onRetry) {
                  final retry? => SnackAction(
                    label: kOwnerRetry,
                    onPressed: () => _retry(retry),
                  ),
                  null => null,
                },
              ),
            ],
            AdminOwnerRead.loaded => [_gap, ..._contact(widget.owner)],
            // Returned in `build`: the card is not drawn.
            AdminOwnerRead.routeMissing => const <Widget>[],
          },
        ],
      ),
    );
  }

  static const _gap = SizedBox(height: AppTheme.spacingS);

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
      _Row(
        label: kOwnerCardEmail,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AdminOwnerEmailRow(email: email),
            for (final mark in marks) ...[
              const SizedBox(height: AppTheme.spacingXS),
              AdminOwnerMark(mark),
              if (kOwnerMarkMeanings[mark] case final meaning?) ...[
                const SizedBox(height: AppTheme.spacingXS),
                Text(meaning, style: AdminOwnerCard.meaningStyle),
              ],
            ],
          ],
        ),
      ),
      const SizedBox(height: AppTheme.spacingSM),
      _Row(
        label: kOwnerCardPhone,
        child: phone == null
            ? Text(kOwnerUnknown, style: AdminOwnerContact.phoneStyle)
            : AdminOwnerPhoneRow(phone: phone),
      ),
    ];
  }
}

/// A label over its value, as [AdminProfileCard] draws its rows: the two
/// cards of the salon's page read as one.
class _Row extends StatelessWidget {
  const _Row({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: AdminProfileCard.labelStyle),
      child,
    ],
  );
}

String? _nonBlank(String? value) =>
    value == null || value.trim().isEmpty ? null : value;
