import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/text_styles.dart';
import '../../../models/salon_validation.dart'
    show kRefusalNoteMaxCodePoints, refusalNoteLength;
import 'admin_remote_image.dart';
import 'status_chip.dart';

/// Shared building blocks for the admin support views (salon / client detail).
/// Design: docs/design/admin-console-ui.md §3.

/// The box of a support view's card: white on the page, the medium radius, a
/// hairline, `spacingM` inside — [AdminProfileCard]'s, and the salon page's
/// « Propriétaire » card under it (`AdminOwnerCard`).
class AdminDetailCard extends StatelessWidget {
  const AdminDetailCard({super.key, required this.child});

  final Widget child;

  /// The hairline's width — `Border.all`'s default, named so [inset] and
  /// the box cannot come apart.
  static const double _line = 1;

  /// What the box takes of its own width, both sides together: the padding
  /// and the hairline. A layout that measures a card's text takes it off
  /// (docs/design/admin-salons-list-owner.md §2.9).
  static const double inset = 2 * (AppTheme.spacingM + _line);

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(AppTheme.spacingM),
    decoration: BoxDecoration(
      color: AppColors.secondary,
      borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
      border: Border.all(color: AppColors.border, width: _line),
    ),
    child: child,
  );
}

/// A label over its value, as [AdminProfileCard] draws its rows: the cards of
/// a support view read as one.
class AdminCardRow extends StatelessWidget {
  const AdminCardRow({super.key, required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: AdminProfileCard.labelStyle),
      child,
    ],
  );
}

/// A titled profile card: entity name + status chip, then label/value rows.
class AdminProfileCard extends StatelessWidget {
  const AdminProfileCard({
    super.key,
    required this.title,
    required this.status,
    required List<(String, String)> this.rows,
    this.footer,
  }) : widgetRows = null;

  /// A card whose rows' values are widgets: an address with its copy button
  /// and its state. A plain value is a `Text` in [valueStyle].
  const AdminProfileCard.widgets({
    super.key,
    required this.title,
    required this.status,
    required List<(String, Widget)> rows,
    this.footer,
  }) : rows = null,
       widgetRows = rows;

  final String title;
  final String status;

  /// The rows, a label over its value: these, or [widgetRows].
  final List<(String, String)>? rows;
  final List<(String, Widget)>? widgetRows;

  /// Under the last row: what a string cannot be — the salon page's « Page
  /// publique », whose value is a link.
  final Widget? footer;

  /// A row's label, and its value — the styles a card beside this one draws
  /// its own rows in, and a layout measures a value with.
  static final TextStyle labelStyle = AppTextStyles.bodySmall.copyWith(
    color: AppColors.textTertiary,
  );
  static const TextStyle valueStyle = AppTextStyles.bodyMedium;

  List<(String, Widget)> get _values =>
      widgetRows ??
      [
        for (final (label, value) in rows ?? const <(String, String)>[])
          (label, Text(value, style: valueStyle)),
      ];

  @override
  Widget build(BuildContext context) {
    return AdminDetailCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // A name and its badge (SYSTEM.md §13.3): at opposite ends while
          // both fit, and the pill under the name when they do not — a
          // `Row` gave the name what the pill left, and at 200 % text in the
          // salon page's left column that broke « Suspendu » in two.
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: AppTheme.spacingS,
              runSpacing: AppTheme.spacingXS,
              children: [
                Text(title, style: AppTextStyles.titleMedium),
                StatusChip.forStatus(status),
              ],
            ),
          ),
          const SizedBox(height: AppTheme.spacingM),
          for (final (label, value) in _values)
            Padding(
              padding: const EdgeInsets.only(bottom: AppTheme.spacingSM),
              child: AdminCardRow(label: label, child: value),
            ),
          ?footer,
        ],
      ),
    );
  }
}

class AdminEvidenceImage extends StatelessWidget {
  const AdminEvidenceImage({
    super.key,
    required this.url,
    this.caption,
    this.onReload,
  });

  final String? url;
  final String? caption;

