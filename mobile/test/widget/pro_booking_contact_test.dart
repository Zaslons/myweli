import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:myweli/core/access/pro_salon_scope.dart';
import 'package:myweli/core/constants/failure_messages.dart';
import 'package:myweli/core/di/dependency_injection.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/core/utils/team_error_messages.dart';
import 'package:myweli/models/api_response.dart';
import 'package:myweli/models/appointment.dart';
import 'package:myweli/models/journal_day.dart';
import 'package:myweli/providers/pro_appointment_provider.dart';
import 'package:myweli/providers/pro_auth_provider.dart';
import 'package:myweli/providers/pro_journal_provider.dart';
import 'package:myweli/screens/provider/appointments/pro_appointment_detail_screen.dart';
import 'package:myweli/services/interfaces/pro_service_interface.dart';
import 'package:myweli/services/mock/mock_auth_service.dart';
import 'package:myweli/services/mock/mock_pro_service.dart';
import 'package:myweli/widgets/common/app_button.dart';
import 'package:myweli/widgets/common/app_skeleton.dart';
import 'package:provider/provider.dart';

import '../support/frozen_clock.dart';
import '../support/pump_app.dart';
import '../support/settle.dart';
import '../support/sign_in.dart';
import '../support/surface.dart';
import '../support/url_launcher.dart';

/// « Détails », in MyWeli Pro: it reads the ONE booking, with its client's
/// number, and says where that read stands
/// (docs/design/client-phone-for-salon.md §3.5).
///
/// It used to read the salon's whole list. A failed read emptied it, and the
/// page drew an invented booking: « Client », « En attente », with « Accepter »
/// and « Rejeter ».
const _number = '+2250700000101';
const _shown = '+225 07 00 00 01 01';
const _unproven = 'Donné par le client, non vérifié';
const _proven = 'Numéro du compte client';
const _notLoaded = 'Numéro non chargé.';

typedef _Answer = ApiResponse<Appointment>;

class _Salon extends MockProService {
  /// What each successive read of the booking answers; the last repeats.
  List<_Answer> answers = [];

  /// While set, the read waits for it.
  Completer<void>? gate;
  final List<String> asked = [];
  int listReads = 0;
  List<Appointment> list = [];
  List<Appointment> day = [];

  /// How the server answers a change of salon; null: it accepts.
  ApiResponse<MyProviderInfo>? switchRefusal;

  /// Whose capture was asked for, and what « Réessayer » waits on.
  final List<String> captures = [];
  Completer<void>? switchGate;

  void clear() {
    answers = [];
    gate = null;
    captures.clear();
    switchGate = null;
    asked.clear();
    listReads = 0;
    list = [];
    day = [];
    switchRefusal = null;
    saveAnswer = ApiResponse.success(true);
    saveGate = null;
    saves.clear();
  }

  @override
  Future<_Answer> getAppointment(String appointmentId) async {
    asked.add(appointmentId);
    final answer =
        answers[asked.length - 1 < answers.length
            ? asked.length - 1
            : answers.length - 1];
    await gate?.future;
    return answer;
  }

