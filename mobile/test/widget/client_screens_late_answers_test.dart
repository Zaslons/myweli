import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:myweli/core/access/account_scope.dart';
import 'package:myweli/core/auth/open_sign_in.dart';
import 'package:myweli/core/constants/failure_messages.dart';
import 'package:myweli/core/di/dependency_injection.dart';
import 'package:myweli/core/push/push_registration.dart';
import 'package:myweli/core/utils/app_clock.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/main.dart';
import 'package:myweli/models/api_response.dart';
import 'package:myweli/models/appointment.dart';
import 'package:myweli/models/messaging.dart';
import 'package:myweli/models/notification_preferences.dart';
import 'package:myweli/models/provider.dart' as models;
import 'package:myweli/models/review.dart';
import 'package:myweli/models/review_page.dart';
import 'package:myweli/models/user.dart';
import 'package:myweli/providers/auth_provider.dart';
import 'package:myweli/screens/appointments/appointment_detail_screen.dart';
import 'package:myweli/screens/booking/booking_confirmation_screen.dart';
import 'package:myweli/screens/profile/data_export_screen.dart';
import 'package:myweli/screens/profile/edit_profile_screen.dart';
import 'package:myweli/screens/profile/email_change_screen.dart';
import 'package:myweli/screens/profile/notification_preferences_screen.dart';
import 'package:myweli/screens/profile/profile_screen.dart';
import 'package:myweli/screens/providers/provider_detail_screen.dart';
import 'package:myweli/screens/providers/salon_reviews_screen.dart';
import 'package:myweli/services/interfaces/push_notification_service_interface.dart';
import 'package:myweli/services/mock/mock_appointment_service.dart';
import 'package:myweli/services/mock/mock_auth_service.dart';
import 'package:myweli/services/mock/mock_data.dart';
import 'package:myweli/services/mock/mock_device_registration_service.dart';
import 'package:myweli/services/mock/mock_favorites_service.dart';
import 'package:myweli/services/mock/mock_image_upload_service.dart';
import 'package:myweli/services/mock/mock_locality_service.dart';
import 'package:myweli/services/mock/mock_messaging_service.dart';
import 'package:myweli/services/mock/mock_notification_service.dart';
import 'package:myweli/services/mock/mock_provider_service.dart';
import 'package:myweli/services/mock/mock_push_notification_service.dart';
import 'package:myweli/services/mock/mock_review_service.dart';
import 'package:myweli/widgets/booking/deposit_payment_sheet.dart';
import 'package:myweli/widgets/common/app_button.dart';
import 'package:myweli/widgets/common/app_snack_bar.dart';
import 'package:myweli/widgets/common/brand_loader.dart';
import 'package:myweli/widgets/common/session_ended_notice.dart';
import 'package:myweli/widgets/common/settings_tile.dart';
import 'package:myweli/widgets/provider/heart_after_sign_in.dart';
import 'package:myweli/widgets/provider/provider_card.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/pump_app.dart';
import '../support/secure_storage.dart';
import '../support/settle.dart';
import '../support/sign_in.dart';
import '../support/surface.dart';

/// The one answer a test holds: what it was asked for waits on [gate], then is
/// taken or refused. The mocks below act on nobody — who is signed in when the
/// server answers is exactly what these tests are about.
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

class _Auth extends MockAuthService {
  /// With a number, as everyone has past the sign-in's phone step: without one
  /// « Confirmer » asks for it and books nothing
  /// (docs/design/client-phone-for-salon.md §3.5).
  @override
  Future<ApiResponse<User>> verifyEmailOtp(String email, String code) async =>
      _withNumber(await super.verifyEmailOtp(email, code));

  /// …and the server's account has it too (« Confirmer » reads it again).
  @override
  Future<ApiResponse<User>> refreshCurrentUser() async =>
      _withNumber(await super.refreshCurrentUser());

  static ApiResponse<User> _withNumber(ApiResponse<User> r) {
    final user = r.data;
    return user == null
        ? r
        : ApiResponse.success(user.copyWith(phoneNumber: '+2250700000909'));
  }

  int signOuts = 0;

  /// « Déconnexion » waits for the server (F3): this holds it.
  Completer<void>? signOutHold;

  /// The phone's storage refuses: the account stays signed in.
  bool signOutFails = false;

  @override
  Future<void> logout() async {
    signOuts++;
    await signOutHold?.future;
    if (signOutFails) throw StateError('the storage refuses');
    await super.logout();
  }

  @override
  Future<ApiResponse<void>> deleteAccount() => _held.answer(null);

  User? edited;

  @override
  Future<ApiResponse<User>> updateUser({
    String? name,
    String? avatarUrl,
    String? phone,
  }) => _held.answer(edited!);

  @override
  Future<ApiResponse<User>> confirmEmailChange(
    String email,
    String code, {
    String? currentCode,
  }) => _held.answer(edited!);
}

class _Appointments extends MockAppointmentService {
  /// The account's bookings, whoever asks; null: the held answer.
  bool holdList = false;

  @override
  Future<ApiResponse<List<Appointment>>> getUserAppointments({
    AppointmentStatus? status,
  }) => holdList
      ? _held.answer([MockData.appointments.first])
      : Future.value(ApiResponse.success(const []));

  /// Whether the reads from here on reach nobody: what a page then shows
  /// after a write is what the write's ANSWER gave the store.
  var readsReachNobody = false;

  @override
  Future<ApiResponse<Appointment>> getAppointmentById(String id) async {
    if (readsReachNobody) throw const SocketException('no network');
    final held = MockData.appointments.firstWhere((a) => a.id == id);
    return ApiResponse.success(
      cancelled.contains(id)
          ? held.copyWith(status: AppointmentStatus.cancelled)
          : held,
    );
  }

  /// The bookings this server cancelled: every read of one says so. The
  /// store reads a booking again behind an accepted write
  /// (docs/design/booking-reads-and-answers.md §3), and a server that had
  /// just cancelled it does not answer « en attente ».
  final cancelled = <String>{};

  @override
  Future<ApiResponse<void>> cancelAppointment(String id) async {
    final answer = await _held.answer<void>(null);
    if (answer.success) cancelled.add(id);
    return answer;
  }

  @override
  Future<ApiResponse<Appointment>> rescheduleAppointment({
    required String id,
    required DateTime newDateTime,
  }) => _held.answer(MockData.appointments.firstWhere((a) => a.id == id));

  @override
  Future<ApiResponse<String>> uploadDepositScreenshot({
    required String source,
  }) async => ApiResponse.success('key');

  /// The booking each capture was attached to.
  final proofs = <String>[];

  @override
  Future<ApiResponse<Appointment>> submitDeposit({
    required String appointmentId,
    required String screenshotKey,
  }) {
    proofs.add(appointmentId);
    return _held.answer(
      MockData.appointments.firstWhere((a) => a.id == appointmentId),
    );
  }

  @override
  Future<ApiResponse<String>> depositScreenshotUrl({
    required String appointmentId,
  }) =>
      _held.answer('asset:assets/images/providers/salon_excellence_photo.png');

  /// The keys the bookings were sent under: one booking, one key. And the
  /// notes they carried to the salon.
  final bookingKeys = <String?>[];
  final bookingNotes = <String?>[];

  @override
  Future<ApiResponse<Appointment>> bookAppointment({
    required SalonId providerId,
    required List<String> serviceIds,
    required DateTime appointmentDateTime,
    String? artistId,
    String? notes,
    double depositAmount = 0,
    String? depositScreenshotUrl,
    String? idempotencyKey,
  }) {
    bookingKeys.add(idempotencyKey);
    bookingNotes.add(notes);
    // With the deposit its salon asks for, as the server sets it: « Confirmer »
    // opens the deposit sheet on the booking's own figure
    // (docs/design/client-book-then-deposit.md §3).
    final first = MockData.appointments.first;
    return _held.answer(
      first.copyWith(
        depositAmount: depositAmount,
        balanceDue: first.totalPrice - depositAmount,
      ),
    );
  }
}

class _Favorites extends MockFavoritesService {
  /// The account's favourites when they are read.
  List<models.Provider> salons = const [];

  @override
  Future<ApiResponse<List<models.Provider>>> getFavoriteProviders(
    String userId,
  ) async => ApiResponse.success(salons);

  @override
  Future<ApiResponse<bool>> addFavorite(String userId, SalonId providerId) =>
      _held.answer(true);

  @override
  Future<ApiResponse<bool>> removeFavorite(String userId, SalonId providerId) =>
      _held.answer(true);
}

class _Reviews extends MockReviewService {
  static final review = Review(
    id: 'r1',
    providerId: const SalonId('provider1'),
    userId: 'u1',
    userName: 'Kouassi',
    rating: 1,
    text: 'Injurieux',
    createdAt: DateTime.utc(2026, 10, 1),
  );

  @override
  Future<ApiResponse<ReviewPage>> getProviderReviews(
    SalonId providerId, {
    int page = 1,
    int pageSize = 20,
  }) async => ApiResponse.success(
    ReviewPage(items: [review], page: 1, pageSize: 20, total: 1),
  );

  @override
  Future<ApiResponse<void>> reportReview(String reviewId, {String? reason}) =>
      _held.answer(null);

  @override
  Future<ApiResponse<Review>> submitReview(Review review) =>
      _held.answer(review);
}

class _Notifications extends MockNotificationService {
  @override
  Future<ApiResponse<NotificationPreferences>> updatePreferences({
    bool? reminders,
    bool? marketing,
    bool? push,
  }) => _held.answer(const NotificationPreferences());
}

class _Upload extends MockImageUploadService {
  void Function(double)? progress;

