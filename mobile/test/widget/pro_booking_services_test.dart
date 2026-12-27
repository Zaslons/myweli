import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:myweli/core/access/pro_salon_scope.dart';
import 'package:myweli/core/di/dependency_injection.dart';
import 'package:myweli/core/theme/app_theme.dart';
import 'package:myweli/core/theme/text_styles.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/models/api_response.dart';
import 'package:myweli/models/appointment.dart';
import 'package:myweli/models/journal_day.dart';
import 'package:myweli/models/service.dart';
import 'package:myweli/providers/pro_appointment_provider.dart';
import 'package:myweli/providers/pro_artist_provider.dart';
import 'package:myweli/providers/pro_auth_provider.dart';
import 'package:myweli/providers/pro_journal_provider.dart';
import 'package:myweli/providers/pro_service_provider.dart';
import 'package:myweli/screens/provider/appointments/pro_appointment_detail_screen.dart';
import 'package:myweli/screens/provider/services/service_form_screen.dart';
import 'package:myweli/services/interfaces/pro_service_interface.dart';
import 'package:myweli/services/mock/mock_auth_service.dart';
import 'package:myweli/services/mock/mock_data.dart';
import 'package:myweli/services/mock/mock_image_upload_service.dart';
import 'package:myweli/services/mock/mock_pro_artist_service.dart';
import 'package:myweli/services/mock/mock_pro_service.dart';
import 'package:myweli/widgets/common/app_text_field.dart';
import 'package:myweli/widgets/pro/booking_services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../a11y/_a11y.dart';
import '../support/fonts.dart';
import '../support/frozen_clock.dart';
import '../support/pump_app.dart';
import '../support/settle.dart';
import '../support/sign_in.dart';
import '../support/surface.dart';

/// What was booked, on a booking's page in MyWeli Pro
/// (docs/design/pro-booking-names-services.md §3, §8).
///
/// The page said who comes, when, and for how much, and never for what. The
/// server always sent the names; the app dropped them.
///
/// The salon is the mock's « Salon Excellence »: `service1` is « Coupe Homme »
/// today, `service2` « Rasage ».
const _title = 'Prestations';
const _gone = 'Tresses africaines avec rajouts et perles';

class _Salon extends MockProService {
  late Appointment booking;

  /// While set, the read of the booking waits for it.
  Completer<void>? gate;
  bool offline = false;
  int catalogueReads = 0;

  /// While set, a read of the salon keeps its answer until it completes: what
  /// it says was true when it was asked.
  Completer<void>? meGate;

  @override
  Future<ApiResponse<MyProviderInfo>> getMyProvider({SalonId? salonId}) async {
    final gate = meGate;
    final answer = await super.getMyProvider(salonId: salonId);
    await gate?.future;
    return answer;
  }

  /// While set, « Services » has made the change and its answer is on its way.
  Completer<void>? changeGate;

  @override
  Future<ApiResponse<Service>> updateService(
    String serviceId,
    Map<String, dynamic> serviceData,
  ) async {
    final answer = await super.updateService(serviceId, serviceData);
    await changeGate?.future;
    return answer;
  }

  @override
  Future<ApiResponse<bool>> deleteService(String serviceId) async {
    final answer = await super.deleteService(serviceId);
    await changeGate?.future;
    return answer;
  }

  @override
  Future<ApiResponse<Appointment>> getAppointment(String appointmentId) async {
    await gate?.future;
    return offline
        ? ApiResponse.error('Pas de connexion', code: 'network')
        : ApiResponse.success(booking);
  }

  @override
  Future<ApiResponse<JournalDay>> getJournalDay(
    SalonId providerId,
    DateTime date,
  ) async => ApiResponse.success(
    JournalDay(date: '2026-03-11', artists: const [], appointments: [booking]),
  );

  @override
  Future<ApiResponse<bool>> markArrived(String appointmentId) async =>
      ApiResponse.success(true);

  @override
  Future<ApiResponse<List<Service>>> getProviderServices(SalonId providerId) {
    catalogueReads++;
    return super.getProviderServices(providerId);
  }
}