  @override
  Future<ApiResponse<List<Appointment>>> getProviderAppointments(
    SalonId providerId, {
    AppointmentStatus? status,
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    listReads++;
    return ApiResponse.success(List.of(list));
  }

  @override
  Future<ApiResponse<JournalDay>> getJournalDay(
    SalonId providerId,
    DateTime date,
  ) async => ApiResponse.success(
    JournalDay(date: '2026-03-11', artists: const [], appointments: day),
  );

  /// How the server answers the page's saves, and what they wait for.
  ApiResponse<bool> saveAnswer = ApiResponse.success(true);
  Completer<void>? saveGate;
  final List<String> saves = [];

  Future<ApiResponse<bool>> _save(String what) async {
    saves.add(what);
    await saveGate?.future;
    return saveAnswer;
  }

  @override
  Future<ApiResponse<bool>> markArrived(String appointmentId) =>
      _save('arrived');

  @override
  Future<ApiResponse<bool>> acceptAppointment(String appointmentId) =>
      _save('accept');

  @override
  Future<ApiResponse<bool>> rejectAppointment(
    String appointmentId,
    String? reason,
  ) => _save('reject');

  @override
  Future<ApiResponse<bool>> markAppointmentComplete(String appointmentId) =>
      _save('complete');

  @override
  Future<ApiResponse<bool>> markNoShow(String appointmentId) =>
      _save('no-show');

  @override
  Future<ApiResponse<String>> depositScreenshotUrl(String appointmentId) async {
    captures.add(appointmentId);
    return ApiResponse.error('x');
  }

  @override
  Future<ApiResponse<MyProviderInfo>> getMyProvider({SalonId? salonId}) async {
    if (salonId != null) await switchGate?.future;
    final refusal = switchRefusal;
    if (salonId != null && refusal != null) return refusal;
    return super.getMyProvider(salonId: salonId);
  }
}

/// Another store of the salon, hearing what changed.
class _Others implements HearsBookingChanges {
  _Others(this.heard);
  final List<BookingChange> heard;
  @override
  void bookingChanged(BookingChange change) => heard.add(change);
  @override
  void resetForSalonSwitch() {}
}

void main() {
  final salon = _Salon();

  /// The booking in the route: a page opened by `go` keeps its State when it
  /// changes.
  late ValueNotifier<String> shownId;

  setUpAll(() async {
    await initializeDateFormatting('fr_FR', null);
    serviceLocator.authService = MockAuthService();
    serviceLocator.proService = salon;
  });

  setUp(() {
    salon.clear();
    ProSalonScope.clear();
    shownId = ValueNotifier('b1');
  });

  /// Made by a client, today at 14:00 in Abidjan; the clock is 10:30.
  Appointment booking({
    AppointmentStatus status = AppointmentStatus.pending,
    ClientContact? contact,
    String userId = 'u1',
    String? typed,
    DateTime? arrivedAt,
  }) => Appointment(
    id: 'b1',
    userId: userId,
    providerId: const SalonId('provider1'),
    serviceIds: const ['service1'],
    appointmentDate: DateTime.utc(2026, 3, 11, 14),
    status: status,
    totalPrice: 15000,
    clientDisplayName: 'Awa Koné',
    clientPhone: typed,
    clientContact: contact,
    arrivedAt: arrivedAt,
    createdAt: DateTime.utc(2026, 3),
  );
  const given = ClientContact(phone: _number, verified: false);

  _Answer ok(Appointment a) => ApiResponse.success(a);
  final offline = _Answer.error(kNoConnectionMessage, code: 'network');

  late ProAuthProvider auth;
  late ProAppointmentProvider list;

  Future<void> open(
    WidgetTester tester, {
    SalonId? salonId,
    String email = 'jean@salon-excellence.test',
    bool fromList = false,
    bool fromJournal = false,
  }) async {
    pinSurface(tester, size: const Size(400, 1400));
    freezeClock(DateTime.utc(2026, 3, 11, 10, 30));
    // The mock keeps the salon a previous test changed to, as the phone does.
    await tester.runAsync(
      () => serviceLocator.authService.setSelectedProviderSalon(null),
    );
    auth = await signInPro(tester, email: email);
    final appointments = list = ProSalonScope.track(ProAppointmentProvider());
    final journal = ProSalonScope.track(ProJournalProvider());
    if (fromList) {
      await appointments.loadAppointments(const SalonId('provider1'));
    }
    if (fromJournal) await journal.load(const SalonId('provider1'));
    salon.listReads = 0;
    await tester.pumpWidget(
      wrapApp(
        providers: [
          ChangeNotifierProvider<ProAuthProvider>.value(value: auth),
          ChangeNotifierProvider.value(value: appointments),
          ChangeNotifierProvider.value(value: journal),
        ],
        home: ValueListenableBuilder<String>(
          valueListenable: shownId,
          builder: (_, id, _) =>
              ProAppointmentDetailScreen(appointmentId: id, salonId: salonId),
        ),
      ),
    );
  }

  /// The invented booking's marks, and any booking's.
  void expectNoBooking() {
    for (final text in [
      'Client',
      'Awa Koné',
      'En attente',
      'Accepter',
      'Rejeter',
      'Date et heure',
      'Téléphone',
    ]) {
      expect(find.text(text), findsNothing, reason: '« $text »');
    }
  }

  Finder button(String text) => find.widgetWithText(AppButton, text);

  // docs/design/network-time-limits.md §4.2. The page used to say nothing when
  // one of these failed: the button just came back.
  group('a save that did not go through', () {
    final unanswered = ApiResponse<bool>.error(
      kMaybeSavedMessage,
      code: 'network',
    );

    for (final (text, call, status) in [
      ('Accepter', 'accept', AppointmentStatus.pending),
      ('Rejeter', 'reject', AppointmentStatus.pending),
      ('Marquer comme terminé', 'complete', AppointmentStatus.confirmed),
      ('Client arrivé', 'arrived', AppointmentStatus.confirmed),
      ('Marquer comme absent', 'no-show', AppointmentStatus.confirmed),
    ]) {
      testWidgets('« $text »: says so, stays, and reads the booking again', (
        tester,
      ) async {
        final before = booking(status: status);
        salon
          // « Absent » is offered once the hour has passed.
          ..answers = [
            ok(before.copyWith(appointmentDate: DateTime.utc(2026, 3, 11, 9))),
            // It had gone through: only its answer was lost.
            ok(booking(status: AppointmentStatus.completed)),
          ]
          ..saveAnswer = unanswered;
        await open(tester);
        await settleMocks(tester);
        expect(salon.asked, hasLength(1));

        await tester.tap(button(text));
        await tester.pump();
        if (call == 'no-show') {
          await settleMocks(tester);
          await tester.tap(find.text('Marquer absent'));
        }
        await settleMocks(tester);

        expect(salon.saves, [call]);
        expect(find.text(kMaybeSavedMessage), findsOneWidget);
        expect(salon.asked, ['b1', 'b1'], reason: 'read again');
        expect(find.text('Terminé'), findsOneWidget, reason: 'the truth');
        expect(button(text), findsNothing);
        await tester.pump(const Duration(seconds: 10)); // the bar's own timer
      });
    }

    testWidgets('a refusal says the server’s sentence', (tester) async {
      salon
        ..answers = [ok(booking())]
        ..saveAnswer = ApiResponse.error('Refusé.', code: 'invalid_state');
      await open(tester);
      await settleMocks(tester);
      await tester.tap(button('Accepter'));
      await settleMocks(tester);
      expect(find.text('Refusé.'), findsOneWidget);
      expect(find.text('Rendez-vous accepté'), findsNothing);
      await tester.pump(const Duration(seconds: 10));
    });

    testWidgets('the booking stays on screen when it cannot be read again', (
      tester,
    ) async {
      salon
        ..answers = [ok(booking()), offline]
        ..saveAnswer = unanswered;
      await open(tester);
      await settleMocks(tester);
      await tester.tap(button('Accepter'));
      await settleMocks(tester);
      expect(find.text('Awa Koné'), findsOneWidget);
      expect(button('Accepter'), findsOneWidget, reason: 'and can be pressed');
      await tester.pump(const Duration(seconds: 10));
    });

    testWidgets('two presses in the same instant send one save', (
      tester,
    ) async {
      salon
        ..answers = [ok(booking())]
        ..saveAnswer = ApiResponse.error('Refusé.');
      await open(tester);
      await settleMocks(tester);
      // Both before the page is drawn again without its buttons.
      final accept = tester.widget<AppButton>(button('Accepter')).onPressed!;
      final reject = tester.widget<AppButton>(button('Rejeter')).onPressed!;
      accept();
      reject();
      await settleMocks(tester);
      expect(salon.saves, ['accept']);
      await tester.pump(const Duration(seconds: 10));
    });

    testWidgets('while it is out, its button spins and the other waits', (
      tester,
    ) async {
      salon
        ..answers = [ok(booking())]
        ..saveGate = Completer();
      await open(tester);
      await settleMocks(tester);
      await tester.tap(button('Accepter'));
      await tester.pump();
      expect(find.text('Accepter'), findsNothing, reason: 'the spinner');
      expect(tester.widget<AppButton>(button('Rejeter')).onPressed, isNull);
      salon.saveAnswer = ApiResponse.error('Refusé.');
      salon.saveGate!.complete();
      await settleMocks(tester);
      expect(button('Accepter'), findsOneWidget);
      expect(tester.widget<AppButton>(button('Rejeter')).onPressed, isNotNull);
      await tester.pump(const Duration(seconds: 10));
    });
  });

  group('the number', () {
    testWidgets('a client’s own, unproven: read grouped, used as stored, and '
        'said so — from the one booking, never the list', (tester) async {
      salon.answers = [ok(booking(contact: given))];
      await open(tester);
      await settleMocks(tester);
      expect(find.text('Téléphone'), findsOneWidget);
      expect(find.text(_shown), findsOneWidget);
      expect(find.text(_unproven), findsOneWidget);
      expect(find.text(_proven), findsNothing);
      expect(salon.asked, ['b1']);
      expect(salon.listReads, 0);

      final opened = stubUrlLauncher();
      await tester.tap(button('Appeler'));
      await tester.tap(button('WhatsApp'));
      await tester.pump();
      expect(opened, [
        'launch tel:$_number',
        'launch https://wa.me/2250700000101',
      ]);
    });

    testWidgets('proven: the client card’s own line', (tester) async {
      salon.answers = [
        ok(
          booking(contact: const ClientContact(phone: _number, verified: true)),
        ),
      ];
      await open(tester);
      await settleMocks(tester);
      expect(find.text(_proven), findsOneWidget);
      expect(find.text(_unproven), findsNothing);
    });

    testWidgets('a walk-in’s, typed by the salon: on the row already, callable '
        'before any answer, with no line', (tester) async {
      final walkIn = booking(userId: 'manual', typed: _number);
      salon
        ..list = [walkIn]
        ..answers = [ok(walkIn)]
        ..gate = Completer();
      await open(tester, fromList: true);
      await tester.pump();
      expect(find.text(_shown), findsOneWidget);
      expect(button('Appeler'), findsOneWidget);
      expect(find.byType(AppSkeleton), findsNothing);
      for (final line in [_unproven, _proven]) {
        expect(find.text(line), findsNothing);
      }
      salon.gate!.complete();
      await settleMocks(tester);
      expect(find.text(_shown), findsOneWidget);
    });

    testWidgets('a walk-in without one waits for none, and misses none', (
      tester,
    ) async {
      salon
        ..list = [booking(userId: 'manual')]
        ..answers = [offline]
        ..gate = Completer();
      await open(tester, fromList: true);
      await tester.pump();
      expect(find.text('Awa Koné'), findsOneWidget, reason: 'the booking');
      expect(find.text('Téléphone'), findsNothing);
      salon.gate!.complete();
      await settleMocks(tester);
      expect(find.text('Téléphone'), findsNothing);
      expect(find.text(_notLoaded), findsNothing);
    });

    testWidgets('a walk-in’s stays when the read fails: nothing is missing', (
      tester,
    ) async {
      final walkIn = booking(userId: 'manual', typed: _number);
      salon
        ..list = [walkIn]
        ..answers = [offline];
      await open(tester, fromList: true);
      await settleMocks(tester);
      expect(find.text(_shown), findsOneWidget);
      expect(find.text(_notLoaded), findsNothing);
    });

    testWidgets('none to give: no « Téléphone » at all', (tester) async {
      for (final a in [booking(), booking(userId: 'manual')]) {
        await tester.pumpWidget(const SizedBox()); // a page of its own
        salon.clear();
        salon.answers = [ok(a)];
        await open(tester);
        await settleMocks(tester);
        expect(find.text('Awa Koné'), findsOneWidget, reason: 'the booking');
        expect(find.text('Téléphone'), findsNothing);
        expect(button('Appeler'), findsNothing);
      }
    });

    testWidgets('nothing on the phone can open it: it says so, for both', (
      tester,
    ) async {
      salon.answers = [ok(booking(contact: given))];
      await open(tester);
      await settleMocks(tester);
      stubUrlLauncher(opens: false);
      for (final action in ['Appeler', 'WhatsApp']) {
        await tester.tap(button(action));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          find.text('Impossible d’ouvrir l’application.'),
          findsOneWidget,
          reason: action,
        );
        await tester.pump(const Duration(seconds: 6));
        await tester.pump(const Duration(seconds: 1));
      }
    });
  });

