import 'package:dart_frog/dart_frog.dart';
import 'package:myweli_backend/src/access/membership_service.dart';
import 'package:myweli_backend/src/access/salon_directory_service.dart';
import 'package:myweli_backend/src/access/team_service.dart';
import 'package:myweli_backend/src/admin/admin_auth_repository.dart';
import 'package:myweli_backend/src/admin/admin_client_version_service.dart';
import 'package:myweli_backend/src/admin/admin_kyc_service.dart';
import 'package:myweli_backend/src/admin/admin_provider_account_service.dart';
import 'package:myweli_backend/src/admin/admin_provider_service.dart';
import 'package:myweli_backend/src/admin/admin_user_service.dart';
import 'package:myweli_backend/src/admin/analytics_service.dart';
import 'package:myweli_backend/src/admin/audit_log_repository.dart';
import 'package:myweli_backend/src/admin/dispute_service.dart';
import 'package:myweli_backend/src/admin/moderation_service.dart';
import 'package:myweli_backend/src/analytics/revenue_analytics_service.dart';
import 'package:myweli_backend/src/appointments/appointment_lifecycle_service.dart';
import 'package:myweli_backend/src/appointments/appointment_repository.dart';
import 'package:myweli_backend/src/appointments/booking_service.dart';
import 'package:myweli_backend/src/appointments/journal_service.dart';
import 'package:myweli_backend/src/appointments/pro_appointment_service.dart';
import 'package:myweli_backend/src/appointments/slot_service.dart';
import 'package:myweli_backend/src/auth/apple_tokens.dart';
import 'package:myweli_backend/src/auth/auth_methods.dart';
import 'package:myweli_backend/src/auth/auth_repository.dart';
import 'package:myweli_backend/src/auth/demo_seam.dart';
import 'package:myweli_backend/src/auth/email_change_service.dart';
import 'package:myweli_backend/src/auth/id_token_verifier.dart';
import 'package:myweli_backend/src/auth/provider_auth_repository.dart';
import 'package:myweli_backend/src/auth/smoke_seam.dart';
import 'package:myweli_backend/src/auth/tokens.dart';
import 'package:myweli_backend/src/client_version/client_version_service.dart';
import 'package:myweli_backend/src/clients/clients_service.dart';
import 'package:myweli_backend/src/cors.dart';
import 'package:myweli_backend/src/demo/demo_client_service.dart';
import 'package:myweli_backend/src/demo/demo_reset_service.dart';
import 'package:myweli_backend/src/dependencies.dart';
import 'package:myweli_backend/src/deposit_service.dart';
import 'package:myweli_backend/src/email/email_provider.dart';
import 'package:myweli_backend/src/favorites_service.dart';
import 'package:myweli_backend/src/idempotency/idempotency_store.dart';
import 'package:myweli_backend/src/kyc_service.dart';
import 'package:myweli_backend/src/localities/localities_service.dart';
import 'package:myweli_backend/src/maintenance/maintenance_tick.dart';
import 'package:myweli_backend/src/messaging/booking_notifier.dart';
import 'package:myweli_backend/src/messaging/messaging_service.dart';
import 'package:myweli_backend/src/messaging/reminder_scheduler.dart';
import 'package:myweli_backend/src/messaging/salon_notifier.dart';
import 'package:myweli_backend/src/notifications/notification_prefs_repository.dart';
import 'package:myweli_backend/src/notifications/notifications_repository.dart';
import 'package:myweli_backend/src/observability/request_middleware.dart';
import 'package:myweli_backend/src/privacy/user_erasure_service.dart';
import 'package:myweli_backend/src/provider_account_service.dart';
import 'package:myweli_backend/src/provider_catalog_service.dart';
import 'package:myweli_backend/src/provider_dashboard_service.dart';
import 'package:myweli_backend/src/provider_earnings_service.dart';
import 'package:myweli_backend/src/providers_repository.dart';
import 'package:myweli_backend/src/push/push_service.dart';
import 'package:myweli_backend/src/query_sanity.dart';
import 'package:myweli_backend/src/reviews_repository.dart';
import 'package:myweli_backend/src/reviews_service.dart';
import 'package:myweli_backend/src/salon_provisioning_service.dart';
import 'package:myweli_backend/src/security/origin_front_door.dart';
import 'package:myweli_backend/src/subscription/salon_subscription_service.dart';
import 'package:myweli_backend/src/subscription/subscription_scheduler.dart';
import 'package:myweli_backend/src/upload_signing_service.dart';
import 'package:myweli_backend/src/upload_verification_service.dart';
import 'package:myweli_backend/src/validation/salon_place_notice_service.dart';
import 'package:myweli_backend/src/validation/salon_validation_service.dart';

