import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/text_styles.dart';
import '../../models/appointment.dart';

/// What was written on a booking, whole, on its page in MyWeli Pro
/// (docs/design/salon-sees-booking-note.md §3, SYSTEM.md §11.1).
///
/// The server always sent it, and no salon screen drew it: an allergy written
/// by a client was read by nobody. **Never cut here** — it wraps, and keeps the
/// line breaks it was written with. **No note, no block.**
class BookingNote extends StatelessWidget {
  const BookingNote({super.key, required this.booking});

  final Appointment booking;

  /// Whose words these are: the client's, or the salon's own on a booking it
  /// entered itself.
  static String labelOf(Appointment booking) =>
      booking.isSalonEntered ? 'Note du salon' : 'Note du client';

  @override
  Widget build(BuildContext context) {
    final note = booking.writtenNote;
    if (note == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: AppTheme.spacingM),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            labelOf(booking),
            style: AppTextStyles.titleMedium.copyWith(
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: AppTheme.spacingS),
          Text(
            note,
            style: AppTextStyles.bodyLarge.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
