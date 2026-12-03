import 'package:flutter/foundation.dart';

import '../../services/api/api_appointment_service.dart';
import '../../services/api/api_auth_service.dart';
import '../../services/api/api_device_registration_service.dart';
import '../../services/api/api_favorites_service.dart';
import '../../services/api/api_image_upload_service.dart';
import '../../services/api/api_locality_service.dart';
import '../../services/api/api_notification_service.dart';
import '../../services/api/api_pro_artist_service.dart';
import '../../services/api/api_pro_clients_service.dart';
import '../../services/api/api_pro_kyc_service.dart';
import '../../services/api/api_pro_service.dart';
import '../../services/api/api_pro_subscription_service.dart';
import '../../services/api/api_pro_team_service.dart';
import '../../services/api/api_provider_service.dart';
import '../../services/api/api_review_service.dart';
import '../../services/interfaces/appointment_service_interface.dart';
import '../../services/interfaces/auth_service_interface.dart';
import '../../services/interfaces/device_registration_service_interface.dart';
import '../../services/interfaces/favorites_service_interface.dart';
import '../../services/interfaces/image_upload_service_interface.dart';
import '../../services/interfaces/locality_service_interface.dart';
import '../../services/interfaces/messaging_service_interface.dart';
import '../../services/interfaces/notification_service_interface.dart';
import '../../services/interfaces/pro_artist_service_interface.dart';
import '../../services/interfaces/pro_clients_service_interface.dart';
import '../../services/interfaces/pro_kyc_service_interface.dart';
import '../../services/interfaces/pro_service_interface.dart';
import '../../services/interfaces/pro_team_service_interface.dart';
import '../../services/interfaces/provider_service_interface.dart';
import '../../services/interfaces/push_notification_service_interface.dart';
import '../../services/interfaces/review_service_interface.dart';
import '../../services/interfaces/subscription_service_interface.dart';
import '../../services/mock/mock_appointment_service.dart';
import '../../services/mock/mock_auth_service.dart';
import '../../services/mock/mock_device_registration_service.dart';
import '../../services/mock/mock_favorites_service.dart';
import '../../services/mock/mock_image_upload_service.dart';
import '../../services/mock/mock_locality_service.dart';
import '../../services/mock/mock_messaging_service.dart';
import '../../services/mock/mock_notification_service.dart';
import '../../services/mock/mock_pro_artist_service.dart';
import '../../services/mock/mock_pro_clients_service.dart';
import '../../services/mock/mock_pro_kyc_service.dart';
import '../../services/mock/mock_pro_service.dart';
import '../../services/mock/mock_pro_team_service.dart';
import '../../services/mock/mock_provider_service.dart';
import '../../services/mock/mock_push_notification_service.dart';
import '../../services/mock/mock_review_service.dart';
import '../../services/mock/mock_subscription_service.dart';
import '../../services/push/fcm_push_notification_service.dart';
import '../../services/secure_session_store.dart';
import '../config/app_config.dart';
import '../net/app_http_transport.dart';
import '../push/push_registration.dart';

/// Service Locator for Dependency Injection.
///
/// Services are mock by default. When `AppConfig.useApiBackend` is on, the
/// interfaces that have a backend slice are wired to their `Api*` impl instead;
/// everything else stays mock. The swap is purely here — callers are unchanged.
class ServiceLocator {
  static final ServiceLocator _instance = ServiceLocator._internal();
  factory ServiceLocator() => _instance;
  ServiceLocator._internal();

  // Services
  late final AuthServiceInterface authService;
  late final ProviderServiceInterface providerService;
  late final LocalityServiceInterface localityService;
  late final AppointmentServiceInterface appointmentService;
  late final FavoritesServiceInterface favoritesService;
  late final NotificationServiceInterface notificationService;
  late final NotificationServiceInterface proNotificationService;
  late final ProServiceInterface proService;
  late final ProArtistServiceInterface proArtistService;
  late final ProClientsServiceInterface proClientsService;
  late final ProKycServiceInterface proKycService;
  late final SubscriptionServiceInterface subscriptionService;
  late final ProTeamServiceInterface proTeamService;
  late final ImageUploadServiceInterface imageUploadService;
  late final ImageUploadServiceInterface reviewImageUploadService;
  late final ImageUploadServiceInterface avatarImageUploadService;

