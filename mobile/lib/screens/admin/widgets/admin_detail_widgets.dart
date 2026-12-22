import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/text_styles.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/text_fit.dart';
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
    required this.rows,
    this.footer,
  });

  final String title;
  final String status;
  final List<(String, String)> rows;

  /// Under the last row: what a string cannot be — the salon page's « Page
  /// publique », whose value is a link.
  final Widget? footer;

  /// A row's label, and its value — the styles a card beside this one draws
  /// its own rows in, and a layout measures a value with.
  static final TextStyle labelStyle = AppTextStyles.bodySmall.copyWith(
    color: AppColors.textTertiary,
  );
  static const TextStyle valueStyle = AppTextStyles.bodyMedium;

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
          for (final (label, value) in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: AppTheme.spacingSM),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: labelStyle),
                  Text(value, style: valueStyle),
                ],
              ),
            ),
          ?footer,
        ],
      ),
    );
  }
}

/// "Derniers rendez-vous" — a compact table of an entity's recent appointments
/// (date · statut · montant · client). Empty state included.
class AdminBookingsCard extends StatelessWidget {
  const AdminBookingsCard({super.key, required this.items, this.onOpenDispute});

  final List<Map<String, dynamic>> items;

  /// When set, each row shows an "Ouvrir un litige" action carrying the
  /// appointment id (the support-view → dispute-creation entry point).
  final void Function(String appointmentId)? onOpenDispute;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Derniers rendez-vous', style: AppTextStyles.titleSmall),
        const SizedBox(height: AppTheme.spacingS),
        if (items.isEmpty)
          Text(
            'Aucun rendez-vous.',
            style: AppTextStyles.bodySmall.copyWith(
              color: AppColors.textTertiary,
            ),
          )
        else
          Container(
            decoration: BoxDecoration(
              color: AppColors.secondary,
              borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              children: [
                for (var i = 0; i < items.length; i++)
                  _row(items[i], last: i == items.length - 1),
              ],
            ),
          ),
      ],
    );
  }

  Widget _row(Map<String, dynamic> a, {required bool last}) {
    final date = DateTime.tryParse('${a['appointmentDate'] ?? ''}');
    final price = a['totalPrice'] as num?;
    final dateText = date == null ? '—' : Formatters.formatDateShort(date);
    // Platform console — platform currency by design (multi-pays).
    final priceText = price == null
        ? '—'
        : Formatters.formatCurrency(price.toDouble());
    final muted = AppTextStyles.bodyMedium.copyWith(
      color: AppColors.textSecondary,
    );
    final dateCell = Text(dateText, style: AppTextStyles.bodyMedium);
    final statusCell = Align(
      alignment: Alignment.centerLeft,
      child: StatusChip.forStatus('${a['status'] ?? ''}'),
    );
    final priceCell = Text(priceText, style: muted);
    final clientCell = Text(
      '${a['clientName'] ?? '—'}',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: muted,
    );
    final dispute = onOpenDispute == null
        ? null
        : SizedBox(
            width: _disputeWidth,
            child: IconButton(
              tooltip: 'Ouvrir un litige',
              icon: const Icon(Icons.gavel_outlined, size: AppTheme.iconS),
              onPressed: () => onOpenDispute!('${a['id']}'),
            ),
          );
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppTheme.spacingM,
        vertical: AppTheme.spacingSM,
      ),
      decoration: BoxDecoration(
        border: last
            ? null
            : const Border(bottom: BorderSide(color: AppColors.divider)),
      ),
      // One line, in fixed shares (date 3 · status 2 · price 2 · client 3),
      // while the date and the price fit theirs; else two lines — date and
      // status, then price and client — each line in halves (B7.10, SYSTEM
      // §21 row 96). A seven-digit price broke inside its 2-in-10 share at
      // 600 dp and 200 % text. Measured with [TextFit], never a constant.
      child: LayoutBuilder(
        builder: (context, box) {
          final fit = TextFit.of(context);
          final share =
              (box.maxWidth - (dispute == null ? 0 : _disputeWidth)) / 10;
          final oneLine =
              fit.holds(share * 3, [
                (text: dateText, style: AppTextStyles.bodyMedium),
              ]) &&
              fit.holds(share * 2, [(text: priceText, style: muted)]);
          if (oneLine) {
            return Row(
              children: [
                Expanded(flex: 3, child: dateCell),
                Expanded(flex: 2, child: statusCell),
                Expanded(flex: 2, child: priceCell),
                Expanded(flex: 3, child: clientCell),
                ?dispute,
              ],
            );
          }
          return Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: dateCell),
                        Expanded(child: statusCell),
                      ],
                    ),
                    const SizedBox(height: AppTheme.spacingXS),
                    Row(
                      children: [
                        Expanded(child: priceCell),
                        Expanded(child: clientCell),
                      ],
                    ),
                  ],
                ),
              ),
              ?dispute,
            ],
          );
        },
      ),
    );
  }

  /// The « Ouvrir un litige » action's slot.
  static const double _disputeWidth = 40;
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
