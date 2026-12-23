import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/failure_messages.dart';
import '../../../core/forms/field_errors.dart';
import '../../../core/router/admin_router.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/text_styles.dart';
import '../../../core/utils/client_labels.dart';
import '../../../core/utils/pop_own_route.dart';
import '../../../models/admin_client.dart';
import '../../../providers/admin/admin_client_outcome.dart';
import '../../../providers/admin/admin_disputes_provider.dart';
import '../../../services/admin/admin_service.dart';
import '../../../widgets/common/app_snack_bar.dart';
import '../../../widgets/common/form_dialog.dart';
import 'admin_bookings_card.dart';
import 'dialog_reason_field.dart';

/// Reads the page again, and says whether the booking has an open dispute.
/// `isHere`: whether the dialog, and the page it is over, still are.
typedef DisputeLookCall = Future<DisputeLook> Function(bool Function() isHere);

/// « Ouvrir un litige » on a booking, from a client's page or a salon's
/// (docs/design/admin-clients-page-erase.md §2.12): the dialog, then the bar,
/// the page read again and the focus on the booking's pill.
///
/// - [when] and [who] name the booking.
/// - [card] is the page's bookings card.
/// - [isShown]: the page still shows the client or the salon it was opened on.
/// - [look] reads that page again after no answer.
/// - [readAgain] reads it once a dispute is open.
/// - [onSee] opens a dispute's page.
Future<void> openBookingDispute(
  BuildContext context, {
  required AdminBooking booking,
  required String when,
  required String? who,
  required GlobalKey<AdminBookingsCardState> card,
  required bool Function() isShown,
  required DisputeLookCall look,
  required Future<void> Function() readAgain,
  required ValueChanged<String> onSee,
}) async {
  // Taken before: an answer whose page was left is said wherever the admin is.
  final messenger = ScaffoldMessenger.of(context);
  void say(DisputeOpenOutcome outcome, {required bool left}) {
    if (disputeBar(outcome, when: when, left: left) case (
      final message,
      final kind,
    )) {
      AppSnackBar.showOn(messenger, message, kind: kind);
    }
  }

  final outcome = await showDisputeDialog(
    context,
    appointmentId: booking.id,
    when: when,
    who: who,
    isShown: isShown,
    look: look,
    onLeft: (outcome) => say(outcome, left: true),
    onSeeDispute: onSee,
  );
  if (outcome == null) return;
  final here = context.mounted && isPageInFront(context) && isShown();
  say(outcome, left: !here);
  if (!here || outcome is DisputeSessionEnded) return;
  // Once the dialog has given the focus back: the pill when the page already
  // shows it; else the button pressed, which hands it to the pill when the
  // read below draws one.
  await WidgetsBinding.instance.endOfFrame;
  card.currentState?.focusDispute(booking.id);
  if (outcome is DisputeOpened) await readAgain();
}

/// The dialog alone: a reason, required and focused, for the booking named by
/// [when] and [who].
///
/// Completes with the outcome that closed it, for the page's bar; null when it
/// was cancelled, or left through « Voir le litige » ([onSeeDispute], called
/// once the dialog is closed). Every outcome that leaves it open is said
/// inside it, with the reason kept: it was saved nowhere. With another page
/// over it, or a page under it that no longer [isShown], any outcome closes
/// it.
///
/// [onLeft] hears the outcome of a request whose dialog went with its page
/// while it was out: the future has completed with null by then.
Future<DisputeOpenOutcome?> showDisputeDialog(
  BuildContext context, {
  required String appointmentId,
  required String when,
  required String? who,
  required bool Function() isShown,
  required DisputeLookCall look,
  required ValueChanged<DisputeOpenOutcome> onLeft,
  required ValueChanged<String> onSeeDispute,
}) async {
  final key = GlobalKey<_DisputeFieldsState>();
  DisputeOpenOutcome? result;
  await showFormDialog(
    context: context,
    title: ClientLabels.openDispute,
    submitLabel: ClientLabels.disputeSubmit,
    child: _DisputeFields(
      key: key,
      appointmentId: appointmentId,
      when: when,
      who: who,
      isShown: isShown,
      look: look,
      onLeft: onLeft,
      onSeeDispute: onSeeDispute,
    ),
    onSubmit: () async {
      result = await key.currentState?.submit();
      return result != null;
    },
  );
  return result;
}

/// The bar once the opening has ended, or null when nothing is to be said: the
/// session ended. [left]: the page in front is not the booking's any more, so
/// the bar names it by [when].
(String, SnackKind)? disputeBar(
  DisputeOpenOutcome outcome, {
  required String when,
  required bool left,
}) {
  if (!left) {
    return switch (outcome) {
      DisputeOpened() => (ClientLabels.disputeOpen, SnackKind.success),
      DisputeFoundOpen() => (ClientLabels.disputeFoundOpen, SnackKind.info),
      // The rest are said inside the dialog, which they leave open.
      _ => null,
    };
  }
  return switch (outcome.whenLeft) {
    AdminActionResult.done => (
      ClientLabels.leftDisputeOpened(when),
      SnackKind.success,
    ),
    AdminActionResult.refused => (
      ClientLabels.leftDisputeRefused(when),
      SnackKind.error,
    ),
    AdminActionResult.unanswered => (
      ClientLabels.leftDisputeUnanswered(when),
      SnackKind.error,
    ),
    null => null,
  };
}

