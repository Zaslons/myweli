import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/config/app_config.dart';
import '../../core/constants/failure_messages.dart';
import '../../core/constants/unnamed_salon.dart';
import '../../core/router/admin_router.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/client_labels.dart';
import '../../core/utils/external_link.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/offer_labels.dart';
import '../../core/utils/salon_id.dart';
import '../../core/utils/text_fit.dart';
import '../../models/admin_client.dart';
import '../../providers/admin/admin_auth_provider.dart';
import '../../providers/admin/admin_payment_outcome.dart';
import '../../providers/admin/admin_provider_detail_provider.dart';
import '../../providers/admin/admin_providers_provider.dart';
import '../../services/admin/admin_service.dart';
import '../../widgets/common/app_async_view.dart';
import '../../widgets/common/app_button.dart';
import '../../widgets/common/app_skeleton.dart';
import '../../widgets/common/app_snack_bar.dart';
import '../../widgets/common/empty_state.dart';
import 'widgets/admin_bookings_card.dart';
import 'widgets/admin_detail_widgets.dart';
import 'widgets/admin_offer_card.dart';
import 'widgets/admin_owner_card.dart';
import 'widgets/admin_owner_contact.dart';
import 'widgets/admin_read_card.dart';
import 'widgets/admin_request_card.dart';
import 'widgets/admin_scaffold.dart';
import 'widgets/dispute_dialog.dart';
import 'widgets/payment_dialog.dart';
import 'widgets/reason_dialog.dart';
import 'widgets/restore_outcome.dart';

/// A salon's page: its card with the public page's link, its owner, its offer,
/// its request to go live and its bookings, plus suspend / restore /
/// feature / « Marquer payé ». Design: docs/design/admin-console-ui.md §3,
/// docs/design/admin-salon-page-offer-payment.md §2.
///
/// The owner, the offer and the request are one read made beside the salon's
/// and never awaited by it: any of the three « Réessayer » starts it again.
/// The cards and the bookings sit in two columns, 2 : 3, while the left one
/// holds what may not break ([_AdminProviderDetailScreenState
/// ._leftColumnHolds]); else in one.
class AdminProviderDetailScreen extends StatefulWidget {
  const AdminProviderDetailScreen({super.key, required this.id});

  final SalonId id;

  @override
  State<AdminProviderDetailScreen> createState() =>
      _AdminProviderDetailScreenState();
}

class _AdminProviderDetailScreenState extends State<AdminProviderDetailScreen> {
  /// The cards' column is one element in both layouts: going from two
  /// columns to one MOVES it. Mounted again, the owner's card would lose its
  /// focus node — and the focus that waits there while « Réessayer » reads
  /// (an answer can stack the page, and so can the press itself).
  final _cardsKey = GlobalKey(debugLabel: 'cartes du salon');

  final _bookingsKey = GlobalKey<AdminBookingsCardState>(
    debugLabel: 'rendez-vous du salon',
  );

  /// Around everything under the title. It holds the focus while a page left
  /// for another salon's is drawn again; never a Tab stop.
  final _bodyFocus = FocusNode(debugLabel: 'salon', skipTraversal: true);

  /// Where the focus goes once the payment's dialog has closed.
  final _payFocus = FocusNode(debugLabel: 'Marquer payé');
  final _offerFocus = FocusNode(debugLabel: 'carte Offre');
  final _salonsFocus = FocusNode(debugLabel: 'Voir les salons');

  @override
  void dispose() {
    _bodyFocus.dispose();
    _payFocus.dispose();
    _offerFocus.dispose();
    _salonsFocus.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _loadAfterFrame();
  }

  /// An address that goes from one salon's page to another's keeps this
  /// state.
  @override
  void didUpdateWidget(covariant AdminProviderDetailScreen old) {
    super.didUpdateWidget(old);
    if (old.id != widget.id) _loadAfterFrame();
  }