  /// Reloads the record the signed [url] came from, which signs a new one:
  /// the failed image's way out (AdminRemoteImage.onReload).
  final VoidCallback? onReload;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (caption != null) ...[
          Text(caption!, style: AppTextStyles.titleSmall),
          const SizedBox(height: AppTheme.spacingS),
        ],
        ClipRRect(
          borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
          child: SizedBox(
            width: 240,
            height: 260,
            child: url == null
                ? const ColoredBox(
                    color: AppColors.surfaceVariant,
                    child: Center(
                      child: Icon(
                        Icons.receipt_long_outlined,
                        color: AppColors.textTertiary,
                      ),
                    ),
                  )
                : GestureDetector(
                    onTap: () => showDialog<void>(
                      context: context,
                      builder: (dialogContext) => Dialog(
                        backgroundColor: Colors.transparent,
                        child: InteractiveViewer(
                          child: AdminRemoteImage(
                            url: url!,
                            fit: BoxFit.contain,
                            // The page reloads under the zoom: close it first,
                            // or it keeps the dead link.
                            onReload: onReload == null
                                ? null
                                : () {
                                    Navigator.of(dialogContext).pop();
                                    onReload!();
                                  },
                          ),
                        ),
                      ),
                    ),
                    // A signed deposit link on R2's origin, which sends the
                    // console no CORS header (admin-remote-images.md).
                    child: AdminRemoteImage(url: url!, onReload: onReload),
                  ),
          ),
        ),
      ],
    );
  }
}

/// The sticky bottom action bar shared by the support views.
///
/// A `Wrap`, end-aligned, with the gap between its buttons: a `Row` of
/// fixed-width buttons ran off a narrow window (the salon's three needed
/// 604dp of the 599 a 840dp console gives), and a label that grows at 200 %
/// text took its bar with it. The buttons move to a second line instead.
///
/// [note] is the line above the buttons that says why one of them is disabled
/// ([AdminBarNote]). It comes and goes without moving the buttons in the
/// tree: they keep their focus.
class AdminActionBar extends StatelessWidget {
  const AdminActionBar({super.key, required this.children, this.note});

  final List<Widget> children;
  final Widget? note;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppTheme.spacingM),
      decoration: const BoxDecoration(
        color: AppColors.secondary,
        border: Border(top: BorderSide(color: AppColors.divider)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (note case final note?)
            Padding(
              padding: const EdgeInsets.only(bottom: AppTheme.spacingS),
              child: note,
            ),
          Wrap(
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppTheme.spacingM,
            runSpacing: AppTheme.spacingS,
            children: children,
          ),
        ],
      ),
    );
  }
}

/// An icon and a sentence in a support view's bar: why a button is disabled,
/// or what is left to finish — in words and with a glyph, never by the grey
/// of the button alone (SYSTEM.md §13.6).
class AdminBarNote extends StatelessWidget {
  const AdminBarNote({super.key, required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: AppTheme.spacingS),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: AppTheme.iconS, color: AppColors.textSecondary),
          const SizedBox(width: AppTheme.spacingS),
          Expanded(child: Text(text, style: AppTextStyles.bodyMedium)),
        ],
      ),
    );
  }
}

/// Under a note's field: its rules, which stay there, error or not, and its
/// live counter — counted as the server counts, in code points of the trimmed
/// text ([refusalNoteLength]), not in the grapheme clusters a `maxLength`
/// counts.
class AdminNoteFooter extends StatelessWidget {
  const AdminNoteFooter({super.key, required this.rules, required this.note});

  final String rules;

  /// The text typed so far, as typed.
  final String note;

  /// « 12 / 500 ».
  static String counter(int used) => '$used / $kRefusalNoteMaxCodePoints';

  @override
  Widget build(BuildContext context) {
    final length = refusalNoteLength(note);
    final muted = AppTextStyles.bodySmall.copyWith(
      color: AppColors.textTertiary,
    );
    return Padding(
      padding: const EdgeInsets.only(top: AppTheme.spacingXS),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(rules, style: muted)),
          const SizedBox(width: AppTheme.spacingS),
          Text(
            counter(length),
            semanticsLabel: '$length caractères sur $kRefusalNoteMaxCodePoints',
            style: length > kRefusalNoteMaxCodePoints
                ? AppTextStyles.bodySmall.copyWith(color: AppColors.error)
                : muted,
          ),
        ],
      ),
    );
  }
}
