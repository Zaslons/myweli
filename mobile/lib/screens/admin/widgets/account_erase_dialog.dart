import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/forms/field_errors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/text_styles.dart';
import '../../../core/utils/pop_own_route.dart';
import '../../../core/utils/validators.dart';
import '../../../providers/admin/admin_client_outcome.dart';
import '../../../widgets/common/app_text_field.dart';
import '../../../widgets/common/form_dialog.dart';
import '../../../widgets/common/inline_feedback.dart';
import '../../../widgets/common/reveal_when_shown.dart';
import 'admin_detail_widgets.dart';
import 'dialog_reason_field.dart';
import 'refusal_dialog.dart' show kReasonHeading, kRefusalCodeRequired;

/// One reason to erase an account. [asksCase]: it needs a case number.
class EraseChoice {
  const EraseChoice(this.code, this.label, {this.asksCase = false});

  final String code;
  final String label;
  final bool asksCase;
}

/// What the dialog says of the kind of account it erases. The sentences that
/// word a server's refusal come with the outcome.
class EraseWords {
  const EraseWords({
    required this.title,
    required this.what,
    this.warning,
    required this.caseLabel,
    required this.caseHint,
    required this.caseFault,
    required this.addressLabel,
    required this.addressMissing,
    required this.addressWrong,
    required this.passwordLabel,
    required this.notSeen,
    required this.unanswered,
    required this.confirm,
  });

  final String title;

  /// What goes and what stays.
  final String what;

  /// Under [what], for an account that needs one more sentence.
  final String? warning;

  final String caseLabel;
  final String caseHint;

  /// Under a case number that is missing or not well formed.
  final String caseFault;

  final String addressLabel;
  final String addressMissing;
  final String addressWrong;

  final String passwordLabel;

  /// No answer, and the account read again is still there.
  final String notSeen;

  /// No answer, and the account was not read again.
  final String unanswered;

  /// The submit's label.
  final String confirm;
}

/// Sends the erase. `isHere`: whether the dialog, and the page it is over,
/// still are.
typedef EraseCall =
    Future<ClientEraseOutcome> Function({
      required String confirmEmail,
      required String reasonCode,
      String? caseRef,
      required String password,
      required bool Function() isHere,
    });

/// Draws what blocks the erase. A link in it goes through `leave`, which
/// closes the dialog and then runs what it is given: a page is never opened
/// under a dialog that would still be there on the way back.
typedef EraseBlocks =
    Widget Function(
      BuildContext context,
      ClientEraseOutcome blocked,
      void Function(VoidCallback then) leave,
    );

/// « Effacer le compte » (docs/design/admin-clients-page-erase.md §2.9): a
/// reason, a case number when the reason asks for one, the account's address
/// and the admin's password, before an erase that cannot be undone.
///
/// **It knows no kind of account**: the words, the reasons, the case number's
/// [casePrefix], the request and the list of what blocks are its caller's.
///
/// - **Nothing is filled in and no reason is chosen.** The address is typed
///   or pasted, and compared with [expectedEmail] before anything leaves, so
///   that a wrong one spends no try of the password. Once the server has
///   refused an address that matched, the page's own is out of date and the
///   server alone compares.
/// - **The password lives in this dialog's field**, and in the one argument
///   of [call]. It is emptied after every answer, and with the dialog; the
///   field is then another one, so that undoing (Ctrl+Z, ⌘Z) does not bring
///   it back. The field has no button to show it and no autofill hint. The
///   rest of what was typed stays.
///
/// Completes with the outcome that closed the dialog; null when it was
/// cancelled, or left through a link. Every other outcome is said inside it
/// (SYSTEM.md §15). With another page over it, or a page under it that no
/// longer [isShown], any outcome closes it.
///
/// [onLeft] hears the outcome of an erase whose dialog went with its page
/// while it was out (the browser's back button): the future has completed
/// with null by then.
///
/// [isChecking]: the account is being read again after no answer; [checking]
/// tells when that changes.
Future<ClientEraseOutcome?> showAccountEraseDialog(
  BuildContext context, {
  required EraseWords words,
  required List<EraseChoice> reasons,
  required String casePrefix,
  required String Function() expectedEmail,
  required bool Function() isShown,
  required Listenable checking,
  required bool Function() isChecking,
  required EraseCall call,
  required EraseBlocks blocks,
  required ValueChanged<ClientEraseOutcome> onLeft,
}) async {
  final key = GlobalKey<_AccountEraseFieldsState>();
  ClientEraseOutcome? result;
  await showFormDialog(
    context: context,
    title: words.title,
    submitLabel: words.confirm,
    isDestructive: true,
    child: _AccountEraseFields(
      key: key,
      words: words,
      reasons: reasons,
      casePrefix: casePrefix,
      expectedEmail: expectedEmail,
      isShown: isShown,
      checking: checking,
      isChecking: isChecking,
      call: call,
      blocks: blocks,
      onLeft: onLeft,
    ),
    onSubmit: () async {
      result = await key.currentState?.submit();
      return result != null;
    },
  );
  return result;
}