  group('the booking is known (the list, « Ma journée »)', () {
    for (final (from, fromList) in [('the list', true), ('the day', false)]) {
      testWidgets('from $from: it shows at once, its number on the way', (
        tester,
      ) async {
        salon
          ..list = fromList ? [booking()] : []
          ..day = fromList ? [] : [booking()]
          ..answers = [ok(booking(contact: given))]
          ..gate = Completer();
        await open(tester, fromList: fromList, fromJournal: !fromList);
        await tester.pump();
        expect(find.text('Awa Koné'), findsOneWidget);
        expect(find.text('Accepter'), findsOneWidget);
        expect(find.text('Téléphone'), findsOneWidget);
        expect(find.bySemanticsLabel('Chargement du numéro…'), findsOneWidget);
        expect(button('Appeler'), findsNothing);
        salon.gate!.complete();
        await settleMocks(tester);
        expect(find.text(_shown), findsOneWidget);
        expect(find.byType(AppSkeleton), findsNothing);
      });

      testWidgets(
        'from $from, and the read fails: the booking stays, the block '
        'says so, « Réessayer » brings the number',
        (tester) async {
          salon
            ..list = fromList ? [booking()] : []
            ..day = fromList ? [] : [booking()]
            ..answers = [offline, ok(booking(contact: given))];
          await open(tester, fromList: fromList, fromJournal: !fromList);
          await settleMocks(tester);
          expect(find.text('Awa Koné'), findsOneWidget);
          expect(find.text(_notLoaded), findsOneWidget);
          expect(find.text('Chargement impossible'), findsNothing);
          await tester.tap(find.text('Réessayer'));
          await settleMocks(tester);
          expect(find.text(_shown), findsOneWidget);
          expect(find.text(_notLoaded), findsNothing);
        },
      );
    }

    testWidgets('no longer theirs to read: the row leaves the page too', (
      tester,
    ) async {
      salon
        ..list = [booking()]
        ..answers = [_Answer.error('x', code: 'forbidden')];
      await open(tester, fromList: true);
      await settleMocks(tester, rounds: 2);
      expect(find.text('Rendez-vous introuvable'), findsOneWidget);
      expectNoBooking();
    });
  });

