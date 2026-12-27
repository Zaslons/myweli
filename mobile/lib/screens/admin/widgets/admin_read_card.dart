import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/text_styles.dart';
import '../../../core/utils/text_fit.dart';
import '../../../providers/admin/admin_provider_detail_provider.dart';
import '../../../widgets/common/app_skeleton.dart';
import '../../../widgets/common/app_snack_bar.dart';
import '../../../widgets/common/inline_feedback.dart';
import 'admin_detail_widgets.dart';

/// « Réessayer », on every card a read feeds.
const kReadCardRetry = 'Réessayer';

/// Wraps the press of a control that leaves the card, or is disabled, under
/// that press: the focus it holds goes to the card first.
typedef KeepCardFocus = VoidCallback Function(VoidCallback press);

/// A titled card fed by the salon page's second read
/// (docs/design/admin-salon-page-offer-payment.md §2.10, §2.13; SYSTEM.md
/// §11.2): « Propriétaire », « Offre » and « Demande de mise en ligne ».
///
/// | [read] | The card shows |
/// |---|---|
/// | `idle`, `loading` | one skeleton bar per width of [skeleton] |
/// | `loaded` | [content] |
/// | `failed` | [failed] and « Réessayer » ([onRetry]) |
/// | `routeMissing` | nothing: the card is not drawn |
///
/// **« Réessayer » leaves the tree under its own press** — the line makes
/// way for the skeleton — and a focused control that leaves hands the focus
/// to whatever held it before: a sidebar entry, on which the next Enter left
/// the salon's page. So the card has a focus node of its own, never a Tab
/// stop, which takes the focus the button held: Enter does nothing there,
/// and Tab goes on to the card's first control (SYSTEM.md §13.5). [content]
/// gets the same help for its own controls ([KeepCardFocus]). The page keeps
/// this card's element when its columns stack, or the node would be lost
/// with it.
class AdminReadCard extends StatefulWidget {
  const AdminReadCard({
    super.key,
    required this.title,
    required this.read,
    required this.skeleton,
    required this.failed,
    required this.content,
    this.onRetry,
    this.focusNode,
  });

  /// A level-2 heading.
  final String title;

  /// Where the read stands.
  final AdminSalonViewRead read;

  /// The skeleton bars' widths, as shares of the card's.
  final List<double> skeleton;

  /// The failed line's sentence.
  final String failed;

  /// What the card draws once [read] is `loaded`.
  final List<Widget> Function(KeepCardFocus keepFocus) content;

  /// « Réessayer », after a failed read; null draws no button.
  final VoidCallback? onRetry;

  /// The card's own node, when its page sends the focus here; the card makes
  /// one otherwise. Its owner disposes it.
  final FocusNode? focusNode;

  /// Whether a card [cardWidth] wide draws « Réessayer » whole on ONE line
  /// under the failed line, whose icon and gap come first ([InlineFeedback]).
  static bool holdsRetry(BuildContext context, TextFit fit, double cardWidth) =>
      holdsButton(
        context,
        fit,
        cardWidth,
        kReadCardRetry,
        before: AppTheme.iconS + AppTheme.spacingS,
      );

  /// Whether a card [cardWidth] wide draws the text button [label] whole on
  /// ONE line, [before] being what stands beside it (SYSTEM.md §13.3: a
  /// control's label may not break). Measured as the button draws it: in the
  /// theme's `TextButton` style alone — a button's label inherits nothing
  /// from the text around it — and with the theme's padding, or with none
  /// at its sides when the button is drawn [padded] false (a link that
  /// stands flush with the text above it). The page stacks its two columns
  /// when this is false of its left one.
  static bool holdsButton(
    BuildContext context,
    TextFit fit,
    double cardWidth,
    String label, {
    double before = 0,
    bool padded = true,
  }) {
    final button = TextButtonTheme.of(context).style;
    final style =
        button?.textStyle?.resolve(const {}) ?? AppTextStyles.labelLarge;
    final padding = !padded
        ? EdgeInsets.zero
        : button?.padding?.resolve(const {}) ??
              const EdgeInsets.symmetric(horizontal: AppTheme.spacingM);
    return fit.lineWidth(label, style.copyWith(inherit: false)) +
            padding.horizontal +
            TextFit.slack <=
        cardWidth - AdminDetailCard.inset - before;
  }

  @override
  State<AdminReadCard> createState() => _AdminReadCardState();
}

class _AdminReadCardState extends State<AdminReadCard> {
  FocusNode? _own;

  /// Where the focus waits once a control has left. Never a Tab stop — it is
  /// not a control.
  FocusNode get _focus =>
      (widget.focusNode ??
            (_own ??= FocusNode(debugLabel: 'carte ${widget.title}')))
        ..skipTraversal = true;

  @override
  void dispose() {
    _own?.dispose();
    super.dispose();
  }

  /// The focus a control of the card holds goes to the card before the
  /// control leaves. A press that did not have the focus (a click) moves
  /// none.
  VoidCallback _keepFocus(VoidCallback press) => () {
    if (_focus.hasFocus) _focus.requestFocus();
    press();
  };

  @override
  Widget build(BuildContext context) {
    final read = widget.read;
    if (read == AdminSalonViewRead.routeMissing) return const SizedBox.shrink();
    return Focus(
      focusNode: _focus,
      // The card's own node in the tree a screen reader walks; the title,
      // the rows and the buttons under it stay the nodes they are.
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        child: AdminDetailCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                headingLevel: 2,
                child: Text(widget.title, style: AppTextStyles.titleSmall),
              ),
              ..._body(read),
            ],
          ),
        ),
      ),
    );
  }

  static const _gap = SizedBox(height: AppTheme.spacingS);

  List<Widget> _body(AdminSalonViewRead read) => switch (read) {
    AdminSalonViewRead.idle || AdminSalonViewRead.loading => [
      _gap,
      AppSkeleton(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (i, width) in widget.skeleton.indexed) ...[
              if (i > 0) const SizedBox(height: AppTheme.spacingS),
              SkeletonBar(widthFactor: width),
            ],
          ],
        ),
      ),
    ],
    // The line brings its own gap above it.
    AdminSalonViewRead.failed => [
      InlineFeedback(
        widget.failed,
        action: switch (widget.onRetry) {
          final retry? => SnackAction(
            label: kReadCardRetry,
            onPressed: _keepFocus(retry),
          ),
          null => null,
        },
      ),
    ],
    AdminSalonViewRead.loaded => [_gap, ...widget.content(_keepFocus)],
    // Returned in `build`: the card is not drawn.
    AdminSalonViewRead.routeMissing => const [],
  };
}
