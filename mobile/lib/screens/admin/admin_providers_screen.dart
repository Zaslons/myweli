import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/constants/unnamed_salon.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/text_styles.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/salon_id.dart';
import '../../core/utils/status_labels.dart';
import '../../models/admin_salon_owner.dart';
import '../../providers/admin/admin_providers_provider.dart';
import '../../widgets/common/app_button.dart';
import '../../widgets/common/app_snack_bar.dart';
import 'widgets/account_lookup_dialog.dart';
import 'widgets/admin_owner_contact.dart';
import 'widgets/admin_pager.dart';
import 'widgets/admin_scaffold.dart';
import 'widgets/admin_search_field.dart';
import 'widgets/admin_segmented_control.dart';
import 'widgets/admin_stacked_table.dart';
import 'widgets/reason_dialog.dart';
import 'widgets/restore_outcome.dart';
import 'widgets/status_chip.dart';

/// Under the search field when it holds an « @ » (§2.6): the list's search
/// rides in the web address, so an address is never sent there.
const kSearchHoldsAddress =
    'Pour chercher une adresse e-mail, utilisez « $kFindByEmail ».';

/// What « Rafraîchir » says once the list was read again — `BrandRefresh`'s
/// words.
const kListRefreshed = 'Liste mise à jour';

/// The Salons list (B20.1 — docs/design/admin-salons-list-owner.md §2.1–§2.6;
/// the console's frame is docs/design/admin-console-ui.md §3).
///
/// - **Above the table**, on one line that wraps: the tabs « Tous » ·
///   « Brouillons » · « Actifs » · « Suspendus », and at the end « Trouver
///   par e-mail ». The top bar holds the search and « Rafraîchir ».
/// - **A row**: the salon, its owner's contact ([AdminOwnerContact]), its
///   commune, its status, its note, and its actions (feature, suspend or
///   lift). A row opens the salon's page; « Copier », the star and the action
///   button take their own press.
/// - **A table while its columns hold their content, blocks when they do
///   not** — measured by [AdminStackedTable], never a constant (§2.4).
/// - **Under the table**: the server's count and the page ([AdminPager]),
///   from the first answer on.
/// - **The states** are the store's ([AdminProvidersProvider]): a row on
///   screen always belongs to the tab, the search and the page on screen.
class AdminProvidersScreen extends StatefulWidget {
  const AdminProvidersScreen({super.key});

  @override
  State<AdminProvidersScreen> createState() => _AdminProvidersScreenState();
}

class _AdminProvidersScreenState extends State<AdminProvidersScreen> {
  /// The search field's focus, the screen's own: « Effacer la recherche » in
  /// the empty state disappears when pressed, and the focus goes to the field
  /// it has just emptied (§2.6; SYSTEM.md §13.5).
  final _searchFocus = FocusNode(debugLabel: 'recherche des salons');

  /// « Rafraîchir »'s focus, the screen's own: « Réessayer » on the line of
  /// a failed re-read disappears when pressed, and the focus goes to the
  /// button that does the same read and stays ([_retry]; SYSTEM.md §13.5).
  final _refreshFocus = FocusNode(debugLabel: 'Rafraîchir');

  /// Around « Trouver par e-mail », to give it the focus back when its
  /// dialog closes ([_findByEmail]). Never focused itself, and no Tab stop:
  /// the button under it is.
  final _lookupButton = FocusNode(
    debugLabel: 'Trouver par e-mail',
    canRequestFocus: false,
    skipTraversal: true,
  );

  /// The field holds an address the list refused to send: the sentence under
  /// it ([kSearchHoldsAddress]). Taken down when the « @ » is edited away
  /// (§14 rule 2), and whenever the field goes back to the applied query.
  bool _addressRefused = false;

