import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import 'package:provider/single_child_widget.dart';

import 'core/a11y/reduce_motion.dart';
import 'core/access/account_scope.dart';
import 'core/access/pro_salon_scope.dart';
import 'core/config/build_config_guard.dart';
import 'core/di/dependency_injection.dart';
import 'core/net/app_http_transport.dart';
import 'core/observability/error_reporting.dart';
import 'core/pro_app_extensions.dart';
import 'core/push/firebase_bootstrap.dart';
import 'core/push/landed_push_handler.dart';
import 'core/push/push_message_handler.dart';
import 'core/router/pro_router.dart';
import 'core/theme/app_theme.dart';
import 'core/utils/app_locale.dart';
import 'core/utils/logger.dart';
import 'core/utils/salon_time.dart';
import 'core/version/client_version_gate.dart';
import 'providers/locality_provider.dart';
import 'providers/notifications_provider.dart';
import 'providers/pro_appointment_provider.dart';
import 'providers/pro_artist_provider.dart';
import 'providers/pro_auth_provider.dart';
import 'providers/pro_availability_provider.dart';
import 'providers/pro_before_after_provider.dart';
import 'providers/pro_clients_provider.dart';
import 'providers/pro_dashboard_provider.dart';
import 'providers/pro_deposit_settings_provider.dart';
import 'providers/pro_gallery_provider.dart';
import 'providers/pro_journal_provider.dart';
import 'providers/pro_kyc_provider.dart';
import 'providers/pro_onboarding_provider.dart';
import 'providers/pro_revenue_provider.dart';
import 'providers/pro_reviews_provider.dart';
import 'providers/pro_salon_profile_provider.dart';
import 'providers/pro_service_provider.dart';
import 'providers/pro_subscription_provider.dart';
import 'providers/pro_team_provider.dart';
import 'providers/provider_provider.dart';
import 'screens/update/update_required_app.dart';
import 'services/push/fcm_message_bridge.dart';
import 'widgets/common/content_width_cap.dart';
import 'widgets/common/default_status_bar_style.dart';
import 'widgets/provider/pro_salon_gate.dart';

/// The iOS Pro app — and the whole Pro app's wiring, which the Android entry
/// (`main_pro_android.dart`) runs too, with its extensions.
void main() => runProApp();

/// The Pro app, as both entries start it (docs/design/pro-android-signup.md
/// §5.1): iOS with no [extensions] — today's app exactly — and Android with
/// what lives behind the fence in `lib/screens/provider/android/`, which this
/// file never imports (`pro_android_fence_test.dart`), so none of it reaches
/// the iOS binary.
void runProApp({ProAppExtensions? extensions}) {
  // Run inside a guarded zone so framework errors and uncaught async errors
  // both funnel through AppLogger (the single seam a crash reporter plugs into).
  //
  // And inside `runWithClient`: a package that builds its own `http.Client()`
  // gets the app's shared one too. Only the backstop — every service, the
  // image cache and the map are handed the client explicitly, since Flutter
  // does not promise which zone a callback runs in
  // (docs/design/android-http3-transport.md §4.1).
  runZonedGuarded(
    () => http.runWithClient(() async {
      WidgetsFlutterBinding.ensureInitialized();
      // The router with this app's routes, BEFORE anything reads it —
      // `ProAuthProvider`, `_startPush` and the app root all do; a read first
      // makes this throw (ProRouter.install).
      ProRouter.install(extensions);
      // Refuse a release build compiled without the backend defines, BEFORE any
      // startup work — it would otherwise run on mocks and look healthy
      // (docs/design/infra-staging.md §1.3).
      final misconfigured = misconfiguredBuildScreen();
      if (misconfigured != null) {
        runApp(misconfigured);
        return;
      }

      // The version gate, kicked off HERE and awaited just before `runApp`.
      // Not awaited now: it runs concurrently with the init below, so the added
      // wall clock is `max(0, deadline - elapsed_init)` — usually zero.
      // docs/design/client-version-gate.md §7.
      // Mock/demo builds never talk to a backend, so asking would only cost a
      // failed request on every launch. The gate itself no longer makes this
      // decision — it was untestable when it did.
      final versionGate = ClientVersionGate.enabledForThisBuild
          ? ClientVersionGate(client: AppHttpTransport.client).check()
          : Future.value(kClientVersionAllowed);

      // Error reporting BEFORE anything that can fail, so a failure during
      // startup is itself reported. Inert without --dart-define=SENTRY_DSN, and
      // it never throws (core/observability/error_reporting.dart).
      await initErrorReporting();
      FlutterError.onError = (details) {
        FlutterError.presentError(details);
        AppLogger.error(
          'FlutterError: ${details.exceptionAsString()}',
          error: details.exception,
          stackTrace: details.stack,
        );
      };
      // A9: CLDR data + `Intl.defaultLocale`, in that order. The delegates do
      // NOT reach `intl` — see core/utils/app_locale.dart.
      await initAppFormatting();
      // Multi-pays MP2: load the tz database once — salon times
      // render in each salon's own timezone (salon_time.dart).
      initSalonTime();
      // Push (FR-NOTIF-001): must precede DI — the wiring builds the FCM
      // adapter and PushRegistration subscribes to its token stream.
      final pushReady = await initFirebaseForPush();
      setupDependencyInjection();

      // Hoisted: the push handler gates on the session, replays a cold-start
      // tap once it lands, and switches salon before opening a booking.
      final proAuth = ProAuthProvider();
      if (pushReady) await _startPush(proAuth);

      // The verdict lands BEFORE the first frame — so the block is decided
      // before the router exists, before DI-owned providers mount, and before a
      // tapped notification has a router to `push` onto. `runApp` + return is
      // the only genuinely inescapable shape here (the misconfigured-build
      // guard above uses it for the same reason).
      final version = await versionGate;
      // Published for the nudge surfaces; see the holder's doc.
      clientVersionResult = version;
      if (version.verdict == ClientVersionVerdict.updateRequired) {
        runApp(UpdateRequiredApp(updateUrl: version.updateUrl, isPro: true));
        return;
      }

      runApp(MyweliProApp(auth: proAuth, loginExtras: extensions?.login));
    }, () => AppHttpTransport.client),
    (error, stack) =>
        AppLogger.error('Uncaught zone error', error: error, stackTrace: stack),
  );
}

