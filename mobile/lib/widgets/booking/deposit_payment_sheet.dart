import 'dart:async';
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
import '../../core/utils/deposit_refusal.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/mobile_money.dart';
import '../../core/utils/pop_own_route.dart';
import '../../models/locality.dart';
import '../../providers/appointment_provider.dart';
import '../../providers/locality_provider.dart';
import '../common/app_button.dart';
import '../common/app_snack_bar.dart';
import '../common/inline_feedback.dart';
import '../common/reveal_when_shown.dart';
import '../provider/image_picker_sheet.dart';
import '../provider/mock_image_picker_sheet.dart';

/// What the sheet says first when it opens right after a booking
/// (docs/design/client-book-then-deposit.md §2, decision 416).
const kDepositJustBooked =
    'Créneau réservé. Il reste l’acompte à régler au salon.';

/// Opens the deposit sheet for a booking that EXISTS
/// (docs/design/client-book-then-deposit.md): the deposit is paid **directly
/// to the salon** (Wave deep link or copy-number) — MyWeli holds nothing — and
/// « Envoyer l’acompte » attaches the capture to [appointmentId].
///
/// Answers how it ended ([DepositEnd]) once nothing of it is still out, and
/// **whichever way it was closed** — its buttons, the scrim, a drag, the
/// system's back:
///
/// - sent;
/// - not sent, and still to send;
/// - refused for good, said by the window: once the server answers that the
///   booking's time has come, or that it is no longer waiting, the window
///   stops offering the payment and the sending and says why
///   (docs/design/deposit-proof-late-or-not-due.md §3.3);
/// - refused for good after she closed the window with her capture still
///   leaving: the page that opened it says why.
///
/// **The booking comes first, always** (decision 416). This sheet used to make
/// it, on « J’ai payé l’acompte »: a time taken while she paid, or the app left
/// in Wave, was money sent to the salon for a booking nobody had received.
///
/// - [justBooked]: opened by « Confirmer » as the booking is made — it says so
///   first, and offers « Plus tard » (the appointment keeps « Envoyer
///   l’acompte » until its time).
///
/// **A capture still leaving is waited for here**, after the window is gone:
/// it is being sent, and the caller is told what it came to. Every page that
/// opens the window gets that, not only the one that remembered to ask.
Future<DepositEnd> showDepositSheet(
  BuildContext context, {
  required String appointmentId,
  required double depositAmount,
  required double balanceDue,
  required String providerName,
  String? depositOperator,
  String? depositCountryCode,
  String? depositNumber,
  String? currency,
  bool justBooked = false,
}) async {
  // The sending still out, if any; and whether the window showed its closed
  // state. Both are read when the window is gone, however it went.
  Future<DepositSending>? out;
  var saidWhy = false;
  final sent = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    // It can be as tall as the screen at 200 % text: never under the clock.
    useSafeArea: true,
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
      justBooked: justBooked,
      onAsked: (sending) {
        out = sending;
        unawaited(
          sending.whenComplete(() {
            if (identical(out, sending)) out = null;
          }),
        );
      },
      onClosedForGood: () => saidWhy = true,
    ),
  );
  if (sent == true) return const DepositEnd.sent();
  if (saidWhy) return const DepositEnd.closed();
  // Closed by hand with her capture still out: it is being sent, and is
  // waited for — the page that opened this stays busy until it knows.
  final sending = out;
  if (sending == null) return const DepositEnd.notSent();
  final result = await sending;
  if (result.sent) return const DepositEnd.sent();
  final refusal = result.closedFor;
  return refusal == null
      ? const DepositEnd.notSent()
      : DepositEnd.refused(refusal);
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

  /// The booking the capture is attached to.
  final String appointmentId;

  /// Opened as the booking was made: it says so, and offers « Plus tard ».
  final bool justBooked;

  /// Handed each sending as it leaves: the sheet can be closed by hand while
  /// one is out, and the capture is still being sent.
  final void Function(Future<DepositSending> sending)? onAsked;

  /// Called when the sheet shows its closed state: the window said why.
  final VoidCallback? onClosedForGood;

  const _DepositPaymentSheet({
    required this.appointmentId,
    required this.depositAmount,
    required this.balanceDue,
    required this.providerName,
    this.depositOperator,
    this.depositCountryCode,
    this.depositNumber,
    this.currency,
    this.justBooked = false,
    this.onAsked,
    this.onClosedForGood,
  });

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
  bool _sending = false;
  String? _error;

  /// The server refused her capture **for good**, and this is why: from then
  /// on the sheet offers no payment and no sending — neither can lead
  /// anywhere — and holds only this sentence and « Fermer »
  /// (docs/design/deposit-proof-late-or-not-due.md §3.3). No « Réessayer »:
  /// a retry is for a failure that retrying can fix (SYSTEM.md §12).
  String? _closedFor;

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

  Future<void> _send() async {
    // The proof IS the submission, so its absence is a fault, not a reason to
    // go inert (§14 rule 5).
    if (_screenshotKey == null) {
      setState(
        () => _error = 'Ajoutez la capture d’écran du paiement pour l’envoyer.',
      );
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    final provider = context.read<AppointmentProvider>();
    final sending = provider.submitDeposit(
      appointmentId: widget.appointmentId,
      screenshotKey: _screenshotKey!,
    );
    widget.onAsked?.call(sending);
    final result = await sending;
    if (!mounted) return;
    if (result.sent) {
      closeOwnSheet(context, true);
      return;
    }
    // The server's code decides, never the phone's clock: a phone that runs
    // early would close a sheet that could still send.
    final closedFor = result.closedFor;
    setState(() {
      _sending = false;
      if (closedFor == null) {
        // Every other failure: the sheet stays as it is, for another try.
        _error = provider.error ?? 'Erreur lors de l’envoi de l’acompte';
      } else {
        _closedFor = closedFor;
        _feedback = null;
      }
    });
    if (closedFor != null) widget.onClosedForGood?.call();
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
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Above what scrolls, as the commune and salon pickers have it: at
            // 200 % text the sheet is as tall as the screen and a drag scrolls
            // it, so « Fermer » is the way out that is always in view.
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppTheme.spacingL,
                AppTheme.spacingM,
                AppTheme.spacingS,
                0,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      headingLevel: 1,
                      child: const Text(
                        'Envoyer l’acompte',
                        style: AppTextStyles.titleMedium,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Fermer',
                    icon: const Icon(Icons.close),
                    onPressed: () => closeOwnSheet(context),
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  AppTheme.spacingL,
                  0,
                  AppTheme.spacingL,
                  AppTheme.spacingL + MediaQuery.of(context).viewInsets.bottom,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: _closedFor != null
                      ? _closedBody(context)
                      : _body(context),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Refused for good: the sentence, and the way out. Nothing that pays or
  /// sends, and none of the open sheet's other lines — « Créneau réservé. Il
  /// reste l’acompte à régler au salon. » would be false on a booking that
  /// was cancelled meanwhile.
  List<Widget> _closedBody(BuildContext context) => [
    // A live region: it takes the place of everything she was looking at.
    InlineFeedback(_closedFor),
    const SizedBox(height: AppTheme.spacingM),
    AppButton(
      text: 'Fermer',
      type: AppButtonType.text,
      onPressed: () => closeOwnSheet(context),
    ),
  ];

  List<Widget> _body(BuildContext context) => [
    // First, and before any payment is offered: the time is hers.
    if (widget.justBooked)
      const Padding(
        padding: EdgeInsets.only(bottom: AppTheme.spacingS),
        child: InlineFeedback(kDepositJustBooked, kind: SnackKind.success),
      ),
    Text(
      'Versé directement au salon. MyWeli ne prélève rien.',
      style: AppTextStyles.bodySmall.copyWith(color: AppColors.textTertiary),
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
    // Above the controls that raise it, so above what is on screen once the
    // sheet is scrolled: brought into view, as the fault below is.
    if (_feedback != null)
      RevealWhenShown(
        message: _feedback!.$1,
        child: InlineFeedback(_feedback!.$1, kind: _feedback!.$2),
      ),
    if (_hasHandle) ...[
      if (deepLinkKindIsWave(_operatorInfo(context)?.deepLinkKind)) ...[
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
      // A salon cannot ask for a deposit without an account (the server
      // refuses the policy): this is one that turned deposits off, and cleared
      // its number, while she still owed one. Her appointment has « Appeler »
      // and « WhatsApp » (client-book-then-deposit.md §1).
      Text(
        'Ce salon n’a pas encore configuré de compte pour l’acompte. '
        'Contactez-le directement.',
        style: AppTextStyles.bodySmall.copyWith(color: AppColors.textTertiary),
      ),
    const SizedBox(height: AppTheme.spacingM),
    _screenshotRow(),
    // A7: this sheet carried TWO inline error surfaces — the A6 `_feedback`
    // record at the top (which knows its kind) and a hand-rolled red Text near
    // the button (which did not, and was not a live region). One vocabulary
    // now; the message stays here, beside the screenshot row it is usually
    // about — and is brought into view: the sheet scrolls at large text.
    RevealWhenShown(message: _error, child: InlineFeedback(_error)),
    const SizedBox(height: AppTheme.spacingL),
    AppButton(
      text: 'Envoyer l’acompte',
      isLoading: _sending,
      // §14 rule 5: work-in-progress only. The missing screenshot used to
      // leave the primary button dead with no explanation anywhere near it —
      // the nearest prose was the reassurance about the salon confirming.
      onPressed: (_sending || _uploading) ? null : _send,
    ),
    const SizedBox(height: AppTheme.spacingS),
    Text(
      'Le salon confirmera après réception de l’acompte.',
      textAlign: TextAlign.center,
      style: AppTextStyles.bodySmall.copyWith(color: AppColors.textTertiary),
    ),
    if (widget.justBooked) ...[
      const SizedBox(height: AppTheme.spacingS),
      AppButton(
        text: 'Plus tard',
        type: AppButtonType.text,
        // Her capture is leaving: « Fermer » stays, and the page that opened
        // this waits for it either way.
        onPressed: _sending ? null : () => closeOwnSheet(context),
      ),
    ],
  ];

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
                'Joindre une capture du paiement',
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