  group('opened cold (a notification, the client card, « Revenus »)', () {
    testWidgets('a skeleton, then the booking', (tester) async {
      salon
        ..answers = [ok(booking(contact: given))]
        ..gate = Completer();
      await open(tester);
      await tester.pump();
      expect(find.byType(SkeletonDetail), findsOneWidget);
      expectNoBooking();
      salon.gate!.complete();
      await settleMocks(tester);
      expect(find.byType(SkeletonDetail), findsNothing);
      expect(find.text('Awa Koné'), findsOneWidget);
      expect(find.text(_shown), findsOneWidget);
    });

    testWidgets('the read fails: an error and its retry — never the invented '
        'booking with « Accepter »', (tester) async {
      salon.answers = [
        offline,
        _Answer.error(kGenericErrorMessage, code: 'internal'),
        ok(booking(contact: given)),
      ];
      await open(tester);
      await settleMocks(tester);
      expect(find.text('Chargement impossible'), findsOneWidget);
      expect(find.text(kNoConnectionMessage), findsOneWidget);
      expectNoBooking();
      await tester.tap(button('Réessayer'));
      await settleMocks(tester);
      expect(find.text(kGenericErrorMessage), findsOneWidget);
      expectNoBooking();
      await tester.tap(button('Réessayer'));
      await settleMocks(tester);
      expect(find.text('Awa Koné'), findsOneWidget);
      expect(salon.listReads, 0);
    });

    for (final code in ['not_found', 'forbidden']) {
      testWidgets('$code: « Rendez-vous introuvable », with nothing to retry', (
        tester,
      ) async {
        salon.answers = [_Answer.error('x', code: code)];
        await open(tester);
        await settleMocks(tester, rounds: 2);
        expect(find.text('Rendez-vous introuvable'), findsOneWidget);
        expect(button('Réessayer'), findsNothing);
        expectNoBooking();
      });
    }
  });

