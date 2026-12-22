import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/forms/field_errors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/text_styles.dart';
import '../../../core/utils/offer_labels.dart';
import '../../../core/utils/salon_id.dart';
import '../../../models/admin_salon_offer.dart';
import '../../../models/salon_validation.dart'
    show kRefusalNoteMaxCodePoints, refusalNoteLength;
import '../../../providers/admin/admin_payment_outcome.dart';
import '../../../providers/admin/admin_provider_detail_provider.dart';
import '../../../services/admin/admin_service.dart';
import '../../../widgets/common/app_snack_bar.dart';
import '../../../widgets/common/app_text_field.dart';
import '../../../widgets/common/form_dialog.dart';
import '../../../widgets/common/inline_feedback.dart';
import '../../../widgets/common/reveal_when_shown.dart';
import 'admin_detail_widgets.dart';

const kPaymentDialogTitle = 'Enregistrer un paiement';
const kPaymentSubmit = 'Enregistrer le paiement';

/// The durations the console records, and the length printed under each: a
/// « mois » is 30 days ([OfferLabels.paidUntilAfter]).
const kPaymentMonths = [1, 3, 6, 12];

const kPaymentMonthsHeading = 'Durée payée (obligatoire)';
const kPaymentMonthsRequired = 'Choisissez une durée.';
const kPaymentCurrentOffer = 'Offre actuelle';
const kPaymentStart = 'Les mois comptent à partir du';
const kPaymentNewDate = 'Nouvelle date';
const kPaymentNote = 'Note (facultative)';
const kPaymentNoteRules =
    'Note interne, lue dans le Journal seulement. Par exemple : le moyen de '
    'paiement, la référence du reçu.';
const kPaymentNoMoney =
    'MyWeli n’encaisse rien : cette fenêtre enregistre seulement que le salon '
    'a payé.';

/// What the dialog says while it stays open (§2.7 steps 7 and 8). The other
/// refusals are the service's sentences.
const kPaymentUnconfirmed =
    'Le serveur n’a pas confirmé le paiement : la date est relue.';
const kPaymentNotSeen =
    'La date n’a pas changé : le paiement n’apparaît pas. Vous pouvez '
    'confirmer de nouveau, il ne sera pas compté deux fois.';
const kPaymentDateUnread =
    'La date de paiement de ce salon a changé et n’a pas pu être relue. Rien '
    'n’a été enregistré. Fermez cette fenêtre, puis réessayez depuis la carte '
    '« Offre ».';
const kPaymentDateUnreadInDoubt =
    'Un paiement a été enregistré, mais la nouvelle date n’a pas pu être '
    'relue. Fermez cette fenêtre, puis réessayez depuis la carte « Offre ».';

/// « Marquer payé » (docs/design/admin-salon-page-offer-payment.md §2.7;
/// SYSTEM.md §11.2): how long the salon paid, a note, and the date the
/// payment will produce, before it is recorded.
///
/// It reads the salon held by [AdminProviderDetailProvider] and records with
/// it: [id] is that salon's. The dates shown are the ones the payment
/// carries, so they follow the store — except while a payment is out, whose
/// answer must not redraw them under the admin's eyes.
///
/// Completes with the outcome that closed the dialog, for the page's bar;
/// null when it was cancelled. Every outcome that leaves it open is said
/// inside it: a bar under a modal is neither seen nor heard (§15). With
/// another page over it, or another salon in the page under it, any outcome
/// closes it: nobody would read it there.
///
/// [onLeft] hears the outcome of a payment whose dialog went with its page
/// while it was out (the browser's back button): the future has completed
/// with null by then.
Future<AdminPaymentOutcome?> showPaymentDialog(
  BuildContext context, {
  required SalonId id,
  required String salonName,
  required ValueChanged<AdminPaymentOutcome> onLeft,
}) async {
  final key = GlobalKey<_PaymentFieldsState>();
  AdminPaymentOutcome? result;
  await showFormDialog(
    context: context,
    title: kPaymentDialogTitle,
    submitLabel: kPaymentSubmit,
    child: _PaymentFields(
      key: key,
      id: id,
      salonName: salonName,
      onLeft: onLeft,
    ),
    onSubmit: () async {
      result = await key.currentState?.submit();
      return result != null;
    },
  );
  return result;
}

class _PaymentFields extends StatefulWidget {
  const _PaymentFields({
    super.key,
    required this.id,
    required this.salonName,
    required this.onLeft,
  });

  final SalonId id;
  final String salonName;
  final ValueChanged<AdminPaymentOutcome> onLeft;

  @override
  State<_PaymentFields> createState() => _PaymentFieldsState();
}

class _PaymentFieldsState extends State<_PaymentFields> {
  int? _months;
  final _note = TextEditingController();
  final _monthsFocus = FocusNode();
  final _noteFocus = FocusNode();

  /// The offer drawn, and the salon's time zone.
  AdminSalonOffer? _offer;
  String? _timezone;

  /// A payment is out, or its date is being read again.
  bool _busy = false;

  /// A failure that is not a field's.
  String? _message;

  late final _errors = FieldErrors({
    'months': (v) => v.isEmpty ? kPaymentMonthsRequired : null,
    'note': (v) => refusalNoteLength(v) > kRefusalNoteMaxCodePoints
        ? AdminService.sentenceFor('note_too_long')
        : null,
  });

  late final Map<String, FocusNode> _nodes = {
    'months': _monthsFocus,
    'note': _noteFocus,
  };

  @override
  void dispose() {
    _note.dispose();
    _monthsFocus.dispose();
    _noteFocus.dispose();
    super.dispose();
  }

  void _choose(int? months) => setState(() {
    _months = months;
    _errors.revalidate('months', months == null ? '' : '$months');
  });

