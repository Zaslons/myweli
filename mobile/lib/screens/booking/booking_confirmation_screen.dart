import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/auth/open_sign_in.dart';
import '../../core/auth/reload_on_sign_in.dart';
import '../../core/constants/unnamed_salon.dart';
import '../../core/di/dependency_injection.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/text_styles.dart';
import '../../core/utils/booking_duration.dart';
import '../../core/utils/booking_error_cta.dart';
import '../../core/utils/deposit.dart';
import '../../core/utils/deposit_refusal.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/salon_id.dart';
import '../../core/utils/salon_time.dart';
import '../../models/appointment.dart';
import '../../models/provider.dart' as models;
import '../../providers/appointment_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/locality_provider.dart';
import '../../providers/messaging_provider.dart';
import '../../providers/provider_provider.dart';
import '../../widgets/booking/booking_phone_line.dart';
import '../../widgets/booking/deposit_payment_sheet.dart';
import '../../widgets/common/app_button.dart';
import '../../widgets/common/app_card.dart';
import '../../widgets/common/app_skeleton.dart';
import '../../widgets/common/app_snack_bar.dart';
import '../../widgets/common/app_text_field.dart';
import '../../widgets/common/label_value_row.dart';
import '../../widgets/common/legal_consent_text.dart';
import '../../widgets/common/salon_time_hint.dart';
import '../../widgets/common/salon_unavailable_view.dart';
import '../../widgets/common/screen_title.dart';
import '../../widgets/push/push_permission_sheet.dart';

/// Under the deposit's rows, before « Confirmer la réservation »
/// (docs/design/client-book-then-deposit.md §2, decision 416).
const kDepositComesAfter =
    'L’acompte se règle juste après, directement au salon.';

/// What « Mes rendez-vous » says of a booking made with its deposit still to
/// send: « Plus tard », or the deposit sheet closed.
const kBookedDepositOwed =
    'Réservation envoyée. Envoyez l’acompte depuis votre rendez-vous.';

class BookingConfirmationScreen extends StatefulWidget {
  final SalonId providerId;
  final List<String> serviceIds;
  final DateTime appointmentDateTime;
  final String? artistId;
  final String? lengthVariant;

  const BookingConfirmationScreen({
    super.key,
    required this.providerId,
    required this.serviceIds,
    required this.appointmentDateTime,
    this.artistId,
    this.lengthVariant,
  });

  @override
  State<BookingConfirmationScreen> createState() =>
      _BookingConfirmationScreenState();
}