  group('a notification about another salon', () {
    const other = SalonId('provider2');

    testWidgets('the app changes salon first, then reads the booking', (
      tester,
    ) async {
      salon.answers = [ok(booking(contact: given))];
      await open(tester, salonId: other);
      expect(salon.asked, isEmpty, reason: 'not before the change');
      await settleMocks(tester, rounds: 4);
      expect(auth.activeSalonId, other);
      expect(salon.asked, ['b1']);
      expect(find.text(_shown), findsOneWidget);
    });

    testWidgets('the same id in the open salon’s list is not that booking', (
      tester,
    ) async {
      salon
        ..list = [booking()]
        ..answers = [ok(booking(contact: given))]
        ..gate = Completer();
      await open(tester, salonId: other, fromList: true);
      await tester.pump();
      expectNoBooking();
      salon.gate!.complete();
      await settleMocks(tester, rounds: 4);
      expect(find.text('Awa Koné'), findsOneWidget);
    });

    for (final (why, refusal, said) in [
      (
        'refused',
        ApiResponse<MyProviderInfo>.error('x', code: 'forbidden'),
        salonSwitchRefusedMessage,
      ),
      (
        'no network',
        ApiResponse<MyProviderInfo>.error(
          kNoConnectionMessage,
          code: 'network',
        ),
        kNoConnectionMessage,
      ),
    ]) {
      testWidgets(
        '$why: it says so, asks nothing of the salon that is open, and '
        '« Réessayer » changes salon again',
        (tester) async {
          salon
            ..answers = [ok(booking(contact: given))]
            ..switchRefusal = refusal;
          await open(tester, salonId: other);
          await settleMocks(tester, rounds: 4);
          expect(find.text(said), findsOneWidget);
          expect(salon.asked, isEmpty);
          expectNoBooking();
          salon
            ..switchRefusal = null
            ..switchGate = Completer();
          await tester.tap(button('Réessayer'));
          await tester.pump();
          expect(find.byType(SkeletonDetail), findsOneWidget);
          expect(button('Réessayer'), findsNothing, reason: 'one press');
          salon.switchGate!.complete();
          await settleMocks(tester, rounds: 4);
          expect(auth.activeSalonId, other);
          expect(find.text(_shown), findsOneWidget);
        },
      );
    }
  });

