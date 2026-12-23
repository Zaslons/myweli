import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/failure_messages.dart';
import '../../../core/forms/field_errors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/text_styles.dart';
import '../../../core/utils/client_labels.dart';
import '../../../models/admin_client.dart';
import '../../../models/salon_validation.dart'
    show kRefusalNoteMaxCodePoints, refusalNoteLength;
import '../../../providers/admin/admin_client_outcome.dart';
import '../../../providers/admin/admin_user_detail_provider.dart';
import '../../../services/admin/admin_service.dart';
import '../../../widgets/common/app_snack_bar.dart';
import '../../../widgets/common/form_dialog.dart';
import 'admin_client_card.dart';
import 'admin_detail_widgets.dart';
import 'dialog_reason_field.dart';

/// What the dialog asks about the account.
enum ClientStatusMove { ban, unban }

/// « Bannir » and « Réactiver » a client
/// (docs/design/admin-clients-page-erase.md §2.7, §2.8): what it does, to the
/// account and to the bookings to come, before it is sent.
///
/// - **« Bannir »** asks for a reason, optional and focused. Typing past the
///   limit is allowed, and answered under the field on submit.
/// - **« Réactiver »** has no field: it repeats the ban, and « Annuler » has
///   the focus.
///
/// It moves the client held by [AdminUserDetailProvider]: [detail] is that
/// client's. What it says of their bookings follows the store, except while a
/// request is out.
///
/// Completes with the outcome that closed the dialog, for the page's bar;
/// null when it was cancelled. Every outcome that leaves it open is said
/// inside it (SYSTEM.md §15), with the reason kept. With another page over
/// it, or another client in the page under it, any outcome closes it: nobody
/// would read it there.
///
/// [onLeft] hears the outcome of a request whose dialog went with its page
/// while it was out (the browser's back button): the future has completed
/// with null by then.
Future<ClientStatusOutcome?> showClientStatusDialog(
  BuildContext context, {
  required ClientStatusMove move,
  required AdminClientDetail detail,
  required ValueChanged<ClientStatusOutcome> onLeft,
}) async {
  final key = GlobalKey<_ClientStatusFieldsState>();
  final ban = move == ClientStatusMove.ban;
  final name = detail.client.name;
  ClientStatusOutcome? result;
  await showFormDialog(
    context: context,
    title: ban ? ClientLabels.banTitle(name) : ClientLabels.unbanTitle(name),
    submitLabel: ban ? ClientLabels.ban : ClientLabels.unban,
    isDestructive: ban,
    autofocusCancel: !ban,
    child: _ClientStatusFields(
      key: key,
      move: move,
      detail: detail,
      onLeft: onLeft,
    ),
    onSubmit: () async {
      result = await key.currentState?.submit();
      return result != null;
    },
  );
  return result;
}

/// The bar once a ban or a reactivation has ended, or null when nothing is to
/// be said: the session ended, and the sign-in page says why. [name] is the
/// client's, as shown.
///
/// [left]: the page in front is not the client's any more, so the bar names
/// them.
(String, SnackKind)? clientStatusBar(
  ClientStatusOutcome outcome, {
  required ClientStatusMove move,
  required String name,
  required bool left,
}) {
  final ban = move == ClientStatusMove.ban;
  if (!left) {
    switch (outcome) {
      case StatusChanged():
        return (
          ban ? ClientLabels.banned : ClientLabels.unbanned,
          SnackKind.success,
        );
      case StatusFoundChanged():
        return (
          ban ? ClientLabels.foundBanned : ClientLabels.foundUnbanned,
          SnackKind.info,
        );
      case StatusClientGone():
        return (ClientLabels.goneBar, SnackKind.error);
      // The rest are said inside the dialog, which they leave open.
      default:
        return null;
    }
  }
  return switch (outcome.whenLeft) {
    AdminActionResult.done => (
      ban ? ClientLabels.leftBanned(name) : ClientLabels.leftUnbanned(name),
      SnackKind.success,
    ),
    AdminActionResult.refused => (
      ClientLabels.leftStatusRefused(name),
      SnackKind.error,
    ),
    AdminActionResult.unanswered => (
      ClientLabels.leftStatusUnanswered(name),
      SnackKind.error,
    ),
    null => null,
  };
}

