import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/a11y/reduce_motion.dart';
import '../../core/auth/open_sign_in.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/motion.dart';
import '../../core/theme/text_styles.dart';
import '../../core/utils/booking_capability.dart';
import '../../core/utils/booking_duration.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/rebook.dart';
import '../../core/utils/salon_id.dart';
import '../../core/utils/salon_time.dart';
import '../../models/provider.dart' as models;
import '../../models/service.dart';
import '../../providers/appointment_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/provider_provider.dart';
import '../../widgets/booking/length_variant_selector.dart';
import '../../widgets/booking/slot_picker.dart';
import '../../widgets/common/app_card.dart';
import '../../widgets/common/app_skeleton.dart';
import '../../widgets/common/app_snack_bar.dart';
import '../../widgets/common/inline_feedback.dart';
import '../../widgets/common/label_value_row.dart';
import '../../widgets/common/salon_unavailable_view.dart';
import '../../widgets/common/screen_title.dart';

class BookingDraft {
  final SalonId providerId;
  final List<String> serviceIds;
  final String? artistId;
  final DateTime? dateTime;

  /// Chosen hair length ('court'/'moyen'/'long') when a selected service
  /// declares duration variants; otherwise null.
  final String? lengthVariant;

  const BookingDraft({
    required this.providerId,
    this.serviceIds = const [],
    this.artistId,
    this.dateTime,
    this.lengthVariant,
  });

  BookingDraft copyWith({
    List<String>? serviceIds,
    String? artistId,
    bool clearArtistId = false,
    DateTime? dateTime,
    bool clearDateTime = false,
    String? lengthVariant,
    bool clearLengthVariant = false,
  }) {
    return BookingDraft(
      providerId: providerId,
      serviceIds: serviceIds ?? this.serviceIds,
      artistId: clearArtistId ? null : (artistId ?? this.artistId),
      dateTime: clearDateTime ? null : (dateTime ?? this.dateTime),
      lengthVariant: clearLengthVariant
          ? null
          : (lengthVariant ?? this.lengthVariant),
    );
  }
}

enum _HubEntryPoint { services, artist, dateTime }

enum _HubSection { services, artist, dateTime }

class BookingHubScreen extends StatefulWidget {
  final SalonId providerId;

  /// Pre-fill (used by rebook): the services + stylist to start from.
  final List<String> initialServiceIds;
  final String? initialArtistId;

  const BookingHubScreen({
    super.key,
    required this.providerId,
    this.initialServiceIds = const [],
    this.initialArtistId,
  });

  @override
  State<BookingHubScreen> createState() => _BookingHubScreenState();
}

class _BookingHubScreenState extends State<BookingHubScreen> {
  late BookingDraft _draft;

  final ScrollController _scrollController = ScrollController();
  final GlobalKey _servicesKey = GlobalKey();
  final GlobalKey _artistKey = GlobalKey();
  final GlobalKey _dateTimeKey = GlobalKey();

  _HubEntryPoint? _entryPoint;
  _HubSection _activeSection = _HubSection.services;

  // Distinguish "not picked yet" vs "picked 'no preference'".
  bool _artistChosen = false;

  /// The specialist the hub had to drop, said in the « Spécialiste » card
  /// (salon-team-and-reviews.md §2.4): never silent again. Cleared once a
  /// specialist, or « Pas de préférence », is chosen.
  String? _droppedArtistName;

  /// The day whose slots are shown. Still here because the hub sets it from
  /// outside the picker (choosing a service jumps to the earliest free day).
  ///
  /// **`tz: _tz`, which it did not pass before.** Every other bound in this
  /// screen passed the salon's zone; this one seeded from the Abidjan fallback,
  /// so a salon in another country opened on the wrong day.
  late DateTime _selectedDate = salonToday(tz: _tz);

  /// Bumped to make `SlotPicker` re-ask with unchanged inputs — what the old
  /// unconditional reload on `onHeaderTap` did. Slots go stale while a user
  /// decides.
  int _slotsRefresh = 0;

