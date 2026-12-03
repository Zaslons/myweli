import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/text_styles.dart';
import '../../core/utils/external_link.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/text_fit.dart';
import '../../models/appointment.dart';
import '../../providers/pro_booking_provider.dart';
import '../common/app_button.dart';
import '../common/app_skeleton.dart';

/// « Téléphone », on a booking's page in MyWeli Pro: the number to reach its
/// client and the two ways to use it
/// (docs/design/client-phone-for-salon.md §3.5, SYSTEM.md §11.1).
///
/// | The number is | The line under it |
/// |---|---|
/// | the client's own, unproven | « Donné par le client, non vérifié » |
/// | the client's own, proven | « Numéro du compte client », the card's words |
/// | typed by the salon, for a walk-in | none |
///
/// Only the read of the ONE booking brings a client's own number, so it can
/// still be on its way, or have failed, under a booking that shows. A walk-in's
/// is on the row already, and waits for nothing. **No number, no block.**
class BookingContact extends StatelessWidget {
  const BookingContact({
    super.key,
    required this.booking,
    required this.read,
    required this.onRetry,
  });

  final Appointment booking;
  final ProBookingRead read;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final contact = booking.clientContact;
    final typed = booking.clientPhone ?? '';
    final phone = contact?.phone ?? (typed.isEmpty ? null : typed);

    final List<Widget> content;
    if (phone != null) {
      content = _number(
        context,
        phone,
        note: switch (contact?.verified) {
          null => null,
          true => 'Numéro du compte client',
          false => 'Donné par le client, non vérifié',
        },
      );
    } else if (booking.isSalonEntered || read == ProBookingRead.done) {
      return const SizedBox.shrink();
    } else if (read == ProBookingRead.failed) {
      content = [
        Text(
          'Numéro non chargé.',
          style: AppTextStyles.bodyMedium.copyWith(
            color: AppColors.textSecondary,
          ),
        ),
        TextButton(
          onPressed: onRetry,
          // In line with the sentence it answers, at the 48dp floor (§13.2).
          style: TextButton.styleFrom(
            padding: EdgeInsets.zero,
            minimumSize: const Size.square(kMinInteractiveDimension),
          ),
          child: const Text('Réessayer'),
        ),
      ];
    } else {
      content = const [
        AppSkeleton(
          label: 'Chargement du numéro…',
          child: SkeletonBar(widthFactor: 0.6),
        ),
      ];
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: AppTheme.spacingM),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Téléphone',
            style: AppTextStyles.titleMedium.copyWith(
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: AppTheme.spacingS),
          ...content,
        ],
      ),
    );
  }

  List<Widget> _number(BuildContext context, String phone, {String? note}) {
    // Read grouped, used as stored: both buttons take [phone].
    final shown = Formatters.formatPhoneNumber(phone);
    return [
      // The page's values are `bodyLarge`. At 200 % on a 360dp phone this one
      // is wider than its card, and a phone number stays on one line while the
      // screen can give it one (§13.3): it takes the next size down, the
      // client card's, which fits.
      LayoutBuilder(
        builder: (context, box) {
          final whole =
              TextFit.of(context).lineWidth(shown, AppTextStyles.bodyLarge) +
                  TextFit.slack <=
              box.maxWidth;
          return Text(
            shown,
            style: (whole ? AppTextStyles.bodyLarge : AppTextStyles.bodyMedium)
                .copyWith(color: AppColors.textSecondary),
          );
        },
      ),
      if (note != null) ...[
        const SizedBox(height: AppTheme.spacingXS),
        Text(
          note,
          style: AppTextStyles.bodySmall.copyWith(
            color: AppColors.textTertiary,
          ),
        ),
      ],
      const SizedBox(height: AppTheme.spacingSM),
      // The client app's own pair for calling a salon (appointment detail).
      Wrap(
        spacing: AppTheme.spacingS,
        runSpacing: AppTheme.spacingS,
        children: [
          AppButton(
            text: 'Appeler',
            icon: Icons.phone,
            type: AppButtonType.secondary,
            isFullWidth: false,
            onPressed: () => callPhone(context, phone),
          ),
          AppButton(
            text: 'WhatsApp',
            icon: Icons.chat_outlined,
            type: AppButtonType.secondary,
            isFullWidth: false,
            onPressed: () => chatOnWhatsApp(context, phone),
          ),
        ],
      ),
    ];
  }
}
