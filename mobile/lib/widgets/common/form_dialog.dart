import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/colors.dart';
import '../../core/utils/pop_own_route.dart';
import 'app_button.dart';
import 'brand_loader.dart';

/// The one **editing** dialog — a form in a modal, submitted in place.
///
/// ## Why this exists alongside [ConfirmDialog]
///
/// `ConfirmDialog` is a *decision*: it collects at most one field and **pops on
/// confirm**. That is exactly right for « Bannir ce client ? » and exactly
/// wrong for a form, because a form has to survive its own failure — a server
/// fault that names a field must be able to attach to that field with the
/// dialog still open and the values still typed. Popping first and reporting
/// afterwards is how an operator ends up retyping three inputs from a snackbar
/// they can no longer see.
///
/// So the split is by *behaviour*, not by looks: decide → `ConfirmDialog`,
/// edit → this. Both own their `AlertDialog` so no screen builds one (§15); the
/// design-system pin allows exactly these two files.
///
/// [onSubmit] returns whether to close. Returning `false` keeps the dialog open
/// and leaves the caller free to have set field errors in the meantime. An
/// [onSubmit] that **throws** keeps it open too, and usable: the loader
/// stops and the ways out come back. The throw itself is not caught here —
/// a caller that has a sentence for it catches it in its own `onSubmit`.
///
/// Inherits from `ConfirmDialog` the two things that were got wrong severally
/// by hand-built copies: `scrollable: true` (a form at 200% text, or with the
/// keyboard up, overflows its own Column and paints over the buttons) and
/// cancel-takes-focus is deliberately NOT applied — a form focuses its first
/// field, which is the same doctrine as §15's "the field takes it instead".
/// A form with NO field has nothing to take it: its caller passes
/// [autofocusCancel], and « Annuler » opens focused, as a decision's does.
///
/// ## Enter in a field
///
/// The fields are the caller's, so the dialog cannot know which of them a
/// press of Enter should submit: a note of several lines takes Enter as a new
/// line. A field that submits says so: `onSubmitted: (_) =>
/// FormDialog.submit(context)`, with a `context` from inside [child]. That is
/// the submit button's own press: the same [onSubmit], the same loader, and
/// nothing at all while a submit is already out.
///
/// ## The focus after a failure
///
/// The submit button is disabled while the submit is out, so it loses the
/// focus it held. An [onSubmit] about to answer `false`, whose failure is no
/// field's, gives it back with [FormDialog.focusSubmit]; one that puts an
/// error on a field sends the focus to that field instead.
///
/// SYSTEM.md §15.
class FormDialog extends StatefulWidget {
  const FormDialog({
    super.key,
    required this.title,
    required this.submitLabel,
    required this.child,
    required this.onSubmit,
    this.cancelLabel = 'Annuler',
    this.isDestructive = false,
    this.autofocusCancel = false,
  });

  final String title;

  /// A VERB naming the outcome — « Enregistrer les seuils », never « OK ».
  final String submitLabel;
  final String cancelLabel;

  /// The fields. The caller owns their controllers and their error state.
  final Widget child;

  /// Returns `true` to close. `false` keeps it open — the failure case, where
  /// the caller has just attached a fault to one of its fields.
  final Future<bool> Function() onSubmit;

  /// `true` → the submit is drawn `error`, as [ConfirmDialog]'s destructive
  /// confirm is (§15): a form whose outcome is a refusal — the console's
  /// « Refuser » of a salon's request (B0.18) — must not look like a save.
  final bool isDestructive;

  /// `true` → the cancel button has the focus when the dialog opens: for a
  /// dialog whose [child] holds no field, and which cannot be a
  /// [ConfirmDialog] because it stays open until its answer.
  final bool autofocusCancel;

  /// Submits the [FormDialog] that holds [context], as its button does — for
  /// a field's `onSubmitted` (Enter). Nothing happens while a submit is out.
  ///
  /// [context] must be inside the dialog's [child]: a caller that has only
  /// the screen's context has the button, not this.
  static void submit(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<_FormDialogScope>();
    assert(
      scope != null,
      'FormDialog.submit: no FormDialog above this context',
    );
    scope?.submit();
  }

