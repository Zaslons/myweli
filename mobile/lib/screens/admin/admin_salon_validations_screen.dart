import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/constants/unnamed_salon.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/text_styles.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/salon_time.dart';
import '../../models/admin_salon_validation.dart';
import '../../models/salon_validation.dart';
import '../../providers/admin/admin_salon_validation_count_provider.dart';
import '../../providers/admin/admin_salon_validations_provider.dart';
import 'widgets/admin_data_table.dart';
import 'widgets/admin_pager.dart';
import 'widgets/admin_scaffold.dart';
import 'widgets/admin_segmented_control.dart';
import 'widgets/admin_stacked_table.dart';
import 'widgets/status_chip.dart';
import 'widgets/validation_unavailable.dart';

/// « Salons à valider » — the queue of salons asking to go public (B0.18 —
/// docs/design/salon-go-live-approval.md §4.2).
///
/// - **Three tabs**: « En attente » (the oldest request first — suspended
///   salons are not in it, §3.5), « Refusés », « Validés » (the latest
///   decision first). 50 per page, previous / next.
/// - **A row**: the salon, its commune and city, its country (decision 123's
///   first evidence), the date that tab is about — asked, refused or
///   validated — the owner's e-mail or phone, and the KYC documents sent.
///   A row opens the request (`/admin/salon-validations/:id`).
/// - **The four states** are [AdminDataTable]'s; after a decision the row
///   has already left its tab, and the sidebar's count re-reads
///   ([AdminSalonValidationDetailProvider] does both).
/// - **Before the backend deploy** (§9.2 — the console goes live first) the
///   server has no such route: a calm sentence that says so, never an error,
///   and no tabs to choose between.
class AdminSalonValidationsScreen extends StatefulWidget {
  const AdminSalonValidationsScreen({super.key});

  /// The page's title — the sidebar's and the dashboard's words.
  static const title = 'Salons à valider';

  @override
  State<AdminSalonValidationsScreen> createState() =>
      _AdminSalonValidationsScreenState();
}