class _BookingConfirmationScreenState extends State<BookingConfirmationScreen>
    with ReloadOnSignIn<BookingConfirmationScreen> {
  final _notesController = TextEditingController();
  bool _isLoading = false;

  /// « Confirmer » was pressed with no number on the account: the line above
  /// the notes is the form's error until there is one (decision 319).
  bool _numberMissing = false;
  final _phoneLine = GlobalKey();
  final _addNumber = FocusNode();

  /// Whose confirmation this is. The server can end a session under this page,
  /// and the sign-in opens over it (consumer-account-scope.md §12.3). Hers
  /// again, nothing changes: her note is there, and her booking may be out.
  /// Someone else's: the note was not theirs — it would have gone to the salon
  /// with THEIR booking — and neither is the wait.
  late int _hers;

  @override
  void reloadForSignIn() {
    final auth = context.read<AuthProvider>();
    if (!auth.someoneElseSince(_hers)) return;
    _hers = auth.person;
    _notesController.clear();
    setState(() {
      _isLoading = false;
      _numberMissing = false;
    });
  }

  @override
  void initState() {
    super.initState();
    _hers = context.read<AuthProvider>().person;
    // Frame 1 belongs to the loader, not the error state. Hoisted out of the
    // authenticated branch below: it must run before the first BUILD, and that
    // branch runs post-frame.
    context.read<ProviderProvider>().beginProviderLoad();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // The salon is public: it loads either way, which also ends the
      // loader started above — a guest who closes the sign-in must not leave
      // it running with no load behind it.
      final provider = Provider.of<ProviderProvider>(context, listen: false);
      unawaited(provider.loadProviderById(widget.providerId));
      unawaited(context.read<LocalityProvider>().ensureLoaded());

      // The hub signs in at « Confirmer » (consumer-signin-push.md §2.4), so
      // a guest reaches this screen only if something else brought them
      // here. Then the sign-in opens over it; « Fermer » closes both and
      // returns to the hub, whose choice is still there.
      if (!context.read<AuthProvider>().isAuthenticated) {
        final signedIn = await openSignIn(
          GoRouter.of(context),
          reason: SignInReason.booking,
        );
        if (!signedIn && mounted && context.canPop()) context.pop();
        return;
      }
      // The number this page shows back can have been changed on the website;
      // the sign-in above brought the server's own.
      await context.read<AuthProvider>().refreshUser();
    });
  }

  @override
  void dispose() {
    _notesController.dispose();
    _addNumber.dispose();
    super.dispose();
  }

  /// Best-effort WhatsApp/SMS confirmation (never blocks the booking UX).
  void _fireBookingConfirmation(double depositAmount) {
    final phone = context.read<AuthProvider>().user?.phoneNumber;
    if (phone == null || phone.isEmpty) return;
    final salon = context.read<ProviderProvider>().selectedProvider;
    unawaited(
      context.read<MessagingProvider>().sendBookingConfirmation(
        recipientPhone: phone,
        providerName: salonNameOr(salon?.name, kUnnamedSalonInSentence),
        dateTime: widget.appointmentDateTime,
        depositAmount: depositAmount,
        tz: salon?.timezone,
        currency: salon?.currency,
      ),
    );
  }

  /// After a successful booking, offer to enable push notifications: up to
  /// three offers, at least 7 days apart — « Plus tard » now means later
  /// (consumer-signin-push.md §2.10, decision 210). Over this page only, never
  /// over one she opened since. Best-effort.
  Future<void> _maybeAskPush() async {
    if (!(ModalRoute.isCurrentOf(context) ?? true)) return;
    await serviceLocator.pushRegistration.maybeOfferAfterBooking(
      () => showPushPermissionSheet(context),
    );
  }

  /// « Confirmer »: one booking, however it ends
  /// (docs/design/consumer-account-scope.md §12.4) — and, at a salon that asks
  /// for a deposit, the deposit AFTER it
  /// (docs/design/client-book-then-deposit.md, decision 416): the time is hers
  /// before any payment is offered.
  ///
  /// - **The button stays busy until the page goes**, not until the answer: a
  ///   second tap after it is a second booking, under a key of its own.
  /// - **What it came to is said to the person who asked, wherever she is** —
  ///   this page left, she would believe nothing was booked, and book again.
  ///   Not to the next person, who can be signed in on this very page (§12.3).
  Future<void> _handleConfirm(double depositAmount) async {
    final auth = context.read<AuthProvider>();
    final asked = auth.person;
    final messenger = ScaffoldMessenger.of(context);
    // No number, no booking: the salon could not reach her. « Modifier le
    // profil » can empty it, so an account can be here without one. The
    // website's form requires it too. A session that ended under this page is
    // not this: the server says so, with the way back in.
    if (auth.isAuthenticated && !_hasNumber(auth)) {
      // Added on the website since this page opened, it is on the account.
      setState(() => _isLoading = true);
      await auth.refreshUser();
      if (auth.someoneElseSince(asked)) return;
      if (mounted) setState(() => _isLoading = false);
      // Her session ended on that very read: it was said, with the way back in.
      if (!auth.isAuthenticated) return;
      // She left, or a notification opened over this page: her press ends here,
      // rather than book from somewhere else, and she is told.
      if (!mounted || !(ModalRoute.isCurrentOf(context) ?? true)) {
        AppSnackBar.showOn(
          messenger,
          'Votre réservation n’a pas été envoyée.',
          kind: SnackKind.error,
        );
        return;
      }
      if (!_hasNumber(auth)) return _askForNumber();
    }
    final notes = _notesController.text.isEmpty ? null : _notesController.text;
    final router = GoRouter.of(context);
    final appointments = context.read<AppointmentProvider>();
    // Read while the page is hers: the booking's answer does not carry the
    // salon's account for the deposit.
    final salon = context.read<ProviderProvider>().selectedProvider;

    setState(() => _isLoading = true);
    final booked = await appointments.bookAppointment(
      providerId: widget.providerId,
      serviceIds: widget.serviceIds,
      appointmentDateTime: widget.appointmentDateTime,
      artistId: widget.artistId,
      notes: notes,
      // What this page showed. The server sets its own, from the salon's
      // policy, and that one is read back below.
      depositAmount: depositAmount,
    );
    final made = booked != null;
    final deposit = booked?.depositAmount ?? 0;
    if (made && deposit <= 0 && mounted && !auth.someoneElseSince(asked)) {
      _fireBookingConfirmation(deposit);
    }

    // Not asked, or « Plus tard »: the deposit is owed.
    var proof = const DepositEnd.notSent();
    if (made && mounted) {
      // Her session may have ended meanwhile: the sign-in over this page is
      // not taken from under her.
      await SignInGate.whenClosed();
      if (deposit > 0) {
        proof = await _askForDeposit(booked, salon, auth, asked);
      }
      // After the deposit, never over it.
      if (mounted && !auth.someoneElseSince(asked)) await _maybeAskPush();
    }
    // Theirs by now: [reloadForSignIn] gave them the page as new.
    if (auth.someoneElseSince(asked)) return;
    if (mounted) {
      made && auth.isAuthenticated
          ? router.go('/bookings')
          : setState(() => _isLoading = false);
    }

    if (made) {
      // The server refused her capture for good and the sheet said why
      // (docs/design/deposit-proof-late-or-not-due.md §3.3): nothing more is
      // said. « Envoyez l’acompte depuis votre rendez-vous. » would be false,
      // and she has just read the reason.
      if (proof.saidWhy) return;
      // Refused for good after she had closed the sheet, her capture still
      // leaving: no sheet is left to say why, so this bar does.
      final refusal = proof.refusal;
      AppSnackBar.showOn(
        messenger,
        deposit <= 0
            ? 'Réservation envoyée · en attente de confirmation du salon'
            : proof.sent
            ? 'Acompte envoyé · en attente de confirmation du salon'
            // « Plus tard », the sheet closed, or never opened (she is
            // elsewhere by now): the booking is made, the deposit is owed.
            : refusal ?? kBookedDepositOwed,
        kind: refusal != null ? SnackKind.error : SnackKind.success,
      );
      return;
    }
    // §12: an error state without a way out is a crash with better manners.
    // For a salon that is not live, the way out is a DIFFERENT salon — and
    // only for those two codes: a taken slot is fixed by another time here,
    // so sending that client away would be wrong. `bookingErrorCta`'s null
    // arm is the same guard on web.
    final cta = bookingErrorCta(appointments.errorCode);
    AppSnackBar.showOn(
      messenger,
      appointments.error ?? 'Erreur lors de la réservation',
      kind: SnackKind.error,
      action: cta != null
          ? SnackAction(label: cta.label, onPressed: () => router.go(cta.href))
          // Her session ended meanwhile: this takes the place of the bar that
          // said so, and keeps its way back in.
          : auth.isAuthenticated || SignInGate.isOpen.value
          ? null
          : SnackAction(
              label: 'Se connecter',
              // Someone may be in by the time it is touched: this bar can
              // outlast her sign-in, and open another over her
              // (consumer-account-scope.md §13.1).
              onPressed: () {
                if (auth.isAuthenticated) return;
                openSignIn(router, reason: SignInReason.booking);
              },
              isOnlyRouteBack: false,
            ),
    );
  }

  /// The deposit, once the booking is made
  /// (docs/design/client-book-then-deposit.md §2): over this page only, and
  /// for the person who booked. Answers how it ended ([DepositEnd]): sent,
  /// still owed, or refused for good — said by the sheet, or still to say.
  ///
  /// Not asked — she is told to send it from her appointment — when the page
  /// is no longer hers, or no longer in front, or her session ended and she
  /// closed the sign-in: the booking stands either way. Nor when this page
  /// knows no account to pay to: the server refuses a deposit without one
  /// (`_validateDepositPolicy`), so the salon began asking for it after this
  /// page loaded, and her appointment has the account this page does not.
  Future<DepositEnd> _askForDeposit(
    Appointment booked,
    models.Provider? salon,
    AuthProvider auth,
    int asked,
  ) async {
    const owed = DepositEnd.notSent();
    if (!mounted || auth.someoneElseSince(asked) || !auth.isAuthenticated) {
      return owed;
    }
    if (!(ModalRoute.isCurrentOf(context) ?? true)) return owed;
    final number =
        booked.depositMobileMoneyNumber ?? salon?.depositMobileMoneyNumber;
    if (number == null || number.trim().isEmpty) return owed;
    // A capture still leaving when she closes the sheet by hand is waited for
    // in there: the button stays busy, and she is told what it came to.
    return showDepositSheet(
      context,
      appointmentId: booked.id,
      // The server's own figures, on the booking it made.
      depositAmount: booked.depositAmount,
      balanceDue: booked.balanceDue,
      // « Wave · Salon »: a label, so the title form.
      providerName: salonNameOr(salon?.name, kUnnamedSalon),
      depositOperator:
          booked.depositMobileMoneyOperator ??
          salon?.depositMobileMoneyOperator,
      depositCountryCode: booked.providerCountryCode ?? salon?.countryCode,
      depositNumber: number,
      currency: booked.currency ?? salon?.currency,
      justBooked: true,
    );
  }

  bool _hasNumber(AuthProvider auth) =>
      (auth.user?.phoneNumber ?? '').isNotEmpty;

  /// The line above the notes is the form's error (SYSTEM.md §14 rule 5).
  void _askForNumber() {
    setState(() => _numberMissing = true);
    // At each press: at 200 % the line is above the fold, and a button that
    // only moved the first time would look dead the second.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final line = _phoneLine.currentContext;
      if (line == null) return;
      _addNumber.requestFocus();
      unawaited(Scrollable.ensureVisible(line));
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // Cards are `secondary` on `background` (SYSTEM §3.1): the step that
      // lifts them, now they have no shadow (B9.8 F2).
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const ScreenTitle('Confirmer')),
      body: Consumer<ProviderProvider>(
        builder: (context, provider, _) {
          final p = provider.selectedProvider;
          if (p == null && provider.isLoading) {
            return const SkeletonDetail(sections: 3);
          }
          if (p == null) {
            // **There was no error branch here at all.** `p == null` mapped
            // unconditionally to a spinner, so a failed load span forever — on
            // the screen immediately before payment, with `provider.error` and
            // `provider.errorCode` both populated and both ignored.
            return SalonUnavailableView(
              errorCode: provider.errorCode,
              message: provider.error,
              onRetry: () => provider.loadProviderById(widget.providerId),
            );
          }

          final selectedServices = p.services
              .where((s) => widget.serviceIds.contains(s.id))
              .toList();
          final total = selectedServices.fold(0.0, (sum, s) => sum + s.price);
          final hasRange = selectedServices.any((s) => s.priceMax != null);
          final depositAmount = computeDeposit(
            total: total,
            depositRequired: p.depositRequired,
            percentage: p.depositPercentage,
          );
          final balanceDue = total - depositAmount;

          return SingleChildScrollView(
            padding: const EdgeInsets.all(AppTheme.spacingM),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Summary Card
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Provider
                      Row(
                        children: [
                          const Icon(
                            Icons.store,
                            color: AppColors.textSecondary,
                          ),
                          const SizedBox(width: AppTheme.spacingS),
                          Expanded(
                            child: Text(
                              p.name,
                              style: AppTextStyles.titleMedium,
                            ),
                          ),
                        ],
                      ),
                      const Divider(height: 24),
                      // Services
                      ...selectedServices.map(
                        (service) => Padding(
                          padding: const EdgeInsets.only(
                            bottom: AppTheme.spacingS,
                          ),
                          // A12, found by the adversarial review after the
                          // money rows below had already become
                          // `LabelValueRow`s. **The static sweep could not
                          // have found this one** — it has a flexed child, so
                          // it is not the "Row with ≥2 unflexed Text" shape
                          // the census counted; it is the crush, and the spec
                          // says in writing that the crush is not statically
                          // decidable. What it needed was a gate on this
                          // screen, and A12 argued its way out of one.
                          //
                          // For a service with a `priceMax` the value is a
                          // RANGE — « À partir de 15 000 FCFA » — which is
                          // wide enough that `Expanded` hands the name 0dp
                          // and the price still runs over: **81px at 360×2×**,
                          // 66 at 375, 51 at 390, on the screen immediately
                          // before payment.
                          child: LabelValueRow(
                            label: service.name,
                            value: Formatters.formatPriceRange(
                              service.price,
                              service.priceMax,
                              currency: p.currency,
                            ),
                            labelStyle: AppTextStyles.bodyMedium,
                            valueStyle: AppTextStyles.bodyMedium.copyWith(
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                      ),
                      // Artist
                      if (widget.artistId != null) ...[
                        const Divider(height: 24),
                        Builder(
                          builder: (context) {
                            final artist = p.artists.firstWhere(
                              (a) => a.id == widget.artistId,
                              orElse: () => p.artists.first, // Fallback
                            );
                            return Row(
                              children: [
                                const Icon(
                                  Icons.person,
                                  size: AppTheme.iconXS,
                                  color: AppColors.textSecondary,
                                ),
                                const SizedBox(width: AppTheme.spacingS),
                                Expanded(
                                  child: Text(
                                    artist.name,
                                    style: AppTextStyles.bodyMedium,
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ],
                      const Divider(height: 24),
                      // Date & Time
                      Row(
                        children: [
                          const Icon(
                            Icons.calendar_today,
                            size: AppTheme.iconXS,
                            color: AppColors.textSecondary,
                          ),
                          const SizedBox(width: AppTheme.spacingS),
                          Text(
                            Formatters.formatDateShort(
                              toSalonTime(
                                widget.appointmentDateTime,
                                tz: p.timezone,
                              ),
                            ),
                            style: AppTextStyles.bodyMedium,
                          ),
                        ],
                      ),
                      const SizedBox(height: AppTheme.spacingS),
                      Row(
                        children: [
                          const Icon(
                            Icons.access_time,
                            size: AppTheme.iconXS,
                            color: AppColors.textSecondary,
                          ),
                          const SizedBox(width: AppTheme.spacingS),
                          Text(
                            Formatters.formatTime(
                              toSalonTime(
                                widget.appointmentDateTime,
                                tz: p.timezone,
                              ),
                            ),
                            style: AppTextStyles.bodyMedium,
                          ),
                        ],
                      ),
                      SalonTimeHint(
                        tz: p.timezone,
                        countryLabel: context
                            .watch<LocalityProvider>()
                            .countryName(p.countryCode),
                        padding: const EdgeInsets.only(top: AppTheme.spacingXS),
                      ),
                      if (widget.lengthVariant != null) ...[
                        const SizedBox(height: AppTheme.spacingS),
                        Row(
                          children: [
                            const Icon(
                              Icons.content_cut,
                              size: AppTheme.iconXS,
                              color: AppColors.textSecondary,
                            ),
                            const SizedBox(width: AppTheme.spacingS),
                            Text(
                              'Longueur : '
                              '${lengthVariantLabel(widget.lengthVariant!)}',
                              style: AppTextStyles.bodyMedium,
                            ),
                          ],
                        ),
                      ],
                      const Divider(height: 24),
                      // Price breakdown
                      LabelValueRow(
                        label: 'Total',
                        value: hasRange
                            ? 'À partir de ${Formatters.formatCurrency(total, currency: p.currency)}'
                            : Formatters.formatCurrency(
                                total,
                                currency: p.currency,
                              ),
                        labelStyle: AppTextStyles.bodyMedium.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                      if (depositAmount > 0) ...[
                        const SizedBox(height: AppTheme.spacingS),
                        LabelValueRow(
                          label:
                              'Acompte (${(p.depositPercentage * 100).round()}%)',
                          value: Formatters.formatCurrency(
                            depositAmount,
                            currency: p.currency,
                          ),
                          labelStyle: AppTextStyles.titleMedium,
                          valueStyle: AppTextStyles.titleLarge.copyWith(
                            color: AppColors.primary,
                          ),
                        ),
                        const SizedBox(height: AppTheme.spacingXS),
                        LabelValueRow(
                          label: 'Solde à régler au salon',
                          value: Formatters.formatCurrency(
                            balanceDue,
                            currency: p.currency,
                          ),
                          labelStyle: AppTextStyles.bodySmall.copyWith(
                            color: AppColors.textTertiary,
                          ),
                        ),
                        const SizedBox(height: AppTheme.spacingS),
                        // Before she confirms: nothing is paid on this page.
                        Text(
                          kDepositComesAfter,
                          style: AppTextStyles.bodySmall.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: AppTheme.spacingL),
                // The number the salon will see (decision 319). Signed out
                // there is none: the sign-in « Confirmer » asks for brings it.
                Consumer<AuthProvider>(
                  key: _phoneLine,
                  builder: (context, auth, _) => !auth.isAuthenticated
                      ? const SizedBox.shrink()
                      : Padding(
                          padding: const EdgeInsets.only(
                            bottom: AppTheme.spacingL,
                          ),
                          child: BookingPhoneLine(
                            phone: auth.user?.phoneNumber ?? '',
                            missing: _numberMissing,
                            askFocus: _addNumber,
                            onEdit: _isLoading
                                ? null
                                : () => context.push('/profile/edit'),
                          ),
                        ),
                ),
                // Notes
                AppTextField(
                  label: 'Notes (optionnel)',
                  hint: 'Ajoutez des instructions ou demandes spéciales',
                  controller: _notesController,
                  maxLines: 4,
                ),
                const SizedBox(height: AppTheme.spacingL),
                // One label, deposit or not (decision 416): it books. The
                // deposit is asked for once the time is hers.
                AppButton(
                  text: 'Confirmer la réservation',
                  onPressed: _isLoading
                      ? null
                      : () => _handleConfirm(depositAmount),
                  isLoading: _isLoading,
                ),
                const SizedBox(height: AppTheme.spacingM),
                const LegalConsentText(lead: 'En confirmant'),
              ],
            ),
          );
        },
      ),
    );
  }
}
