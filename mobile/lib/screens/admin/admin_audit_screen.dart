import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/router/admin_router.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/text_styles.dart';
import '../../core/utils/client_labels.dart';
import '../../core/utils/formatters.dart';
import '../../models/admin_client.dart';
import '../../providers/admin/admin_audit_provider.dart';
import 'widgets/admin_data_table.dart';
import 'widgets/admin_pager.dart';
import 'widgets/admin_scaffold.dart';
import 'widgets/audit_actions.dart';

/// The append-only admin audit log ("Journal"): read-only, filterable by action,
/// paginated. Design: docs/design/admin-console-ui.md §3.
///
/// A line about a client opens their page (docs/design/
/// admin-clients-page-erase.md §2.13); the line of an erase has no page to
/// open, and says why it was done.
class AdminAuditScreen extends StatefulWidget {
  const AdminAuditScreen({super.key});

  @override
  State<AdminAuditScreen> createState() => _AdminAuditScreenState();
}

class _AdminAuditScreenState extends State<AdminAuditScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => context.read<AdminAuditProvider>().load(),
    );
  }

  /// Each line's link, by the line.
  final _linkFocus = <String, FocusNode>{};

  FocusNode _focusOf(Map<String, dynamic> e) => _linkFocus['${e['id']}'] ??=
      FocusNode(debugLabel: ClientLabels.openClientPage);

  @override
  void dispose() {
    for (final node in _linkFocus.values) {
      node.dispose();
    }
    super.dispose();
  }

  /// The client's page over this one. Once it is left the log is read again:
  /// what was done there has its line.
  Future<void> _openClient(ClientId id) async {
    final left = await openPageOrGoBack(
      context,
      '/admin/users/${Uri.encodeComponent(id)}',
    );
    if (left && mounted) await context.read<AdminAuditProvider>().load();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.watch<AdminAuditProvider>();
    return AdminScaffold(
      title: 'Journal',
      actions: [_ActionFilter(value: p.action)],
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppTheme.spacingL),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AdminDataTable(
              isLoading: p.isLoading,
              error: p.error,
              onRetry: () => context.read<AdminAuditProvider>().load(),
              emptyIcon: Icons.history,
              emptyTitle: 'Aucune entrée',
              emptyDescription: 'Aucune action ne correspond à ce filtre.',
              columns: const [
                AdminColumn('Quand', flex: 3),
                AdminColumn('Action', flex: 3),
                AdminColumn('Cible', flex: 3),
                AdminColumn('Motif', flex: 3),
                AdminColumn('Acteur', flex: 2),
              ],
              rows: [
                for (final e in p.items)
                  AdminRow(
                    key: switch (e['id']) {
                      final String id => ValueKey(id),
                      _ => null,
                    },
                    cells: [
                      Text(
                        _when(e['createdAt']),
                        style: AppTextStyles.bodyMedium.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                      Text(auditEntryLabel(e), style: AppTextStyles.bodyMedium),
                      _targetCell(e),
                      Text(
                        // Whole: a payment's note is read nowhere else.
                        auditEntryReason(e),
                        style: AppTextStyles.bodyMedium.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                      Text(
                        '${e['actorAdminId'] ?? '—'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.bodyMedium.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
            // Hidden while a page loads and with no rows, as it always was
            // here (docs/design/admin-salons-list-owner.md §2.11).
            if (!p.isLoading && p.error == null && p.items.isNotEmpty)
              AdminPager(
                total: p.total,
                one: 'entrée',
                other: 'entrées',
                page: p.page,
                hasPrev: p.hasPrev,
                hasNext: p.hasNext,
                onPrev: () => context.read<AdminAuditProvider>().prevPage(),
                onNext: () => context.read<AdminAuditProvider>().nextPage(),
              ),
          ],
        ),
      ),
    );
  }

  /// A line's day and hour; null when the server's date cannot be read.
  static ({String date, String time})? _stamp(Object? raw) {
    final d = DateTime.tryParse('${raw ?? ''}');
    if (d == null) return null;
    // Device time ON PURPOSE — the internal ops console reads audit stamps
    // in the operator's own zone (docs/design/timezone-salon-time.md §2);
    // this is the grep-pin allowlist's single `.toLocal()` exception.
    final local = d.toLocal();
    return (
      date: Formatters.formatDateShort(local),
      time: Formatters.formatTime(local),
    );
  }

  String _when(Object? raw) => switch (_stamp(raw)) {
    (:final date, :final time) => '$date $time',
    null => '—',
  };

  /// The raw target, whole, and the way to its page when it is a client who
  /// can have one. The link takes the focus when it is pressed, with the mouse too, so
  /// that « Retour » finds it there.
  Widget _targetCell(Map<String, dynamic> e) {
    final target = Text(
      _target(e),
      style: AppTextStyles.bodyMedium.copyWith(color: AppColors.textSecondary),
    );
    final client = auditEntryClient(e);
    if (client == null) return target;
    final focus = _focusOf(e);
    return Row(
      children: [
        Flexible(child: target),
        // Not `IconButton.tooltip`, which would be heard beside the name.
        Tooltip(
          message: ClientLabels.openClientPage,
          excludeFromSemantics: true,
          child: IconButton(
            focusNode: focus,
            icon: Icon(
              Icons.person_outline,
              size: AppTheme.iconS,
              semanticLabel: switch (_stamp(e['createdAt'])) {
                (:final date, :final time) => ClientLabels.openClientPageOf(
                  date,
                  time,
                ),
                null => ClientLabels.openClientPage,
              },
            ),
            onPressed: () {
              focus.requestFocus();
              _openClient(client);
            },
          ),
        ),
      ],
    );
  }

  String _target(Map<String, dynamic> e) {
    final type = e['targetType'];
    final id = e['targetId'];
    if (type == null && id == null) return '—';
    return '${type ?? '—'} · ${id ?? '—'}';
  }
}

class _ActionFilter extends StatelessWidget {
  const _ActionFilter({required this.value});
  final String? value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppTheme.spacingSM),
      decoration: BoxDecoration(
        color: AppColors.secondary,
        borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
        border: Border.all(color: AppColors.borderStrong),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String?>(
          value: value,
          isDense: true,
          borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
          style: AppTextStyles.bodyMedium,
          icon: const Icon(Icons.keyboard_arrow_down, size: AppTheme.iconS),
          items: [
            const DropdownMenuItem(
              value: null,
              child: Text('Toutes les actions'),
            ),
            for (final entry in kAuditActions.entries)
              DropdownMenuItem(value: entry.key, child: Text(entry.value)),
          ],
          onChanged: (v) => context.read<AdminAuditProvider>().setAction(v),
        ),
      ),
    );
  }
}