  void _loadAfterFrame() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) {
      context.read<AdminProviderDetailProvider>().load(widget.id);
    }
  });

  Future<void> _suspend() async {
    // The salon the question is about, whatever the page shows by the answer.
    final id = widget.id;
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
      () => context.read<AdminProviderDetailProvider>().suspend(id, reason),
      'Salon suspendu',
    );
  }

  /// « Lever la suspension » (B0.18 §4.4): the snackbar says where the salon
  /// went — back online, or offline with the reason — from either server.
  Future<void> _restore() async {
    final p = context.read<AdminProviderDetailProvider>();
    final list = context.read<AdminProvidersProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final ok = await p.restore(widget.id);
    if (!mounted) return;
    if (ok) unawaited(list.load());
    // Lifted while another salon's page is over this one: the store holds
    // that salon, and no outcome to word.
    if (ok && p.lastRestore == null) return;
    showRestoreOutcome(
      messenger,
      ok: ok,
      outcome: p.lastRestore,
      error: p.actionError,
    );
  }

  Future<void> _feature(bool featured) => _run(
    () => context.read<AdminProviderDetailProvider>().feature(
      widget.id,
      featured,
    ),
    featured ? 'Mis en avant' : 'Retiré de la mise en avant',
  );

  /// « Marquer payé » (§2.7): the dialog records the payment; the page says
  /// how it ended once the dialog has closed, and sends the focus on.
  Future<void> _markPaid() async {
    final p = context.read<AdminProviderDetailProvider>();
    final list = context.read<AdminProvidersProvider>();
    final id = widget.id;
    // Taken before: a payment whose page was left is said wherever the admin
    // is, and by then the store may hold another salon.
    final messenger = ScaffoldMessenger.of(context);
    final salon = salonNameOr(p.provider?['name'] as String?, kUnnamedSalon);
    final timezone = p.timezone;
    void say(AdminPaymentOutcome outcome, {required bool left}) {
      if (_paymentBar(outcome, salon: salon, timezone: timezone, left: left)
          case (final message, final kind)) {
        AppSnackBar.showOn(messenger, message, kind: kind);
      }
      if (outcome is PaymentRecorded || outcome is PaymentFoundRecorded) {
        unawaited(list.load());
      }
    }

    final outcome = await showPaymentDialog(
      context,
      id: id,
      salonName: salon,
      onLeft: (outcome) => say(outcome, left: true),
    );
    // Also left: another page is over this one, or this one shows another
    // salon.
    final here = mounted && isPageInFront(context) && widget.id == id;
    if (outcome != null) say(outcome, left: !here);
    if (here) _focusAfterPayment();
  }

  /// The bar after a payment, or null when nothing is to be said here: the
  /// session ended, and [_sayLatePayment] will. [left]: the salon's page was
  /// left while the payment was out, so the bar names the salon.
  static (String, SnackKind)? _paymentBar(
    AdminPaymentOutcome outcome, {
    required String salon,
    required String? timezone,
    required bool left,
  }) {
    String until(DateTime d) =>
        'payé jusqu’au ${OfferLabels.date(d, tz: timezone)}.';
    final unanswered = (
      'Pas de réponse pour $salon : le paiement a peut-être été enregistré. '
          'Vérifiez la date sur sa fiche.',
      SnackKind.error,
    );
    if (outcome is PaymentSessionEnded) return null;
    if (left) {
      return switch (outcome.whenLeft) {
        AdminPaymentResult.unanswered => unanswered,
        AdminPaymentResult.recorded when outcome is PaymentRecorded => (
          'Paiement enregistré pour $salon : '
              '${until(outcome.offer.paidUntil!)}',
          SnackKind.success,
        ),
        _ => ('Paiement non enregistré pour $salon.', SnackKind.error),
      };
    }
    return switch (outcome) {
      PaymentRecorded(:final offer, salon: final stands) => (
        [
          'Paiement enregistré : ${until(offer.paidUntil!)}',
          ?switch (stands) {
            AdminPaidSalon.online => null,
            AdminPaidSalon.backOnline => 'Le salon est de nouveau en ligne.',
            AdminPaidSalon.offline =>
              'Le salon n’est pas en ligne : la carte « Offre » dit pourquoi.',
          },
        ].join(' '),
        stands == AdminPaidSalon.offline ? SnackKind.info : SnackKind.success,
      ),
      PaymentFoundRecorded(:final paidUntil) => (
        'Un paiement a été enregistré : ${until(paidUntil)}',
        SnackKind.info,
      ),
      PaymentNotPayable(inDoubt: true) => unanswered,
      PaymentNotPayable(:final block) => (
        OfferLabels.paymentBlocked(block) ?? kGenericErrorMessage,
        SnackKind.error,
      ),
      PaymentNoOffer() => (
        AdminService.sentenceFor('no_offer'),
        SnackKind.error,
      ),
      PaymentSalonGone() => ('Ce salon n’existe plus.', SnackKind.error),
      // The rest are said inside the dialog, which they leave open.
      _ => null,
    };
  }

  /// Once the dialog has closed: « Marquer payé », when it is enabled; the
  /// offer's card, when it is not; « Voir les salons », when the salon is
  /// gone.
  void _focusAfterPayment() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final p = context.read<AdminProviderDetailProvider>();
      if (p.id != widget.id) return;
      if (p.provider == null) return _salonsFocus.requestFocus();
      (p.paymentBlock == null ? _payFocus : _offerFocus).requestFocus();
    });
  }

  /// A payment sent just before the session ended, whose answer came after:
  /// said once, when its salon's page is in front of a signed-in admin.
  void _sayLatePayment(AdminProviderDetailProvider p) {
    if (p.latePayment?.id != widget.id) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !context.read<AdminAuthProvider>().isAuthenticated) {
        return;
      }
      final (message, kind) = switch (p.takeLatePayment(widget.id)) {
        AdminPaymentResult.recorded => (
          'Un paiement envoyé juste avant la fin de la session précédente a '
              'été enregistré.',
          SnackKind.info,
        ),
        AdminPaymentResult.refused => (
          'Un paiement envoyé juste avant la fin de la session précédente n’a '
              'pas été enregistré.',
          SnackKind.error,
        ),
        AdminPaymentResult.unanswered => (
          'Un paiement envoyé juste avant la fin de la session précédente est '
              'resté sans réponse : vérifiez la date dans la carte « Offre ».',
          SnackKind.error,
        ),
        null => (null, SnackKind.info),
      };
      if (message != null) AppSnackBar.show(context, message, kind: kind);
    });
  }

  /// « Ouvrir la demande »: the request's page over this one, whose salon may
  /// have moved when the admin comes back; or back to it, when this page was
  /// opened from it.
  Future<void> _openRequest() async {
    final left = await openPageOrGoBack(
      context,
      '/admin/salon-validations/${Uri.encodeComponent(widget.id)}',
    );
    if (!left || !mounted) return;
    await context.read<AdminProviderDetailProvider>().load(widget.id);
  }

  Future<void> _run(Future<bool> Function() action, String okMsg) async {
    final p = context.read<AdminProviderDetailProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final ok = await action();
    if (!mounted) return;
    AppSnackBar.outcomeOn(
      messenger,
      ok: ok,
      success: okMsg,
      error: p.actionError ?? kGenericErrorMessage,
    );
    if (ok) unawaited(context.read<AdminProvidersProvider>().load());
  }

  /// Who a booking is for: an account and its page, a person the salon wrote
  /// down itself, or an account since erased.
  AdminBookingWho _who(AdminBooking b) {
    final AdminBookingClient(:kind, :id, :name) =
        b.client ??
        const AdminBookingClient(kind: AdminBookingClientKind.unknown);
    return switch (kind) {
      AdminBookingClientKind.account => AdminBookingWho(
        ClientLabels.nameOr(name),
        muted: name == null,
        onOpen: id == null ? null : () => _openClient(id, b.id),
      ),
      AdminBookingClientKind.manual => AdminBookingWho(
        name ?? ClientLabels.walkIn,
        muted: name == null,
      ),
      AdminBookingClientKind.gone => const AdminBookingWho(
        ClientLabels.erased,
        muted: true,
      ),
      AdminBookingClientKind.unknown => AdminBookingWho(name),
    };
  }

  /// A client's page over this one, from the booking [appointmentId]. Once it
  /// is left, this salon is read again.
  ///
  /// The store may hold another salon by then: the page is drawn again from
  /// nothing, and every control with it. The focus waits on the body, then
  /// goes to that booking's client, or to the page's first control when it is
  /// not shown any more, unless the admin moved it meanwhile.
  Future<void> _openClient(ClientId id, String appointmentId) async {
    final left = await openPageOrGoBack(
      context,
      '/admin/users/${Uri.encodeComponent(id)}',
    );
    if (!left || !mounted) return;
    final store = context.read<AdminProviderDetailProvider>();
    final emptied = store.id != widget.id;
    if (emptied) _bodyFocus.requestFocus();
    await store.load(widget.id);
    if (!emptied) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !isPageInFront(context) || store.id != widget.id) return;
      if (!_bodyFocus.hasPrimaryFocus) return;
      if (_bookingsKey.currentState?.focusWho(appointmentId) ?? false) return;
      _bodyFocus.traversalDescendants.firstOrNull?.requestFocus();
    });
  }

  Future<void> _seeDispute(String id) async {
    final left = await openPageOrGoBack(
      context,
      '/admin/disputes/${Uri.encodeComponent(id)}',
    );
    if (!left || !mounted) return;
    await context.read<AdminProviderDetailProvider>().load(widget.id);
  }

  Future<void> _openDispute(AdminBooking booking) {
    final id = widget.id;
    final store = context.read<AdminProviderDetailProvider>();
    return openBookingDispute(
      context,
      booking: booking,
      when: ClientLabels.bookingWhen(booking.at, tz: store.timezone),
      who: _who(booking).text,
      card: _bookingsKey,
      isShown: () => mounted && widget.id == id && store.id == id,
      look: (isHere) => store.lookForDispute(booking.id, isHere: isHere),
      readAgain: store.refresh,
      onSee: _seeDispute,
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.watch<AdminProviderDetailProvider>();
    _sayLatePayment(p);
    return AdminScaffold(
      title: 'Salon',
      showBack: true,
      child: Focus(
        focusNode: _bodyFocus,
        includeSemantics: false,
        child: _body(p),
      ),
    );
  }

  Widget _body(AdminProviderDetailProvider p) {
    // The provider outlives the screen: on its first frame it may hold
    // another salon, whose data, loading and failure are not this one's.
    final mine = p.id == widget.id;
    final salon = mine ? p.provider : null;
    if (mine && salon == null && !p.isLoading && p.errorCode == 'not_found') {
      // « Réessayer » cannot succeed: the way out is the list.
      return EmptyState(
        icon: Icons.search_off,
        title: 'Salon introuvable',
        description: 'Aucun salon ne correspond à ce lien.',
        actionText: 'Voir les salons',
        actionFocusNode: _salonsFocus,
        onAction: () => context.go('/admin/providers'),
      );
    }
    return AppAsyncView<Map<String, dynamic>>(
      isLoading: mine && p.isLoading,
      error: mine ? p.error : null,
      data: salon,
      isEmpty: (_) => false,
      loading: const SkeletonDetail(sections: 2),
      empty: const SizedBox.shrink(),
      onRetry: () =>
          context.read<AdminProviderDetailProvider>().load(widget.id),
      builder: (context, s) => _detail(p, s),
    );
  }

  /// The left column's share of the page, the bookings', and the gap
  /// between them.
  static const int _leftFlex = 2;
  static const int _rightFlex = 3;
  static const double _columnGap = AppTheme.spacingL;

  Widget _detail(AdminProviderDetailProvider p, Map<String, dynamic> s) {
    final profile = _profile(s);
    void retry() => context.read<AdminProviderDetailProvider>().retryView();
    // Not drawn at all against a server without the route (§2.10).
    final fed = p.viewRead == AdminSalonViewRead.routeMissing
        ? const <Widget>[]
        : [
            AdminOwnerCard(read: p.viewRead, owner: p.owner, onRetry: retry),
            AdminOfferCard(
              read: p.viewRead,
              offer: p.offer,
              timezone: p.timezone,
              salonStatus: _status(s),
              statusOutdated: p.statusOutdated,
              validation: p.validation,
              owner: p.owner,
              doubt: p.offerInDoubt,
              busy: p.viewBusy,
              onRetry: retry,
              focusNode: _offerFocus,
            ),
            AdminRequestCard(
              read: p.viewRead,
              validation: p.validation,
              onOpen: _openRequest,
              onRetry: retry,
            ),
          ];
    final bookings = AdminBookingsCard(
      key: _bookingsKey,
      bookings: p.bookings,
      who: _who,
      timezone: (_) => p.timezone,
      onOpenDispute: _openDispute,
      onSeeDispute: _seeDispute,
    );
    return Column(
      // The bar as wide as the page: as wide as its buttons, it centred them,
      // and the reason above them pushed them to the end.
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppTheme.spacingL),
            child: LayoutBuilder(
              builder: (context, box) {
                final cards = Column(
                  key: _cardsKey,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    profile,
                    for (final card in fed) ...[
                      const SizedBox(height: AppTheme.spacingM),
                      card,
                    ],
                  ],
                );
                final left =
                    (box.maxWidth - _columnGap) *
                    _leftFlex /
                    (_leftFlex + _rightFlex);
                // Two columns while the left one holds what may not break;
                // else one column, the cards at full width (§2.2: measured,
                // never a constant).
                if (!_leftColumnHolds(context, left, p, s)) {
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
        _actionBar(p, s),
      ],
    );
  }

  /// Whether a left column [width] wide draws what may not break (§2.2;
  /// SYSTEM.md §13.3): in the salon's card, its phone on one line and « Voir
  /// la page publique »; in the cards the second read feeds, once it
  /// answered, the owner's address at its seams, the owner's phone, the
  /// request's pill and « Ouvrir la demande »; or, when it failed, their
  /// « Réessayer ». The doubt's « Réessayer » is not measured: « Ouvrir la
  /// demande », the same button with a longer label, is always beside it.
  static bool _leftColumnHolds(
    BuildContext context,
    double width,
    AdminProviderDetailProvider p,
    Map<String, dynamic> s,
  ) {
    final fit = TextFit.of(context);
    final salonPhone = _salonPhone(s);
    if (salonPhone != null &&
        fit.lineWidth(
                  adminPhoneShown(salonPhone),
                  AdminProfileCard.valueStyle,
                ) +
                TextFit.slack >
            width - AdminDetailCard.inset) {
      return false;
    }
    if (_publicUrl(s) != null &&
        !AdminReadCard.holdsButton(context, fit, width, _seePublicPage)) {
      return false;
    }
    return switch (p.viewRead) {
      AdminSalonViewRead.failed => AdminReadCard.holdsRetry(
        context,
        fit,
        width,
      ),
      AdminSalonViewRead.loaded =>
        AdminOwnerCard.holds(
              fit,
              width,
              email: p.owner?.email,
              phone: p.owner?.phone,
            ) &&
            AdminRequestCard.holds(context, fit, width, p.validation),
      _ => true,
    };
  }

  /// The salon's own phone as stored; null when it has none.
  static String? _salonPhone(Map<String, dynamic> s) {
    final phone = '${s['phoneNumber'] ?? s['phone'] ?? ''}';
    return phone.trim().isEmpty ? null : phone;
  }

  static String _status(Map<String, dynamic> s) => '${s['status'] ?? 'active'}';

  static const _seePublicPage = 'Voir la page publique';

  /// The slugs the website serves (web/middleware.ts).
  static final _slug = RegExp(r'^[a-z0-9-]+$');

  /// The salon's page on the website; null when it is not online, or has no
  /// slug the website serves.
  static String? _publicUrl(Map<String, dynamic> s) {
    final slug = s['slug'];
    return _status(s) == 'active' && slug is String && _slug.hasMatch(slug)
        ? '${AppConfig.siteBaseUrl}/$slug'
        : null;
  }

  Widget _publicPage(Map<String, dynamic> s) {
    final url = _publicUrl(s);
    return AdminCardRow(
      label: 'Page publique',
      child: url != null
          ? TextButton(
              onPressed: () => openExternalUrl(context, url),
              child: Text(
                _seePublicPage,
                // The words alone do not say whose page, nor that it leaves
                // this one behind.
                semanticsLabel:
                    '$_seePublicPage de '
                    '${salonNameOr(s['name'] as String?, kUnnamedSalon)}, '
                    'nouvel onglet',
              ),
            )
          : _status(s) == 'active'
          ? const Text('—', style: AdminProfileCard.valueStyle)
          : Text(
              'Aucune : le salon n’est pas en ligne.',
              style: AdminOwnerContact.mutedStyle,
            ),
    );
  }

  Widget _profile(Map<String, dynamic> s) {
    final featured = s['featured'] == true;
    final rating = (s['rating'] as num?)?.toDouble();
    final phone = _salonPhone(s);
    return AdminProfileCard(
      title: '${s['name'] ?? '—'}',
      status: _status(s),
      footer: _publicPage(s),
      rows: [
        ('Commune', '${s['commune'] ?? '—'}'),
        if ((s['address'] ?? '').toString().isNotEmpty)
          ('Adresse', '${s['address']}'),
        // Written as the owner's card under this one writes a number (§2.9).
        ('Téléphone', phone == null ? '—' : adminPhoneShown(phone)),
        (
          'Note',
          rating == null
              ? '—'
              : '${Formatters.formatRating(rating.toDouble())} / 5',
        ),
        ('En avant', featured ? 'Oui' : 'Non'),
      ],
    );
  }

  /// While an action is out the three buttons are disabled, and the one
  /// pressed shows the loader. When « Marquer payé » cannot apply, the line
  /// above says why (§2.8).
  Widget _actionBar(AdminProviderDetailProvider p, Map<String, dynamic> s) {
    final featured = s['featured'] == true;
    final suspended = _status(s) == 'suspended';
    final acting = p.acting;
    final block = p.paymentBlock;
    final why = block == null ? null : OfferLabels.paymentBlocked(block);
    VoidCallback? press(VoidCallback action) => acting == null ? action : null;
    return AdminActionBar(
      note: why == null
          ? null
          : AdminBarNote(icon: Icons.info_outline, text: why),
      children: [
        // Each button its own width, in a bar that wraps (`AdminActionBar`):
        // « Lever la suspension » outgrew the 160dp « Réactiver » had.
        AppButton(
          text: featured ? 'Retirer la mise en avant' : 'Mettre en avant',
          type: AppButtonType.secondary,
          isFullWidth: false,
          isLoading: acting == AdminSalonAction.feature,
          onPressed: press(() => _feature(!featured)),
        ),
        AppButton(
          text: suspended ? 'Lever la suspension' : 'Suspendre',
          type: suspended ? AppButtonType.primary : AppButtonType.secondary,
          isFullWidth: false,
          isLoading:
              acting == AdminSalonAction.suspend ||
              acting == AdminSalonAction.restore,
          onPressed: press(suspended ? _restore : _suspend),
        ),
        AppButton(
          text: 'Marquer payé',
          type: AppButtonType.secondary,
          isFullWidth: false,
          focusNode: _payFocus,
          isLoading: acting == AdminSalonAction.pay,
          onPressed: block == null ? press(_markPaid) : null,
        ),
      ],
    );
  }
}