class _AccountEraseFields extends StatefulWidget {
  const _AccountEraseFields({
    super.key,
    required this.words,
    required this.reasons,
    required this.casePrefix,
    required this.expectedEmail,
    required this.isShown,
    required this.checking,
    required this.isChecking,
    required this.call,
    required this.blocks,
    required this.onLeft,
  });

  final EraseWords words;
  final List<EraseChoice> reasons;
  final String casePrefix;
  final String Function() expectedEmail;
  final bool Function() isShown;
  final Listenable checking;
  final bool Function() isChecking;
  final EraseCall call;
  final EraseBlocks blocks;
  final ValueChanged<ClientEraseOutcome> onLeft;

  @override
  State<_AccountEraseFields> createState() => _AccountEraseFieldsState();
}

class _AccountEraseFieldsState extends State<_AccountEraseFields> {
  static const _reasonKey = 'reason';
  static const _caseKey = 'case';
  static const _emailKey = 'email';
  static const _passwordKey = 'password';

  /// A sentence of two clauses, whole in 360 dp at 200 % text.
  static const _errorLines = 8;

  final _case = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();

  /// One per try: a new one draws a new field for the password. A text field
  /// keeps what it held, to undo; emptying it leaves the password there.
  int _try = 0;

  final _reasonFocus = FocusNode(debugLabel: 'motif de l’effacement');
  final _caseFocus = FocusNode(debugLabel: 'numéro de dossier');
  final _emailFocus = FocusNode(debugLabel: 'adresse du compte');
  final _passwordFocus = FocusNode(debugLabel: 'mot de passe admin');

  /// Around what blocks the erase; never a Tab stop.
  final _blockedFocus = FocusNode(
    debugLabel: 'ce qui bloque l’effacement',
    skipTraversal: true,
  );

  EraseChoice? _reason;

  /// The server refused an address that is the page's own.
  bool _emailOutOfDate = false;

  /// The request is out, or the account is being read again.
  bool _busy = false;

  /// A failure that is not a field's, and the code of the refusal it words.
  String? _message;
  String? _messageCode;

  /// What the server listed as standing in the way.
  ClientEraseOutcome? _blocked;

  late final _caseShape = RegExp(
    '^${RegExp.escape(widget.casePrefix)}[A-Z0-9]{6}\$',
  );

  late final _errors = FieldErrors({
    _reasonKey: (v) => v.isEmpty ? kRefusalCodeRequired : null,
    _caseKey: (v) => _caseShape.hasMatch(v) ? null : widget.words.caseFault,
    _emailKey: _emailFault,
    _passwordKey: Validators.requiredField('votre mot de passe'),
  });
  late final Map<String, FocusNode> _nodes = {
    _reasonKey: _reasonFocus,
    _caseKey: _caseFocus,
    _emailKey: _emailFocus,
    _passwordKey: _passwordFocus,
  };