  testWidgets('« Client arrivé » on a page opened cold: the button goes, the '
      'number stays, and nothing is read again', (tester) async {
    salon.answers = [
      ok(booking(status: AppointmentStatus.confirmed, contact: given)),
    ];
    await open(tester);
    await settleMocks(tester);
    final heard = <BookingChange>[];
    final others = ProSalonScope.track(_Others(heard));
    await tester.tap(button('Client arrivé'));
    await settleMocks(tester);
    expect(find.text('Arrivée enregistrée'), findsOneWidget);
    // « Ma journée » never opened and knows no salon: the booking names it, and
    // « Accueil » and the client card find their own by it.
    expect(ProSalonScope.isTracked(others), isTrue);
    expect(heard.single.providerId, const SalonId('provider1'));
    expect(button('Client arrivé'), findsNothing);
    expect(find.text(_shown), findsOneWidget);
    expect(salon.asked, ['b1']);
    expect(salon.listReads, 0);
    await tester.pump(const Duration(seconds: 6));
  });

  // The server wrote its answer before the arrival, and the phone got it after.
  testWidgets('« Client arrivé » while the number is on its way: the older '
      'answer does not bring the button back', (tester) async {
    final row = booking(status: AppointmentStatus.confirmed);
    salon
      ..list = [row]
      ..answers = [ok(row.copyWith(clientContact: given))]
      ..gate = Completer();
    await open(tester, fromList: true);
    await tester.pump();
    await tester.tap(button('Client arrivé'));
    await settleMocks(tester);
    expect(button('Client arrivé'), findsNothing);
    salon.gate!.complete();
    await settleMocks(tester);
    expect(find.text(_shown), findsOneWidget, reason: 'the answer came');
    expect(button('Client arrivé'), findsNothing);
    expect(list.appointments.single.arrivedAt, isNotNull);
    await tester.pump(const Duration(seconds: 6));
  });

