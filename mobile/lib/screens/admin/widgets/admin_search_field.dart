import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/text_styles.dart';

/// The clear button's name, and the empty state's button after a search with
/// no result (docs/design/admin-salons-list-owner.md §2.5, §2.6).
const kClearSearch = 'Effacer la recherche';

/// Compact top-bar search for admin lists; fires [onSubmitted] on Enter.
/// Design: docs/design/admin-console-ui.md §2;
/// docs/design/admin-salons-list-owner.md §2.6.
///
/// **It shows the query its list applies** ([value]). It had no controller:
/// after leaving the page and coming back the list was still filtered and
/// the box was empty. And it **follows** [value]: the empty state's
/// « Effacer la recherche » changes the query from outside the field.
///
/// - **Text typed and not submitted is the field's own**, and stays through
///   the list's rebuilds. It is dropped, and [value] shown again, when
///   [value] or [resetKey] changes — a tab change puts the applied query
///   back, so the field never shows one thing while the list applies
///   another.
/// - **The clear button** shows while the field holds text. It empties the
///   field, calls [onClear], and gives the field the focus: the button has
///   just gone from under the pointer or the keyboard (SYSTEM.md §13.5).
/// - **[message]** is the field's own fault, under it (§14 rule 1): a query
///   the list refused to send.
class AdminSearchField extends StatefulWidget {
  const AdminSearchField({
    super.key,
    required this.hint,
    required this.onSubmitted,
    this.value = '',
    this.resetKey,
    this.onChanged,
    this.onClear,
    this.message,
    this.focusNode,
  });

  final String hint;

  /// Enter, with what the field holds.
  final ValueChanged<String> onSubmitted;

  /// The query the list applies. The field shows it when it is first drawn,
  /// and again each time this changes.
  final String value;

  /// What the query is applied to — the list's tab. When it changes, what
  /// was typed and not submitted is dropped and [value] is shown again.
  final Object? resetKey;

  /// Each edit, the clear included: for a screen that takes [message] down
  /// once its cause is edited away (§14 rule 2).
  final ValueChanged<String>? onChanged;

  /// The clear button's press, after the field is emptied: reload with no
  /// query. Null submits the empty query ([onSubmitted] with `''`), so a
  /// screen that passes nothing still reloads at once.
  final VoidCallback? onClear;

  /// A sentence under the field, in the error's colour and whole, announced
  /// when it appears. Null: nothing.
  final String? message;

  /// The field's focus, for a screen that sends it there: after the empty
  /// state's « Effacer la recherche », whose button disappears when pressed.
  /// Null: the field keeps its own.
  final FocusNode? focusNode;

  @override
  State<AdminSearchField> createState() => _AdminSearchFieldState();
}

class _AdminSearchFieldState extends State<AdminSearchField> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.value,
  );

  /// The field's own node, made only when the screen gives none.
  FocusNode? _ownFocus;

  FocusNode get _focus =>
      widget.focusNode ?? (_ownFocus ??= FocusNode(debugLabel: 'recherche'));

  /// Whether the clear button is drawn: rebuilt when the text becomes empty
  /// or stops being so, not at each letter.
  late bool _hasText = _controller.text.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onText);
  }

  @override
  void didUpdateWidget(AdminSearchField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != oldWidget.value ||
        widget.resetKey != oldWidget.resetKey) {
      _show(widget.value);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _ownFocus?.dispose();
    super.dispose();
  }

  void _onText() {
    final hasText = _controller.text.isNotEmpty;
    if (hasText != _hasText) setState(() => _hasText = hasText);
  }

  /// Shows [text], the caret after it. Not an edit: [AdminSearchField.onChanged]
  /// is the admin's typing, and this is the list's query.
  void _show(String text) {
    if (_controller.text == text) return;
    _controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  void _clear() {
    _controller.clear();
    widget.onChanged?.call('');
    final onClear = widget.onClear;
    if (onClear != null) {
      onClear();
    } else {
      widget.onSubmitted('');
    }
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 240,
      // No height: the constant 38 clipped the input at 200% (it measured 38 at
      // both 1× and 2× while the text grew inside it — §13.3). Unbounded, the
      // field takes its intrinsic height: 48 at 1×, 56 at 200% around one line
      // (more while a hint that wraps shows, or with a message under it). A
      // `minHeight: 38` floor would be dead code — Flutter already floors a
      // decorated field with a prefixIcon at kMinInteractiveDimension (48).
      child: TextField(
        controller: _controller,
        focusNode: _focus,
        onChanged: widget.onChanged,
        onSubmitted: widget.onSubmitted,
        textInputAction: TextInputAction.search,
        style: AppTextStyles.bodyMedium,
        decoration: InputDecoration(
          hintText: widget.hint,
          hintMaxLines: _hintMaxLines,
          hintStyle: AppTextStyles.bodySmall.copyWith(
            color: AppColors.textTertiary,
          ),
          prefixIcon: const Icon(Icons.search, size: AppTheme.iconS),
          // Only while there is something to clear. An `IconButton`, so the
          // 48 dp target and its name (§13.2, §13.4).
          suffixIcon: _hasText
              ? IconButton(
                  tooltip: kClearSearch,
                  icon: const Icon(Icons.close, size: AppTheme.iconS),
                  onPressed: _clear,
                )
              : null,
          // The field's fault, under it (§14 rule 1). A widget, not
          // `errorText`: that one is cut to a number of lines with an
          // ellipsis, and a sentence wraps (§13.3); and it is a live region
          // only where the platform cannot announce, which leaves a browser
          // silent about a sentence that appears away from the focus.
          error: switch (widget.message) {
            final message? => Semantics(liveRegion: true, child: Text(message)),
            null => null,
          },
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(
            vertical: AppTheme.spacingS,
          ),
          filled: true,
          fillColor: AppColors.secondary,
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
            borderSide: const BorderSide(color: AppColors.borderStrong),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
            borderSide: const BorderSide(color: AppColors.borderFocus),
          ),
        ),
      ),
    );
  }

  /// The hint says what the list searches, and nothing else on the page
  /// does: at 150 % text one line cut « Nom ou adresse du salon… » with an
  /// ellipsis (§13.3). It wraps, and the field grows with it.
  static const int _hintMaxLines = 3;
}
