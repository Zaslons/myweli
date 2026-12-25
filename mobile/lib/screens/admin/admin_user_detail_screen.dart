import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/router/admin_router.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/client_labels.dart';
import '../../core/utils/salon_id.dart';
import '../../core/utils/text_fit.dart';
import '../../models/admin_client.dart';
import '../../providers/admin/admin_client_outcome.dart';
import '../../providers/admin/admin_user_detail_provider.dart';
import '../../providers/admin/admin_users_provider.dart';
import '../../services/admin/admin_service.dart';
import '../../widgets/common/app_async_view.dart';
import '../../widgets/common/app_button.dart';
import '../../widgets/common/app_skeleton.dart';
import '../../widgets/common/app_snack_bar.dart';
import '../../widgets/common/empty_state.dart';
import '../../widgets/common/inline_feedback.dart';
import 'widgets/account_erase_dialog.dart';
import 'widgets/admin_bookings_card.dart';
import 'widgets/admin_client_card.dart';
import 'widgets/admin_detail_widgets.dart';
import 'widgets/admin_read_card.dart';
import 'widgets/admin_scaffold.dart';
import 'widgets/client_erase.dart';
import 'widgets/client_status_dialog.dart';
import 'widgets/dispute_dialog.dart';

/// A client's page (docs/design/admin-clients-page-erase.md §2.4–§2.6,
/// §2.10): the account and its ban, the open disputes, the bookings, and
/// « Effacer le compte », « Bannir » or « Réactiver ». Under the client's
/// number, the other accounts that carry it, and the way to them
/// (docs/design/phone-number-one-account.md §3.4).
///
/// The cards and the bookings sit in two columns, 2 : 3, while each holds
/// what may not break ([_AdminUserDetailScreenState._columnsHold]); else in
/// one, the cards first.
///
/// **One store serves every client's page**, and pages stack: this one draws
/// the store's client only when it is its own, its skeleton otherwise, and
/// reads its client again each time a page it opened is left.
class AdminUserDetailScreen extends StatefulWidget {
  const AdminUserDetailScreen({super.key, required this.id});

  final ClientId id;

  @override
  State<AdminUserDetailScreen> createState() => _AdminUserDetailScreenState();
}

class _AdminUserDetailScreenState extends State<AdminUserDetailScreen> {
  /// Each column is one element in both layouts: going from two columns to
  /// one MOVES it, and the focus inside it stays.
  final _cardsKey = GlobalKey(debugLabel: 'cartes du client');
  final _bookingsKey = GlobalKey<AdminBookingsCardState>(
    debugLabel: 'rendez-vous du client',
  );

  /// Around everything under the title. It holds the focus while the page
  /// « Réessayer » asked for is read, and while a page left for another
  /// client's is drawn again; never a Tab stop.
  final _bodyFocus = FocusNode(debugLabel: 'client', skipTraversal: true);

  /// The client's card: where the focus goes when the control that held it
  /// leaves the page. Never a Tab stop.
  final _cardFocus = FocusNode(
    debugLabel: 'carte du client',
    skipTraversal: true,
  );
  final _clientsFocus = FocusNode(debugLabel: 'Voir les clients');

  final _eraseFocus = FocusNode(debugLabel: 'Effacer le compte');

  /// The account was erased from here, and the console is on its way to the
  /// list: nothing is said of the client meanwhile.
  bool _leaving = false;

  /// « Voir ces comptes » was pressed and the list was asked its search: the
  /// console is on its way there. Until the next frame, when this page has
  /// left, a second press is not a second search. Not for longer: this state
  /// is kept from one client's page to another's.
  bool _goingToAccounts = false;

  /// « Bannir » or « Réactiver »: one button, whose words follow the status.
  final _moveFocus = FocusNode(debugLabel: 'Bannir ou réactiver');

  /// « Voir le litige » of each open dispute, by its id.
  final _disputeFocus = <String, FocusNode>{};

  FocusNode _disputeFocusOf(String id) =>
      _disputeFocus[id] ??= FocusNode(debugLabel: 'Voir le litige');

  @override
  void initState() {
    super.initState();
    _loadAfterFrame();
  }

  /// An address that goes from one client's page to another's keeps this
  /// state.
  @override
  void didUpdateWidget(covariant AdminUserDetailScreen old) {
    super.didUpdateWidget(old);
    if (old.id != widget.id) _loadAfterFrame();
  }