  @override
  void initState() {
    super.initState();
    // Arriving on the list. With rows already held this is a quiet re-read:
    // they stay, and a failure is the line above them (§2.5).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<AdminProvidersProvider>().load();
    });
  }

  @override
  void dispose() {
    _searchFocus.dispose();
    _refreshFocus.dispose();
    _lookupButton.dispose();
    super.dispose();
  }

  /// Enter in the search field, and the field's own clear button (which has
  /// emptied the field, kept the focus, and submits `''`: the list is read
  /// with no search, at once). An address is refused by the store and the
  /// list is left as it is; the field keeps what was typed — and the focus:
  /// Enter takes it out of a field, and this one now holds a fault to edit
  /// away (SYSTEM.md §14: the focus follows the error).
  void _search(String typed) {
    final applied = context.read<AdminProvidersProvider>().search(typed);
    _setAddressRefused(!applied);
    if (!applied) _searchFocus.requestFocus();
  }

  /// Each edit of the field: the sentence leaves once its cause is edited
  /// away, and never appears while typing (§14 rule 2).
  void _typed(String text) {
    if (!AdminProvidersProvider.holdsAddress(text)) _setAddressRefused(false);
  }

  void _setAddressRefused(bool refused) {
    if (_addressRefused != refused) setState(() => _addressRefused = refused);
  }

  /// « Effacer la recherche » under « Aucun résultat ». The field follows the
  /// store's query and empties itself; the button is gone the frame after,
  /// so the focus is sent to the field.
  void _clearSearchFromEmptyState() {
    _setAddressRefused(false);
    context.read<AdminProvidersProvider>().search('');
    _searchFocus.requestFocus();
  }

  /// Another tab puts the applied query back in the field ([AdminSearchField]
  /// follows `resetKey`): what was typed and not sent is dropped, and what
  /// was said about it with it.
  void _selectTab(int index) {
    final p = context.read<AdminProvidersProvider>();
    final tab = AdminProvidersProvider.tabs[index];
    if (tab == p.tab) return;
    _setAddressRefused(false);
    p.setTab(tab);
  }

  /// « Rafraîchir ». Said only when the list WAS read again: a failure is
  /// the line above the rows, or the error with none, and a refresh a tab or
  /// a page overtook says nothing.
  Future<void> _refresh() async {
    final messenger = ScaffoldMessenger.of(context);
    final refreshed = await context.read<AdminProvidersProvider>().refresh();
    if (!refreshed || !mounted) return;
    AppSnackBar.showOn(messenger, kListRefreshed, kind: SnackKind.success);
  }

  /// « Réessayer ».
  ///
  /// On the line « La liste n’a pas été mise à jour. » it is « Rafraîchir »
  /// by another button. The store takes the line down as the read starts,
  /// and the button pressed with it: the focus fell to the page, and a read
  /// that then worked said nothing. So the focus goes to « Rafraîchir »
  /// first — mounted whatever the list shows, and under
  /// [_DisabledKeepsFocus] it keeps the focus while it waits — and the read
  /// is its own: a success says « Liste mise à jour », another failure draws
  /// the line again.
  ///
  /// Two cases stay the quiet [AdminProvidersProvider.load] they were: under
  /// « Chargement impossible », with no row; and on the line while
  /// « Rafraîchir » still waits for an older read that a row's action
  /// overtook — its own press would ask nothing, and this button must read.
  void _retry() {
    final p = context.read<AdminProvidersProvider>();
    final onLine = p.refreshError != null;
    if (onLine) _refreshFocus.requestFocus();
    if (onLine && !p.isRefreshing) {
      _refresh();
    } else {
      p.load();
    }
  }

  /// A salon's page, and on the way back a quiet re-read: what the page did
  /// to the salon is on its row, the total is right, and nothing is said
  /// unless the read fails. Not when the store holds no answer: it is
  /// loading already, or the session ended and emptied it.
  Future<void> _open(SalonId id) async {
    await context.push('/admin/providers/$id');
    if (!mounted) return;
    final p = context.read<AdminProvidersProvider>();
    if (p.hasAnswer) unawaited(p.load());
  }

  /// « Trouver par e-mail » (§2.8). Once it has closed, the focus goes back
  /// to the button (SYSTEM.md §13.5): a press of the mouse never gave it the
  /// focus, so the route has nothing of its own to give back. Asked before
  /// the next frame — when a salon was pressed its page is pushed in that
  /// frame and takes the focus, and the button has it again on the way back,
  /// as it does for the keyboard. When the session ended under the dialog
  /// this screen is gone with it.
  Future<void> _findByEmail() async {
    await showAccountLookupDialog(context, onOpenSalon: _open);
    if (!mounted) return;
    for (final node in _lookupButton.descendants) {
      if (node.canRequestFocus) return node.requestFocus();
    }
  }

  Future<void> _suspend(SalonId id) async {
    final reason = await showReasonDialog(
      context,
      title: 'Suspendre ce salon ?',
      confirmLabel: 'Suspendre',
      isDestructive: true,
      hint: 'Motif (interne)',
      reasonRequired: false,
    );
    if (reason == null || !mounted) return;
    await _run(
      () => context.read<AdminProvidersProvider>().suspend(id, reason),
      'Salon suspendu',
    );
  }

  /// « Lever la suspension » (B0.18 §4.4): the snackbar says where the salon
  /// went — back online, or offline with the reason — from either server.
  Future<void> _restore(SalonId id) async {
    final p = context.read<AdminProvidersProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final ok = await p.restore(id);
    if (!mounted) return;
    showRestoreOutcome(
      messenger,
      ok: ok,
      outcome: p.lastRestore,
      error: p.actionError,
    );
  }

  Future<void> _feature(SalonId id, bool featured) => _run(
    () => context.read<AdminProvidersProvider>().feature(id, featured),
    featured ? 'Mis en avant' : 'Retiré de la mise en avant',
  );

  Future<void> _run(Future<bool> Function() action, String okMsg) async {
    final p = context.read<AdminProvidersProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final ok = await action();
    if (!mounted) return;
    AppSnackBar.outcomeOn(
      messenger,
      ok: ok,
      success: okMsg,
      error: p.actionError ?? 'Échec',
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.watch<AdminProvidersProvider>();
    final empty = _Empty.of(p.tab, p.query);
    // One contact per row, measured and drawn from the same values: the
    // table's measure cannot disagree with what the cell draws.
    final contacts = [for (final r in p.items) _contact(r)];
    return AdminScaffold(
      title: 'Salons',
      actions: [
        AdminSearchField(
          hint: 'Nom ou adresse du salon…',
          semanticsLabel: 'Rechercher un salon',
          value: p.query,
          resetKey: p.tab,
          focusNode: _searchFocus,
          message: _addressRefused ? kSearchHoldsAddress : null,
          onChanged: _typed,
          onSubmitted: _search,
        ),
        const SizedBox(width: AppTheme.spacingS),
        _DisabledKeepsFocus(
          child: IconButton(
            focusNode: _refreshFocus,
            tooltip: 'Rafraîchir',
            icon: const Icon(Icons.refresh, size: AppTheme.iconS),
            // Waits for its answer: a second press would ask twice.
            onPressed: p.isRefreshing ? null : _refresh,
          ),
        ),
      ],
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppTheme.spacingL),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // One line that wraps: the tabs, and « Trouver par e-mail » at
            // the end of it — under the tabs when both do not fit. The whole
            // width, so the free space goes between them.
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppTheme.spacingM,
                runSpacing: AppTheme.spacingS,
                children: [
                  // Scrolls sideways rather than overflowing when the four
                  // labels at 200 % text are wider than a narrow window, as
                  // « Salons à valider » does.
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: AdminSegmentedControl(
                      labels: const [
                        'Tous',
                        'Brouillons',
                        'Actifs',
                        'Suspendus',
                      ],
                      selected: AdminProvidersProvider.tabs.indexOf(p.tab),
                      onSelect: _selectTab,
                    ),
                  ),
                  Focus(
                    focusNode: _lookupButton,
                    includeSemantics: false,
                    child: AppButton(
                      text: kFindByEmail,
                      type: AppButtonType.secondary,
                      isFullWidth: false,
                      onPressed: _findByEmail,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppTheme.spacingM),
            AdminStackedTable(
              // Nothing asked yet is the loading shape too, never « Aucun
              // salon »: a list nobody has read is not an empty list
              // (SYSTEM.md §12.1).
              isLoading: p.isLoading || !p.hasAnswer,
              error: p.error,
              refreshError: p.refreshError,
              onRetry: _retry,
              emptyIcon: empty.icon,
              emptyTitle: empty.title,
              emptyDescription: empty.description,
              emptyActionText: empty.clearsSearch ? kClearSearch : null,
              onEmptyAction: empty.clearsSearch
                  ? _clearSearchFromEmptyState
                  : null,
              stackedLabel: 'Salon',
              columns: _columns(p.items, contacts),
              rows: [
                for (final (i, r) in p.items.indexed)
                  _row(r, contacts[i], p.acting),
              ],
            ),
            // From the first answer on, and while a page loads: unmounting
            // it took the focus from the « Suivant » just pressed. Hidden
            // only where there is nothing to count and no page to leave —
            // page 1 with a total of 0, which is also what the store holds
            // before a tab's or a search's first answer (§2.2).
            if (p.page > 1 || p.total > 0)
              _DisabledKeepsFocus(
                child: AdminPager(
                  total: p.total,
                  one: 'salon',
                  other: 'salons',
                  page: p.page,
                  // While a page loads the count keeps the last total and
                  // neither button can be pressed.
                  hasPrev: p.hasPrev && !p.isLoading,
                  hasNext: p.hasNext && !p.isLoading,
                  onPrev: () =>
                      context.read<AdminProvidersProvider>().prevPage(),
                  onNext: () =>
                      context.read<AdminProvidersProvider>().nextPage(),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// What a status pill takes around its label ([StatusChip]'s padding), and
  /// a button around its own (the theme's, on both button kinds).
  static const double _pillPadding = 2 * AppTheme.spacingSM;
  static const double _buttonPadding = 2 * AppTheme.spacingM;

  /// §2.2's columns, their shares of the row, and every string each draws on
  /// this page with what its controls and padding take (§2.4): the table
  /// stays a table only while all of them hold.
  static List<AdminStackedColumn> _columns(
    List<Map<String, dynamic>> rows,
    List<AdminOwnerContact> contacts,
  ) {
    const cell = AppTextStyles.bodyMedium;
    List<AdminCellText> words(
      String Function(Map<String, dynamic> row) of, {
      TextStyle style = cell,
    }) => [for (final r in rows) AdminCellText.words(of(r), style)];
    return [
      AdminStackedColumn('Salon', flex: 3, texts: words(_name)),
      AdminStackedColumn(
        'Propriétaire',
        flex: 4,
        // Each string carries what the copy button, or a mark's pill, takes
        // beside it.
        texts: [for (final contact in contacts) ...contact.cellTexts],
      ),
      AdminStackedColumn('Commune', flex: 2, texts: words(_commune)),
      AdminStackedColumn(
        'Statut',
        flex: 2,
        fixedWidth: _pillPadding,
        texts: words(_statusLabel, style: AppTextStyles.bodySmall),
      ),
      AdminStackedColumn('Note', flex: 1, texts: words(_rating)),
      AdminStackedColumn(
        'Action',
        flex: 3,
        // The star and the button go one under the other when they must;
        // what may not happen is a button narrower than a word of its label
        // (a control's label may not break). A cell that holds the button
        // holds the star: 48 dp is under any label with its padding.
        fixedWidth: _buttonPadding,
        texts: words(_actionLabel, style: AppTextStyles.labelLarge),
      ),
    ];
  }

  /// One salon, in both of the table's shapes. As blocks (§2.4): its name
  /// and status, then « Propriétaire » with its lines and its button,
  /// « Commune », « Note », then the actions.
  AdminStackedRow _row(
    Map<String, dynamic> r,
    AdminOwnerContact contact,
    bool acting,
  ) {
    // A row of the console's JSON list: the salon's id, from the server.
    final id = SalonId('${r['id']}');
    final muted = AppTextStyles.bodyMedium.copyWith(
      color: AppColors.textSecondary,
    );
    final name = Text(_name(r), style: AppTextStyles.bodyMedium);
    final status = StatusChip.forStatus(_status(r));
    final actions = _actions(id, r, acting);
    return AdminStackedRow(
      onTap: () => _open(id),
      cells: [
        name,
        contact,
        Text(_commune(r), style: muted),
        Align(alignment: Alignment.centerLeft, child: status),
        Text(_rating(r), style: muted),
        actions,
      ],
      block: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            name,
            const SizedBox(height: AppTheme.spacingXS),
            status,
          ],
        ),
        // The contact is its own node, and its sentence starts
        // « Propriétaire : »: the label above it is drawn, and not read as a
        // dangling word of the row's name.
        AdminStackedFact.below(
          label: 'Propriétaire',
          excludeLabelSemantics: true,
          child: contact,
        ),
        AdminStackedFact(label: 'Commune', value: _commune(r)),
        AdminStackedFact(label: 'Note', value: _rating(r)),
        Padding(
          padding: const EdgeInsets.only(top: AppTheme.spacingS),
          child: actions,
        ),
      ],
    );
  }

  /// A salon with no name reads « Salon » (SYSTEM.md §17.2): a draft has
  /// often none yet, and the row drew « — », or an empty title.
  static String _name(Map<String, dynamic> r) =>
      salonNameOr(switch (r['name']) {
        final String name => name,
        _ => null,
      }, kUnnamedSalon);

  static String _commune(Map<String, dynamic> r) => '${r['commune'] ?? '—'}';

  static String _status(Map<String, dynamic> r) => '${r['status'] ?? 'active'}';

  /// The pill's own word, for the measure: what [StatusChip.forStatus] draws.
  static String _statusLabel(Map<String, dynamic> r) =>
      StatusLabels.ofRaw(_status(r)) ?? '—';

  static String _rating(Map<String, dynamic> r) => switch (r['rating']) {
    final num rating => Formatters.formatRating(rating.toDouble()),
    _ => '—',
  };

  static bool _suspended(Map<String, dynamic> r) => r['status'] == 'suspended';

  static String _actionLabel(Map<String, dynamic> r) =>
      _suspended(r) ? 'Lever la suspension' : 'Suspendre';

  /// The row's owner as the cell takes it (§2.3): an owner, no owner, or a
  /// server that does not say. The salon's own phone is the row's
  /// `phoneNumber`; the cell shows it only when it is not the owner's.
  static AdminOwnerContact _contact(Map<String, dynamic> r) {
    final salonPhone = switch (r['phoneNumber']) {
      final String phone => phone,
      _ => null,
    };
    return switch (AdminSalonOwner.ofRow(r)) {
      AdminSalonOwnerUnknown() => const AdminOwnerContact.unknown(),
      AdminSalonOwnerNone() => AdminOwnerContact.none(salonPhone: salonPhone),
      AdminSalonOwnerContact(
        :final email,
        :final phone,
        :final reviewAccount,
      ) =>
        AdminOwnerContact.known(
          email: email,
          phone: phone,
          salonPhone: salonPhone,
          reviewAccount: reviewAccount,
        ),
    };
  }

  Widget _actions(SalonId id, Map<String, dynamic> r, bool acting) {
    final featured = r['featured'] == true;
    final suspended = _suspended(r);
    return Wrap(
      spacing: AppTheme.spacingS,
      runSpacing: AppTheme.spacingS,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        IconButton(
          tooltip: featured ? 'Retirer la mise en avant' : 'Mettre en avant',
          icon: Icon(
            featured ? Icons.star : Icons.star_border,
            size: AppTheme.iconS,
            color: featured ? AppColors.gold : AppColors.textTertiary,
          ),
          onPressed: acting ? null : () => _feature(id, !featured),
        ),
        // Its own width: « Lever la suspension » did not fit the 116dp the
        // old « Réactiver » had, and a fixed box around a label clips it at
        // 200 % text (SYSTEM.md §13.3).
        AppButton(
          text: _actionLabel(r),
          type: suspended ? AppButtonType.primary : AppButtonType.secondary,
          isFullWidth: false,
          onPressed: acting
              ? null
              : () => suspended ? _restore(id) : _suspend(id),
        ),
      ],
    );
  }
}

