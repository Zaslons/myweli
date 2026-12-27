import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../core/access/pro_salon_scope.dart';
import '../../../core/constants/failure_messages.dart';
import '../../../core/di/dependency_injection.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/text_styles.dart';
import '../../../core/utils/app_clock.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/pop_own_route.dart';
import '../../../core/utils/salon_id.dart';
import '../../../core/utils/salon_time.dart';
import '../../../core/utils/status_colors.dart';
import '../../../core/utils/status_labels.dart';
import '../../../core/utils/team_error_messages.dart';
import '../../../models/api_response.dart';
import '../../../models/appointment.dart';
import '../../../providers/pro_appointment_provider.dart';
import '../../../providers/pro_auth_provider.dart';
import '../../../providers/pro_booking_provider.dart';
import '../../../providers/pro_journal_provider.dart';
import '../../../widgets/common/app_async_view.dart';
import '../../../widgets/common/app_button.dart';
import '../../../widgets/common/app_card.dart';
import '../../../widgets/common/app_chip.dart';
import '../../../widgets/common/app_skeleton.dart';
import '../../../widgets/common/app_snack_bar.dart';
import '../../../widgets/common/confirm_dialog.dart';
import '../../../widgets/common/empty_state.dart';
import '../../../widgets/common/screen_title.dart';
import '../../../widgets/common/timed_cached_image.dart';
import '../../../widgets/pro/booking_contact.dart';
import '../../../widgets/pro/booking_note.dart';
import '../../../widgets/pro/booking_services.dart';

class ProAppointmentDetailScreen extends StatefulWidget {
  final String appointmentId;

  /// The salon this booking belongs to (`?salon=` — a notification may point
  /// at another of the account's salons). Null → whatever is active.
  final SalonId? salonId;

  const ProAppointmentDetailScreen({
    super.key,
    required this.appointmentId,
    this.salonId,
  });

  @override
  State<ProAppointmentDetailScreen> createState() =>
      _ProAppointmentDetailScreenState();
}