  /// Capitals and the spaces around do not count, here as on the server.
  String? _emailFault(String typed) {
    String plain(String address) => address.trim().toLowerCase();
    if (plain(typed).isEmpty) return widget.words.addressMissing;
    return _emailOutOfDate || plain(typed) == plain(widget.expectedEmail())
        ? null
        : widget.words.addressWrong;
  }

  @override
  void dispose() {
    _password
      ..clear()
      ..dispose();
    _case.dispose();
    _email.dispose();
    for (final node in _nodes.values) {
      node.dispose();
    }
    _blockedFocus.dispose();
    super.dispose();
  }

  void _choose(String? code) => setState(() {
    for (final choice in widget.reasons) {
      if (choice.code == code) _reason = choice;
    }
    _errors.revalidate(_reasonKey, code ?? '');
    // The field goes with what it held: another reason never sends it.
    if (!(_reason?.asksCase ?? false)) {
      _case.clear();
      _errors.set(_caseKey, null);
    }
    // « Refusé pour ce motif » is about the reason just left.
    if (_messageCode == 'email_unverified') _message = _messageCode = null;
  });

  /// The outcome that closes the dialog; null keeps it.
  Future<ClientEraseOutcome?> submit() async {
    final reason = _reason;
    final ok = _errors.validate({
      _reasonKey: reason?.code ?? '',
      if (reason?.asksCase ?? false) _caseKey: _case.text,
      _emailKey: _email.text,
      _passwordKey: _password.text,
    });
    setState(() {
      _message = _messageCode = null;
      _blocked = null;
    });
    if (!ok || reason == null) {
      focusFirstError(_errors, _nodes);
      return null;
    }
    final route = ModalRoute.of(context);
    bool here() => mounted && (route?.isActive ?? true) && widget.isShown();
    setState(() => _busy = true);
    final outcome = await widget.call(
      confirmEmail: _email.text.trim(),
      reasonCode: reason.code,
      caseRef: reason.asksCase ? _case.text : null,
      password: _password.text,
      isHere: here,
    );
    if (!mounted) {
      widget.onLeft(outcome);
      return null;
    }
    _password.clear();
    if (!(route?.isActive ?? true)) {
      widget.onLeft(outcome);
      return null;
    }
    final behind = !(route?.isCurrent ?? true) || !widget.isShown();
    // Stays busy while it slides out.
    if (outcome.closesDialog || behind) return outcome;
    setState(() {
      _busy = false;
      _try++;
      _show(outcome);
    });
    return null;
  }

  /// Puts an [outcome] that leaves the dialog open where it is read, and sends
  /// the focus to what the admin has to do next.
  void _show(ClientEraseOutcome outcome) {
    switch (outcome) {
      case EraseRefused(field: EraseField.dialog, :final code, :final message):
        _message = message;
        _messageCode = code;
        switch (code) {
          case 'email_unverified' || 'invalid_input' || 'invalid_body':
            _focusNext(_reasonFocus);
          // Nothing typed here would change the answer.
          case 'demo_account_locked' || 'older_server':
            FormDialog.focusSubmit(context);
          default:
            _focusNext(_passwordFocus);
        }
      case EraseRefused(:final field, :final message):
        if (field == EraseField.email) _emailOutOfDate = true;
        final key = switch (field) {
          EraseField.email => _emailKey,
          EraseField.caseRef => _caseKey,
          EraseField.password || EraseField.dialog => _passwordKey,
        };
        _errors.set(key, message);
        _focusNext(_nodes[key]!, reveal: true);
      case EraseBlockedByBookings() || EraseBlockedByDisputes():
        _blocked = outcome;
        _focusNext(_blockedFocus, reveal: true);
      case EraseNotSeen():
        _message = widget.words.notSeen;
        _focusNext(_passwordFocus);
      case EraseUnanswered():
        _message = widget.words.unanswered;
        _focusNext(_passwordFocus);
      // These close the dialog.
      case EraseDone() || EraseFoundGone() || EraseSessionEnded():
        break;
    }
  }

