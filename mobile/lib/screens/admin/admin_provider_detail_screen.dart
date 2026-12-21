import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/salon_id.dart';
import '../../core/utils/text_fit.dart';
import '../../providers/admin/admin_disputes_provider.dart';
import '../../providers/admin/admin_provider_detail_provider.dart';
import '../../providers/admin/admin_providers_provider.dart';
import '../../widgets/common/app_async_view.dart';
import '../../widgets/common/app_button.dart';
import '../../widgets/common/app_skeleton.dart';
import '../../widgets/common/app_snack_bar.dart';
import 'widgets/admin_detail_widgets.dart';
import 'widgets/admin_owner_card.dart';
import 'widgets/admin_owner_contact.dart';
import 'widgets/admin_scaffold.dart';
import 'widgets/reason_dialog.dart';
import 'widgets/restore_outcome.dart';

/// Salon support view: profile + recent bookings + suspend/restore/feature.
/// Design: docs/design/admin-console-ui.md §3.
///
/// **Under the salon's card, « Propriétaire »** (B20.1 —
/// docs/design/admin-salons-list-owner.md §2.9): the owner's address and
/// phone, each with its copy button ([AdminOwnerCard]), read beside the
/// salon and never awaited by it. The cards and the bookings sit in two
/// columns, 2 : 3, while the left one holds the address at its seams, the
/// phones on one line and — after a failed owner read — « Réessayer » on
/// one line; else in one column.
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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => context.read<AdminProviderDetailProvider>().load(widget.id),
    );
  }

  Future<void> _suspend() async {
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
      () => context.read<AdminProviderDetailProvider>().suspend(
        widget.id,
        reason,
      ),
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
    showRestoreOutcome(
      messenger,
      ok: ok,
      outcome: p.lastRestore,
      error: p.actionError,
    );
    if (ok) unawaited(list.load());
  }

  Future<void> _feature(bool featured) => _run(
    () => context.read<AdminProviderDetailProvider>().feature(
      widget.id,
      featured,
    ),
    featured ? 'Mis en avant' : 'Retiré de la mise en avant',
  );

  /// Manual billing (T54): the salon paid via « Nous contacter » — record
  /// N months. Republishes a billing-unpublished salon server-side.
  Future<void> _markPaid() async {
    final months = await showDialog<int>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Paiement reçu — combien de mois ?'),
        children: [
          for (final m in const [1, 3, 6, 12])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, m),
              child: Text('$m mois'),
            ),
        ],
      ),
    );
    if (months == null || !mounted) return;
    await _run(
      () => context.read<AdminProviderDetailProvider>().markPaid(
        widget.id,
        months,
      ),
      'Paiement enregistré ($months mois)',
    );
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
      error: p.actionError ?? 'Échec',
    );
    if (ok) unawaited(context.read<AdminProvidersProvider>().load());
  }

  Future<void> _openDispute(String appointmentId) async {
    final reason = await showReasonDialog(
      context,
      title: 'Ouvrir un litige',
      confirmLabel: 'Ouvrir',
      hint: 'Motif du litige',
    );
    if (reason == null || !mounted) return;
    final disputes = context.read<AdminDisputesProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final ok = await disputes.open(appointmentId, reason);
    if (!mounted) return;
    AppSnackBar.outcomeOn(
      messenger,
      ok: ok,
      success: 'Litige ouvert',
      error: disputes.actionError ?? 'Échec',
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.watch<AdminProviderDetailProvider>();
    return AdminScaffold(title: 'Salon', showBack: true, child: _body(p));
  }

  Widget _body(
    AdminProviderDetailProvider p,
  ) => AppAsyncView<Map<String, dynamic>>(
    isLoading: p.isLoading,
    error: p.error,
    // Another salon's, on this screen's first frame (the provider outlives it).
    data: p.id == widget.id ? p.provider : null,
    isEmpty: (_) => false,
    loading: const SkeletonDetail(sections: 2),
    empty: const SizedBox.shrink(),
    onRetry: () => context.read<AdminProviderDetailProvider>().load(widget.id),
    builder: (context, s) => _detail(p, s),
  );

  /// The left column's share of the page, the bookings', and the gap
  /// between them.
  static const int _leftFlex = 2;
  static const int _rightFlex = 3;
  static const double _columnGap = AppTheme.spacingL;

  Widget _detail(AdminProviderDetailProvider p, Map<String, dynamic> s) {
    final profile = _profile(s);
    // Not drawn at all against a server without the route (§2.9).
    final owner = p.ownerRead == AdminOwnerRead.routeMissing
        ? null
        : AdminOwnerCard(
            read: p.ownerRead,
            owner: p.owner,
            onRetry: () =>
                context.read<AdminProviderDetailProvider>().retryOwner(),
          );
    final bookings = AdminBookingsCard(
      items: p.appointments,
      onOpenDispute: _openDispute,
    );
    return Column(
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
                    if (owner != null) ...[
                      const SizedBox(height: AppTheme.spacingM),
                      owner,
                    ],
                  ],
                );
                final left =
                    (box.maxWidth - _columnGap) *
                    _leftFlex /
                    (_leftFlex + _rightFlex);
                // Two columns while the left one holds the owner's address
                // at its seams, each phone on one line and « Réessayer » on
                // one line; else one column, the cards at full width (§2.9:
                // measured, never a constant).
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
        _actionBar(s, p.acting),
      ],
    );
  }

  /// Whether a left column [width] wide draws what may not break (§2.9
  /// « Narrow windows »; SYSTEM.md §13.3): the salon's own phone on one line
  /// in its card, and — once the owner is read — the owner's address at its
  /// seams and the owner's phone on one line, beside their copy buttons; or,
  /// when that read failed, the card's « Réessayer » on one line.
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
    if (p.ownerRead == AdminOwnerRead.failed &&
        !AdminOwnerCard.holdsRetry(context, fit, width)) {
      return false;
    }
    final owner = p.ownerRead == AdminOwnerRead.loaded ? p.owner : null;
    return AdminOwnerCard.holds(
      fit,
      width,
      email: owner?.email,
      phone: owner?.phone,
    );
  }

  /// The salon's own phone as stored; null when it has none.
  static String? _salonPhone(Map<String, dynamic> s) {
    final phone = '${s['phoneNumber'] ?? s['phone'] ?? ''}';
    return phone.trim().isEmpty ? null : phone;
  }

  Widget _profile(Map<String, dynamic> s) {
    final featured = s['featured'] == true;
    final rating = (s['rating'] as num?)?.toDouble();
    final phone = _salonPhone(s);
    return AdminProfileCard(
      title: '${s['name'] ?? '—'}',
      status: '${s['status'] ?? 'active'}',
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

  Widget _actionBar(Map<String, dynamic> s, bool acting) {
    final featured = s['featured'] == true;
    final suspended = s['status'] == 'suspended';
    return AdminActionBar(
      children: [
        // Each button its own width, in a bar that wraps (`AdminActionBar`):
        // « Lever la suspension » outgrew the 160dp « Réactiver » had.
        AppButton(
          text: featured ? 'Retirer la mise en avant' : 'Mettre en avant',
          type: AppButtonType.secondary,
          isFullWidth: false,
          onPressed: acting ? null : () => _feature(!featured),
        ),
        AppButton(
          text: suspended ? 'Lever la suspension' : 'Suspendre',
          type: suspended ? AppButtonType.primary : AppButtonType.secondary,
          isFullWidth: false,
          isLoading: acting,
          onPressed: acting ? null : (suspended ? _restore : _suspend),
        ),
        AppButton(
          text: 'Marquer payé',
          type: AppButtonType.secondary,
          isFullWidth: false,
          onPressed: acting ? null : _markPaid,
        ),
      ],
    );
  }
}
