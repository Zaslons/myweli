import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl_phone_field/intl_phone_field.dart';
import 'package:myweli/core/access/account_scope.dart';
import 'package:myweli/core/access/pro_salon_scope.dart';
import 'package:myweli/core/constants/failure_messages.dart';
import 'package:myweli/core/di/dependency_injection.dart';
import 'package:myweli/core/push/push_registration.dart';
import 'package:myweli/core/utils/app_clock.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/core/utils/team_error_messages.dart';
import 'package:myweli/main_pro.dart';
import 'package:myweli/models/api_response.dart';
import 'package:myweli/models/appointment.dart';
import 'package:myweli/models/artist.dart';
import 'package:myweli/models/availability.dart';
import 'package:myweli/models/before_after_pair.dart';
import 'package:myweli/models/provider.dart' as models;
import 'package:myweli/models/review.dart';
import 'package:myweli/models/review_summary.dart';
import 'package:myweli/models/salon_client.dart';
import 'package:myweli/models/salon_membership_info.dart';
import 'package:myweli/models/service.dart';
import 'package:myweli/models/team_invitation.dart';
import 'package:myweli/models/team_member.dart';
import 'package:myweli/providers/pro_artist_provider.dart';
import 'package:myweli/providers/pro_auth_provider.dart';
import 'package:myweli/providers/pro_service_provider.dart';
import 'package:myweli/screens/provider/appointments/pro_appointment_detail_screen.dart';
import 'package:myweli/screens/provider/appointments/pro_manual_booking_screen.dart';
import 'package:myweli/screens/provider/artists/artist_form_screen.dart';
import 'package:myweli/screens/provider/availability/availability_screen.dart';
import 'package:myweli/screens/provider/clients/client_detail_screen.dart';
import 'package:myweli/screens/provider/clients/client_list_screen.dart';
import 'package:myweli/screens/provider/onboarding/pro_kyc_screen.dart';
import 'package:myweli/screens/provider/photos/pro_before_after_screen.dart';
import 'package:myweli/screens/provider/photos/pro_photos_screen.dart';
import 'package:myweli/screens/provider/profile/pro_profile_screen.dart';
import 'package:myweli/screens/provider/profile/pro_salon_profile_screen.dart';
import 'package:myweli/screens/provider/reviews/reviews_screen.dart';
import 'package:myweli/screens/provider/services/service_form_screen.dart';
import 'package:myweli/screens/provider/team/pro_invitations_screen.dart';
import 'package:myweli/screens/provider/team/team_screen.dart';
import 'package:myweli/services/interfaces/pro_service_interface.dart';
import 'package:myweli/services/mock/mock_auth_service.dart';
import 'package:myweli/services/mock/mock_data.dart';
import 'package:myweli/services/mock/mock_device_registration_service.dart';
import 'package:myweli/services/mock/mock_image_upload_service.dart';
import 'package:myweli/services/mock/mock_locality_service.dart';
import 'package:myweli/services/mock/mock_notification_service.dart';
import 'package:myweli/services/mock/mock_pro_artist_service.dart';
import 'package:myweli/services/mock/mock_pro_clients_service.dart';
import 'package:myweli/services/mock/mock_pro_kyc_service.dart';
import 'package:myweli/services/mock/mock_pro_service.dart';
import 'package:myweli/services/mock/mock_pro_team_service.dart';
import 'package:myweli/services/mock/mock_provider_service.dart';
import 'package:myweli/services/mock/mock_push_notification_service.dart';
import 'package:myweli/services/mock/mock_subscription_service.dart';
import 'package:myweli/widgets/common/app_button.dart';
import 'package:myweli/widgets/common/app_snack_bar.dart';
import 'package:myweli/widgets/provider/salon_picker_sheet.dart';
import 'package:myweli/widgets/team/pro_invitations_card.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/drawn_email.dart';
import '../support/pump_app.dart';
import '../support/settle.dart';
import '../support/surface.dart';

/// The one answer a test holds: what it was asked for waits on [gate], then
/// is taken or refused. The mocks below act on nobody — who is signed in when
/// a mock answers is exactly what these tests are about.
class _Held {
  Completer<void>? gate;
  bool refuse = false;
  int asked = 0;

  Future<ApiResponse<T>> answer<T>(T value) async {
    asked++;
    final hold = gate;
    if (hold != null) await hold.future;
    return refuse
        ? ApiResponse.error('Refusé par le serveur', code: 'invalid_input')
        : ApiResponse.success(value);
  }

  void reset() {
    gate = null;
    refuse = false;
    asked = 0;
  }
}

final _held = _Held();

// Bundled, so that no picture asks the phone for its cache.
const _photos = [
  'asset:assets/images/providers/salon_excellence_photo.png',
  'asset:assets/images/providers/beaute_divine_photo.png',
  'asset:assets/images/providers/spa_relax_photo.png',
];

const _pairs = [
  BeforeAfterPair(
    before: 'asset:assets/images/providers/salon_excellence_photo.png',
    after: 'asset:assets/images/providers/beaute_divine_photo.png',
    caption: 'Tresses',
  ),
  BeforeAfterPair(
    before: 'asset:assets/images/providers/beaute_divine_photo.png',
    after: 'asset:assets/images/providers/spa_relax_photo.png',
    caption: 'Coloration',
  ),
  BeforeAfterPair(
    before: 'asset:assets/images/providers/spa_relax_photo.png',
    after: 'asset:assets/images/providers/salon_excellence_photo.png',
    caption: 'Soin',
  ),
];

class _Pro extends MockProService {
  // The writes a page closes itself after: held, then the mock's own answer.

  @override
  Future<ApiResponse<bool>> acceptAppointment(String id) => _held.answer(true);

  @override
  Future<ApiResponse<bool>> rejectAppointment(String id, String? reason) =>
      _held.answer(true);

  @override
  Future<ApiResponse<bool>> markAppointmentComplete(String id) =>
      _held.answer(true);

  @override
  Future<ApiResponse<bool>> markNoShow(String id) => _held.answer(true);

  @override
  Future<ApiResponse<Appointment>> createManualBooking({
    required SalonId providerId,
    required List<String> serviceIds,
    required DateTime appointmentDateTime,
    String? clientName,
    String? clientPhone,
    String? notes,
    String? artistId,
    bool sendSmsInvite = false,
    String? idempotencyKey,
  }) => _held.answer(MockData.appointments.first);

  @override
  Future<ApiResponse<models.Provider>> updateSalonProfile(
    SalonId providerId,
    Map<String, dynamic> changes,
  ) => _held.answer(MockData.providers.first);

  @override
  Future<ApiResponse<Service>> updateService(
    String serviceId,
    Map<String, dynamic> serviceData,
  ) async {
    final held = await _held.answer(null);
    if (!held.success) return ApiResponse.error(held.error!, code: held.code);
    return super.updateService(serviceId, serviceData);
  }

  @override
  Future<ApiResponse<bool>> deleteService(String serviceId) =>
      _held.answer(true);

  @override
  Future<ApiResponse<Availability>> updateAvailability(
    SalonId providerId,
    Availability availability,
  ) => _held.answer(availability);

  /// What each « Photos » or « Avant / Après » save sent, and for which salon.
  final saved = <(SalonId, List<Object>)>[];

  int salonReads = 0;

  /// More salons than a phone shows at once.
  bool manySalons = false;

  @override
  Future<ApiResponse<MySalonsResult>> getMySalons() async {
    salonReads++;
    final res = await super.getMySalons();
    if (!manySalons) return res;
    return ApiResponse.success(
      MySalonsResult(
        canAddSalon: false,
        items: [
          ...res.data!.items,
          for (var i = 0; i < 40; i++)
            SalonMembershipInfo(
              salonId: SalonId('many_$i'),
              salonName: 'Salon no $i',
              role: TeamRole.manager,
              salonStatus: 'active',
              verified: false,
            ),
        ],
      ),
    );
  }