/// The empty state's words, per tab and with a search (§2.5).
class _Empty {
  const _Empty(
    this.icon,
    this.title,
    this.description, {
    this.clearsSearch = false,
  });

  final IconData icon;
  final String title;
  final String description;

  /// A search found nothing: the way out is « Effacer la recherche ».
  final bool clearsSearch;

  static const _noneUnderFilter = 'Aucun salon ne correspond à ce filtre.';

  static _Empty of(AdminSalonsTab tab, String query) {
    if (query.isNotEmpty) {
      return _Empty(
        Icons.search_off,
        'Aucun résultat',
        'Aucun salon ne correspond à « $query ».',
        clearsSearch: true,
      );
    }
    const icon = Icons.storefront_outlined;
    return switch (tab) {
      AdminSalonsTab.all => const _Empty(
        icon,
        'Aucun salon',
        'Aucun salon n’est encore inscrit.',
      ),
      AdminSalonsTab.drafts => const _Empty(
        icon,
        'Aucun brouillon',
        _noneUnderFilter,
      ),
      AdminSalonsTab.active => const _Empty(
        icon,
        'Aucun salon actif',
        _noneUnderFilter,
      ),
      AdminSalonsTab.suspended => const _Empty(
        icon,
        'Aucun salon suspendu',
        _noneUnderFilter,
      ),
    };
  }
}