void main() {
  final salon = _Salon();

  setUpAll(() async {
    await initializeDateFormatting('fr_FR', null);
    await loadRealFonts();
    SharedPreferences.setMockInitialValues({});
    serviceLocator
      ..authService = MockAuthService()
      ..proService = salon
      ..proArtistService = MockProArtistService()
      ..imageUploadService = MockImageUploadService();
  });

  setUp(() {
    ProSalonScope.clear();
    salon
      ..gate = null
      ..meGate = null
      ..changeGate = null
      ..offline = false
      ..catalogueReads = 0;
  });

  /// The first was renamed since (« Coupe » when it was booked), the second
  /// deleted.
  Appointment booking({
    List<String> serviceIds = const ['service1', 'gone'],
    List<BookedService> serviceLines = const [
      BookedService(serviceId: 'service1', name: 'Coupe'),
      BookedService(serviceId: 'gone', name: _gone),
    ],
    SalonId providerId = const SalonId('provider1'),
    AppointmentStatus status = AppointmentStatus.pending,
    DateTime? at,
    String? clientName = 'Awa Koné',
  }) => Appointment(
    id: 'b1',
    userId: 'u1',
    providerId: providerId,
    serviceIds: serviceIds,
    serviceLines: serviceLines,
    artistId: 'artist1',
    appointmentDate: at ?? DateTime.utc(2026, 3, 11, 14),
    status: status,
    totalPrice: 15000,
    clientDisplayName: clientName,
    notes: 'Allergie à l’ammoniaque.',
    createdAt: DateTime.utc(2026, 3),
  );

  /// The page; [known]: « Ma journée » already held the booking.
  Future<({ProAuthProvider auth, GoRouter router})> open(
    WidgetTester tester,
    Appointment shown, {
    bool known = false,
    Size size = const Size(400, 1400),
    double scale = 1,
    String email = 'jean@salon-excellence.test',
    String at = '/pro/appointment/b1',
  }) async {
    salon.booking = shown;
    pinSurface(tester, size: size, scale: scale);
    freezeClock(DateTime.utc(2026, 3, 11, 10, 30));
    final auth = await signInPro(tester, email: email);
    final journal = ProSalonScope.track(ProJournalProvider());
    final services = ProServiceProvider();
    await tester.runAsync(() async {
      if (known) {
        await journal.load(
          const SalonId('provider1'),
          date: DateTime(2026, 3, 11),
        );
      }
      if (at.startsWith('/pro/services')) {
        await services.loadServices(const SalonId('provider1'));
      }
    });
    final router = GoRouter(
      initialLocation: at,
      routes: [
        GoRoute(
          path: '/pro/appointment/:id',
          builder: (_, state) => ProAppointmentDetailScreen(
            appointmentId: state.pathParameters['id']!,
          ),
        ),
        GoRoute(
          path: '/pro/services',
          builder: (_, _) => const Scaffold(body: Text('Le catalogue')),
          routes: [
            GoRoute(
              path: ':id',
              builder: (_, state) =>
                  ServiceFormScreen(serviceId: state.pathParameters['id']),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      wrapApp(
        theme: AppTheme.themeData(fontFamily: kRealFont),
        providers: [
          ChangeNotifierProvider<ProAuthProvider>.value(value: auth),
          ChangeNotifierProvider.value(
            value: ProSalonScope.track(ProAppointmentProvider()),
          ),
          ChangeNotifierProvider.value(value: journal),
          ChangeNotifierProvider.value(value: services),
          ChangeNotifierProvider(create: (_) => ProArtistProvider()),
        ],
        routerConfig: router,
      ),
    );
    await settleMocks(tester, rounds: 3);
    return (auth: auth, router: router);
  }

  /// The lines of the block, in the order they are drawn.
  List<String> names(WidgetTester tester) => [
    for (final t in tester.widgetList<Text>(
      find.descendant(
        of: find.byType(BookingServices),
        matching: find.byType(Text),
      ),
    ))
      if (t.data != _title) t.data!,
  ];
  double top(WidgetTester tester, String text) =>
      tester.getTopLeft(find.text(text)).dy;

  testWidgets('every service, one per line in the order it was booked: '
      'today’s name, and the one kept for a service deleted since', (
    tester,
  ) async {
    await open(tester, booking());
    expect(find.text(_title), findsOneWidget);
    expect(names(tester), ['Coupe Homme', _gone]);
    expect(top(tester, _gone), greaterThan(top(tester, 'Coupe Homme')));
    // Who, when, what; then the note, the status, « Accepter ».
    expect(top(tester, _title), greaterThan(top(tester, 'Date et heure')));
    expect(top(tester, _gone), lessThan(top(tester, 'Note du client')));
    expect(top(tester, _gone), lessThan(top(tester, 'Accepter')));
  });

  testWidgets('deleted since, on a booking made before the names were kept: '
      'it says so, and shows no code', (tester) async {
    await open(tester, booking(serviceLines: const []));
    expect(names(tester), ['Coupe Homme', 'Prestation supprimée']);
    expect(find.textContaining('gone'), findsNothing);
  });

  testWidgets('no service: no block', (tester) async {
    await open(tester, booking(serviceIds: const [], serviceLines: const []));
    expect(find.text('Date et heure'), findsOneWidget);
    expect(find.text(_title), findsNothing);
  });

  testWidgets('from « Ma journée »: there while the read is out, and after it '
      'failed', (tester) async {
    salon.gate = Completer<void>();
    await open(tester, booking(), known: true);
    expect(names(tester), ['Coupe Homme', _gone], reason: 'the read is out');

    salon.offline = true;
    salon.gate!.complete();
    await settleMocks(tester);
    expect(find.text('Réessayer'), findsOneWidget, reason: 'it failed');
    expect(names(tester), ['Coupe Homme', _gone]);
  });

  testWidgets('they stay after « Client arrivé », and once it is over', (
    tester,
  ) async {
    await open(tester, booking(status: AppointmentStatus.confirmed));
    await tester.tap(find.text('Client arrivé'));
    await settleMocks(tester);
    expect(find.text('Client arrivé'), findsNothing, reason: 'it is saved');
    expect(names(tester), ['Coupe Homme', _gone]);

    for (final status in AppointmentStatus.values) {
      await tester.pumpWidget(const SizedBox());
      await open(tester, booking(status: status));
      expect(names(tester), ['Coupe Homme', _gone], reason: status.name);
    }
  });

  // The server refuses them the catalogue's own read
  // (`GET /providers/{id}/services`): the page asks for none.
  testWidgets('a Collaborateur reads them too, and the page reads no '
      'catalogue', (tester) async {
    final page = await open(
      tester,
      booking(
        status: AppointmentStatus.confirmed,
        at: DateTime.utc(2026, 3, 14, 9),
        clientName: null,
      ),
      email: 'sonia.staff@myweli.test',
    );
    expect(page.auth.isStaff, isTrue, reason: 'or this is the owner again');
    expect(names(tester), ['Coupe Homme', _gone]);
    expect(salon.catalogueReads, 0);
  });

  testWidgets('another salon’s booking: this one’s names are not used, and '
      'nothing is called deleted', (tester) async {
    const other = SalonId('provider2');
    await open(tester, booking(providerId: other));
    expect(names(tester), ['Coupe', _gone], reason: 'as it was booked');

    await tester.pumpWidget(const SizedBox());
    await open(tester, booking(providerId: other, serviceLines: const []));
    expect(names(tester), ['2\u00a0prestations']);
  });

  group('« Services » is changed in the same session', () {
    late List<Service> before;
    int at() => MockData.providers.indexWhere((p) => p.id == 'provider1');

    setUp(() => before = MockData.providers[at()].services);
    tearDown(() {
      MockData.providers[at()] = MockData.providers[at()].copyWith(
        services: before,
      );
    });

    Future<void> save(WidgetTester tester) async {
      final name = find.descendant(
        of: find.byWidgetPredicate(
          (w) => w is AppTextField && w.label == 'Nom du service',
        ),
        matching: find.byType(TextField),
      );
      await tester.enterText(name, 'Coupe et brushing');
      await tester.ensureVisible(find.text('Enregistrer'));
      await tester.pump();
      await tester.tap(find.text('Enregistrer'));
      await settleMocks(tester, rounds: 4);
    }

    Future<void> rename(WidgetTester tester) async {
      await save(tester);
      expect(find.text('Le catalogue'), findsOneWidget, reason: 'it is saved');
    }

    Future<void> delete(WidgetTester tester) async {
      await tester.ensureVisible(find.text('Supprimer le service'));
      await tester.pump();
      await tester.tap(find.text('Supprimer le service'));
      await settleMocks(tester);
      await tester.tap(find.text('Supprimer le service').last);
      await settleMocks(tester, rounds: 4);
    }

    testWidgets('a rename: the page names it so', (tester) async {
      final page = await open(tester, booking(), at: '/pro/services/service1');
      await rename(tester);
      page.router.go('/pro/appointment/b1');
      await settleMocks(tester, rounds: 3);
      expect(names(tester), ['Coupe et brushing', _gone]);
    });

    testWidgets('a rename while an older read of the salon is out: that '
        'one’s answer does not win', (tester) async {
      final page = await open(tester, booking(), at: '/pro/services/service1');
      salon.meGate = Completer<void>();
      unawaited(page.auth.refreshMembership());
      await settleMocks(tester);
      final late = salon.meGate!;
      salon.meGate = null;
      await rename(tester);
      late.complete();
      await settleMocks(tester, rounds: 3);

      page.router.go('/pro/appointment/b1');
      await settleMocks(tester, rounds: 3);
      expect(names(tester), ['Coupe et brushing', _gone]);
    });

    testWidgets('a deletion: the page keeps the name it was booked under', (
      tester,
    ) async {
      final page = await open(tester, booking(), at: '/pro/services/service1');
      await delete(tester);
      expect(find.text('Le catalogue'), findsOneWidget, reason: 'it is gone');

      page.router.go('/pro/appointment/b1');
      await settleMocks(tester, rounds: 3);
      expect(names(tester), ['Coupe', _gone]);
    });

    for (final (what, change, after) in [
      ('a rename', save, 'Coupe et brushing'),
      ('a deletion', delete, 'Coupe'),
    ]) {
      testWidgets('$what, and they left the form before its answer: the page '
          'follows all the same', (tester) async {
        final page = await open(
          tester,
          booking(),
          at: '/pro/services/service1',
        );
        final answer = salon.changeGate = Completer<void>();
        await change(tester);
        page.router.go('/pro/appointment/b1');
        await settleMocks(tester, rounds: 3);
        expect(find.byType(ServiceFormScreen), findsNothing);

        answer.complete();
        await settleMocks(tester, rounds: 3);
        expect(names(tester), [after, _gone]);
      });
    }
  });

  group('at 200 % on 360 dp', () {
    double? size(WidgetTester tester, String name) =>
        tester.widget<Text>(find.text(name)).style?.fontSize;

    // Each is wider than the card in the page's own size.
    for (final word in [
      'Dermopigmentation',
      'Hydradermabrasion',
      'Photorajeunissement',
    ]) {
      testWidgets('« $word » is not broken: the names take the next size '
          'down, together', (tester) async {
        await open(
          tester,
          booking(
            serviceLines: [
              const BookedService(serviceId: 'service1', name: 'Coupe'),
              BookedService(serviceId: 'gone', name: '$word du visage'),
            ],
          ),
          size: const Size(360, 2400),
          scale: 2,
        );
        expect(tester.takeException(), isNull);
        expectNoMidWordBreak(tester, '$word du visage', '360 dp, 200 %');
        final next = AppTextStyles.bodyMedium.fontSize;
        expect(size(tester, '$word du visage'), next);
        expect(size(tester, 'Coupe Homme'), next);
      });
    }

    testWidgets('names that fit keep the page’s size', (tester) async {
      await open(tester, booking(), size: const Size(360, 2400), scale: 2);
      expect(size(tester, _gone), AppTextStyles.bodyLarge.fontSize);
    });

    testWidgets('a word no size can hold, and ten services: nothing is cut', (
      tester,
    ) async {
      final word = 'é' * 60;
      await open(
        tester,
        booking(
          serviceIds: [for (var i = 0; i < 10; i++) 'gone$i'],
          serviceLines: [
            BookedService(serviceId: 'gone0', name: word),
            for (var i = 1; i < 10; i++)
              BookedService(serviceId: 'gone$i', name: 'Soin $i'),
          ],
        ),
        size: kFloorPhone,
        scale: 2,
      );
      expect(tester.takeException(), isNull);
      expect(names(tester), hasLength(10));
      final drawn = tester.renderObject<RenderParagraph>(
        find.descendant(of: find.text(word), matching: find.byType(RichText)),
      );
      expect(drawn.maxLines, isNull);
      expect(drawn.overflow, isNot(TextOverflow.ellipsis));
      expect(drawn.didExceedMaxLines, isFalse);
      expect(
        tester.getSize(find.text(word)).height,
        greaterThan(tester.getSize(find.text('Soin 1')).height * 2),
        reason: 'it wraps inside the card',
      );
      await tester.ensureVisible(find.text('Accepter'));
      await tester.pump();
      expect(find.text('Accepter').hitTestable(), findsOneWidget);
    });
  });
}