  @override
  void dispose() {
    _bodyFocus.dispose();
    _cardFocus.dispose();
    _clientsFocus.dispose();
    _eraseFocus.dispose();
    _moveFocus.dispose();
    for (final node in _disputeFocus.values) {
      node.dispose();
    }
    super.dispose();
  }

  void _loadAfterFrame() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) context.read<AdminUserDetailProvider>().load(widget.id);
  });

  /// « Réessayer » in place of the page. Its button leaves as the read
  /// starts: the focus waits on the body, then goes to the first control the
  /// answer draws, unless the admin moved it meanwhile.
  Future<void> _retry() async {
    _bodyFocus.requestFocus();
    final store = context.read<AdminUserDetailProvider>();
    await store.load(widget.id);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_bodyFocus.hasPrimaryFocus) return;
      if (store.id == widget.id && store.detail != null) {
        // The page: what Tab reaches first from its first card.
        _cardFocus.nextFocus();
      } else {
        _focusState();
      }
    });
  }

  /// A state in place of the page: its one button.
  void _focusState() =>
      _bodyFocus.traversalDescendants.firstOrNull?.requestFocus();

  /// « Réessayer » above a page that stayed: the line leaves as the read
  /// starts, and the focus goes to the client's card.
  void _retryOverPage() {
    _cardFocus.requestFocus();
    unawaited(_readAgain());
  }

  /// Reads this page's client again, whichever one the store holds by now.
  /// When a control that had the focus leaves with the answer, the focus goes
  /// on: [held]'s to the client's card, and any to « Voir les clients » when
  /// the client is gone.
  ///
  /// With another client in the store the page is drawn again from nothing,
  /// and every control with it. The focus waits on the body, then goes where
  /// [back] sends it, to the client's card when it finds nothing, unless the
  /// admin moved it meanwhile.
  Future<void> _readAgain({FocusNode? held, bool Function()? back}) async {
    final store = context.read<AdminUserDetailProvider>();
    final emptied = store.id != widget.id;
    if (emptied) _bodyFocus.requestFocus();
    await store.load(widget.id);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !isPageInFront(context) || store.id != widget.id) return;
      if (store.errorCode == 'not_found') {
        _clientsFocus.requestFocus();
      } else if (emptied) {
        if (!_bodyFocus.hasPrimaryFocus) return;
        if (store.detail == null) return _focusState();
        if (!(back?.call() ?? false)) _cardFocus.requestFocus();
      } else if (held != null && held.parent == null) {
        _cardFocus.requestFocus();
      }
    });
  }

  /// A salon's page over this one, or back to it; the same for a dispute's.
  /// Once it is left, what was done there is read: a dispute resolved, a
  /// salon suspended. [back] sends the focus to what opened it, when the way
  /// back went by another client's page; false when it is not there.
  Future<void> _openSalon(SalonId id, {required bool Function() back}) async {
    final left = await openPageOrGoBack(
      context,
      '/admin/providers/${Uri.encodeComponent(id)}',
    );
    if (left && mounted) await _readAgain(back: back);
  }

  /// [held]: the control of this page that opened it, when it may be gone on
  /// the way back.
  Future<void> _openDisputePage(String id, {FocusNode? held}) async {
    final left = await openPageOrGoBack(
      context,
      '/admin/disputes/${Uri.encodeComponent(id)}',
    );
    if (left && mounted) await _readAgain(held: held);
  }

  /// « Voir le litige » of the open disputes' card: its line leaves once the
  /// dispute is resolved. A booking's pill stays, and keeps the focus.
  Future<void> _seeDispute(String id) =>
      _openDisputePage(id, held: _disputeFocus[id]);

  bool _backToErase() {
    if (!_eraseFocus.canRequestFocus) return false;
    _eraseFocus.requestFocus();
    return true;
  }

  /// « Voir les clients »: back to the list when it is right underneath.
  void _openClients() {
    if (!goBackToPage(context, '/admin/users')) context.go('/admin/users');
  }

  /// « Voir ces comptes »: the Clients list, « Tous », searched on [number],
  /// which is the search an admin would type. Back to the list when it is
  /// right underneath; else the list takes the place of the pages open.
  ///
  /// The number goes to the list's store, never into this console's own
  /// address. Nothing moves when the page is not in front (another page is
  /// over it, or it is leaving), nor when the store refuses the search.
  ///
  /// One press, one search: after `go` the page is still in front until the
  /// router has rebuilt, and a second press in that time would send the
  /// number again.
  void _seePhoneAccounts(String number) {
    if (_goingToAccounts || !isPageInFront(context)) return;
    if (!context.read<AdminUsersProvider>().searchAllClients(number)) return;
    _goingToAccounts = true;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _goingToAccounts = false,
    );
    if (!goBackToPage(context, '/admin/users')) context.go('/admin/users');
  }

  Future<void> _openBan() => _move(ClientStatusMove.ban);

  Future<void> _openUnban() => _move(ClientStatusMove.unban);

  /// « Bannir » or « Réactiver »: the dialog sends it; the page says how it
  /// ended once the dialog has closed, and sends the focus on.
  Future<void> _move(ClientStatusMove move) async {
    final detail = context.read<AdminUserDetailProvider>().detail;
    if (detail == null) return;
    // Where « Annuler » brings the focus back: a mouse gives a button none.
    _moveFocus.requestFocus();
    final id = widget.id;
    final name = ClientLabels.nameOr(detail.client.name);
    // Taken before: an answer whose page was left is said wherever the admin
    // is, and by then the store may hold another client.
    final messenger = ScaffoldMessenger.of(context);
    final list = context.read<AdminUsersProvider>();
    void say(ClientStatusOutcome outcome, {required bool left}) {
      final bar = clientStatusBar(outcome, move: move, name: name, left: left);
      if (bar case (final message, final kind)) {
        AppSnackBar.showOn(messenger, message, kind: kind);
      }
      if (outcome.whenLeft == AdminActionResult.done) unawaited(list.load());
    }

    final outcome = await showClientStatusDialog(
      context,
      move: move,
      detail: detail,
      onLeft: (outcome) => say(outcome, left: true),
    );
    if (outcome == null) return;
    // Also left: another page is over this one, or this one shows another
    // client.
    final here = mounted && isPageInFront(context) && widget.id == id;
    say(outcome, left: !here);
    if (here) _focusAfterMove();
  }

  /// Once the dialog has closed: the button that undoes what was done, when it
  /// is enabled; the client's card, when it is not (the stores' review
  /// account, reactivated); « Voir les clients », when the client is gone.
  void _focusAfterMove() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final p = context.read<AdminUserDetailProvider>();
      if (p.id != widget.id) return;
      final client = p.detail?.client;
      if (client == null) return _clientsFocus.requestFocus();
      (_canMove(p, client) ? _moveFocus : _cardFocus).requestFocus();
    });
  }

  /// « Effacer le compte »: the dialog sends it. Once the account is gone the
  /// console goes to the list, which says so.
  Future<void> _openErase() async {
    final store = context.read<AdminUserDetailProvider>();
    final opened = store.detail;
    if (opened == null) return;
    // Where « Annuler » brings the focus back, and « Retour » from a page
    // opened by a link of the dialog.
    _eraseFocus.requestFocus();
    final id = widget.id;
    // Taken before, as for [_move].
    final messenger = ScaffoldMessenger.of(context);
    final list = context.read<AdminUsersProvider>();
    bool shown() => mounted && widget.id == id && store.id == id;
    // The page's own by now: it is read again after no answer.
    AdminClient client() =>
        (shown() ? store.detail : null)?.client ?? opened.client;
    void say(ClientEraseOutcome outcome, {required bool left}) {
      if (outcome.whenLeft == AdminActionResult.done) {
        list.forget(id, arriving: !left);
      }
      if (clientEraseBar(outcome, left: left) case (
        final message,
        final kind,
      )) {
        AppSnackBar.showOn(messenger, message, kind: kind);
      }
    }

    final outcome = await showAccountEraseDialog(
      context,
      words: clientEraseWords(opened.client),
      reasons: kClientEraseReasons,
      casePrefix: kClientCasePrefix,
      expectedEmail: () => client().email ?? '',
      isShown: shown,
      checking: store,
      isChecking: () => shown() && store.checking,
      call:
          ({
            required confirmEmail,
            required reasonCode,
            caseRef,
            required password,
            required isHere,
          }) => store.erase(
            id,
            confirmEmail: confirmEmail,
            reason: EraseReason.values.firstWhere((r) => r.code == reasonCode),
            caseRef: caseRef,
            password: password,
            isHere: isHere,
          ),
      blocks: (_, blocked, leave) => ClientEraseBlocked(
        outcome: blocked,
        banned: client().isBanned,
        onOpenSalon: (salon) =>
            leave(() => _openSalon(salon, back: _backToErase)),
        onSeeDispute: (dispute) => leave(() => _openDisputePage(dispute)),
      ),
      onLeft: (outcome) => say(outcome, left: true),
    );
    if (outcome == null) return;
    final here = mounted && isPageInFront(context) && widget.id == id;
    say(outcome, left: !here);
    if (here && outcome.whenLeft == AdminActionResult.done) {
      _leaveErased(list);
    }
  }

  /// To the list, which reads itself again: a list right underneath does it on
  /// the way back. One further down, that `go` returns to, is asked to.
  void _leaveErased(AdminUsersProvider list) {
    setState(() => _leaving = true);
    if (goBackToPage(context, '/admin/users')) return;
    context.go('/admin/users');
    if (list.hasAnswer) unawaited(list.load());
  }

  Future<void> _openDispute(AdminBooking booking) {
    final id = widget.id;
    final store = context.read<AdminUserDetailProvider>();
    return openBookingDispute(
      context,
      booking: booking,
      when: ClientLabels.bookingWhen(booking.at, tz: _timezone(booking)),
      who: _who(booking).text,
      card: _bookingsKey,
      isShown: () => mounted && widget.id == id && store.id == id,
      look: (isHere) => store.lookForDispute(booking.id, isHere: isHere),
      readAgain: _readAgain,
      onSee: _openDisputePage,
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.watch<AdminUserDetailProvider>();
    return AdminScaffold(title: 'Client', showBack: true, child: _body(p));
  }

  Widget _body(AdminUserDetailProvider p) {
    if (_leaving) return const SkeletonDetail(sections: 2);
    // The provider outlives the screen, and another client's page may have
    // been read over this one: that client's data, loading and failure are
    // not this one's.
    final mine = p.id == widget.id;
    final detail = mine ? p.detail : null;
    final gone =
        mine && detail == null && !p.isLoading && p.errorCode == 'not_found';
    return Focus(
      focusNode: _bodyFocus,
      includeSemantics: false,
      // « Réessayer » cannot succeed for a client that is gone: the way out is
      // the list.
      child: gone
          ? EmptyState(
              icon: Icons.search_off,
              title: ClientLabels.goneTitle,
              description: ClientLabels.goneText,
              actionText: ClientLabels.goneAction,
              actionFocusNode: _clientsFocus,
              onAction: _openClients,
            )
          : AppAsyncView<AdminClientDetail>(
              isLoading: mine && p.isLoading,
              error: mine ? p.error : null,
              data: detail,
              isEmpty: (_) => false,
              loading: const SkeletonDetail(sections: 2),
              empty: const SizedBox.shrink(),
              onRetry: _retry,
              builder: (context, d) => _detail(p, d),
            ),
    );
  }

  /// The left column's share of the page, the bookings', and the gap
  /// between them.
  static const int _leftFlex = 2;
  static const int _rightFlex = 3;
  static const double _columnGap = AppTheme.spacingL;

  static String? _timezone(AdminBooking b) => b.salon?.timezone;

  Widget _detail(AdminUserDetailProvider p, AdminClientDetail d) {
    final bookings = AdminBookingsCard(
      key: _bookingsKey,
      bookings: d.bookings,
      who: _who,
      timezone: _timezone,
      about: ClientLabels.bookingsAbout,
      counts: d.bookings?.counts,
      onOpenDispute: _openDispute,
      onSeeDispute: _openDisputePage,
    );
    // One node for a screen reader, as it is one group for Tab: beside the
    // bookings, a dispute under the card would else be heard after them.
    final cards = FocusTraversalGroup(
      key: _cardsKey,
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Focus(
              focusNode: _cardFocus,
              // The card's own node in the tree a screen reader walks; what is
              // inside stays the nodes it is.
              child: Semantics(
                container: true,
                explicitChildNodes: true,
                child: AdminClientCard(
                  detail: d,
                  onSeePhoneAccounts: _seePhoneAccounts,
                ),
              ),
            ),
            if (d.openDisputes.isNotEmpty) ...[
              const SizedBox(height: AppTheme.spacingM),
              AdminOpenDisputesCard(
                disputes: d.openDisputes,
                onSee: _seeDispute,
                focusOf: _disputeFocusOf,
              ),
            ],
          ],
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Over what scrolls: a page read again on the way back may stand far
        // from its top.
        if (p.refreshError case final failure?)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppTheme.spacingL),
            child: InlineFeedback(
              '${ClientLabels.pageNotRefreshed} $failure',
              action: SnackAction(
                label: kReadCardRetry,
                onPressed: _retryOverPage,
              ),
            ),
          ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppTheme.spacingL),
            child: LayoutBuilder(
              builder: (context, box) {
                if (!_columnsHold(context, box.maxWidth - _columnGap, d)) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      cards,
                      const SizedBox(height: AppTheme.spacingL),
                      bookings,
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: _leftFlex, child: cards),
                    const SizedBox(width: _columnGap),
                    Expanded(flex: _rightFlex, child: bookings),
                  ],
                );
              },
            ),
          ),
        ),
        _actionBar(p, d.client),
      ],
    );
  }

  /// Whether two columns sharing [width] each draw whole what may not break
  /// (SYSTEM.md §13.3): on the left the address at its seams, the phone, a
  /// dispute's day with its hour; on the right a booking's, and its price.
  static bool _columnsHold(
    BuildContext context,
    double width,
    AdminClientDetail d,
  ) {
    final fit = TextFit.of(context);
    final left = width * _leftFlex / (_leftFlex + _rightFlex);
    return AdminClientCard.holds(context, fit, left, d) &&
        AdminOpenDisputesCard.holds(context, fit, left, d.openDisputes) &&
        AdminBookingsCard.holds(
          fit,
          width - left,
          bookings: d.bookings,
          timezone: _timezone,
        );
  }

  AdminBookingWho _who(AdminBooking b) => AdminBookingWho(
    adminBookingSalonName(b.salon),
    muted: b.salon == null,
    onOpen: switch (b.salon) {
      final salon? => () => _openSalon(
        salon.id,
        back: () => _bookingsKey.currentState?.focusWho(b.id) ?? false,
      ),
      null => null,
    },
  );

  /// Why « Effacer le compte » is disabled, in the line above the buttons; an
  /// action that is out says it with its loader. An erase is said once
  /// nothing stands over the page: its own dialog says how it goes.
  String? _eraseNote(EraseBlock? block) => switch (block) {
    EraseBlock.reviewAccount => AdminService.clientSentenceFor(
      'demo_account_locked',
    ),
    EraseBlock.olderServer => ClientLabels.eraseOlderServer,
    EraseBlock.noAddress => ClientLabels.eraseNoAddress,
    EraseBlock.erasing when ModalRoute.isCurrentOf(context) ?? true =>
      ClientLabels.eraseUnderway,
    _ => null,
  };

  /// The stores' account may be reactivated here, never banned.
  static bool _canMove(AdminUserDetailProvider p, AdminClient c) =>
      p.acting == null && (c.isBanned || !c.reviewAccount);

  /// « Effacer le compte » first and quiet, so that the button under the hand
  /// is the one that can be undone. While an action is out both are disabled,
  /// and the one pressed shows the loader.
  Widget _actionBar(AdminUserDetailProvider p, AdminClient c) {
    final acting = p.acting;
    final block = p.eraseBlock;
    final note = _eraseNote(block);
    final banned = c.isBanned;
    return AdminActionBar(
      note: note == null
          ? null
          : AdminBarNote(icon: Icons.info_outline, text: note),
      children: [
        AppButton(
          text: ClientLabels.erase,
          type: AppButtonType.text,
          isDestructive: true,
          isFullWidth: false,
          focusNode: _eraseFocus,
          isLoading: acting == AdminClientAction.erase,
          onPressed: block == null ? _openErase : null,
        ),
        AppButton(
          text: banned ? ClientLabels.unban : ClientLabels.ban,
          type: banned ? AppButtonType.primary : AppButtonType.secondary,
          isFullWidth: false,
          focusNode: _moveFocus,
          isLoading:
              acting == AdminClientAction.ban ||
              acting == AdminClientAction.unban,
          onPressed: _canMove(p, c) ? (banned ? _openUnban : _openBan) : null,
        ),
      ],
    );
  }
}