class _ClientStatusFields extends StatefulWidget {
  const _ClientStatusFields({
    super.key,
    required this.move,
    required this.detail,
    required this.onLeft,
  });

  final ClientStatusMove move;
  final AdminClientDetail detail;
  final ValueChanged<ClientStatusOutcome> onLeft;

  @override
  State<_ClientStatusFields> createState() => _ClientStatusFieldsState();
}

class _ClientStatusFieldsState extends State<_ClientStatusFields> {
  static const _field = 'reason';

  final _reason = TextEditingController();
  final _reasonFocus = FocusNode(debugLabel: 'motif du bannissement');

  /// The client drawn.
  late AdminClientDetail _detail = widget.detail;

  /// The request is out, or the page is being read again.
  bool _busy = false;

  /// A failure that is not the field's.
  String? _message;

  late final _errors = FieldErrors({
    _field: (v) => refusalNoteLength(v) > kRefusalNoteMaxCodePoints
        ? AdminService.clientSentenceFor('note_too_long')
        : null,
  });
  late final Map<String, FocusNode> _nodes = {_field: _reasonFocus};

  ClientId get _id => widget.detail.client.id;
  bool get _ban => widget.move == ClientStatusMove.ban;

  @override
  void dispose() {
    _reason.dispose();
    _reasonFocus.dispose();
    super.dispose();
  }

  /// The outcome that closes the dialog; null keeps it.
  Future<ClientStatusOutcome?> submit() async {
    final ok = !_ban || _errors.validate({_field: _reason.text});
    setState(() => _message = null);
    if (!ok) {
      focusFirstError(_errors, _nodes);
      return null;
    }
    final route = ModalRoute.of(context);
    bool here() => mounted && (route?.isActive ?? true);
    setState(() => _busy = true);
    final store = context.read<AdminUserDetailProvider>();
    final outcome = _ban
        ? await store.ban(_id, reason: _reason.text.trim(), isHere: here)
        : await store.unban(_id, isHere: here);
    if (!mounted || !(route?.isActive ?? true)) {
      widget.onLeft(outcome);
      return null;
    }
    final behind = !(route?.isCurrent ?? true) || store.id != _id;
    // Stays busy, and what it says as it was, while it slides out.
    if (outcome.closesDialog || behind) return outcome;
    final onReason =
        _ban && outcome is StatusRefused && outcome.code == 'note_too_long';
    setState(() {
      _busy = false;
      if (onReason) {
        _errors.set(_field, outcome.message);
      } else {
        _message = _sentence(outcome);
      }
    });
    if (onReason) {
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
  static String _sentence(ClientStatusOutcome outcome) => switch (outcome) {
    StatusRefused(:final message) => message,
    StatusNotSeen() => ClientLabels.statusNotSeen,
    // The rest close the dialog, but for « unanswered ».
    _ => kMaybeSavedMessage,
  };

  @override
  Widget build(BuildContext context) {
    final p = context.watch<AdminUserDetailProvider>();
    if (!_busy && p.id == _id) _detail = p.detail ?? _detail;
    final upcoming = _detail.bookings?.upcoming.total;
    const gap = SizedBox(height: AppTheme.spacingM);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_ban) ...[
          _line(ClientLabels.banEffect),
          gap,
          _line(ClientLabels.banBookings(upcoming)),
          gap,
          DialogReasonField(
            label: ClientLabels.banReason,
            controller: _reason,
            focusNode: _reasonFocus,
            enabled: !_busy,
            errorText: _errors[_field],
            onChanged: (v) => setState(() => _errors.revalidate(_field, v)),
          ),
          AdminNoteFooter(
            rules: ClientLabels.banReasonRules,
            note: _reason.text,
          ),
        ] else ...[
          // The ban, so that the reason is in view when it is lifted.
          for (final line in AdminClientCard.suspensionOf(_detail)) _line(line),
          gap,
          _line(ClientLabels.unbanEffect),
          if (ClientLabels.unbanBookings(upcoming) case final bookings?) ...[
            gap,
            _line(bookings),
          ],
        ],
        DialogAnswer(checking: _busy && p.checking, message: _message),
      ],
    );
  }

  static Widget _line(String text) =>
      Text(text, style: AppTextStyles.bodyMedium);
}
