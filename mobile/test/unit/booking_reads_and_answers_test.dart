import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:myweli/core/di/dependency_injection.dart';
import 'package:myweli/core/utils/deposit_refusal.dart';
import 'package:myweli/core/utils/deposit_state.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/models/api_response.dart';
import 'package:myweli/models/appointment.dart';
import 'package:myweli/providers/appointment_provider.dart';
import 'package:myweli/services/interfaces/appointment_service_interface.dart';

import '../support/write_answer.dart';

class _Service extends Mock implements AppointmentServiceInterface {}

/// The server, for these tests: ONE booking, as it stores it, and its salon.
///
/// A read answers the row and the salon's facts. A write records, then
/// answers the stored row without them ([rowAsAWriteAnswers]) — the row as it
/// was WHEN IT WAS WRITTEN: a test that gives that answer late gives an old
/// one. The salon acts by [salonSets].
class _Server {
  _Server(Appointment whole)
    : _row = {
        ...whole.toJson(),
        // Kept with the booking when it was made (R1): the stored row
        // carries it, a write answers it.
        'artistNameKept': whole.artistName,
      };

  Map<String, dynamic> _row;

  /// What it holds now, as a read would answer it.
  Appointment get holds => Appointment.fromJson(_row);

  ApiResponse<Appointment> read() => ApiResponse.success(holds);

  ApiResponse<List<Appointment>> list() => ApiResponse.success([holds]);

  ApiResponse<Appointment> _written() =>
      ApiResponse.success(Appointment.fromJson(rowAsAWriteAnswers(_row)));

  /// A client's move: the time, and nothing else.
  ApiResponse<Appointment> move(DateTime to) {
    _row = {..._row, 'appointmentDate': to.toUtc().toIso8601String()};
    return _written();
  }

  /// A deposit proof: the proof, and nothing else.
  ApiResponse<Appointment> proof(String key) {
    _row = {..._row, 'depositScreenshotUrl': key};
    return _written();
  }

  ApiResponse<void> cancel() {
    _row = {..._row, 'status': AppointmentStatus.cancelled.name};
    return ApiResponse.success(null);
  }

  /// The salon changed something, of the booking or of itself.
  void salonSets(Map<String, dynamic> changes) => _row = {..._row, ...changes};
}

