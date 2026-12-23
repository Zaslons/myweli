import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/text_styles.dart';
import '../../../core/utils/client_labels.dart';
import '../../../widgets/common/app_snack_bar.dart';
import '../../../widgets/common/app_text_field.dart';
import '../../../widgets/common/inline_feedback.dart';
import '../../../widgets/common/reveal_when_shown.dart';

/// A field of a client dialog under its label, **a line of text above it**,
/// which wraps: inside the field it would stay on one line and be cut at
/// 200 % text (SYSTEM.md §13.3). [field] is named with the same words
/// ([AppTextField.semanticsLabel]), so a screen reader hears them once.
class DialogFieldLabel extends StatelessWidget {
  const DialogFieldLabel({super.key, required this.label, required this.field});

  final String label;
  final Widget field;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      ExcludeSemantics(child: Text(label, style: AppTextStyles.titleSmall)),
      const SizedBox(height: AppTheme.spacingS),
      field,
    ],
  );
}

/// A reason typed in one of the console's client dialogs: three lines, focused
/// when the dialog opens. Enter makes a new line there, and submits nothing.
class DialogReasonField extends StatelessWidget {
  const DialogReasonField({
    super.key,
    required this.label,
    required this.controller,
    required this.focusNode,
    required this.enabled,
    required this.errorText,
    required this.onChanged,
  });

  final String label;
  final TextEditingController controller;
  final FocusNode focusNode;
  final bool enabled;
  final String? errorText;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => DialogFieldLabel(
    label: label,
    field: AppTextField(
      semanticsLabel: label,
      controller: controller,
      focusNode: focusNode,
      autofocus: true,
      maxLines: 3,
      enabled: enabled,
      errorText: errorText,
      onChanged: onChanged,
    ),
  );
}

/// What a client dialog says of its request, under everything else: that the
/// page is being read again ([checking]), or the [message] of an outcome that
/// left the dialog open. Announced, and brought into view.
class DialogAnswer extends StatelessWidget {
  const DialogAnswer({
    super.key,
    required this.checking,
    required this.message,
    this.action,
  });

  final bool checking;
  final String? message;

  /// The way out of [message], under it.
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final said = checking ? ClientLabels.checking : message;
    return RevealWhenShown(
      message: said,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InlineFeedback(
            said,
            kind: checking ? SnackKind.info : SnackKind.error,
          ),
          if (!checking && message != null) ?action,
        ],
      ),
    );
  }
}