/// A control that is disabled as a result of its own press keeps the focus
/// it had (SYSTEM.md §13.5).
///
/// A Material button that becomes disabled stops being focusable, and the
/// focus it held is dropped: « Suivant », pressed from the keyboard, is
/// disabled while its page loads — and the admin's next Tab started again
/// from the sidebar; the same for « Rafraîchir » while it waits for its
/// answer, and for « Suivant » on reaching the last page.
///
/// `NavigationMode.directional` is the framework's own switch for « a
/// disabled control can still hold the focus ». Set for [child] only: the
/// buttons that this screen disables under the admin's hands. What it does
/// to them, in full:
///
/// - a disabled button that has the focus shows its focus ring, and Enter
///   or Space on it asks nothing — but still draws the press's ripple, as
///   if the press had been taken (the framework starts the splash without
///   looking at `enabled`);
/// - EVERY disabled button under it is a Tab stop, not only the one just
///   pressed: « Précédent » on page 1, « Suivant » on the last page, both
///   while a page loads, « Rafraîchir » while it waits. Each is still
///   announced as unavailable.
class _DisabledKeepsFocus extends StatelessWidget {
  const _DisabledKeepsFocus({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => MediaQuery(
    data: MediaQuery.of(
      context,
    ).copyWith(navigationMode: NavigationMode.directional),
    child: child,
  );
}