  /// A field is enabled again, and the block drawn, by the next frame: [node]
  /// takes the focus then. [reveal] brings it into view, for an answer that
  /// is said there; one said under the fields is brought by [DialogAnswer].
  void _focusNext(FocusNode node, {bool reveal = false}) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        node.requestFocus();
        if (!reveal) return;
        if (node.context case final at?) Scrollable.ensureVisible(at);
      });

  void _leave(VoidCallback then) {
    popOwnRoute(context);
    then();
  }

  @override
  Widget build(BuildContext context) {
    final words = widget.words;
    final reasonError = _errors[_reasonKey];
    const gap = SizedBox(height: AppTheme.spacingM);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(words.what, style: AppTextStyles.bodyMedium),
        if (words.warning case final warning?)
          AdminBarNote(icon: Icons.info_outline, text: warning),
        gap,
        Semantics(
          header: true,
          headingLevel: 2,
          child: Text(kReasonHeading, style: AppTextStyles.titleSmall),
        ),
        RadioGroup<String>(
          groupValue: _reason?.code,
          onChanged: _choose,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (i, choice) in widget.reasons.indexed)
                RadioListTile<String>(
                  value: choice.code,
                  enabled: !_busy,
                  autofocus: i == 0,
                  focusNode: i == 0 ? _reasonFocus : null,
                  contentPadding: EdgeInsets.zero,
                  title: Text(choice.label, style: AppTextStyles.bodyMedium),
                ),
            ],
          ),
        ),
        // The group's own error, under it.
        RevealWhenShown(
          message: reasonError,
          child: InlineFeedback(reasonError),
        ),
        if (_reason?.asksCase ?? false) ...[
          gap,
          _field(
            _caseKey,
            words.caseLabel,
            _case,
            hint: words.caseHint,
            formatter: const _CaseNumberFormatter(),
          ),
        ],
        gap,
        _field(
          _emailKey,
          words.addressLabel,
          _email,
          keyboardType: TextInputType.emailAddress,
        ),
        gap,
        KeyedSubtree(
          key: ValueKey(_try),
          child: _field(
            _passwordKey,
            words.passwordLabel,
            _password,
            obscured: true,
          ),
        ),
        ListenableBuilder(
          listenable: widget.checking,
          builder: (_, _) => DialogAnswer(
            checking: _busy && widget.isChecking(),
            message: _message,
          ),
        ),
        if (_blocked case final blocked?)
          Focus(
            focusNode: _blockedFocus,
            child: Semantics(
              container: true,
              explicitChildNodes: true,
              child: widget.blocks(context, blocked, _leave),
            ),
          ),
      ],
    );
  }

  /// One line of text, which Enter submits.
  Widget _field(
    String key,
    String label,
    TextEditingController controller, {
    String? hint,
    TextInputType? keyboardType,
    TextInputFormatter? formatter,
    bool obscured = false,
  }) => DialogFieldLabel(
    label: label,
    field: AppTextField(
      semanticsLabel: label,
      hint: hint,
      controller: controller,
      focusNode: _nodes[key],
      keyboardType: keyboardType,
      inputFormatters: formatter == null ? null : [formatter],
      obscureText: obscured,
      enabled: !_busy,
      errorText: _errors[key],
      errorMaxLines: _errorLines,
      onChanged: (v) => setState(() => _errors.revalidate(key, v)),
      onSubmitted: (_) => FormDialog.submit(context),
    ),
  );
}

/// A case number as it is written: in capitals, with no space around it,
/// typed or pasted.
class _CaseNumberFormatter extends TextInputFormatter {
  const _CaseNumberFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final typed = newValue.text;
    final text = typed.trim().toUpperCase();
    if (text == typed) return newValue;
    final before = typed.length - typed.trimLeft().length;
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(
        offset: (newValue.selection.extentOffset - before).clamp(
          0,
          text.length,
        ),
      ),
    );
  }
}
