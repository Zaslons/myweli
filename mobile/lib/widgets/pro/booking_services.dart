import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/text_styles.dart';
import '../../core/utils/booked_service_names.dart';
import '../../core/utils/text_fit.dart';
import '../../models/appointment.dart';
import '../../models/provider.dart';

/// What was booked, one service per line, on a booking's page in MyWeli Pro
/// (docs/design/pro-booking-names-services.md §3, SYSTEM.md §11.1).
///
/// The page said who comes, when, and for how much, and never for what.
/// **Never cut here** — a name wraps. **No service, no block.**
///
/// The names come from the salon the session holds, never from the catalogue's
/// own read (`ProServiceProvider`): a Collaborateur is refused that one.
class BookingServices extends StatelessWidget {
  const BookingServices({
    super.key,
    required this.booking,
    required this.salon,
  });

  final Appointment booking;

  /// The salon the session holds. Another one than [booking]'s says nothing
  /// about it.
  final Provider? salon;

  @override
  Widget build(BuildContext context) {
    final names = bookedServiceNames(
      booking,
      salonServices: salon?.id == booking.providerId ? salon?.services : null,
    );
    if (names.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: AppTheme.spacingM),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Prestations',
            style: AppTextStyles.titleMedium.copyWith(
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: AppTheme.spacingS),
          // The page's values are `bodyLarge`. At 200 % on a 360dp phone one
          // word of a real name (« Photorajeunissement ») is wider than the
          // card, and a word is not broken while the screen can hold it
          // (§13.3): the names take the next size down together, as
          // « Téléphone » does under them.
          LayoutBuilder(
            builder: (context, box) {
              final whole = TextFit.of(context).holds(box.maxWidth, [
                for (final name in names)
                  (text: name, style: AppTextStyles.bodyLarge),
              ]);
              final style =
                  (whole ? AppTextStyles.bodyLarge : AppTextStyles.bodyMedium)
                      .copyWith(color: AppColors.textSecondary);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final (i, name) in names.indexed) ...[
                    if (i > 0) const SizedBox(height: AppTheme.spacingXS),
                    Text(name, style: style),
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
