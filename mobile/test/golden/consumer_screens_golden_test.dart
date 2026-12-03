import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:myweli/core/auth/open_sign_in.dart';
import 'package:myweli/core/di/dependency_injection.dart';
import 'package:myweli/core/router/app_router.dart';
import 'package:myweli/core/router/pro_router.dart';
import 'package:myweli/core/utils/app_clock.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/models/api_response.dart';
import 'package:myweli/models/review_page.dart';
import 'package:myweli/providers/appointment_provider.dart';
import 'package:myweli/providers/auth_provider.dart';
import 'package:myweli/providers/favorites_provider.dart';
import 'package:myweli/providers/notification_preferences_provider.dart';
import 'package:myweli/providers/provider_provider.dart';
import 'package:myweli/providers/salon_reviews_controller.dart';
import 'package:myweli/screens/appointments/my_bookings_screen.dart';
import 'package:myweli/screens/auth/login_screen.dart';
import 'package:myweli/screens/booking/booking_hub_screen.dart';
import 'package:myweli/screens/home/home_screen.dart';
import 'package:myweli/screens/missing/missing_page_screen.dart';
import 'package:myweli/screens/notifications/notifications_screen.dart';
import 'package:myweli/screens/profile/notification_preferences_screen.dart';
import 'package:myweli/screens/providers/provider_detail_screen.dart';
import 'package:myweli/screens/providers/salon_reviews_screen.dart';
import 'package:myweli/services/mock/mock_data.dart';
import 'package:myweli/services/mock/mock_review_service.dart';
import 'package:myweli/widgets/common/app_text_field.dart';
import 'package:provider/provider.dart';
import 'package:provider/single_child_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/frozen_clock.dart';
import '../support/golden.dart';
import '../support/sign_in.dart';