  /// The salons whose switch waits on [_held].
  bool holdSwitch = false;

  @override
  Future<ApiResponse<MyProviderInfo>> getMyProvider({SalonId? salonId}) async {
    if (salonId != null && holdSwitch) await _held.gate?.future;
    return super.getMyProvider(salonId: salonId);
  }

  @override
  Future<ApiResponse<void>> deleteProviderAccount() => _held.answer(null);

  @override
  Future<ApiResponse<List<String>>> getGalleryPhotos(SalonId id) async =>
      ApiResponse.success(_photos);

  @override
  Future<ApiResponse<List<String>>> updateGalleryPhotos(
    SalonId providerId,
    List<String> imageUrls,
  ) {
    saved.add((providerId, imageUrls));
    return _held.answer(imageUrls);
  }

  @override
  Future<ApiResponse<List<BeforeAfterPair>>> getBeforeAfters(
    SalonId providerId,
  ) async => ApiResponse.success(_pairs);

  @override
  Future<ApiResponse<List<BeforeAfterPair>>> updateBeforeAfters(
    SalonId providerId,
    List<BeforeAfterPair> pairs,
  ) {
    saved.add((providerId, pairs));
    return _held.answer(pairs);
  }

  @override
  Future<ApiResponse<MyReviews>> getMyReviews({
    int page = 1,
    int pageSize = 20,
  }) async => ApiResponse.success(
    MyReviews(
      items: [
        Review(
          id: 'r1',
          providerId: const SalonId('provider1'),
          userId: 'u1',
          userName: 'Kouassi',
          rating: 1,
          text: 'Injurieux',
          createdAt: DateTime.utc(2026, 10, 1),
        ),
      ],
      total: 1,
    ),
  );

  @override
  Future<ApiResponse<void>> reportSalonReview(
    String reviewId, {
    String? reason,
  }) => _held.answer(null);
}

class _Team extends MockProTeamService {
  _Team({super.subscriptions});

  List<TeamInvitation> cards = const [];

  static TeamMember member(String id) => TeamMember(
    id: id,
    providerId: const SalonId('provider1'),
    email: 'awa.manager@myweli.test',
    role: TeamRole.manager,
    status: TeamMemberStatus.active,
    invitedAt: DateTime.utc(2026, 10, 1),
  );

  @override
  Future<ApiResponse<List<TeamInvitation>>> getMyInvitations() async =>
      ApiResponse.success(cards);

  @override
  Future<ApiResponse<TeamMember>> acceptInvitation(String invitationId) =>
      _held.answer(member(invitationId));

  @override
  Future<ApiResponse<bool>> declineInvitation(String invitationId) =>
      _held.answer(true);

  @override
  Future<ApiResponse<TeamMember>> inviteMember({
    required String email,
    required TeamRole role,
    String? artistId,
    String? idempotencyKey,
  }) => _held.answer(member('new'));

  @override
  Future<ApiResponse<TeamMember>> changeRole(
    String memberId, {
    required TeamRole role,
    String? artistId,
  }) => _held.answer(member(memberId));

  @override
  Future<ApiResponse<TeamMember>> revokeMember(String memberId) =>
      _held.answer(member(memberId));

  @override
  Future<ApiResponse<TeamMember>> resendInvitation(String memberId) =>
      _held.answer(member(memberId));
}

class _Artists extends MockProArtistService {
  /// A copy: the store deletes from the list it was given, which is the
  /// mock's own — and the next test would find nobody.
  @override
  Future<ApiResponse<List<Artist>>> getArtists(SalonId providerId) async {
    final res = await super.getArtists(providerId);
    return ApiResponse.success([...res.data!]);
  }

  @override
  Future<ApiResponse<Artist>> updateArtist(
    String artistId,
    Map<String, dynamic> data,
  ) => _held.answer(
    Artist(
      id: artistId,
      name: 'Kouassi Jean',
      providerId: const SalonId('provider1'),
    ),
  );

  @override
  Future<ApiResponse<bool>> deleteArtist(String artistId) => _held.answer(true);
}

class _Clients extends MockProClientsService {
  /// What the server refuses a new number with, at once.
  String? phoneRefusal;

  @override
  Future<ApiResponse<String>> addClient(
    SalonId providerId, {
    required String name,
    required String phone,
    String? note,
  }) => _held.answer('sc1');

  @override
  Future<ApiResponse<SalonClientPhoneChange>> updatePhone(
    SalonId providerId,
    String clientId,
    String phone,
  ) async {
    await _held.answer(null);
    final code = phoneRefusal;
    if (code != null) return ApiResponse.error('Refusé', code: code);
    return super.updatePhone(providerId, clientId, phone);
  }

  @override
  Future<ApiResponse<SalonClient>> updateTags(
    SalonId providerId,
    String clientId,
    List<String> tags,
  ) async {
    await _held.answer(null);
    return super.updateTags(providerId, clientId, tags);
  }
}

class _Auth extends MockAuthService {
  int signOuts = 0;

  /// The phone's storage refuses: the account stays, the sign-in is on screen
  /// all the same (§12.2).
  bool signOutFails = false;

  @override
  Future<void> logoutProvider() {
    signOuts++;
    if (signOutFails) throw StateError('the storage refuses');
    return super.logoutProvider();
  }
}

class _Kyc extends MockProKycService {
  @override
  Future<ApiResponse<String>> uploadDocument({
    required String source,
    required String contentType,
  }) => _held.answer('key');
}

class _Upload extends MockImageUploadService {
  @override
  Future<ApiResponse<String>> uploadImage({
    required String source,
    void Function(double progress)? onProgress,
  }) => _held.answer(source);
}

const _owner = 'jean@salon-excellence.test';
// The same salon: the phone the salon shares.
const _reception = 'fatou.reception@myweli.test';
// Invited to the salon, not in it yet.
const _pending = 'invitee@myweli.test';
const _pendingBooking = 'held-pending';
const _confirmedBooking = 'held-confirmed';

Appointment _booking(String id, AppointmentStatus status) => Appointment(
  id: id,
  userId: 'user1',
  providerId: const SalonId('provider1'),
  serviceIds: const ['service1'],
  // Yesterday: « absent » is offered once the hour has passed.
  appointmentDate: AppClock.now().subtract(const Duration(days: 1)),
  status: status,
  totalPrice: 5000,
  clientDisplayName: 'Jean Kouassi',
  createdAt: AppClock.now().subtract(const Duration(days: 2)),
);

