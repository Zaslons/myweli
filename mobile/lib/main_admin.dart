import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

import 'core/a11y/reduce_motion.dart';
import 'core/config/build_config_guard.dart';
import 'core/observability/error_reporting.dart';
import 'core/router/admin_router.dart';
import 'core/theme/app_theme.dart';
import 'core/utils/app_locale.dart';
import 'core/utils/logger.dart';
import 'core/utils/salon_time.dart';
import 'providers/admin/admin_audit_provider.dart';
import 'providers/admin/admin_auth_provider.dart';
import 'providers/admin/admin_client_version_provider.dart';
import 'providers/admin/admin_dashboard_provider.dart';
import 'providers/admin/admin_dispute_detail_provider.dart';
import 'providers/admin/admin_disputes_provider.dart';
import 'providers/admin/admin_kyc_provider.dart';
import 'providers/admin/admin_moderation_provider.dart';
import 'providers/admin/admin_provider_detail_provider.dart';
import 'providers/admin/admin_providers_provider.dart';
import 'providers/admin/admin_salon_validation_count_provider.dart';
import 'providers/admin/admin_salon_validation_detail_provider.dart';
import 'providers/admin/admin_salon_validations_provider.dart';
import 'providers/admin/admin_user_detail_provider.dart';
import 'providers/admin/admin_users_provider.dart';
import 'screens/admin/widgets/admin_session_watch.dart';

/// Myweli admin/ops console — a 3rd Flutter (Web) entrypoint, behind admin
/// login. Design: docs/design/admin-console-ui.md.
void main() {
  runZonedGuarded(
    () async {
      WidgetsFlutterBinding.ensureInitialized();
      // Refuse a release build compiled without the backend defines, BEFORE any
      // startup work — it would otherwise run on mocks and look healthy
      // (docs/design/infra-staging.md §1.3).
      final misconfigured = misconfiguredBuildScreen();
      if (misconfigured != null) {
        runApp(misconfigured);
        return;
      }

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
      runApp(const MyweliAdminApp());
    },
    (error, stack) =>
        AppLogger.error('Uncaught zone error', error: error, stackTrace: stack),
  );
}

class MyweliAdminApp extends StatelessWidget {
  const MyweliAdminApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => AdminAuthProvider()..restore(),
      child: MultiProvider(
        providers: [
          // « Salons à valider » (B0.18 — salon-go-live-approval.md §4.1).
          // FIRST, because the providers below read it in their `create`.
          // Not lazy: it loads at sign-in (a restored session or a login),
          // which it hears from the auth provider, not at the first screen
          // that happens to read it.
          ChangeNotifierProvider(
            lazy: false,
            create: (ctx) => AdminSalonValidationCountProvider(
              auth: ctx.read<AdminAuthProvider>(),
            ),
          ),
          // `auth`: the queue's rows and a request's page hold owners'
          // addresses and phones too, and are emptied when the session ends
          // (decision 356, admin-salons-list-owner.md §6).
          ChangeNotifierProvider(
            create: (ctx) => AdminSalonValidationsProvider(
              auth: ctx.read<AdminAuthProvider>(),
            ),
          ),
          ChangeNotifierProvider(
            create: (ctx) => AdminSalonValidationDetailProvider(
              queue: ctx.read<AdminSalonValidationsProvider>(),
              count: ctx.read<AdminSalonValidationCountProvider>(),
              auth: ctx.read<AdminAuthProvider>(),
            ),
          ),
          ChangeNotifierProvider(create: (_) => AdminDashboardProvider()),
          ChangeNotifierProvider(create: (_) => AdminClientVersionProvider()),
          ChangeNotifierProvider(create: (_) => AdminKycProvider()),
          ChangeNotifierProvider(create: (_) => AdminModerationProvider()),
          // A suspension takes a pending request out of the count, a lift
          // brings it back. `auth`: the Salons list and a salon's page hold
          // owners' addresses and phones, and are emptied when the session
          // ends — « Déconnexion » or the server's word (B20.1,
          // admin-salons-list-owner.md §6).
          ChangeNotifierProvider(
            create: (ctx) => AdminProvidersProvider(
              validationCount: ctx.read<AdminSalonValidationCountProvider>(),
              auth: ctx.read<AdminAuthProvider>(),
            ),
          ),
          // `auth`: the Clients list and a client's page hold clients'
          // addresses and phones, and are emptied the same way
          // (admin-clients-page-erase.md §5.2, §6.9).
          ChangeNotifierProvider(
            create: (ctx) =>
                AdminUsersProvider(auth: ctx.read<AdminAuthProvider>()),
          ),
          ChangeNotifierProvider(
            create: (ctx) => AdminProviderDetailProvider(
              validationCount: ctx.read<AdminSalonValidationCountProvider>(),
              auth: ctx.read<AdminAuthProvider>(),
            ),
          ),
          ChangeNotifierProvider(
            create: (ctx) =>
                AdminUserDetailProvider(auth: ctx.read<AdminAuthProvider>()),
          ),
          ChangeNotifierProvider(create: (_) => AdminDisputesProvider()),
          ChangeNotifierProvider(create: (_) => AdminDisputeDetailProvider()),
          ChangeNotifierProvider(create: (_) => AdminAuditProvider()),
        ],
        child: Builder(
          builder: (context) {
            final auth = context.read<AdminAuthProvider>();
            // Above MaterialApp so the whole tree rebuilds when iOS Reduce
            // Motion is toggled mid-session — nothing in the framework reads
            // that flag (§9, A8).
            return ReduceMotionObserver(
              child: AdminSessionWatch(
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
                  title: 'MyWeli Admin',
                  debugShowCheckedModeBanner: false,
                  // 48dp targets on a desktop browser too (SYSTEM.md §13.2).
                  theme: AppTheme.consoleTheme(),
                  routerConfig: createAdminRouter(auth),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