class _AdminSalonValidationsScreenState
    extends State<AdminSalonValidationsScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _reload();
    });
  }

  /// The tab, and the sidebar's count with it: arriving here, or asking for
  /// a refresh, is when the admin wants both current.
  void _reload() {
    context.read<AdminSalonValidationsProvider>().load();
    context.read<AdminSalonValidationCountProvider?>()?.load();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.watch<AdminSalonValidationsProvider>();
    return AdminScaffold(
      title: AdminSalonValidationsScreen.title,
      actions: [
        IconButton(
          tooltip: 'Rafraîchir',
          icon: const Icon(Icons.refresh, size: AppTheme.iconS),
          onPressed: _reload,
        ),
      ],
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppTheme.spacingL),
        child: p.unavailable
            ? const AdminValidationUnavailable()
            : _queue(context, p),
      ),
    );
  }

  Widget _queue(BuildContext context, AdminSalonValidationsProvider p) {
    final tab = p.tab;
    final empty = _Empty.of(tab);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Scrolls sideways rather than overflowing when the three labels at
        // 200 % text are wider than a narrow window.
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: AdminSegmentedControl(
            labels: const ['En attente', 'Refusés', 'Validés'],
            selected: AdminSalonValidationsProvider.tabs.indexOf(tab),
            onSelect: (i) => context
                .read<AdminSalonValidationsProvider>()
                .setTab(AdminSalonValidationsProvider.tabs[i]),
          ),
        ),
        const SizedBox(height: AppTheme.spacingM),
        // Six columns while each column holds its words whole; one stacked
        // column when it cannot — a narrow window at 200 % text broke
        // « Pays », « Documents » and « aucun » inside the word (§13.3).
        // Measured by [AdminStackedTable], never a constant.
        AdminStackedTable(
          // Nothing asked yet is the loading shape (SYSTEM.md §12.1): a
          // store emptied by the session's end, under this page, never
          // reads « Aucun salon en attente. » while the login comes in.
          isLoading: p.isLoading || !p.hasAnswer,
          error: p.error,
          onRetry: () => context.read<AdminSalonValidationsProvider>().load(),
          emptyIcon: empty.icon,
          emptyTitle: empty.title,
          emptyDescription: empty.description,
          stackedLabel: 'Salon',
          columns: _columns(tab, p.items),
          rows: [
            for (final item in p.items)
              AdminStackedRow(
                onTap: () => _open(context, item),
                cells: _cells(item, tab),
                block: _block(item, tab),
              ),
          ],
        ),
        // Whenever there is a page to go to — an empty page past the first
        // keeps « Précédent », the way out. Kept while the next page loads:
        // unmounting it took the focus from the « Suivant » just pressed, and
        // a keyboard admin started again from the sidebar on every page. A
        // page asked for meanwhile wins (the provider's sequence).
        if (p.error == null && (p.items.isNotEmpty || p.hasPrev || p.hasNext))
          AdminPager(
            total: p.total,
            one: 'demande',
            other: 'demandes',
            page: p.page,
            hasPrev: p.hasPrev,
            hasNext: p.hasNext,
            onPrev: () =>
                context.read<AdminSalonValidationsProvider>().prevPage(),
            onNext: () =>
                context.read<AdminSalonValidationsProvider>().nextPage(),
          ),
      ],
    );
  }

  /// §4.2's columns, their shares of the row, and the strings each must
  /// hold whole on this page: every cell that wraps. The owner's contact is
  /// one ellipsised line, and is not asked.
  static List<AdminStackedColumn> _columns(
    SalonValidationState tab,
    List<SalonValidationQueueItem> items,
  ) {
    const cell = AppTextStyles.bodyMedium;
    List<AdminCellText> words(String Function(SalonValidationQueueItem) of) => [
      for (final item in items) AdminCellText.words(of(item), cell),
    ];
    return [
      AdminStackedColumn(
        'Salon',
        flex: 3,
        texts: words((item) => salonNameOr(item.name, kUnnamedSalon)),
      ),
      AdminStackedColumn('Commune, ville', flex: 3, texts: words(_place)),
      AdminStackedColumn(
        'Pays',
        flex: 1,
        texts: words((item) => item.countryCode ?? '—'),
      ),
      AdminStackedColumn(
        _dateColumn(tab),
        flex: 2,
        texts: words((item) => _date(item.dateFor(tab))),
      ),
      const AdminStackedColumn('Propriétaire (e-mail ou téléphone)', flex: 4),
      AdminStackedColumn('Documents KYC', flex: 2, texts: words(_kyc)),
    ];
  }

  void _open(BuildContext context, SalonValidationQueueItem item) => context
      .push('/admin/salon-validations/${Uri.encodeComponent(item.providerId)}');

  static String _kyc(SalonValidationQueueItem item) =>
      item.kycDocCount == 0 ? 'aucun' : '${item.kycDocCount}';

  /// One request as a block: its name, then each column's label and value —
  /// the table's facts, when its columns are too narrow to hold them.
  static List<Widget> _block(
    SalonValidationQueueItem item,
    SalonValidationState tab,
  ) => [
    _salonCell(item),
    AdminStackedFact(label: 'Commune, ville', value: _place(item)),
    AdminStackedFact(label: 'Pays', value: item.countryCode ?? '—'),
    AdminStackedFact(label: _dateColumn(tab), value: _date(item.dateFor(tab))),
    // One line, as in the table: an e-mail is one long word, and a declared
    // ellipsis beats a break inside it (§13.3).
    AdminStackedFact.below(
      label: 'Propriétaire',
      child: Text(
        item.ownerContact ?? 'sans propriétaire',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AdminStackedTable.blockValueStyle,
      ),
    ),
    AdminStackedFact(label: 'Documents KYC', value: _kyc(item)),
  ];

  /// The salon's name, and what in the row asks for attention.
  static Widget _salonCell(SalonValidationQueueItem item) {
    final chips = [
      // « Validés » holds the validations still to finish — the one row
      // there that asks for something.
      if (item.validation.isFinishing)
        StatusChip.forValidation(item.validation),
      // A suspended salon is in « Refusés » or « Validés », never waiting.
      if (item.salonStatus == 'suspended') StatusChip.forStatus('suspended'),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          salonNameOr(item.name, kUnnamedSalon),
          style: AppTextStyles.bodyMedium,
        ),
        if (chips.isNotEmpty) ...[
          const SizedBox(height: AppTheme.spacingXS),
          Wrap(
            spacing: AppTheme.spacingXS,
            runSpacing: AppTheme.spacingXS,
            children: chips,
          ),
        ],
      ],
    );
  }

  /// One request as the table's six cells.
  static List<Widget> _cells(
    SalonValidationQueueItem item,
    SalonValidationState tab,
  ) {
    final muted = AppTextStyles.bodyMedium.copyWith(
      color: AppColors.textSecondary,
    );
    return [
      _salonCell(item),
      Text(_place(item), style: muted),
      Text(item.countryCode ?? '—', style: muted),
      Text(_date(item.dateFor(tab)), style: muted),
      Text(
        // The server's « no active owner » — the restore's own word for it.
        item.ownerContact ?? 'sans propriétaire',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: muted,
      ),
      Text(_kyc(item), style: muted),
    ];
  }

  /// « Demandé le » on « En attente »; the decision's date elsewhere — the
  /// date each tab is sorted by.
  static String _dateColumn(SalonValidationState tab) => switch (tab) {
    SalonValidationState.refused => 'Refusé le',
    SalonValidationState.approved => 'Validé le',
    _ => 'Demandé le',
  };

  static String _place(SalonValidationQueueItem item) {
    final parts = [
      for (final p in [item.commune, item.city])
        if (p != null && p.trim().isNotEmpty) p.trim(),
    ];
    return parts.isEmpty ? '—' : parts.join(', ');
  }

  /// « 12 nov. 2026 » in the salon's time — breaks only between words, so a
  /// narrow column wraps it whole (`formatDateCompact`). A row carries no
  /// timezone: the market's default.
  static String _date(DateTime? d) =>
      d == null ? '—' : Formatters.formatDateCompact(toSalonTime(d));
}

/// Each tab's empty state.
class _Empty {
  const _Empty(this.icon, this.title, this.description);

  final IconData icon;
  final String title;
  final String description;

  static _Empty of(SalonValidationState tab) => switch (tab) {
    SalonValidationState.refused => const _Empty(
      Icons.block,
      'Aucun salon refusé.',
      'Les demandes que vous refusez apparaîtront ici.',
    ),
    SalonValidationState.approved => const _Empty(
      Icons.check_circle_outline,
      'Aucun salon validé.',
      'Les salons que vous validez apparaîtront ici.',
    ),
    _ => const _Empty(
      Icons.add_business_outlined,
      'Aucun salon en attente.',
      'Les nouvelles demandes de mise en ligne arriveront ici.',
    ),
  };
}