  /// The outcome that closes the dialog; null keeps it.
  Future<AdminPaymentOutcome?> submit() async {
    final months = _months;
    final ok = _errors.validate({
      'months': months == null ? '' : '$months',
      'note': _note.text,
    });
    setState(() => _message = null);
    if (!ok || months == null) {
      focusFirstError(_errors, _nodes);
      return null;
    }
    final trimmed = _note.text.trim();
    final route = ModalRoute.of(context);
    setState(() => _busy = true);
    final store = context.read<AdminProviderDetailProvider>();
    final outcome = await store.markPaid(
      widget.id,
      months: months,
      note: trimmed.isEmpty ? null : trimmed,
    );
    if (!mounted || !(route?.isActive ?? true)) {
      widget.onLeft(outcome);
      return null;
    }
    final behind = !(route?.isCurrent ?? true) || store.id != widget.id;
    // Stays busy, and its dates as they were, while it slides out.
    if (outcome.closesDialog || behind) return outcome;
    final onNote = outcome is PaymentRefused && outcome.code == 'note_too_long';
    setState(() {
      _busy = false;
      if (onNote) {
        _errors.set('note', outcome.message);
      } else {
        _message = _sentence(outcome);
      }
    });
    if (onNote) {
      // The field is enabled again on the next frame, and takes it then.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) focusFirstError(_errors, _nodes);
      });
    } else {
      FormDialog.focusSubmit(context);
    }
    return null;
  }

  /// What the dialog says after an [outcome] that leaves it open.
  static String _sentence(AdminPaymentOutcome outcome) => switch (outcome) {
    PaymentRefused(:final message) => message,
    PaymentDateChanged() => AdminService.sentenceFor('paid_until_changed'),
    PaymentDateUnread(inDoubt: false) => kPaymentDateUnread,
    PaymentDateUnread() => kPaymentDateUnreadInDoubt,
    PaymentNotSeen() => kPaymentNotSeen,
    // The rest close the dialog, but for this one.
    _ => kPaymentUnansweredMessage,
  };

  @override
  Widget build(BuildContext context) {
    final p = context.watch<AdminProviderDetailProvider>();
    if (!_busy && p.id == widget.id) {
      _offer = p.offer ?? _offer;
      _timezone = p.timezone;
    }
    final offer = _offer;
    final start = offer == null ? null : OfferLabels.paymentStart(offer);
    final message = _busy && p.paymentUnconfirmed
        ? kPaymentUnconfirmed
        : _message;
    final monthsError = _errors['months'];
    const gap = SizedBox(height: AppTheme.spacingM);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(widget.salonName, style: AppTextStyles.titleMedium),
        gap,
        _row(kPaymentCurrentOffer, OfferLabels.sentence(offer, tz: _timezone)),
        const SizedBox(height: AppTheme.spacingSM),
        _row(
          OfferLabels.paidUntil,
          offer == null
              ? '—'
              : OfferLabels.paidUntilValue(offer, tz: _timezone),
        ),
        gap,
        Semantics(
          header: true,
          headingLevel: 2,
          child: Text(kPaymentMonthsHeading, style: AppTextStyles.titleSmall),
        ),
        RadioGroup<int>(
          groupValue: _months,
          onChanged: _choose,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (i, months) in kPaymentMonths.indexed)
                RadioListTile<int>(
                  value: months,
                  enabled: !_busy,
                  autofocus: i == 0,
                  focusNode: i == 0 ? _monthsFocus : null,
                  contentPadding: EdgeInsets.zero,
                  title: Text('$months mois', style: AppTextStyles.bodyMedium),
                  subtitle: Text(
                    '${30 * months} jours',
                    style: AppTextStyles.bodySmall,
                  ),
                ),
            ],
          ),
        ),
        // The group's own error, under it.
        RevealWhenShown(
          message: monthsError,
          child: InlineFeedback(monthsError),
        ),
        gap,
        _row(
          kPaymentStart,
          start == null
              ? '—'
              : OfferLabels.paymentStartSentence(start, tz: _timezone),
        ),
        const SizedBox(height: AppTheme.spacingSM),
        _newDate(start),
        gap,
        AppTextField(
          label: kPaymentNote,
          controller: _note,
          focusNode: _noteFocus,
          maxLines: 3,
          enabled: !_busy,
          errorText: _errors['note'],
          onChanged: (v) => setState(() => _errors.revalidate('note', v)),
        ),
        AdminNoteFooter(rules: kPaymentNoteRules, note: _note.text),
        gap,
        Text(kPaymentNoMoney, style: AppTextStyles.bodyMedium),
        RevealWhenShown(
          message: message,
          child: InlineFeedback(
            message,
            kind: message == kPaymentUnconfirmed
                ? SnackKind.info
                : SnackKind.error,
          ),
        ),
      ],
    );
  }

  static Widget _row(String label, String value) => AdminCardRow(
    label: label,
    child: Text(value, style: AdminProfileCard.valueStyle),
  );

  /// The date the payment will produce: heard each time the choice changes.
  Widget _newDate(PaymentStart? start) {
    final months = _months;
    final date = months == null || start == null
        ? null
        : OfferLabels.date(
            OfferLabels.paidUntilAfter(start.from, months),
            tz: _timezone,
          );
    return Semantics(
      container: true,
      liveRegion: true,
      label: date == null
          ? '$kPaymentNewDate : aucune durée choisie.'
          : '$kPaymentNewDate : payé jusqu’au $date.',
      excludeSemantics: true,
      child: _row(
        kPaymentNewDate,
        date == null ? '—' : '${OfferLabels.paidUntil} $date',
      ),
    );
  }
}
