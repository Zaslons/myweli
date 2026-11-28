import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Brings [child] into view when [message] appears or changes: a form's line
/// after an outcome the person did not scroll to. At 200 % text on a small
/// phone the line under the buttons sits below the fold, and a live region
/// read aloud is not one seen (B16.4b, docs/design/auth-store-twins.md §5.6;
/// SYSTEM.md §14–§15).
///
/// A jump, not an animation — `Scrollable.ensureVisible` at its default
/// `Duration.zero` — so reduce motion has nothing to scale, as
/// `ProSignUpEntry`'s own reveal (pro-android-signup.md §2.2). Outside a
/// scrollable it does nothing.
class RevealWhenShown extends StatefulWidget {
  const RevealWhenShown({
    super.key,
    required this.message,
    required this.child,
  });

  /// What the line says; null or empty while it says nothing.
  final String? message;
  final Widget child;

  @override
  State<RevealWhenShown> createState() => _RevealWhenShownState();
}

class _RevealWhenShownState extends State<RevealWhenShown> {
  bool get _shown => widget.message?.isNotEmpty ?? false;

  @override
  void initState() {
    super.initState();
    if (_shown) _reveal();
  }

  @override
  void didUpdateWidget(RevealWhenShown old) {
    super.didUpdateWidget(old);
    if (_shown && widget.message != old.message) _reveal();
  }

  void _reveal() {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(Scrollable.ensureVisible(context));
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
