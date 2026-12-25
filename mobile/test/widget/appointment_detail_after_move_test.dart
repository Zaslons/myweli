import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:myweli/core/constants/unnamed_salon.dart';
import 'package:myweli/core/di/dependency_injection.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/models/api_response.dart';
import 'package:myweli/models/appointment.dart';
import 'package:myweli/providers/appointment_provider.dart';
import 'package:myweli/providers/auth_provider.dart';
import 'package:myweli/providers/locality_provider.dart';
import 'package:myweli/screens/appointments/appointment_detail_screen.dart';
import 'package:myweli/screens/appointments/reschedule_screen.dart';
import 'package:myweli/services/mock/mock_appointment_service.dart';
import 'package:myweli/services/mock/mock_auth_service.dart';
import 'package:myweli/services/mock/mock_locality_service.dart';
import 'package:myweli/widgets/booking/slot_picker.dart';
import 'package:myweli/widgets/common/app_button.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/frozen_clock.dart';
import '../support/pump_app.dart';
import '../support/settle.dart';
import '../support/surface.dart';
import '../support/write_answer.dart';

/// The server this page talks to: one booking, the free times of its salon,
/// and what it answers a move.
class _Server extends MockAppointmentService {
  /// What the server holds: what every read of the booking answers.
  late Appointment held;
  var reads = 0;
  final moves = <DateTime>[];

  /// The control: a move answered with the whole booking, which no server
  /// does today.
  var answersWhole = false;

  /// Whether the reads AFTER the page's opening are answered.
  ///
  /// The store reads the booking again behind an accepted move
  /// (docs/design/booking-reads-and-answers.md §3). By default that read
  /// reaches nobody here: the tests of B12.17 hold what the page shows from
  /// the move's ANSWER, until that read is back and for good when it fails.
  /// Answered, it would bring the salon back whatever the answer had done
  /// to it, and none of them could fail.
  var laterReadsAnswer = false;

  /// Held until completed: a move is out, not answered.
  Completer<void>? gate;

  @override
  Future<ApiResponse<Appointment>> getAppointmentById(String id) async {
    reads++;
    if (reads > 1 && !laterReadsAnswer) {
      throw const SocketException('no network');
    }
    return ApiResponse.success(held);
  }

  @override
  Future<ApiResponse<List<DateTime>>> getAvailableTimeSlots({
    required SalonId providerId,
    required DateTime date,
    List<String>? serviceIds,
    String? artistId,
    int? durationMinutes,
  }) async => ApiResponse.success([
    DateTime.utc(date.year, date.month, date.day, 9),
    DateTime.utc(date.year, date.month, date.day, 16, 30),
  ]);

  @override
  Future<ApiResponse<Appointment>> rescheduleAppointment({
    required String id,
    required DateTime newDateTime,
  }) async {
    moves.add(newDateTime);
    await gate?.future;
    held = held.copyWith(appointmentDate: newDateTime);
    // As `POST /appointments/{id}/reschedule` answers: the stored row, WITHOUT
    // the salon's facts, which the server adds on its read routes only.
    return ApiResponse.success(answersWhole ? held : asAWriteAnswers(held));
  }
}

