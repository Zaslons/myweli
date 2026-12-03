import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:myweli/widgets/common/brand_loader.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/auth/reload_on_sign_in.dart';
import '../../core/config/app_config.dart';
import '../../core/di/dependency_injection.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/text_styles.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/mobile_money.dart';
import '../../core/utils/pop_own_route.dart';
import '../../core/utils/salon_id.dart';
import '../../models/locality.dart';
import '../../providers/appointment_provider.dart';
import '../../providers/locality_provider.dart';
import '../common/app_button.dart';
import '../common/app_snack_bar.dart';
import '../common/inline_feedback.dart';
import '../provider/image_picker_sheet.dart';
import '../provider/mock_image_picker_sheet.dart';

/// Opens the deposit hand-off sheet in **book mode**: the deposit is paid
/// **directly to the salon** (Wave deep link or copy-number) — Myweli holds
/// nothing — and the (pending) booking is created on confirm. The screenshot is
/// optional here (it can be sent later from the appointment). Returns true once
/// the booking is created. [onAsked] is handed each booking as it is sent: the
/// sheet can be closed by hand while one is out, and it is still being made.
Future<bool?> showDepositPaymentSheet(
  BuildContext context, {
  required double depositAmount,
  required double balanceDue,
  required SalonId providerId,
  required String providerName,
  required List<String> serviceIds,
  required DateTime appointmentDateTime,
  String? depositOperator,
  String? depositCountryCode,
  String? depositNumber,
  String? currency,
  String? artistId,
  String? notes,
  void Function(Future<bool> booking)? onAsked,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _DepositPaymentSheet(
      depositAmount: depositAmount,
      balanceDue: balanceDue,
      providerId: providerId,
      providerName: providerName,
      serviceIds: serviceIds,
      appointmentDateTime: appointmentDateTime,
      depositOperator: depositOperator,
      depositCountryCode: depositCountryCode,
      depositNumber: depositNumber,
      currency: currency,
      artistId: artistId,
      notes: notes,
      onAsked: onAsked,
    ),
  );
}

/// Opens the deposit sheet in **submit mode** (pay-later): the booking already
/// exists, so confirming attaches the screenshot to [appointmentId] instead of
/// creating a booking. Returns true once the proof is attached.
Future<bool?> showDepositSubmitSheet(
  BuildContext context, {
  required String appointmentId,
  required double depositAmount,
  required double balanceDue,
  required String providerName,
  String? depositOperator,
  String? depositCountryCode,
  String? depositNumber,
  String? currency,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _DepositPaymentSheet(
      appointmentId: appointmentId,
      depositAmount: depositAmount,
      balanceDue: balanceDue,
      providerName: providerName,
      depositOperator: depositOperator,
      depositCountryCode: depositCountryCode,
      depositNumber: depositNumber,
      currency: currency,
    ),
  );
}

class _DepositPaymentSheet extends StatefulWidget {
  final double depositAmount;
  final double balanceDue;
  final String providerName;

  /// The operator id from the salon country's catalog (multi-pays MP2) —
  /// label + deep link resolve from `LocalityProvider`, never a client enum.
  final String? depositOperator;
  final String? depositCountryCode;
  final String? depositNumber;

  /// The salon's ISO-4217 currency (multi-pays §4; null → XOF).
  final String? currency;

  /// Submit mode (pay-later) when non-null; book mode otherwise.
  final String? appointmentId;

  // Book-mode only.
  final SalonId? providerId;
  final List<String>? serviceIds;
  final DateTime? appointmentDateTime;
  final String? artistId;
  final String? notes;
  final void Function(Future<bool> booking)? onAsked;

  const _DepositPaymentSheet({
    required this.depositAmount,
    required this.balanceDue,
    required this.providerName,
    this.depositOperator,
    this.depositCountryCode,
    this.depositNumber,
    this.currency,
    this.appointmentId,
    this.providerId,
    this.serviceIds,
    this.appointmentDateTime,
    this.artistId,
    this.notes,
    this.onAsked,
  });

  bool get isSubmitMode => appointmentId != null;

  @override
  State<_DepositPaymentSheet> createState() => _DepositPaymentSheetState();
}

