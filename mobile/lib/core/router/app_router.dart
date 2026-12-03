import 'package:go_router/go_router.dart';

import '../../screens/appointments/appointment_detail_screen.dart';
import '../../screens/appointments/my_bookings_screen.dart';
import '../../screens/auth/login_screen.dart';
import '../../screens/booking/booking_confirmation_screen.dart';
import '../../screens/booking/booking_hub_screen.dart';
import '../../screens/home/home_screen.dart';
import '../../screens/map/map_screen.dart';
import '../../screens/missing/missing_page_screen.dart';
import '../../screens/notifications/notifications_screen.dart';
import '../../screens/profile/about_screen.dart';
import '../../screens/profile/data_export_screen.dart';
import '../../screens/profile/edit_profile_screen.dart';
import '../../screens/profile/email_change_screen.dart';
import '../../screens/profile/notification_preferences_screen.dart';
import '../../screens/profile/profile_screen.dart';
import '../../screens/providers/provider_detail_screen.dart';
import '../../screens/providers/provider_list_screen.dart';
import '../../screens/providers/salon_reviews_screen.dart';
import '../../screens/splash/splash_screen.dart';
import '../auth/open_sign_in.dart';
import '../utils/booking_error_cta.dart';
import '../utils/salon_id.dart';
import 'missing_page.dart';

class AppRouter {
  /// The app's router. Tests that need one of their own ask [build].
  static final GoRouter router = build();