/// Tapped notifications → the pro router. A salon push carries its
/// `providerId` (and the feed row its `?salon=`), so a multi-salon owner who
/// is signed in on ANOTHER salon switches first — `switchSalon` also resets
/// every salon-scoped provider (R6). A refused switch (revoked, unknown)
/// lands on the dashboard rather than a booking the active scope can't load.
/// MyWeli's notice on a salon (B0.18) is the exception: « Configuration »
/// switches itself and says why a switch did not happen
/// (`ProRouter.switchesSalonItself`).
///
/// A tap that launched the app replays once signed in AND past the splash /
/// sign-in screens — replayed any earlier, their `go` replaced it
/// (`landedPushHandler`, docs/design/pro-open-animation.md §2.6).
///
/// « Signed in » excludes the rejoin gate: it keeps a session with no salon
/// behind it, where the tap's salon switch is refused. A tap held there
/// replays once the person has joined a salon (pro-rejoin-gate.md S10).
Future<void> _startPush(ProAuthProvider auth) async {
  final handler = proPushHandler(auth, router: ProRouter.router);
  await FcmMessageBridge(handler).init();
}

/// The Pro app's push handler, as [_startPush] wires it. A function rather
/// than inline so the tests drive the exact wiring the app runs
/// (test/widget/pro_onboarding_screen_test.dart), as [proAppProviders].
PushMessageHandler proPushHandler(
  ProAuthProvider auth, {
  required GoRouter router,
}) => landedPushHandler(
  router: router,
  session: auth,
  isSignedIn: () => auth.isAuthenticated && !auth.rejoinPending,
  launchPaths: ProRouter.launchPaths,
  allowedRoutePrefixes: kProRoutePrefixes,
  ensureSalon: auth.switchSalon, // returns true immediately when already there
  account: () => auth.provider?.id,
  salonSwitchFallbackRoute: '/pro/dashboard',
  // MyWeli's notice switches on its own screen, which says why a switch
  // did not happen (B0.18 decision 136 item 3) — as the feed row.
  routeSwitchesSalon: ProRouter.switchesSalonItself,
);