class _DepositPaymentSheetState extends State<_DepositPaymentSheet>
    with
        ReloadOnSignIn<_DepositPaymentSheet>,
        CloseForSomeoneElse<_DepositPaymentSheet> {
  /// A6: feedback raised while this sheet is open renders INSIDE it — a
  /// snackbar here is invisible to a screen reader and hidden by the scrim.
  (String, SnackKind)? _feedback;

  /// The private object key returned by the upload (sent to the backend).
  @override
  void initState() {
    super.initState();
    // Best-effort catalog load for the operator label/deep link.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<LocalityProvider>().ensureLoaded();
    });
  }

  String? _screenshotKey;

  /// The just-picked local file, used only to preview the attachment.
  String? _localPreviewPath;
  bool _uploading = false;
  bool _booking = false;
  String? _error;

  bool get _hasHandle => (widget.depositNumber ?? '').trim().isNotEmpty;

  /// The catalog entry for the salon's operator (multi-pays MP2). Null while
  /// the tree loads / on failure — the copy-number flow (the guaranteed
  /// fallback) never depends on it.
  MomoOperatorInfo? _operatorInfo(BuildContext context) =>
      context.watch<LocalityProvider>().operatorInfo(
        widget.depositOperator,
        countryCode: widget.depositCountryCode,
      );

  Future<void> _payWithWave() async {
    final uri = waveDeepLink(
      number: widget.depositNumber!,
      amount: widget.depositAmount,
    );
    if (uri == null) return;
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else if (mounted) {
      // A6: inside a sheet, a snackbar is pruned by the modal barrier and
      // painted under the scrim — the message belongs here.
      setState(() => _feedback = ('Impossible d’ouvrir Wave', SnackKind.error));
    }
  }

  void _copyNumber() {
    Clipboard.setData(ClipboardData(text: widget.depositNumber!));
    setState(() => _feedback = ('Numéro copié', SnackKind.success));
  }

  Future<void> _attachScreenshot() async {
    final String? source;
    if (AppConfig.useApiBackend) {
      source = await showImagePicker(context);
    } else {
      source = await showMockImagePicker(context);
    }
    if (source == null || !mounted) return;
    setState(() {
      _uploading = true;
      _error = null;
    });
    // Upload to PRIVATE storage; we keep only the returned key (proof is never
    // public). Preview uses the local file we just picked.
    final res = await serviceLocator.appointmentService.uploadDepositScreenshot(
      source: source,
    );
    if (!mounted) return;
    setState(() {
      _uploading = false;
      if (res.success && res.data != null) {
        _screenshotKey = res.data;
        _localPreviewPath = source;
      } else {
        _error = res.error ?? 'Échec de l’envoi de la capture';
      }
    });
  }

  Future<void> _markPaid() async {
    // The proof IS the submission in submit mode, so its absence is a fault,
    // not a reason to go inert (§14 rule 5).
    if (widget.isSubmitMode && _screenshotKey == null) {
      setState(
        () => _error = 'Ajoutez la capture d’écran du paiement pour l’envoyer.',
      );
      return;
    }
    setState(() {
      _booking = true;
      _error = null;
    });
    final provider = context.read<AppointmentProvider>();
    final Future<bool> asking;
    if (widget.isSubmitMode) {
      asking = provider.submitDeposit(
        appointmentId: widget.appointmentId!,
        screenshotKey: _screenshotKey!,
      );
    } else {
      asking = provider.bookAppointment(
        providerId: widget.providerId!,
        serviceIds: widget.serviceIds!,
        appointmentDateTime: widget.appointmentDateTime!,
        artistId: widget.artistId,
        notes: widget.notes,
        depositAmount: widget.depositAmount,
        depositScreenshotUrl: _screenshotKey,
      );
    }
    widget.onAsked?.call(asking);
    final ok = await asking;
    if (!mounted) return;
    if (ok) {
      closeOwnSheet(context, true);
    } else {
      setState(() {
        _booking = false;
        _error =
            provider.error ??
            (widget.isSubmitMode
                ? 'Erreur lors de l’envoi de l’acompte'
                : 'Erreur lors de la réservation');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.secondary,
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppTheme.radiusXXL),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            AppTheme.spacingL,
            AppTheme.spacingL,
            AppTheme.spacingL,
            AppTheme.spacingL + MediaQuery.of(context).viewInsets.bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.isSubmitMode ? 'Envoyer l’acompte' : 'Payer l’acompte',
                style: AppTextStyles.titleMedium,
              ),
              const SizedBox(height: AppTheme.spacingXS),
              Text(
                'Versé directement au salon. MyWeli ne prélève rien.',
                style: AppTextStyles.bodySmall.copyWith(
                  color: AppColors.textTertiary,
                ),
              ),
              const SizedBox(height: AppTheme.spacingM),
              Container(
                padding: const EdgeInsets.all(AppTheme.spacingM),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Acompte',
                      style: AppTextStyles.bodySmall.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                    Text(
                      Formatters.formatCurrency(
                        widget.depositAmount,
                        currency: widget.currency,
                      ),
                      style: AppTextStyles.headlineMedium,
                    ),
                    Text(
                      'Solde ${Formatters.formatCurrency(widget.balanceDue, currency: widget.currency)} à régler au salon',
                      style: AppTextStyles.bodySmall.copyWith(
                        color: AppColors.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppTheme.spacingM),
              if (_feedback != null)
                InlineFeedback(_feedback!.$1, kind: _feedback!.$2),
              if (_hasHandle) ...[
                if (deepLinkKindIsWave(
                  _operatorInfo(context)?.deepLinkKind,
                )) ...[
                  AppButton(text: 'Payer avec Wave', onPressed: _payWithWave),
                  const SizedBox(height: AppTheme.spacingS),
                ],
                InkWell(
                  onTap: _copyNumber,
                  borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
                  child: Container(
                    padding: const EdgeInsets.all(AppTheme.spacingM),
                    decoration: BoxDecoration(
                      border: Border.all(color: AppColors.border),
                      borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${_operatorInfo(context)?.label ?? 'Mobile Money'} · ${widget.providerName}',
                                style: AppTextStyles.bodySmall.copyWith(
                                  color: AppColors.textTertiary,
                                ),
                              ),
                              Text(
                                widget.depositNumber!,
                                style: AppTextStyles.bodyMedium,
                              ),
                            ],
                          ),
                        ),
                        Text(
                          'Copier',
                          style: AppTextStyles.bodySmall.copyWith(
                            color: AppColors.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ] else
                Text(
                  'Ce salon n’a pas encore configuré de compte pour l’acompte. '
                  'Contactez-le directement.',
                  style: AppTextStyles.bodySmall.copyWith(
                    color: AppColors.textTertiary,
                  ),
                ),
              const SizedBox(height: AppTheme.spacingM),
              _screenshotRow(),
              // A7: this sheet carried TWO inline error surfaces — the A6
              // `_feedback` record at the top (which knows its kind) and this
              // hand-rolled red Text near the button (which did not, and was
              // not a live region). One vocabulary now; the message stays here,
              // beside the screenshot row it is usually about.
              InlineFeedback(_error),
              const SizedBox(height: AppTheme.spacingL),
              AppButton(
                text: widget.isSubmitMode
                    ? 'Envoyer l’acompte'
                    : 'J’ai payé l’acompte',
                isLoading: _booking,
                // §14 rule 5: work-in-progress only. The missing screenshot
                // used to leave the primary button dead with no explanation
                // anywhere near it — the nearest prose was the reassurance
                // about the salon confirming.
                onPressed: (_booking || _uploading) ? null : _markPaid,
              ),
              const SizedBox(height: AppTheme.spacingS),
              Text(
                widget.isSubmitMode
                    ? 'Le salon confirmera après réception de l’acompte.'
                    : 'Le salon confirmera après réception. Statut : en attente.',
                textAlign: TextAlign.center,
                style: AppTextStyles.bodySmall.copyWith(
                  color: AppColors.textTertiary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _screenshotRow() {
    if (_screenshotKey != null && _localPreviewPath != null) {
      return Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
            child: SizedBox(
              width: 48,
              height: 48,
              child: _localPreviewPath!.startsWith('asset:')
                  ? Image.asset(
                      _localPreviewPath!.substring('asset:'.length),
                      fit: BoxFit.cover,
                    )
                  : Image.file(File(_localPreviewPath!), fit: BoxFit.cover),
            ),
          ),
          const SizedBox(width: AppTheme.spacingM),
          const Expanded(child: Text('Capture jointe')),
          TextButton(
            onPressed: () => setState(() {
              _screenshotKey = null;
              _localPreviewPath = null;
            }),
            child: const Text('Retirer'),
          ),
        ],
      );
    }
    return InkWell(
      onTap: _uploading ? null : _attachScreenshot,
      borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
      child: Container(
        padding: const EdgeInsets.all(AppTheme.spacingM),
        decoration: BoxDecoration(
          border: Border.all(color: AppColors.borderStrong),
          borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
        ),
        child: Row(
          children: [
            if (_uploading)
              const SizedBox(
                width: 18,
                height: 18,
                child: BrandLoader(size: AppTheme.iconS, fast: true),
              )
            else
              const Icon(
                Icons.attachment,
                size: AppTheme.iconS,
                color: AppColors.textSecondary,
              ),
            const SizedBox(width: AppTheme.spacingM),
            Expanded(
              child: Text(
                widget.isSubmitMode
                    ? 'Joindre une capture du paiement'
                    : 'Joindre une capture du paiement (optionnel)',
                style: AppTextStyles.bodySmall.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
