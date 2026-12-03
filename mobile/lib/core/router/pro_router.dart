import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../models/revenue_analytics.dart';
import '../../providers/pro_auth_provider.dart';
import '../../screens/missing/missing_page_screen.dart';
import '../../screens/profile/about_screen.dart';
import '../../screens/provider/appointments/appointment_list_screen.dart';
import '../../screens/provider/appointments/pro_appointment_detail_screen.dart';
import '../../screens/provider/appointments/pro_manual_booking_screen.dart';
import '../../screens/provider/artists/artist_form_screen.dart';
import '../../screens/provider/artists/artist_list_screen.dart';
import '../../screens/provider/auth/pro_login_screen.dart';
import '../../screens/provider/auth/pro_splash_screen.dart';
import '../../screens/provider/availability/availability_screen.dart';
import '../../screens/provider/clients/client_detail_screen.dart';
import '../../screens/provider/clients/client_list_screen.dart';
import '../../screens/provider/dashboard/dashboard_screen.dart';
import '../../screens/provider/earnings/revenue_detail_screen.dart';
import '../../screens/provider/earnings/revenue_ledger_screen.dart';
import '../../screens/provider/earnings/revenue_screen.dart';
import '../../screens/provider/journal/pro_journal_screen.dart';
import '../../screens/provider/notifications/pro_notifications_screen.dart';
import '../../screens/provider/onboarding/pro_kyc_screen.dart';
import '../../screens/provider/onboarding/pro_onboarding_screen.dart';
import '../../screens/provider/photos/pro_before_after_screen.dart';
import '../../screens/provider/photos/pro_photos_screen.dart';
import '../../screens/provider/profile/pro_data_export_screen.dart';
import '../../screens/provider/profile/pro_profile_screen.dart';
import '../../screens/provider/profile/pro_salon_profile_screen.dart';
import '../../screens/provider/reviews/reviews_screen.dart';
import '../../screens/provider/salon_preview_screen.dart';
import '../../screens/provider/services/service_form_screen.dart';
import '../../screens/provider/services/service_list_screen.dart';
import '../../screens/provider/settings/deposit_settings_screen.dart';
import '../../screens/provider/staff/staff_home_screen.dart';
import '../../screens/provider/subscription/pro_subscription_screen.dart';
import '../../screens/provider/team/pro_invitations_screen.dart';
import '../../screens/provider/team/team_screen.dart';
import '../pro_app_extensions.dart';
import '../utils/salon_id.dart';
import 'missing_page.dart';
import 'pro_landing.dart';

class ProRouter {
  /// The screens that hand over with a `go` — the splash, and sign-in
  /// after a login. A page pushed above one of them is replaced by that `go`,
  /// so a buffered notification tap waits until the router has left them
  /// (`landedPushHandler`, docs/design/pro-open-animation.md §2.6). There is
  /// no sign-up screen on iOS: salons sign up on the web there (App Store
  /// 3.1.1, docs/design/pro-app-login-only.md). Android's (B0.17,
  /// pro-android-signup.md §5.4) is always PUSHED above `/pro/login`, so the
  /// router reports `/pro/login` while it is open: it needs no entry here.
  static const Set<String> launchPaths = {'/pro/splash', '/pro/login'};

  /// MyWeli's notice on [salon] (B0.18 — `/pro/onboarding?salon={id}`, the
  /// push's and the feed row's route): « Configuration » switches to the
  /// salon itself, once, checks the answer and, when the switch does not
  /// happen, goes to « Accueil » with the salon picker's sentence (decision
  /// 136 item 3). A tapped push opens it as it came (`proPushHandler`,
  /// main_pro.dart) — switching first, as for a booking, would drop that
  /// sentence. Only when the route's `?salon=` IS the push's salon.
  static bool switchesSalonItself(String route, SalonId salon) {
    final uri = Uri.tryParse(route);
    return uri != null &&
        uri.path == '/pro/onboarding' &&
        uri.queryParameters['salon'] == salon.value;
  }

  /// The app's router: the one [install] put in place, or — when nothing
  /// was installed (every test) — [build]`(null)`, today's routes.
  ///
  /// Read by the app root, the salon gate, the push handler and
  /// `ProAuthProvider`; the first read fixes it (docs/design/
  /// pro-android-signup.md §5.2).
  static GoRouter get router => _router ??= build(null);
  static GoRouter? _router;

  /// **Production only** — `runProApp`, before anything reads [router]: the
  /// router with [extensions]' routes (Android's `/pro/register`, B0.17 PR B),
  /// or today's when there are none (iOS).
  ///
  /// Refuses once [router] has been read or installed. A reader holding the
  /// router without the extensions' routes would push paths that do not
  /// exist; this fails at startup instead, where the zone reports it.
  /// Tests never call it: they use [build].
  static void install(ProAppExtensions? extensions) {
    if (_router != null) {
      throw StateError(
        'ProRouter.install after ProRouter.router was read: the reader holds '
        'a router without the extensions (pro-android-signup.md §5.2)',
      );
    }
    _router = build(extensions);
  }

