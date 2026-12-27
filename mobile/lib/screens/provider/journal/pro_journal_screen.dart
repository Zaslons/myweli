import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/booking_horizons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/colors.dart';
import '../../../core/theme/text_styles.dart';
import '../../../core/utils/booked_service_names.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/salon_id.dart';
import '../../../core/utils/salon_time.dart';
import '../../../core/utils/status_labels.dart';
import '../../../core/utils/text_fit.dart';
import '../../../models/appointment.dart';
import '../../../models/journal_day.dart';
import '../../../providers/pro_auth_provider.dart';
import '../../../providers/pro_journal_provider.dart';
import '../../../providers/pro_team_provider.dart';
import '../../../widgets/common/app_async_view.dart';
import '../../../widgets/common/app_chip.dart';
import '../../../widgets/common/app_skeleton.dart';
import '../../../widgets/common/app_snack_bar.dart';
import '../../../widgets/common/brand_refresh.dart';
import '../../../widgets/common/empty_state.dart';
import '../../../widgets/common/myweli_date_picker.dart';
import '../../../widgets/common/myweli_date_time_picker.dart';
import '../../../widgets/common/screen_title.dart';
import '../../../widgets/pro/booking_note.dart';
import '../../../widgets/team/pro_invitations_card.dart';

/// « Ma journée » — the pro-app day timeline (module `journal` J1b,
/// docs/design/journal-j1b-app.md). Mobile-first equivalent of the web grid:
/// a vertical day with artist filter, week strip, gap slots, and swipe /
/// long-press quick actions. The salon's default appointment view.
///
/// **« Nouveau » and the « Libre » rows push the form and do not wait for
/// it, on purpose.** A booking created there — or anywhere else — reaches this
/// screen through its provider: `ProJournalProvider.bookingCreated`, told by
/// `ProSalonScope` before the form closes
/// (docs/design/pro-journal-shows-new-booking.md). Nothing here reloads.
class ProJournalScreen extends StatefulWidget {
  const ProJournalScreen({super.key});

  @override
  State<ProJournalScreen> createState() => _ProJournalScreenState();
}

class _ProJournalScreenState extends State<ProJournalScreen> {
  SalonId get _providerId =>
      context.read<ProAuthProvider>().activeSalonId ?? SalonId.none;