  /// The salon LOGO. A fourth slot for the avatar's §3 reason: `purpose` is
  /// the storage namespace, so a logo filed under `gallery/{providerId}/`
  /// would look like a portfolio photo to every future gallery sweep —
  /// docs/design/salon-logo.md §5. Provider session, like the gallery.
  late final ImageUploadServiceInterface logoImageUploadService;
  late final ReviewServiceInterface reviewService;
  late final MessagingServiceInterface messagingService;
  late final PushNotificationServiceInterface pushNotificationService;
  late final DeviceRegistrationServiceInterface deviceRegistrationService;
  late final PushRegistration pushRegistration;
  late final DeviceRegistrationServiceInterface proDeviceRegistrationService;
  late final PushRegistration proPushRegistration;

  void setup() {
    // Consumer auth (B2) + provider auth (B-prov), each on the real backend.
    // The provider session lives under its own secure key so it never
    // overwrites the consumer session on a shared device.
    authService = AppConfig.useApiBackend
        ? ApiAuthService(
            client: AppHttpTransport.client,
            sessionStore: SecureSessionStore(),
            providerSessionStore: SecureSessionStore(
              key: 'myweli_provider_session',
            ),
          )
        : MockAuthService(sessionStore: SecureSessionStore());
    // Provider reads are the first slice swapped to the real backend (B1).
    providerService = AppConfig.useApiBackend
        ? ApiProviderService(client: AppHttpTransport.client)
        : MockProviderService();
    // The locality reference tree (multi-pays MP2) — public, cacheable.
    localityService = AppConfig.useApiBackend
        ? ApiLocalityService(client: AppHttpTransport.client)
        : MockLocalityService();
    // Appointments (book/list/cancel/reschedule/slots) — B-appt slice.
    appointmentService = AppConfig.useApiBackend
        ? ApiAppointmentService(
            client: AppHttpTransport.client,
            sessionStore: SecureSessionStore(),
          )
        : MockAppointmentService();
    // Favorites move from on-device prefs to the account (consumer session +
    // silent refresh) when the backend is on.
    favoritesService = AppConfig.useApiBackend
        ? ApiFavoritesService(
            client: AppHttpTransport.client,
            sessionStore: SecureSessionStore(),
          )
        : MockFavoritesService();
    notificationService = AppConfig.useApiBackend
        ? ApiNotificationService(
            client: AppHttpTransport.client,
            sessionStore: SecureSessionStore(),
          )
        : MockNotificationService();
    // The SAME feed under the provider session: /me/notifications is
    // role-agnostic, so a salon account reads its team's notifications
    // (docs/design/push-notifications-fcm.md §10 — the pro bell).
    proNotificationService = AppConfig.useApiBackend
        ? ApiNotificationService(
            client: AppHttpTransport.client,
            sessionStore: SecureSessionStore(key: 'myweli_provider_session'),
            refreshPath: '/auth/provider/refresh',
          )
        : MockNotificationService.salon();
    // Pro appointment surface (list + accept/reject/complete/no-show) on the
    // real backend with provider silent refresh; the rest delegates to mock.
    proService = AppConfig.useApiBackend
        ? ApiProService(
            client: AppHttpTransport.client,
            providerSessionStore: SecureSessionStore(
              key: 'myweli_provider_session',
            ),
          )
        : MockProService();
    // Staff (artists) CRUD on the real backend (provider session + silent
    // refresh) when the backend is on.
    proArtistService = AppConfig.useApiBackend
        ? ApiProArtistService(
            client: AppHttpTransport.client,
            providerSessionStore: SecureSessionStore(
              key: 'myweli_provider_session',
            ),
          )
        : MockProArtistService();
    // The salon client base (module clients C1) — derived from bookings;
    // reads audited server-side.
    proClientsService = AppConfig.useApiBackend
        ? ApiProClientsService(
            client: AppHttpTransport.client,
            providerSessionStore: SecureSessionStore(
              key: 'myweli_provider_session',
            ),
          )
        : MockProClientsService();
    // KYC on the real backend: docs upload to private storage, submit + status
    // (provider session + silent refresh).
    proKycService = AppConfig.useApiBackend
        ? ApiProKycService(
            client: AppHttpTransport.client,
            providerSessionStore: SecureSessionStore(
              key: 'myweli_provider_session',
            ),
          )
        : MockProKycService();
    // The salon's offer & billing state (pricing pivot, team access R3).
    subscriptionService = AppConfig.useApiBackend
        ? ApiProSubscriptionService(
            client: AppHttpTransport.client,
            providerSessionStore: SecureSessionStore(
              key: 'myweli_provider_session',
            ),
          )
        : MockSubscriptionService();
    // Team & invitations (module access R3); the mock enforces the offer and
    // seat gates against the mock subscription so the demo mirrors prod.
    proTeamService = AppConfig.useApiBackend
        ? ApiProTeamService(
            client: AppHttpTransport.client,
            providerSessionStore: SecureSessionStore(
              key: 'myweli_provider_session',
            ),
          )
        : MockProTeamService(subscriptions: subscriptionService);
    // Real upload pipeline (compress → presigned direct-to-R2) with provider
    // silent refresh; mock echoes the source in demo mode.
    imageUploadService = AppConfig.useApiBackend
        ? ApiImageUploadService(
            client: AppHttpTransport.client,
            sessionStore: SecureSessionStore(key: 'myweli_provider_session'),
            refreshPath: '/auth/provider/refresh',
          )
        : MockImageUploadService();
    // Consumer review photos (P2b): same pipeline, CONSUMER session +
    // `purpose=review` (public, review/{userId}-scoped server-side).
    reviewImageUploadService = AppConfig.useApiBackend
        ? ApiImageUploadService(
            client: AppHttpTransport.client,
            sessionStore: SecureSessionStore(),
            purpose: 'review',
            refreshPath: '/auth/refresh',
          )
        : MockImageUploadService();
    // The consumer PROFILE photo. A third slot rather than a reuse of the one
    // above: `purpose` is interpolated into the object key, so it is the
    // storage namespace erasure and moderation reason about — an avatar filed
    // under `review/{userId}/` is both never erased today and swept by a
    // future review-prefix cleanup. docs/design/consumer-avatar-upload.md §3.
    //
    // `AuthProvider` read `imageUploadService` — the PRO instance — so in API
    // mode the consumer avatar upload died on an empty provider session before
    // it ever reached the network.
    avatarImageUploadService = AppConfig.useApiBackend
        ? ApiImageUploadService(
            client: AppHttpTransport.client,
            sessionStore: SecureSessionStore(),
            purpose: 'avatar',
            refreshPath: '/auth/refresh',
          )
        : MockImageUploadService();
    // The salon logo — provider session + its own purpose. salon-logo.md.
    logoImageUploadService = AppConfig.useApiBackend
        ? ApiImageUploadService(
            client: AppHttpTransport.client,
            sessionStore: SecureSessionStore(key: 'myweli_provider_session'),
            purpose: 'logo',
            refreshPath: '/auth/provider/refresh',
          )
        : MockImageUploadService();
    // Reviews on the real backend (consumer session for submit; the list is
    // public) when the backend is on.
    reviewService = AppConfig.useApiBackend
        ? ApiReviewService(
            client: AppHttpTransport.client,
            sessionStore: SecureSessionStore(),
          )
        : MockReviewService();
    messagingService = MockMessagingService();
    // Push (FR-NOTIF-001, app side — docs/design/push-notifications-app.md).
    // REAL FCM whenever the backend is on; the mock elsewhere (demo runs, and
    // every `flutter test` — no test sets USE_API_BACKEND, which is exactly
    // what keeps the suite off Firebase; pinned by di_push_wiring_test).
    //
    // We do NOT fall back to the mock when Firebase init fails in backend
    // mode: the mock grants on first ask and hands out the literal token
    // 'mock-fcm-token', which PushRegistration would then POST to the real
    // /me/devices. The adapter degrades internally instead (null token → the
    // registration simply no-ops). Web has no push by design.
    pushNotificationService = AppConfig.useApiBackend && !kIsWeb
        ? FcmPushNotificationService()
        : MockPushNotificationService();
    deviceRegistrationService = AppConfig.useApiBackend
        ? ApiDeviceRegistrationService(
            client: AppHttpTransport.client,
            sessionStore: SecureSessionStore(),
          )
        : MockDeviceRegistrationService();
    pushRegistration = PushRegistration(
      push: pushNotificationService,
      devices: deviceRegistrationService,
    );
    // Pro app: same device token, but registered under the PROVIDER session so
    // /me/devices is scoped to the provider principal (#2b) — and refreshed on
    // the PROVIDER endpoint: the consumer one refuses a provider token, and a
    // refused refresh ends the session (session-refresh.md).
    proDeviceRegistrationService = AppConfig.useApiBackend
        ? ApiDeviceRegistrationService(
            client: AppHttpTransport.client,
            sessionStore: SecureSessionStore(key: 'myweli_provider_session'),
            refreshPath: '/auth/provider/refresh',
          )
        : MockDeviceRegistrationService();
    proPushRegistration = PushRegistration(
      push: pushNotificationService,
      devices: proDeviceRegistrationService,
    );
  }
}

void setupDependencyInjection() {
  ServiceLocator().setup();
}

ServiceLocator get serviceLocator => ServiceLocator();