class _ProAppointmentDetailScreenState
    extends State<ProAppointmentDetailScreen> {
  late ProBookingProvider _booking;

  @override
  void initState() {
    super.initState();
    _open();
  }

  /// The same route with another booking: go_router keys a page by its route
  /// pattern, so one opened by `go` or a deep link keeps this State.
  @override
  void didUpdateWidget(ProAppointmentDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.appointmentId == widget.appointmentId &&
        oldWidget.salonId == widget.salonId) {
      return;
    }
    _booking.dispose();
    _open();
  }

  @override
  void dispose() {
    _booking.dispose();
    super.dispose();
  }

  void _open() {
    _booking = ProSalonScope.track(
      ProBookingProvider(widget.appointmentId, known: _knownRow()),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  /// The row the list or « Ma journée » already holds: the booking shows at
  /// once, on any network. Never another salon's.
  Appointment? _knownRow() {
    final wanted = widget.salonId;
    final open = context.read<ProAuthProvider>().activeSalonId;
    if (wanted != null && wanted != open) return null;
    bool here(Appointment a) => a.id == widget.appointmentId;
    return context
            .read<ProAppointmentProvider>()
            .appointments
            .where(here)
            .firstOrNull ??
        context
            .read<ProJournalProvider>()
            .day
            ?.appointments
            .where(here)
            .firstOrNull;
  }

  /// Reads the booking — switching salon FIRST when the notification that
  /// brought us here belongs to another of the account's salons (R6;
  /// `switchSalon` answers immediately when it's already the active one and
  /// resets every salon-scoped provider otherwise).
  Future<void> _load() async {
    final auth = context.read<ProAuthProvider>();
    if (!auth.isAuthenticated || auth.provider == null) return;

    final booking = _booking;
    final wanted = widget.salonId;
    if (wanted != null && wanted != auth.activeSalonId) {
      booking.changingSalon();
      final outcome = await auth.switchSalonOutcome(wanted);
      if (!mounted || booking != _booking) return;
      if (outcome != SalonSwitchOutcome.switched) {
        // The picker's words: the booking is that salon's, so nothing is asked
        // of this one.
        booking.failedBefore(
          outcome == SalonSwitchOutcome.offline
              ? kNoConnectionMessage
              : salonSwitchRefusedMessage,
        );
        return;
      }
    }
    if (!await booking.load() || !mounted) return;
    // The list under this page learns what was read, or that nothing is there.
    final list = context.read<ProAppointmentProvider>();
    final read = booking.booking;
    if (booking.read == ProBookingRead.done && read != null) {
      list.bookingRead(read);
    } else if (booking.read == ProBookingRead.gone) {
      list.bookingGone(booking.appointmentId);
    }
  }

  /// The button whose save is out, by its words: it alone spins, and no other
  /// can be pressed meanwhile.
  String? _saving;

  /// One of the page's saves. Accepted, it says so, and closes the page when
  /// [closes]. Refused or unanswered, the page stays and says why — it used to
  /// say nothing, and the button looked broken — and the booking is read again
  /// behind the message, because the answer may be all that was lost
  /// (docs/design/network-time-limits.md §4.2).
  Future<void> _save(
    String button,
    Future<bool> Function() run, {
    required String done,
    required String? Function() error,
    bool closes = true,
  }) async {
    if (_saving != null) return;
    setState(() => _saving = button);
    final ok = await run();
    if (!mounted) return;
    setState(() => _saving = null);
    AppSnackBar.outcome(
      context,
      ok: ok,
      success: done,
      error: error() ?? kGenericErrorMessage,
    );
    if (!ok) {
      unawaited(_load());
    } else if (closes) {
      popOwnRoute(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const ScreenTitle('Détails')),
      body: ListenableBuilder(
        listenable: _booking,
        builder: (context, _) {
          // Not this salon's, or gone: a state of its own, never a retry.
          if (_booking.read == ProBookingRead.gone) {
            return const EmptyState(
              icon: Icons.event_busy_outlined,
              title: 'Rendez-vous introuvable',
            );
          }
          return AppAsyncView<Appointment>(
            isLoading: _booking.read == ProBookingRead.loading,
            error: _booking.error,
            data: _booking.booking,
            isEmpty: (_) => false,
            loading: const SkeletonDetail(
              sections: 2,
              padding: EdgeInsets.all(AppTheme.spacingL),
            ),
            empty: const SizedBox.shrink(),
            onRetry: _load,
            builder: _details,
          );
        },
      ),
    );
  }

  Future<bool> _confirmNoShow() => showConfirmDialog(
    context,
    title: 'Client absent ?',
    message:
        'Le client ne s’est pas présenté. '
        'L’acompte est conservé selon votre politique '
        'd’annulation.',
    confirmLabel: 'Marquer absent',
    // Not a deletion — a state change. §15: red is for destruction; spending
    // it here would dilute it.
    isDestructive: false,
  );

  /// A button of this page and its [_save]; [confirm] is asked first.
  Widget _button(
    String text,
    Future<bool> Function() run, {
    required String done,
    required String? Function() error,
    AppButtonType type = AppButtonType.primary,
    IconData? icon,
    Future<bool> Function()? confirm,
    bool closes = true,
  }) => AppButton(
    text: text,
    type: type,
    icon: icon,
    isLoading: _saving == text,
    onPressed: _saving != null
        ? null
        : () async {
            if (confirm != null && (!await confirm() || !mounted)) return;
            await _save(text, run, done: done, error: error, closes: closes);
          },
  );

  Widget _details(BuildContext context, Appointment appointment) {
    final authProvider = context.watch<ProAuthProvider>();
    final appointmentProvider = context.read<ProAppointmentProvider>();
    // Collaborateur (access R4b §5.3): own bookings only reach this screen (the
    // server own-filters); the allowed acts are Terminé / Absent — everything
    // else hides (and 403s server-side anyway).
    final ownMode = authProvider.isStaff;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppTheme.spacingL),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Module clients C1c: who's coming — with the no-show
                // badge at the accept moment (story #5) + card link.
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        appointment.clientDisplayName ??
                            appointment.clientName ??
                            'Client',
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.titleMedium.copyWith(
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                    if ((appointment.clientNoShowCount ?? 0) >= 1)
                      AppChip.status(
                        label: appointment.clientNoShowCount == 1
                            ? '1 absence'
                            : '${appointment.clientNoShowCount} absences',
                        tone: (appointment.clientNoShowCount ?? 0) >= 2
                            ? AppChipTone.error
                            : AppChipTone.neutral,
                      ),
                  ],
                ),
                if (appointment.salonClientId != null && !ownMode)
                  ConstrainedBox(
                    constraints: const BoxConstraints(
                      minHeight: 48,
                    ), // §13.2 touch target
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => context.push(
                        '/pro/clients/${appointment.salonClientId}',
                      ),
                      child: Container(
                        alignment: Alignment.centerLeft,
                        padding: const EdgeInsets.only(top: AppTheme.spacingXS),
                        child: Text(
                          'Voir la fiche client',
                          style: AppTextStyles.bodySmall.copyWith(
                            color: AppColors.textTertiary,
                            decoration: TextDecoration.underline,
                          ),
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: AppTheme.spacingM),
                Text(
                  'Date et heure',
                  style: AppTextStyles.titleMedium.copyWith(
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: AppTheme.spacingS),
                Text(
                  Formatters.formatDateTime(
                    toSalonTime(
                      appointment.appointmentDate,
                      tz: authProvider.salonTimezone,
                    ),
                  ),
                  style: AppTextStyles.bodyLarge.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: AppTheme.spacingM),
                // Who, when, what (pro-booking-names-services.md §3.1).
                BookingServices(
                  booking: appointment,
                  salon: authProvider.activeSalon,
                ),
                // Before the number, whose read can still change its height,
                // and above « Accepter » (salon-sees-booking-note.md §3.2).
                BookingNote(booking: appointment),
                BookingContact(
                  booking: appointment,
                  read: _booking.read,
                  onRetry: _load,
                ),
                Text(
                  'Statut',
                  style: AppTextStyles.titleMedium.copyWith(
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: AppTheme.spacingS),
                AppChip.status(
                  label: StatusLabels.of(appointment.status),
                  tone: appointmentStatusTone(appointment.status),
                ),
                const SizedBox(height: AppTheme.spacingM),
                Text(
                  'Prix total',
                  style: AppTextStyles.titleMedium.copyWith(
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: AppTheme.spacingS),
                Text(
                  Formatters.formatCurrency(
                    appointment.totalPrice,
                    // The booking's own currency first (appointment-
                    // currency-stamp.md §5.3).
                    currency:
                        appointment.currency ?? authProvider.salonCurrency,
                  ),
                  style: AppTextStyles.headlineSmall.copyWith(
                    color: AppColors.primary,
                  ),
                ),
                if (appointment.depositAmount > 0) ...[
                  const Divider(height: 24),
                  Row(
                    children: [
                      const Icon(
                        Icons.savings_outlined,
                        size: AppTheme.iconS,
                        color: AppColors.textSecondary,
                      ),
                      const SizedBox(width: AppTheme.spacingS),
                      Expanded(
                        child: Text(
                          'Acompte annoncé : '
                          '${Formatters.formatCurrency(appointment.depositAmount, currency: appointment.currency ?? authProvider.salonCurrency)}',
                          style: AppTextStyles.bodyMedium,
                        ),
                      ),
                    ],
                  ),
                  Text(
                    'Confirmez le rendez-vous une fois l’acompte reçu '
                    'sur votre compte Mobile Money.',
                    style: AppTextStyles.bodySmall.copyWith(
                      color: AppColors.textTertiary,
                    ),
                  ),
                  const SizedBox(height: AppTheme.spacingS),
                  _DepositProof(
                    // One State per capture: the read can bring one the row
                    // did not have, and the page can change booking.
                    key: ValueKey((
                      appointment.id,
                      appointment.depositScreenshotUrl,
                    )),
                    appointmentId: appointment.id,
                    hasProof: appointment.depositScreenshotUrl != null,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppTheme.spacingL),
          if (!ownMode && appointment.status == AppointmentStatus.pending) ...[
            _button(
              'Accepter',
              () => appointmentProvider.acceptAppointment(
                appointment.id,
                known: appointment,
              ),
              done: 'Rendez-vous accepté',
              error: () => appointmentProvider.error,
            ),
            const SizedBox(height: AppTheme.spacingSM),
            _button(
              'Rejeter',
              () => appointmentProvider.rejectAppointment(
                appointment.id,
                null,
                known: appointment,
              ),
              type: AppButtonType.secondary,
              done: 'Rendez-vous rejeté',
              error: () => appointmentProvider.error,
            ),
          ] else if (appointment.status == AppointmentStatus.confirmed) ...[
            // Same-day gate for « Client arrivé » — the ACTIVE SALON's
            // day, never the device's (the server re-checks anyway).
            if (!ownMode &&
                appointment.arrivedAt == null &&
                isSameSalonDay(
                  appointment.appointmentDate,
                  AppClock.now(),
                  tz: authProvider.salonTimezone,
                )) ...[
              // Once it is accepted, this page hears it as every other does
              // ([ProBookingProvider.bookingChanged]), and stays.
              _button(
                'Client arrivé',
                () => context.read<ProJournalProvider>().arrive(
                  appointment.id,
                  salonId: appointment.providerId,
                ),
                icon: Icons.how_to_reg_outlined,
                type: AppButtonType.secondary,
                done: 'Arrivée enregistrée',
                error: () => context.read<ProJournalProvider>().error,
                closes: false,
              ),
              const SizedBox(height: AppTheme.spacingSM),
            ],
            _button(
              'Marquer comme terminé',
              () => appointmentProvider.markComplete(
                appointment.id,
                known: appointment,
              ),
              done: 'Rendez-vous terminé',
              error: () => appointmentProvider.error,
            ),
            if (!appointment.appointmentDate.isAfter(AppClock.now())) ...[
              const SizedBox(height: AppTheme.spacingSM),
              _button(
                'Marquer comme absent',
                () => appointmentProvider.markNoShow(
                  appointment.id,
                  known: appointment,
                ),
                type: AppButtonType.secondary,
                confirm: _confirmNoShow,
                done: 'Marqué comme absent',
                error: () => appointmentProvider.error,
              ),
            ],
          ],
        ],
      ),
    );
  }
}

/// Salon-side view of the consumer's deposit screenshot. The image is private;
/// it's fetched via a short-lived **signed URL** (the key on the appointment is
/// opaque and never rendered directly). Tap to enlarge.
class _DepositProof extends StatefulWidget {
  final String appointmentId;
  final bool hasProof;

  const _DepositProof({
    super.key,
    required this.appointmentId,
    required this.hasProof,
  });

  @override
  State<_DepositProof> createState() => _DepositProofState();
}

class _DepositProofState extends State<_DepositProof> {
  late Future<ApiResponse<String>> _url;

  @override
  void initState() {
    super.initState();
    if (widget.hasProof) {
      _url = serviceLocator.proService.depositScreenshotUrl(
        widget.appointmentId,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.hasProof) {
      return Text(
        'Aucune capture jointe pour le moment.',
        style: AppTextStyles.bodySmall.copyWith(color: AppColors.textTertiary),
      );
    }
    return FutureBuilder<ApiResponse<String>>(
      future: _url,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          // The capture's own box, on its way (B9.8).
          return const AppSkeleton(
            label: 'Chargement de la capture…',
            child: SkeletonBlock(height: 140),
          );
        }
        final res = snapshot.data;
        if (res == null || !res.success || res.data == null) {
          return Text(
            'Capture indisponible. Réessayez plus tard.',
            style: AppTextStyles.bodySmall.copyWith(
              color: AppColors.textTertiary,
            ),
          );
        }
        final url = res.data!;
        return Semantics(
          // A node of its own: the card is one, and it would take the tap with
          // all its text, so the whole card read as a button.
          container: true,
          button: true,
          label: 'Agrandir le justificatif d’acompte',
          child: GestureDetector(
            onTap: () => showDialog<void>(
              context: context,
              builder: (_) => Dialog(
                backgroundColor: Colors.transparent,
                child: InteractiveViewer(
                  child: TimedCachedImage(
                    imageUrl: url,
                    fit: BoxFit.contain,
                    semanticLabel: 'Justificatif d’acompte',
                  ),
                ),
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
              child: TimedCachedImage(
                imageUrl: url,
                height: 140,
                fit: BoxFit.cover,
              ),
            ),
          ),
        );
      },
    );
  }
}