  @override
  Future<ApiResponse<String>> uploadImage({
    required String source,
    void Function(double progress)? onProgress,
  }) {
    progress = onProgress;
    return _held.answer(source);
  }
}

/// This phone's registration, held when asked to: a round trip with the
/// server, which nothing limits.
class _Devices extends MockDeviceRegistrationService {
  Completer<void>? gate;

  @override
  Future<ApiResponse<bool>> register(String token, String platform) async {
    await gate?.future;
    return super.register(token, platform);
  }
}

/// What the phone says of its notifications, held when asked to: between the
/// answer to a booking and the page that goes.
class _Push extends MockPushNotificationService {
  _Push() : super(initial: PushPermissionStatus.granted);

  Completer<void>? gate;

  @override
  Future<PushPermissionStatus> permissionStatus() async {
    await gate?.future;
    return super.permissionStatus();
  }
}

class _Messages extends MockMessagingService {
  /// Whose phone a booking's confirmation was sent to.
  final sentTo = <String>[];

  @override
  Future<ApiResponse<OutboundMessage>> send({
    required String recipientPhone,
    required MessageTemplate template,
    Map<String, String> params = const {},
    MessageChannel preferred = MessageChannel.whatsApp,
  }) {
    sentTo.add(recipientPhone);
    return super.send(
      recipientPhone: recipientPhone,
      template: template,
      params: params,
      preferred: preferred,
    );
  }
}

const _awa = 'awa@myweli.test';
const _binta = 'binta@myweli.test';
const _upcoming = 'held-upcoming';
const _done = 'held-done';
const _owed = 'held-owed';
const _sent = 'held-sent';

Appointment _booking(
  String id,
  AppointmentStatus status, {
  int days = 3,
  double deposit = 0,
  String? proof,
}) => Appointment(
  id: id,
  userId: 'user1',
  providerId: const SalonId('provider1'),
  serviceIds: const ['service1'],
  appointmentDate: AppClock.now().add(Duration(days: days)),
  status: status,
  totalPrice: 20000,
  depositAmount: deposit,
  balanceDue: 20000 - deposit,
  depositScreenshotUrl: proof,
  depositMobileMoneyNumber: deposit > 0 ? '+2250707123456' : null,
  createdAt: AppClock.now().subtract(const Duration(days: 2)),
  providerName: 'Salon Excellence',
  providerStatus: 'active',
);