/// The Pro app's stores, above every route and alive for the whole app.
/// A function rather than a list inline in [MyweliProApp] so the tests mount
/// the exact wiring the app runs (test/widget/pro_account_switch_test.dart).
///
/// [loginExtras] is the sign-in's block (Android, B0.17): provided only when
/// there is one, so the iOS app's tree is exactly today's — the sign-in reads
/// it as `ProLoginExtras?`, which is null without a provider.
List<SingleChildWidget> proAppProviders(
  ProAuthProvider auth, {
  ProLoginExtras? loginExtras,
}) => [
  ChangeNotifierProvider.value(value: auth),
  if (loginExtras case final extras?)
    Provider<ProLoginExtras?>.value(value: extras),
  // Consumer listing data — read-only, powers « Aperçu de ma page »
  // (docs/design/pro-salon-lifecycle.md B5).
  ChangeNotifierProvider(create: (_) => ProviderProvider()),
  ChangeNotifierProvider(create: (_) => LocalityProvider()),
  // The salon's notification feed (the bell). ACCOUNT-scoped, not
  // salon-scoped: /me/notifications is keyed by the token subject, so a
  // multi-salon owner sees one merged feed and a switch must not reset
  // it — hence AccountScope, not ProSalonScope: another ACCOUNT empties it
  // (docs/design/pro-account-scope.md §2.1).
  ChangeNotifierProvider(
    create: (_) => AccountScope.track(
      NotificationsProvider(service: serviceLocator.proNotificationService),
    ),
  ),
  ChangeNotifierProvider(
    create: (_) => ProSalonScope.track(ProDashboardProvider()),
  ),
  ChangeNotifierProvider(
    create: (_) => ProSalonScope.track(ProAppointmentProvider()),
  ),
  ChangeNotifierProvider(
    create: (_) => ProSalonScope.track(ProServiceProvider()),
  ),
  ChangeNotifierProvider(
    create: (_) => ProSalonScope.track(ProArtistProvider()),
  ),
  ChangeNotifierProvider(
    create: (_) => ProSalonScope.track(ProClientsProvider()),
  ),
  ChangeNotifierProvider(
    create: (_) => ProSalonScope.track(ProJournalProvider()),
  ),
  ChangeNotifierProvider(
    create: (_) => ProSalonScope.track(ProAvailabilityProvider()),
  ),
  ChangeNotifierProvider(
    create: (_) => ProSalonScope.track(ProRevenueProvider()),
  ),
  ChangeNotifierProvider(
    create: (_) => ProSalonScope.track(ProReviewsProvider()),
  ),
  ChangeNotifierProvider(
    create: (_) => ProSalonScope.track(ProSalonProfileProvider()),
  ),
  ChangeNotifierProvider(
    create: (_) => ProSalonScope.track(ProDepositSettingsProvider()),
  ),
  // The account's identity documents — AccountScope, like the bell.
  ChangeNotifierProvider(create: (_) => AccountScope.track(ProKycProvider())),
  ChangeNotifierProvider(
    create: (_) => ProSalonScope.track(ProOnboardingProvider()),
  ),
  ChangeNotifierProvider(
    create: (_) => ProSalonScope.track(ProGalleryProvider()),
  ),
  ChangeNotifierProvider(
    create: (_) => ProSalonScope.track(ProBeforeAfterProvider()),
  ),
  ChangeNotifierProvider(
    create: (_) => ProSalonScope.track(ProSubscriptionProvider()),
  ),
  ChangeNotifierProvider(create: (_) => ProSalonScope.track(ProTeamProvider())),
];

class MyweliProApp extends StatelessWidget {
  const MyweliProApp({super.key, required this.auth, this.loginExtras});

  final ProAuthProvider auth;

  /// The sign-in's block (Android, B0.17) — see [proAppProviders].
  final ProLoginExtras? loginExtras;

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: proAppProviders(auth, loginExtras: loginExtras),
      // Above MaterialApp so the whole tree rebuilds when iOS Reduce Motion is
      // toggled mid-session — nothing in the framework reads that flag (§9, A8).
      child: ReduceMotionObserver(
        child: MaterialApp.router(
          // A9/§17 — French everywhere, including the strings we did not write.
          // **`delegates` (plural), not `delegate`.** `MaterialApp` always
          // appends `DefaultCupertinoLocalizations.delegate`
          // (`material/app.dart:931`), which supports only `en`; the singular
          // Material+Widgets pairing leaves Cupertino unsupported for `fr`, and
          // `_debugCheckLocalizations` turns that into a hard failure in every
          // widget test. The plural declares all three — and iOS genuinely needs
          // the Cupertino one: it is where the text-selection toolbar's
          // Couper/Copier/Coller come from.
          //
          // `Locale('fr','FR')` with the COUNTRY code, because
          // `basicLocaleListResolution` matches at the language rung and would
          // otherwise resolve to a country-less `Locale('fr')`.
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          supportedLocales: const [Locale('fr', 'FR')],
          title: 'MyWeli Pro',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          // §10's content cap. Above the Router and below ScaffoldMessenger,
          // so no screen has to know it exists — and below 720 it is the
          // identity, which is every phone this ships to. See
          // ContentWidthCap: `main_admin.dart` deliberately does NOT install
          // it, and a source pin holds that.
          //
          // Outside it, the status bar's default for screens without an
          // AppBar — or a cover's light icons outlive the cover after back
          // (DefaultStatusBarStyle; salon-cover-photo.md §2.1).
          //
          // Inside both, no Pro page renders on a salon the app does not know
          // (ProSalonGate; docs/design/pro-app-salon-not-loaded.md) — above
          // the Router, so a tapped notification's page waits like the rest.
          builder: (context, child) => DefaultStatusBarStyle(
            child: ContentWidthCap(
              child: ProSalonGate(
                router: ProRouter.router,
                child: child ?? const SizedBox.shrink(),
              ),
            ),
          ),
          routerConfig: ProRouter.router,
        ),
      ),
    );
  }
}