/// Provides the process-wide singletons into every request's context, so
/// handlers share state and the repository impls can be swapped in one place
/// (the composition root) without touching routes.
Handler middleware(Handler handler) {
  return handler
      .use(provider<AuthRepository>((_) => authRepository))
      .use(provider<AuthMethods>((_) => authMethods))
      .use(provider<EmailChangeService>((_) => emailChangeService))
      .use(provider<SmokeSeam>((_) => smokeSeam))
      .use(provider<DemoSeam>((_) => demoSeam))
      .use(provider<DemoClientService>((_) => demoClientService))
      .use(provider<DemoResetService>((_) => demoResetService))
      .use(provider<MaintenanceTick>((_) => maintenanceTick))
      .use(provider<GoogleIdTokenVerifier>((_) => googleIdTokenVerifier))
      .use(provider<AppleIdTokenVerifier>((_) => appleIdTokenVerifier))
      .use(provider<AppleTokenService>((_) => appleTokenService))
      .use(provider<EmailProvider>((_) => emailProvider))
      .use(provider<ProviderAuthRepository>((_) => providerAuthRepository))
      .use(provider<ProviderAccountService>((_) => providerAccountService))
      .use(provider<MembershipService>((_) => membershipService))
      .use(provider<SalonSubscriptionService>((_) => salonSubscriptionService))
      .use(provider<SalonDirectoryService>((_) => salonDirectoryService))
      .use(provider<TeamService>((_) => teamService))
      .use(provider<SubscriptionScheduler>((_) => subscriptionScheduler))
      .use(provider<AppointmentRepository>((_) => appointmentRepository))
      .use(provider<IdempotencyStore>((_) => idempotencyStore))
      .use(provider<BookingService>((_) => bookingService))
      .use(provider<SlotService>((_) => slotService))
      .use(
        provider<AppointmentLifecycleService>(
          (_) => appointmentLifecycleService,
        ),
      )
      .use(provider<ProAppointmentService>((_) => proAppointmentService))
      .use(provider<ClientsService>((_) => clientsService))
      .use(provider<UserErasureService>((_) => userErasureService))
      .use(provider<JournalService>((_) => journalService))
      .use(provider<ProviderCatalogService>((_) => providerCatalogService))
      .use(provider<ProviderDashboardService>((_) => providerDashboardService))
      .use(provider<ProviderEarningsService>((_) => providerEarningsService))
      .use(provider<RevenueAnalyticsService>((_) => revenueAnalyticsService))
      .use(provider<UploadSigningService>((_) => uploadSigningService))
      .use(
        provider<UploadVerificationService>((_) => uploadVerificationService),
      )
      .use(provider<FavoritesService>((_) => favoritesService))
      .use(provider<KycService>((_) => kycService))
      .use(provider<SalonProvisioningService>((_) => salonProvisioningService))
      .use(provider<DepositService>((_) => depositService))
      .use(provider<MessagingService>((_) => messagingService))
      .use(provider<BookingNotifier>((_) => bookingNotifier))
      .use(provider<SalonNotifier>((_) => salonNotifier))
      .use(provider<ReminderScheduler>((_) => reminderScheduler))
      .use(provider<PushService>((_) => pushService))
      .use(provider<NotificationsRepository>((_) => notificationsRepository))
      .use(
        provider<NotificationPrefsRepository>(
          (_) => notificationPrefsRepository,
        ),
      )
      .use(provider<AdminAuthRepository>((_) => adminAuthRepository))
      .use(provider<AuditLogRepository>((_) => auditLogRepository))
      .use(provider<AdminKycService>((_) => adminKycService))
      .use(provider<ModerationService>((_) => moderationService))
      .use(provider<AdminProviderService>((_) => adminProviderService))
      .use(provider<AdminUserService>((_) => adminUserService))
      .use(
        provider<AdminProviderAccountService>(
          (_) => adminProviderAccountService,
        ),
      )
      .use(provider<ClientVersionService>((_) => clientVersionService))
      .use(
        provider<AdminClientVersionService>((_) => adminClientVersionService),
      )
      .use(provider<DisputeService>((_) => disputeService))
      .use(provider<AnalyticsService>((_) => analyticsService))
      .use(provider<SalonValidationService>((_) => salonValidationService))
      .use(provider<SalonPlaceNoticeService>((_) => salonPlaceNoticeService))
      .use(provider<ReviewsRepository>((_) => reviewsRepository))
      .use(provider<ReviewsService>((_) => reviewsService))
      .use(provider<TokenService>((_) => tokenService))
      .use(provider<ProvidersRepository>((_) => providersRepository))
      .use(provider<LocalitiesService>((_) => localitiesService))
      // The origin gate + the per-IP auth limit (T70, T71). INSIDE CORS, so
      // that a 429 from the limiter reaches the admin console's browser WITH
      // the CORS headers (outside CORS it is an opaque network error), and so
      // that a browser preflight is answered by CORS before it can count as a
      // hit. OUTSIDE every provider, so nothing that touches a database runs
      // for a request that did not come through api.myweli.com. Two callbacks,
      // for the reason `corsMiddleware` gives below
      // (lib/src/security/origin_front_door.dart ·
      // docs/design/infra-cloudflare-front-door.md §5.2).
      .use(originFrontDoorMiddleware(() => originAuth, () => rateLimiter))
      // Boundary input check, INSIDE observability so a rejection still gets a
      // request id, and outside everything else so no handler ever sees a
      // control character (lib/src/query_sanity.dart).
      .use(querySanityMiddleware())
      // Request id, error→envelope, structured log, report: it catches what
      // every handler throws.
      .use(observabilityMiddleware(() => errorReporter))
      // **Outermost** (the LAST `.use` wraps everything above it): browser
      // CORS for the web app(s) and the admin console.
      //
      // Outermost on purpose — every response gets the CORS headers for an
      // allowed origin, an ERROR included. It used to sit inside observability:
      // when a handler threw, CORS never got a response to decorate, and the
      // 500 (and query sanity's 400) reached the browser as an opaque network
      // failure — a server error misdiagnosed as a client one. A comment here
      // gave that very reason for the order it did not implement
      // (docs/design/backend-cors-error-responses.md).
      //
      // A callback, not the list: this chain is built before the custom
      // entrypoint runs, so passing the value resolves `webOrigins` here and
      // pre-empts the aggregated boot check — which also means the lookup
      // cannot throw at request time: a server whose WEB_ORIGINS failed never
      // finished booting.
      .use(corsMiddleware(() => webOrigins));
}
