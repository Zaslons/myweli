import 'package:flutter/material.dart';

import '../../core/theme/colors.dart';
import '../../core/theme/text_styles.dart';
import '../../core/utils/formatters.dart';
import '../common/inline_feedback.dart';

/// The number the salon will see on this booking, on « Confirmer »
/// (decision 319 — docs/design/client-phone-for-salon.md §3.5).
///
/// Nothing verifies a number while SMS is off, and the likeliest wrong one is a
/// typo: showing it back to the person who typed it, with the way to change it,
/// is the only check there is. The website's booking has its own field for it.
///
/// **Without a number**, it asks for one. [missing] — « Confirmer » pressed all
/// the same — is that line as the form's error, and nothing is booked: the
/// button itself is never greyed out (SYSTEM.md §14 rule 5).
class BookingPhoneLine extends StatelessWidget {
  const BookingPhoneLine({
    super.key,
    required this.phone,
    required this.missing,
    required this.onEdit,
    this.askFocus,
  });

  static const String ask =
      'Ajoutez votre numéro : le salon en a besoin pour vous joindre.';

  /// The account's, as stored; empty when there is none.
  final String phone;
  final bool missing;

  /// Opens « Modifier le profil ». Null while the booking is being sent.
  final VoidCallback? onEdit;

  /// « Ajouter »'s: where a refused « Confirmer » puts the focus, on the way to
  /// put it right (SYSTEM.md §14 rule 5).
  final FocusNode? askFocus;

  @override
  Widget build(BuildContext context) {
    if (phone.isNotEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Le salon pourra vous joindre au',
            style: AppTextStyles.bodyMedium.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
          // The number has a line of its own, so it never breaks inside the
          // sentence; « Modifier » goes under it when the two cannot share one
          // (§13.3 — the control beside a value moves first).
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  Formatters.formatPhoneNumber(phone),
                  style: AppTextStyles.bodyLarge.copyWith(
                    color: AppColors.textPrimary,
                  ),
                ),
                _edit('Modifier', 'Modifier le numéro'),
              ],
            ),
          ),
        ],
      );
    }
    if (missing) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          // Its own `action` would speak as « Ajouter » alone.
          const InlineFeedback(ask),
          _edit('Ajouter', 'Ajouter votre numéro', focus: askFocus),
        ],
      );
    }
    return SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            ask,
            style: AppTextStyles.bodyMedium.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
          _edit('Ajouter', 'Ajouter votre numéro', focus: askFocus),
        ],
      ),
    );
  }

  /// The visible word is in the spoken label (WCAG 2.5.3), which says what it
  /// changes: the page has other things to modify.
  Widget _edit(String label, String spoken, {FocusNode? focus}) => TextButton(
    onPressed: onEdit,
    focusNode: focus,
    // In line with the text it belongs to, on whichever side it lands.
    style: TextButton.styleFrom(
      padding: EdgeInsets.zero,
      minimumSize: const Size.square(kMinInteractiveDimension),
    ),
    child: Text(label, semanticsLabel: spoken),
  );
}
