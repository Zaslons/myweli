import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:myweli/core/auth/open_sign_in.dart';
import 'package:myweli/core/di/dependency_injection.dart';
import 'package:myweli/core/theme/app_theme.dart';
import 'package:myweli/core/utils/app_clock.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/models/api_response.dart';
import 'package:myweli/models/appointment.dart';
import 'package:myweli/models/provider.dart' as models;
import 'package:myweli/models/user.dart';
import 'package:myweli/providers/appointment_provider.dart';
import 'package:myweli/providers/auth_provider.dart';
import 'package:myweli/providers/locality_provider.dart';
import 'package:myweli/providers/messaging_provider.dart';
import 'package:myweli/providers/provider_provider.dart';
import 'package:myweli/screens/auth/login_screen.dart';
import 'package:myweli/screens/booking/booking_confirmation_screen.dart';
import 'package:myweli/screens/profile/edit_profile_screen.dart';
import 'package:myweli/services/mock/mock_appointment_service.dart';
import 'package:myweli/services/mock/mock_auth_service.dart';
import 'package:myweli/services/mock/mock_data.dart';
import 'package:myweli/services/mock/mock_locality_service.dart';
import 'package:myweli/services/mock/mock_messaging_service.dart';
import 'package:myweli/services/mock/mock_provider_service.dart';
import 'package:myweli/widgets/booking/booking_phone_line.dart';
import 'package:myweli/widgets/common/app_button.dart';
import 'package:myweli/widgets/common/inline_feedback.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fonts.dart';
import '../support/pump_app.dart';
import '../support/settle.dart';
import '../support/sign_in.dart';
import '../support/surface.dart';

/// The number the salon will see, on « Confirmer » in the client app
/// (decision 319 — docs/design/client-phone-for-salon.md §3.5): shown back, with
/// « Modifier »; asked for when there is none, and then nothing is booked.
const _lead = 'Le salon pourra vous joindre au';
const _ask = BookingPhoneLine.ask;

class _Bookings extends MockAppointmentService {
  Completer<void>? gate;
  final List<String?> notes = [];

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
  }) async {
    this.notes.add(notes);
    await gate?.future;
    return ApiResponse.error('Refusé pour l’essai');
  }
}

class _Auth extends MockAuthService {
  /// What the website changed on the account, answered by « the account as the
  /// server has it now » — null: what this phone has.
  User Function(User)? onServer;
  bool offline = false;
  Completer<void>? readGate;
  int reads = 0;

  @override
  Future<ApiResponse<User>> refreshCurrentUser() async {
    reads++;
    await readGate?.future;
    if (offline) return ApiResponse.error('Pas de connexion', code: 'network');
    final here = await super.refreshCurrentUser();
    final change = onServer;
    final user = here.data;
    return change == null || user == null
        ? here
        : ApiResponse.success(change(user));
  }

  /// The next person, signed in with Google, with no number on file.
  @override
  Future<ApiResponse<User>> signInWithGoogle() async => ApiResponse.success(
    User(
      id: 'someone-else',
      email: 'binta@test.com',
      authProvider: 'google',
      createdAt: DateTime(2026),
    ),
  );
}