/// BACKLOG B12.18: five things in how the client app's store holds a booking,
/// each seen here before anything was changed
/// (docs/design/booking-reads-and-answers.md §2).
///
/// **The doubles answer as the server does.** A write answers the stored row,
/// without the salon's facts ([rowAsAWriteAnswers], the list of
/// `docs/design/fixtures/appointment-read-facts.json`); a read answers the row
/// and the facts, as a new booking. Each request is SERVED at the line the
/// test says, from what the server holds then, and ANSWERED when the test
/// says: the two are not the same instant, which is the whole subject.
void main() {
  final service = _Service();

  setUpAll(() {
    serviceLocator.appointmentService = service;
    registerFallbackValue(DateTime(2024));
  });

  final thisMorning = DateTime.utc(2030, 6, 24, 10);
  final thisEvening = thisMorning.add(const Duration(hours: 8));
  final tomorrow = thisMorning.add(const Duration(days: 1));
  final theDayAfter = thisMorning.add(const Duration(days: 2));

  /// The device's clock, for the rules that ask one: before every time here.
  final now = thisMorning.subtract(const Duration(days: 30));

  /// The booking as a read answers it: with the salon's facts.
  Appointment whole({DateTime? time}) => Appointment(
    id: 'a1',
    userId: 'u1',
    providerId: const SalonId('p1'),
    serviceIds: const ['s1'],
    artistId: 'artist1',
    appointmentDate: time ?? tomorrow,
    status: AppointmentStatus.pending,
    totalPrice: 20000,
    depositAmount: 6000,
    balanceDue: 14000,
    durationMinutes: 180,
    createdAt: DateTime.utc(2024),
    providerName: 'Beauté Divine',
    providerStatus: 'active',
    providerPhone: '+2250700000002',
    providerWhatsapp: '+2250700000004',
    providerAddress: 'Rue des Jardins, Cocody',
    providerTimezone: 'Africa/Abidjan',
    depositMobileMoneyOperator: 'wave',
    depositMobileMoneyNumber: '+2250700000003',
    artistName: 'Awa',
    serviceNames: const ['Tresses'],
  );

  late _Server server;

  // What each request answers. At once, from the server as it is when the
  // request is served — unless a test holds one back.
  late Future<ApiResponse<Appointment>> Function() onRead;
  late Future<ApiResponse<List<Appointment>>> Function() onList;
  late Future<ApiResponse<Appointment>> Function(DateTime to) onMove;
  late Future<ApiResponse<Appointment>> Function() onProof;

  Future<ApiResponse<Appointment>> readAtOnce() async => server.read();
  Future<ApiResponse<List<Appointment>>> listAtOnce() async => server.list();
  Future<ApiResponse<Appointment>> moveAtOnce(DateTime to) async =>
      server.move(to);
  Future<ApiResponse<Appointment>> proofAtOnce() async =>
      server.proof('deposit/x');

  /// Nobody answers: the request did not reach the server.
  Future<Never> noNetwork() async => throw const SocketException('no network');

  setUp(() {
    reset(service);
    server = _Server(whole());
    onRead = readAtOnce;
    onList = listAtOnce;
    onMove = moveAtOnce;
    onProof = proofAtOnce;
    when(() => service.getAppointmentById('a1')).thenAnswer((_) => onRead());
    when(
      () => service.getUserAppointments(status: any(named: 'status')),
    ).thenAnswer((_) => onList());
    when(
      () => service.rescheduleAppointment(
        id: any(named: 'id'),
        newDateTime: any(named: 'newDateTime'),
      ),
    ).thenAnswer(
      (call) => onMove(call.namedArguments[#newDateTime] as DateTime),
    );
    when(
      () => service.submitDeposit(
        appointmentId: any(named: 'appointmentId'),
        screenshotKey: any(named: 'screenshotKey'),
      ),
    ).thenAnswer((_) => onProof());
    when(
      () => service.cancelAppointment('a1'),
    ).thenAnswer((_) async => server.cancel());
  });

  /// The NEXT read of the booking is held: the test says what it was served,
  /// and when it comes back. The reads after it answer at once again.
  Completer<ApiResponse<Appointment>> theNextReadIsSlow() {
    final answer = Completer<ApiResponse<Appointment>>();
    onRead = () {
      onRead = readAtOnce;
      return answer.future;
    };
    return answer;
  }

  Completer<ApiResponse<List<Appointment>>> theNextListIsSlow() {
    final answer = Completer<ApiResponse<List<Appointment>>>();
    onList = () {
      onList = listAtOnce;
      return answer.future;
    };
    return answer;
  }

  Completer<ApiResponse<Appointment>> theNextMoveIsSlow() {
    final answer = Completer<ApiResponse<Appointment>>();
    onMove = (_) {
      onMove = moveAtOnce;
      return answer.future;
    };
    return answer;
  }

  Completer<ApiResponse<Appointment>> theNextProofIsSlow() {
    final answer = Completer<ApiResponse<Appointment>>();
    onProof = () {
      onProof = proofAtOnce;
      return answer.future;
    };
    return answer;
  }

  /// The store with the booking in its list and under its page.
  Future<AppointmentProvider> opened() async {
    final p = AppointmentProvider();
    await p.loadAppointments();
    await p.loadAppointmentById('a1');
    return p;
  }

  Future<DepositSending> send(AppointmentProvider p) =>
      p.submitDeposit(appointmentId: 'a1', screenshotKey: 'k');

  /// Lets every request nobody awaits come back.
  Future<void> settled() async {
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  group('1. the server’s word « this booking’s time has come », after a move '
      'the server accepted', () {
    test('the word was kept on a time later than the one she moves the '
        'booking to: the new time is ahead, the server just accepted '
        'it', () async {
      final p = await opened();
      expect(p.selectedAppointment!.appointmentDate, tomorrow);

      // The salon had moved the booking to this morning, and the app has not
      // read it since. The server refuses a proof for this morning's time;
      // the read behind the message fails. The word is kept on the time held.
      server.salonSets({'appointmentDate': thisMorning.toIso8601String()});
      onProof = () async =>
          ApiResponse.error('Trop tard.', code: 'appointment_passed');
      onRead = noNetwork;
      expect((await send(p)).sent, isFalse);
      await settled();
      expect(
        p.timePassedByServer('a1', tomorrow),
        isTrue,
        reason: 'the scenario: the word is on the time the app held',
      );

      // The salon moves it again, to the day after tomorrow. Its page is
      // opened again: that time is later than the word, which does not
      // cover it, and « Reporter » is offered.
      server.salonSets({'appointmentDate': theDayAfter.toIso8601String()});
      onRead = readAtOnce;
      await p.loadAppointmentById('a1');
      expect(p.selectedAppointment!.appointmentDate, theDayAfter);
      expect(
        p.timePassedByServer('a1', theDayAfter),
        isFalse,
        reason: 'the scenario',
      );

      // She moves it to this evening. The server accepts.
      expect(
        await p.rescheduleAppointment(id: 'a1', newDateTime: thisEvening),
        isTrue,
      );
      await settled();
      expect(p.selectedAppointment!.appointmentDate, thisEvening);

      expect(
        p.timePassedByServer('a1', thisEvening),
        isFalse,
        reason:
            'the server accepted this time a moment ago: it has not come. '
            'The page would withhold « Reporter » and « Envoyer l’acompte »',
      );
    });
  });

  group('2. a READ that comes late, after a write’s answer', () {
    test('her page opened again while a proof leaves, by a read served '
        'before the proof was recorded and answered after: the proof just '
        'recorded stays on the page', () async {
      final p = await opened();
      final proof = theNextProofIsSlow();
      final sending = send(p);

      // The page is opened again: its read leaves, and is served at once.
      final read = theNextReadIsSlow();
      final opening = p.loadAppointmentById('a1');
      final servedBeforeTheProof = server.read();

      // The proof is recorded, and answered.
      proof.complete(server.proof('deposit/x'));
      expect((await sending).sent, isTrue);
      expect(
        p.selectedAppointment!.depositScreenshotUrl,
        'deposit/x',
        reason: 'the scenario: the answer was taken',
      );

      // The read comes back at last.
      read.complete(servedBeforeTheProof);
      await opening;
      await settled();

      expect(server.holds.depositScreenshotUrl, 'deposit/x');
      expect(
        p.selectedAppointment!.depositScreenshotUrl,
        'deposit/x',
        reason: 'the server holds the proof',
      );
      expect(
        depositState(p.selectedAppointment!, now)?.action,
        isNot(DepositAction.send),
        reason: '« Envoyer l’acompte » is offered again over a proof sent',
      );
    });

    test('a move nobody answered, read again behind its message while a '
        'proof was leaving: that read, served before the proof was recorded, '
        'does not take the proof away', () async {
      final p = await opened();
      final proof = theNextProofIsSlow();
      final sending = send(p);

      // A move fails; the booking is read again behind the message.
      final read = theNextReadIsSlow();
      onMove = (_) => noNetwork();
      expect(
        await p.rescheduleAppointment(id: 'a1', newDateTime: thisEvening),
        isFalse,
      );
      final servedBeforeTheProof = server.read();

      proof.complete(server.proof('deposit/x'));
      expect((await sending).sent, isTrue);
      expect(p.selectedAppointment!.depositScreenshotUrl, 'deposit/x');

      read.complete(servedBeforeTheProof);
      await settled();

      expect(p.selectedAppointment!.depositScreenshotUrl, 'deposit/x');
      expect(p.appointments.single.depositScreenshotUrl, 'deposit/x');
    });

    test('the same for « Mes rendez-vous »: the list read while a proof '
        'leaves, served before it was recorded', () async {
      final p = await opened();
      final proof = theNextProofIsSlow();
      final sending = send(p);

      final list = theNextListIsSlow();
      final listing = p.loadAppointments();
      final servedBeforeTheProof = server.list();

      proof.complete(server.proof('deposit/x'));
      expect((await sending).sent, isTrue);

      list.complete(servedBeforeTheProof);
      await listing;
      await settled();

      expect(p.appointments.single.depositScreenshotUrl, 'deposit/x');
    });

    test('the same for a cancellation: a read served before it was recorded '
        'does not give the booking back as « en attente »', () async {
      final p = await opened();
      final read = theNextReadIsSlow();
      final opening = p.loadAppointmentById('a1');
      final servedBeforeTheCancellation = server.read();

      expect(await p.cancelAppointment('a1'), isTrue);
      expect(p.selectedAppointment!.status, AppointmentStatus.cancelled);

      read.complete(servedBeforeTheCancellation);
      await opening;
      await settled();

      expect(server.holds.status, AppointmentStatus.cancelled);
      expect(
        p.selectedAppointment!.status,
        AppointmentStatus.cancelled,
        reason: '« Annuler le rendez-vous » is offered again',
      );
    });

    test('the same for a move: a read served before it was recorded does '
        'not put the booking back at its old time', () async {
      final p = await opened();
      final read = theNextReadIsSlow();
      final opening = p.loadAppointmentById('a1');
      final servedBeforeTheMove = server.read();

      expect(
        await p.rescheduleAppointment(id: 'a1', newDateTime: thisEvening),
        isTrue,
      );
      expect(p.selectedAppointment!.appointmentDate, thisEvening);

      read.complete(servedBeforeTheMove);
      await opening;
      await settled();

      expect(server.holds.appointmentDate, thisEvening);
      expect(p.selectedAppointment!.appointmentDate, thisEvening);
    });
  });

  group('3. which of an answer and a read is the newer', () {
    test('a move’s answer that comes after a newer read: once everything has '
        'come back, the page and the list show the time the SERVER holds, '
        'which the salon changed after her move', () async {
      final p = await opened();

      // Her move leaves, and is recorded. Its answer is slow.
      final move = theNextMoveIsSlow();
      final moving = p.rescheduleAppointment(
        id: 'a1',
        newDateTime: thisEvening,
      );
      final theMovesAnswer = server.move(thisEvening);

      // The salon then moves the booking to another day, and accepts it. Her
      // page is read again and shows that day.
      server.salonSets({
        'appointmentDate': theDayAfter.toIso8601String(),
        'status': AppointmentStatus.confirmed.name,
      });
      await p.loadAppointmentById('a1');
      expect(
        p.selectedAppointment!.appointmentDate,
        theDayAfter,
        reason: 'the scenario',
      );

      // Her move's answer comes at last.
      move.complete(theMovesAnswer);
      expect(await moving, isTrue);
      await settled();

      expect(server.holds.appointmentDate, theDayAfter);
      expect(
        p.selectedAppointment!.appointmentDate,
        theDayAfter,
        reason:
            'the page shows the time she asked for; the server holds '
            'the salon’s',
      );
      expect(p.selectedAppointment!.status, AppointmentStatus.confirmed);
      expect(p.appointments.single.appointmentDate, theDayAfter);
      expect(p.appointments.single.status, AppointmentStatus.confirmed);
    });

    test('two moves, the first one’s answer the slow one: once everything '
        'has come back, the booking is at the SECOND move’s time, which the '
        'server holds', () async {
      final p = await opened();

      final first = theNextMoveIsSlow();
      final movingFirst = p.rescheduleAppointment(
        id: 'a1',
        newDateTime: thisEvening,
      );
      final theFirstAnswer = server.move(thisEvening);

      // Another request ends while the first move is out — here her page,
      // read again — and the store no longer says anything is out: its page
      // gives « Reporter » back.
      await p.loadAppointmentById('a1');
      expect(
        p.isLoading,
        isFalse,
        reason:
            'the scenario: one flag for every request, and a move is '
            'still out',
      );

      // She moves it again. Answered at once.
      expect(
        await p.rescheduleAppointment(id: 'a1', newDateTime: theDayAfter),
        isTrue,
      );
      expect(p.selectedAppointment!.appointmentDate, theDayAfter);

      first.complete(theFirstAnswer);
      expect(await movingFirst, isTrue);
      await settled();

      expect(server.holds.appointmentDate, theDayAfter);
      expect(p.selectedAppointment!.appointmentDate, theDayAfter);
      expect(p.appointments.single.appointmentDate, theDayAfter);
    });
  });

  group('4. the row « Spécialiste », after a write', () {
    test('the salon gave the booking to someone else since the last read: '
        'the write’s answer carries the name kept with the booking, and the '
        'page names her — with no read behind it', () async {
      final p = await opened();
      expect(p.selectedAppointment!.artistName, 'Awa');

      // The salon's move to another specialist writes both, together
      // (`_moveTo`, `appointment_lifecycle_service.dart`).
      server.salonSets({
        'artistId': 'artist7',
        'artistNameKept': 'Fatou',
        'artistName': 'Fatou',
      });
      // Nothing reads the booking after the write.
      onRead = noNetwork;
      onList = () => noNetwork();

      expect((await send(p)).sent, isTrue);
      await settled();
      expect(
        p.selectedAppointment!.artistId,
        'artist7',
        reason: 'the scenario: the answer says the new specialist',
      );

      expect(
        p.selectedAppointment!.artistName,
        'Fatou',
        reason: 'the row « Spécialiste » is gone from the page',
      );
      expect(p.appointments.single.artistName, 'Fatou');
    });
  });

  group('5. a fact the salon removed', () {
    test('the salon no longer has a WhatsApp number: after her move, once '
        'everything has come back, the page no longer offers it', () async {
      final p = await opened();
      expect(p.selectedAppointment!.providerWhatsapp, isNotNull);

      server.salonSets({'providerWhatsapp': null});
      expect(server.holds.providerWhatsapp, isNull, reason: 'the scenario');

      expect(
        await p.rescheduleAppointment(id: 'a1', newDateTime: thisEvening),
        isTrue,
      );
      await settled();

      expect(p.selectedAppointment!.appointmentDate, thisEvening);
      expect(
        p.selectedAppointment!.providerWhatsapp,
        isNull,
        reason:
            '« WhatsApp » stays on the page, to a number the salon '
            'removed',
      );
      expect(p.appointments.single.providerWhatsapp, isNull);
    });
  });

  group('controls: the same store, with nothing crossing', () {
    test('a move answered on time is shown, with its salon', () async {
      final p = await opened();
      expect(
        await p.rescheduleAppointment(id: 'a1', newDateTime: thisEvening),
        isTrue,
      );
      await settled();
      for (final held in [p.selectedAppointment!, p.appointments.single]) {
        expect(held.appointmentDate, thisEvening);
        expect(factsLost(whole(), held), isEmpty);
      }
    });

    test('a proof answered on time is shown, and « Envoyer l’acompte » is no '
        'longer offered', () async {
      final p = await opened();
      expect(
        depositState(p.selectedAppointment!, now)?.action,
        DepositAction.send,
        reason: 'the scenario',
      );
      expect((await send(p)).sent, isTrue);
      await settled();
      expect(p.selectedAppointment!.depositScreenshotUrl, 'deposit/x');
      expect(
        depositState(p.selectedAppointment!, now)?.action,
        isNot(DepositAction.send),
      );
    });

    test('a read on time shows what the server holds', () async {
      final p = await opened();
      server.salonSets({
        'appointmentDate': theDayAfter.toIso8601String(),
        'providerWhatsapp': null,
      });
      await p.loadAppointmentById('a1');
      expect(p.selectedAppointment!.appointmentDate, theDayAfter);
      expect(p.selectedAppointment!.providerWhatsapp, isNull);
    });
  });
}
