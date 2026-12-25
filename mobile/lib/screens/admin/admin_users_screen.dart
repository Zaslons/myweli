import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/text_styles.dart';
import '../../core/utils/client_labels.dart';
import '../../core/utils/status_labels.dart';
import '../../models/admin_client.dart';
import '../../providers/admin/admin_users_provider.dart';
import '../../widgets/common/app_button.dart';
import '../../widgets/common/app_snack_bar.dart';
import 'widgets/account_lookup_dialog.dart';
import 'widgets/admin_client_contact.dart';
import 'widgets/admin_list_shared.dart';
import 'widgets/admin_owner_contact.dart';
import 'widgets/admin_pager.dart';
import 'widgets/admin_scaffold.dart';
import 'widgets/admin_search_field.dart';
import 'widgets/admin_segmented_control.dart';
import 'widgets/admin_stacked_table.dart';
import 'widgets/client_lookup_dialog.dart';
import 'widgets/status_chip.dart';

/// The Clients list (docs/design/admin-clients-page-erase.md §2.2), built on
/// the Salons list (`AdminProvidersScreen`, which says why each piece is as
/// it is): the tabs and « Trouver par e-mail » on one line that wraps, a
/// table that becomes blocks when its columns cannot hold their content, the
/// count and the page under it.
///
/// **A row has no action**: it opens the client's page, where the reason, the
/// bookings to come and the disputes are in view. Its copy button takes its
/// own press.
///
/// The states are the store's ([AdminUsersProvider]): a row on screen always
/// belongs to the tab, the search and the page on screen.
class AdminUsersScreen extends StatefulWidget {
  const AdminUsersScreen({super.key});

  @override
  State<AdminUsersScreen> createState() => _AdminUsersScreenState();
}

class _AdminUsersScreenState extends State<AdminUsersScreen> {
  /// The search field's focus: « Effacer la recherche » in the empty state
  /// disappears when pressed, and the focus goes to the field it emptied.
  final _searchFocus = FocusNode(debugLabel: 'recherche des clients');

  /// « Rafraîchir »'s focus: after a « Réessayer », which disappears when
  /// pressed, and on arriving from an erase, whose row is gone.
  final _refreshFocus = FocusNode(debugLabel: 'Rafraîchir');

  /// Around « Trouver par e-mail », to give it the focus back when its dialog
  /// closes. Never focused itself: the button under it is.
  final _lookupButton = FocusNode(
    debugLabel: 'Trouver par e-mail',
    canRequestFocus: false,
    skipTraversal: true,
  );

  /// Each row's focus, by its client: a quiet re-read that moves a row moves
  /// the focus with it.
  final _rowFocus = <ClientId, FocusNode>{};

  /// The field holds an address the list refused to send
  /// ([kSearchHoldsAddress]). Taken down when the « @ » is edited away, and
  /// whenever the field goes back to the applied query.
  bool _addressRefused = false;

  /// How many times « Voir ces comptes » brought the admin here. Part of the
  /// search field's reset key: on each arrival the field shows the applied
  /// query again, even when neither the tab nor the query changed (the same
  /// number, asked from another account's page), and what was typed in it
  /// and not sent is dropped.
  int _arrivals = 0;