/// The consumer app's four load-bearing screens, rendered under the REAL theme
/// (docs/design/SYSTEM.md §20).
///
/// The token sheets prove a token changed; these prove the PRODUCT still looks
/// right afterwards. `home` in particular is where the confirmed 200%-text-scale
/// break lives (`widgets/home/category_chips.dart:25`, register row 15) — A5 will
/// diff against this image.
///
/// **A10: frozen, and they were not.** `consumer_provider_detail` and
/// `consumer_booking_hub` both render clock-derived values
/// (`provider_detail_screen.dart:443`, `booking_hub_screen.dart:97,339,746-747`)
/// and were stable only **by luck** — `MockData` seeds at offsets from *now*, so
/// the relative comparisons happened to land the same way whenever CI ran. One
/// absolute date in the seed away from a daily failure.
///
/// A10's first draft left this file alone and then claimed in §20.1 that these
/// two were "stable by construction". They were not, and the two-instant
/// determinism proof was **vacuous for them**: a file that never reads
/// `kFixedNow` cannot change when `kFixedNow` moves, so their byte-identity
/// proved nothing — the exact failure mode §20.1 warns about one sentence
/// earlier. `freezeClock` makes the claim true.
///
/// DI note: these files call `setupDependencyInjection()` and NOTHING else. The
/// locator's fields are `late final` — assignable once per isolate — so a file
/// may either wire everything (this) or hand-assign a few services, never both.
void main() {
  group('goldens', () {
    setUpAll(() async {
      // Before `setupDependencyInjection()`: several mocks seed clock-relative
      // data in instance-field initialisers, which run at construction, and the
      // locator's fields are `late final` — assignable once, so no later `setUp`
      // can replace them. `AppClock.freeze` directly because `addTearDown` does
      // not exist in `setUpAll`; `tearDownAll` undoes it.
      AppClock.freeze(kFixedNow);
      await initializeDateFormatting('fr_FR', null);
      // `favorites_user1` is `MockFavoritesService`'s storage key — favourites
      // are not in `MockData` at all. Without it a signed-in home renders no
      // « Mes favoris » section and C7's picture is missing half its subject.
      SharedPreferences.setMockInitialValues({
        'favorites_user1': '["provider1","provider2"]',
      });
      stubSecureStorage(); // else the session read throws, ON SCREEN
      setupDependencyInjection(); // every service, all mocks
      await loadRealFonts();
    });

    tearDownAll(AppClock.restore);

    // And per test as well, for the `MockData` re-seed: the statics are shared
    // across the isolate, and a screen that mutates them would otherwise leave
    // the next picture reading its writes.
    setUp(() => freezeClock(kFixedNow));

    testWidgets('the home screen', (tester) async {
      await _pumpScreen(tester, const HomeScreen());
      await expectGolden(tester, 'consumer_home');
    });

    testWidgets('the provider detail', (tester) async {
      await _pumpScreen(
        tester,
        const ProviderDetailScreen(providerId: SalonId('provider1')),
        // The salon page is long; capture enough of it to be worth diffing.
        size: const Size(390, 1200),
      );
      await expectGolden(tester, 'consumer_provider_detail');
    });

    testWidgets('the booking hub', (tester) async {
      await _pumpScreen(
        tester,
        const BookingHubScreen(providerId: SalonId('provider1')),
      );
      await expectGolden(tester, 'consumer_booking_hub');
    });

    // ---- A11 C7: the floor, and the scale ------------------------------
    //
    // Five baselines at **360** — the modal Android device in Côte d'Ivoire, a
    // width no picture in this repo had ever rendered. Three are also its first
    // at **200% text**, which matters more than the width: four of A11's fixes
    // are the identity at 1×, so a 390×1× baseline is blind to them by
    // construction, and `tabAlignment` reddens nothing in `flutter test` at all.
    //
    // Not a survey of widths — the floor, once. `golden.dart` says which is
    // which and why the other 27 stay at 390.

    testWidgets('the home screen at the floor, at 200% text', (tester) async {
      await _pumpScreen(
        tester,
        const HomeScreen(),
        signedIn: true, // or neither heading exists — see `_pumpScreen`
        // Tall, because at 2× the content roughly doubles and « Mes favoris »
        // is the last section. A frame inherited from 1× photographs an AppBar.
        size: const Size(360, 3000),
        scale: 2,
        rounds: 5,
      );
      expect(
        find.text('Derniers rendez-vous'),
        findsOneWidget,
        reason:
            'the heading C5 rewrote — behind isAuthenticated, which is why '
            'consumer_home.png contains zero A11 pixels',
      );
      expect(find.text('Mes favoris'), findsOneWidget);
      await expectGolden(tester, 'consumer_home_w360_x2');
    });

    testWidgets('the salon page at the floor, at 200% text', (tester) async {
      await _pumpScreen(
        tester,
        const ProviderDetailScreen(providerId: SalonId('provider1')),
        signedIn: true,
        // Taller still: « Avis » is the 6th of 7 cards, and `review_tile`'s
        // wrapped verified badge lives inside it.
        size: const Size(360, 4200),
        scale: 2,
        rounds: 5,
      );
      expect(
        find.text('Vos rendez-vous ici'),
        findsOneWidget,
        reason:
            'signed out (or without a visit at provider1) this card is not '
            'rendered at all, and the third SectionHeading copy would not be '
            'in the picture',
      );
      await expectGolden(tester, 'consumer_provider_detail_w360_x2');
    });

    testWidgets('my bookings at the floor, at 200% text', (tester) async {
      await _pumpScreen(
        tester,
        const MyBookingsScreen(),
        // Signed out this screen draws its signed-out page instead
        // (consumer-signin-push.md §2.5) — its own golden below.
        signedIn: true,
        size: const Size(360, 2000),
        scale: 2,
      );
      expect(
        find.text('Aucun rendez-vous'),
        findsNothing,
        reason:
            'user1 has a confirmed booking at now + 2d — an empty '
            '« À venir » means the session or the load did not land',
      );
      await expectGolden(tester, 'consumer_my_bookings_w360_x2');
    });

    testWidgets('the login screen', (tester) async {
      await _pumpScreen(tester, const LoginScreen());
      await expectGolden(tester, 'consumer_login');
    });

    // consumer-signin-push.md §8: « Fermer », and the line that says why the
    // sign-in opened — the longest of them, at the floor and 200 %.
    testWidgets('the sign-in for a heart, at the floor, at 200% text', (
      tester,
    ) async {
      await _pumpScreen(
        tester,
        const LoginScreen(reason: SignInReason.heart),
        size: const Size(360, 1600),
        scale: 2,
      );
      expect(
        find.text('Connectez-vous pour ajouter ce salon à vos favoris.'),
        findsOneWidget,
      );
      await expectGolden(tester, 'consumer_login_heart_w360_x2');
    });

    // account-email-change.md §12, SYSTEM.md §13.3: the code step names the
    // address on a line of its own, broken only before its « @ » — wider than
    // the line, as most real addresses are at the floor and 200 %.
    testWidgets('the sign-in\'s code step, at the floor, at 200% text', (
      tester,
    ) async {
      await _pumpScreen(
        tester,
        const LoginScreen(),
        size: const Size(360, 1600),
        scale: 2,
        signedOut: true,
      );
      await tester.enterText(
        find.descendant(
          of: find.byWidgetPredicate(
            (w) => w is AppTextField && w.label == 'Votre e-mail',
          ),
          matching: find.byType(TextField),
        ),
        'aminata.kone@exemple.ci',
      );
      await tester.pump();
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      await tester.ensureVisible(find.text('Continuer avec e-mail'));
      await tester.pump();
      await tester.tap(find.text('Continuer avec e-mail'));
      await settleMocks(tester, rounds: 2);
      expect(find.text('Code à 6 chiffres'), findsOneWidget);
      await expectGolden(tester, 'consumer_login_code_w360_x2');
    });

    // §2.5 (decision 207): the two tabs a guest used to be sent away from, or
    // shown an error on.
    for (final (name, screen, size, scale) in [
      ('consumer_bookings_guest', const MyBookingsScreen(), kGoldenPhone, 1.0),
      (
        'consumer_bookings_guest_w360_x2',
        const MyBookingsScreen(),
        const Size(360, 1200),
        2.0,
      ),
      ('consumer_actu_guest', const NotificationsScreen(), kGoldenPhone, 1.0),
      (
        'consumer_actu_guest_w360_x2',
        const NotificationsScreen(),
        const Size(360, 1200),
        2.0,
      ),
    ]) {
      testWidgets('$name — the signed-out page', (tester) async {
        await _pumpScreen(
          tester,
          screen,
          size: size,
          scale: scale,
          signedOut: true,
        );
        expect(find.text('Se connecter'), findsOneWidget);
        await expectGolden(tester, name);
      });
    }

    // §2.9 (decision 209): this phone was never asked — the mock's answer.
    for (final (name, size, scale) in [
      ('consumer_preferences_push_off', kGoldenPhone, 1.0),
      ('consumer_preferences_push_off_w360_x2', const Size(360, 1600), 2.0),
    ]) {
      testWidgets('$name — « Activer les notifications »', (tester) async {
        await _pumpScreen(
          tester,
          const NotificationPreferencesScreen(),
          signedIn: true,
          size: size,
          scale: scale,
          extraProviders: [
            ChangeNotifierProvider(
              create: (_) => NotificationPreferencesProvider(),
            ),
          ],
        );
        expect(find.text('Activer les notifications'), findsOneWidget);
        await expectGolden(tester, name);
      });
    }

    // docs/design/salon-cover-photo.md — branch B, a salon with NO photo keeps
    // the pre-cover header (logo beside the name). Same frame as
    // `consumer_provider_detail`, so the two headers diff side by side. No
    // salon photo and no before / after — but not « no image »: the Avis
    // card's review1 thumbnails (mock_data.dart) are built too, since the page
    // is one Column, and they sit BELOW the 1200dp frame, so none is in the
    // picture. Last in the group on purpose: nothing it loads into the image
    // cache can reach a picture taken before it.
    testWidgets('the provider detail with no photo', (tester) async {
      final i = MockData.providers.indexWhere((p) => p.id == 'provider1');
      final seed = MockData.providers[i];
      MockData.providers[i] = seed.copyWith(
        imageUrls: const [],
        beforeAfters: const [],
      );
      addTearDown(() => MockData.providers[i] = seed);
      // The three pictures above signed `user1` in, and that session lives in
      // the DI singleton — `signedIn: false` alone would restore it, and this
      // picture would carry their appointments card and a red heart instead
      // of `consumer_provider_detail`'s signed-out page.
      await tester.runAsync(serviceLocator.authService.logout);

      await _pumpScreen(
        tester,
        const ProviderDetailScreen(providerId: SalonId('provider1')),
        size: const Size(390, 1200),
      );
      expect(find.text('Aucune photo pour le moment.'), findsOneWidget);
      await expectGolden(tester, 'consumer_provider_detail_no_photo');
    });

    // ---- A5: every review (salon-team-and-reviews.md §2.5) ---------------
    //
    // The reviews screen as « Voir les N avis » opens it: the slot holds the
    // salon (its name in the card), the mock's 120 reviews with their split.

    testWidgets('the reviews screen', (tester) async {
      await _pumpScreen(
        tester,
        const SalonReviewsScreen(providerId: SalonId('provider1')),
        size: const Size(390, 1200),
        extraProviders: [
          ChangeNotifierProvider.value(value: _slotOn('provider1')),
        ],
      );
      expect(find.byType(LinearProgressIndicator), findsNWidgets(5));
      await expectGolden(tester, 'consumer_salon_reviews');
    });

    testWidgets('the reviews screen at the floor, at 200% text', (
      tester,
    ) async {
      await _pumpScreen(
        tester,
        const SalonReviewsScreen(providerId: SalonId('provider1')),
        size: const Size(360, 2400),
        scale: 2,
        extraProviders: [
          ChangeNotifierProvider.value(value: _slotOn('provider1')),
        ],
      );
      expect(find.byType(LinearProgressIndicator), findsNWidgets(5));
      await expectGolden(tester, 'consumer_salon_reviews_w360_x2');
    });

    testWidgets('the reviews screen, a later page failed', (tester) async {
      final controller = SalonReviewsController(
        salonId: const SalonId('provider1'),
        service: _SecondPageFails(),
        pageSize: 3,
      );
      addTearDown(controller.dispose);
      await _pumpScreen(
        tester,
        SalonReviewsScreen(
          providerId: const SalonId('provider1'),
          controller: controller,
        ),
        size: const Size(390, 1400),
        extraProviders: [
          ChangeNotifierProvider.value(value: _slotOn('provider1')),
        ],
      );
      await tester.tap(find.text('Afficher plus d’avis'));
      await settleMocks(tester);
      expect(find.text('Impossible d’afficher la suite.'), findsOneWidget);
      await expectGolden(tester, 'consumer_salon_reviews_more_failed');
    });

    // ---- « Page introuvable » (salon-state-and-refusals.md §10.5) ---------
    //
    // On each app's own router, opened over the page it starts on: the bar's
    // arrow and the button are the router's doing.

    for (final (name, build, button) in [
      ('consumer', AppRouter.build, 'Découvrir des salons'),
      ('pro', () => ProRouter.build(null), 'Retour à l’accueil'),
    ]) {
      testWidgets('« Page introuvable », $name', (tester) async {
        await _pumpMissingPage(tester, build());
        expect(find.text(button), findsOneWidget);
        await expectGolden(tester, '${name}_missing_page');
      });
    }

    testWidgets('« Page introuvable » at the floor, at 200% text', (
      tester,
    ) async {
      await _pumpMissingPage(
        tester,
        AppRouter.build(),
        size: const Size(360, 640),
        scale: 2,
      );
      await expectGolden(tester, 'consumer_missing_page_w360_x2');
    });
  }, skip: kGoldensSkip);
}