  /// A new router: every route the Pro app has, then [extensions]' routes.
  /// Pure — it never touches [router] — so tests build the Android shape
  /// without installing it.
  static GoRouter build(ProAppExtensions? extensions) => GoRouter(
    initialLocation: '/pro/splash',
    onException: openMissingPage,
    routes: [
      GoRoute(
        path: '/pro/splash',
        name: 'pro-splash',
        builder: (context, state) => const ProSplashScreen(),
      ),
      GoRoute(
        path: '/pro/login',
        name: 'pro-login',
        builder: (context, state) {
          final returnTo = state.uri.queryParameters['returnTo'];
          return ProLoginScreen(returnTo: returnTo);
        },
      ),
      // No phone sign-in for Pros: it was removed (B8.5) — it opened with
      // the clients' AUTH_METHODS switch and took the first account carrying
      // a number that is no longer unique. Rebuilt on purpose when SMS
      // returns (docs/design/product-questions-batch8.md §2.5).
      // The Collaborateur shell (access R4b): Journée · Calendrier · Profil.
      GoRoute(
        path: '/pro/staff',
        name: 'pro-staff',
        builder: (context, state) => const StaffHomeScreen(),
      ),
      GoRoute(
        path: '/pro/dashboard',
        name: 'pro-dashboard',
        builder: (context, state) => const DashboardScreen(),
      ),
      // The salon's notification centre — the provider-directed events
      // (docs/design/push-notifications-fcm.md §10). Opened by the dashboard
      // bell and by a tapped push.
      GoRoute(
        path: '/pro/notifications',
        name: 'pro-notifications',
        builder: (context, state) => const ProNotificationsScreen(),
      ),
      GoRoute(
        path: '/pro/clients',
        name: 'pro-clients',
        builder: (context, state) => const ClientListScreen(),
      ),
      GoRoute(
        path: '/pro/clients/:id',
        name: 'pro-client-detail',
        builder: (context, state) =>
            ClientDetailScreen(clientId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/pro/journal',
        name: 'pro-journal',
        builder: (context, state) => const ProJournalScreen(),
      ),
      GoRoute(
        path: '/pro/appointments',
        name: 'pro-appointments',
        builder: (context, state) => const AppointmentListScreen(),
      ),
      GoRoute(
        // Registered before ':id' so "new" isn't matched as an appointment id.
        path: '/pro/appointment/new',
        name: 'pro-appointment-new',
        builder: (context, state) {
          // Prefill from the client card (module clients C1c).
          final extra = state.extra as Map<String, dynamic>?;
          final dt = extra?['dateTime'] as String?;
          return ProManualBookingScreen(
            initialClientName: extra?['clientName'] as String?,
            initialClientPhone: extra?['clientPhone'] as String?,
            initialDateTime: dt == null ? null : DateTime.tryParse(dt),
            initialArtistId: extra?['artistId'] as String?,
          );
        },
      ),
      GoRoute(
        path: '/pro/appointment/:id',
        name: 'pro-appointment-detail',
        builder: (context, state) {
          final id = state.pathParameters['id']!;
          // `?salon=` — a salon notification (push OR feed row) may belong to
          // another of the account's salons; the screen switches to it before
          // loading (R6). See docs/design/push-notifications-fcm.md §10.
          final salonId = switch (state.uri.queryParameters['salon']) {
            final String id when id.isNotEmpty => SalonId(id),
            _ => null,
          };
          return ProAppointmentDetailScreen(
            appointmentId: id,
            salonId: salonId,
          );
        },
      ),
      GoRoute(
        path: '/pro/services',
        name: 'pro-services',
        builder: (context, state) => const ServiceListScreen(),
      ),
      GoRoute(
        path: '/pro/service/new',
        name: 'pro-service-new',
        builder: (context, state) => const ServiceFormScreen(),
      ),
      GoRoute(
        path: '/pro/service/:id/edit',
        name: 'pro-service-edit',
        builder: (context, state) {
          final id = state.pathParameters['id']!;
          return ServiceFormScreen(serviceId: id);
        },
      ),
      GoRoute(
        path: '/pro/artists',
        name: 'pro-artists',
        builder: (context, state) => const ArtistListScreen(),
      ),
      GoRoute(
        path: '/pro/artist/new',
        name: 'pro-artist-new',
        builder: (context, state) => const ArtistFormScreen(),
      ),
      GoRoute(
        path: '/pro/artist/:id/edit',
        name: 'pro-artist-edit',
        builder: (context, state) {
          final id = state.pathParameters['id']!;
          return ArtistFormScreen(artistId: id);
        },
      ),
      GoRoute(
        path: '/pro/availability',
        name: 'pro-availability',
        builder: (context, state) => const AvailabilityScreen(),
      ),
      GoRoute(
        path: '/pro/profile',
        name: 'pro-profile',
        builder: (context, state) => const ProProfileScreen(),
      ),
      GoRoute(
        path: '/pro/salon-profile',
        name: 'pro-salon-profile',
        builder: (context, state) => const ProSalonProfileScreen(),
      ),
      GoRoute(
        path: '/pro/deposit-settings',
        name: 'pro-deposit-settings',
        builder: (context, state) {
          final providerId =
              context.read<ProAuthProvider>().activeSalonId ?? SalonId.none;
          return DepositSettingsScreen(providerId: providerId);
        },
      ),
      GoRoute(
        path: '/pro/subscription',
        name: 'pro-subscription',
        builder: (context, state) => const ProSubscriptionScreen(),
      ),
      // Team access R3 (docs/design/team-access-r3-app.md).
      GoRoute(
        path: '/pro/team',
        name: 'pro-team',
        builder: (context, state) => const TeamScreen(),
      ),
      GoRoute(
        path: '/pro/invitations',
        name: 'pro-invitations',
        builder: (context, state) => const ProInvitationsScreen(),
      ),
      GoRoute(
        path: '/pro/verification',
        name: 'pro-verification',
        builder: (context, state) => const ProKycScreen(),
      ),
      GoRoute(
        path: '/pro/apercu',
        name: 'pro-apercu',
        // Owner preview of the public listing (pro-salon-lifecycle B5).
        // `SalonPreviewScreen` resolves the salon from the TOKEN — it used to
        // read `activeSalonId` and hand it to the public route, which also
        // meant `?? ''` quietly requested `/providers/` (the list endpoint)
        // whenever no salon was active.
        builder: (context, state) => const SalonPreviewScreen(),
      ),
      GoRoute(
        path: '/pro/onboarding',
        name: 'pro-onboarding',
        // `?salon=` — MyWeli's decision on a salon (B0.18 — salon-go-live-
        // approval §5.2, §6.2: the push and the feed row both carry
        // `/pro/onboarding?salon={id}`) may be about another of the
        // account's salons; the screen switches to it ONCE before loading.
        builder: (context, state) {
          final salonId = switch (state.uri.queryParameters['salon']) {
            final String id when id.isNotEmpty => SalonId(id),
            _ => null,
          };
          return ProOnboardingScreen(salonId: salonId);
        },
      ),
      GoRoute(
        path: '/pro/earnings',
        name: 'pro-earnings',
        // « Revenus » (docs/design/pro-revenue-analytics.md §4.1): the path
        // is kept, no deep link breaks; the period rides in the query.
        builder: (context, state) =>
            RevenueScreen(routeQuery: state.uri.queryParameters),
      ),
      GoRoute(
        path: '/pro/earnings/collaborateur/:artistId',
        name: 'pro-earnings-artist',
        builder: (context, state) => RevenueDetailScreen(
          axis: RevenueAxis.artist,
          rowKey: state.pathParameters['artistId']!,
          routeQuery: state.uri.queryParameters,
        ),
      ),
      GoRoute(
        path: '/pro/earnings/prestation/:serviceId',
        name: 'pro-earnings-service',
        builder: (context, state) => RevenueDetailScreen(
          axis: RevenueAxis.service,
          rowKey: state.pathParameters['serviceId']!,
          routeQuery: state.uri.queryParameters,
        ),
      ),
      GoRoute(
        path: '/pro/earnings/canal/:channel',
        name: 'pro-earnings-channel',
        builder: (context, state) => RevenueDetailScreen(
          axis: RevenueAxis.channel,
          rowKey: state.pathParameters['channel']!,
          routeQuery: state.uri.queryParameters,
        ),
      ),
      GoRoute(
        path: '/pro/earnings/rendez-vous',
        name: 'pro-earnings-ledger',
        builder: (context, state) =>
            RevenueLedgerScreen(routeQuery: state.uri.queryParameters),
      ),
      GoRoute(
        path: '/pro/data-export',
        name: 'pro-data-export',
        builder: (context, state) => const ProDataExportScreen(),
      ),
      // L1 — the SAME screen the consumer app registers at the same path. One
      // legal surface, two apps, no capability gate: legal is not a permission.
      GoRoute(
        path: '/a-propos',
        name: 'pro-about',
        builder: (context, state) => const AboutScreen(),
      ),
      // A path the app does not have ([openMissingPage]) — the client app's page
      // at the same path, with Pro's way out: each person's own « Accueil », the
      // sign-in when nobody is in.
      GoRoute(
        path: kMissingPagePath,
        name: 'pro-missing',
        builder: (context, state) => MissingPageScreen(
          actionText: 'Retour à l’accueil',
          onAction: () {
            final auth = context.read<ProAuthProvider>();
            context.go(
              auth.isAuthenticated ? proLandingRoute(auth, null) : '/pro/login',
            );
          },
        ),
      ),
      GoRoute(
        path: '/pro/photos',
        name: 'pro-photos',
        builder: (context, state) => const ProPhotosScreen(),
      ),
      GoRoute(
        path: '/pro/before-after',
        name: 'pro-before-after',
        builder: (context, state) => const ProBeforeAfterScreen(),
      ),
      GoRoute(
        path: '/pro/reviews',
        name: 'pro-reviews',
        builder: (context, state) => const ReviewsScreen(),
      ),
      // Android's, after every shared one (B0.17; none on iOS).
      ...?extensions?.routes,
    ],
  );
}