class _DisputeFields extends StatefulWidget {
  const _DisputeFields({
    super.key,
    required this.appointmentId,
    required this.when,
    required this.who,
    required this.isShown,
    required this.look,
    required this.onLeft,
    required this.onSeeDispute,
  });

  final String appointmentId;
  final String when;
  final String? who;
  final bool Function() isShown;
  final DisputeLookCall look;
  final ValueChanged<DisputeOpenOutcome> onLeft;
  final ValueChanged<String> onSeeDispute;

  @override
  State<_DisputeFields> createState() => _DisputeFieldsState();
}

class _DisputeFieldsState extends State<_DisputeFields> {
  static const _field = 'reason';

  final _reason = TextEditingController();
  final _reasonFocus = FocusNode(debugLabel: 'motif du litige');

  late final _errors = FieldErrors({
    _field: (v) => v.trim().isEmpty ? ClientLabels.disputeReasonRequired : null,
  });
  late final Map<String, FocusNode> _nodes = {_field: _reasonFocus};

  /// The request is out, or the page is being read again.
  bool _busy = false;

  /// A failure that is not the field's.
  String? _message;

  /// The dispute the booking already has, once the server said so.
  String? _openId;

  @override
  void dispose() {
    _reason.dispose();
    _reasonFocus.dispose();
    super.dispose();
  }

  /// The outcome that closes the dialog; null keeps it.
  Future<DisputeOpenOutcome?> submit() async {
    final ok = _errors.validate({_field: _reason.text});
    setState(() {
      _message = null;
      _openId = null;
    });
    if (!ok) {
      focusFirstError(_errors, _nodes);
      return null;
    }
    final route = ModalRoute.of(context);
    bool here() => mounted && (route?.isActive ?? true);
    bool shown() => here() && widget.isShown();
    setState(() => _busy = true);
    final outcome = await context.read<AdminDisputesProvider>().open(
      widget.appointmentId,
      _reason.text,
      isHere: shown,
      look: () => widget.look(shown),
    );
    if (!mounted || !(route?.isActive ?? true)) {
      widget.onLeft(outcome);
      return null;
    }
    final behind = !(route?.isCurrent ?? true) || !widget.isShown();
    // Stays busy while it slides out.
    if (outcome.closesDialog || behind) return outcome;
    setState(() {
      _busy = false;
      _message = _sentence(outcome);
      if (outcome is DisputeAlreadyOpen) _openId = outcome.id;
    });
    FormDialog.focusSubmit(context);
    return null;
  }

  /// What the dialog says after an [outcome] that leaves it open.
  static String _sentence(DisputeOpenOutcome outcome) => switch (outcome) {
    DisputeRefused(:final message) => message,
    DisputeAlreadyOpen() => AdminService.clientSentenceFor(
      'dispute_already_open',
    ),
    DisputeNotSeen() => ClientLabels.disputeNotSeen,
    // The rest close the dialog, but for « unanswered ».
    _ => kMaybeSavedMessage,
  };

  /// The dialog closes, then the dispute opens: never under a dialog that
  /// would still be there on the way back.
  void _see(String id) {
    final see = widget.onSeeDispute;
    popOwnRoute(context);
    see(id);
  }

  @override
  Widget build(BuildContext context) {
    final checking = context.watch<AdminDisputesProvider>().checking;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _booking(),
        const SizedBox(height: AppTheme.spacingM),
        DialogReasonField(
          label: ClientLabels.disputeReason,
          controller: _reason,
          focusNode: _reasonFocus,
          enabled: !_busy,
          errorText: _errors[_field],
          onChanged: (v) => setState(() => _errors.revalidate(_field, v)),
        ),
        DialogAnswer(
          checking: _busy && checking,
          message: _message,
          action: switch (_openId) {
            final id? => Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(
                onPressed: () => _see(id),
                child: Text(
                  ClientLabels.seeDispute,
                  semanticsLabel: ClientLabels.seeDisputeOf(widget.when),
                ),
              ),
            ),
            null => null,
          },
        ),
      ],
    );
  }

  /// The booking named. The date goes to the next line with its hour, never
  /// without it; read as one sentence.
  Widget _booking() {
    final pieces = ClientLabels.disputeBooking(widget.when, widget.who);
    return Semantics(
      container: true,
      label: pieces.join(' '),
      child: ExcludeSemantics(
        child: Wrap(
          spacing: AppTheme.spacingXS,
          children: [
            for (final piece in pieces)
              Text(piece, style: AppTextStyles.bodyMedium),
          ],
        ),
      ),
    );
  }
}