  /// Collaborateur own-mode (access R4b §5.3): « Ma journée » shows the
  /// member's own planning only — the lock + hidden actions below; the
  /// server own-filters regardless (T40).
  bool get _ownMode => context.read<ProAuthProvider>().isStaff;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncLock();
      context.read<ProJournalProvider>().load(
        _providerId,
        tz: context.read<ProAuthProvider>().salonTimezone,
      );
    });
  }

  /// Keeps the own-mode lock in step with the membership (which can land
  /// asynchronously after a cold start) — re-run from build post-frame.
  void _syncLock() {
    if (!mounted) return;
    final auth = context.read<ProAuthProvider>();
    final journal = context.read<ProJournalProvider>();
    final ownArtist = auth.isStaff ? auth.membership?.artistId : null;
    if (ownArtist != null) {
      journal.lockToArtist(ownArtist);
    } else {
      journal.unlock();
    }
  }

  @override
  Widget build(BuildContext context) {
    final journal = context.watch<ProJournalProvider>();
    final auth = context.watch<ProAuthProvider>();
    final ownMode = auth.isStaff;
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncLock());
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        // The boundary is still grounded in own-mode — the salon name just
        // says it one line lower, inside `_Header` (§13.3 / A15). A bar title
        // interpolating real data has no width budget to promise: « Salon
        // Excellence » fits and « Institut de Beauté Cocody Riviera » does not,
        // and the bar answers the difference with an ellipsis nobody sees. The
        // `overflow: ellipsis` that used to sit here was that answer.
        title: ScreenTitle(ownMode ? 'Votre planning' : 'Ma journée'),
        actions: [
          if (!ownMode)
            IconButton(
              tooltip: 'Agenda',
              icon: const Icon(Icons.calendar_month),
              onPressed: () => context.push('/pro/appointments'),
            ),
          PopupMenuButton<String>(
            onSelected: (_) =>
                context.read<ProJournalProvider>().toggleCancelled(),
            itemBuilder: (_) => [
              CheckedPopupMenuItem(
                value: 'cancelled',
                checked: journal.showCancelled,
                child: const Text('Voir les annulés'),
              ),
            ],
          ),
        ],
      ),
      floatingActionButton: ownMode
          ? null // manual booking is a whole-journal act (T40)
          : FloatingActionButton.extended(
              onPressed: () => context.push('/pro/appointment/new'),
              icon: const Icon(Icons.add),
              label: const Text('Nouveau'),
            ),
      body: Column(
        children: [
          _Header(
            journal: journal,
            onPick: _pickDate,
            // Null in salon mode, and null is what renders nothing — a
            // `bool ownMode` would still have to decide what an empty name
            // draws, and the honest answer is « no line at all ».
            // The line names the salon; with no name there is nothing to
            // say (« votre salon » centred over the day was the fallback).
            salonName: ownMode ? auth.knownSalonName : null,
          ),
          Expanded(child: _body(journal)),
        ],
      ),
    );
  }

  Future<void> _pickDate() async {
    final journal = context.read<ProJournalProvider>();
    // A14: the only past-facing picker in the app. The bounds were
    // `DateTime.utc(2024)`..`utc(2030)` — two magic years, one of which
    // eventually arrives. A span around the selected day cannot expire.
    final picked = await showMyweliDatePicker(
      context: context,
      initialDate: journal.selectedDate,
      firstDate: journal.selectedDate.subtract(kJournalPastHorizon),
      lastDate: journal.selectedDate.add(kBookingHorizon),
      today: salonToday(tz: context.read<ProAuthProvider>().salonTimezone),
    );
    if (picked != null) {
      journal.setDate(DateTime.utc(picked.year, picked.month, picked.day));
    }
  }

  Widget _body(ProJournalProvider journal) => AppAsyncView<JournalDay>(
    isLoading: journal.isLoading,
    error: journal.error,
    // A day CHANGE keeps the last day's rows until its answer — by design
    // (`ProJournalProvider._dayKey`).
    data: journal.day,
    // A day with nothing booked is still the day: its own empty state, with
    // the invitations above it.
    isEmpty: (_) => false,
    loading: const SkeletonCardList(),
    empty: const SizedBox.shrink(),
    onRetry: () => journal.load(
      _providerId,
      tz: context.read<ProAuthProvider>().salonTimezone,
    ),
    onRefresh: journal.refresh,
    builder: (context, _) => _day(journal),
  );

  Widget _day(ProJournalProvider journal) {
    final items = journal.visibleAppointments;
    // The Collaborateur's « Journée » is their landing screen: their own
    // invitations sit at the top of the day, as on « Accueil » — and only
    // there, the salon's « Ma journée » is opened from « Accueil », which
    // has them (pro-app-batch7.md §2.6, B7.6).
    final invitations = _ownMode;
    return BrandRefresh(
      onRefresh: () async {
        if (invitations) {
          unawaited(context.read<ProTeamProvider>().loadMyInvitations());
        }
        await journal.refresh();
      },
      // One control for a new booking: the floating « Nouveau » (decision
      // 25). The empty state's own « + Nouvelle réservation » pushed the same
      // route, and at 200 % the two touched (B7.4, SYSTEM §21 row 81).
      child: items.isEmpty
          ? ListView(
              padding: const EdgeInsets.only(bottom: AppTheme.fabClearance),
              children: [
                if (invitations)
                  // Its own padding, not a wrapper's: a day with no
                  // invitation keeps no strip of it.
                  const ProInvitationsCard(
                    padding: EdgeInsets.fromLTRB(
                      AppTheme.spacingM,
                      AppTheme.spacingS,
                      AppTheme.spacingM,
                      0,
                    ),
                  ),
                const SizedBox(height: AppTheme.spacingXXXL),
                const EmptyState(
                  icon: Icons.event_available,
                  title: 'Aucun rendez-vous ce jour',
                ),
              ],
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(
                AppTheme.spacingM,
                AppTheme.spacingS,
                AppTheme.spacingM,
                AppTheme.fabClearance,
              ),
              children: [
                if (invitations) const ProInvitationsCard(),
                ..._rows(journal, items),
              ],
            ),
    );
  }

  /// Interleaves booking cards with tappable « Libre » gap rows (≥30 min).
  List<Widget> _rows(ProJournalProvider journal, List<Appointment> items) {
    final rows = <Widget>[];
    for (var i = 0; i < items.length; i++) {
      final a = items[i];
      rows.add(_card(journal, a));
      if (i + 1 < items.length) {
        final end = a.appointmentDate.add(
          Duration(minutes: a.durationMinutes ?? 30),
        );
        final nextStart = items[i + 1].appointmentDate;
        if (nextStart.difference(end).inMinutes >= 30) {
          rows.add(_gap(end));
        }
      }
    }
    return rows;
  }

  Widget _gap(DateTime start) {
    // J1b §4.2 (audit 1.11): the « Libre » row carries the ACTIVE artist
    // filter into the prefill ('' = « Sans artiste » and null = « Tous »
    // pass nothing).
    final artistFilter = context.read<ProJournalProvider>().artistFilter;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppTheme.spacingXS),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48), // §13.2 touch target
        child: InkWell(
          // Own-mode: gaps are informational only (booking = manage.all).
          onTap: _ownMode
              ? null
              : () => context.push(
                  '/pro/appointment/new',
                  extra: {
                    'dateTime': start.toIso8601String(),
                    if (artistFilter != null && artistFilter.isNotEmpty)
                      'artistId': artistFilter,
                  },
                ),
          borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
          child: Container(
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(
              horizontal: AppTheme.spacingM,
              vertical: AppTheme.spacingS,
            ),
            decoration: BoxDecoration(
              border: Border.all(
                color: AppColors.borderStrong,
                style: BorderStyle.solid,
              ),
              borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.add,
                  size: AppTheme.iconXS,
                  color: AppColors.textTertiary,
                ),
                const SizedBox(width: AppTheme.spacingS),
                Text(
                  'Libre — ${Formatters.formatTime(toSalonTime(start, tz: context.read<ProAuthProvider>().salonTimezone))}',
                  style: AppTextStyles.bodySmall.copyWith(
                    color: AppColors.textTertiary,
                  ),
                ),
                const Spacer(),
                const Icon(
                  Icons.chevron_right,
                  size: AppTheme.iconXS,
                  color: AppColors.textTertiary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _card(ProJournalProvider journal, Appointment a) {
    final arrived =
        a.status == AppointmentStatus.confirmed && a.arrivedAt != null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppTheme.spacingXS),
      child: Slidable(
        key: ValueKey(a.id),
        // Right swipe → the state-appropriate positive action.
        startActionPane: _startPane(journal, a, arrived),
        endActionPane: _endPane(journal, a),
        child: InkWell(
          onTap: () => context.push('/pro/appointment/${a.id}'),
          onLongPress: () => _actionSheet(journal, a, arrived),
          borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
          child: _TimelineCard(
            appt: a,
            arrived: arrived,
            statusLabel: arrived ? 'Arrivé' : StatusLabels.of(a.status),
          ),
        ),
      ),
    );
  }

  ActionPane? _startPane(
    ProJournalProvider journal,
    Appointment a,
    bool arrived,
  ) {
    if (_ownMode) {
      // Collaborateur: « Terminé » on own confirmed bookings only (§5.3).
      if (a.status != AppointmentStatus.confirmed) return null;
      return ActionPane(
        motion: const DrawerMotion(),
        extentRatio: 0.3,
        children: [
          SlidableAction(
            onPressed: (_) => _run(journal.complete(a.id)),
            backgroundColor: AppColors.success,
            foregroundColor: Colors.white,
            icon: Icons.done_all,
            label: 'Terminé',
          ),
        ],
      );
    }
    if (a.status == AppointmentStatus.pending) {
      return ActionPane(
        motion: const DrawerMotion(),
        extentRatio: 0.3,
        children: [
          SlidableAction(
            onPressed: (_) => _run(journal.accept(a.id)),
            backgroundColor: AppColors.success,
            foregroundColor: Colors.white,
            icon: Icons.check,
            label: 'Accepter',
          ),
        ],
      );
    }
    if (a.status == AppointmentStatus.confirmed) {
      return ActionPane(
        motion: const DrawerMotion(),
        extentRatio: 0.3,
        children: [
          SlidableAction(
            onPressed: (_) =>
                _run(arrived ? journal.complete(a.id) : journal.arrive(a.id)),
            backgroundColor: AppColors.success,
            foregroundColor: Colors.white,
            icon: arrived ? Icons.done_all : Icons.login,
            label: arrived ? 'Terminé' : 'Arrivé',
          ),
        ],
      );
    }
    return null;
  }

  ActionPane? _endPane(ProJournalProvider journal, Appointment a) {
    if (_ownMode) return null; // reschedule = manage.all
    if (a.status == AppointmentStatus.cancelled ||
        a.status == AppointmentStatus.completed ||
        a.status == AppointmentStatus.noShow) {
      return null;
    }
    return ActionPane(
      motion: const DrawerMotion(),
      extentRatio: 0.3,
      children: [
        SlidableAction(
          onPressed: (_) => _reschedule(journal, a),
          backgroundColor: AppColors.surfaceVariant,
          foregroundColor: AppColors.textPrimary,
          icon: Icons.schedule,
          label: 'Reprogrammer',
        ),
      ],
    );
  }

  /// Long-press = the full action set (discoverable + a11y — swipes aren't
  /// announced to screen readers).
  Future<void> _actionSheet(
    ProJournalProvider journal,
    Appointment a,
    bool arrived,
  ) async {
    final ownMode = _ownMode;
    final note = a.writtenNote;
    await showModalBottomSheet<void>(
      context: context,
      // As tall as its lines, and scrolling past the screen: at 200 % the
      // default nine sixteenths of a phone cut the last actions off.
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // What the client wrote, before « Accepter »: its first lines, and
              // the whole of it on the booking's page.
              if (note != null)
                ListTile(
                  leading: const Icon(Icons.sticky_note_2_outlined),
                  title: Text(BookingNote.labelOf(a)),
                  // On one line first: cut at a line break the client typed,
                  // Flutter draws no « … », and the rest of the note would be
                  // missing without a sign.
                  subtitle: Text(
                    note.replaceAll(RegExp(r'\s+'), ' '),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () {
                    Navigator.of(context).pop();
                    context.push('/pro/appointment/${a.id}');
                  },
                ),
              if (!ownMode && a.status == AppointmentStatus.pending) ...[
                _sheetAction(
                  Icons.check,
                  'Accepter',
                  () => journal.accept(a.id),
                ),
                _sheetAction(
                  Icons.close,
                  'Refuser',
                  // A refusal, not an absence (app-journal-refuser.md).
                  () => journal.reject(a.id),
                  destructive: false,
                ),
              ],
              if (a.status == AppointmentStatus.confirmed) ...[
                if (!ownMode && !arrived)
                  _sheetAction(
                    Icons.login,
                    'Client arrivé',
                    () => journal.arrive(a.id),
                  ),
                _sheetAction(
                  Icons.done_all,
                  'Terminé',
                  () => journal.complete(a.id),
                ),
                _sheetAction(
                  Icons.person_off,
                  'Non présenté',
                  () => journal.noShow(a.id),
                ),
              ],
              if (!ownMode &&
                  a.status != AppointmentStatus.cancelled &&
                  a.status != AppointmentStatus.completed &&
                  a.status != AppointmentStatus.noShow)
                ListTile(
                  leading: const Icon(Icons.schedule),
                  title: const Text('Reprogrammer'),
                  onTap: () {
                    Navigator.of(context).pop();
                    _reschedule(journal, a);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sheetAction(
    IconData icon,
    String label,
    Future<bool> Function() run, {
    bool destructive = false,
  }) {
    return ListTile(
      leading: Icon(icon, color: destructive ? AppColors.error : null),
      title: Text(label),
      onTap: () {
        Navigator.of(context).pop();
        _run(run());
      },
    );
  }

  /// Reschedule, in **one** route (A14b).
  ///
  /// **This was two modals, and the second one's Cancel undid the first one's
  /// answer.** The old shape opened the date picker, then opened
  /// `showTimePicker` the instant it popped, then hit
  /// `if (time == null || !mounted) return;` — so a user who chose a day and
  /// then backed out of the time lost the day too, with no message and no way
  /// back to it. `MyweliDateTimePicker` makes back a *step*: the date is one
  /// widget's state instead of one route's return value.
  ///
  /// **`minTimeOnToday` is why « Créneau indisponible. » is now a backstop
  /// rather than the first feedback.** Material's picker could not express *"not
  /// before now"*, so today-plus-an-earlier-hour was submittable and the server
  /// round-trip was the validation.
  Future<void> _reschedule(ProJournalProvider journal, Appointment a) async {
    // Picker seeds + result are the ACTIVE SALON's wall-clock
    // (salon_time.dart) — never the device's zone.
    final tz = context.read<ProAuthProvider>().salonTimezone;
    final now = salonNow(tz: tz);
    final picked = await showMyweliDateTimePicker(
      context: context,
      initialDate: toSalonTime(a.appointmentDate, tz: tz),
      initialTime: TimeOfDay.fromDateTime(
        toSalonTime(a.appointmentDate, tz: tz),
      ),
      firstDate: salonToday(tz: tz),
      lastDate: salonToday(tz: tz).add(kBookingHorizon),
      today: salonToday(tz: tz),
      minTimeOnToday: TimeOfDay(hour: now.hour, minute: now.minute),
      helpText: 'Reporter',
    );
    if (picked == null || !mounted) return;
    // The control returns the PARTS, not a `DateTime`, so this recombination
    // through `salonDateTime` stays where the timezone is known (§18). Returning
    // a composed `DateTime` would have made `DateTime(y, m, d, h, min)` — the
    // device-local shape §18 forbids — the convenient call.
    final newDt = salonDateTime(
      picked.date.year,
      picked.date.month,
      picked.date.day,
      hour: picked.time.hour,
      minute: picked.time.minute,
      tz: tz,
    );
    final ok = await journal.reschedule(a.id, newDt);
    if (!ok && mounted) {
      AppSnackBar.show(
        context,
        journal.error ?? 'Créneau indisponible.',
        kind: SnackKind.error,
      );
    }
  }

  Future<void> _run(Future<bool> future) async {
    final journal = context.read<ProJournalProvider>();
    final ok = await future;
    if (!ok && mounted) {
      AppSnackBar.show(
        context,
        journal.error ?? 'Action impossible.',
        kind: SnackKind.error,
      );
    }
  }
}

// ---- Header (date row + week strip + artist chips) -------------------------

class _Header extends StatelessWidget {
  const _Header({required this.journal, required this.onPick, this.salonName});

  final ProJournalProvider journal;
  final Future<void> Function() onPick;

  /// The salon whose planning this is — own-mode only, null otherwise.
  ///
  /// It lives **inside** this Column rather than as a sibling above it because
  /// `_Header` paints `AppColors.surface`: a sibling would put a stripe of
  /// `background` between the bar and the header block.
  final String? salonName;

  @override
  Widget build(BuildContext context) {
    final date = journal.selectedDate;
    final isToday = journal.keyOf(date) == journal.todayKey;
    return Container(
      color: AppColors.surface,
      padding: const EdgeInsets.only(bottom: AppTheme.spacingS),
      child: Column(
        children: [
          if (salonName != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppTheme.spacingM,
                AppTheme.spacingS,
                AppTheme.spacingM,
                0,
              ),
              child: Text(
                // The bare name, no maxLines and no overflow — taking the
                // wrapping is the entire reason it moved off the bar. It is a
                // proper noun, so A13's `expectNoMidWordBreak` governs it.
                salonName!,
                textAlign: TextAlign.center,
                style: AppTextStyles.bodyMedium.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
            ),
          Row(
            children: [
              IconButton(
                tooltip: 'Jour précédent',
                icon: const Icon(Icons.chevron_left),
                onPressed: () =>
                    journal.setDate(date.subtract(const Duration(days: 1))),
              ),
              Expanded(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: 48,
                  ), // §13.2 touch target
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onPick,
                    child: Center(
                      child: Text(
                        isToday
                            ? 'Aujourd’hui'
                            : Formatters.formatDate(
                                toSalonTime(
                                  date,
                                  tz: context
                                      .read<ProAuthProvider>()
                                      .salonTimezone,
                                ),
                              ),
                        textAlign: TextAlign.center,
                        style: AppTextStyles.titleMedium.copyWith(
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Jour suivant',
                icon: const Icon(Icons.chevron_right),
                onPressed: () =>
                    journal.setDate(date.add(const Duration(days: 1))),
              ),
            ],
          ),
          _WeekStrip(journal: journal),
          if (journal.day != null && !journal.isLocked)
            _ArtistChips(journal: journal),
        ],
      ),
    );
  }
}

class _WeekStrip extends StatelessWidget {
  const _WeekStrip({required this.journal});

  final ProJournalProvider journal;

  static const _labels = ['L', 'M', 'M', 'J', 'V', 'S', 'D'];

  @override
  Widget build(BuildContext context) {
    final selected = journal.selectedDate;
    final monday = selected.subtract(Duration(days: selected.weekday - 1));
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppTheme.spacingS),
      child: Row(
        children: [
          for (var i = 0; i < 7; i++)
            Expanded(
              child: _dayPill(
                context,
                monday.add(Duration(days: i)),
                _labels[i],
              ),
            ),
        ],
      ),
    );
  }

  Widget _dayPill(BuildContext context, DateTime d, String label) {
    final key = journal.keyOf(d);
    final isSel = key == journal.keyOf(journal.selectedDate);
    final count = journal.weekCounts[key] ?? 0;
    // §13.2: fills its Expanded 1/7 slot (≥48 on normal widths; opaque makes the
    // whole slot tappable). A fixed minWidth:48 × 7 overflowed narrow phones.
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => journal.setDate(d),
      child: Column(
        children: [
          Text(
            label,
            style: AppTextStyles.labelSmall.copyWith(
              color: AppColors.textTertiary,
            ),
          ),
          const SizedBox(height: AppTheme.spacingXS),
          Builder(
            builder: (context) {
              // A tight 32×32 around the day number clipped it at 200% (the
              // bodyMedium line is 20 at 1× but 40 at 2×). The pill is a CIRCLE,
              // so it has to stay square: diameter = the scaled line + breathing
              // room, floored at the 32 the design draws at 1× (§13.3).
              // **This is where the wrong scaling order started.** It wrote
              // `scale(fontSize × height)`; A14a's day cell copied it and
              // A14b's time row copied that, so one arithmetic slip reached
              // three files through three slices whose subject was text scale.
              // Corrected in A14c §16.1 and moved to `AppTheme.scaledLine`, so
              // there is no longer a formula here to copy.
              const style = AppTextStyles.bodyMedium;
              final d0 = math.max(
                32.0,
                AppTheme.scaledLine(context, style) + AppTheme.spacingS,
              );
              return Container(
                width: d0,
                height: d0,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: isSel ? AppColors.primary : Colors.transparent,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  '${d.day}',
                  style: style.copyWith(
                    color: isSel ? AppColors.secondary : AppColors.textPrimary,
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: AppTheme.spacingXS),
          Container(
            width: count == 0 ? 0 : (3 + count.clamp(0, 5)).toDouble(),
            height: 4,
            decoration: const BoxDecoration(
              color: AppColors.primary,
              shape: BoxShape.circle,
            ),
          ),
        ],
      ),
    );
  }
}

class _ArtistChips extends StatelessWidget {
  const _ArtistChips({required this.journal});

  final ProJournalProvider journal;

  @override
  Widget build(BuildContext context) {
    final artists = journal.day!.artists;
    // A horizontal ListView demands a BOUNDED height, and that bound was the
    // constant 48 — so the chips clipped the moment the OS text scale grew
    // (§13.3): the strip measured 48 at 1× and still 48 at 2×. The children were
    // already built eagerly, so there is nothing to virtualise; a scroll view
    // over a Row lets the strip take its INTRINSIC height and grow with the
    // text, while the FilterChips keep their own 48 tap target (§13.2).
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: AppTheme.spacingM),
      child: Row(
        children: [
          _chip(context, 'Tous', journal.artistFilter == null, null),
          for (final a in artists)
            _chip(context, a.name, journal.artistFilter == a.id, a.id),
          if (journal.hasUnassigned)
            _chip(context, 'Sans artiste', journal.artistFilter == '', ''),
        ],
      ),
    );
  }

  Widget _chip(BuildContext context, String label, bool selected, String? id) {
    return Padding(
      padding: const EdgeInsets.only(right: AppTheme.spacingS),
      child: AppChip.choice(
        label: label,
        selected: selected,
        onSelected: (_) => journal.setArtistFilter(selected ? null : id),
      ),
    );
  }
}

/// A booking on the day's timeline (docs/design/app-pro-client-name-
/// legibility.md §4.3): the time, then the client's name on its own line, what
/// was booked, and one line of chips — the status, the absences, the deposit.
///
/// **Every service is named, never cut** (docs/design/pro-cards-name-
/// services.md §3): a booking can be accepted from here without being opened.
class _TimelineCard extends StatelessWidget {
  const _TimelineCard({
    required this.appt,
    required this.arrived,
    required this.statusLabel,
  });

  final Appointment appt;
  final bool arrived;
  final String statusLabel;

  Color get _statusColor {
    if (arrived) return AppColors.success;
    return switch (appt.status) {
      AppointmentStatus.completed => AppColors.textSecondary,
      AppointmentStatus.noShow => AppColors.error,
      AppointmentStatus.cancelled => AppColors.textTertiary,
      AppointmentStatus.pending => AppColors.warning,
      AppointmentStatus.confirmed => AppColors.info,
    };
  }

  /// [_statusColor]'s mapping, as the badge's tone: the journal's own —
  /// past is grey, a no-show red, an arrival green.
  AppChipTone get _statusTone {
    if (arrived) return AppChipTone.success;
    return switch (appt.status) {
      AppointmentStatus.completed => AppChipTone.neutral,
      AppointmentStatus.noShow => AppChipTone.error,
      AppointmentStatus.cancelled => AppChipTone.neutral,
      AppointmentStatus.pending => AppChipTone.warning,
      AppointmentStatus.confirmed => AppChipTone.info,
    };
  }

  @override
  Widget build(BuildContext context) {
    // Watched: a service renamed in « Services » is renamed here too.
    final auth = context.watch<ProAuthProvider>();
    final tz = auth.salonTimezone;
    final services = bookedServiceNamesIn(auth.activeSalon, appt).join(', ');
    final end = appt.appointmentDate.add(
      Duration(minutes: appt.durationMinutes ?? 30),
    );
    final cancelled = appt.status == AppointmentStatus.cancelled;
    return Container(
      padding: const EdgeInsets.all(AppTheme.spacingM),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
        border: Border(left: BorderSide(color: _statusColor, width: 3)),
      ),
      // **The time gives way to a long word** (§4.3): it stands beside the
      // text while the widest piece of the name and of the services fits
      // there, and above it when one does not — at 2×, « Kouakoussou » is
      // 200dp and « Photorajeunissement » 235, beside a time that leaves 195
      // at 360. Measured on this booking's strings, here, so it is decided
      // again when the width, the text size or the words change.
      child: LayoutBuilder(
        builder: (context, box) {
          final fit = TextFit.of(context);
          final name = appt.clientDisplayName ?? appt.clientName ?? 'Client';
          final startText = Formatters.formatTime(
            toSalonTime(appt.appointmentDate, tz: tz),
          );
          final endText = Formatters.formatTime(toSalonTime(end, tz: tz));
          final timeWidth = math.max(
            fit.lineWidth(startText, AppTextStyles.titleMedium),
            fit.lineWidth(endText, AppTextStyles.bodySmall),
          );
          final nameStyle = AppTextStyles.bodyLarge.copyWith(
            fontWeight: FontWeight.w500,
          );
          final besideTime = fit
              .holds(box.maxWidth - timeWidth - AppTheme.spacingM, [
                (text: name, style: nameStyle),
                (text: services, style: AppTextStyles.bodySmall),
              ]);
          final start = Text(
            startText,
            style: AppTextStyles.titleMedium.copyWith(
              color: AppColors.textPrimary,
            ),
          );
          final endT = Text(
            endText,
            style: AppTextStyles.bodySmall.copyWith(
              color: AppColors.textTertiary,
            ),
          );
          final details = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // No ellipsis, nothing beside it: the name had 84dp at
              // 360 × 2× (« Jea… ») and none at all beside a client's real
              // chips, which overflowed the card by 83dp (§2.1).
              Text(
                name,
                style: nameStyle.copyWith(
                  color: AppColors.textPrimary,
                  decoration: cancelled ? TextDecoration.lineThrough : null,
                ),
              ),
              if (services.isNotEmpty)
                Text(
                  services,
                  style: AppTextStyles.bodySmall.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              const SizedBox(height: AppTheme.spacingXS),
              // The status leads the line. At the card's right edge,
              // « Confirmé » alone took 111dp from the name at 360 × 2×.
              Wrap(
                spacing: AppTheme.spacingXS,
                runSpacing: AppTheme.spacingXS,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  AppChip.status(label: statusLabel, tone: _statusTone),
                  if ((appt.clientNoShowCount ?? 0) >= 1)
                    AppChip.status(
                      label: appt.clientNoShowCount == 1
                          ? '1 absence'
                          : '${appt.clientNoShowCount} absences',
                      tone: (appt.clientNoShowCount ?? 0) >= 2
                          ? AppChipTone.error
                          : AppChipTone.neutral,
                    ),
                  // Heard: a screen reader was never told of the deposit
                  // (§5 decision 4). « Acompte » is the app's word for it.
                  if (appt.depositAmount > 0)
                    const Icon(
                      Icons.savings_outlined,
                      size: AppTheme.iconXS,
                      color: AppColors.textTertiary,
                      semanticLabel: 'Acompte',
                    ),
                  // A booking can be accepted from here without being opened
                  // (docs/design/salon-sees-booking-note.md §3.3).
                  // There is a note, and whose — never what it says: the next
                  // client reads this screen too.
                  if (appt.writtenNote != null)
                    Icon(
                      Icons.sticky_note_2_outlined,
                      size: AppTheme.iconXS,
                      color: AppColors.textTertiary,
                      semanticLabel: BookingNote.labelOf(appt),
                    ),
                ],
              ),
            ],
          );
          // The time sits level with the name's first line.
          if (besideTime) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [start, endT],
                ),
                const SizedBox(width: AppTheme.spacingM),
                Expanded(child: details),
              ],
            );
          }
          // Above the name: « 14:30 15:00 » on one line, and the name with
          // the card's whole width under it.
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: AppTheme.spacingS,
                crossAxisAlignment: WrapCrossAlignment.end,
                children: [start, endT],
              ),
              const SizedBox(height: AppTheme.spacingXS),
              details,
            ],
          );
        },
      ),
    );
  }
}