/// docs/design/pro-account-scope.md §13 — what a Pro SCREEN does with an
/// answer that comes back once the person who asked has left, or once the
/// sheet it was asked from is closed. The session itself is §12
/// (`pro_auth_late_answers_test.dart`); these are the sign-outs, navigations
/// and messages the screens do on their own.
///
/// The app's real stores, two real accounts of the mock, one held answer.
void main() {
  final auth = _Auth();
  final pro = _Pro();
  final clients = _Clients();
  final subscriptions = MockSubscriptionService();
  final team = _Team(subscriptions: subscriptions);

  setUpAll(() async {
    await initializeDateFormatting('fr_FR', null);
    SharedPreferences.setMockInitialValues({'myweli_push_asked': true});
    serviceLocator
      ..authService = auth
      ..proService = pro
      ..proNotificationService = MockNotificationService()
      ..proArtistService = _Artists()
      ..proClientsService = clients
      ..proKycService = _Kyc()
      ..subscriptionService = subscriptions
      ..proTeamService = team
      ..imageUploadService = _Upload()
      ..logoImageUploadService = MockImageUploadService()
      ..providerService = MockProviderService()
      ..localityService = MockLocalityService()
      ..proPushRegistration = PushRegistration(
        push: MockPushNotificationService(),
        devices: MockDeviceRegistrationService(),
      );
  });

  setUp(() async {
    ProSalonScope.clear();
    AccountScope.clear();
    MockData.resetTeam();
    MockData.resetAppointments();
    MockData.appointments.addAll([
      _booking(_pendingBooking, AppointmentStatus.pending),
      _booking(_confirmedBooking, AppointmentStatus.confirmed),
    ]);
    _held.reset();
    pro
      ..holdSwitch = false
      ..saved.clear();
    team.cards = [
      TeamInvitation(
        id: 'i1',
        providerId: const SalonId('p-i1'),
        salonName: 'Beauté Divine',
        role: TeamRole.staff,
        roleLabel: 'Collaborateur',
        expiresAt: DateTime.utc(2027),
      ),
    ];
    auth.signOutFails = false;
    await auth.logoutProvider();
    auth.signOuts = 0;
  });

  late ProAuthProvider session;
  late GoRouter router;

  /// Where the last `go` led — a pushed page does not move it.
  String at() => router.routerDelegate.currentConfiguration.uri.toString();

  Future<void> signIn(WidgetTester tester, String email) async {
    await tester.runAsync(() async {
      await session.requestEmailOtp(email);
      expect(
        await session.verifyEmailOtp(email, MockAuthService.demoOtp),
        isTrue,
        reason: 'the mock refused $email: ${session.error}',
      );
      // « Mes salons » too: nobody waits for that one.
      for (var i = 0; i < 60 && session.salons.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(session.membership, isNotNull);
      expect(session.salons, isNotEmpty);
    });
  }

  /// The owner, on « Accueil », with [screen] opened over it.
  Future<void> open(WidgetTester tester, Widget screen) async {
    pinSurface(tester, size: const Size(800, 2400));
    router = GoRouter(
      initialLocation: '/pro/dashboard',
      routes: [
        GoRoute(
          path: '/pro/login',
          builder: (_, _) => const Scaffold(body: Text('CONNEXION')),
        ),
        GoRoute(
          path: '/pro/dashboard',
          builder: (_, _) => const Scaffold(body: Text('ACCUEIL')),
        ),
        GoRoute(
          path: '/pro/staff',
          builder: (_, _) => const Scaffold(body: Text('JOURNÉE')),
        ),
        GoRoute(path: '/pro/screen', builder: (_, _) => screen),
        GoRoute(
          path: '/pro/photos',
          builder: (_, _) => const ProPhotosScreen(),
        ),
        GoRoute(
          path: '/pro/clients/:id',
          builder: (_, state) =>
              Scaffold(body: Text('FICHE ${state.pathParameters['id']}')),
        ),
      ],
    );
    await tester.runAsync(() async {
      session = ProAuthProvider(router: router);
      await session.ready;
    });
    await signIn(tester, _owner);
    await tester.pumpWidget(
      wrapApp(routerConfig: router, providers: proAppProviders(session)),
    );
    // What « Services » and « Employés » had read before a form is opened.
    final stores = tester.element(find.text('ACCUEIL'));
    const salon = SalonId('provider1');
    unawaited(stores.read<ProServiceProvider>().loadServices(salon));
    unawaited(stores.read<ProArtistProvider>().loadArtists(salon));
    await settleMocks(tester, rounds: 2);
    unawaited(router.push('/pro/screen'));
    await settleMocks(tester, rounds: 4);
  }

  /// « Déconnexion », then the next person signs in on the same phone.
  Future<void> theNextPersonSignsIn(WidgetTester tester) async {
    await tester.runAsync(session.logout);
    router.go('/pro/login');
    await settleMocks(tester, rounds: 3);
    expect(find.text('CONNEXION'), findsOneWidget, reason: 'the scenario');
    await signIn(tester, _reception);
    router.go('/pro/dashboard');
    await settleMocks(tester, rounds: 3);
    expect(session.provider?.email, _reception, reason: 'the scenario');
  }

  Future<void> answerNow(WidgetTester tester) async {
    final gate = _held.gate!;
    _held.gate = null;
    gate.complete();
    await settleMocks(tester, rounds: 4);
  }

  /// Hers: signed in, on the page she was on, with nothing said over it.
  void expectUntouched(WidgetTester tester) {
    expect(tester.takeException(), isNull);
    expect(session.provider?.email, _reception, reason: 'she was signed out');
    expect(at(), '/pro/dashboard', reason: 'she was taken elsewhere');
    expect(find.text('ACCUEIL'), findsOneWidget);
    expect(
      find.byType(SnackBar),
      findsNothing,
      reason: 'a message about what someone else asked',
    );
  }

  Future<void> confirm(WidgetTester tester, String label) async {
    await settleMocks(tester);
    await tester.tap(find.widgetWithText(TextButton, label).last);
    await settleMocks(tester);
  }

  Future<void> deleteAccount(WidgetTester tester) async {
    await tester.tap(find.text('Supprimer mon compte'));
    await settleMocks(tester);
    await tester.enterText(find.byType(TextField), 'SUPPRIMER');
    await tester.pump();
    await confirm(tester, 'Supprimer définitivement');
  }

  /// A member's actions, opened from « Équipe » on a pending invitation.
  Future<void> openMember(WidgetTester tester) async {
    await tester.tap(drawnEmail('awa.manager@myweli.test'));
    await settleMocks(tester);
  }

  /// The demo build's picker: its first image.
  Future<void> pickImage(WidgetTester tester) async {
    await settleMocks(tester);
    await tester.tap(
      find
          .descendant(
            of: find.ancestor(
              of: find.text('Choisir une image'),
              matching: find.byType(BottomSheet),
            ),
            matching: find.byType(GestureDetector),
          )
          .first,
    );
    await settleMocks(tester);
  }

  // Every screen that asks the server something and then signs out, goes
  // somewhere or speaks through the app's one messenger: what is done there
  // to ask, and what it says to the person who did.
  final sites =
      <
        ({
          String name,
          Widget screen,
          Future<void> Function(WidgetTester) ask,
          String? done,
          String? refused,
        })
      >[
        (
          name: 'Profil › Supprimer mon compte',
          screen: const ProProfileScreen(),
          ask: deleteAccount,
          done: null, // the sign-in page is the answer
          refused: 'Refusé par le serveur',
        ),
        (
          name: 'Accueil › une invitation › Rejoindre',
          screen: const Scaffold(body: ProInvitationsCard()),
          ask: (t) => t.tap(find.text('Rejoindre')),
          done: 'Vous avez rejoint Beauté Divine',
          refused: invitationAcceptFailedMessage,
        ),
        (
          name: 'Accueil › une invitation › Refuser',
          screen: const Scaffold(body: ProInvitationsCard()),
          ask: (t) => t.tap(find.text('Refuser')),
          done: null, // the card goes
          refused: invitationDeclineFailedMessage,
        ),
        (
          name: 'Invitations › Rejoindre',
          screen: const ProInvitationsScreen(),
          ask: (t) => t.tap(find.text('Rejoindre')),
          done: 'Vous avez rejoint Beauté Divine',
          refused: invitationAcceptFailedMessage,
        ),
        (
          name: 'Invitations › Refuser',
          screen: const ProInvitationsScreen(),
          ask: (t) => t.tap(find.text('Refuser')),
          done: null,
          refused: invitationDeclineFailedMessage,
        ),
        (
          name: 'Équipe › Changer le rôle',
          screen: const TeamScreen(),
          ask: (t) async {
            await openMember(t);
            await t.tap(find.text('Changer le rôle'));
            await settleMocks(t);
            await t.tap(find.text('Réception').last);
            await settleMocks(t);
          },
          done: 'Rôle mis à jour.',
          refused: 'Refusé par le serveur',
        ),
        (
          name: 'Équipe › Renvoyer l’invitation',
          screen: const TeamScreen(),
          ask: (t) async {
            await t.tap(drawnEmail(_pending));
            await settleMocks(t);
            await t.tap(find.textContaining('Renvoyer l’invitation'));
          },
          done: 'Invitation renvoyée.',
          refused: 'Refusé par le serveur',
        ),
        (
          name: 'Équipe › Révoquer l’accès',
          screen: const TeamScreen(),
          ask: (t) async {
            await openMember(t);
            await t.tap(find.text('Révoquer l’accès'));
            await confirm(t, 'Révoquer');
          },
          done: 'Accès révoqué.',
          refused: 'Refusé par le serveur',
        ),
        (
          name: 'Photos › Supprimer la photo',
          screen: const ProPhotosScreen(),
          ask: (t) async {
            await t.tap(find.bySemanticsLabel('Supprimer la photo').first);
            await confirm(t, 'Supprimer la photo');
          },
          done: 'Photo supprimée',
          refused: 'Refusé par le serveur',
        ),
        (
          name: 'Photos › Définir comme photo principale',
          screen: const ProPhotosScreen(),
          ask: (t) => t.tap(
            find.bySemanticsLabel('Définir comme photo principale').last,
          ),
          done: null,
          refused: 'Refusé par le serveur',
        ),
        (
          name: 'Photos › Ajouter',
          screen: const ProPhotosScreen(),
          ask: (t) async {
            await t.tap(find.text('Ajouter'));
            await pickImage(t);
          },
          done: null, // the photo is in the list
          refused: 'Refusé par le serveur',
        ),
        (
          name: 'Avant / Après › Ajouter une paire',
          screen: const ProBeforeAfterScreen(),
          ask: (t) async {
            await t.tap(find.text('Ajouter une paire'));
            await pickImage(t);
            await pickImage(t);
            await confirm(t, 'Passer');
          },
          done: null,
          refused: 'Refusé par le serveur',
        ),
        (
          name: 'Avant / Après › Supprimer la paire',
          screen: const ProBeforeAfterScreen(),
          ask: (t) async {
            await t.tap(find.text('Supprimer').first);
            await confirm(t, 'Supprimer la paire');
          },
          done: 'Avant/après supprimé',
          refused: 'Refusé par le serveur',
        ),
        (
          name: 'Vérification › un document',
          screen: const ProKycScreen(),
          ask: (t) => t.tap(find.text('Ajouter').first),
          done: null,
          refused: 'Refusé par le serveur',
        ),
        (
          name: 'Avis › Signaler',
          screen: const ReviewsScreen(),
          ask: (t) async {
            await t.tap(find.widgetWithText(TextButton, 'Signaler'));
            await confirm(t, 'Signaler');
          },
          done: 'Merci. Notre équipe va examiner cet avis.',
          refused: 'Le signalement a échoué. Réessayez.',
        ),
      ];

  for (final site in sites) {
    for (final refuse in [false, true]) {
      final how = refuse ? 'refused' : 'done';

      testWidgets('${site.name}, $how after she left: nothing of it reaches '
          'the next person', (tester) async {
        await open(tester, site.screen);
        _held
          ..gate = Completer()
          ..refuse = refuse;
        await site.ask(tester);
        await settleMocks(tester);
        expect(_held.asked, 1, reason: 'the scenario: asked, not answered');

        await theNextPersonSignsIn(tester);
        await answerNow(tester);

        expectUntouched(tester);
      });

      // Signed out, and nobody after her: she is the one at the sign-in, and
      // must not believe done what was refused.
      if (refuse) {
        testWidgets('${site.name}, refused once she signed out: she is told, '
            'while nobody else came in', (tester) async {
          await open(tester, site.screen);
          _held
            ..gate = Completer()
            ..refuse = true;
          await site.ask(tester);
          await settleMocks(tester);
          await tester.runAsync(session.logout);
          router.go('/pro/login');
          await settleMocks(tester, rounds: 2);
          expect(find.byType(SnackBar), findsNothing, reason: 'the scenario');
          await answerNow(tester);

          expect(tester.takeException(), isNull);
          expect(at(), '/pro/login');
          final bar = tester.widget<SnackBar>(find.byType(SnackBar));
          expect(bar.backgroundColor, SnackKind.error.color);
        });
      }

      // The control, and the reason a `mounted` check is not the fix: the
      // page (or the card) is gone, the person is not.
      testWidgets('${site.name}, $how once she is back on « Accueil »: she is '
          'told', (tester) async {
        await open(tester, site.screen);
        _held
          ..gate = Completer()
          ..refuse = refuse;
        await site.ask(tester);
        await settleMocks(tester);
        expect(_held.asked, 1, reason: 'the scenario: asked, not answered');

        router.go('/pro/dashboard');
        await settleMocks(tester, rounds: 2);
        await answerNow(tester);

        expect(tester.takeException(), isNull);
        final said = refuse ? site.refused : site.done;
        if (said != null) {
          expect(find.widgetWithText(SnackBar, said), findsOneWidget);
        } else {
          expect(find.byType(SnackBar), findsNothing);
        }
        if (site.name.startsWith('Profil') && !refuse) {
          expect(session.isAuthenticated, isFalse);
          expect(at(), '/pro/login');
        } else {
          expect(session.provider?.email, _owner);
          expect(at(), '/pro/dashboard');
        }
      });
    }
  }

  // ---- « Supprimer mon compte » says it is working -------------------------

  group('« Supprimer mon compte », the request out', () {
    final button = find.byWidgetPredicate(
      (w) => w is AppButton && w.text == 'Supprimer mon compte',
    );

    Future<void> ask(WidgetTester tester) async {
      await open(tester, const ProProfileScreen());
      expect(tester.widget<AppButton>(button).isLoading, isFalse);
      _held.gate = Completer();
      await deleteAccount(tester);
      expect(_held.asked, 1, reason: 'the scenario: asked, not answered');
    }

    testWidgets('its button says so, and one request for two taps', (
      tester,
    ) async {
      await ask(tester);
      expect(tester.widget<AppButton>(button).isLoading, isTrue);

      await tester.tap(button, warnIfMissed: false);
      await settleMocks(tester);
      expect(find.text('Supprimer votre compte ?'), findsNothing);
      expect(_held.asked, 1);

      _held.refuse = true;
      await answerNow(tester);
      expect(tester.widget<AppButton>(button).isLoading, isFalse);
      await tester.tap(button);
      await settleMocks(tester);
      expect(find.text('Supprimer votre compte ?'), findsOneWidget);
    });

    testWidgets('« Profil » closed and opened again: it still says so', (
      tester,
    ) async {
      await ask(tester);
      router.go('/pro/dashboard');
      await settleMocks(tester);
      unawaited(router.push('/pro/screen'));
      await settleMocks(tester, rounds: 2);
      expect(tester.widget<AppButton>(button).isLoading, isTrue);

      _held.refuse = true;
      await answerNow(tester);
      expect(tester.widget<AppButton>(button).isLoading, isFalse);
    });

    testWidgets('« Déconnexion » stays open to her: a slow request holds '
        'nobody in', (tester) async {
      await ask(tester);
      final out = find.byWidgetPredicate(
        (w) => w is AppButton && w.text == 'Déconnexion',
      );
      await tester.tap(out);
      await settleMocks(tester, rounds: 4);
      expect(session.isAuthenticated, isFalse);
      expect(at(), '/pro/login');
      await answerNow(tester);
      expect(tester.takeException(), isNull);
      expect(find.byType(SnackBar), findsNothing);
      expect(
        auth.signOuts,
        1,
        reason: 'a second sign-out would take whoever signs in meanwhile',
      );
    });

    for (final refuse in [false, true]) {
      testWidgets(
        '« Déconnexion » fails, the next person signs in all the same, '
        'then it is ${refuse ? 'refused' : 'done'}: nothing of it reaches her',
        (tester) async {
          await ask(tester);
          _held.refuse = refuse;
          auth.signOutFails = true;
          await tester.runAsync(session.logout);
          router.go('/pro/login');
          await settleMocks(tester, rounds: 2);
          expect(
            session.provider?.email,
            _owner,
            reason: 'the scenario: it failed',
          );
          auth.signOutFails = false;
          await signIn(tester, _reception);
          router.go('/pro/dashboard');
          await settleMocks(tester, rounds: 2);
          await answerNow(tester);
          expectUntouched(tester);
        },
      );
    }

    testWidgets('the next person’s own button is hers: free at once, and not '
        'freed by the late answer', (tester) async {
      await ask(tester);
      await theNextPersonSignsIn(tester);
      unawaited(router.push('/pro/screen'));
      await settleMocks(tester, rounds: 2);
      expect(tester.widget<AppButton>(button).isLoading, isFalse);

      final hers = Completer<void>();
      final late = _held.gate!;
      _held.gate = hers;
      await deleteAccount(tester);
      expect(_held.asked, 2, reason: 'the scenario: her own request');
      late.complete();
      await settleMocks(tester, rounds: 2);
      expect(tester.widget<AppButton>(button).isLoading, isTrue);
      expect(session.provider?.email, _reception);

      hers.complete();
      await settleMocks(tester, rounds: 4);
      expect(session.isAuthenticated, isFalse, reason: 'hers was answered');
      expect(at(), '/pro/login');
    });

    testWidgets('a request that breaks gives the button back, and says it', (
      tester,
    ) async {
      await ask(tester);
      _held.gate!.completeError(StateError('broken'));
      _held.gate = null;
      await settleMocks(tester, rounds: 2);
      expect(tester.takeException(), isNull);
      expect(tester.widget<AppButton>(button).isLoading, isFalse);
      expect(
        find.widgetWithText(SnackBar, kGenericErrorMessage),
        findsOneWidget,
      );
      expect(session.provider?.email, _owner);
    });

    testWidgets('refused once the next person came and left: not a word at '
        'the sign-in', (tester) async {
      await ask(tester);
      _held.refuse = true;
      await theNextPersonSignsIn(tester);
      await tester.runAsync(session.logout);
      router.go('/pro/login');
      await settleMocks(tester, rounds: 2);
      await answerNow(tester);
      expect(find.byType(SnackBar), findsNothing);
      expect(at(), '/pro/login');
    });

    testWidgets('a request that breaks after she left says it to nobody', (
      tester,
    ) async {
      await ask(tester);
      await theNextPersonSignsIn(tester);
      _held.gate!.completeError(StateError('broken'));
      _held.gate = null;
      await settleMocks(tester, rounds: 2);
      expectUntouched(tester);
    });

    testWidgets('two asked at once are one; signed out, there is nothing to '
        'ask', (tester) async {
      await open(tester, const ProProfileScreen());
      _held.gate = Completer();
      final first = session.deleteAccount();
      expect(await session.deleteAccount(), isNull);
      await tester.pump();
      expect(_held.asked, 1);

      await answerNow(tester);
      expect((await first)?.success, isTrue);
      expect(session.isAuthenticated, isFalse);
      expect(await session.deleteAccount(), isNull);
      expect(_held.asked, 1);
    });
  });

  // ---- The same person, in another of her salons ---------------------------

  testWidgets('« Rejoindre » answered once she switched salon: she did join, '
      'she is told so, and « Mes salons » is read again', (tester) async {
    await open(tester, const Scaffold(body: ProInvitationsCard()));
    _held.gate = Completer();
    await tester.tap(find.text('Rejoindre'));
    await settleMocks(tester);
    expect(_held.asked, 1, reason: 'the scenario');

    await tester.runAsync(
      () => session.switchSalon(const SalonId('provider2')),
    );
    await settleMocks(tester, rounds: 2);
    expect(session.activeSalonId, 'provider2', reason: 'the scenario');
    final reads = pro.salonReads;
    await answerNow(tester);

    expect(
      find.widgetWithText(SnackBar, 'Vous avez rejoint Beauté Divine'),
      findsOneWidget,
    );
    expect(pro.salonReads, reads + 1);
  });

  // ---- The sheet it was asked from --------------------------------------

  group('the sheet closed by hand while the answer is out: the page under it '
      'stays', () {
    /// Closed by a tap beside it, as anyone does.
    Future<void> closeTheSheet(WidgetTester tester) async {
      await tester.tapAt(const Offset(400, 20));
      await tester.pump();
    }

    for (final (name, ask, said) in [
      (
        'Changer le rôle',
        (WidgetTester t) async {
          await openMember(t);
          await t.tap(find.text('Changer le rôle'));
          await settleMocks(t);
          await t.tap(find.text('Réception').last);
        },
        'Rôle mis à jour.',
      ),
      (
        'Révoquer l’accès',
        (WidgetTester t) async {
          await openMember(t);
          await t.tap(find.text('Révoquer l’accès'));
          await confirm(t, 'Révoquer');
        },
        'Accès révoqué.',
      ),
      (
        'Renvoyer l’invitation',
        (WidgetTester t) async {
          await t.tap(drawnEmail(_pending));
          await settleMocks(t);
          await t.tap(find.textContaining('Renvoyer l’invitation'));
        },
        'Invitation renvoyée.',
      ),
    ]) {
      // Gone, and on its way out: a closed sheet stays mounted while it
      // slides down.
      for (final (state, wait) in const [
        ('gone', Duration(milliseconds: 600)),
        ('still sliding down', Duration(milliseconds: 60)),
      ]) {
        testWidgets('Équipe › $name, the sheet $state', (tester) async {
          await open(tester, const TeamScreen());
          _held.gate = Completer();
          await ask(tester);
          await settleMocks(tester);
          expect(_held.asked, 1, reason: 'the scenario');

          await closeTheSheet(tester);
          await tester.pump(wait);
          await answerNow(tester);

          expect(tester.takeException(), isNull);
          expect(find.byType(TeamScreen), findsOneWidget);
          expect(find.text('Changer le rôle'), findsNothing);
          expect(find.widgetWithText(SnackBar, said), findsOneWidget);
        });
      }

      testWidgets('Équipe › $name, the sheet still open: it closes', (
        tester,
      ) async {
        await open(tester, const TeamScreen());
        _held.gate = Completer();
        await ask(tester);
        await settleMocks(tester);
        expect(find.text('Changer le rôle'), findsOneWidget);
        await answerNow(tester);

        expect(tester.takeException(), isNull);
        expect(find.byType(TeamScreen), findsOneWidget);
        expect(find.text('Changer le rôle'), findsNothing);
        expect(find.widgetWithText(SnackBar, said), findsOneWidget);
      });
    }
  });

  // Built again as it leaves with its page, whose context answers no more.
  for (final (name, openIt) in [
    ('the member’s actions', openMember),
    (
      'the invitation',
      (WidgetTester t) async {
        await t.tap(find.text('Inviter un membre'));
        await settleMocks(t);
      },
    ),
  ]) {
    testWidgets('Équipe, $name open as its page goes: nothing breaks', (
      tester,
    ) async {
      await open(tester, const TeamScreen());
      await openIt(tester);
      expect(find.byType(BottomSheet), findsOneWidget, reason: 'the scenario');
      router.go('/pro/dashboard');
      await settleMocks(tester, rounds: 2);
      expect(tester.takeException(), isNull);
      expect(find.byType(BottomSheet), findsNothing);
    });
  }

  // Closing the sheet does not cancel the switch, and it ends where it always
  // did: the new salon's « Accueil », or « Journée » for a Collaborateur. The
  // pop closed the page under it instead — the last one included.
  group('Mes salons closed by hand, the switch done: the other salon’s first '
      'page, whatever is on screen', () {
    const staffSalon = SalonId('provider3');

    setUp(() {
      MockData.teamMembers.add(
        TeamMember(
          id: 'tm_jean_provider3',
          providerId: staffSalon,
          email: _owner,
          role: TeamRole.staff,
          status: TeamMemberStatus.active,
          invitedAt: DateTime.utc(2026, 7),
          accountId: 'provider_user1',
          acceptedAt: DateTime.utc(2026, 7, 2),
        ),
      );
    });

    /// « Mes salons », opened from a page with nothing under it.
    Future<void> openPicker(WidgetTester tester) async {
      await open(tester, const ProProfileScreen());
      router.go('/pro/screen');
      await settleMocks(tester, rounds: 2);
      await tester.tap(find.text('Mes salons'));
      await settleMocks(tester, rounds: 2);
      pro.holdSwitch = true;
      _held.gate = Completer();
    }

    Finder row(String salon) => find.descendant(
      of: find.byType(BottomSheet),
      matching: find.text(salon),
    );

    for (final (state, wait) in const [
      ('gone', Duration(milliseconds: 600)),
      ('still sliding down', Duration(milliseconds: 60)),
    ]) {
      for (final (salon, id, page, label) in const [
        ('Beauté Divine', SalonId('provider2'), '/pro/dashboard', 'ACCUEIL'),
        ('Spa Relax', staffSalon, '/pro/staff', 'JOURNÉE'),
      ]) {
        testWidgets('$label, the sheet $state', (tester) async {
          await openPicker(tester);
          await tester.tap(row(salon));
          await settleMocks(tester);
          expect(session.isLoading, isTrue, reason: 'the scenario');
          await tester.tap(find.byTooltip('Fermer'));
          await tester.pump();
          await tester.pump(wait);
          expect(find.byType(ProProfileScreen), findsOneWidget);
          await answerNow(tester);

          expect(tester.takeException(), isNull);
          expect(session.activeSalonId, id);
          expect(at(), page);
          expect(find.text(label), findsOneWidget);
          expect(find.byType(ProProfileScreen), findsNothing);
        });
      }
    }

    testWidgets('a page opened meanwhile was reading the salon just left: it '
        'goes too', (tester) async {
      await openPicker(tester);
      await tester.tap(row('Beauté Divine'));
      await settleMocks(tester);
      await tester.tap(find.byTooltip('Fermer'));
      await settleMocks(tester, rounds: 2);
      unawaited(router.push('/pro/photos'));
      await settleMocks(tester, rounds: 2);
      expect(
        find.bySemanticsLabel('Supprimer la photo'),
        findsNWidgets(_photos.length),
        reason: 'the scenario',
      );
      await answerNow(tester);

      expect(tester.takeException(), isNull);
      expect(find.byType(ProPhotosScreen), findsNothing);
      expect(find.text('ACCUEIL'), findsOneWidget);
    });

    testWidgets('one salon tapped twice is asked once: a page opened after it '
        'stays', (tester) async {
      await openPicker(tester);
      final first = _held.gate!;
      await tester.tap(row('Beauté Divine'));
      await settleMocks(tester);
      final second = _held.gate = Completer();
      await tester.tap(row('Beauté Divine'));
      await settleMocks(tester);
      first.complete();
      await settleMocks(tester, rounds: 3);
      expect(find.text('ACCUEIL'), findsOneWidget, reason: 'the scenario');
      unawaited(router.push('/pro/photos'));
      await settleMocks(tester, rounds: 2);
      second.complete();
      await settleMocks(tester, rounds: 3);

      expect(find.byType(ProPhotosScreen), findsOneWidget);
    });

    testWidgets('two chosen one after the other, both answered: the last one’s '
        'page', (tester) async {
      await openPicker(tester);
      await tester.tap(row('Spa Relax'));
      await settleMocks(tester);
      final first = _held.gate!;
      final second = _held.gate = Completer();
      await tester.tap(row('Beauté Divine'));
      await settleMocks(tester);
      await tester.tap(find.byTooltip('Fermer'));
      await settleMocks(tester, rounds: 2);

      first.complete();
      await settleMocks(tester, rounds: 3);
      expect(at(), '/pro/staff', reason: 'the scenario: the first one');
      second.complete();
      await settleMocks(tester, rounds: 3);

      expect(tester.takeException(), isNull);
      expect(session.activeSalonId, 'provider2');
      expect(at(), '/pro/dashboard');
    });

    // The page it leads to is the one under it: going there replaces nothing,
    // and only the sheet's own closing takes it away.
    testWidgets('left open over « Accueil » itself: the sheet closes', (
      tester,
    ) async {
      await open(tester, const ProProfileScreen());
      router.go('/pro/dashboard');
      await settleMocks(tester, rounds: 2);
      unawaited(showSalonPicker(tester.element(find.text('ACCUEIL'))));
      await settleMocks(tester, rounds: 2);
      await tester.tap(row('Beauté Divine'));
      await settleMocks(tester, rounds: 4);

      expect(tester.takeException(), isNull);
      expect(session.activeSalonId, 'provider2');
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text('ACCUEIL'), findsOneWidget);
    });

    testWidgets('left open, the tapped row scrolled away: the sheet closes', (
      tester,
    ) async {
      pro.manySalons = true;
      addTearDown(() => pro.manySalons = false);
      await openPicker(tester);
      await tester.tap(row('Beauté Divine'));
      await settleMocks(tester);
      await tester.drag(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.byType(ListView),
        ),
        const Offset(0, -1500),
      );
      await settleMocks(tester, rounds: 2);
      expect(row('Beauté Divine'), findsNothing, reason: 'the scenario');
      await answerNow(tester);

      expect(tester.takeException(), isNull);
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text('ACCUEIL'), findsOneWidget);
    });
  });

  // ---- « Annuler », which outlives the page -------------------------------

  group('« Annuler » puts it back in the list it left, or nowhere', () {
    for (final (name, screen, delete, label, said, whole) in [
      (
        'Photo supprimée',
        const ProPhotosScreen() as Widget,
        (WidgetTester t) =>
            t.tap(find.bySemanticsLabel('Supprimer la photo').first),
        'Supprimer la photo',
        'Photo supprimée',
        _photos as List<Object>,
      ),
      (
        'Avant/après supprimé',
        const ProBeforeAfterScreen() as Widget,
        (WidgetTester t) => t.tap(find.text('Supprimer').first),
        'Supprimer la paire',
        'Avant/après supprimé',
        _pairs as List<Object>,
      ),
    ]) {
      Future<void> deleteIt(WidgetTester tester) async {
        await open(tester, screen);
        await delete(tester);
        await confirm(tester, label);
        await settleMocks(tester);
        expect(pro.saved, hasLength(1), reason: 'the scenario');
        expect(find.widgetWithText(SnackBar, said), findsOneWidget);
      }

      Future<void> undo(WidgetTester tester) async {
        expect(find.text('Annuler').hitTestable(), findsOneWidget);
        await tester.tap(find.text('Annuler'));
        await settleMocks(tester, rounds: 2);
      }

      testWidgets('$name: at once, the whole list, in its place', (
        tester,
      ) async {
        await deleteIt(tester);
        await undo(tester);
        expect(pro.saved, hasLength(2));
        expect(pro.saved.last.$2, whole);
      });

      // The save sends the WHOLE list, and the switch emptied the one on hand.
      testWidgets('$name: once she is in another of her salons, the first one '
          'keeps its list, and she is told', (tester) async {
        await deleteIt(tester);
        await tester.runAsync(
          () => session.switchSalon(const SalonId('provider2')),
        );
        router.go('/pro/dashboard');
        await settleMocks(tester, rounds: 2);
        expect(session.activeSalonId, 'provider2', reason: 'the scenario');
        await undo(tester);

        expect(
          pro.saved,
          hasLength(1),
          reason: 'the list was replaced by ${pro.saved.last.$2}',
        );
        expect(
          find.widgetWithText(SnackBar, 'Restauration impossible.'),
          findsOneWidget,
        );
      });

      testWidgets('$name: tapped by the next person on that very list, '
          'nothing', (tester) async {
        await deleteIt(tester);
        await theNextPersonSignsIn(tester);
        unawaited(router.push('/pro/screen'));
        await settleMocks(tester, rounds: 2);
        await undo(tester);
        expect(pro.saved, hasLength(1));
        router.go('/pro/dashboard');
        await settleMocks(tester, rounds: 2);
        expectUntouched(tester);
      });

      testWidgets('$name: tapped by the next person, nothing', (tester) async {
        await deleteIt(tester);
        await theNextPersonSignsIn(tester);
        await undo(tester);

        expect(pro.saved, hasLength(1));
        expectUntouched(tester);
      });

      testWidgets('$name: an earlier deletion lands while the question is '
          'open — the one she asked about goes, and comes back', (
        tester,
      ) async {
        Future<void> deleteFirstOf(int index) async {
          final buttons = name == 'Photo supprimée'
              ? find.bySemanticsLabel('Supprimer la photo')
              : find.text('Supprimer');
          await tester.tap(buttons.at(index));
          await settleMocks(tester);
        }

        await open(tester, screen);
        _held.gate = Completer();
        await deleteFirstOf(0);
        await confirm(tester, label);
        await deleteFirstOf(1);
        await answerNow(tester);
        await confirm(tester, label);
        await settleMocks(tester);
        expect(pro.saved.last.$2, whole.skip(2), reason: 'the second one goes');
        await undo(tester);
        expect(pro.saved.last.$2, whole.skip(1));
      });

      testWidgets('$name: the salon changed while the question was open, '
          'nothing is sent, and she is told', (tester) async {
        await open(tester, screen);
        await delete(tester);
        await settleMocks(tester);
        await tester.runAsync(
          () => session.switchSalon(const SalonId('provider2')),
        );
        await confirm(tester, label);
        await settleMocks(tester);

        expect(tester.takeException(), isNull);
        expect(pro.saved, isEmpty);
        expect(
          find.widgetWithText(SnackBar, 'Suppression impossible.'),
          findsOneWidget,
        );
      });

      testWidgets('$name: refused, she is told — and nobody else is', (
        tester,
      ) async {
        await deleteIt(tester);
        _held
          ..gate = Completer()
          ..refuse = true;
        await undo(tester);
        expect(pro.saved, hasLength(2), reason: 'the scenario: asked');
        await answerNow(tester);
        expect(
          find.widgetWithText(SnackBar, 'Refusé par le serveur'),
          findsOneWidget,
        );
        await tester.pump(const Duration(seconds: 7));
        await settleMocks(tester);
        expect(find.byType(SnackBar), findsNothing);

        _held.refuse = false;
        await delete(tester);
        await confirm(tester, label);
        await settleMocks(tester);
        _held
          ..gate = Completer()
          ..refuse = true;
        await undo(tester);
        await theNextPersonSignsIn(tester);
        await answerNow(tester);
        expectUntouched(tester);
      });
    }
  });

  // ---- The page it was asked from -----------------------------------------

  // `Navigator.pop` closes what is on TOP. A page left by « Retour », or a
  // sheet closed by hand, stays mounted while it slides out: `mounted` is
  // true, and closing « itself » then closes what was under it — the last
  // page included.
  group('a page that closes itself once the server answered, left meanwhile: '
      'the one under it stays', () {
    Future<void> tapText(WidgetTester tester, String label) async {
      final target = find.text(label).last;
      await tester.ensureVisible(target);
      await tester.pump();
      await tester.tap(target);
      await settleMocks(tester);
    }

    Future<void> openAvailabilityDay(WidgetTester tester) async {
      final day = find.widgetWithText(ListTile, 'Mardi');
      await tester.scrollUntilVisible(
        day,
        300,
        scrollable: find
            .descendant(
              of: find.byType(AvailabilityScreen),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.tap(
        find.descendant(of: day, matching: find.byTooltip('Modifier')),
      );
      await settleMocks(tester);
    }

    final future = AppClock.now().add(const Duration(days: 30));

    final pages =
        <
          ({
            String name,
            Widget screen,
            Future<void> Function(WidgetTester) ask,
            String said,
            // What is under the page that closes itself.
            Finder under,
          })
        >[
          for (final (action, id, said) in const [
            ('Accepter', _pendingBooking, 'Rendez-vous accepté'),
            ('Rejeter', _pendingBooking, 'Rendez-vous rejeté'),
            ('Marquer comme terminé', _confirmedBooking, 'Rendez-vous terminé'),
          ])
            (
              name: 'Détails › $action',
              screen: ProAppointmentDetailScreen(appointmentId: id),
              ask: (t) => tapText(t, action),
              said: said,
              under: find.text('ACCUEIL'),
            ),
          (
            name: 'Détails › Marquer comme absent',
            screen: const ProAppointmentDetailScreen(
              appointmentId: _confirmedBooking,
            ),
            ask: (t) async {
              await tapText(t, 'Marquer comme absent');
              await confirm(t, 'Marquer absent');
            },
            said: 'Marqué comme absent',
            under: find.text('ACCUEIL'),
          ),
          (
            name: 'Réservation › Créer le rendez-vous',
            screen: ProManualBookingScreen(
              initialDateTime: future,
              initialClientPhone: '+2250708091011',
            ),
            ask: (t) async {
              await t.tap(find.text('Coupe Homme').first);
              await t.pump();
              await tapText(t, 'Créer le rendez-vous');
            },
            said: 'Rendez-vous créé',
            under: find.text('ACCUEIL'),
          ),
          (
            name: 'Profil du salon › Enregistrer',
            screen: const ProSalonProfileScreen(),
            ask: (t) => tapText(t, 'Enregistrer'),
            said: 'Profil enregistré',
            under: find.text('ACCUEIL'),
          ),
          (
            name: 'Un service › Enregistrer',
            screen: const ServiceFormScreen(serviceId: 'service1'),
            ask: (t) => tapText(t, 'Enregistrer'),
            said: 'Service enregistré',
            under: find.text('ACCUEIL'),
          ),
          (
            name: 'Un service › Supprimer',
            screen: const ServiceFormScreen(serviceId: 'service1'),
            ask: (t) async {
              await tapText(t, 'Supprimer le service');
              await confirm(t, 'Supprimer le service');
            },
            said: 'Service supprimé',
            under: find.text('ACCUEIL'),
          ),
          (
            name: 'Un employé › Enregistrer',
            screen: const ArtistFormScreen(artistId: 'artist1'),
            ask: (t) => tapText(t, 'Enregistrer'),
            said: 'Employé enregistré',
            under: find.text('ACCUEIL'),
          ),
          (
            name: 'Un employé › Supprimer',
            screen: const ArtistFormScreen(artistId: 'artist1'),
            ask: (t) async {
              await tapText(t, 'Supprimer l’employé');
              await confirm(t, 'Supprimer l’employé');
            },
            said: 'Employé supprimé',
            under: find.text('ACCUEIL'),
          ),
          (
            name: 'Les heures d’un jour › Enregistrer',
            screen: const AvailabilityScreen(),
            ask: (t) async {
              await openAvailabilityDay(t);
              await tapText(t, 'Enregistrer');
            },
            said: 'Horaires enregistrés',
            under: find.byType(AvailabilityScreen),
          ),
          (
            name: 'Les heures d’un jour › Copier',
            screen: const AvailabilityScreen(),
            ask: (t) async {
              await openAvailabilityDay(t);
              await tapText(t, 'Copier sur les autres jours');
              await confirm(t, 'Copier');
            },
            said: 'Horaires copiés sur tous les jours',
            under: find.byType(AvailabilityScreen),
          ),
        ];

    for (final page in pages) {
      testWidgets(page.name, (tester) async {
        await open(tester, page.screen);
        _held.gate = Completer();
        await page.ask(tester);
        expect(_held.asked, 1, reason: 'the scenario: asked, not answered');

        await tester.tap(find.byType(BackButton).last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
        await answerNow(tester);

        expect(tester.takeException(), isNull);
        expect(page.under, findsOneWidget);
      });

      testWidgets('${page.name}: the control, nobody left — it closes', (
        tester,
      ) async {
        await open(tester, page.screen);
        _held.gate = Completer();
        await page.ask(tester);
        await answerNow(tester);

        expect(tester.takeException(), isNull);
        expect(page.under, findsOneWidget);
        expect(find.widgetWithText(SnackBar, page.said), findsOneWidget);
      });
    }

    final sheets =
        <
          ({
            String name,
            Widget screen,
            Future<void> Function(WidgetTester) ask,
            // What she then sees, the sheet having closed itself.
            Finder then,
          })
        >[
          (
            name: 'Clients › Ajouter un client',
            screen: const ClientListScreen(),
            ask: (t) async {
              await tapText(t, 'Ajouter un client');
              await t.enterText(
                find
                    .descendant(
                      of: find.byType(BottomSheet),
                      matching: find.byType(TextField),
                    )
                    .first,
                'Awa',
              );
              await t.enterText(
                find.descendant(
                  of: find.byType(IntlPhoneField),
                  matching: find.byType(TextFormField),
                ),
                '0708091011',
              );
              await t.pump();
              await tapText(t, 'Ajouter');
            },
            // What the sheet answered: the card it made opens.
            then: find.text('FICHE sc1'),
          ),
          (
            name: 'Une fiche › Tags',
            screen: const ClientDetailScreen(clientId: 'sc1'),
            ask: (t) async {
              await t.tap(find.text('Modifier').last);
              await settleMocks(t);
              await tapText(t, 'Enregistrer');
            },
            then: find.byType(ClientDetailScreen),
          ),
          (
            name: 'Équipe › Inviter un membre',
            screen: const TeamScreen(),
            ask: (t) async {
              await tapText(t, 'Inviter un membre');
              await t.enterText(find.byType(TextField).first, 'ama@b.com');
              await t.pump();
              await tapText(t, 'Continuer');
              await tapText(t, 'Manager');
              await tapText(t, 'Envoyer l’invitation');
            },
            then: find.widgetWithText(SnackBar, 'Invitation envoyée.'),
          ),
        ];

    for (final sheet in sheets) {
      testWidgets(sheet.name, (tester) async {
        await open(tester, sheet.screen);
        _held.gate = Completer();
        await sheet.ask(tester);
        expect(_held.asked, 1, reason: 'the scenario: asked, not answered');

        await tester.tapAt(const Offset(400, 20));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
        expect(
          find.byType(BottomSheet),
          findsOneWidget,
          reason: 'still sliding down',
        );
        await answerNow(tester);

        expect(tester.takeException(), isNull);
        expect(find.byType(BottomSheet), findsNothing);
        expect(find.byType(sheet.screen.runtimeType), findsOneWidget);
      });

      testWidgets('${sheet.name}: the control, nobody left — it closes', (
        tester,
      ) async {
        await open(tester, sheet.screen);
        _held.gate = Completer();
        await sheet.ask(tester);
        await answerNow(tester);

        expect(tester.takeException(), isNull);
        expect(find.byType(BottomSheet), findsNothing);
        expect(sheet.then, findsOneWidget);
      });
    }

    // A tapped notification opens over what is on screen.
    for (final (name, screen, ask) in [
      (
        'a page',
        const ArtistFormScreen(artistId: 'artist1') as Widget,
        (WidgetTester t) => tapText(t, 'Enregistrer'),
      ),
      (
        'the number’s sheet',
        const ClientDetailScreen(clientId: 'sc3') as Widget,
        (WidgetTester t) async {
          await t.tap(find.widgetWithText(TextButton, 'Modifier'));
          await settleMocks(t);
          await t.enterText(
            find.descendant(
              of: find.byType(IntlPhoneField),
              matching: find.byType(TextFormField),
            ),
            '0708091011',
          );
          await t.pump();
          await tapText(t, 'Enregistrer');
        },
      ),
    ]) {
      testWidgets('$name, another page opened over it meanwhile: that one '
          'stays', (tester) async {
        await open(tester, screen);
        _held.gate = Completer();
        await ask(tester);
        expect(_held.asked, 1, reason: 'the scenario: asked, not answered');
        unawaited(router.push('/pro/photos'));
        await settleMocks(tester, rounds: 2);
        await answerNow(tester);

        expect(tester.takeException(), isNull);
        expect(find.byType(ProPhotosScreen), findsOneWidget);

        // Found again under it: saved, and « Enregistrer » has nothing to ask.
        if (screen is! ClientDetailScreen) return;
        await tester.tap(find.byType(BackButton).last);
        await settleMocks(tester, rounds: 2);
        expect(find.byType(BottomSheet), findsOneWidget);
        await tapText(tester, 'Enregistrer');
        expect(_held.asked, 1);
        expect(find.byType(BottomSheet), findsNothing);
      });
    }

    for (final (how, number, linked) in const [
      // Aïcha Koné's, sc1.
      ('refused', '0700000001', false),
      ('the card linked meanwhile', '0708091099', true),
    ]) {
      testWidgets(
        'the number’s sheet, $how under another page: that one stays, '
        'and the sheet waits under it',
        (tester) async {
          clients.phoneRefusal = linked ? 'client_linked' : null;
          addTearDown(() => clients.phoneRefusal = null);
          await open(tester, const ClientDetailScreen(clientId: 'sc3'));
          await tester.tap(find.widgetWithText(TextButton, 'Modifier'));
          await settleMocks(tester);
          await tester.enterText(
            find.descendant(
              of: find.byType(IntlPhoneField),
              matching: find.byType(TextFormField),
            ),
            number,
          );
          await tester.pump();
          _held.gate = Completer();
          await tapText(tester, 'Enregistrer');
          expect(_held.asked, 1, reason: 'the scenario');
          unawaited(router.push('/pro/photos'));
          await settleMocks(tester, rounds: 2);
          await answerNow(tester);
          expect(find.byType(ProPhotosScreen), findsOneWidget);

          await tester.tap(find.byType(BackButton).last);
          await settleMocks(tester, rounds: 2);
          expect(find.byType(BottomSheet), findsOneWidget);
          expect(
            find.textContaining('Ce numéro est déjà sur la fiche'),
            linked ? findsNothing : findsOneWidget,
            reason: 'why it was refused is there on the way back',
          );
        },
      );
    }

    testWidgets(
      'the number’s sheet closed under the save, refused as it slides '
      'out: nothing is written on it',
      (tester) async {
        clients.phoneRefusal = 'invalid_phone';
        addTearDown(() => clients.phoneRefusal = null);
        await open(tester, const ClientDetailScreen(clientId: 'sc3'));
        await tester.tap(find.widgetWithText(TextButton, 'Modifier'));
        await settleMocks(tester);
        await tester.enterText(
          find.descendant(
            of: find.byType(IntlPhoneField),
            matching: find.byType(TextFormField),
          ),
          '0708091077',
        );
        await tester.pump();
        _held.gate = Completer();
        await tapText(tester, 'Enregistrer');
        expect(_held.asked, 1, reason: 'the scenario');

        // Not « retour », which waits for the answer: a pop from code.
        Navigator.of(tester.element(find.byType(BottomSheet))).pop();
        await tester.pump();
        _held.gate!.complete();
        await tester.pump(const Duration(milliseconds: 30));
        await tester.pump(const Duration(milliseconds: 30));
        expect(find.byType(BottomSheet), findsOneWidget, reason: 'sliding out');
        expect(
          find.text('Saisissez un numéro de téléphone valide.'),
          findsNothing,
        );
        await settleMocks(tester);
        expect(find.byType(ClientDetailScreen), findsOneWidget);
      },
    );
  });
}