/// The booking's page after its client moved it (BACKLOG B12.17;
/// docs/design/booking-write-answers.md §1).
///
/// The page reads the booking the store holds. A move's answer was laid over
/// it, and that answer carries nothing of the salon: until the page was
/// opened again it named « Salon », lost the address, the ways to reach the
/// salon, the services and the specialist, showed the hour on Abidjan's
/// clock, offered the default booking window to a second move, and opened the
/// deposit on no account to pay.
void main() {
  final server = _Server();

  setUpAll(() async {
    await initializeDateFormatting('fr_FR', null);
    SharedPreferences.setMockInitialValues({});
    serviceLocator
      ..appointmentService = server
      ..authService = MockAuthService()
      ..localityService = MockLocalityService();
  });

  /// A salon in Lagos, one hour ahead of Abidjan: 14:00 UTC is 15:00 there.
  /// Pending, two days ahead, a deposit still to send.
  Appointment booking() => Appointment(
    id: 'a1',
    userId: 'u1',
    providerId: const SalonId('p1'),
    serviceIds: const ['s1', 's2'],
    artistId: 'artist1',
    appointmentDate: DateTime.utc(2027, 3, 12, 14),
    status: AppointmentStatus.pending,
    totalPrice: 20000,
    depositAmount: 6000,
    balanceDue: 14000,
    durationMinutes: 180,
    currency: 'XOF',
    createdAt: DateTime.utc(2027, 3),
    // The salon's facts, as a read of the booking carries them.
    providerName: 'Beauté Divine',
    providerSlug: 'beaute-divine',
    providerStatus: 'active',
    providerPhone: '+2348030000001',
    providerWhatsapp: '+2348030000002',
    providerAddress: '12 Adeola Odeku Street',
    providerLatitude: 6.4281,
    providerLongitude: 3.4219,
    providerCommune: 'Victoria Island',
    providerCity: 'Lagos',
    providerCountryCode: 'NG',
    providerTimezone: 'Africa/Lagos',
    providerCurrency: 'XOF',
    depositMobileMoneyOperator: 'wave',
    depositMobileMoneyNumber: '+2348030000003',
    artistName: 'Awa',
    serviceNames: const ['Tresses', 'Soin'],
    providerBookingHorizonDays: 30,
    providerMinimumNoticeMinutes: 120,
  );

  setUp(() {
    freezeClock(DateTime.utc(2027, 3, 10, 8));
    server
      ..held = booking()
      ..reads = 0
      ..answersWhole = false
      ..laterReadsAnswer = false
      ..gate = null
      ..moves.clear();
  });

  final page = find.byType(AppointmentDetailScreen);
  Finder onPage(Finder what) => find.descendant(of: page, matching: what);
  final move = onPage(find.widgetWithText(AppButton, 'Reporter'));
  final offer = onPage(find.widgetWithText(AppButton, 'Envoyer l’acompte'));

  Future<void> open(WidgetTester tester) async {
    pinSurface(tester, size: const Size(400, 2400));
    await tester.pumpWidget(
      wrapApp(
        providers: [
          ChangeNotifierProvider(create: (_) => AuthProvider()),
          ChangeNotifierProvider(create: (_) => AppointmentProvider()),
          ChangeNotifierProvider(create: (_) => LocalityProvider()),
        ],
        home: const AppointmentDetailScreen(appointmentId: 'a1'),
      ),
    );
    await settleMocks(tester, rounds: 3);
  }

  /// « Reporter », the same day at 17:30 by the salon's clock, confirmed.
  Future<void> moveIt(WidgetTester tester) async {
    await tester.tap(move);
    await settleMocks(tester, rounds: 3);
    expect(find.byType(RescheduleScreen), findsOneWidget);
    await tester.tap(find.text('17:30'));
    await tester.pump();
    await tester.tap(find.widgetWithText(AppButton, 'Reporter à 17:30'));
    await settleMocks(tester, rounds: 3);
    expect(find.byType(RescheduleScreen), findsNothing);
    expect(server.moves, [
      DateTime.utc(2027, 3, 12, 16, 30),
    ], reason: 'the scenario: the server moved it, once');
    expect(find.text('Rendez-vous reporté'), findsOneWidget);
  }

  /// What the page no longer says of the salon and of the booking's content:
  /// every missing piece at once, so that a red run names them all.
  List<String> missingOnPage() => [
    if (onPage(find.text('Beauté Divine')).evaluate().length != 1)
      'the salon’s name',
    if (onPage(find.text(kUnnamedSalon)).evaluate().isNotEmpty)
      '(named « $kUnnamedSalon » instead)',
    if (onPage(find.text('12 Adeola Odeku Street')).evaluate().length != 1)
      'the address',
    for (final way in ['Itinéraire', 'Appeler', 'WhatsApp', 'Voir le salon'])
      if (onPage(find.widgetWithText(AppButton, way)).evaluate().length != 1)
        '« $way »',
    if (onPage(find.text('Prestations')).evaluate().length != 1)
      'the « Prestations » section',
    for (final service in ['Tresses', 'Soin'])
      if (onPage(find.text(service)).evaluate().length != 1)
        'the service « $service »',
    if (onPage(find.text('Spécialiste')).evaluate().length != 1 ||
        onPage(find.text('Awa')).evaluate().length != 1)
      'the « Spécialiste » row',
  ];

  testWidgets('the control: before any move, the page names the salon, its '
      'address, the ways to reach it, the services and the specialist, at '
      'the salon’s hour', (tester) async {
    await open(tester);
    expect(missingOnPage(), isEmpty);
    expect(onPage(find.text('15:00 – 18:00')), findsOneWidget);
    expect(move, findsOneWidget);
    expect(offer, findsOneWidget);
  });

  testWidgets('after « Reporter », the page still names the salon, its '
      'address, the ways to reach it, the services and the specialist', (
    tester,
  ) async {
    await open(tester);
    await moveIt(tester);
    expect(missingOnPage(), isEmpty);
  });

  testWidgets('after « Reporter », the new hour is on the salon’s clock, not '
      'on Abidjan’s', (tester) async {
    await open(tester);
    await moveIt(tester);
    // 16:30 UTC: 17:30 in Lagos, where the salon is.
    expect([
      if (onPage(find.text('17:30 – 20:30')).evaluate().length != 1)
        'not the salon’s hour, 17:30 – 20:30',
      if (onPage(find.text('16:30 – 19:30')).evaluate().isNotEmpty)
        'Abidjan’s hour instead, 16:30 – 19:30',
    ], isEmpty);
  });

  testWidgets('after « Reporter », a second one offers the salon’s own '
      'booking window, on its clock, and says which booking it moves', (
    tester,
  ) async {
    await open(tester);
    await moveIt(tester);

    await tester.tap(move);
    await settleMocks(tester, rounds: 3);
    final picker = tester.widget<SlotPicker>(find.byType(SlotPicker));
    expect(picker.horizon, const Duration(days: 30));
    expect(picker.minimumNotice, const Duration(minutes: 120));
    expect(picker.tz, 'Africa/Lagos');
    final again = find.byType(RescheduleScreen);
    expect(
      find.descendant(of: again, matching: find.text('Beauté Divine')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: again, matching: find.text('Tresses · Soin')),
      findsOneWidget,
    );
  });

  testWidgets('after « Reporter », « Envoyer l’acompte » still opens on the '
      'salon’s account to pay', (tester) async {
    await open(tester);
    await moveIt(tester);

    await tester.tap(offer);
    await settleMocks(tester, rounds: 2);
    final sheet = find.byType(BottomSheet);
    expect(sheet, findsOneWidget);
    expect([
      if (find
          .descendant(of: sheet, matching: find.text('+2348030000003'))
          .evaluate()
          .isEmpty)
        'no number to pay to',
      if (find
          .textContaining('n’a pas encore configuré de compte')
          .evaluate()
          .isNotEmpty)
        '« Ce salon n’a pas encore configuré de compte pour l’acompte. »',
    ], isEmpty);
  });

  testWidgets('the control: the same move answered with a whole booking loses '
      'nothing — the four tests above fail on the answer’s shape', (
    tester,
  ) async {
    server.answersWhole = true;
    await open(tester);
    await moveIt(tester);
    expect(missingOnPage(), isEmpty);
    expect(onPage(find.text('17:30 – 20:30')), findsOneWidget);
    expect(
      server.reads,
      2,
      reason: 'read once more behind the move, and nobody answered',
    );
  });

  // BACKLOG B12.18 (docs/design/booking-reads-and-answers.md §3).

  /// The page's three writes, found by what they are: busy, a button's words
  /// give way to a loader.
  Finder theButton(String words) =>
      onPage(find.byWidgetPredicate((w) => w is AppButton && w.text == words));
  const writes = ['Reporter', 'Annuler le rendez-vous', 'Envoyer l’acompte'];

  testWidgets('a move still out and another request ended: « Reporter », '
      '« Annuler le rendez-vous » and « Envoyer l’acompte » stay busy — the '
      'end of any request gave them back, and a second move could '
      'leave', (tester) async {
    await open(tester);
    for (final words in writes) {
      expect(tester.widget<AppButton>(theButton(words)).isLoading, isFalse);
    }
    final store = tester.element(page).read<AppointmentProvider>();

    server.gate = Completer();
    final moving = store.rescheduleAppointment(
      id: 'a1',
      newDateTime: DateTime.utc(2027, 3, 12, 16, 30),
    );
    await tester.pump();

    // Another request ends, and takes the one flag with it.
    final listing = store.loadAppointments();
    await settleMocks(tester, rounds: 3);
    await listing;
    await tester.pump();
    expect(store.isLoading, isFalse, reason: 'the scenario');
    expect(server.moves, hasLength(1), reason: 'the scenario: still out');

    for (final words in writes) {
      expect(
        tester.widget<AppButton>(theButton(words)).isLoading,
        isTrue,
        reason: '« $words »',
      );
    }

    server.gate!.complete();
    await settleMocks(tester, rounds: 3);
    expect(await moving, isTrue);
    await tester.pump();
    for (final words in writes) {
      expect(
        tester.widget<AppButton>(theButton(words)).isLoading,
        isFalse,
        reason: '« $words », once the move is back',
      );
    }
  });

  testWidgets('the salon gave the booking to someone else since the page was '
      'read: after « Reporter » the row « Spécialiste » names her, from the '
      'name the answer keeps with the booking — with no read behind '
      'it', (tester) async {
    await open(tester);
    expect(onPage(find.text('Awa')), findsOneWidget, reason: 'the scenario');
    // The salon's own move writes the specialist and her name together.
    server.held = Appointment.fromJson({
      ...server.held.toJson(),
      'artistId': 'artist2',
      'artistNameKept': 'Fatou',
      'artistName': 'Fatou',
    });

    await moveIt(tester);

    expect(server.reads, 2, reason: 'the scenario: nobody answered the read');
    expect(onPage(find.text('Spécialiste')), findsOneWidget);
    expect(onPage(find.text('Fatou')), findsOneWidget);
    expect(onPage(find.text('Awa')), findsNothing);
  });

  testWidgets('the salon removed its WhatsApp number since the page was '
      'read: after « Reporter », the read behind the move takes « WhatsApp » '
      'off the page — and the rest of the salon stays', (tester) async {
    await open(tester);
    final whatsapp = onPage(find.widgetWithText(AppButton, 'WhatsApp'));
    expect(whatsapp, findsOneWidget, reason: 'the scenario');
    server
      ..laterReadsAnswer = true
      ..held = Appointment.fromJson({
        ...server.held.toJson(),
        'providerWhatsapp': null,
      });

    await moveIt(tester);
    await settleMocks(tester, rounds: 2);

    expect(server.reads, 2, reason: 'the scenario: read behind the move');
    expect(whatsapp, findsNothing);
    expect(onPage(find.text('Beauté Divine')), findsOneWidget);
    expect(onPage(find.widgetWithText(AppButton, 'Appeler')), findsOneWidget);
    expect(onPage(find.text('17:30 – 20:30')), findsOneWidget);
  });

  testWidgets('the control of the last one: the same move, and nobody answers '
      'the read behind it — « WhatsApp » stays, as held', (tester) async {
    await open(tester);
    server.held = Appointment.fromJson({
      ...server.held.toJson(),
      'providerWhatsapp': null,
    });

    await moveIt(tester);
    await settleMocks(tester, rounds: 2);

    expect(onPage(find.widgetWithText(AppButton, 'WhatsApp')), findsOneWidget);
  });
}