  @override
  void initState() {
    super.initState();
    final prefilled = widget.initialServiceIds.isNotEmpty;
    _draft = BookingDraft(
      providerId: widget.providerId,
      serviceIds: widget.initialServiceIds,
      artistId: widget.initialArtistId,
    );
    _artistChosen = widget.initialArtistId != null;
    if (prefilled) {
      // Rebook: land directly on the date/time picker.
      _activeSection = _HubSection.dateTime;
    } else if (widget.initialArtistId != null) {
      // A team row's « Réserver » (§2.4): a specialist and no service is
      // « specialist first », as tapping them first inside the hub — so once
      // a service is ticked, their earliest slot is proposed.
      _entryPoint = _HubEntryPoint.artist;
    }
    // Frame 1 belongs to the loader, not the error state.
    context.read<ProviderProvider>().beginProviderLoad();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final providerProvider = Provider.of<ProviderProvider>(
        context,
        listen: false,
      );
      await providerProvider.loadProviderById(widget.providerId);
      if (!mounted) return;
      _applyPrefill(providerProvider.selectedProvider);
    });
  }

  /// Whether what this hub was opened with has been checked against the salon.
  bool _prefillApplied = false;

  /// Checks what the hub was opened with against the salon, ONCE, on the
  /// first read of this salon that succeeds (§2.4, the build's review #1):
  /// it used to run only after the first read, so a read that failed and was
  /// retried with « Réessayer » kept an unknown specialist and removed
  /// services in the draft. Called after the first read, and by the build
  /// whenever the salon is there and this has not run.
  ///
  /// Checked whenever an artist comes, alone or with services: it used to be
  /// checked only with services, so a removed member's id from a team row
  /// stayed in the draft and went to the slots and the booking.
  void _applyPrefill(models.Provider? p) {
    if (_prefillApplied || p == null || p.id != widget.providerId) return;
    _prefillApplied = true;
    final prefilled = widget.initialServiceIds.isNotEmpty;
    if (!prefilled && widget.initialArtistId == null) return;

    // Drop any services/stylist that no longer exist on this provider.
    final selection = sanitizeRebookSelection(
      serviceIds: widget.initialServiceIds,
      artistId: widget.initialArtistId,
      availableServiceIds: p.activeServices.map((s) => s.id).toSet(),
      availableArtistIds: p.artists.map((a) => a.id).toSet(),
    );
    // The check above tests existence, not capability: a rebook whose
    // specialist no longer does those services drops them, and says so.
    final keepsArtist =
        selection.artistId != null &&
        artistCanDoServices(
          p.activeServices,
          selection.artistId!,
          selection.serviceIds,
        );
    setState(() {
      if (selection.artistId != null && !keepsArtist) {
        _droppedArtistName = _artistName(p, selection.artistId!);
        // The « Spécialiste » card opens with its line (§2.4).
        _activeSection = _HubSection.artist;
      }
      _draft = _draft.copyWith(
        serviceIds: selection.serviceIds,
        artistId: keepsArtist ? selection.artistId : null,
        clearArtistId: !keepsArtist,
      );
      _artistChosen = keepsArtist;
      // An unknown specialist from a team row: the hub opens as if none had
      // been asked for.
      if (!keepsArtist && !prefilled) _entryPoint = null;
    });

    // `SlotPicker` loads itself on mount; the prefill only needs to make
    // sure it re-asks once the restored services are in.
    if (selection.serviceIds.isNotEmpty) _reloadSlots();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  List<Service> _selectedServices(models.Provider p) =>
      p.activeServices.where((s) => _draft.serviceIds.contains(s.id)).toList();

  int _totalDurationMinutes(models.Provider p) {
    if (_draft.serviceIds.isEmpty) return 0;
    return totalBookingDuration(_selectedServices(p), _draft.lengthVariant);
  }

  double _totalPrice(models.Provider p) {
    if (_draft.serviceIds.isEmpty) return 0;
    return p.activeServices
        .where((s) => _draft.serviceIds.contains(s.id))
        .fold<double>(0, (sum, s) => sum + s.price);
  }

  String _artistLabel(models.Provider p) {
    if (_draft.artistId == null) return 'Pas de préférence';
    final a = p.artists.where((a) => a.id == _draft.artistId).toList();
    return a.isEmpty ? 'Pas de préférence' : a.first.name;
  }

  String _servicesLabel(models.Provider p) {
    if (_draft.serviceIds.isEmpty) return 'Choisir';
    final services = p.activeServices.where(
      (s) => _draft.serviceIds.contains(s.id),
    );
    final count = services.length;
    if (count == 1) return services.first.name;
    return '$count services';
  }

  /// The VIEWED salon's timezone (multi-pays MP2; null → Abidjan).
  String? get _tz =>
      context.read<ProviderProvider>().selectedProvider?.timezone;

  String _dateTimeLabel() {
    final dt = _draft.dateTime;
    if (dt == null) return 'Choisir';
    final wall = toSalonTime(dt, tz: _tz);
    return '${Formatters.formatDateShort(wall)} • ${Formatters.formatTime(wall)}';
  }

  /// The capability rule, shared with the salon page and in step with the
  /// website and the server (`core/utils/booking_capability.dart`).
  bool _artistCanDoServices(
    models.Provider p,
    String artistId,
    List<String> serviceIds,
  ) => artistCanDoServices(p.activeServices, artistId, serviceIds);

  String _artistName(models.Provider p, String artistId) {
    final a = p.artists.where((a) => a.id == artistId);
    return a.isEmpty ? 'Ce spécialiste' : a.first.name;
  }

  Future<void> _scrollTo(GlobalKey key) async {
    final ctx = key.currentContext;
    if (ctx == null) return;
    // §9/A8: the app moves the page here, not the user — the involuntary case
    // reduced motion exists for. `Duration.zero` makes `ensureVisible` jump
    // instead of glide; the section still ends up on screen, which is the whole
    // point of the call.
    await Scrollable.ensureVisible(
      ctx,
      alignment: 0.08,
      duration: reduceMotionOf(context) ? Duration.zero : AppMotion.emphasis,
      curve: AppMotion.emphasisCurve,
    );
  }

  _HubSection _nextSection(models.Provider p) {
    final hasArtists = p.artists.isNotEmpty;
    final artistSatisfied = !hasArtists || _artistChosen;

    switch (_entryPoint) {
      case _HubEntryPoint.services:
        if (_draft.serviceIds.isEmpty) return _HubSection.services;
        if (hasArtists && !artistSatisfied) return _HubSection.artist;
        if (_draft.dateTime == null) return _HubSection.dateTime;
        return _HubSection.dateTime;
      case _HubEntryPoint.artist:
        if (hasArtists && !artistSatisfied) return _HubSection.artist;
        if (_draft.serviceIds.isEmpty) return _HubSection.services;
        if (_draft.dateTime == null) return _HubSection.dateTime;
        return _HubSection.dateTime;
      case _HubEntryPoint.dateTime:
        if (_draft.dateTime == null) return _HubSection.dateTime;
        if (_draft.serviceIds.isEmpty) return _HubSection.services;
        if (hasArtists && !artistSatisfied) return _HubSection.artist;
        return _HubSection.artist;
      case null:
        // Default order until user starts.
        if (_draft.serviceIds.isNotEmpty) return _HubSection.artist;
        return _HubSection.services;
    }
  }

  void _setEntryPointIfNeeded(_HubEntryPoint ep) {
    _entryPoint ??= ep;
  }

  void _activateSection(_HubSection section) {
    if (_activeSection == section) return;
    setState(() => _activeSection = section);
  }

  Future<void> _advance(models.Provider p) async {
    final next = _nextSection(p);
    _activateSection(next);
    // One frame's yield, not an animation: nothing moves.
    await Future<void>.delayed(const Duration(milliseconds: 1)); // ds-ignore
    if (!mounted) return;
    if (next == _HubSection.services) {
      await _scrollTo(_servicesKey);
    } else if (next == _HubSection.artist) {
      await _scrollTo(_artistKey);
    } else {
      await _scrollTo(_dateTimeKey);
    }
  }

  /// Ask `SlotPicker` to re-fetch. **The request race moved with the fetch** —
  /// the monotonic token that dropped stale answers now lives in the widget,
  /// which is also where the state it protected went.
  void _reloadSlots() => setState(() => _slotsRefresh++);

  Future<bool> _validateSelectedDateTime({
    required AppointmentProvider appointmentProvider,
    required models.Provider p,
  }) async {
    final dt = _draft.dateTime;
    if (dt == null) return true;

    final date = DateTime(dt.year, dt.month, dt.day);
    final duration = _draft.serviceIds.isNotEmpty
        ? _totalDurationMinutes(p)
        : 30;
    final serviceIds = _draft.serviceIds.isNotEmpty ? _draft.serviceIds : null;

    final res = await appointmentProvider.getAvailableTimeSlots(
      providerId: widget.providerId,
      date: date,
      serviceIds: serviceIds,
      artistId: _draft.artistId,
      durationMinutes: duration,
    );

    // **A failed request must not silently clear the user's chosen time.**
    // Before A14c this could not be told apart from « the slot went away »,
    // because the provider returned `[]` for both — so a dropped connection
    // wiped the selection and the user re-picked for no reason.
    if (res.error != null) return true;
    final ok = res.slots.any((s) => s.isAtSameMomentAs(dt));
    if (!mounted) return ok;
    if (!ok) {
      setState(() {
        _draft = _draft.copyWith(clearDateTime: true);
      });
    }
    return ok;
  }

  Future<DateTime?> _findEarliestSlot({
    required AppointmentProvider appointmentProvider,
    required models.Provider p,
    required int daysAhead,
  }) async {
    final duration = _totalDurationMinutes(p);
    final serviceIds = _draft.serviceIds;
    if (serviceIds.isEmpty) return null;
    // A14d. This is a SEARCH window, not a policy bound — but with a per-salon
    // horizon it is wrong in both directions if left at a literal: a 7-day
    // salon burns eight doomed round trips past its own end, and the requests
    // are sequential. Clamped, never widened: a long horizon must not turn a
    // 15-request scan into a 365-request one.
    final scanDays = daysAhead < p.availability.bookingHorizonDays
        ? daysAhead
        : p.availability.bookingHorizonDays;

    final startDay = salonToday(tz: _tz);
    for (var i = 0; i <= scanDays; i++) {
      final d = startDay.add(Duration(days: i));
      final res = await appointmentProvider.getAvailableTimeSlots(
        providerId: widget.providerId,
        date: d,
        serviceIds: serviceIds,
        artistId: _draft.artistId,
        durationMinutes: duration,
      );
      // Stop scanning on a failure rather than walking `daysAhead` more days
      // that will each fail the same way — up to 15 doomed round trips.
      if (res.error != null) return null;
      if (res.slots.isNotEmpty) return res.slots.first;
    }
    return null;
  }

  /// A7/§14: two SELECTION faults with no field to own them, so they land
  /// form-level. Both were snackbars, and both were DEAD — `canConfirm` was the
  /// exact conjunction of their negations, so neither could ever fire.
  /// §14 rule 2 applies to selection faults too: cleared the moment the user
  /// changes the selection, not on the next submit. The review found the stale
  /// message surviving on six screens, which reads as a form that has stopped
  /// listening.
  String? _selectionError;

  Future<void> _confirm(models.Provider p) async {
    if (_draft.serviceIds.isEmpty) {
      setState(
        () =>
            _selectionError = 'Choisissez au moins un service pour continuer.',
      );
      return;
    }
    if (_draft.dateTime == null) {
      setState(
        () => _selectionError =
            'Choisissez une date et une heure pour continuer.',
      );
      return;
    }
    // The last check (§2.4, the build's review #1): never a specialist who
    // is not the salon's, or who cannot do the selection. Dropped, and said.
    final chosen = _draft.artistId;
    if (chosen != null &&
        (!p.artists.any((a) => a.id == chosen) ||
            !_artistCanDoServices(p, chosen, _draft.serviceIds))) {
      setState(() {
        _droppedArtistName = p.artists.any((a) => a.id == chosen)
            ? _artistName(p, chosen)
            : null;
        _draft = _draft.copyWith(clearArtistId: true);
        _artistChosen = false;
        _activeSection = _HubSection.artist;
      });
      return;
    }
    setState(() => _selectionError = null);

    // The booking's sign-in, here at « Confirmer », before the confirmation
    // opens — as the website does (consumer-signin-push.md §2.4, decision
    // 204). « Fermer » leaves the person on this screen, their choice intact;
    // signed in, the confirmation opens with it.
    if (!context.read<AuthProvider>().isAuthenticated) {
      final signedIn = await openSignIn(
        GoRouter.of(context),
        reason: SignInReason.booking,
      );
      if (!signedIn || !mounted) return;
    }

    final qs = <String, String>{
      'providerId': widget.providerId,
      'serviceIds': _draft.serviceIds.join(','),
      'dateTime': _draft.dateTime!.toIso8601String(),
      if (_draft.artistId != null) 'artistId': _draft.artistId!,
      if (_draft.lengthVariant != null) 'lengthVariant': _draft.lengthVariant!,
    };

    try {
      await context.push(
        Uri(path: '/booking/confirm', queryParameters: qs).toString(),
      );
    } catch (_) {
      if (!mounted) return;
      AppSnackBar.show(
        context,
        'Impossible d’ouvrir la confirmation',
        kind: SnackKind.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const ScreenTitle('Réserver')),
      body: Consumer2<ProviderProvider, AppointmentProvider>(
        builder: (context, providerProvider, appointmentProvider, _) {
          if (providerProvider.isLoading &&
              providerProvider.selectedProvider == null) {
            return const SkeletonDetail(sections: 3);
          }

          final p = providerProvider.selectedProvider;
          if (p == null) {
            // Was a bare centred grey sentence: no icon, no way out, under an
            // AppBar still titled « Réserver ».
            return SalonUnavailableView(
              errorCode: providerProvider.errorCode,
              message: providerProvider.error,
              onRetry: () =>
                  providerProvider.loadProviderById(widget.providerId),
            );
          }

          if (!_prefillApplied) {
            // A read that succeeded after « Réessayer »: check the prefill
            // after this frame (setState mid-build throws).
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) {
                _applyPrefill(
                  context.read<ProviderProvider>().selectedProvider,
                );
              }
            });
          }

          final totalPrice = _totalPrice(p);
          final totalDuration = _totalDurationMinutes(p);

          return Padding(
            padding: const EdgeInsets.all(AppTheme.spacingM),
            child: Column(
              children: [
                Expanded(
                  child: ListView(
                    controller: _scrollController,
                    children: [
                      AppCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(p.name, style: AppTextStyles.titleLarge),
                            const SizedBox(height: AppTheme.spacingXS),
                            Text(
                              p.address,
                              style: AppTextStyles.bodySmall.copyWith(
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppTheme.spacingM),

                      // SERVICES
                      _HubSectionCard(
                        key: _servicesKey,
                        icon: Icons.list_alt,
                        title: 'Services',
                        value: _servicesLabel(p),
                        expanded: _activeSection == _HubSection.services,
                        onHeaderTap: () {
                          _activateSection(_HubSection.services);
                          _scrollTo(_servicesKey);
                        },
                        child: Column(
                          children: [
                            ...p.activeServices.map((s) {
                              final selected = _draft.serviceIds.contains(s.id);
                              // §2.4: with a specialist chosen, a service is
                              // dimmed when ticking it would make them
                              // impossible — the rule that fades the
                              // specialists, over the selection plus this
                              // service. A ticked service never is: unticking
                              // always works.
                              final chosen = _artistChosen
                                  ? _draft.artistId
                                  : null;
                              final notWith =
                                  chosen != null &&
                                      !selected &&
                                      !_artistCanDoServices(p, chosen, [
                                        ..._draft.serviceIds,
                                        s.id,
                                      ])
                                  ? _artistName(p, chosen)
                                  : null;
                              return _SelectableRow(
                                title: s.name,
                                subtitle: s.durationVariants.isNotEmpty
                                    ? '${Formatters.formatPriceRange(s.price, s.priceMax, currency: p.currency)} • durée selon la longueur'
                                    : '${Formatters.formatDuration(s.durationMinutes)} • ${Formatters.formatPriceRange(s.price, s.priceMax, currency: p.currency)}',
                                selected: selected,
                                enabled: notWith == null,
                                note: notWith == null
                                    ? null
                                    : 'Pas avec $notWith',
                                noteSemantics: notWith == null
                                    ? null
                                    : 'non disponible avec $notWith',
                                onTap: () async {
                                  if (notWith != null) return;
                                  _setEntryPointIfNeeded(
                                    _HubEntryPoint.services,
                                  );
                                  final nextIds = List<String>.from(
                                    _draft.serviceIds,
                                  );
                                  if (selected) {
                                    nextIds.remove(s.id);
                                  } else {
                                    nextIds.add(s.id);
                                  }

                                  setState(() {
                                    _draft = _draft.copyWith(
                                      serviceIds: nextIds,
                                    );
                                    // The one case the dimming cannot prevent
                                    // (§2.4): unticking the only service that
                                    // made the specialist possible. They are
                                    // dropped, and the card says so.
                                    // Any toggle makes an older line stale
                                    // (the build's review #7).
                                    _droppedArtistName = null;
                                    if (_draft.artistId != null &&
                                        !_artistCanDoServices(
                                          p,
                                          _draft.artistId!,
                                          nextIds,
                                        )) {
                                      _droppedArtistName = _artistName(
                                        p,
                                        _draft.artistId!,
                                      );
                                      _draft = _draft.copyWith(
                                        clearArtistId: true,
                                      );
                                      _artistChosen = false;
                                    }
                                    // Keep the hair-length choice valid for the
                                    // new selection.
                                    final selected = _selectedServices(p);
                                    if (!bookingHasVariants(selected)) {
                                      _selectionError = null;
                                      _draft = _draft.copyWith(
                                        clearLengthVariant: true,
                                      );
                                    } else if (_draft.lengthVariant == null ||
                                        !availableLengthVariants(
                                          selected,
                                        ).contains(_draft.lengthVariant)) {
                                      _draft = _draft.copyWith(
                                        lengthVariant: defaultLengthVariant(
                                          selected,
                                        ),
                                      );
                                    }
                                  });

                                  // If user picked time first, keep time if still valid; otherwise clear.
                                  await _validateSelectedDateTime(
                                    appointmentProvider: appointmentProvider,
                                    p: p,
                                  );

                                  // If user started with artist first, auto-pick nearest time once services exist.
                                  if (_entryPoint == _HubEntryPoint.artist &&
                                      _artistChosen &&
                                      _draft.serviceIds.isNotEmpty &&
                                      _draft.dateTime == null) {
                                    final earliest = await _findEarliestSlot(
                                      appointmentProvider: appointmentProvider,
                                      p: p,
                                      daysAhead: 14,
                                    );
                                    if (!mounted) return;
                                    if (earliest != null) {
                                      setState(() {
                                        _draft = _draft.copyWith(
                                          dateTime: earliest,
                                        );
                                        _selectedDate = DateTime(
                                          earliest.year,
                                          earliest.month,
                                          earliest.day,
                                        );
                                      });
                                    }
                                  }

                                  await _advance(p);

                                  // Refresh slots if time section is next/active.
                                  if (_activeSection == _HubSection.dateTime) {
                                    _reloadSlots();
                                  }
                                },
                              );
                            }),
                            if (p.activeServices.isEmpty)
                              Padding(
                                padding: const EdgeInsets.only(
                                  top: AppTheme.spacingS,
                                ),
                                child: Text(
                                  'Aucun service disponible',
                                  style: AppTextStyles.bodySmall.copyWith(
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ),
                            if (bookingHasVariants(_selectedServices(p))) ...[
                              const SizedBox(height: AppTheme.spacingM),
                              LengthVariantSelector(
                                available: availableLengthVariants(
                                  _selectedServices(p),
                                ),
                                selected: _draft.lengthVariant,
                                durationFor: (length) => totalBookingDuration(
                                  _selectedServices(p),
                                  length,
                                ),
                                onChanged: (length) async {
                                  _selectionError = null;
                                  setState(
                                    () => _draft = _draft.copyWith(
                                      lengthVariant: length,
                                    ),
                                  );
                                  await _validateSelectedDateTime(
                                    appointmentProvider: appointmentProvider,
                                    p: p,
                                  );
                                  if (_activeSection == _HubSection.dateTime) {
                                    _reloadSlots();
                                  }
                                },
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: AppTheme.spacingS),

                      // ARTIST
                      _HubSectionCard(
                        key: _artistKey,
                        icon: Icons.person_outline,
                        title: 'Spécialiste',
                        value: _artistLabel(p),
                        expanded: _activeSection == _HubSection.artist,
                        onHeaderTap: () {
                          _activateSection(_HubSection.artist);
                          _scrollTo(_artistKey);
                        },
                        child: Column(
                          children: [
                            // §2.4: a dropped specialist is never silent.
                            if (_droppedArtistName case final name?) ...[
                              InlineFeedback(
                                '$name ne fait pas cette sélection. '
                                'Choisissez un autre spécialiste.',
                              ),
                              const SizedBox(height: AppTheme.spacingS),
                            ],
                            _SelectableRow(
                              title: 'Pas de préférence',
                              mutuallyExclusive: true,
                              subtitle: 'Le salon choisit pour vous',
                              selected:
                                  _artistChosen && _draft.artistId == null,
                              onTap: () async {
                                _setEntryPointIfNeeded(_HubEntryPoint.artist);
                                setState(() {
                                  _artistChosen = true;
                                  _droppedArtistName = null;
                                  _draft = _draft.copyWith(clearArtistId: true);
                                });
                                await _validateSelectedDateTime(
                                  appointmentProvider: appointmentProvider,
                                  p: p,
                                );
                                await _advance(p);
                                if (_activeSection == _HubSection.dateTime) {
                                  _reloadSlots();
                                }
                              },
                            ),
                            const SizedBox(height: AppTheme.spacingS),
                            ...p.artists.map((a) {
                              final selected =
                                  _artistChosen && _draft.artistId == a.id;
                              final canDoSelectedServices =
                                  _draft.serviceIds.isEmpty
                                  ? true
                                  : _artistCanDoServices(
                                      p,
                                      a.id,
                                      _draft.serviceIds,
                                    );
                              // §2.4: faded with its reason, not by opacity
                              // alone (SYSTEM §13: no meaning by colour alone),
                              // and the line keeps `textSecondary`'s contrast.
                              return _SelectableRow(
                                title: a.name,
                                mutuallyExclusive: true,
                                subtitle: a.specialization ?? 'Spécialiste',
                                selected: selected,
                                enabled: canDoSelectedServices,
                                note: canDoSelectedServices
                                    ? null
                                    : 'Ne fait pas cette sélection',
                                onTap: () async {
                                  if (!canDoSelectedServices) return;
                                  _setEntryPointIfNeeded(_HubEntryPoint.artist);
                                  setState(() {
                                    _artistChosen = true;
                                    _droppedArtistName = null;
                                    _draft = _draft.copyWith(artistId: a.id);
                                  });

                                  await _validateSelectedDateTime(
                                    appointmentProvider: appointmentProvider,
                                    p: p,
                                  );

                                  // If user started with artist first AND already has services, auto-pick earliest.
                                  if (_entryPoint == _HubEntryPoint.artist &&
                                      _draft.serviceIds.isNotEmpty &&
                                      _draft.dateTime == null) {
                                    final earliest = await _findEarliestSlot(
                                      appointmentProvider: appointmentProvider,
                                      p: p,
                                      daysAhead: 14,
                                    );
                                    if (!mounted) return;
                                    if (earliest != null) {
                                      setState(() {
                                        _draft = _draft.copyWith(
                                          dateTime: earliest,
                                        );
                                        _selectedDate = DateTime(
                                          earliest.year,
                                          earliest.month,
                                          earliest.day,
                                        );
                                      });
                                    }
                                  }

                                  await _advance(p);
                                  if (_activeSection == _HubSection.dateTime) {
                                    _reloadSlots();
                                  }
                                },
                              );
                            }),
                            if (p.artists.isEmpty)
                              Padding(
                                padding: const EdgeInsets.only(
                                  top: AppTheme.spacingS,
                                ),
                                child: Text(
                                  'Aucun spécialiste à sélectionner',
                                  style: AppTextStyles.bodySmall.copyWith(
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppTheme.spacingS),

                      // DATE/TIME
                      _HubSectionCard(
                        key: _dateTimeKey,
                        icon: Icons.calendar_today,
                        title: 'Date et heure',
                        value: _dateTimeLabel(),
                        expanded: _activeSection == _HubSection.dateTime,
                        onHeaderTap: () async {
                          _activateSection(_HubSection.dateTime);
                          await _scrollTo(_dateTimeKey);
                          _reloadSlots();
                        },
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // **The block moved to `SlotPicker`** (A14c §19),
                            // with its request race, and gained a fourth state
                            // the hub never had: a failed lookup now says so
                            // instead of rendering « Aucun créneau disponible »
                            // and telling the user the salon is full.
                            SlotPicker(
                              providerId: widget.providerId,
                              selectedDate: _selectedDate,
                              selectedSlot: _draft.dateTime,
                              serviceIds: _draft.serviceIds,
                              artistId: _draft.artistId,
                              durationMinutes: _draft.serviceIds.isNotEmpty
                                  ? _totalDurationMinutes(p)
                                  : null,
                              tz: _tz,
                              countryCode: p.countryCode,
                              // A14d — the salon's own window, not the app's
                              // constant. `SlotPicker.horizon` has existed
                              // since A14c documented « A14d makes this
                              // per-salon »; this is that.
                              horizon: Duration(
                                days: p.availability.bookingHorizonDays,
                              ),
                              minimumNotice: Duration(
                                minutes: p.availability.minimumNoticeMinutes,
                              ),
                              refreshSignal: _slotsRefresh,
                              onInteraction: () => _setEntryPointIfNeeded(
                                _HubEntryPoint.dateTime,
                              ),
                              onDateChanged: (d) =>
                                  setState(() => _selectedDate = d),
                              onSlotSelected: (slot) async {
                                setState(
                                  () =>
                                      _draft = _draft.copyWith(dateTime: slot),
                                );
                                await _advance(p);
                              },
                            ),
                            const SizedBox(height: AppTheme.spacingS),

                            if (_entryPoint == _HubEntryPoint.artist &&
                                _artistChosen &&
                                _draft.serviceIds.isNotEmpty &&
                                _draft.dateTime != null) ...[
                              const SizedBox(height: AppTheme.spacingS),
                              Text(
                                'Prochain créneau: ${_dateTimeLabel()}',
                                style: AppTextStyles.bodySmall.copyWith(
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: AppTheme.spacingM),
                    ],
                  ),
                ),

                // SUMMARY (sticky)
                Container(
                  padding: const EdgeInsets.all(AppTheme.spacingM),
                  decoration: BoxDecoration(
                    color: AppColors.secondary,
                    borderRadius: BorderRadius.circular(AppTheme.radiusXL),
                    boxShadow: AppTheme.elevation2,
                  ),
                  child: Column(
                    children: [
                      LabelValueRow(
                        label: 'Total',
                        value: Formatters.formatCurrency(
                          totalPrice,
                          currency: p.currency,
                        ),
                        labelStyle: AppTextStyles.titleMedium,
                        valueStyle: AppTextStyles.titleLarge.copyWith(
                          color: AppColors.primary,
                        ),
                      ),
                      if (totalDuration > 0) ...[
                        const SizedBox(height: AppTheme.spacingXS),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'Durée: ${Formatters.formatDuration(totalDuration)}',
                            style: AppTextStyles.bodySmall.copyWith(
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                      ],
                      if (!_artistChosen && p.artists.isNotEmpty) ...[
                        const SizedBox(height: AppTheme.spacingS),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'Spécialiste optionnel (vous pouvez laisser “Pas de préférence”)',
                            style: AppTextStyles.bodySmall.copyWith(
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                      ],
                      InlineFeedback(_selectionError),
                      const SizedBox(height: AppTheme.spacingM),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          // §14 rule 5 — and what makes the two messages above
                          // reachable for the first time.
                          onPressed: () => _confirm(p),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: AppColors.secondary,
                            padding: const EdgeInsets.symmetric(
                              vertical: AppTheme.spacingM,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(
                                AppTheme.radiusLarge,
                              ),
                            ),
                          ),
                          child: const Text('Confirmer'),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _HubSectionCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String value;
  final bool expanded;
  final VoidCallback onHeaderTap;
  final Widget child;

  const _HubSectionCard({
    super.key,
    required this.icon,
    required this.title,
    required this.value,
    required this.expanded,
    required this.onHeaderTap,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return AppCard(
      // A step is a control: its line says which one is open (Q13).
      outlined: true,
      selected: expanded,
      child: Column(
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: 48,
            ), // §13.2 touch target
            child: Semantics(
              button: true,
              expanded: expanded,
              label: title,
              child: InkWell(
                onTap: onHeaderTap,
                borderRadius: BorderRadius.circular(AppTheme.radiusXL),
                child: Center(
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: AppColors.surfaceVariant,
                          borderRadius: BorderRadius.circular(
                            AppTheme.radiusPill,
                          ),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Icon(icon, color: AppColors.textPrimary),
                      ),
                      const SizedBox(width: AppTheme.spacingM),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(title, style: AppTextStyles.titleSmall),
                            const SizedBox(height: AppTheme.spacingXS),
                            Text(
                              value,
                              style: AppTextStyles.bodyMedium.copyWith(
                                color: AppColors.textPrimary,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      AnimatedRotation(
                        turns: expanded ? 0.25 : 0.0,
                        duration: AppMotion.base,
                        curve: AppMotion.baseCurve,
                        child: const Icon(
                          Icons.chevron_right,
                          color: AppColors.textTertiary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: AppMotion.base,
            curve: AppMotion.baseCurve,
            child: expanded
                ? Padding(
                    padding: const EdgeInsets.only(top: AppTheme.spacingM),
                    child: child,
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }
}

class _SelectableRow extends StatelessWidget {
  final String title;
  final String? subtitle;
  final bool selected;
  final bool enabled;
  final bool mutuallyExclusive;
  final VoidCallback onTap;

  /// Why a row is off (salon-team-and-reviews.md §2.4): « Pas avec Awa Koné »
  /// under a service, « Ne fait pas cette sélection » under a specialist. In
  /// `textSecondary`, so the reason keeps its contrast while the title fades.
  final String? note;

  /// What a screen reader says for [note], when it differs from the words.
  final String? noteSemantics;

  const _SelectableRow({
    required this.title,
    this.subtitle,
    required this.selected,
    this.enabled = true,
    this.mutuallyExclusive = false,
    this.note,
    this.noteSemantics,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = enabled ? AppColors.textPrimary : AppColors.textTertiary;
    // One label, each part once (the build's review #4): the visible lines
    // are excluded below, so the note is not read twice in two wordings.
    final spoken = [title, ?subtitle, ?(noteSemantics ?? note)].join(', ');
    return Semantics(
      label: spoken,
      enabled: enabled ? null : false,
      checked: mutuallyExclusive ? null : selected,
      selected: mutuallyExclusive ? selected : null,
      inMutuallyExclusiveGroup: mutuallyExclusive ? true : null,
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
        child: ExcludeSemantics(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppTheme.spacingSM),
            child: Row(
              children: [
                Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
                    border: Border.all(
                      color: selected
                          ? AppColors.primary
                          : AppColors.borderStrong,
                    ),
                    color: selected
                        ? AppColors.primary.withValues(alpha: 0.12)
                        : Colors.transparent,
                  ),
                  child: selected
                      ? const Icon(
                          Icons.check,
                          size: AppTheme.iconS,
                          color: AppColors.primary,
                        )
                      : null,
                ),
                const SizedBox(width: AppTheme.spacingSM),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: AppTextStyles.bodyMedium.copyWith(color: color),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: AppTheme.spacingXS),
                        Text(
                          subtitle!,
                          style: AppTextStyles.bodySmall.copyWith(
                            color: AppColors.textSecondary,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                      if (note != null) ...[
                        const SizedBox(height: AppTheme.spacingXS),
                        Text(
                          note!,
                          style: AppTextStyles.bodySmall.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
