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
  late Future<ApiResponse<void>> Function() onCancel;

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
    onCancel = () async => server.cancel();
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
    when(() => service.cancelAppointment('a1')).thenAnswer((_) => onCancel());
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

  group('what was built: the read behind an accepted write', () {
    test(
      'one read behind a move, a proof and a cancellation the server '
      'accepted — and it is quiet: nothing is busy while it is out',
      () async {
        final p = await opened();
        var reads = 0;
        onRead = () {
          reads++;
          return readAtOnce();
        };

        expect(
          await p.rescheduleAppointment(id: 'a1', newDateTime: thisEvening),
          isTrue,
        );
        await settled();
        expect(reads, 1, reason: 'behind the move');

        expect((await send(p)).sent, isTrue);
        await settled();
        expect(reads, 2, reason: 'behind the proof');

        // Behind the cancellation, held: the store says nothing is out.
        final read = Completer<ApiResponse<Appointment>>();
        onRead = () {
          reads++;
          return read.future;
        };
        expect(await p.cancelAppointment('a1'), isTrue);
        expect(reads, 3, reason: 'behind the cancellation');
        expect(p.isLoading, isFalse);
        expect(p.writeLeaving('a1'), isFalse);
        expect(p.error, isNull);
        // What that read brings is laid: the salon removed its number.
        server.salonSets({'providerWhatsapp': null});
        read.complete(server.read());
        await settled();
        expect(reads, 3);
        expect(p.selectedAppointment!.status, AppointmentStatus.cancelled);
        expect(p.selectedAppointment!.providerWhatsapp, isNull);
        expect(p.selectedAppointment, server.holds);
        expect(p.appointments.single, server.holds);
      },
    );

    test('the answer shows at once, and STAYS when the read behind it fails: '
        'the new time, with the salon the page held', () async {
      final p = await opened();
      var reads = 0;
      onRead = () {
        reads++;
        return noNetwork();
      };

      expect(
        await p.rescheduleAppointment(id: 'a1', newDateTime: thisEvening),
        isTrue,
      );
      await settled();
      expect(reads, 1, reason: 'the scenario: it was read, by nobody');
      for (final held in [p.selectedAppointment!, p.appointments.single]) {
        expect(held.appointmentDate, thisEvening);
        expect(factsLost(whole(), held), isEmpty);
      }
      expect(p.error, isNull, reason: 'a failed quiet read says nothing');
    });

    test('a write the server REFUSED is read again once, as before, and is '
        'not counted as an answer: a read it crossed is laid as it '
        'came', () async {
      final p = await opened();
      var reads = 0;
      final slow = Completer<ApiResponse<Appointment>>();
      onRead = () {
        reads++;
        // The page's read is the slow one; the quiet one answers at once.
        return reads == 1 ? slow.future : readAtOnce();
      };
      final opening = p.loadAppointmentById('a1');
      onMove = (_) async =>
          ApiResponse.error('Créneau pris.', code: 'slot_unavailable');
      expect(
        await p.rescheduleAppointment(id: 'a1', newDateTime: thisEvening),
        isFalse,
      );
      await settled();
      expect(reads, 2, reason: 'the page’s read, and the quiet one');

      // What the crossed read brings is something the page does not hold:
      // dropped, it would not show.
      server.salonSets({'appointmentDate': theDayAfter.toIso8601String()});
      expect(p.selectedAppointment!.appointmentDate, tomorrow);
      slow.complete(server.read());
      await opening;
      await settled();
      expect(reads, 2, reason: 'nothing was accepted: not asked again');
      expect(p.selectedAppointment!.appointmentDate, theDayAfter);
      expect(p.selectedAppointment, server.holds);
    });
  });

  // The turn of a booking moves when a write about it LEAVES. The read
  // behind every write moves it again when the write is answered, so only
  // the time between the two shows the first: no test that brings the late
  // read back AFTER the answer can see it go.
  group('what was built before, and still holds: a quiet read that comes '
      'back while a NEWER write about its booking is still out is not '
      'laid', () {
    /// A first move nobody answered, read again behind its message, slowly.
    /// The salon then moves the booking, and that read is served after it.
    Future<
      ({
        AppointmentProvider p,
        Completer<ApiResponse<Appointment>> quiet,
        ApiResponse<Appointment> served,
      })
    >
    aQuietReadIsOut() async {
      final p = await opened();
      onMove = (_) => noNetwork();
      final quiet = theNextReadIsSlow();
      expect(
        await p.rescheduleAppointment(id: 'a1', newDateTime: thisEvening),
        isFalse,
      );
      await settled();
      server.salonSets({'appointmentDate': theDayAfter.toIso8601String()});
      return (p: p, quiet: quiet, served: server.read());
    }

    test('the control: with no newer write, that read is laid', () async {
      final it = await aQuietReadIsOut();
      it.quiet.complete(it.served);
      await settled();
      expect(it.p.selectedAppointment!.appointmentDate, theDayAfter);
    });

    test('a cancellation still out', () async {
      final it = await aQuietReadIsOut();
      final answer = Completer<ApiResponse<void>>();
      onCancel = () => answer.future;
      final cancelling = it.p.cancelAppointment('a1');

      it.quiet.complete(it.served);
      await settled();
      expect(it.p.selectedAppointment!.appointmentDate, tomorrow);

      answer.complete(server.cancel());
      expect(await cancelling, isTrue);
      await settled();
      expect(it.p.selectedAppointment, server.holds);
    });

    test('a move still out', () async {
      final it = await aQuietReadIsOut();
      final answer = theNextMoveIsSlow();
      final moving = it.p.rescheduleAppointment(
        id: 'a1',
        newDateTime: thisEvening,
      );

      it.quiet.complete(it.served);
      await settled();
      expect(it.p.selectedAppointment!.appointmentDate, tomorrow);

      answer.complete(server.move(thisEvening));
      expect(await moving, isTrue);
      await settled();
      expect(it.p.selectedAppointment, server.holds);
    });

    test('a proof still out', () async {
      final it = await aQuietReadIsOut();
      final answer = theNextProofIsSlow();
      final sending = send(it.p);

      it.quiet.complete(it.served);
      await settled();
      expect(it.p.selectedAppointment!.appointmentDate, tomorrow);

      answer.complete(server.proof('deposit/x'));
      expect((await sending).sent, isTrue);
      await settled();
      expect(it.p.selectedAppointment, server.holds);
    });
  });

  group('what was built: a read that an accepted write overtook', () {
    test('the page’s read, not overtaken, is asked ONCE', () async {
      final p = await opened();
      var reads = 0;
      onRead = () {
        reads++;
        return readAtOnce();
      };
      await p.loadAppointmentById('a1');
      await settled();
      expect(reads, 1);
    });

    test('her page holding the booking: the read is not laid, and nothing is '
        'asked a third time — the read that left behind the write is the '
        'newer one, and what it answers shows', () async {
      final p = await opened();
      var reads = 0;
      final first = Completer<ApiResponse<Appointment>>();
      final quiet = Completer<ApiResponse<Appointment>>();
      onRead = () {
        reads++;
        // 1: the page's read. 2: the quiet read behind the cancellation.
        if (reads == 1) return first.future;
        if (reads == 2) return quiet.future;
        return readAtOnce();
      };
      final opening = p.loadAppointmentById('a1');
      final servedBefore = server.read();
      expect(await p.cancelAppointment('a1'), isTrue);
      await settled();
      expect(reads, 2, reason: 'the scenario: the quiet read is out');

      first.complete(servedBefore);
      await opening;
      await settled();
      expect(reads, 2, reason: 'not asked a third time');
      expect(p.selectedAppointment!.status, AppointmentStatus.cancelled);
      expect(p.isLoading, isFalse);
      expect(p.error, isNull);

      // The salon removed its number meanwhile: the read behind the write
      // is served after that, and is not dropped.
      server.salonSets({'providerWhatsapp': null});
      quiet.complete(server.read());
      await settled();
      expect(p.selectedAppointment!.providerWhatsapp, isNull);
      expect(p.selectedAppointment, server.holds);
      expect(p.appointments.single, server.holds);
    });

    test('her page holding NOTHING: it waits for the read behind the write, '
        'still loading, and shows that booking — no third request', () async {
      final p = AppointmentProvider();
      await p.loadAppointments();
      var reads = 0;
      final first = Completer<ApiResponse<Appointment>>();
      final quiet = Completer<ApiResponse<Appointment>>();
      onRead = () {
        reads++;
        // 1: the page's first read. 2: the quiet read behind the proof.
        if (reads == 1) return first.future;
        if (reads == 2) return quiet.future;
        return readAtOnce();
      };
      final opening = p.loadAppointmentById('a1');
      final servedBefore = server.read();
      // Sent from elsewhere, under the page that is opening.
      expect((await send(p)).sent, isTrue);
      await settled();
      expect(reads, 2, reason: 'the scenario: the quiet read is out');
      expect(p.selectedAppointment, isNull, reason: 'the scenario');
      expect(p.isLoading, isFalse, reason: 'the scenario: the proof ended');

      first.complete(servedBefore);
      await settled();
      expect(reads, 2, reason: 'it waits');
      expect(p.selectedAppointment, isNull, reason: 'the older read: not laid');
      expect(p.isLoading, isTrue);

      quiet.complete(server.read());
      await opening;
      expect(reads, 2, reason: 'no third request');
      expect(p.selectedAppointment, server.holds);
      expect(p.selectedAppointment!.depositScreenshotUrl, 'deposit/x');
      expect(p.isLoading, isFalse);
      expect(p.error, isNull);
    });

    test('her page holding nothing, and the read behind the write FAILED: '
        'the page’s read is asked again', () async {
      final p = AppointmentProvider();
      await p.loadAppointments();
      var reads = 0;
      final first = Completer<ApiResponse<Appointment>>();
      final again = Completer<ApiResponse<Appointment>>();
      onRead = () {
        reads++;
        // 1: the page's first read. 2: the quiet read: nobody. 3: again.
        if (reads == 1) return first.future;
        if (reads == 2) return noNetwork();
        return again.future;
      };
      final opening = p.loadAppointmentById('a1');
      final servedBefore = server.read();
      expect((await send(p)).sent, isTrue);
      await settled();
      expect(reads, 2, reason: 'the scenario');
      expect(p.isLoading, isFalse, reason: 'the scenario: the proof ended');

      first.complete(servedBefore);
      await settled();
      expect(reads, 3, reason: 'asked again');
      expect(p.selectedAppointment, isNull, reason: 'the older read: not laid');
      expect(p.isLoading, isTrue, reason: 'loading again meanwhile');

      again.complete(server.read());
      await opening;
      expect(p.selectedAppointment, server.holds);
      expect(p.selectedAppointment!.depositScreenshotUrl, 'deposit/x');
      expect(p.isLoading, isFalse);
    });

    test('her page holding nothing, overtaken every time: asked three times '
        'in all, and the third answer is laid — the page never waits for a '
        'quiet moment', () async {
      final p = AppointmentProvider();
      await p.loadAppointments();
      var pageReads = 0;
      var answering = false;
      onRead = () async {
        // The quiet read behind each proof below: answered at once, so it
        // is over when the page's read comes back.
        if (answering) return server.read();
        pageReads++;
        final served = server.read();
        // An accepted write is answered while this read is out.
        answering = true;
        expect((await send(p)).sent, isTrue);
        await settled();
        answering = false;
        return served;
      };
      await p.loadAppointmentById('a1');
      expect(pageReads, 3);
      expect(p.isLoading, isFalse);
      expect(p.selectedAppointment, isNotNull);
      expect(p.error, isNull);
    });

    test('her page holding nothing, asked again, and nobody answers: the '
        'failure shows, as any failed read does', () async {
      final p = AppointmentProvider();
      await p.loadAppointments();
      var reads = 0;
      final first = Completer<ApiResponse<Appointment>>();
      onRead = () {
        reads++;
        // 1: the page's first read. 2: the quiet read: nobody. 3: nobody.
        return reads == 1 ? first.future : noNetwork();
      };
      final opening = p.loadAppointmentById('a1');
      final servedBefore = server.read();
      expect((await send(p)).sent, isTrue);
      await settled();
      expect(p.selectedAppointment, isNull, reason: 'the scenario');

      first.complete(servedBefore);
      await opening;
      expect(reads, 3, reason: 'the scenario: asked again');
      expect(p.selectedAppointment, isNull);
      expect(p.error, isNotNull);
      expect(p.isLoading, isFalse);
    });

    test('a page read that FAILED is not asked again, whatever it crossed: '
        'its message shows', () async {
      final p = await opened();
      var reads = 0;
      final slow = Completer<ApiResponse<Appointment>>();
      onRead = () {
        reads++;
        return reads == 1 ? slow.future : readAtOnce();
      };
      final opening = p.loadAppointmentById('a1');
      expect(await p.cancelAppointment('a1'), isTrue);
      await settled();
      expect(reads, 2, reason: 'the page’s read, and the quiet one');

      slow.completeError(const SocketException('no network'));
      await opening;
      await settled();
      expect(reads, 2);
      expect(p.error, isNotNull);
    });
  });

  group('what was built: the list’s read that an accepted write overtook', () {
    test('not overtaken, it is asked once', () async {
      final p = await opened();
      var listReads = 0;
      onList = () {
        listReads++;
        return listAtOnce();
      };
      await p.loadAppointments();
      expect(listReads, 1);
    });

    test('overtaken, it is asked again — loading again meanwhile, where the '
        'end of the write had given the flag back', () async {
      final p = await opened();
      var listReads = 0;
      final first = Completer<ApiResponse<List<Appointment>>>();
      final second = Completer<ApiResponse<List<Appointment>>>();
      onList = () {
        listReads++;
        return listReads == 1 ? first.future : second.future;
      };
      final listing = p.loadAppointments();
      final servedBefore = server.list();
      expect(await p.cancelAppointment('a1'), isTrue);
      await settled();
      expect(p.isLoading, isFalse, reason: 'the scenario: the write ended');

      first.complete(servedBefore);
      await settled();
      expect(listReads, 2, reason: 'asked again');
      expect(p.isLoading, isTrue);
      expect(p.appointments.single.status, AppointmentStatus.cancelled);

      second.complete(server.list());
      await listing;
      expect(p.isLoading, isFalse);
      expect(p.appointments.single, server.holds);
      expect(p.listError, isNull);
    });

    test('overtaken every time: asked three times in all, and the third '
        'answer is laid — seen from a list that held nothing', () async {
      final p = AppointmentProvider();
      await p.loadAppointmentById('a1');
      expect(p.appointments, isEmpty, reason: 'the scenario');
      var listReads = 0;
      onList = () async {
        listReads++;
        final served = server.list();
        expect((await send(p)).sent, isTrue);
        await settled();
        return served;
      };
      await p.loadAppointments();
      expect(listReads, 3);
      expect(p.isLoading, isFalse);
      expect(p.appointments, hasLength(1));
      expect(p.listError, isNull);
    });

    test('a list read that FAILED is not asked again: its message shows, and '
        'the list is emptied, as before', () async {
      final p = await opened();
      var listReads = 0;
      final slow = Completer<ApiResponse<List<Appointment>>>();
      onList = () {
        listReads++;
        return listReads == 1 ? slow.future : listAtOnce();
      };
      final listing = p.loadAppointments();
      expect(await p.cancelAppointment('a1'), isTrue);
      await settled();

      slow.completeError(const SocketException('no network'));
      await listing;
      await settled();
      expect(listReads, 1);
      expect(p.listError, isNotNull);
      expect(p.appointments, isEmpty);
    });

    test('asked again, and nobody answers: the list it holds stays, with the '
        'write’s answer on it, and the failure is SAID — it emptied the '
        'list', () async {
      final p = await opened();
      var listReads = 0;
      final first = Completer<ApiResponse<List<Appointment>>>();
      onList = () {
        listReads++;
        return listReads == 1 ? first.future : noNetwork();
      };
      final listing = p.loadAppointments();
      final servedBefore = server.list();
      expect(await p.cancelAppointment('a1'), isTrue);
      await settled();

      first.complete(servedBefore);
      await listing;
      expect(listReads, 2, reason: 'the scenario: asked again');
      expect(p.appointments.single.status, AppointmentStatus.cancelled);
      // Said: an empty tab shows it, and whoever asks whether the list is a
      // real answer is told no (`data_export_screen.dart`).
      expect(p.listError, isNotNull);
      expect(p.error, isNotNull);
      expect(p.isLoading, isFalse);
    });

    test('asked again, nobody answers, and the list holds nothing: the '
        'failure shows — it is not « Aucun rendez-vous »', () async {
      final p = AppointmentProvider();
      await p.loadAppointmentById('a1');
      var listReads = 0;
      final first = Completer<ApiResponse<List<Appointment>>>();
      onList = () {
        listReads++;
        return listReads == 1 ? first.future : noNetwork();
      };
      final listing = p.loadAppointments();
      final servedBefore = server.list();
      expect(await p.cancelAppointment('a1'), isTrue);
      await settled();

      first.complete(servedBefore);
      await listing;
      expect(listReads, 2, reason: 'the scenario: asked again');
      expect(p.appointments, isEmpty);
      expect(p.listError, isNotNull);
    });
  });

  group('what was built: the server’s word, after a move', () {
    /// A proof refused for its time on the booking as held, the read behind
    /// the message answered by nobody: the word is on the time held.
    Future<AppointmentProvider> refusedAt(DateTime held) async {
      server = _Server(whole(time: held));
      final p = await opened();
      onProof = () async =>
          ApiResponse.error('Trop tard.', code: 'appointment_passed');
      onRead = noNetwork;
      expect((await send(p)).sent, isFalse);
      await settled();
      expect(p.timePassedByServer('a1', held), isTrue, reason: 'the scenario');
      onRead = readAtOnce;
      return p;
    }

    test('a move to the very time the word is on forgets it', () async {
      final p = await refusedAt(tomorrow);
      onMove = (to) async => server.move(to);
      expect(
        await p.rescheduleAppointment(id: 'a1', newDateTime: tomorrow),
        isTrue,
      );
      expect(p.timePassedByServer('a1', tomorrow), isFalse);
    });

    test('a word on an EARLIER time than the new one is kept: the server '
        'did say that time had come', () async {
      final p = await refusedAt(thisMorning);
      expect(
        await p.rescheduleAppointment(id: 'a1', newDateTime: tomorrow),
        isTrue,
      );
      await settled();
      expect(p.timePassedByServer('a1', tomorrow), isFalse);
      expect(p.timePassedByServer('a1', thisMorning), isTrue);
    });

    test('a move the server REFUSED forgets nothing', () async {
      final p = await refusedAt(tomorrow);
      // Nothing reads the booking behind the refusal either.
      onRead = noNetwork;
      onMove = (_) async =>
          ApiResponse.error('Créneau pris.', code: 'slot_unavailable');
      expect(
        await p.rescheduleAppointment(id: 'a1', newDateTime: thisEvening),
        isFalse,
      );
      await settled();
      expect(p.timePassedByServer('a1', tomorrow), isTrue);
      expect(p.timePassedByServer('a1', thisEvening), isTrue);
    });
  });

  group('what was built: a write is out for its booking until it is back', () {
    test('a move: from the press to the answer, whatever else ends — and '
        'for that booking alone', () async {
      final p = await opened();
      expect(p.writeLeaving('a1'), isFalse);

      final move = theNextMoveIsSlow();
      final moving = p.rescheduleAppointment(
        id: 'a1',
        newDateTime: thisEvening,
      );
      expect(p.writeLeaving('a1'), isTrue);
      expect(p.writeLeaving('a2'), isFalse);

      // Another request ends, and takes the one flag with it.
      await p.loadAppointments();
      expect(p.isLoading, isFalse, reason: 'the scenario');
      expect(p.writeLeaving('a1'), isTrue);

      move.complete(server.move(thisEvening));
      expect(await moving, isTrue);
      expect(p.writeLeaving('a1'), isFalse);
    });

    test('a cancellation, the same — refused or accepted', () async {
      for (final accepted in [true, false]) {
        server = _Server(whole());
        final p = await opened();
        final answer = Completer<ApiResponse<void>>();
        when(
          () => service.cancelAppointment('a1'),
        ).thenAnswer((_) => answer.future);
        final cancelling = p.cancelAppointment('a1');
        expect(p.writeLeaving('a1'), isTrue, reason: '$accepted');
        await p.loadAppointments();
        expect(p.isLoading, isFalse, reason: 'the scenario');
        expect(p.writeLeaving('a1'), isTrue, reason: '$accepted');

        answer.complete(
          accepted ? server.cancel() : ApiResponse.error('Non.', code: 'x'),
        );
        expect(await cancelling, accepted);
        expect(p.writeLeaving('a1'), isFalse, reason: '$accepted');
      }
    });

    test('a proof counts too, and two writes are out until BOTH are '
        'back', () async {
      final p = await opened();
      final proof = theNextProofIsSlow();
      final sending = send(p);
      expect(p.writeLeaving('a1'), isTrue);

      final move = theNextMoveIsSlow();
      final moving = p.rescheduleAppointment(
        id: 'a1',
        newDateTime: thisEvening,
      );
      proof.complete(server.proof('deposit/x'));
      await sending;
      expect(p.writeLeaving('a1'), isTrue, reason: 'the move is still out');

      move.complete(server.move(thisEvening));
      await moving;
      expect(p.writeLeaving('a1'), isFalse);
    });

    test('a change of account forgets the writes out: the next person’s '
        'booking of the same id is not busy, and the last account’s answer '
        'does not end a write of hers', () async {
      final p = await opened();
      final old = theNextMoveIsSlow();
      final movingOld = p.rescheduleAppointment(
        id: 'a1',
        newDateTime: thisEvening,
      );
      expect(p.writeLeaving('a1'), isTrue, reason: 'the scenario');

      p.resetForAccountChange();
      expect(p.writeLeaving('a1'), isFalse);

      // The next person moves her own booking of that id.
      await p.loadAppointments();
      await p.loadAppointmentById('a1');
      final hers = theNextMoveIsSlow();
      final movingHers = p.rescheduleAppointment(
        id: 'a1',
        newDateTime: theDayAfter,
      );
      expect(p.writeLeaving('a1'), isTrue);

      // The last account's answer comes back.
      old.complete(server.move(thisEvening));
      await movingOld;
      expect(p.writeLeaving('a1'), isTrue, reason: 'hers is still out');

      hers.complete(server.move(theDayAfter));
      await movingHers;
      expect(p.writeLeaving('a1'), isFalse);
    });

    test('the same for a cancellation: the last account’s answer does not '
        'end a cancellation of hers', () async {
      final p = await opened();
      final old = Completer<ApiResponse<void>>();
      final hers = Completer<ApiResponse<void>>();
      var cancellations = 0;
      onCancel = () => ++cancellations == 1 ? old.future : hers.future;
      final cancellingOld = p.cancelAppointment('a1');
      expect(p.writeLeaving('a1'), isTrue, reason: 'the scenario');

      p.resetForAccountChange();
      expect(p.writeLeaving('a1'), isFalse);
      await p.loadAppointments();
      await p.loadAppointmentById('a1');
      final cancellingHers = p.cancelAppointment('a1');
      expect(p.writeLeaving('a1'), isTrue);

      old.complete(ApiResponse.success(null));
      await cancellingOld;
      expect(p.writeLeaving('a1'), isTrue, reason: 'hers is still out');

      hers.complete(server.cancel());
      await cancellingHers;
      expect(p.writeLeaving('a1'), isFalse);
    });
  });

  group('what was built: a read of the LAST account is never asked again', () {
    test('the list’s: a write is accepted under the next account while it is '
        'out; back, it is dropped, and nothing is asked for it', () async {
      final p = await opened();
      var listReads = 0;
      final first = Completer<ApiResponse<List<Appointment>>>();
      onList = () {
        listReads++;
        return listReads == 1 ? first.future : listAtOnce();
      };
      final listing = p.loadAppointments();
      final served = server.list();

      p.resetForAccountChange();
      expect((await send(p)).sent, isTrue);
      await settled();

      first.complete(served);
      await listing;
      await settled();
      expect(listReads, 1);
      expect(p.appointments, isEmpty);
    });

    test('her page’s: the same', () async {
      final p = await opened();
      var reads = 0;
      final first = Completer<ApiResponse<Appointment>>();
      onRead = () {
        reads++;
        return reads == 1 ? first.future : readAtOnce();
      };
      final opening = p.loadAppointmentById('a1');
      final served = server.read();

      p.resetForAccountChange();
      expect((await send(p)).sent, isTrue);
      await settled();
      expect(reads, 2, reason: 'the scenario: the read behind the proof');

      first.complete(served);
      await opening;
      await settled();
      expect(reads, 2);
      expect(p.selectedAppointment, isNull);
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
