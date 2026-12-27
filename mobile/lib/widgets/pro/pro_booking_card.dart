import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/text_styles.dart';
import '../../core/utils/booked_service_names.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/status_colors.dart';
import '../../core/utils/status_labels.dart';
import '../../models/appointment.dart';
import '../../providers/pro_auth_provider.dart';
import '../common/app_card.dart';
import '../common/app_chip.dart';

/// A booking on « Calendrier » and in the list of MyWeli Pro: when, who, what
/// was booked, for how much, and where it stands (docs/design/pro-cards-name-
/// services.md §3.3, SYSTEM.md §11.1). [title] is the « when »: the time under
/// a chosen day, the date and the time in the list.
///
/// **Nothing stands beside the text.** The status used to, and at 200 % on a
/// 360dp phone it left 100dp: « 1 servic / e », « 180 00 / 0 FCFA », and a
/// client with an absence lost their name. It goes beside the price, and under
/// it when both do not fit. Nothing is cut: every line wraps.
class ProBookingCard extends StatelessWidget {
  const ProBookingCard({
    super.key,
    required this.booking,
    required this.title,
    required this.onTap,
  });

  final Appointment booking;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // Watched: a service renamed in « Services » is renamed here too.
    final auth = context.watch<ProAuthProvider>();
    final services = bookedServiceNamesIn(auth.activeSalon, booking).join(', ');
    final absences = booking.clientNoShowCount ?? 0;
    final body = AppTextStyles.bodyMedium.copyWith(
      color: AppColors.textPrimary,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: AppTheme.spacingM),
      child: AppCard(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: AppTextStyles.titleMedium.copyWith(
                color: AppColors.textPrimary,
              ),
            ),
            Text(
              booking.clientDisplayName ?? booking.clientName ?? 'Client',
              style: body,
            ),
            if (services.isNotEmpty)
              Text(
                services,
                style: body.copyWith(color: AppColors.textSecondary),
              ),
            const SizedBox(height: AppTheme.spacingXS),
            // A `Wrap` shrink-wraps: without the width, `spaceBetween` has no
            // room to share.
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppTheme.spacingS,
                runSpacing: AppTheme.spacingXS,
                children: [
                  Text(
                    Formatters.formatCurrency(
                      booking.totalPrice,
                      // The booking's own currency first (appointment-currency-
                      // stamp.md §5.3): the salon's today is only the fallback.
                      currency: booking.currency ?? auth.salonCurrency,
                    ),
                    style: body,
                  ),
                  Wrap(
                    spacing: AppTheme.spacingXS,
                    runSpacing: AppTheme.spacingXS,
                    children: [
                      AppChip.status(
                        label: StatusLabels.of(booking.status),
                        tone: appointmentStatusTone(booking.status),
                      ),
                      if (absences >= 1)
                        AppChip.status(
                          label: Formatters.count(
                            absences,
                            'absence',
                            'absences',
                          ),
                          tone: absences >= 2
                              ? AppChipTone.error
                              : AppChipTone.neutral,
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