  static GoRouter build() => GoRouter(
    initialLocation: '/splash',
    onException: openMissingPage,
    routes: [
      GoRoute(
        path: '/splash',
        name: 'splash',
        builder: (context, state) => const SplashScreen(),
      ),
      // Auth overhaul (docs/design/app-auth-social.md): Google + email OTP
      // (+ flag-hidden Apple). The phone-OTP screens are dormant (unrouted),
      // kept for the Termii-era phone verification reuse.
      GoRoute(
        path: '/login',
        name: 'login',
        builder: (context, state) {
          // consumer-signin-push.md §2.1: opened by `openSignIn` (pushed,
          // over the screen the person is on). `returnTo` serves only a
          // sign-in with nothing beneath it.
          final q = state.uri.queryParameters;
          return LoginScreen(
            returnTo: q['returnTo'],
            reason: SignInReason.fromKey(q['reason']),
          );
        },
      ),
      GoRoute(
        path: '/home',
        name: 'home',
        builder: (context, state) => const HomeScreen(),
      ),
      GoRoute(
        path: '/providers',
        name: 'providers',
        // `?category=nails` from a home chip, `?focus=search` from the
        // home's « Rechercher un salon… » (consumer-search.md §5). The screen
        // ignores a category outside the taxonomy.
        builder: (context, state) {
          final q = state.uri.queryParameters;
          return ProviderListScreen(
            category: q['category'],
            focusSearch: q['focus'] == 'search',
          );
        },
      ),
      GoRoute(
        path: '/provider/:id',
        name: 'provider-detail',
        builder: (context, state) {
          final id = SalonId(state.pathParameters['id']!);
          return ProviderDetailScreen(providerId: id);
        },
        routes: [
          // Every review of the salon (salon-team-and-reviews.md §2.5), pushed
          // from the salon page's « Voir les N avis ». Not in MyWeli Pro's
          // router: the « Aperçu » never shows that button (§2.3).
          GoRoute(
            path: 'avis',
            name: 'provider-reviews',
            builder: (context, state) => SalonReviewsScreen(
              providerId: SalonId(state.pathParameters['id']!),
            ),
          ),
        ],
      ),
      GoRoute(
        path: '/booking',
        name: 'booking-hub',
        builder: (context, state) {
          final providerId = SalonId(state.uri.queryParameters['providerId']!);
          final serviceIdsParam = state.uri.queryParameters['serviceIds'];
          final initialServiceIds =
              serviceIdsParam == null || serviceIdsParam.isEmpty
              ? const <String>[]
              : serviceIdsParam.split(',');
          return BookingHubScreen(
            providerId: providerId,
            initialServiceIds: initialServiceIds,
            initialArtistId: state.uri.queryParameters['artistId'],
          );
        },
      ),
      GoRoute(
        path: '/booking/confirm',
        name: 'booking-confirmation',
        builder: (context, state) {
          final providerId = SalonId(state.uri.queryParameters['providerId']!);
          final serviceIds = state.uri.queryParameters['serviceIds']!.split(
            ',',
          );
          final dateTime = DateTime.parse(
            state.uri.queryParameters['dateTime']!,
          );
          final artistId = state.uri.queryParameters['artistId'];
          final lengthVariant = state.uri.queryParameters['lengthVariant'];
          return BookingConfirmationScreen(
            providerId: providerId,
            serviceIds: serviceIds,
            appointmentDateTime: dateTime,
            artistId: artistId,
            lengthVariant: lengthVariant,
          );
        },
      ),
      GoRoute(
        path: '/bookings',
        name: 'bookings',
        builder: (context, state) => const MyBookingsScreen(),
      ),
      GoRoute(
        path: '/appointment/:id',
        name: 'appointment-detail',
        builder: (context, state) {
          final id = state.pathParameters['id']!;
          return AppointmentDetailScreen(appointmentId: id);
        },
      ),
      GoRoute(
        path: '/profile',
        name: 'profile',
        builder: (context, state) => const ProfileScreen(),
        routes: [
          GoRoute(
            path: 'edit',
            name: 'profile-edit',
            builder: (context, state) => const EditProfileScreen(),
            routes: [
              // B16.3b — account-email-change.md §5.4. `?verifier=1`:
              // « Vérifier », the account's own unproven address.
              GoRoute(
                path: 'email',
                name: 'profile-edit-email',
                builder: (context, state) => EmailChangeScreen(
                  verifyCurrent: state.uri.queryParameters['verifier'] == '1',
                ),
              ),
            ],
          ),
          GoRoute(
            path: 'data',
            name: 'profile-data',
            builder: (context, state) => const DataExportScreen(),
          ),
          GoRoute(
            path: 'notifications',
            name: 'profile-notifications',
            builder: (context, state) => const NotificationPreferencesScreen(),
          ),
        ],
      ),
      GoRoute(
        path: '/notifications',
        name: 'notifications',
        builder: (context, state) => const NotificationsScreen(),
      ),
      // L1 — top-level, NOT a `/profile` child. A store reviewer is never
      // signed in, and a path that reads as account-scoped invites someone to
      // gate it later; this one carries no auth connotation, deep-links
      // cleanly, and lets the flat pro router register the identical route to
      // the identical screen.
      GoRoute(
        path: '/a-propos',
        name: 'about',
        builder: (context, state) => const AboutScreen(),
      ),
      // A path the app does not have ([openMissingPage]).
      GoRoute(
        path: kMissingPagePath,
        name: 'missing',
        builder: (context, state) => MissingPageScreen(
          actionText: kDiscoverSalonsCta.label,
          onAction: () => context.go(kDiscoverSalonsCta.href),
        ),
      ),
      // **Named for what it builds.** This was `path: '/favorites'` building
      // `MapScreen`, which is PRD FR-FAV-001's « favorites map view » — correct
      // behaviour under a name that flatly contradicted it. Every reader met a
      // « Carte » tab pushing `/favorites` and reported a routing bug; the
      // behaviour was right and the name was the lie.
      GoRoute(
        path: '/carte',
        name: 'carte',
        builder: (context, state) {
          final focusProviderId =
              switch (state.uri.queryParameters['providerId']) {
                final String id when id.isNotEmpty => SalonId(id),
                _ => null,
              };
          return MapScreen(focusProviderId: focusProviderId);
        },
      ),
    ],
  );
}