void main() {
  final bookings = _Bookings();
  final account = _Auth();

  // The mock writes a changed number on its own list of people, which the
  // next test signs in from.
  final people = List.of(MockData.users);

  setUpAll(() async {
    // The widths below are read as a phone draws them.
    await loadRealFonts();
    await initializeDateFormatting('fr_FR', null);
    SharedPreferences.setMockInitialValues({});
    serviceLocator
      ..authService = account
      ..providerService = MockProviderService()
      ..appointmentService = bookings
      ..messagingService = MockMessagingService()
      ..localityService = MockLocalityService();
  });

  setUp(() {
    bookings
      ..gate = null
      ..notes.clear();
    account
      ..onServer = null
      ..offline = false
      ..readGate = null
      ..reads = 0;
    MockData.users
      ..clear()
      ..addAll(people);
  });
  tearDown(SignInGate.reset);

  final free = MockData.providers.firstWhere((p) => !p.depositRequired);
  final paid = MockData.providers.firstWhere((p) => p.depositRequired);

  late AuthProvider auth;
  late GoRouter router;

  Future<void> open(
    WidgetTester tester, {
    models.Provider? at,
    String? phone = '+2250700000101',
    bool signedIn = true,
    Size size = const Size(400, 1800),
  }) async {
    pinSurface(tester, size: size);
    if (signedIn) {
      auth = await signInConsumer(tester);
      await tester.runAsync(() => auth.updateUser(phone: phone ?? ''));
      expect(auth.user!.phoneNumber ?? '', phone ?? '', reason: 'the scenario');
    } else {
      await tester.runAsync(() async {
        await serviceLocator.authService.logout();
        auth = AuthProvider();
        await Future<void>.delayed(const Duration(milliseconds: 400));
      });
      expect(auth.isAuthenticated, isFalse, reason: 'the scenario');
    }
    final salon = at ?? free;
    router = GoRouter(
      initialLocation: '/hub',
      routes: [
        GoRoute(
          path: '/hub',
          builder: (_, _) => const Scaffold(body: Text('HUB')),
        ),
        GoRoute(
          path: '/confirm',
          builder: (_, _) => BookingConfirmationScreen(
            providerId: salon.id,
            serviceIds: [salon.services.first.id],
            appointmentDateTime: AppClock.now().add(const Duration(days: 3)),
          ),
        ),
        // Where « Modifier » goes in the app (`app_router.dart`).
        GoRoute(
          path: '/profile/edit',
          builder: (_, _) => const EditProfileScreen(),
        ),
        GoRoute(
          path: '/login',
          builder: (_, state) => LoginScreen(
            reason: SignInReason.fromKey(state.uri.queryParameters['reason']),
          ),
        ),
      ],
    );
    await tester.pumpWidget(
      wrapApp(
        routerConfig: router,
        theme: AppTheme.themeData(fontFamily: kRealFont),
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
          ChangeNotifierProvider(create: (_) => ProviderProvider()),
          ChangeNotifierProvider(create: (_) => AppointmentProvider()),
          ChangeNotifierProvider(create: (_) => LocalityProvider()),
          ChangeNotifierProvider(create: (_) => MessagingProvider()),
        ],
      ),
    );
    unawaited(router.push('/confirm'));
    await settleMocks(tester, rounds: 4);
  }

  Finder button(String text) => find.widgetWithText(AppButton, text);
  // By its label, not its text: busy, it draws a spinner in its place.
  final confirm = find.byWidgetPredicate(
    (w) => w is AppButton && w.text == 'Confirmer la réservation',
  );
  final notes = find.byType(TextField);

  testWidgets(
    'shown back, grouped, above the notes; « Modifier » changes it in '
    'the profile and comes back here, the note kept',
    (tester) async {
      await open(tester);
      expect(find.text(_lead), findsOneWidget);
      expect(find.text('+225 07 00 00 01 01'), findsOneWidget);
      expect(find.text(_ask), findsNothing);
      expect(
        tester.getRect(find.text('+225 07 00 00 01 01')).bottom,
        lessThan(tester.getRect(notes).top),
      );

      await tester.enterText(notes, 'Cheveux fragiles');
      await tester.tap(find.text('Modifier'));
      await settleMocks(tester, rounds: 2);
      expect(find.byType(EditProfileScreen), findsOneWidget);
      // The last field of the form is the number's.
      await tester.enterText(find.byType(TextField).last, '0700000202');
      await tester.tap(button('Enregistrer'));
      await settleMocks(tester, rounds: 3);

      expect(find.byType(BookingConfirmationScreen), findsOneWidget);
      expect(find.text('+225 07 00 00 02 02'), findsOneWidget);
      expect(find.text('Cheveux fragiles'), findsOneWidget);
      await tester.tap(confirm);
      await settleMocks(tester);
      expect(bookings.notes, ['Cheveux fragiles']);
      await tester.pump(const Duration(seconds: 8));
    },
  );

  testWidgets('without a number: it asks for one, and « Confirmer » answers '
      'with that line instead of booking, until there is one', (tester) async {
    await open(tester, phone: null);
    expect(find.text(_ask), findsOneWidget);
    expect(find.text(_lead), findsNothing);
    expect(
      find.byType(InlineFeedback),
      findsNothing,
      reason: 'not yet a fault',
    );
    expect(
      tester.widget<AppButton>(confirm).onPressed,
      isNotNull,
      reason: 'never greyed out',
    );

    await tester.tap(confirm);
    await settleMocks(tester);
    expect(bookings.notes, isEmpty);
    expect(tester.widget<AppButton>(confirm).isLoading, isFalse);
    expect(
      find.descendant(
        of: find.byType(InlineFeedback),
        matching: find.text(_ask),
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('Ajouter'));
    await settleMocks(tester, rounds: 2);
    await tester.enterText(find.byType(TextField).last, '0700000202');
    await tester.tap(button('Enregistrer'));
    await settleMocks(tester, rounds: 3);
    expect(find.text('+225 07 00 00 02 02'), findsOneWidget);
    expect(find.text(_ask), findsNothing);
    await tester.tap(confirm);
    await settleMocks(tester);
    expect(bookings.notes, hasLength(1));
    await tester.pump(const Duration(seconds: 8));
  });

  // The phone keeps what its last sign-in or edit here answered.
  group('the number as the server has it', () {
    User without(User u) =>
        User(id: u.id, name: u.name, email: u.email, createdAt: u.createdAt);
    const changed = '+2250700000202';
    const changedShown = '+225 07 00 00 02 02';

    testWidgets('changed on the website: « Confirmer » shows the new one', (
      tester,
    ) async {
      account.onServer = (u) => u.copyWith(phoneNumber: changed);
      await open(tester);
      expect(find.text(changedShown), findsOneWidget);
      expect(find.text('+225 07 00 00 01 01'), findsNothing);
      expect(account.reads, 1);
    });

    testWidgets('removed there: it asks, and books nothing without one', (
      tester,
    ) async {
      account.onServer = without;
      await open(tester);
      expect(find.text(_ask), findsOneWidget);
      expect(find.text(_lead), findsNothing);
      await tester.tap(confirm);
      await settleMocks(tester);
      expect(bookings.notes, isEmpty);
    });

    testWidgets('no network: the number this phone has stays, and books', (
      tester,
    ) async {
      account.offline = true;
      await open(tester);
      expect(find.text('+225 07 00 00 01 01'), findsOneWidget);
      await tester.tap(confirm);
      await settleMocks(tester);
      expect(bookings.notes, hasLength(1));
      await tester.pump(const Duration(seconds: 8));
    });

    testWidgets('added there since the page opened: the press reads it, shows '
        'it and books, the button busy meanwhile', (tester) async {
      await open(tester, phone: null);
      expect(find.text(_ask), findsOneWidget);
      account
        ..onServer = ((u) => u.copyWith(phoneNumber: changed))
        ..readGate = Completer();
      await tester.tap(confirm);
      await tester.pump();
      expect(tester.widget<AppButton>(confirm).isLoading, isTrue);
      expect(bookings.notes, isEmpty);
      account.readGate!.complete();
      await settleMocks(tester);
      expect(bookings.notes, hasLength(1));
      expect(find.text(changedShown), findsOneWidget);
      expect(find.byType(InlineFeedback), findsNothing);
      await tester.pump(const Duration(seconds: 8));
    });

    testWidgets(
      'her session ends on that read: nothing is sent, and she is not '
      'asked for a number',
      (tester) async {
        await open(tester, phone: null);
        account.readGate = Completer();
        await tester.tap(confirm);
        await tester.pump();
        await tester.runAsync(auth.logout);
        account.readGate!.complete();
        await settleMocks(tester);
        expect(bookings.notes, isEmpty);
        expect(find.text(_ask), findsNothing);
        expect(tester.widget<AppButton>(confirm).isLoading, isFalse);
      },
    );

    const unsent = 'Votre réservation n’a pas été envoyée.';

    testWidgets(
      'she leaves during that read: nothing is booked, and she is told '
      '— even when it brought a number',
      (tester) async {
        await open(tester, phone: null);
        account
          ..onServer = ((u) => u.copyWith(phoneNumber: changed))
          ..readGate = Completer();
        await tester.tap(confirm);
        await tester.pump();
        router.pop();
        await settleMocks(tester, rounds: 2);
        expect(find.text('HUB'), findsOneWidget, reason: 'the scenario');
        account.readGate!.complete();
        await settleMocks(tester, rounds: 2);
        expect(find.text(unsent), findsOneWidget);
        expect(bookings.notes, isEmpty);
        await tester.pump(const Duration(seconds: 8));
      },
    );

    testWidgets('she leaves, and her session ends on that read: only that is '
        'said', (tester) async {
      await open(tester, phone: null);
      account.readGate = Completer();
      await tester.tap(confirm);
      await tester.pump();
      router.pop();
      await settleMocks(tester, rounds: 2);
      await tester.runAsync(auth.logout);
      account.readGate!.complete();
      await settleMocks(tester, rounds: 2);
      expect(find.text(unsent), findsNothing);
    });

    // At a salon with a deposit, which had a button and a sheet of its own
    // until decision 416: one « Confirmer la réservation » now, and it books.
    testWidgets('another page opens over this one during that read, at a salon '
        'with a deposit: nothing is booked from under it, she is told, and the '
        'button is hers on return', (tester) async {
      await open(tester, at: paid, phone: null);
      account
        ..onServer = ((u) => u.copyWith(phoneNumber: changed))
        ..readGate = Completer();
      await tester.tap(confirm);
      await tester.pump();
      unawaited(router.push('/profile/edit')); // a notification’s page
      await settleMocks(tester, rounds: 2);
      account.readGate!.complete();
      await settleMocks(tester, rounds: 2);
      expect(bookings.notes, isEmpty);
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text(unsent), findsOneWidget);
      await tester.pump(const Duration(seconds: 8));
      router.pop();
      await settleMocks(tester, rounds: 2);
      expect(tester.widget<AppButton>(confirm).isLoading, isFalse);
      await tester.tap(confirm);
      await settleMocks(tester);
      expect(bookings.notes, hasLength(1), reason: 'her press books');
    });

    testWidgets(
      'someone else signs in during that read: her press asks nothing '
      'of them',
      (tester) async {
        await open(tester, phone: null);
        account.readGate = Completer();
        await tester.tap(confirm);
        await tester.pump();
        await tester.runAsync(() async {
          await auth.logout();
          await auth.signInWithGoogle();
        });
        account.readGate!.complete();
        await settleMocks(tester);
        expect(auth.user!.id, 'someone-else', reason: 'the scenario');
        expect(find.text(_ask), findsOneWidget);
        expect(find.byType(InlineFeedback), findsNothing);
        expect(tester.widget<AppButton>(confirm).isLoading, isFalse);
        expect(bookings.notes, isEmpty);
      },
    );
  });

  testWidgets(
    'a refused press: « Ajouter » has the focus, and says what it adds '
    'in both its places',
    (tester) async {
      await open(tester, phone: null);
      final semantics = tester.ensureSemantics();
      final add = find.bySemanticsLabel('Ajouter votre numéro');
      expect(add, findsOneWidget);
      await tester.tap(confirm);
      await settleMocks(tester);
      expect(find.byType(InlineFeedback), findsOneWidget, reason: 'refused');
      expect(add, findsOneWidget);
      expect(find.bySemanticsLabel('Ajouter'), findsNothing);
      expect(Focus.of(tester.element(find.text('Ajouter'))).hasFocus, isTrue);
      semantics.dispose();
    },
  );

  testWidgets('a salon with a deposit: no number, and nothing is booked — nor '
      'any payment offered', (tester) async {
    await open(tester, at: paid, phone: null);
    expect(find.text(kDepositComesAfter), findsOneWidget);
    await tester.tap(confirm);
    await settleMocks(tester);
    expect(bookings.notes, isEmpty);
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.byType(InlineFeedback), findsOneWidget);
    // The control: with one, the press books.
    await tester.runAsync(() => auth.updateUser(phone: '+2250700000101'));
    await settleMocks(tester);
    await tester.tap(confirm);
    await settleMocks(tester);
    expect(bookings.notes, hasLength(1));
  });

  testWidgets('signed out: nothing about a number', (tester) async {
    await open(tester, signedIn: false);
    expect(find.byType(LoginScreen), findsOneWidget);
    for (final text in [_lead, _ask]) {
      expect(find.text(text, skipOffstage: false), findsNothing);
    }
  });

  testWidgets('her session ended under the page: « Confirmer » is the server’s '
      'to refuse, never « ajoutez votre numéro »', (tester) async {
    await open(tester, phone: null);
    await tester.runAsync(auth.logout);
    await settleMocks(tester);
    await tester.tap(confirm);
    await settleMocks(tester);
    expect(bookings.notes, hasLength(1));
    expect(find.text(_ask), findsNothing);
    await tester.pump(const Duration(seconds: 8));
  });

  testWidgets('« Modifier » is off while the booking is being sent', (
    tester,
  ) async {
    await open(tester);
    TextButton modify() => tester.widget(
      find.ancestor(
        of: find.text('Modifier'),
        matching: find.byType(TextButton),
      ),
    );
    expect(modify().onPressed, isNotNull);
    bookings.gate = Completer();
    await tester.tap(confirm);
    await settleMocks(tester);
    expect(modify().onPressed, isNull);
    bookings.gate!.complete();
    await settleMocks(tester);
    expect(modify().onPressed, isNotNull);
    await tester.pump(const Duration(seconds: 8));
  });

  testWidgets('someone else signs in over the page: the line asks them, and '
      'does not blame them for her press', (tester) async {
    await open(tester, phone: null);
    await tester.tap(confirm);
    await settleMocks(tester);
    expect(find.byType(InlineFeedback), findsOneWidget);
    await tester.runAsync(() async {
      await auth.logout();
      await auth.signInWithGoogle();
    });
    await settleMocks(tester, rounds: 2);
    expect(auth.user!.id, 'someone-else', reason: 'the scenario');
    expect(find.text(_ask), findsOneWidget);
    expect(find.byType(InlineFeedback), findsNothing);
  });

  testWidgets(
    'on a short screen at 200 %: each press brings the line back into '
    'view',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await open(tester, phone: null, size: const Size(360, 640));
      final page = find.byType(Scrollable).first;
      for (var press = 1; press <= 2; press++) {
        await tester.scrollUntilVisible(confirm, 200, scrollable: page);
        await tester.pumpAndSettle();
        await tester.tap(confirm);
        await settleMocks(tester);
        final line = tester.getRect(find.text(_ask));
        expect(line.top, greaterThanOrEqualTo(0), reason: 'press $press');
        expect(line.top, lessThan(640), reason: 'press $press');
      }
    },
  );
}