/// docs/design/consumer-account-scope.md §12 — what a screen of the CLIENT app
/// does with an answer that comes back once the person who asked has left, or
/// once the page or the sheet it was asked from is closed. The twin of
/// `pro_screens_late_answers_test.dart`.
///
/// One thing is this app's own: **a page can outlive its account.** When the
/// server ends a session, the sign-in opens over the page and comes back to it
/// — for whoever signed in. `mounted` is true there, for the next person. And
/// for the same one, who is the ordinary case: what she asked is still hers.
///
/// The app's real stores, two real accounts of the mock, one held answer.
void main() {
  final auth = _Auth();
  final appointments = _Appointments();
  final favorites = _Favorites();
  final push = _Push();
  final devices = _Devices();
  final upload = _Upload();
  final messages = _Messages();

  setUpAll(() async {
    await initializeDateFormatting('fr_FR', null);
    stubSecureStorage();
    // The salon page's pictures ask the phone for its cache: a temporary one.
    final cache = Directory.systemTemp.createTempSync('late_answers');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => cache.path,
        );
    serviceLocator
      ..authService = auth
      ..appointmentService = appointments
      ..favoritesService = favorites
      ..reviewService = _Reviews()
      ..notificationService = _Notifications()
      ..providerService = MockProviderService()
      ..localityService = MockLocalityService()
      ..messagingService = messages
      ..reviewImageUploadService = MockImageUploadService()
      ..avatarImageUploadService = upload
      ..pushNotificationService = push
      ..pushRegistration = PushRegistration(push: push, devices: devices);
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AccountScope.clear();
    MockData.resetAppointments();
    MockData.appointments.addAll([
      _booking(_upcoming, AppointmentStatus.confirmed),
      _booking(_done, AppointmentStatus.completed, days: -3),
      _booking(_owed, AppointmentStatus.pending, deposit: 6000),
      _booking(_sent, AppointmentStatus.pending, deposit: 6000, proof: 'key'),
    ]);
    _held.reset();
    appointments
      ..cancelled.clear()
      ..readsReachNobody = false
      ..holdList = false
      ..bookingKeys.clear()
      ..bookingNotes.clear()
      ..proofs.clear();
    favorites.salons = const [];
    devices.gate = null;
    push
      ..gate = null
      ..setStatus(PushPermissionStatus.granted);
    auth
      ..signOuts = 0
      ..signOutHold = null
      ..signOutFails = false;
  });
  tearDown(SignInGate.reset);

  late AuthProvider session;
  late GoRouter router;

  /// Where the person is: the stack's LAST route, pushed or not.
  String at() => router.state.uri.toString();

  // On the test's own clock: what a sign-in starts (a screen reading again)
  // then ends with it.
  Future<void> signIn(WidgetTester tester, String email) async {
    unawaited(session.requestEmailOtp(email));
    await settleMocks(tester);
    unawaited(session.verifyEmailOtp(email, MockAuthService.demoOtp));
    await settleMocks(tester, rounds: 2);
    expect(session.user?.email, email, reason: 'the scenario');
    // What the server answers to an edit of theirs.
    auth.edited = session.user!.copyWith(name: 'Nom modifié');
  }

  Future<void> signOut(WidgetTester tester) async {
    unawaited(session.logout());
    await settleMocks(tester, rounds: 2);
  }

  Widget salonCard({required bool isGrid}) => Scaffold(
    body: Center(
      child: SizedBox(
        width: 320,
        height: 300,
        child: ProviderCard(
          provider: MockData.providers.first,
          isGrid: isGrid,
          onTap: null,
        ),
      ),
    ),
  );

  /// Awa, on « Accueil », with [screen] opened over it. [notice]: the app's own
  /// root listener, which says a session has ended. [overAnother]: with a page
  /// between the two, so that closing one too many is seen.
  Future<void> open(
    WidgetTester tester,
    Widget screen, {
    bool notice = false,
    bool overAnother = false,
  }) async {
    pinSurface(tester, size: const Size(800, 2400));
    router = GoRouter(
      initialLocation: '/home',
      routes: [
        GoRoute(
          path: '/home',
          builder: (_, _) => const Scaffold(body: Text('ACCUEIL')),
        ),
        GoRoute(
          path: '/login',
          builder: (_, _) => const Scaffold(body: Text('CONNEXION')),
        ),
        GoRoute(
          path: '/bookings',
          builder: (_, _) => const Scaffold(body: Text('RENDEZ-VOUS')),
        ),
        GoRoute(
          path: '/elsewhere',
          builder: (_, _) => const Scaffold(body: Text('AILLEURS')),
        ),
        GoRoute(path: '/screen', builder: (_, _) => screen),
      ],
    );
    await auth.expireSession(); // nobody, whoever the last test left in
    session = AuthProvider();
    await settleMocks(tester);
    await signIn(tester, _awa);
    await tester.pumpWidget(
      wrapApp(
        routerConfig: router,
        providers: consumerAppProviders(session),
        builder: notice
            ? (_, child) => SessionEndedNotice(router: router, child: child!)
            : null,
      ),
    );
    await settleMocks(tester);
    if (overAnother) {
      unawaited(router.push('/elsewhere'));
      await settleMocks(tester);
    }
    unawaited(router.push('/screen'));
    await settleMocks(tester, rounds: 4);
  }

  /// « Déconnexion », then the next person signs in on the same phone.
  Future<void> theNextPersonSignsIn(WidgetTester tester) async {
    await signOut(tester);
    router.go('/home');
    await settleMocks(tester, rounds: 2);
    await signIn(tester, _binta);
    await settleMocks(tester, rounds: 2);
  }

  /// The session ends on the server; the sign-in opens over the page, which
  /// stays, and [email] signs in there (consumer-signin-push.md §2.7).
  Future<void> signInOverThePage(WidgetTester tester, String email) async {
    await auth.expireSession();
    await tester.pump();
    expect(session.isAuthenticated, isFalse, reason: 'the scenario');
    unawaited(router.push('/login'));
    await settleMocks(tester, rounds: 2);
    await signIn(tester, email);
    router.pop();
    await settleMocks(tester, rounds: 2);
  }

  Future<void> theNextPersonSignsInOverThePage(WidgetTester tester) =>
      signInOverThePage(tester, _binta);

  Future<void> sheSignsInAgainOverThePage(WidgetTester tester) =>
      signInOverThePage(tester, _awa);

  Future<void> answerNow(WidgetTester tester) async {
    final gate = _held.gate!;
    _held.gate = null;
    gate.complete();
    await settleMocks(tester, rounds: 3);
  }

  /// Hers: signed in, where she was, with nothing said over it.
  void expectUntouched(WidgetTester tester, {required String where}) {
    expect(tester.takeException(), isNull);
    expect(session.user?.email, _binta, reason: 'she was signed out');
    expect(at(), where, reason: 'she was taken elsewhere');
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

  Finder button(String text) =>
      find.byWidgetPredicate((w) => w is AppButton && w.text == text);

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

  // ---- Said on the app's one messenger ------------------------------------

  // What asks the server and answers on the messenger of the whole app, which
  // outlives the page: what is done there to ask, and what it says to the
  // person who did.
  final sites =
      <
        ({
          String name,
          Widget screen,
          Future<void> Function(WidgetTester) ask,
          String done,
          String refused,
        })
      >[
        (
          name: 'Profil › Supprimer mon compte',
          screen: const ProfileScreen(),
          ask: deleteAccount,
          done: 'Compte supprimé',
          refused: 'Refusé par le serveur',
        ),
        (
          name: 'Les avis › Signaler',
          screen: const SalonReviewsScreen(providerId: SalonId('provider1')),
          ask: (t) async {
            await t.tap(find.widgetWithText(TextButton, 'Signaler').first);
            await confirm(t, 'Signaler');
          },
          done: 'Merci. Notre équipe va examiner cet avis.',
          refused: 'Le signalement a échoué. Réessayez.',
        ),
        (
          name: 'Un salon › le cœur',
          screen: const ProviderDetailScreen(providerId: SalonId('provider1')),
          ask: (t) => t.tap(find.byTooltip('Ajouter aux favoris')),
          done: 'Ajouté aux favoris',
          refused: 'Refusé par le serveur',
        ),
        (
          name: 'Une carte de salon › le cœur',
          screen: salonCard(isGrid: true),
          ask: (t) => t.tap(find.byIcon(Icons.favorite_border)),
          done: 'Ajouté aux favoris',
          refused: 'Refusé par le serveur',
        ),
        (
          name: 'Une ligne de salon › le cœur',
          screen: salonCard(isGrid: false),
          ask: (t) => t.tap(find.byIcon(Icons.favorite_border)),
          done: 'Ajouté aux favoris',
          refused: 'Refusé par le serveur',
        ),
      ];

  for (final site in sites) {
    for (final refuse in [false, true]) {
      final how = refuse ? 'refused' : 'done';

      Future<void> ask(WidgetTester tester) async {
        await open(tester, site.screen);
        _held
          ..gate = Completer()
          ..refuse = refuse;
        await site.ask(tester);
        await settleMocks(tester);
        expect(_held.asked, 1, reason: 'the scenario: asked, not answered');
      }

      testWidgets('${site.name}, $how after she signed out: nothing of it '
          'reaches the next person', (tester) async {
        await ask(tester);
        await theNextPersonSignsIn(tester);
        await answerNow(tester);
        expectUntouched(tester, where: '/home');
      });

      // Not « Profil »: while a deletion is out, the end of its session waits
      // for it.
      if (!site.name.startsWith('Profil')) {
        testWidgets('${site.name}, $how after the next person signed in over '
            'the page: nothing of it reaches them', (tester) async {
          await ask(tester);
          await theNextPersonSignsInOverThePage(tester);
          await answerNow(tester);
          expectUntouched(tester, where: '/screen');
        });

        testWidgets('${site.name}, $how after she signed in again over the '
            'page: she is told', (tester) async {
          await ask(tester);
          await sheSignsInAgainOverThePage(tester);
          await answerNow(tester);
          final bar = tester.widget<SnackBar>(find.byType(SnackBar));
          expect(
            bar.backgroundColor,
            (refuse ? SnackKind.error : SnackKind.success).color,
          );
        });
      }

      // Signed out, and nobody after her: she is the one looking, and must not
      // believe done what was refused.
      testWidgets('${site.name}, $how once she signed out: she is told, while '
          'nobody else came in', (tester) async {
        await ask(tester);
        await signOut(tester);
        router.go('/elsewhere');
        await settleMocks(tester, rounds: 2);
        expect(find.byType(SnackBar), findsNothing, reason: 'the scenario');
        await answerNow(tester);

        expect(tester.takeException(), isNull);
        expect(at(), '/elsewhere', reason: 'she is where she went since');
        // A store forgets its sentence with the account, and says the generic
        // one; the deletion keeps its own.
        if (!refuse || site.name.startsWith('Profil')) {
          expect(
            find.widgetWithText(SnackBar, refuse ? site.refused : site.done),
            findsOneWidget,
          );
        }
        expect(
          find.byType(SnackBarAction),
          findsNothing,
          reason: 'an « Annuler » she can no longer use',
        );
        final bar = tester.widget<SnackBar>(find.byType(SnackBar));
        expect(
          bar.backgroundColor,
          (refuse ? SnackKind.error : SnackKind.success).color,
        );
      });

      // The control, and the reason a `mounted` check is not the fix: the page
      // is gone, the person is not.
      testWidgets('${site.name}, $how once she is elsewhere in the app: she is '
          'told', (tester) async {
        await ask(tester);
        router.go('/elsewhere');
        await settleMocks(tester, rounds: 2);
        await answerNow(tester);

        expect(tester.takeException(), isNull);
        expect(
          find.widgetWithText(SnackBar, refuse ? site.refused : site.done),
          findsOneWidget,
        );
        expect(
          find.byType(SnackBarAction),
          site.name.contains('le cœur') && !refuse
              ? findsOneWidget
              : findsNothing,
          reason: '« Annuler » takes a heart back, not a refusal',
        );
        if (site.name.startsWith('Profil') && !refuse) {
          expect(session.isAuthenticated, isFalse);
          expect(at(), '/home', reason: 'decision 208');
        } else {
          expect(session.user?.email, _awa);
          expect(at(), '/elsewhere');
        }
      });
    }
  }

  testWidgets('a heart she still can take back keeps its « Annuler »', (
    tester,
  ) async {
    await open(tester, salonCard(isGrid: true));
    await tester.tap(find.byIcon(Icons.favorite_border));
    await settleMocks(tester, rounds: 2);
    expect(_held.asked, 1);
    await tester.tap(find.widgetWithText(SnackBarAction, 'Annuler'));
    await settleMocks(tester, rounds: 2);
    expect(_held.asked, 2);
    expect(find.byIcon(Icons.favorite_border), findsOneWidget);
  });

  testWidgets('« Annuler » left on screen, and the next person signed in over '
      'it: it takes nothing out of THEIR favourites', (tester) async {
    await open(tester, salonCard(isGrid: true));
    await tester.tap(find.byIcon(Icons.favorite_border));
    await settleMocks(tester, rounds: 2);
    final undo = tester
        .widget<SnackBar>(find.byType(SnackBar))
        .action!
        .onPressed;
    await theNextPersonSignsInOverThePage(tester);
    undo();
    await settleMocks(tester);
    expect(_held.asked, 1);
  });

  // The toggle reads the favourites first when they were not read yet.
  testWidgets('an empty heart on a salon that was a favourite: what is said is '
      'what was done', (tester) async {
    favorites.salons = [MockData.providers.first];
    await open(tester, salonCard(isGrid: true));
    await tester.tap(find.byIcon(Icons.favorite_border));
    await settleMocks(tester, rounds: 2);
    expect(find.widgetWithText(SnackBar, 'Retiré des favoris'), findsOneWidget);
  });

  // ---- A heart tapped by a guest, applied after the sign-in ----------------

  group('a heart applied after the sign-in (consumer-signin-push.md §2.8)', () {
    /// A guest's tap; Awa signs in; the server has the salon to add.
    Future<void> ask(WidgetTester tester, {required bool refuse}) async {
      await open(tester, const Scaffold(body: Text('SALONS')));
      await signOut(tester);
      await settleMocks(tester);
      final context = tester.element(find.text('SALONS'));
      _held
        ..gate = Completer()
        ..refuse = refuse;
      unawaited(
        heartAfterSignIn(
          router: router,
          messenger: ScaffoldMessenger.of(context),
          auth: session,
          favorites: context.read(),
          salonId: const SalonId('provider1'),
        ),
      );
      await settleMocks(tester);
      expect(at(), '/login?reason=heart', reason: 'the scenario');
      await signIn(tester, _awa);
      router.pop();
      SignInGate.answer(true);
      await settleMocks(tester, rounds: 2);
      expect(_held.asked, 1, reason: 'the scenario: asked, not answered');
    }

    for (final refuse in [false, true]) {
      testWidgets('${refuse ? 'refused' : 'added'} after she signed out: '
          'nothing of it reaches the next person', (tester) async {
        await ask(tester, refuse: refuse);
        await theNextPersonSignsIn(tester);
        await answerNow(tester);
        expectUntouched(tester, where: '/home');
      });
    }

    testWidgets('added once she signed out, nobody after her: it was added, '
        'and is said so', (tester) async {
      await ask(tester, refuse: false);
      await signOut(tester);
      await settleMocks(tester, rounds: 2);
      await answerNow(tester);
      expect(
        find.widgetWithText(SnackBar, 'Ajouté aux favoris'),
        findsOneWidget,
      );
      expect(find.byType(SnackBarAction), findsNothing);
    });

    testWidgets('the control: still there, she is told', (tester) async {
      await ask(tester, refuse: false);
      await answerNow(tester);
      expect(
        find.widgetWithText(SnackBar, 'Ajouté aux favoris'),
        findsOneWidget,
      );
      expect(find.widgetWithText(SnackBarAction, 'Annuler'), findsOneWidget);
    });
  });

  // ---- « Supprimer mon compte » says it is working -------------------------

  group('« Supprimer mon compte », the request out', () {
    final tile = find.widgetWithText(SettingsTile, 'Supprimer mon compte');

    /// The row says it is working, and answers no tap.
    bool working(WidgetTester tester) {
      final spins = find
          .descendant(of: tile, matching: find.byType(BrandLoader))
          .evaluate()
          .isNotEmpty;
      final row = tester.widget<ListTile>(
        find.descendant(of: tile, matching: find.byType(ListTile)),
      );
      expect(
        row.onTap == null,
        spins,
        reason: 'a row that spins is not tapped',
      );
      return spins;
    }

    Future<void> ask(WidgetTester tester, {bool notice = false}) async {
      await open(tester, const ProfileScreen(), notice: notice);
      expect(working(tester), isFalse);
      _held.gate = Completer();
      await deleteAccount(tester);
      expect(_held.asked, 1, reason: 'the scenario: asked, not answered');
    }

    testWidgets('its row says so, and one request for two taps', (
      tester,
    ) async {
      await ask(tester);
      expect(working(tester), isTrue);

      await tester.tap(tile, warnIfMissed: false);
      await settleMocks(tester);
      expect(find.text('Supprimer définitivement'), findsNothing);
      expect(_held.asked, 1);

      _held.refuse = true;
      await answerNow(tester);
      expect(
        find.widgetWithText(SnackBar, 'Refusé par le serveur'),
        findsOneWidget,
      );
      expect(working(tester), isFalse);
      await tester.tap(tile);
      await settleMocks(tester);
      expect(find.text('Supprimer définitivement'), findsOneWidget);
    });

    testWidgets('the question closed without an answer: nothing is asked', (
      tester,
    ) async {
      await open(tester, const ProfileScreen());
      await tester.tap(tile);
      await settleMocks(tester);
      await confirm(tester, 'Annuler');
      expect(find.text('Supprimer définitivement'), findsNothing);
      expect(_held.asked, 0);
      expect(session.user?.email, _awa);
    });

    testWidgets('two asked at once are one; the second has nothing to say', (
      tester,
    ) async {
      await open(tester, const ProfileScreen());
      _held.gate = Completer();
      final first = session.deleteAccount();
      final second = <Object?>[];
      unawaited(session.deleteAccount().then(second.add));
      await tester.pump();
      expect(_held.asked, 1);
      expect(second, [null], reason: 'answered at once, with nothing to say');
      await answerNow(tester);
      expect(await first, (refusal: null, signedOut: true));
    });

    testWidgets('« Profil » closed and opened again: it still says so', (
      tester,
    ) async {
      await ask(tester);
      router.go('/home');
      await settleMocks(tester);
      unawaited(router.push('/screen'));
      await settleMocks(tester, rounds: 2);
      expect(working(tester), isTrue);

      _held.refuse = true;
      await answerNow(tester);
      expect(working(tester), isFalse);
    });

    testWidgets('done on « Profil »: signed out, Accueil, and it says so', (
      tester,
    ) async {
      await ask(tester);
      await answerNow(tester);
      expect(session.isAuthenticated, isFalse);
      expect(at(), '/home');
      expect(find.widgetWithText(SnackBar, 'Compte supprimé'), findsOneWidget);
    });

    testWidgets('« Déconnexion » stays open to her: a slow request holds '
        'nobody in', (tester) async {
      await ask(tester);
      await tester.tap(button('Déconnexion'));
      await confirm(tester, 'Se déconnecter');
      await settleMocks(tester, rounds: 3);
      expect(session.isAuthenticated, isFalse);
      expect(at(), '/home');
      await answerNow(tester);
      expect(tester.takeException(), isNull);
      expect(auth.signOuts, 1);
    });

    // The sign-out waits for the server (F3). Whichever answers first, it is
    // not left running under the next person: it would end THEIR session.
    for (final refuse in [false, true]) {
      testWidgets('${refuse ? 'refused' : 'done'} while « Déconnexion » is '
          'still out: the sign-out ends first, then she is told', (
        tester,
      ) async {
        await ask(tester);
        _held.refuse = refuse;
        auth.signOutHold = Completer();
        await tester.tap(button('Déconnexion'));
        await confirm(tester, 'Se déconnecter');
        expect(auth.signOuts, 1, reason: 'the scenario: asked, not answered');
        await answerNow(tester);
        expect(
          session.isAuthenticated,
          isTrue,
          reason: 'nobody can sign in while a sign-out is still out',
        );

        auth.signOutHold!.complete();
        await settleMocks(tester, rounds: 4);
        expect(session.isAuthenticated, isFalse);
        expect(at(), '/home');
        expect(auth.signOuts, 1);
        expect(
          find.widgetWithText(
            SnackBar,
            refuse ? 'Refusé par le serveur' : 'Compte supprimé',
          ),
          findsOneWidget,
          reason: 'the last word is about the account, not the sign-out',
        );
      });
    }

    testWidgets('done while « Déconnexion » fails: the account is gone all the '
        'same', (tester) async {
      await ask(tester);
      auth
        ..signOutHold = Completer()
        ..signOutFails = true;
      await tester.tap(button('Déconnexion'));
      await confirm(tester, 'Se déconnecter');
      await answerNow(tester);
      auth.signOutHold!.complete();
      await settleMocks(tester, rounds: 2);
      expect(session.isAuthenticated, isFalse);
      expect(at(), '/home');
      expect(find.widgetWithText(SnackBar, 'Compte supprimé'), findsOneWidget);
    });

    testWidgets('the next person’s own row is theirs: free at once, and not '
        'freed by the late answer', (tester) async {
      await ask(tester);
      await theNextPersonSignsIn(tester);
      unawaited(router.push('/screen'));
      await settleMocks(tester, rounds: 2);
      expect(working(tester), isFalse);

      final theirs = Completer<void>();
      final late = _held.gate!;
      _held.gate = theirs;
      await deleteAccount(tester);
      expect(_held.asked, 2, reason: 'the scenario: their own request');
      late.complete();
      await settleMocks(tester, rounds: 2);
      expect(working(tester), isTrue);
      expect(session.user?.email, _binta);

      theirs.complete();
      await settleMocks(tester, rounds: 3);
      expect(session.isAuthenticated, isFalse, reason: 'theirs was answered');
      expect(at(), '/home');
    });

    testWidgets('a request that breaks gives the row back, and says it', (
      tester,
    ) async {
      await ask(tester);
      _held.gate!.completeError(StateError('broken'));
      _held.gate = null;
      await settleMocks(tester, rounds: 2);
      expect(tester.takeException(), isNull);
      expect(working(tester), isFalse);
      expect(
        find.widgetWithText(SnackBar, kGenericErrorMessage),
        findsOneWidget,
      );
      expect(session.user?.email, _awa);
    });

    testWidgets('a request that breaks after she left says it to nobody', (
      tester,
    ) async {
      await ask(tester);
      await theNextPersonSignsIn(tester);
      _held.gate!.completeError(StateError('broken'));
      _held.gate = null;
      await settleMocks(tester, rounds: 2);
      expectUntouched(tester, where: '/home');
    });

    testWidgets('refused once the next person came and left: not a word', (
      tester,
    ) async {
      await ask(tester);
      _held.refuse = true;
      await theNextPersonSignsIn(tester);
      await signOut(tester);
      await settleMocks(tester, rounds: 2);
      await answerNow(tester);
      expect(find.byType(SnackBar), findsNothing);
      expect(at(), '/home');
    });

    // The server ends every session of an account it deletes: the one she
    // opened meanwhile too.
    for (final refuse in [false, true]) {
      testWidgets('${refuse ? 'refused' : 'done'} once she signed in again: '
          '${refuse ? 'she stays in' : 'she is signed out'}, and is told', (
        tester,
      ) async {
        await ask(tester);
        _held.refuse = refuse;
        await signOut(tester);
        router.go('/elsewhere');
        await settleMocks(tester);
        await signIn(tester, _awa);
        await answerNow(tester);
        await settleMocks(tester, rounds: 2);
        expect(session.user?.email, refuse ? _awa : null);
        expect(auth.signOuts, refuse ? 1 : 2, reason: 'the phone forgets it');
        expect(at(), refuse ? '/elsewhere' : '/home');
        expect(
          find.widgetWithText(
            SnackBar,
            refuse ? 'Refusé par le serveur' : 'Compte supprimé',
          ),
          findsOneWidget,
        );
      });
    }

    testWidgets('the sign-in of the next person is not freed by the late '
        'answer', (tester) async {
      await ask(tester);
      await signOut(tester);
      router.go('/home');
      await settleMocks(tester);
      // Their code is being sent: « Continuer » waits, and « Fermer » too.
      final sending = session.requestEmailOtp(_binta);
      expect(session.isLoading, isTrue, reason: 'the scenario');
      _held.refuse = true;
      final gate = _held.gate!;
      _held.gate = null;
      gate.complete();
      await tester.pump(const Duration(milliseconds: 50));
      expect(session.isLoading, isTrue);
      await settleMocks(tester, rounds: 2);
      expect(await sending, isTrue);
      expect(
        session.error,
        isNull,
        reason: 'the sign-in form shows it under itself',
      );
    });

    testWidgets('done once she signed in again, and the phone’s storage '
        'refuses the sign-out: the account is gone all the same', (
      tester,
    ) async {
      await ask(tester);
      await signOut(tester);
      router.go('/home');
      await settleMocks(tester);
      await signIn(tester, _awa);
      auth.signOutFails = true;
      await answerNow(tester);
      await settleMocks(tester);
      expect(session.isAuthenticated, isFalse);
      expect(find.widgetWithText(SnackBar, 'Compte supprimé'), findsOneWidget);
    });

    // The word was typed by someone who is no longer here.
    testWidgets('confirmed by the next person, over the question of the one '
        'before: nothing is asked', (tester) async {
      await open(tester, const ProfileScreen());
      await tester.tap(tile);
      await settleMocks(tester);
      await tester.enterText(find.byType(TextField), 'SUPPRIMER');
      await tester.pump();
      await theNextPersonSignsInOverThePage(tester);
      await confirm(tester, 'Supprimer définitivement');
      expect(_held.asked, 0);
      expectUntouched(tester, where: '/screen');
    });

    // Heard by another of her requests first (her own answers before it ends
    // the session).
    testWidgets('refused because the session ended: the account leaves the '
        'screen, and she is told it was not done', (tester) async {
      await ask(tester, notice: true);
      _held.refuse = true;
      await auth.expireSession();
      await tester.pump();
      expect(session.isAuthenticated, isTrue, reason: 'the deletion is out');
      await answerNow(tester);
      expect(session.isAuthenticated, isFalse);
      expect(
        find.widgetWithText(SnackBar, 'Refusé par le serveur'),
        findsOneWidget,
      );
    });

    testWidgets('a session that ended under a deletion does not end the next '
        'person’s', (tester) async {
      await ask(tester, notice: true);
      await auth.expireSession();
      await tester.pump();
      await theNextPersonSignsIn(tester);
      await answerNow(tester);
      expectUntouched(tester, where: '/home');
    });
  });

  // ---- A page that outlives its account ------------------------------------

  // Asked on a page the next person can be handed: what is done there to ask,
  // and what it says to the person who did. [closes]: done, the page goes.
  final pages =
      <
        ({
          String name,
          Widget Function() screen,
          Future<void> Function(WidgetTester) ask,
          String? done,
          String? refused,
          bool closes,
        })
      >[
        (
          name: 'Un rendez-vous › Annuler',
          screen: () => const AppointmentDetailScreen(appointmentId: _upcoming),
          ask: (t) async {
            await t.tap(button('Annuler le rendez-vous'));
            await confirm(t, 'Annuler le rendez-vous');
          },
          done: 'Rendez-vous annulé',
          refused: 'Refusé par le serveur',
          closes: true,
        ),
        (
          name: 'Un rendez-vous › Reporter',
          screen: () => const AppointmentDetailScreen(appointmentId: _upcoming),
          ask: (t) async {
            await t.tap(button('Reporter'));
            await settleMocks(t, rounds: 3);
            // The screen answers the new time, as its own button does.
            Navigator.of(
              t.element(find.text('Choisissez un créneau').first),
            ).pop(AppClock.now().add(const Duration(days: 5)));
            await settleMocks(t);
          },
          done: 'Rendez-vous reporté',
          refused: 'Refusé par le serveur',
          closes: false,
        ),
        (
          name: 'Modifier le profil › Enregistrer',
          screen: () => const EditProfileScreen(),
          ask: (t) async {
            await t.enterText(find.byType(TextField).first, 'Awa Koné');
            await t.enterText(find.byType(TextField).last, '0707123456');
            await t.pump();
            await t.tap(button('Enregistrer'));
          },
          done: 'Profil mis à jour',
          refused: 'Refusé par le serveur',
          closes: true,
        ),
        (
          name: 'Modifier le profil › la photo',
          screen: () => const EditProfileScreen(),
          ask: (t) async {
            await t.tap(find.text('Ajouter une photo'));
            await pickImage(t);
          },
          done: null,
          refused: 'Refusé par le serveur',
          closes: false,
        ),
        (
          name: 'Préférences › un interrupteur',
          screen: () => const NotificationPreferencesScreen(),
          ask: (t) => t.tap(find.text('Offres & promotions')),
          done: null,
          refused: 'Refusé par le serveur',
          closes: false,
        ),
      ];

  for (final page in pages) {
    Future<void> ask(
      WidgetTester tester, {
      required bool refuse,
      bool overAnother = false,
    }) async {
      await open(tester, page.screen(), overAnother: overAnother);
      _held
        ..gate = Completer()
        ..refuse = refuse;
      await page.ask(tester);
      await settleMocks(tester);
      expect(_held.asked, 1, reason: 'the scenario: asked, not answered');
    }

    for (final refuse in [false, true]) {
      final how = refuse ? 'refused' : 'done';

      testWidgets('${page.name}, $how after the next person signed in over '
          'the page: nothing of it reaches them', (tester) async {
        await ask(tester, refuse: refuse);
        await theNextPersonSignsInOverThePage(tester);
        await answerNow(tester);
        expectUntouched(tester, where: '/screen');
      });

      testWidgets('${page.name}, $how after she signed in again over the page: '
          'she is told, as if she had never left', (tester) async {
        await ask(tester, refuse: refuse);
        await sheSignsInAgainOverThePage(tester);
        await answerNow(tester);
        expect(tester.takeException(), isNull);
        expect(at(), page.closes && !refuse ? '/home' : '/screen');
        final said = refuse ? page.refused : page.done;
        expect(
          find.byType(SnackBar),
          said == null ? findsNothing : findsOneWidget,
        );
        if (page.name.endsWith('la photo') && !refuse) {
          expect(_held.asked, 2, reason: 'sent, and saved on her profile');
        }
      });

      testWidgets('${page.name}, $how: the control, she is told', (
        tester,
      ) async {
        await ask(tester, refuse: refuse);
        await answerNow(tester);
        expect(tester.takeException(), isNull);
        final said = refuse ? page.refused : page.done;
        if (said == null) {
          expect(find.byType(SnackBar), findsNothing);
        } else {
          expect(find.widgetWithText(SnackBar, said), findsOneWidget);
        }
        expect(at(), page.closes && !refuse ? '/home' : '/screen');
      });
    }

    if (!page.closes) continue;

    // `Navigator.pop` closes what is on TOP: a page left by « Retour » stays
    // mounted while it slides out, and the one under it went with the answer.
    testWidgets('${page.name}, done as she leaves the page: the one under it '
        'stays', (tester) async {
      await ask(tester, refuse: false, overAnother: true);
      router.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      await answerNow(tester);
      expect(tester.takeException(), isNull);
      expect(at(), '/elsewhere', reason: 'the page under it was closed');
    });

    testWidgets('${page.name}, done under another page: that one stays', (
      tester,
    ) async {
      await ask(tester, refuse: false);
      unawaited(router.push('/elsewhere'));
      await settleMocks(tester, rounds: 2);
      await answerNow(tester);
      expect(tester.takeException(), isNull);
      expect(at(), '/elsewhere', reason: 'the page she opened was closed');
      expect(find.widgetWithText(SnackBar, page.done!), findsOneWidget);
    });
  }

  // A question waits for a person, and can outlive hers.
  testWidgets('« Annuler le rendez-vous ? », answered by the next person: '
      'nothing is asked', (tester) async {
    await open(tester, pages[0].screen());
    await tester.tap(button('Annuler le rendez-vous'));
    await settleMocks(tester);
    await theNextPersonSignsInOverThePage(tester);
    await confirm(tester, 'Annuler le rendez-vous');
    expect(_held.asked, 0);
    expectUntouched(tester, where: '/screen');
  });

  testWidgets('« Reporter », the new time chosen by the next person: nothing '
      'is asked', (tester) async {
    await open(tester, pages[1].screen());
    await tester.tap(button('Reporter'));
    await settleMocks(tester, rounds: 3);
    await theNextPersonSignsInOverThePage(tester);
    Navigator.of(
      tester.element(find.text('Choisissez un créneau').first),
    ).pop(AppClock.now().add(const Duration(days: 5)));
    await settleMocks(tester, rounds: 2);
    expect(_held.asked, 0);
  });

  testWidgets('Un rendez-vous › Annuler, done under another page: back on it, '
      'it is cancelled', (tester) async {
    await open(tester, pages[0].screen());
    _held.gate = Completer();
    await pages[0].ask(tester);
    unawaited(router.push('/elsewhere'));
    await settleMocks(tester, rounds: 2);
    // The read the store makes behind the cancellation reaches nobody: it is
    // the cancellation's own answer that marks the page under the other one.
    // Answered « annulé », that read repainted the page, and this passed
    // with the page left unmarked.
    appointments.readsReachNobody = true;
    await answerNow(tester);
    router.pop();
    await settleMocks(tester, rounds: 2);
    expect(at(), '/screen');
    expect(button('Annuler le rendez-vous'), findsNothing);
  });

  // Another of her requests heard the server end the session first, and the
  // root said so, with « Se connecter ».
  testWidgets('Modifier le profil, the session ended under the save: the way '
      'back in is not covered by a failure', (tester) async {
    await open(tester, const EditProfileScreen(), notice: true);
    _held
      ..gate = Completer()
      ..refuse = true;
    await pages[2].ask(tester);
    await settleMocks(tester);
    await auth.expireSession();
    await tester.pump();
    await answerNow(tester);
    expect(find.widgetWithText(SnackBar, kSessionEndedMessage), findsOneWidget);
    expect(find.widgetWithText(SnackBarAction, 'Se connecter'), findsOneWidget);
  });

  testWidgets('Modifier le profil, the photo of the one before is not shown '
      'going up on the next person’s', (tester) async {
    await open(tester, const EditProfileScreen());
    _held.gate = Completer();
    await pages[3].ask(tester);
    upload.progress!(0.4);
    expect(session.isUploadingAvatar, isTrue, reason: 'the scenario');
    await theNextPersonSignsInOverThePage(tester);
    expect(session.isUploadingAvatar, isFalse);
    upload.progress!(0.8);
    expect(session.avatarProgress, 0);

    // Theirs goes up: the late end of the other is not its end.
    final late = _held.gate!;
    _held.gate = Completer();
    await pages[3].ask(tester);
    expect(session.isUploadingAvatar, isTrue, reason: 'the scenario');
    late.complete();
    await settleMocks(tester);
    expect(session.isUploadingAvatar, isTrue);
    await answerNow(tester);
    expect(session.isUploadingAvatar, isFalse);
  });

  testWidgets('Modifier le profil, the save of the one before leaves the next '
      'person’s button alone', (tester) async {
    await open(tester, const EditProfileScreen());
    _held.gate = Completer();
    await pages[2].ask(tester);
    expect(session.isLoading, isTrue, reason: 'the scenario');
    await auth.expireSession();
    await tester.pump();
    expect(
      session.isLoading,
      isFalse,
      reason: 'every button of the sign-in waits for it, « Fermer » too',
    );
    await theNextPersonSignsInOverThePage(tester);
    expect(session.isLoading, isFalse, reason: 'their button was busy');

    final late = _held.gate!;
    _held.gate = Completer();
    await pages[2].ask(tester);
    await tester.pump();
    expect(session.isLoading, isTrue, reason: 'the scenario: their own save');
    late.complete();
    await tester.pump(const Duration(milliseconds: 50));
    expect(session.isLoading, isTrue, reason: 'freed by the other’s answer');
    await answerNow(tester);
    expect(session.isLoading, isFalse);
  });

  // ---- « Changer d’adresse e-mail » closes itself --------------------------

  group('Changer d’adresse e-mail, confirmed', () {
    Future<void> ask(WidgetTester tester) async {
      await open(tester, const EmailChangeScreen());
      await tester.enterText(
        find.byType(TextField).first,
        'nouvelle@myweli.test',
      );
      await tester.tap(button('Recevoir un code'));
      await settleMocks(tester, rounds: 2);
      for (final field in find.byType(TextField).evaluate()) {
        await tester.enterText(
          find.byWidget(field.widget),
          MockAuthService.demoOtp,
        );
      }
      await tester.pump();
      _held.gate = Completer();
      await tester.tap(button('Confirmer'));
      await settleMocks(tester);
      expect(_held.asked, 1, reason: 'the scenario: asked, not answered');
    }

    testWidgets('under another page: that one stays', (tester) async {
      await ask(tester);
      unawaited(router.push('/elsewhere'));
      await settleMocks(tester, rounds: 2);
      await answerNow(tester);
      expect(at(), '/elsewhere', reason: 'the page she opened was closed');
      expect(find.byType(SnackBar), findsOneWidget);
    });

    testWidgets('the control: it closes itself, and says it', (tester) async {
      await ask(tester);
      await answerNow(tester);
      expect(at(), '/home');
      expect(find.byType(SnackBar), findsOneWidget);
    });

    testWidgets('after she signed in again over it: it was done, and is not '
        'said to have failed', (tester) async {
      await ask(tester);
      await sheSignsInAgainOverThePage(tester);
      await answerNow(tester);
      expect(find.text(kGenericErrorMessage), findsNothing);
      expect(at(), '/home');
      expect(
        tester.widget<SnackBar>(find.byType(SnackBar)).backgroundColor,
        SnackKind.success.color,
      );
    });

    testWidgets('after the next person signed in over it: not a word, and the '
        'page is theirs', (tester) async {
      await ask(tester);
      await theNextPersonSignsInOverThePage(tester);
      await answerNow(tester);
      expectUntouched(tester, where: '/screen');
    });
  });

  // ---- The sheets ----------------------------------------------------------

  group('a sheet closed by hand while the answer is out: the page under it '
      'stays', () {
    final sheets =
        <
          ({
            String name,
            String booking,
            Future<void> Function(WidgetTester) ask,
            String said,
          })
        >[
          (
            name: 'Donner mon avis',
            booking: _done,
            ask: (t) async {
              await t.tap(button('Donner mon avis'));
              await settleMocks(t);
              await t.tap(find.byTooltip('Noter 5 étoiles'));
              await t.pump();
              await t.tap(button('Publier'));
              await t.pump();
            },
            said: 'Merci pour votre avis',
          ),
          (
            name: 'Envoyer l’acompte',
            booking: _owed,
            ask: (t) async {
              await t.tap(button('Envoyer l’acompte'));
              await settleMocks(t);
              await t.tap(find.text('Joindre une capture du paiement'));
              await pickImage(t);
              await t.tap(button('Envoyer l’acompte').last);
              await t.pump();
            },
            said: 'Acompte envoyé. En attente de confirmation du salon.',
          ),
        ];

    for (final sheet in sheets) {
      Future<void> ask(WidgetTester tester) async {
        await open(
          tester,
          AppointmentDetailScreen(appointmentId: sheet.booking),
        );
        _held.gate = Completer();
        await sheet.ask(tester);
        expect(_held.asked, 1, reason: 'the scenario: asked, not answered');
      }

      for (final (state, wait) in const [
        ('gone', Duration(milliseconds: 600)),
        ('still sliding down', Duration(milliseconds: 60)),
      ]) {
        testWidgets('${sheet.name}, the sheet $state', (tester) async {
          await ask(tester);
          // A tap beside it, as anyone does.
          await tester.tapAt(const Offset(400, 20));
          await tester.pump();
          await tester.pump(wait);
          await answerNow(tester);
          expect(tester.takeException(), isNull);
          expect(at(), '/screen', reason: 'the page under it was closed');
        });
      }

      for (final refuse in [false, true]) {
        testWidgets('${sheet.name}, ${refuse ? 'refused' : 'done'} after the '
            'next person signed in over it: not a word to them, and the sheet '
            'goes', (tester) async {
          await ask(tester);
          _held.refuse = refuse;
          await theNextPersonSignsInOverThePage(tester);
          await answerNow(tester);
          expectUntouched(tester, where: '/screen');
          expect(find.byType(BottomSheet), findsNothing);
        });
      }

      testWidgets('${sheet.name}, done under a page opened over it: that page '
          'stays, it is said, and she does not come back to the sheet', (
        tester,
      ) async {
        await ask(tester);
        unawaited(router.push('/elsewhere'));
        await settleMocks(tester, rounds: 2);
        await answerNow(tester);
        expect(tester.takeException(), isNull);
        expect(at(), '/elsewhere');
        expect(find.widgetWithText(SnackBar, sheet.said), findsOneWidget);
        router.pop();
        await settleMocks(tester, rounds: 2);
        expect(at(), '/screen');
        expect(find.byType(BottomSheet), findsNothing);
      });

      testWidgets('${sheet.name}, done after she signed in again over it: the '
          'sheet closes itself, and it is said', (tester) async {
        await ask(tester);
        await sheSignsInAgainOverThePage(tester);
        expect(find.byType(BottomSheet), findsOneWidget);
        await answerNow(tester);
        expect(at(), '/screen');
        expect(find.byType(BottomSheet), findsNothing);
        expect(find.widgetWithText(SnackBar, sheet.said), findsOneWidget);
      });

      testWidgets('${sheet.name}, refused: the sheet stays, with the reason', (
        tester,
      ) async {
        await ask(tester);
        _held.refuse = true;
        await answerNow(tester);
        expect(
          find.descendant(
            of: find.byType(BottomSheet),
            matching: find.text('Refusé par le serveur'),
          ),
          findsOneWidget,
        );
      });

      testWidgets('${sheet.name}: the control, the sheet closes itself and it '
          'is said', (tester) async {
        await ask(tester);
        await answerNow(tester);
        expect(at(), '/screen');
        expect(find.byType(BottomSheet), findsNothing);
        expect(find.widgetWithText(SnackBar, sheet.said), findsOneWidget);
      });
    }
  });

  group('a sheet with nothing asked yet', () {
    Future<void> write(WidgetTester tester) async {
      await open(tester, const AppointmentDetailScreen(appointmentId: _done));
      await tester.tap(button('Donner mon avis'));
      await settleMocks(tester);
      await tester.enterText(find.byType(TextField), 'Ce qu’Awa a écrit');
      await tester.pump();
    }

    testWidgets('goes when someone else signs in over it: what she wrote is '
        'not theirs to read', (tester) async {
      await write(tester);
      await theNextPersonSignsInOverThePage(tester);
      expect(find.text('Ce qu’Awa a écrit'), findsNothing);
      expect(find.byType(BottomSheet), findsNothing);
      expectUntouched(tester, where: '/screen');
    });

    testWidgets('stays when she signs in again: nothing she wrote is lost', (
      tester,
    ) async {
      await write(tester);
      await sheSignsInAgainOverThePage(tester);
      expect(find.text('Ce qu’Awa a écrit'), findsOneWidget);
    });
  });

  // ---- « Voir ma capture » -------------------------------------------------

  group('Voir ma capture, the deposit’s proof', () {
    Future<void> ask(WidgetTester tester) async {
      await open(tester, const AppointmentDetailScreen(appointmentId: _sent));
      _held.gate = Completer();
      await tester.tap(button('Voir ma capture'));
      await settleMocks(tester);
      expect(_held.asked, 1, reason: 'the scenario: asked, not answered');
    }

    testWidgets('answered after the next person signed in over the page: one’s '
        'payment is not shown to another', (tester) async {
      await ask(tester);
      await theNextPersonSignsInOverThePage(tester);
      await answerNow(tester);
      expect(find.byType(Dialog), findsNothing);
      expectUntouched(tester, where: '/screen');
    });

    testWidgets('refused after the next person signed in over the page: not a '
        'word', (tester) async {
      await ask(tester);
      _held.refuse = true;
      await theNextPersonSignsInOverThePage(tester);
      await answerNow(tester);
      expectUntouched(tester, where: '/screen');
    });

    testWidgets('answered under another page: it does not open over that one', (
      tester,
    ) async {
      await ask(tester);
      unawaited(router.push('/elsewhere'));
      await settleMocks(tester, rounds: 2);
      await answerNow(tester);
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('AILLEURS'), findsOneWidget);
    });

    testWidgets('the control: she sees it', (tester) async {
      await ask(tester);
      await answerNow(tester);
      expect(find.byType(Dialog), findsOneWidget);
    });
  });

  // ---- « Confirmer » a booking ---------------------------------------------

  group('Confirmer une réservation', () {
    final free = MockData.providers.firstWhere((p) => !p.depositRequired);
    final paid = MockData.providers.firstWhere((p) => p.depositRequired);
    const sent = 'Réservation envoyée · en attente de confirmation du salon';
    const sentPaid = 'Acompte envoyé · en attente de confirmation du salon';
    // Booked, the deposit still to send: « Plus tard », or no sheet at all.
    const owed = kBookedDepositOwed;
    final sheet = find.byType(BottomSheet);

    Future<void> openFor(WidgetTester tester, models.Provider salon) => open(
      tester,
      BookingConfirmationScreen(
        providerId: salon.id,
        serviceIds: [salon.services.first.id],
        appointmentDateTime: AppClock.now().add(const Duration(days: 3)),
      ),
    );

    bool busy(WidgetTester tester, Finder button) =>
        tester.widget<AppButton>(button).isLoading;

    final confirmButton = button('Confirmer la réservation');

    Future<void> ask(WidgetTester tester) async {
      await openFor(tester, free);
      _held.gate = Completer();
      await tester.tap(confirmButton);
      await settleMocks(tester);
      expect(_held.asked, 1, reason: 'the scenario: asked, not answered');
    }

    /// At a salon that asks for a deposit: the BOOKING is out, and nothing to
    /// pay with is on screen. The sheet opens once it is made (decision 416,
    /// docs/design/client-book-then-deposit.md).
    Future<void> askPaid(WidgetTester tester) async {
      await openFor(tester, paid);
      _held.gate = Completer();
      await tester.tap(confirmButton);
      await settleMocks(tester);
      expect(_held.asked, 1, reason: 'the scenario: asked, not answered');
      expect(sheet, findsNothing, reason: 'paying comes after the booking');
    }

    /// « Plus tard » on the deposit sheet that opened as the booking was made.
    Future<void> later(WidgetTester tester) async {
      expect(
        sheet,
        findsOneWidget,
        reason: 'the scenario: the deposit is asked',
      );
      await tester.tap(button('Plus tard'));
      await settleMocks(tester, rounds: 3);
      expect(sheet, findsNothing);
    }

    /// Her capture attached, and « Envoyer l’acompte » pressed.
    Future<void> sendProof(WidgetTester tester) async {
      await tester.tap(find.text('Joindre une capture du paiement'));
      await pickImage(tester);
      await tester.tap(button('Envoyer l’acompte'));
      await tester.pump();
    }

    for (final refuse in [false, true]) {
      testWidgets('${refuse ? 'refused' : 'made'} after the next person signed '
          'in over the page: nothing of it reaches them', (tester) async {
        push.setStatus(PushPermissionStatus.notDetermined);
        await ask(tester);
        _held.refuse = refuse;
        await theNextPersonSignsInOverThePage(tester);
        expect(busy(tester, confirmButton), isFalse, reason: 'theirs');
        await answerNow(tester);
        expectUntouched(tester, where: '/screen');
        expect(find.text('Activer les notifications'), findsNothing);
        expect(busy(tester, confirmButton), isFalse);
      });

      testWidgets('with a deposit, ${refuse ? 'refused' : 'made'} after the '
          'next person signed in over the page: nothing of it reaches them, her '
          'deposit least of all', (tester) async {
        await askPaid(tester);
        _held.refuse = refuse;
        await theNextPersonSignsInOverThePage(tester);
        expect(busy(tester, confirmButton), isFalse, reason: 'theirs');
        await answerNow(tester);
        expectUntouched(tester, where: '/screen');
        expect(sheet, findsNothing, reason: 'her deposit, asked of them');
        expect(busy(tester, confirmButton), isFalse);
      });
    }

    testWidgets('the next person signs in over her deposit sheet: it goes, and '
        'nothing of her booking reaches them', (tester) async {
      await askPaid(tester);
      await answerNow(tester);
      expect(sheet, findsOneWidget, reason: 'the scenario');
      await theNextPersonSignsInOverThePage(tester);
      expect(sheet, findsNothing);
      expectUntouched(tester, where: '/screen');
      expect(busy(tester, confirmButton), isFalse, reason: 'theirs');
      expect(appointments.proofs, isEmpty);
    });

    testWidgets('the one before answered while the next person books: their '
        'own button is not freed by it', (tester) async {
      await ask(tester);
      await theNextPersonSignsInOverThePage(tester);
      final late = _held.gate!;
      _held.gate = Completer();
      await tester.tap(confirmButton);
      await settleMocks(tester);
      expect(_held.asked, 2, reason: 'the scenario: their own booking');
      late.complete();
      await settleMocks(tester, rounds: 2);
      expect(busy(tester, confirmButton), isTrue);
      await answerNow(tester);
      await settleMocks(tester);
      expect(at(), '/bookings');
    });

    testWidgets('made after someone with a phone signed in over the page: the '
        'salon’s confirmation is not sent to THEIR number', (tester) async {
      await ask(tester);
      messages.sentTo.clear();
      await auth.expireSession();
      await tester.pump();
      unawaited(session.sendOtp(kConsumerPhone));
      await settleMocks(tester);
      unawaited(session.verifyOtp(kConsumerPhone, MockAuthService.demoOtp));
      await settleMocks(tester);
      expect(session.user?.phoneNumber, kConsumerPhone, reason: 'the scenario');
      await answerNow(tester);
      expect(messages.sentTo, isEmpty);
    });

    // The note goes to the salon with the booking.
    testWidgets('the note she wrote is hers: kept when she signs in again, '
        'gone for the next person', (tester) async {
      await openFor(tester, free);
      await tester.enterText(find.byType(TextField), 'Je suis enceinte');
      await sheSignsInAgainOverThePage(tester);
      expect(find.text('Je suis enceinte'), findsOneWidget);
      await theNextPersonSignsInOverThePage(tester);
      expect(find.text('Je suis enceinte'), findsNothing);
      // The page is theirs from then on, as it was hers.
      await tester.enterText(find.byType(TextField), 'Sans parfum');
      await signInOverThePage(tester, _binta);
      expect(find.text('Sans parfum'), findsOneWidget);
      await tester.tap(confirmButton);
      await settleMocks(tester, rounds: 2);
      expect(appointments.bookingNotes, ['Sans parfum']);
    });

    // The sheet is open: the booking IS made. It used to mean the opposite.
    testWidgets('the deposit’s sheet open, her session ends, and the sign-in '
        'over it is closed: she is told of the booking she made, once', (
      tester,
    ) async {
      await askPaid(tester);
      await answerNow(tester);
      expect(sheet, findsOneWidget, reason: 'the scenario');
      await auth.expireSession();
      await tester.pump();
      // « Fermer »: the notice closes the page under it too.
      router.go('/home');
      await settleMocks(tester, rounds: 3);
      expect(find.widgetWithText(SnackBar, owed), findsOneWidget);
      expect(appointments.bookingKeys, hasLength(1));
      expect(appointments.proofs, isEmpty);
    });

    // The defect of decision 416: « Payer avec Wave » stood before the booking,
    // so a refusal came AFTER the money. Now it comes before any way to pay.
    testWidgets('refused at a salon with a deposit: said on the page, the '
        'button is hers again, and no payment was ever offered', (
      tester,
    ) async {
      await askPaid(tester);
      _held.refuse = true;
      await answerNow(tester);
      expect(sheet, findsNothing);
      expect(find.text('Payer avec Wave'), findsNothing);
      expect(find.text('Copier'), findsNothing);
      expect(
        find.widgetWithText(SnackBar, 'Refusé par le serveur'),
        findsOneWidget,
      );
      expect(busy(tester, confirmButton), isFalse);
      expect(at(), '/screen');
      expect(_held.asked, 1, reason: 'one request: the booking, nothing else');
      expect(appointments.proofs, isEmpty);
    });

    testWidgets('refused while the sign-in is open: no « Se connecter » on top '
        'of it', (tester) async {
      await ask(tester);
      _held.refuse = true;
      await auth.expireSession();
      await tester.pump();
      unawaited(openSignIn(router));
      await settleMocks(tester, rounds: 2);
      await answerNow(tester);
      expect(
        find.widgetWithText(SnackBar, 'Erreur lors de la réservation'),
        findsOneWidget,
      );
      expect(find.byType(SnackBarAction), findsNothing);
    });

    // The ordinary case: the page is still hers, and so is the booking.
    Future<void> nothingMore(WidgetTester tester) async {}
    for (final (name, go, afterIt, said) in [
      ('', ask, nothingMore, sent),
      // Hers still: the deposit is asked of her, over her page.
      (' with its deposit', askPaid, later, owed),
    ]) {
      testWidgets('made$name after she signed in again over the page: one '
          'booking, and she is told', (tester) async {
        await go(tester);
        await sheSignsInAgainOverThePage(tester);
        await answerNow(tester);
        await afterIt(tester);
        await settleMocks(tester);
        expect(at(), '/bookings');
        expect(find.widgetWithText(SnackBar, said), findsOneWidget);
        expect(appointments.bookingKeys, hasLength(1));
      });

      testWidgets('made$name while she is at the sign-in: it is not taken from '
          'under her, and she is told once she is back', (tester) async {
        await go(tester);
        await auth.expireSession();
        await tester.pump();
        unawaited(openSignIn(router));
        await settleMocks(tester, rounds: 2);
        await answerNow(tester);
        expect(at(), startsWith('/login'));
        expect(find.byType(SnackBar), findsNothing);
        await signIn(tester, _awa);
        router.pop();
        SignInGate.answer(true);
        await settleMocks(tester, rounds: 4);
        await afterIt(tester);
        expect(at(), '/bookings');
        expect(find.widgetWithText(SnackBar, said), findsOneWidget);
      });

      testWidgets('made$name, and she closes the sign-in: she is told, and not '
          'taken to a page that asks her to sign in', (tester) async {
        await go(tester);
        await auth.expireSession();
        await tester.pump();
        unawaited(openSignIn(router));
        await settleMocks(tester, rounds: 2);
        await answerNow(tester);
        router.pop();
        SignInGate.answer(false);
        await settleMocks(tester, rounds: 4);
        expect(at(), '/screen');
        // Signed out, a capture could not be sent: no sheet, and she is told.
        expect(sheet, findsNothing);
        expect(find.widgetWithText(SnackBar, said), findsOneWidget);
      });

      // Silent, she would believe nothing was booked, and book again.
      for (final refuse in [false, true]) {
        testWidgets('${refuse ? 'refused' : 'made'}$name once she is elsewhere '
            'in the app: she is told', (tester) async {
          await go(tester);
          _held.refuse = refuse;
          router.go('/elsewhere');
          await settleMocks(tester, rounds: 2);
          await answerNow(tester);
          expect(tester.takeException(), isNull);
          expect(at(), '/elsewhere');
          expect(
            sheet,
            findsNothing,
            reason: 'over a page that is not its own',
          );
          expect(
            find.widgetWithText(
              SnackBar,
              refuse ? 'Refusé par le serveur' : said,
            ),
            findsOneWidget,
          );
        });
      }
    }

    testWidgets('made: one booking for two taps, until the page goes', (
      tester,
    ) async {
      await ask(tester);
      push.gate = Completer();
      await answerNow(tester);
      expect(at(), '/screen', reason: 'the scenario: the phone is asked');

      await tester.tap(confirmButton, warnIfMissed: false);
      await settleMocks(tester);
      expect(
        appointments.bookingKeys,
        hasLength(1),
        reason: 'a second booking, under a key of its own',
      );

      push.gate!.complete();
      await settleMocks(tester, rounds: 3);
      expect(at(), '/bookings');
      expect(find.widgetWithText(SnackBar, sent), findsOneWidget);
    });

    testWidgets('with a deposit: the same, under the sheet and after it', (
      tester,
    ) async {
      await askPaid(tester);
      push.gate = Completer();
      await answerNow(tester);
      expect(sheet, findsOneWidget, reason: 'the scenario');
      expect(busy(tester, confirmButton), isTrue, reason: 'under the sheet');
      await later(tester);
      expect(at(), '/screen', reason: 'the scenario: the phone is asked');

      await tester.tap(confirmButton, warnIfMissed: false);
      await settleMocks(tester);
      expect(
        appointments.bookingKeys,
        hasLength(1),
        reason: 'a second booking, under a key of its own',
      );
      expect(sheet, findsNothing);

      push.gate!.complete();
      await settleMocks(tester, rounds: 3);
      expect(at(), '/bookings');
      expect(find.widgetWithText(SnackBar, owed), findsOneWidget);
    });

    testWidgets('a registration the server never answers holds nobody', (
      tester,
    ) async {
      await ask(tester);
      devices.gate = Completer();
      await answerNow(tester);
      await settleMocks(tester);
      expect(at(), '/bookings');
    });

    // Her capture is still being sent; the page waits for it, and says what it
    // came to. The booking is made either way.
    for (final refuse in [false, true]) {
      testWidgets(
        'the sheet closed by hand while her capture is out, then '
        '${refuse ? 'refused: she is told the deposit is still to send' : 'sent: she is told so'}',
        (tester) async {
          await askPaid(tester);
          await answerNow(tester);
          _held
            ..gate = Completer()
            ..refuse = refuse;
          await sendProof(tester);
          expect(_held.asked, 2, reason: 'the scenario: the capture is out');
          await tester.tap(find.byTooltip('Fermer'));
          await settleMocks(tester, rounds: 2);
          expect(sheet, findsNothing, reason: 'the scenario');
          expect(busy(tester, confirmButton), isTrue);
          expect(at(), '/screen', reason: 'it waits for the capture');
          expect(find.byType(SnackBar), findsNothing);

          await answerNow(tester);
          await settleMocks(tester);
          expect(appointments.bookingKeys, hasLength(1));
          expect(appointments.proofs, ['appointment1']);
          expect(at(), '/bookings');
          expect(
            find.widgetWithText(SnackBar, refuse ? owed : sentPaid),
            findsOneWidget,
          );
        },
      );
    }

    testWidgets('her capture refused in the sheet, then closed by hand: it was '
        'said there, and she is told the deposit is still to send', (
      tester,
    ) async {
      await askPaid(tester);
      await answerNow(tester);
      _held.refuse = true;
      await sendProof(tester);
      await settleMocks(tester, rounds: 2);
      expect(find.text('Refusé par le serveur'), findsOneWidget);
      expect(sheet, findsOneWidget, reason: 'she can send it again');
      await tester.tap(find.byTooltip('Fermer'));
      await settleMocks(tester, rounds: 3);
      expect(at(), '/bookings');
      expect(find.widgetWithText(SnackBar, owed), findsOneWidget);
      expect(appointments.bookingKeys, hasLength(1));
    });

    testWidgets('her capture sent: the sheet goes, and she is told the deposit '
        'is with the salon — attached to the booking just made', (
      tester,
    ) async {
      await askPaid(tester);
      await answerNow(tester);
      await sendProof(tester);
      await settleMocks(tester, rounds: 3);
      expect(sheet, findsNothing);
      expect(at(), '/bookings');
      expect(find.widgetWithText(SnackBar, sentPaid), findsOneWidget);
      expect(appointments.proofs, ['appointment1']);
      expect(appointments.bookingKeys, hasLength(1));
    });

    testWidgets('the offer of notifications comes after the deposit, never '
        'over it', (tester) async {
      push.setStatus(PushPermissionStatus.notDetermined);
      await askPaid(tester);
      await answerNow(tester);
      expect(find.text(kDepositJustBooked), findsOneWidget, reason: 'asked');
      expect(find.text('Activer les notifications'), findsNothing);
      // Not `later`: the offer that follows is a sheet too.
      await tester.tap(button('Plus tard'));
      await settleMocks(tester, rounds: 3);
      expect(find.text(kDepositJustBooked), findsNothing);
      expect(find.text('Activer les notifications'), findsOneWidget);
    });

    testWidgets('the offer of notifications opens over this page only', (
      tester,
    ) async {
      push.setStatus(PushPermissionStatus.notDetermined);
      await ask(tester);
      unawaited(router.push('/elsewhere'));
      await settleMocks(tester, rounds: 2);
      await answerNow(tester);
      await settleMocks(tester);
      expect(find.text('Activer les notifications'), findsNothing);
      expect(at(), '/bookings');
    });

    testWidgets('…and the control: over this page, it does', (tester) async {
      push.setStatus(PushPermissionStatus.notDetermined);
      await ask(tester);
      await answerNow(tester);
      expect(find.text('Activer les notifications'), findsOneWidget);
      expect(at(), '/screen');
      await tester.tap(find.text('Plus tard'));
      await settleMocks(tester, rounds: 3);
      expect(at(), '/bookings');
    });

    testWidgets('refused: the button is hers again', (tester) async {
      await ask(tester);
      _held.refuse = true;
      await answerNow(tester);
      expect(
        find.widgetWithText(SnackBar, 'Refusé par le serveur'),
        findsOneWidget,
      );
      expect(find.byType(SnackBarAction), findsNothing, reason: 'signed in');
      await tester.tap(confirmButton);
      await settleMocks(tester);
      expect(_held.asked, 2);
    });
  });

  // ---- « Mes données » -----------------------------------------------------

  testWidgets('Mes données: the file of the one before is not made under the '
      'next person', (tester) async {
    appointments.holdList = true;
    _held.gate = Completer();
    await open(tester, const DataExportScreen());
    expect(_held.asked, 1, reason: 'the scenario: asked, not answered');
    final late = _held.gate!;
    _held.gate = null;

    await theNextPersonSignsInOverThePage(tester);
    expect(_held.asked, 2, reason: 'their own was read');
    expect(find.textContaining(_binta), findsWidgets, reason: 'the scenario');

    late.complete();
    await settleMocks(tester, rounds: 2);
    expect(find.textContaining(_awa), findsNothing);
    expect(find.textContaining(_binta), findsWidgets);
  });

  testWidgets('Mes données: the next person’s own read is not stopped by the '
      'late one', (tester) async {
    appointments.holdList = true;
    _held.gate = Completer();
    await open(tester, const DataExportScreen());
    final late = _held.gate!;
    _held.gate = Completer();
    await theNextPersonSignsInOverThePage(tester);
    expect(_held.asked, 2, reason: 'the scenario: theirs is out');
    late.complete();
    await settleMocks(tester, rounds: 2);
    expect(find.text('Réessayer'), findsNothing);
    await answerNow(tester);
    expect(find.textContaining(_binta), findsWidgets);
  });

  testWidgets('Mes données: the file on screen goes when someone signs in over '
      'it, whatever their own read comes to', (tester) async {
    appointments.holdList = true;
    await open(tester, const DataExportScreen());
    expect(find.textContaining(_awa), findsWidgets, reason: 'the scenario');
    _held
      ..refuse = true
      ..gate = Completer();
    await theNextPersonSignsInOverThePage(tester);
    expect(find.textContaining(_awa), findsNothing, reason: 'theirs is out');
    await answerNow(tester);
    expect(find.textContaining(_awa), findsNothing);
    expect(find.text('Copier mes données (JSON)'), findsNothing);
  });

  testWidgets(
    'Mes données, the session ended under the read, another page over '
    'it: back on it, there is a way out of the wait',
    (tester) async {
      appointments.holdList = true;
      _held.gate = Completer();
      await open(tester, const DataExportScreen());
      unawaited(router.push('/elsewhere'));
      await settleMocks(tester, rounds: 2);
      await auth.expireSession();
      await tester.pump();
      await answerNow(tester);
      router.pop();
      await settleMocks(tester, rounds: 2);
      expect(find.textContaining(_awa), findsNothing);
      expect(find.text('Réessayer'), findsOneWidget);
    },
  );
}
