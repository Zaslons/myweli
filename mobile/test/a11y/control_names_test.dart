import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:myweli/core/di/dependency_injection.dart';
import 'package:myweli/core/utils/app_clock.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/models/availability.dart';
import 'package:myweli/models/review.dart';
import 'package:myweli/providers/appointment_provider.dart';
import 'package:myweli/providers/favorites_provider.dart';
import 'package:myweli/providers/locality_provider.dart';
import 'package:myweli/providers/pro_appointment_provider.dart';
import 'package:myweli/providers/pro_auth_provider.dart';
import 'package:myweli/providers/pro_deposit_settings_provider.dart';
import 'package:myweli/providers/pro_journal_provider.dart';
import 'package:myweli/providers/provider_provider.dart';
import 'package:myweli/screens/home/home_screen.dart';
import 'package:myweli/screens/provider/appointments/pro_appointment_detail_screen.dart';
import 'package:myweli/screens/provider/settings/deposit_settings_screen.dart';
import 'package:myweli/services/mock/mock_data.dart';
import 'package:myweli/widgets/provider/weekly_hours_editor.dart';
import 'package:myweli/widgets/review/review_tile.dart';
import 'package:provider/provider.dart';

import '../support/fonts.dart';
import '../support/frozen_clock.dart';
import '../support/secure_storage.dart';
import '../support/settle.dart';
import '../support/sign_in.dart';
import '_a11y.dart';

/// SYSTEM.md §13.4 — the WORDS a screen reader says on the controls that said
/// nothing (2026-12-04, consumer-store-packet.md F8).
///
/// `pumpAtWidth` holds that every tap target has SOME name, on every screen a
/// test draws with it. It cannot hold that the name is the right one, and it
/// never looks at a slider, which is dragged and not tapped. This does both.
void main() {
  setUpAll(() async {
    AppClock.freeze(kFixedNow);
    await initializeDateFormatting('fr_FR', null);
    stubSecureStorage();
    setupDependencyInjection();
    await loadRealFonts();
  });

  tearDownAll(AppClock.restore);

  setUp(() => freezeClock(kFixedNow));

  testWidgets('the client home: « Profil » opens the profile', (tester) async {
    final auth = await signInConsumer(tester);
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const HomeScreen()),
        GoRoute(path: '/profile', builder: (_, _) => const Text('the profile')),
      ],
    );
    addTearDown(router.dispose);
    await pumpAtWidth(
      tester,
      width: 360,
      routerConfig: router,
      providers: [
        ChangeNotifierProvider.value(value: auth),
        ChangeNotifierProvider(create: (_) => ProviderProvider()),
        ChangeNotifierProvider(create: (_) => AppointmentProvider()),
        ChangeNotifierProvider(create: (_) => FavoritesProvider()),
      ],
      rounds: 5,
    );
    final handle = tester.ensureSemantics();
    await tester.pump();

    final profile = find.bySemanticsLabel('Profil');
    expect(
      tester.getSemantics(profile),
      isSemantics(label: 'Profil', isButton: true, hasTapAction: true),
    );
    await tester.tap(profile);
    await settleMocks(tester, rounds: 2);
    expect(find.text('the profile'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('a review’s photos: each one is a button with its number, and '
      'the enlarged one says what it is', (tester) async {
    final handle = await pumpForA11y(
      tester,
      ReviewTile(
        review: Review(
          id: 'r1',
          providerId: SalonId('p1'),
          userId: 'u1',
          userName: 'Marie Diallo',
          rating: 5,
          text: 'Super service',
          photoUrls: const [
            'asset:assets/images/providers/salon_excellence_photo.png',
            'asset:assets/images/providers/salon_excellence_photo.png',
          ],
          createdAt: DateTime(2025, 2, 4),
        ),
      ),
    );

    for (final name in ['Agrandir la photo 1', 'Agrandir la photo 2']) {
      expect(
        tester.getSemantics(find.bySemanticsLabel(name)),
        isSemantics(label: name, isButton: true, hasTapAction: true),
      );
    }
    await tester.tap(find.bySemanticsLabel('Agrandir la photo 2'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Photo de l’avis'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('Pro’s days: each switch says its day, and whether it is on', (
    tester,
  ) async {
    Map<int, List<TimeSlot>>? changed;
    final handle = await pumpForA11y(
      tester,
      WeeklyHoursEditor(
        hours: {
          0: [
            TimeSlot(
              startTime: DateTime(2026, 1, 1, 13),
              endTime: DateTime(2026, 1, 1, 14),
              isAvailable: true,
            ),
          ],
        },
        onChanged: (hours) => changed = hours,
      ),
    );

    const days = [
      'Lundi',
      'Mardi',
      'Mercredi',
      'Jeudi',
      'Vendredi',
      'Samedi',
      'Dimanche',
    ];
    for (final (i, day) in days.indexed) {
      expect(
        tester.getSemantics(find.byType(Switch).at(i)),
        isSemantics(
          label: day,
          hasToggledState: true,
          isToggled: i == 0,
          hasTapAction: true,
        ),
      );
    }
    await tester.tap(find.byType(Switch).at(6));
    expect(changed?.keys, [0, 6]);
    handle.dispose();
  });

  testWidgets('a Pro booking: the deposit’s proof is a button that says it', (
    tester,
  ) async {
    final i = MockData.appointments.indexWhere((a) => a.id == 'appointment1');
    MockData.appointments[i] = MockData.appointments[i].copyWith(
      depositAmount: 5000,
      depositScreenshotUrl: 'key-1',
    );
    final auth = await signInPro(tester);
    await pumpPushedAtWidth(
      tester,
      width: 360,
      providers: [
        ChangeNotifierProvider<ProAuthProvider>.value(value: auth),
        ChangeNotifierProvider(create: (_) => ProAppointmentProvider()),
        ChangeNotifierProvider(create: (_) => ProJournalProvider()),
      ],
      subject: const ProAppointmentDetailScreen(appointmentId: 'appointment1'),
      rounds: 5, // the booking, then its proof's link
    );
    final handle = tester.ensureSemantics();
    await tester.pump();

    final proof = find.bySemanticsLabel('Agrandir le justificatif d’acompte');
    expect(
      tester.getSemantics(proof),
      isSemantics(
        label: 'Agrandir le justificatif d’acompte',
        isButton: true,
        hasTapAction: true,
      ),
    );
    await tester.tap(proof);
    await settleMocks(tester, rounds: 2);
    expect(find.bySemanticsLabel('Justificatif d’acompte'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('Pro’s deposit slider says the deposit, not how far along its '
      'track it is', (tester) async {
    final settings = ProDepositSettingsProvider();
    await pumpAtWidth(
      tester,
      width: 360,
      providers: [
        ChangeNotifierProvider.value(value: settings),
        ChangeNotifierProvider(create: (_) => ProAuthProvider()),
        ChangeNotifierProvider(create: (_) => LocalityProvider()),
      ],
      home: const DepositSettingsScreen(providerId: SalonId('provider1')),
    );
    settings
      ..setDepositRequired(true)
      ..setDepositPercentage(0.30);
    await settleMocks(tester, rounds: 2);
    final handle = tester.ensureSemantics();
    await tester.pump();

    expect(
      tester.getSemantics(find.byType(Slider)),
      isSemantics(
        isSlider: true,
        value: '30 %',
        increasedValue: '35 %',
        decreasedValue: '25 %',
        hasIncreaseAction: true,
        hasDecreaseAction: true,
      ),
    );
    expect(
      tester.getSemantics(find.byType(Slider)).label,
      contains('Pourcentage de l’acompte'),
    );
    handle.dispose();
  });
}