  /// Gives the submit button the focus once this submit is over and the
  /// dialog stays: called from [onSubmit], with a [context] from inside
  /// [child]. The button is still disabled at that moment.
  static void focusSubmit(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_FormDialogScope>()?.focusSubmit();

  @override
  State<FormDialog> createState() => _FormDialogState();
}

/// What [FormDialog.submit] finds above a field: the dialog's own submit.
class _FormDialogScope extends InheritedWidget {
  const _FormDialogScope({
    required this.submit,
    required this.focusSubmit,
    required super.child,
  });

  final VoidCallback submit;
  final VoidCallback focusSubmit;

  // Read, never depended on: the callbacks are the state's, for its lifetime.
  @override
  bool updateShouldNotify(_FormDialogScope oldWidget) => false;
}

class _FormDialogState extends State<FormDialog> {
  bool _submitting = false;

  final _submitFocus = FocusNode(debugLabel: 'FormDialog submit');
  bool _focusSubmit = false;

  @override
  void dispose() {
    _submitFocus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    _focusSubmit = false;
    setState(() => _submitting = true);
    var close = false;
    try {
      close = await widget.onSubmit();
    } finally {
      // Also when [onSubmit] throws: the throw goes on to whoever hears the
      // app's uncaught errors, and the dialog is given back — without this
      // the loader turned for ever, « Annuler » stayed disabled and Escape
      // did nothing, until the tab was reloaded.
      if (mounted) setState(() => _submitting = false);
    }
    if (!mounted) return;
    // Its own route only, wherever it is: the page may have gone with it
    // meanwhile, and the route on top is then another's. Under a page opened
    // since it goes too: the way back would lead to a form already submitted,
    // ready to be submitted again.
    if (close) return closeOwnSheet(context, true);
    if (_focusSubmit) {
      // Enabled again by the frame that follows.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_submitting) _submitFocus.requestFocus();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    // While the submit is out, no way out at all — not « Annuler » (disabled
    // below), and not Escape nor a click on the scrim either, which both pop
    // through `Navigator.maybePop`. A dismissal there read as a cancel while
    // the request still landed: a salon refused that the admin believed
    // spared, with no word of it (B0.18).
    return PopScope(canPop: !_submitting, child: _dialog(context));
  }

  Widget _dialog(BuildContext context) {
    return AlertDialog(
      // Measured on ConfirmDialog and true here for the same reason: a form at
      // 200% text overflows its own Column and paints over the buttons.
      scrollable: true,
      title: Text(widget.title),
      content: SizedBox(
        width: 420,
        child: _FormDialogScope(
          submit: _submit,
          focusSubmit: () => _focusSubmit = true,
          child: widget.child,
        ),
      ),
      actions: [
        TextButton(
          autofocus: widget.autofocusCancel,
          // Disabled only WHILE submitting — never as a way of expressing "the
          // form is invalid" (SYSTEM.md §844 rule 5).
          onPressed: _submitting
              ? null
              : () => Navigator.of(context).pop(false),
          child: Text(widget.cancelLabel),
        ),
        Padding(
          padding: const EdgeInsets.only(left: AppTheme.spacingS),
          child: widget.isDestructive
              ? TextButton(
                  focusNode: _submitFocus,
                  style: TextButton.styleFrom(foregroundColor: AppColors.error),
                  onPressed: _submitting ? null : _submit,
                  child: _submitting
                      ? const BrandLoader(size: AppTheme.iconS, fast: true)
                      : Text(widget.submitLabel),
                )
              : AppButton(
                  text: widget.submitLabel,
                  focusNode: _submitFocus,
                  isLoading: _submitting,
                  onPressed: _submitting ? null : _submit,
                ),
        ),
      ],
    );
  }
}

/// The entry point — screens call this, never `showDialog` directly.
///
/// Same rule as `showConfirmDialog`: the raw `showDialog<bool>` lives in the
/// component so the design-system pin can hold "no screen builds its own
/// dialog" as a grep rather than as a convention.
///
/// Returns `true` when the form was submitted successfully, `false`/`null` when
/// it was cancelled or dismissed.
Future<bool?> showFormDialog({
  required BuildContext context,
  required String title,
  required String submitLabel,
  required Widget child,
  required Future<bool> Function() onSubmit,
  String cancelLabel = 'Annuler',
  bool isDestructive = false,
  bool autofocusCancel = false,
}) => showDialog<bool>(
  context: context,
  builder: (_) => FormDialog(
    title: title,
    submitLabel: submitLabel,
    cancelLabel: cancelLabel,
    onSubmit: onSubmit,
    isDestructive: isDestructive,
    autofocusCancel: autofocusCancel,
    child: child,
  ),
);