  group('the « Rendez-vous » list under the page', () {
    testWidgets('a booking opened from its notification joins it, without its '
        'number, and « Accepter » shows there', (tester) async {
      salon
        ..answers = [ok(booking(contact: given))]
        ..gate = Completer();
      await open(tester, fromList: true);
      expect(list.appointments, isEmpty, reason: 'made since');
      salon.gate!.complete();
      await settleMocks(tester);
      expect(list.appointments, [booking()]);
      await tester.tap(button('Accepter'));
      await settleMocks(tester);
      expect(list.appointments.single.status, AppointmentStatus.confirmed);
      await tester.pump(const Duration(seconds: 6));
    });

    testWidgets('« introuvable »: its old row leaves', (tester) async {
      salon
        ..list = [booking()]
        ..answers = [_Answer.error('x', code: 'not_found')]
        ..gate = Completer();
      await open(tester, fromList: true);
      expect(list.appointments, hasLength(1), reason: 'the scenario');
      salon.gate!.complete();
      await settleMocks(tester, rounds: 2);
      expect(list.appointments, isEmpty);
    });

    testWidgets('a failed read changes nothing in it', (tester) async {
      salon
        ..list = [booking()]
        ..answers = [offline];
      await open(tester, fromList: true);
      await settleMocks(tester, rounds: 2);
      expect(list.appointments, [booking()]);
    });
  });

  group('the deposit’s capture', () {
    Appointment withDeposit([String? capture]) =>
        booking().copyWith(depositAmount: 5000, depositScreenshotUrl: capture);
    const none = 'Aucune capture jointe pour le moment.';
    const asked = 'Capture indisponible. Réessayez plus tard.';

    testWidgets('joined since the list loaded: the read brings it', (
      tester,
    ) async {
      salon
        ..list = [withDeposit()]
        ..answers = [ok(withDeposit('key-1'))]
        ..gate = Completer();
      await open(tester, fromList: true);
      await tester.pump();
      expect(find.text(none), findsOneWidget);
      expect(salon.captures, isEmpty);
      salon.gate!.complete();
      await settleMocks(tester);
      expect(salon.captures, ['b1']);
      expect(find.text(asked), findsOneWidget);
      expect(find.text(none), findsNothing);
    });

    testWidgets('another one, or another booking’s: asked for again, never the '
        'last one shown', (tester) async {
      salon
        ..list = [withDeposit('key-1'), withDeposit('key-2').copyWith(id: 'b2')]
        ..answers = [
          ok(withDeposit('key-2')),
          ok(withDeposit('key-2').copyWith(id: 'b2')),
        ];
      await open(tester, fromList: true);
      await settleMocks(tester);
      expect(salon.captures, ['b1', 'b1']);
      shownId.value = 'b2';
      await settleMocks(tester);
      expect(salon.captures, ['b1', 'b1', 'b2']);
    });
  });

  testWidgets('a Collaborateur: today’s client can be called; the client base '
      'stays closed', (tester) async {
    salon.answers = [
      ok(
        booking(
          status: AppointmentStatus.confirmed,
          contact: given,
        ).copyWith(salonClientId: 'c1'),
      ),
    ];
    await open(tester, email: 'sonia.staff@myweli.test');
    expect(auth.isStaff, isTrue, reason: 'the scenario');
    await settleMocks(tester);
    expect(button('Appeler'), findsOneWidget);
    expect(button('WhatsApp'), findsOneWidget);
    expect(find.text('Voir la fiche client'), findsNothing);
  });

  testWidgets('another booking on the same page: its own read, and the first '
      'one’s late answer lands on nothing', (tester) async {
    salon
      ..answers = [
        ok(booking(contact: given)),
        ok(
          booking().copyWith(
            id: 'b2',
            clientDisplayName: 'Binta',
            clientContact: const ClientContact(
              phone: '+2250700000202',
              verified: false,
            ),
          ),
        ),
      ]
      ..gate = Completer();
    await open(tester);
    await tester.pump();
    final first = salon.gate!;
    salon.gate = null;
    shownId.value = 'b2';
    await settleMocks(tester);
    first.complete();
    await settleMocks(tester);
    expect(salon.asked, ['b1', 'b2']);
    expect(find.text('Binta'), findsOneWidget);
    expect(find.text('+225 07 00 00 02 02'), findsOneWidget);
    expect(find.text(_shown), findsNothing);
  });
}
