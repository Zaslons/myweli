import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:myweli/widgets/common/brand_refresh.dart';
import 'package:myweli/widgets/common/empty_state.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/colors.dart';
import '../../../core/utils/app_clock.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/salon_id.dart';
import '../../../core/utils/salon_time.dart';
import '../../../models/appointment.dart';
import '../../../providers/pro_appointment_provider.dart';
import '../../../providers/pro_auth_provider.dart';
import '../../../widgets/common/app_async_view.dart';
import '../../../widgets/common/app_skeleton.dart';
import '../../../widgets/common/screen_title.dart';
import '../../../widgets/pro/pro_booking_card.dart';
import 'appointment_calendar_view.dart';

class AppointmentListScreen extends StatefulWidget {
  const AppointmentListScreen({super.key});

  @override
  State<AppointmentListScreen> createState() => _AppointmentListScreenState();
}

class _AppointmentListScreenState extends State<AppointmentListScreen>
        // Two TabControllers (Calendrier/Liste + the list's status tabs).
        with
        TickerProviderStateMixin {
  late TabController _mainTabController; // Calendar vs List
  late TabController _listTabController; // Today/Upcoming/Pending/All

  @override
  void initState() {
    super.initState();
    _mainTabController = TabController(length: 2, vsync: this);
    _listTabController = TabController(length: 4, vsync: this);
    _mainTabController.addListener(_onMainTabChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final authProvider = Provider.of<ProAuthProvider>(context, listen: false);
      if (authProvider.isAuthenticated && authProvider.provider != null) {
        final appointmentProvider = Provider.of<ProAppointmentProvider>(
          context,
          listen: false,
        );
        // Load all appointments for calendar view
        appointmentProvider.loadAppointments(
          authProvider.activeSalonId ?? SalonId.none,
        );
      }
    });
  }

  void _onMainTabChanged() {
    if (!_mainTabController.indexIsChanging) {
      final authProvider = Provider.of<ProAuthProvider>(context, listen: false);
      if (!authProvider.isAuthenticated || authProvider.provider == null) {
        return;
      }

      final appointmentProvider = Provider.of<ProAppointmentProvider>(
        context,
        listen: false,
      );

      if (_mainTabController.index == 0) {
        // Calendar view - load all appointments
        appointmentProvider.loadAppointments(
          authProvider.activeSalonId ?? SalonId.none,
        );
      } else {
        // List view - load based on selected list tab
        _loadAppointmentsForListTab(_listTabController.index);
      }
    }
  }

  @override
  void dispose() {
    _mainTabController.dispose();
    _listTabController.dispose();
    super.dispose();
  }

  void _loadAppointmentsForListTab(int index) {
    final authProvider = Provider.of<ProAuthProvider>(context, listen: false);
    if (!authProvider.isAuthenticated || authProvider.provider == null) return;

    final appointmentProvider = Provider.of<ProAppointmentProvider>(
      context,
      listen: false,
    );
    AppointmentStatus? status;

    switch (index) {
      case 0: // Today — the ACTIVE SALON's day bounds (salon_time.dart).
        final bounds = salonDayBoundsUtc(tz: authProvider.salonTimezone);
        appointmentProvider.loadAppointments(
          authProvider.activeSalonId ?? SalonId.none,
          startDate: bounds.startUtc,
          endDate: bounds.endUtc,
        );
        return;
      case 1: // Upcoming
        appointmentProvider.loadAppointments(
          authProvider.activeSalonId ?? SalonId.none,
          startDate: AppClock.now(),
        );
        return;
      case 2: // Pending
        status = AppointmentStatus.pending;
        break;
      case 3: // All
        break;
    }

    appointmentProvider.loadAppointments(
      authProvider.activeSalonId ?? SalonId.none,
      status: status,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const ScreenTitle('Rendez-vous'),
        // **Deliberately NOT scrollable, unlike the four-tab bar below.**
        // Measured, not assumed: « Calendrier » + « Liste » is 257.8dp of strip
        // at 200% text, inside a 360dp bar — it fits at every width and scale
        // §10 supports, so there is nothing to fix and dividing the width in two
        // is the better control for a binary view switcher (Material's own
        // guidance: fixed tabs for two short labels).
        //
        // What protects it long-term is the GATE, not this comment: the width
        // gate walks every RenderParagraph on this screen at all six
        // width×scale configurations, so a renamed or added tab that starts
        // clipping goes red on its own.
        bottom: TabBar(
          controller: _mainTabController,
          tabs: const [
            Tab(text: 'Calendrier'),
            Tab(text: 'Liste'),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push('/pro/appointment/new'),
        icon: const Icon(Icons.add),
        // « Nouveau », as in « Ma journée » (B7.4): one action, one word.
        label: const Text('Nouveau'),
      ),
      body: Consumer2<ProAuthProvider, ProAppointmentProvider>(
        builder: (context, authProvider, appointmentProvider, _) {
          if (!authProvider.isAuthenticated) {
            return const Center(child: Text('Veuillez vous connecter'));
          }

          Future<void> reload() async {
            if (authProvider.provider != null) {
              await appointmentProvider.loadAppointments(
                authProvider.activeSalonId ?? SalonId.none,
              );
            }
          }

          // The calendar IS the empty state (A14c §18.1, below) — so a load
          // that failed with nothing to show is the only state that replaces
          // it. It used to render the calendar too, saying « Aucun
          // rendez-vous » for a day it never read (B9.8).
          return AppAsyncView<List<Appointment>>(
            isLoading: appointmentProvider.isLoading,
            error: appointmentProvider.loadError,
            data: appointmentProvider.appointments,
            isEmpty: (d) => d.isEmpty,
            loading: const SkeletonCardList(),
            empty: _views(authProvider, appointmentProvider, const [], reload),
            onRetry: reload,
            builder: (context, appointments) =>
                _views(authProvider, appointmentProvider, appointments, reload),
          );
        },
      ),
    );
  }

  Widget _views(
    ProAuthProvider authProvider,
    ProAppointmentProvider appointmentProvider,
    List<Appointment> appointments,
    Future<void> Function() reload,
  ) {
    return TabBarView(
      controller: _mainTabController,
      children: [
        // Calendar View
        BrandRefresh(
          onRefresh: reload,
          // **No `isEmpty` branch here, and removing it is a fix** (A14c
          // §18.1). This used to replace the whole calendar with a
          // centred « Aucun rendez-vous », so a salon with nothing booked
          // — a brand-new one, or any pro on a quiet week — **could not
          // open its calendar at all**. It could not browse forward to
          // plan, and the calendar's own empty state («Aucun rendez-vous
          // pour mercredi 11 mars 2026 », which names the day) was
          // unreachable, never photographed, and effectively dead code.
          //
          // A calendar with no appointments is not an error state. It is
          // a calendar. The day list underneath already says so per day,
          // which is the more useful sentence anyway.
          child: AppointmentCalendarView(appointments: appointments),
        ),
        // List View
        Column(
          children: [
            TabBar(
              controller: _listTabController,
              onTap: _loadAppointmentsForListTab,
              // §13.3's width twin — the same bar as `earnings_screen`,
              // and the same silent fade: « Aujourd’hui » needs 72.2dp and
              // gets 58.0 at 360. See that file for the full argument for
              // `center` over the M3 default.
              //
              // **This one lives inside a `TabBarView` page**, so making it
              // scrollable is a gesture-arena change as well as a layout
              // one: a horizontal drag on the strip now scrolls the strip
              // instead of paging back to « Calendrier ». That is what
              // scrollable tabs are, and it is the standard trade.
              isScrollable: true,
              tabAlignment: TabAlignment.center,
              tabs: const [
                Tab(text: 'Aujourd’hui'),
                Tab(text: 'À venir'),
                Tab(text: 'En attente'),
                Tab(text: 'Tous'),
              ],
            ),
            Expanded(
              child: BrandRefresh(
                onRefresh: () async {
                  _loadAppointmentsForListTab(_listTabController.index);
                },
                // The house EmptyState, in a list (B7.4): something
                // to pull, so « tirer pour actualiser » works on an
                // empty day too, and `fabClearance` at the end of both.
                child: appointments.isEmpty
                    ? ListView(
                        padding: const EdgeInsets.only(
                          bottom: AppTheme.fabClearance,
                        ),
                        children: const [
                          EmptyState(
                            icon: Icons.event_busy,
                            title: 'Aucun rendez-vous',
                          ),
                        ],
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(
                          AppTheme.spacingM,
                          AppTheme.spacingM,
                          AppTheme.spacingM,
                          AppTheme.fabClearance,
                        ),
                        itemCount: appointments.length,
                        itemBuilder: (context, index) {
                          final appointment = appointments[index];
                          return ProBookingCard(
                            booking: appointment,
                            title: Formatters.formatDateTime(
                              toSalonTime(
                                appointment.appointmentDate,
                                tz: authProvider.salonTimezone,
                              ),
                            ),
                            onTap: () => context.push(
                              '/pro/appointment/${appointment.id}',
                            ),
                          );
                        },
                      ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