/// The page [router] opens over « À propos » — in both apps, and it reads no
/// store — for a path it does not have.
Future<void> _pumpMissingPage(
  WidgetTester tester,
  GoRouter router, {
  Size size = kGoldenPhone,
  double scale = 1.0,
}) async {
  goldenSurface(tester, size: size, scale: scale);
  addTearDown(router.dispose);
  router.go('/a-propos');
  await tester.pumpWidget(
    MaterialApp.router(
      debugShowCheckedModeBanner: false,
      theme: goldenTheme(),
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      supportedLocales: const [Locale('fr', 'FR')],
      locale: const Locale('fr', 'FR'),
      routerConfig: router,
    ),
  );
  await tester.pump();
  unawaited(router.push('/nowhere'));
  await settleMocks(tester, rounds: 2);
  expect(find.byType(MissingPageScreen), findsOneWidget);
}

/// Every consumer screen sits under the same four ChangeNotifiers and a router
/// (several of them call `context.push`, so a bare MaterialApp would throw).
Future<void> _pumpScreen(
  WidgetTester tester,
  Widget screen, {
  Size size = kGoldenPhone,
  double scale = 1.0,
  // A11 C7. Every consumer golden was pumped SIGNED OUT, and two of them were
  // photographs of a logged-out fallback nobody noticed: `consumer_home.png`
  // hides both of `home_screen`'s section headings behind `isAuthenticated`
  // (`:236`, `:322`), and the salon page renders « Connectez-vous pour voir vos
  // rendez-vous. » instead of its appointments card. So the whole of C5's work
  // on those two screens produced **zero pixels** in the baseline.
  bool signedIn = false,
  int rounds = 3,
  // A screen's own stores, beyond the four every screen here reads.
  List<SingleChildWidget> extraProviders = const [],
  // A GUEST screen. `signedIn: false` alone is not signed out: the file
  // runs in order and an earlier test's session is still on the mock, which
  // `AuthProvider` restores as it is built — so a « signed-out » golden
  // photographed the signed-in screen (the Linux run of A3 said so).
  bool signedOut = false,
}) async {
  goldenSurface(tester, size: size, scale: scale);

  // `AuthProvider` restores the session in its CONSTRUCTOR, and that read goes
  // through the session store — a real async hop that `pump()`'s fake clock
  // cannot drive. Build it under `runAsync` and wait for it to land, the way
  // dashboard_role_test does.
  //
  // This is not a nicety. Left unsettled, `auth.isLoading` stays true, the
  // login screen's CTA renders `isLoading: true` — i.e. the `BrandLoader`
  // Lottie — and the golden captures a button with NO LABEL, plus an animation
  // frame that is a flake waiting to happen.
  late final AuthProvider auth;
  if (signedIn) {
    auth = await signInConsumer(tester);
  } else {
    await tester.runAsync(() async {
      if (signedOut) await serviceLocator.authService.logout();
      auth = AuthProvider();
      for (var i = 0; i < 60 && auth.isLoading; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
    });
    expect(auth.isLoading, isFalse, reason: 'the session never settled');
  }

  final router = GoRouter(
    initialLocation: '/',
    routes: [GoRoute(path: '/', builder: (_, _) => screen)],
  );

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: auth),
        ChangeNotifierProvider(create: (_) => ProviderProvider()),
        ChangeNotifierProvider(create: (_) => AppointmentProvider()),
        ChangeNotifierProvider(create: (_) => FavoritesProvider()),
        ...extraProviders,
      ],
      child: MaterialApp.router(
        debugShowCheckedModeBanner: false,
        theme: goldenTheme(),
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        supportedLocales: const [Locale('fr', 'FR')],
        locale: const Locale('fr', 'FR'),
        routerConfig: router,
      ),
    ),
  );

  // The rest load through the mocks' `Future.delayed` (300ms), which the fake
  // clock CAN drive. pumpAndSettle would never return (the Lottie repeats
  // forever), so advance it by hand — [rounds] = the deepest sequential chain.
  await settleMocks(tester, rounds: rounds);
}

/// The shared slot holding [id], as the salon page leaves it when « Voir les
/// N avis » pushes the reviews screen (salon-team-and-reviews.md §5).
ProviderProvider _slotOn(String id) =>
    ProviderProvider()
      ..showPreloaded(MockData.providers.firstWhere((p) => p.id == id));

/// The mock's own pages, with page 2 refused — the footer's failure (§2.5).
class _SecondPageFails extends MockReviewService {
  @override
  Future<ApiResponse<ReviewPage>> getProviderReviews(
    SalonId providerId, {
    int page = 1,
    int pageSize = 20,
  }) async {
    if (page > 1) {
      await Future<void>.delayed(const Duration(milliseconds: 300));
      return ApiResponse.error('Pas de connexion', code: 'network');
    }
    return super.getProviderReviews(providerId, page: page, pageSize: pageSize);
  }
}
