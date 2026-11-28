import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:myweli/core/di/dependency_injection.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/models/provider.dart' as models;
import 'package:myweli/providers/appointment_provider.dart';
import 'package:myweli/providers/auth_provider.dart';
import 'package:myweli/providers/locality_provider.dart';
import 'package:myweli/providers/provider_provider.dart';
import 'package:myweli/screens/booking/booking_hub_screen.dart';
import 'package:myweli/services/mock/mock_data.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/pump_app.dart';
import '../support/secure_storage.dart';
import '../support/settle.dart';

/// The hub with a specialist chosen first (docs/design/salon-team-and-
/// reviews.md §2.4, decision 278). provider1: « Coupe Homme » is Kouassi
/// Jean's and Diallo Amadou's, « Rasage » and « Coupe + Rasage » Kouassi
/// Jean's alone.
void main() {
  final seeded = List<models.Provider>.of(MockData.providers);
  final salon = MockData.providers.firstWhere((p) => p.id == 'provider1');

  setUpAll(() async {
    await initializeDateFormatting('fr_FR');
    SharedPreferences.setMockInitialValues({});
    stubSecureStorage();
    setupDependencyInjection();
  });
  tearDown(() {
    MockData.providers
      ..clear()
      ..addAll(seeded);
  });

  Future<void> pump(
    WidgetTester tester, {
    String? artistId,
    List<String> serviceIds = const [],
  }) async {
    tester.view.physicalSize = const Size(420, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late final AuthProvider auth;
    await tester.runAsync(() async {
      auth = AuthProvider();
      for (var i = 0; i < 60 && auth.isLoading; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
    });
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => BookingHubScreen(
            providerId: const SalonId('provider1'),
            initialArtistId: artistId,
            initialServiceIds: serviceIds,
          ),
        ),
      ],
    );
    await tester.pumpWidget(
      wrapApp(
        routerConfig: router,
        providers: [
          ChangeNotifierProvider(create: (_) => ProviderProvider()),
          ChangeNotifierProvider(create: (_) => AppointmentProvider()),
          ChangeNotifierProvider(create: (_) => LocalityProvider()),
          ChangeNotifierProvider.value(value: auth),
        ],
      ),
    );
    await settleMocks(tester, rounds: 6);
  }

  Future<void> open(WidgetTester tester, String section) async {
    await tester.tap(find.text(section).first);
    await settleMocks(tester, rounds: 3);
  }

  /// The value a hub card shows in its header — « Choisir », or the choice.
  Finder cardValue(String section, String value) => find.descendant(
    of: find.ancestor(
      of: find.text(section),
      matching: find.byWidgetPredicate(
        (w) => w.runtimeType.toString() == '_HubSectionCard',
      ),
    ),
    matching: find.text(value),
  );

  Finder rowOf(String title) => find.ancestor(
    of: find.text(title),
    matching: find.byWidgetPredicate(
      (w) => w.runtimeType.toString() == '_SelectableRow',
    ),
  );

  testWidgets('from a team row: the specialist is chosen, and what they do '
      'not do is dimmed with its line', (tester) async {
    await pump(tester, artistId: 'artist2');
    expect(find.text('Diallo Amadou'), findsWidgets, reason: 'Spécialiste');
    expect(find.text('Pas avec Diallo Amadou'), findsNWidgets(2));
    // Each part once (the build's review #4): the visible « Pas avec … » is
    // not read a second time.
    final label = tester.getSemantics(rowOf('Rasage')).label;
    expect(label, startsWith('Rasage, '));
    expect(label, endsWith(', non disponible avec Diallo Amadou'));
    expect(label, isNot(contains('Pas avec')));
    expect('Rasage'.allMatches(label), hasLength(1));
    // And nothing under the row reads it again (a child node would).
    expect(
      find.descendant(
        of: rowOf('Rasage'),
        matching: find.bySemanticsLabel(RegExp('Pas avec')),
      ),
      findsNothing,
    );
    // A dimmed service cannot be ticked.
    await tester.tap(find.text('Rasage'));
    await settleMocks(tester, rounds: 3);
    expect(
      cardValue('Services', 'Choisir'),
      findsOneWidget,
      reason: 'nothing ticked',
    );
    // The one they do can.
    await tester.tap(find.text('Coupe Homme'));
    await settleMocks(tester, rounds: 6);
    expect(find.text('Coupe Homme'), findsWidgets);
    expect(find.text('Diallo Amadou'), findsWidgets, reason: 'kept');
  });

  testWidgets('from a team row: specialist first — a service ticked proposes '
      'their earliest slot', (tester) async {
    await pump(tester, artistId: 'artist2');
    await tester.tap(find.text('Coupe Homme'));
    await settleMocks(tester, rounds: 8);
    final dateCard = find.ancestor(
      of: find.text('Date et heure'),
      matching: find.byWidgetPredicate(
        (w) => w.runtimeType.toString() == '_HubSectionCard',
      ),
    );
    expect(
      find.descendant(of: dateCard, matching: find.text('Choisir')),
      findsNothing,
      reason: 'the earliest slot with them is proposed',
    );
  });

  testWidgets('an unknown specialist from a team row opens on « Pas de '
      'préférence », with nothing dimmed', (tester) async {
    await pump(tester, artistId: 'gone');
    expect(find.text('Pas de préférence'), findsWidgets);
    expect(find.textContaining('Pas avec'), findsNothing);
  });

  testWidgets(
    'a faded specialist says why; the one who does it keeps the ticked service',
    (tester) async {
      await pump(tester);
      await tester.tap(find.text('Rasage'));
      await settleMocks(tester, rounds: 4);
      await open(tester, 'Spécialiste');
      expect(find.text('Ne fait pas cette sélection'), findsOneWidget);
      expect(
        tester.getSemantics(rowOf('Diallo Amadou')).label,
        contains('Ne fait pas cette sélection'),
      );
      await tester.tap(find.text('Kouassi Jean'));
      await settleMocks(tester, rounds: 6);
      await open(tester, 'Services');
      expect(
        find.descendant(
          of: rowOf('Rasage'),
          matching: find.textContaining('Pas avec'),
        ),
        findsNothing,
        reason: 'ticked: unticking always works',
      );
    },
  );

  testWidgets('a rebook whose specialist no longer does it: dropped, and '
      'the card says so', (tester) async {
    await pump(tester, artistId: 'artist2', serviceIds: ['service2']);
    expect(
      find.text(
        'Diallo Amadou ne fait pas cette sélection. '
        'Choisissez un autre spécialiste.',
      ),
      findsOneWidget,
    );
    // The row, not the card's value above it.
    await tester.tap(find.text('Pas de préférence').last);
    await settleMocks(tester, rounds: 4);
    await open(tester, 'Spécialiste');
    expect(find.textContaining('ne fait pas cette sélection.'), findsNothing);
  });

  testWidgets('the one case the dimming cannot prevent: unticking the « tous » '
      'service that made the specialist possible says so', (tester) async {
    // « Tous » is unrestricted; « Rasage » is Kouassi Jean's alone. With both
    // ticked, the rule (and the server) accepts Diallo Amadou (§13).
    final i = MockData.providers.indexWhere((p) => p.id == 'provider1');
    MockData.providers[i] = salon.copyWith(
      services: [
        salon.services[0].copyWith(id: 'tous', name: 'Tous', artistIds: []),
        salon.services[1],
      ],
    );
    await pump(tester);
    await tester.tap(find.text('Tous'));
    await settleMocks(tester, rounds: 4);
    await open(tester, 'Services');
    await tester.tap(find.text(salon.services[1].name));
    await settleMocks(tester, rounds: 4);
    await open(tester, 'Spécialiste');
    await tester.tap(find.text('Diallo Amadou'));
    await settleMocks(tester, rounds: 6);
    await open(tester, 'Services');
    await tester.tap(find.text('Tous'));
    await settleMocks(tester, rounds: 6);
    expect(
      find.text(
        'Diallo Amadou ne fait pas cette sélection. '
        'Choisissez un autre spécialiste.',
      ),
      findsOneWidget,
    );
    // A later toggle makes the line stale (the build's review #7).
    await open(tester, 'Services');
    await tester.tap(find.text('Tous'));
    await settleMocks(tester, rounds: 6);
    expect(find.textContaining('ne fait pas cette sélection.'), findsNothing);
  });

  testWidgets('a ticked service is never dimmed, even when the salon changes '
      'under it — it can always be unticked', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Coupe Homme'));
    await settleMocks(tester, rounds: 4);
    await open(tester, 'Spécialiste');
    await tester.tap(find.text('Diallo Amadou'));
    await settleMocks(tester, rounds: 6);
    // The salon is read again and « Coupe Homme » is now Kouassi Jean's
    // alone: ticked, with a specialist who no longer does it.
    final slot = Provider.of<ProviderProvider>(
      tester.element(find.byType(BookingHubScreen)),
      listen: false,
    );
    slot.restoreSalon(
      salon.copyWith(
        services: [
          salon.services[0].copyWith(artistIds: ['artist1']),
          ...salon.services.skip(1),
        ],
      ),
    );
    await settleMocks(tester, rounds: 2);
    await open(tester, 'Services');
    expect(
      find.descendant(
        of: rowOf('Coupe Homme'),
        matching: find.textContaining('Pas avec'),
      ),
      findsNothing,
    );
    await tester.tap(find.text('Coupe Homme').last);
    await settleMocks(tester, rounds: 4);
    expect(
      cardValue('Services', 'Choisir'),
      findsOneWidget,
      reason: 'unticked',
    );
  });

  testWidgets('a first read that failed, then « Réessayer »: the specialist '
      'is still checked (the build\'s review #1)', (tester) async {
    final i = MockData.providers.indexWhere((p) => p.id == 'provider1');
    MockData.providers.removeAt(i); // the first read answers not_found
    await pump(tester, artistId: 'gone');
    MockData.providers.insert(i, salon);
    final slot = Provider.of<ProviderProvider>(
      tester.element(find.byType(BookingHubScreen)),
      listen: false,
    );
    await tester.runAsync(() => slot.loadProviderById(salon.id));
    await settleMocks(tester, rounds: 4);
    expect(find.text('Coupe Homme'), findsWidgets, reason: 'the salon is back');
    expect(find.textContaining('Pas avec'), findsNothing);
    expect(cardValue('Spécialiste', 'Pas de préférence'), findsOneWidget);
  });

  testWidgets('active services only', (tester) async {
    final i = MockData.providers.indexWhere((p) => p.id == 'provider1');
    MockData.providers[i] = salon.copyWith(
      services: [salon.services[0], salon.services[1].copyWith(active: false)],
    );
    await pump(tester);
    expect(find.text(salon.services[0].name), findsWidgets);
    expect(find.text(salon.services[1].name), findsNothing);
  });
}
