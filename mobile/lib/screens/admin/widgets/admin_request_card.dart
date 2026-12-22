import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/text_styles.dart';
import '../../../core/utils/text_fit.dart';
import '../../../models/salon_validation.dart';
import '../../../providers/admin/admin_provider_detail_provider.dart';
import '../../../widgets/common/app_button.dart';
import 'admin_detail_widgets.dart';
import 'admin_read_card.dart';
import 'status_chip.dart';

const kRequestCardTitle = 'Demande de mise en ligne';
const kRequestNotLoaded = 'Demande non chargée.';
const kOpenRequest = 'Ouvrir la demande';

/// « Demande de mise en ligne », on a salon's page
/// (docs/design/admin-salon-page-offer-payment.md §2.4; SYSTEM.md §11.2): the
/// request's state, as the request's own page draws it, and « Ouvrir la
/// demande » — also for a salon that never asked, whose page then shows it as
/// a validation would see it.
class AdminRequestCard extends StatelessWidget {
  const AdminRequestCard({
    super.key,
    required this.read,
    required this.onOpen,
    this.validation,
    this.onRetry,
  });

  final AdminSalonViewRead read;

  /// Null once [read] is `loaded`: the salon never asked.
  final SalonValidation? validation;
  final VoidCallback onOpen;
  final VoidCallback? onRetry;

  /// Whether a card [cardWidth] wide draws the state's pill and « Ouvrir la
  /// demande » each whole on one line: neither may break (SYSTEM.md §13.3).
  static bool holds(
    BuildContext context,
    TextFit fit,
    double cardWidth,
    SalonValidation? validation,
  ) =>
      fit.lineWidth(
                StatusChip.forValidation(validation).label,
                AppTextStyles.bodySmall,
              ) +
              2 * AppTheme.spacingSM +
              TextFit.slack <=
          cardWidth - AdminDetailCard.inset &&
      AdminReadCard.holdsButton(context, fit, cardWidth, kOpenRequest);

  @override
  Widget build(BuildContext context) => AdminReadCard(
    title: kRequestCardTitle,
    read: read,
    skeleton: const [0.5],
    failed: kRequestNotLoaded,
    onRetry: onRetry,
    content: (_) => [
      StatusChip.forValidation(validation),
      const SizedBox(height: AppTheme.spacingXS),
      AppButton(
        text: kOpenRequest,
        type: AppButtonType.text,
        isFullWidth: false,
        onPressed: onOpen,
      ),
    ],
  );
}