  /// The list reads itself on arriving — unless « Voir ces comptes » brings
  /// the admin here: pressed where no list was open, it asked the store the
  /// search before this screen existed, and a second read would send the
  /// number twice. Asked of the store's own word, not of « is it loading »:
  /// the answer may be in before this frame.
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final p = context.read<AdminUsersProvider>();
      if (!p.arrivesSearched) p.load();
    });
  }

  /// The list is in front: on arriving, and each time what stood over it
  /// goes. From an erase, whose client has no row left to hold the focus, the
  /// focus goes to « Rafraîchir ». From « Voir ces comptes » of a client's
  /// page, whose search took every row away, it goes to the search field,
  /// which is put back to the applied query ([_arrivals]): it holds the
  /// number, which is what a screen reader then says.
  ///
  /// Not at the end of [_open]: a page taken away by `go`, not by a pop,
  /// never completes the push that opened it.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!(ModalRoute.isCurrentOf(context) ?? true)) return;
    // The frame after: a page that goes gives the focus back to the row that
    // opened it first.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final p = context.read<AdminUsersProvider>();
      // Both are taken: one left for later would move the focus on a visit
      // that has nothing to do with it.
      final erased = p.takeForgotten();
      final searched = p.takeArrivedSearched();
      if (searched) {
        // The field goes back to the applied query: what was typed and not
        // sent is dropped, and with it the sentence of a refused address.
        setState(() {
          _addressRefused = false;
          _arrivals++;
        });
        _searchFocus.requestFocus();
      } else if (erased) {
        _refreshFocus.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    _searchFocus.dispose();
    _refreshFocus.dispose();
    _lookupButton.dispose();
    for (final node in _rowFocus.values) {
      node.dispose();
    }
    super.dispose();
  }

  FocusNode _focusOf(ClientId id) =>
      _rowFocus[id] ??= FocusNode(debugLabel: 'client');

  /// Enter in the search field, and the field's clear button (which submits
  /// `''`). An address is refused by the store and the list is left as it is;
  /// the field keeps what was typed and the focus, which Enter takes out.
  void _search(String typed) {
    final applied = context.read<AdminUsersProvider>().search(typed);
    _setAddressRefused(!applied);
    if (!applied) _searchFocus.requestFocus();
  }

  /// Each edit: the sentence leaves with its cause, and never appears while
  /// typing.
  void _typed(String text) {
    if (!AdminUsersProvider.holdsAddress(text)) _setAddressRefused(false);
  }

  void _setAddressRefused(bool refused) {
    if (_addressRefused != refused) setState(() => _addressRefused = refused);
  }

  void _clearSearchFromEmptyState() {
    _setAddressRefused(false);
    context.read<AdminUsersProvider>().search('');
    _searchFocus.requestFocus();
  }

  /// Another tab puts the applied query back in the field: what was typed and
  /// not sent is dropped, and what was said about it with it.
  void _selectTab(int index) {
    final p = context.read<AdminUsersProvider>();
    final tab = AdminUsersProvider.tabs[index];
    if (tab == p.tab) return;
    _setAddressRefused(false);
    p.setTab(tab);
  }

  /// « Rafraîchir ». Said only when the list WAS read again.
  Future<void> _refresh() async {
    final messenger = ScaffoldMessenger.of(context);
    final refreshed = await context.read<AdminUsersProvider>().refresh();
    if (!refreshed || !mounted) return;
    AppSnackBar.showOn(messenger, kListRefreshed, kind: SnackKind.success);
  }

  /// « Réessayer »: its button leaves as the read starts, so the focus goes
  /// to « Rafraîchir », which does the same read and stays. Above rows it is
  /// that button's own read, its bar included; with no row, or while
  /// « Rafraîchir » still waits for an older read, a plain load.
  void _retry() {
    final p = context.read<AdminUsersProvider>();
    _refreshFocus.requestFocus();
    if (p.refreshError != null && !p.isRefreshing) {
      _refresh();
    } else {
      p.load();
    }
  }

  /// A client's page, and on the way back a quiet re-read — not when the
  /// store holds no answer: it is loading already, or the session ended and
  /// emptied it.
  Future<void> _open(ClientId id) async {
    await context.push('/admin/users/${Uri.encodeComponent(id)}');
    if (!mounted) return;
    final p = context.read<AdminUsersProvider>();
    if (p.hasAnswer) unawaited(p.load());
  }

  /// A row pressed. It takes the focus first — a press of the mouse gives it
  /// none — so that « Retour » finds it there.
  void _openRow(ClientId id) {
    _focusOf(id).requestFocus();
    unawaited(_open(id));
  }

  /// « Trouver par e-mail ». Once closed, the focus goes back to the button,
  /// asked before the next frame: when a client was opened its page is pushed
  /// in that frame, and the button has the focus again on the way back.
  Future<void> _findByEmail() async {
    await showClientLookupDialog(
      context,
      onOpenClient: _open,
      find: context.read<AdminUsersProvider>().findClient,
    );
    if (!mounted) return;
    for (final node in _lookupButton.descendants) {
      if (node.canRequestFocus) return node.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.watch<AdminUsersProvider>();
    final searched = p.query.isNotEmpty;
    // One contact per row, measured and drawn from the same values.
    final contacts = [
      for (final c in p.items)
        AdminClientContact(c, phoneAlsoOn: p.phoneAlsoOn(c.id)),
    ];
    return AdminScaffold(
      title: 'Clients',
      actions: [
        AdminSearchField(
          hint: 'Nom ou téléphone…',
          semanticsLabel: 'Rechercher un client',
          value: p.query,
          resetKey: (p.tab, _arrivals),
          focusNode: _searchFocus,
          message: _addressRefused ? kSearchHoldsAddress : null,
          onChanged: _typed,
          onSubmitted: _search,
        ),
        const SizedBox(width: AppTheme.spacingS),
        DisabledKeepsFocus(
          child: IconButton(
            focusNode: _refreshFocus,
            tooltip: 'Rafraîchir',
            icon: const Icon(Icons.refresh, size: AppTheme.iconS),
            onPressed: p.isRefreshing ? null : _refresh,
          ),
        ),
      ],
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppTheme.spacingL),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // The whole width, so the free space goes between the two.
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppTheme.spacingM,
                runSpacing: AppTheme.spacingS,
                children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: AdminSegmentedControl(
                      labels: [
                        for (final tab in AdminUsersProvider.tabs)
                          _tabLabel(tab),
                      ],
                      selected: AdminUsersProvider.tabs.indexOf(p.tab),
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
              // Nothing asked yet is the loading shape too: a list nobody has
              // read is not an empty list (SYSTEM.md §12.1).
              isLoading: p.isLoading || !p.hasAnswer,
              error: p.error,
              // Said aloud as it appears: it can take the place of rows,
              // after « Rafraîchir » or on the way back from a page, where
              // an ordinary failure would have left them on screen.
              errorIsLive: p.error == ClientLabels.sharedPhoneOlderServer,
              refreshError: p.refreshError,
              onRetry: _retry,
              emptyIcon: searched ? Icons.search_off : Icons.people_outline,
              emptyTitle: searched
                  ? kNoResultTitle
                  : switch (p.tab) {
                      AdminUsersTab.all => ClientLabels.emptyAllTitle,
                      AdminUsersTab.active => ClientLabels.emptyActive,
                      AdminUsersTab.banned => ClientLabels.emptyBanned,
                      AdminUsersTab.sharedNumber =>
                        ClientLabels.emptySharedPhone,
                    },
              // A `switch` too: a tab added without its line does not
              // compile, where « the first tab, or nothing » would have
              // shown nothing.
              emptyDescription: searched
                  ? ClientLabels.emptySearch(p.query)
                  : switch (p.tab) {
                      AdminUsersTab.all => ClientLabels.emptyAllText,
                      AdminUsersTab.active || AdminUsersTab.banned => null,
                      AdminUsersTab.sharedNumber =>
                        ClientLabels.emptySharedPhoneText,
                    },
              emptyIsLive: searched,
              emptyActionText: searched ? kClearSearch : null,
              onEmptyAction: searched ? _clearSearchFromEmptyState : null,
              stackedLabel: _clientLabel,
              columns: _columns(p.items, contacts),
              rows: [
                for (final (i, c) in p.items.indexed) _row(c, contacts[i]),
              ],
            ),
            // From the first answer on, and while a page loads: unmounting it
            // takes the focus from the « Suivant » just pressed. Hidden only
            // where there is nothing to count and no page to leave.
            if (p.page > 1 || p.total > 0)
              DisabledKeepsFocus(
                child: AdminPager(
                  total: p.total,
                  one: 'client',
                  other: 'clients',
                  page: p.page,
                  hasPrev: p.hasPrev && !p.isLoading,
                  hasNext: p.hasNext && !p.isLoading,
                  onPrev: () => context.read<AdminUsersProvider>().prevPage(),
                  onNext: () => context.read<AdminUsersProvider>().nextPage(),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// A tab's label. Exhaustive: the labels are built from the tabs, so the
  /// two lists cannot differ in length or in order.
  static String _tabLabel(AdminUsersTab tab) => switch (tab) {
    AdminUsersTab.all => ClientLabels.tabAll,
    AdminUsersTab.active => ClientLabels.tabActive,
    AdminUsersTab.banned => ClientLabels.tabBanned,
    AdminUsersTab.sharedNumber => ClientLabels.tabSharedPhone,
  };

  static const _clientLabel = 'Client';
  static const _contactLabel = 'E-mail et téléphone';
  static const _signedUpLabel = 'Inscrit le';

  /// What a status pill takes around its label ([StatusChip]'s padding).
  static const double _pillPadding = 2 * AppTheme.spacingSM;

  /// The columns, and every string each draws on this page with what its
  /// controls and padding take: the table stays a table only while all hold.
  static List<AdminStackedColumn> _columns(
    List<AdminClient> clients,
    List<AdminClientContact> contacts,
  ) => [
    AdminStackedColumn(
      _clientLabel,
      flex: 3,
      texts: [
        for (final c in clients)
          AdminCellText.words(ClientLabels.nameOr(c.name), _nameStyle(c)),
      ],
    ),
    AdminStackedColumn(
      _contactLabel,
      flex: 4,
      texts: [for (final contact in contacts) ...contact.cellTexts],
    ),
    AdminStackedColumn(
      _signedUpLabel,
      flex: 2,
      texts: [
        for (final c in clients)
          AdminCellText.oneLine(_signedUp(c), AdminOwnerContact.phoneStyle),
      ],
    ),
    AdminStackedColumn(
      'Statut',
      flex: 2,
      fixedWidth: _pillPadding,
      texts: [
        for (final c in clients)
          AdminCellText.words(
            StatusLabels.ofRaw(c.status) ?? '—',
            AppTextStyles.bodySmall,
          ),
      ],
    ),
  ];

  /// One client, in both of the table's shapes. The row is named by one
  /// sentence ([ClientLabels.rowSentence]), so what it draws of it is not read
  /// again; the contact is a node of its own.
  AdminStackedRow _row(AdminClient c, AdminClientContact contact) {
    Widget unread(Widget child) => ExcludeSemantics(child: child);
    final name = Text(ClientLabels.nameOr(c.name), style: _nameStyle(c));
    final status = StatusChip.forStatus(c.status);
    return AdminStackedRow(
      onTap: () => _openRow(c.id),
      semanticsLabel: ClientLabels.rowSentence(c),
      focusNode: _focusOf(c.id),
      key: ValueKey(c.id),
      cells: [
        unread(name),
        contact,
        unread(Text(_signedUp(c), style: AdminOwnerContact.phoneStyle)),
        unread(Align(alignment: Alignment.centerLeft, child: status)),
      ],
      block: [
        unread(
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppTheme.spacingS,
            runSpacing: AppTheme.spacingXS,
            children: [name, status],
          ),
        ),
        AdminStackedFact.below(
          label: _contactLabel,
          excludeLabelSemantics: true,
          child: contact,
        ),
        unread(AdminStackedFact(label: _signedUpLabel, value: _signedUp(c))),
      ],
    );
  }

  static TextStyle _nameStyle(AdminClient c) => (c.name?.trim() ?? '').isEmpty
      ? AdminOwnerContact.mutedStyle
      : AppTextStyles.bodyMedium;

  static String _signedUp(AdminClient c) => switch (c.createdAt) {
    final at? => ClientLabels.day(at),
    null => '—',
  };
}
