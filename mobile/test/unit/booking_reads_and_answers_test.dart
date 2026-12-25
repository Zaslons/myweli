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
import 'package:myweli/services/api/api_errors.dart';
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
      expect(reads, 2, reason: 'nothing was accepted: nothing follows it');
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

  group('what was built: a page’s read that crossed an accepted write', () {
    test('the page’s read, not crossed, is laid as it came, and nothing '
        'follows it — though a write was accepted BEFORE it left', () async {
      final p = await opened();
      expect((await send(p)).sent, isTrue);
      await settled();
      var reads = 0;
      onRead = () {
        reads++;
        return readAtOnce();
      };
      server.salonSets({'status': AppointmentStatus.confirmed.name});
      await p.loadAppointmentById('a1');
      await settled();
      expect(reads, 1);
      expect(p.selectedAppointment, server.holds);
    });

    test('served BEFORE the write was recorded, it is laid with her change '
        'put back on it, and the rest is the read’s — the time the salon '
        'had given the booking. Then the booking is read again, by a '
        'request asked once that read is back and the read behind the '
        'write has come back', () async {
      final p = await opened();
      var reads = 0;
      final first = Completer<ApiResponse<Appointment>>();
      final quiet = Completer<ApiResponse<Appointment>>();
      final after = Completer<ApiResponse<Appointment>>();
      onRead = () {
        reads++;
        // 1: the page's read. 2: the quiet read behind the cancellation.
        // 3: the read asked once the page's is back.
        if (reads == 1) return first.future;
        if (reads == 2) return quiet.future;
        return after.future;
      };
      // The salon moved the booking since the app last read it. The page's
      // read is served with that, before her cancellation is recorded.
      server.salonSets({'appointmentDate': theDayAfter.toIso8601String()});
      final opening = p.loadAppointmentById('a1');
      final servedBefore = server.read();
      expect(await p.cancelAppointment('a1'), isTrue);
      await settled();
      expect(reads, 2, reason: 'the scenario: the quiet read is out');
      final servedBehind = server.read();
      expect(p.selectedAppointment!.appointmentDate, tomorrow);

      first.complete(servedBefore);
      await opening;
      await settled();
      expect(
        p.selectedAppointment,
        servedBefore.data!.copyWith(status: AppointmentStatus.cancelled),
      );
      expect(p.selectedAppointment!.appointmentDate, theDayAfter);
      expect(p.isLoading, isFalse);
      expect(p.error, isNull);
      expect(reads, 2, reason: 'the read behind the write comes back first');

      quiet.complete(servedBehind);
      await settled();
      expect(reads, 3, reason: 'and now the booking is read again');

      // Asked after the page's read came back, this one is served after
      // both: whatever happened since shows.
      server.salonSets({'providerPhone': null});
      after.complete(server.read());
      await settled();
      expect(reads, 3);
      expect(p.selectedAppointment, server.holds);
      expect(p.appointments.single, server.holds);
    });

    test('served AFTER the write, and nothing says so: it is laid all the '
        'same, and what only it brought shows at once, whoever answers '
        'after it. Passed over for what the page held, a confirmation of '
        'the salon’s waited for a read that nobody answered', () async {
      final p = await opened();
      var reads = 0;
      final first = Completer<ApiResponse<Appointment>>();
      onRead = () {
        reads++;
        // 1: the page's read. 2: the read behind the move.
        // 3: the read asked once the page's is back: nobody.
        if (reads == 1) return first.future;
        if (reads == 2) return readAtOnce();
        return noNetwork();
      };
      // Her move is out, and she taps the booking again.
      final moveAnswer = theNextMoveIsSlow();
      final moving = p.rescheduleAppointment(
        id: 'a1',
        newDateTime: thisEvening,
      );
      final opening = p.loadAppointmentById('a1');
      // The move is accepted, and the read behind it comes back.
      moveAnswer.complete(server.move(thisEvening));
      expect(await moving, isTrue);
      await settled();
      expect(reads, 2, reason: 'the scenario: the read behind the move');
      // The salon confirms. The page's read is served last, and has it.
      server.salonSets({'status': AppointmentStatus.confirmed.name});
      first.complete(server.read());
      await opening;
      expect(p.selectedAppointment, server.holds);
      await settled();

      expect(reads, 3, reason: 'the scenario: read again, by nobody');
      expect(p.selectedAppointment!.status, AppointmentStatus.confirmed);
      expect(p.selectedAppointment, server.holds);
      expect(p.error, isNull);
    });

    test('her page still opening when her proof is accepted, and its read '
        'served before the proof: the page shows that read with the proof '
        'on it — « Envoyer l’acompte » is not offered again — and nobody '
        'answering after it changes nothing', () async {
      final p = AppointmentProvider();
      await p.loadAppointments();
      var reads = 0;
      final first = Completer<ApiResponse<Appointment>>();
      onRead = () {
        reads++;
        // 1: the page's read. 2: the read behind the proof: nobody.
        // 3: the read asked once the page's is back: nobody.
        return reads == 1 ? first.future : noNetwork();
      };
      final opening = p.loadAppointmentById('a1');
      final servedBefore = server.read();
      // Sent from elsewhere, under the page that is opening.
      expect((await send(p)).sent, isTrue);
      await settled();
      expect(p.selectedAppointment, isNull, reason: 'the scenario');
      expect(
        servedBefore.data!.depositScreenshotUrl,
        isNull,
        reason: 'the scenario: served before the proof',
      );

      first.complete(servedBefore);
      await opening;
      await settled();
      expect(reads, 3, reason: 'the scenario');
      expect(
        p.selectedAppointment,
        servedBefore.data!.copyWith(depositScreenshotUrl: 'deposit/x'),
      );
      expect(p.error, isNull);
      expect(p.isLoading, isFalse);
    });

    test('neither her page nor the list holding the booking when her move '
        'is accepted: the page’s read, served before it, is laid at the new '
        'time — and the page shows the booking when nobody answers after '
        'it, where it said « Chargement impossible »', () async {
      final p = AppointmentProvider();
      var reads = 0;
      final first = Completer<ApiResponse<Appointment>>();
      onRead = () {
        reads++;
        // 1: the page's read. 2: the read behind the move: nobody.
        // 3: the read asked once the page's is back: nobody.
        return reads == 1 ? first.future : noNetwork();
      };
      final opening = p.loadAppointmentById('a1');
      final servedBefore = server.read();
      expect(
        await p.rescheduleAppointment(id: 'a1', newDateTime: thisEvening),
        isTrue,
      );
      await settled();
      expect(reads, 2, reason: 'the scenario');
      expect(p.selectedAppointment, isNull, reason: 'the scenario');

      first.complete(servedBefore);
      await opening;
      await settled();
      expect(reads, 3, reason: 'the scenario');
      expect(
        p.selectedAppointment,
        servedBefore.data!.copyWith(appointmentDate: thisEvening),
      );
      expect(p.selectedAppointment, server.holds);
      expect(p.error, isNull);
      expect(p.isLoading, isFalse);
    });

    test('two moves accepted while one read of the page is out: the LAST '
        'one’s time is the one put back, the booking is read again once, '
        'and nothing is asked in a loop', () async {
      final p = await opened();
      var reads = 0;
      final first = Completer<ApiResponse<Appointment>>();
      final after = Completer<ApiResponse<Appointment>>();
      onRead = () {
        reads++;
        // 1: the page's read. 2, 3: the reads behind the moves: nobody.
        // 4: the read asked once the page's is back.
        if (reads == 1) return first.future;
        if (reads == 4) return after.future;
        return noNetwork();
      };
      final opening = p.loadAppointmentById('a1');
      final servedBefore = server.read();
      expect(
        await p.rescheduleAppointment(id: 'a1', newDateTime: thisEvening),
        isTrue,
      );
      await settled();
      expect(
        await p.rescheduleAppointment(id: 'a1', newDateTime: theDayAfter),
        isTrue,
      );
      await settled();
      expect(reads, 3, reason: 'the scenario: one read behind each write');

      first.complete(servedBefore);
      await opening;
      await settled();
      await settled();
      expect(p.selectedAppointment!.appointmentDate, theDayAfter);
      expect(reads, 4, reason: 'one read more, asked after it, and no other');

      after.complete(server.read());
      await settled();
      await settled();
      expect(reads, 4);
      expect(p.selectedAppointment, server.holds);
      expect(p.appointments.single, server.holds);
      expect(p.error, isNull);
    });

    test('a write accepted BEFORE the read left is not put back on it: only '
        'what was accepted since. Her move, then the salon’s; her page is '
        'read, and her proof crosses that read — the page shows the '
        'salon’s time, with her proof', () async {
      final p = await opened();
      expect(
        await p.rescheduleAppointment(id: 'a1', newDateTime: thisEvening),
        isTrue,
      );
      await settled();
      server.salonSets({'appointmentDate': theDayAfter.toIso8601String()});
      var reads = 0;
      final first = Completer<ApiResponse<Appointment>>();
      onRead = () {
        reads++;
        return reads == 1 ? first.future : noNetwork();
      };
      final opening = p.loadAppointmentById('a1');
      expect((await send(p)).sent, isTrue);
      await settled();

      first.complete(server.read());
      await opening;
      await settled();
      expect(p.selectedAppointment!.appointmentDate, theDayAfter);
      expect(p.selectedAppointment!.depositScreenshotUrl, 'deposit/x');
      expect(p.selectedAppointment, server.holds);
    });

    test('the read behind the write, still out when the page’s read comes '
        'back, is not given up for the read asked after it: its answer is '
        'laid on the card, and stays when that other read reaches '
        'nobody', () async {
      final p = await opened();
      var reads = 0;
      final first = Completer<ApiResponse<Appointment>>();
      final quiet = Completer<ApiResponse<Appointment>>();
      onRead = () {
        reads++;
        // 1: the page's read. 2: the read behind the proof, slow.
        // 3: the read asked once both are back: nobody.
        if (reads == 1) return first.future;
        if (reads == 2) return quiet.future;
        return noNetwork();
      };
      final opening = p.loadAppointmentById('a1');
      final servedBefore = server.read();
      expect((await send(p)).sent, isTrue);
      await settled();
      first.complete(servedBefore);
      await opening;
      await settled();
      expect(reads, 2, reason: 'nothing is asked while that read is out');

      // The salon confirms; the read behind the proof is served, and back.
      server.salonSets({'status': AppointmentStatus.confirmed.name});
      quiet.complete(server.read());
      await settled();
      expect(reads, 3, reason: 'the scenario: read again, by nobody');
      expect(p.appointments.single, server.holds);
    });

    test('another write is accepted while the read behind the first is '
        'awaited: the read behind THAT one is the one asked after, and no '
        'other is asked', () async {
      final p = await opened();
      var reads = 0;
      final first = Completer<ApiResponse<Appointment>>();
      final quiet = Completer<ApiResponse<Appointment>>();
      onRead = () {
        reads++;
        // 1: the page's read. 2: behind the proof, slow. 3: behind the move.
        if (reads == 1) return first.future;
        if (reads == 2) return quiet.future;
        return readAtOnce();
      };
      final opening = p.loadAppointmentById('a1');
      final servedBefore = server.read();
      expect((await send(p)).sent, isTrue);
      await settled();
      // The read behind the proof is served here, and answered late.
      final servedBehind = server.read();
      first.complete(servedBefore);
      await opening;
      await settled();
      expect(reads, 2, reason: 'the scenario: the read behind is awaited');

      expect(
        await p.rescheduleAppointment(id: 'a1', newDateTime: thisEvening),
        isTrue,
      );
      await settled();
      expect(reads, 3, reason: 'the scenario: the read behind the move');
      quiet.complete(servedBehind);
      await settled();
      await settled();
      expect(reads, 3);
      expect(p.selectedAppointment, server.holds);
      expect(p.appointments.single, server.holds);
    });

    test('the account changes while the read behind the write is awaited: '
        'nothing is asked for the last account’s booking', () async {
      final p = await opened();
      var reads = 0;
      final first = Completer<ApiResponse<Appointment>>();
      final quiet = Completer<ApiResponse<Appointment>>();
      onRead = () {
        reads++;
        if (reads == 1) return first.future;
        if (reads == 2) return quiet.future;
        return readAtOnce();
      };
      final opening = p.loadAppointmentById('a1');
      final servedBefore = server.read();
      expect((await send(p)).sent, isTrue);
      await settled();
      first.complete(servedBefore);
      await opening;
      await settled();
      expect(reads, 2, reason: 'the scenario: the read behind is awaited');

      p.resetForAccountChange();
      quiet.complete(server.read());
      await settled();
      await settled();
      expect(reads, 2);
      expect(p.selectedAppointment, isNull);
      expect(p.appointments, isEmpty);
    });

    test('a page read that FAILED says so, whatever it crossed: its message '
        'shows, as before', () async {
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

    test('a read of the page, once back, tells who listens', () async {
      final p = await opened();
      final slow = theNextReadIsSlow();
      final opening = p.loadAppointmentById('a1');
      var told = 0;
      p.addListener(() => told++);
      server.salonSets({'status': AppointmentStatus.confirmed.name});
      slow.complete(server.read());
      await opening;
      expect(p.selectedAppointment, server.holds, reason: 'the scenario');
      expect(told, 1);
    });

    test('TWO accepted writes crossed by ONE read of the page, her proof '
        'then her move: both are put back on it, in the order their answers '
        'came — with the last one alone, « Envoyer l’acompte » came back '
        'over a proof just recorded', () async {
      final p = await opened();
      // She taps the booking again: that read is served now, before both
      // writes. No read asked after it is answered: what the page shows is
      // what was put back, and nothing else.
      final read = Completer<ApiResponse<Appointment>>();
      var reads = 0;
      onRead = () => ++reads == 1 ? read.future : noNetwork();
      final opening = p.loadAppointmentById('a1');
      final servedBeforeBoth = server.read();
      expect((await send(p)).sent, isTrue);
      expect(
        await p.rescheduleAppointment(id: 'a1', newDateTime: thisEvening),
        isTrue,
      );
      await settled();

      read.complete(servedBeforeBoth);
      await opening;
      await settled();
      expect(p.selectedAppointment!.depositScreenshotUrl, 'deposit/x');
      expect(p.selectedAppointment!.appointmentDate, thisEvening);
      expect(p.selectedAppointment, server.holds);
    });
  });

  group('what was built: the list’s read that crossed an accepted write', () {
    test('not crossed, it is laid as it came, and nothing follows it — '
        'though a write was accepted BEFORE it left', () async {
      final p = await opened();
      expect((await send(p)).sent, isTrue);
      await settled();
      var listReads = 0;
      var reads = 0;
      onList = () {
        listReads++;
        return listAtOnce();
      };
      onRead = () {
        reads++;
        return readAtOnce();
      };
      server.salonSets({'status': AppointmentStatus.confirmed.name});
      await p.loadAppointments();
      await settled();
      expect(listReads, 1);
      expect(reads, 0, reason: 'and no booking is read again');
      expect(p.appointments.single, server.holds);
    });

    test('served BEFORE the write was recorded: her cancellation is put '
        'back on that booking’s card, and the rest is the read’s — the '
        'time the salon had given it. The list is asked ONCE, and the '
        'booking is read again', () async {
      final p = await opened();
      var listReads = 0;
      var reads = 0;
      final first = Completer<ApiResponse<List<Appointment>>>();
      final after = Completer<ApiResponse<Appointment>>();
      onList = () {
        listReads++;
        return first.future;
      };
      onRead = () {
        reads++;
        // 1: the read behind the cancellation: nobody. 2: the read asked
        // once the list is back.
        return reads == 1 ? noNetwork() : after.future;
      };
      // The salon moved the booking since the app last read it.
      server.salonSets({'appointmentDate': theDayAfter.toIso8601String()});
      final listing = p.loadAppointments();
      final servedBefore = server.list();
      expect(await p.cancelAppointment('a1'), isTrue);
      await settled();
      expect(
        p.appointments.single.appointmentDate,
        tomorrow,
        reason: 'the scenario: the card as held',
      );

      first.complete(servedBefore);
      await listing;
      expect(
        p.appointments.single,
        servedBefore.data!.single.copyWith(status: AppointmentStatus.cancelled),
      );
      expect(p.appointments.single.appointmentDate, theDayAfter);
      await settled();
      expect(listReads, 1);
      expect(p.listError, isNull);
      expect(p.error, isNull);
      expect(p.isLoading, isFalse);
      expect(reads, 2, reason: 'the booking is read again');

      server.salonSets({'providerWhatsapp': null});
      after.complete(server.read());
      await settled();
      expect(p.appointments.single, server.holds);
      expect(p.selectedAppointment, server.holds);
    });

    test('three writes accepted while ONE list read is out: its answer does '
        'not undo the last of them — laid whatever had crossed it, it gave a '
        'cancelled booking back as « en attente »', () async {
      final p = await opened();
      final first = Completer<ApiResponse<List<Appointment>>>();
      onList = () => first.future;
      final listing = p.loadAppointments();
      expect((await send(p)).sent, isTrue);
      await settled();
      expect(
        await p.rescheduleAppointment(id: 'a1', newDateTime: thisEvening),
        isTrue,
      );
      await settled();
      // Served here: after the proof and the move, before the cancellation.
      final served = server.list();
      expect(await p.cancelAppointment('a1'), isTrue);
      await settled();

      first.complete(served);
      await listing;
      await settled();
      expect(p.appointments.single.status, AppointmentStatus.cancelled);
      expect(p.appointments.single, server.holds);
      expect(p.selectedAppointment, server.holds);
    });

    test('the list holding nothing, her page holding the booking: the list '
        'is laid — the read, with her proof on it — and nobody answering '
        'after it changes nothing. Asked again, with nobody to answer, it '
        'ended on nothing and « Chargement impossible »', () async {
      final p = AppointmentProvider();
      await p.loadAppointmentById('a1');
      expect(p.appointments, isEmpty, reason: 'the scenario');
      final first = Completer<ApiResponse<List<Appointment>>>();
      onList = () => first.future;
      final listing = p.loadAppointments();
      final servedBefore = server.list();
      expect((await send(p)).sent, isTrue);
      await settled();
      // From here on nobody answers.
      onRead = noNetwork;

      first.complete(servedBefore);
      await listing;
      await settled();
      expect(
        p.appointments.single,
        servedBefore.data!.single.copyWith(depositScreenshotUrl: 'deposit/x'),
      );
      expect(p.listError, isNull);
      expect(p.error, isNull);
    });

    test('neither the list nor a page holding the booking when her proof is '
        'accepted: the list’s read, served before it, is laid with the '
        'proof on it — laid as it came, it offered « Envoyer l’acompte » '
        'again — and the booking is read again', () async {
      final p = AppointmentProvider();
      var reads = 0;
      final after = Completer<ApiResponse<Appointment>>();
      onRead = () {
        reads++;
        // 1: the read behind the proof. 2: the read asked once the list
        // is back.
        return reads == 1 ? readAtOnce() : after.future;
      };
      final first = Completer<ApiResponse<List<Appointment>>>();
      onList = () => first.future;
      final listing = p.loadAppointments();
      final servedBefore = server.list();
      expect((await send(p)).sent, isTrue);
      await settled();
      expect(reads, 1, reason: 'the scenario: the read behind the proof');
      expect(p.appointments, isEmpty, reason: 'the scenario');

      first.complete(servedBefore);
      await listing;
      expect(p.appointments.single.depositScreenshotUrl, 'deposit/x');
      await settled();
      expect(reads, 2);

      server.salonSets({'status': AppointmentStatus.confirmed.name});
      after.complete(server.read());
      await settled();
      expect(p.appointments.single, server.holds);
      expect(p.listError, isNull);
    });

    test('the read behind the write, still out when the list comes back, is '
        'not given up for the read asked after it: its answer is laid on '
        'her page, and stays when that other read reaches nobody', () async {
      final p = await opened();
      var reads = 0;
      final first = Completer<ApiResponse<List<Appointment>>>();
      final quiet = Completer<ApiResponse<Appointment>>();
      onList = () => first.future;
      onRead = () {
        reads++;
        // 1: the read behind the proof, slow.
        // 2: the read asked once both are back: nobody.
        return reads == 1 ? quiet.future : noNetwork();
      };
      final listing = p.loadAppointments();
      final servedBefore = server.list();
      expect((await send(p)).sent, isTrue);
      await settled();
      first.complete(servedBefore);
      await listing;
      await settled();
      expect(reads, 1, reason: 'nothing is asked while that read is out');

      // The salon confirms; the read behind the proof is served, and back.
      server.salonSets({'status': AppointmentStatus.confirmed.name});
      quiet.complete(server.read());
      await settled();
      expect(reads, 2, reason: 'the scenario: read again, by nobody');
      expect(p.selectedAppointment, server.holds);
    });

    test('a list read that FAILED says so and empties the list, as before, '
        'whatever it crossed: no booking is read again for it', () async {
      final p = await opened();
      var listReads = 0;
      var reads = 0;
      final slow = Completer<ApiResponse<List<Appointment>>>();
      onList = () {
        listReads++;
        return slow.future;
      };
      onRead = () {
        reads++;
        return readAtOnce();
      };
      final listing = p.loadAppointments();
      expect(await p.cancelAppointment('a1'), isTrue);
      await settled();
      expect(reads, 1, reason: 'the scenario: the read behind the write');

      slow.completeError(const SocketException('no network'));
      await listing;
      await settled();
      expect(listReads, 1);
      expect(reads, 1);
      expect(p.listError, isNotNull);
      expect(p.appointments, isEmpty);
    });
  });

  group('what was built: a read behind the page is not dropped for a read '
      'of the page', () {
    test('the list’s read crossed her proof, and she opens the booking '
        'while it is read again: the card ends on what the server holds — '
        'dropped for the page’s read, that read left the card « en '
        'attente » under a page that said « confirmé »', () async {
      final p = await opened();
      final first = theNextListIsSlow();
      final listing = p.loadAppointments();
      // The list is served; her proof is accepted; the salon confirms.
      final served = server.list();
      expect((await send(p)).sent, isTrue);
      await settled();
      server.salonSets({'status': AppointmentStatus.confirmed.name});
      final after = theNextReadIsSlow();
      first.complete(served);
      await listing;
      await settled();
      expect(
        p.appointments.single.status,
        AppointmentStatus.pending,
        reason: 'the scenario: the booking is being read again',
      );

      // She opens the booking before that read is back.
      await p.loadAppointmentById('a1');
      expect(p.selectedAppointment, server.holds, reason: 'the scenario');
      after.complete(server.read());
      await settled();
      expect(p.appointments.single, server.holds);
    });

    test('the read behind an accepted move, and she taps the booking before '
        'it is back: the page keeps its own read, asked last, and the card '
        'takes the one behind the move', () async {
      final p = await opened();
      final quiet = theNextReadIsSlow();
      expect(
        await p.rescheduleAppointment(id: 'a1', newDateTime: thisEvening),
        isTrue,
      );
      await settled();
      // The salon removes its number; the read behind the move is served.
      server.salonSets({'providerWhatsapp': null});
      final servedFirst = server.read();
      // The salon confirms; she taps the booking, and its page is read.
      server.salonSets({'status': AppointmentStatus.confirmed.name});
      await p.loadAppointmentById('a1');
      expect(p.selectedAppointment, server.holds, reason: 'the scenario');

      quiet.complete(servedFirst);
      await settled();
      expect(p.selectedAppointment, server.holds, reason: 'not the older one');
      expect(p.appointments.single.providerWhatsapp, isNull);
      expect(p.appointments.single.appointmentDate, thisEvening);
    });

    test('the same while the page’s read is still out: the read behind the '
        'move is kept off the page, which waits for its own, and the card '
        'takes it', () async {
      final p = await opened();
      final quiet = theNextReadIsSlow();
      expect(
        await p.rescheduleAppointment(id: 'a1', newDateTime: thisEvening),
        isTrue,
      );
      await settled();
      server.salonSets({'providerWhatsapp': null});
      final servedFirst = server.read();
      // She taps the booking, and that read is slow too.
      final pageRead = theNextReadIsSlow();
      final opening = p.loadAppointmentById('a1');
      final held = p.selectedAppointment;

      quiet.complete(servedFirst);
      await settled();
      expect(p.selectedAppointment, same(held));
      expect(p.appointments.single, server.holds);

      pageRead.complete(server.read());
      await opening;
      expect(p.selectedAppointment, server.holds);
    });

    test('kept off the page, it leaves the server’s word where the page’s '
        'time is: brought down under a page still holding the later time, '
        'the word gave « Envoyer l’acompte » back on a time the server had '
        'just refused', () async {
      final p = await opened();
      // The salon moved the booking to this morning; the server refuses her
      // proof for that time. The word is kept on the time her page holds.
      server.salonSets({'appointmentDate': thisMorning.toIso8601String()});
      onProof = () async =>
          ApiResponse.error('Trop tard.', code: 'appointment_passed');
      final quiet = theNextReadIsSlow();
      expect((await send(p)).sent, isFalse);
      await settled();
      // She taps the booking again, and that read is slow too.
      final pageRead = theNextReadIsSlow();
      final opening = p.loadAppointmentById('a1');
      expect(p.selectedAppointment!.appointmentDate, tomorrow);

      // The read behind the refusal is back first: the card takes it, the
      // page keeps what it holds, and the word still covers that.
      quiet.complete(server.read());
      await settled();
      expect(p.appointments.single.appointmentDate, thisMorning);
      expect(p.selectedAppointment!.appointmentDate, tomorrow);
      expect(p.timePassedByServer('a1', tomorrow), isTrue);

      pageRead.complete(server.read());
      await opening;
      expect(p.selectedAppointment!.appointmentDate, thisMorning);
      expect(p.timePassedByServer('a1', thisMorning), isTrue);
      expect(p.timePassedByServer('a1', tomorrow), isFalse);
    });
  });

  group('what was built: a read asked behind the page, and what was laid '
      'since it left', () {
    /// A proof is accepted, and the read behind it is served at once and
    /// answered late.
    Future<
      ({
        AppointmentProvider p,
        Completer<ApiResponse<Appointment>> quiet,
        ApiResponse<Appointment> served,
      })
    >
    theReadBehindAProofIsOut() async {
      final p = await opened();
      final quiet = theNextReadIsSlow();
      expect((await send(p)).sent, isTrue);
      await settled();
      return (p: p, quiet: quiet, served: server.read());
    }

    test('the control: nothing laid since, the read lays the card and the '
        'page — and tells who listens', () async {
      final it = await theReadBehindAProofIsOut();
      var told = 0;
      it.p.addListener(() => told++);
      server.salonSets({'status': AppointmentStatus.confirmed.name});
      it.quiet.complete(server.read());
      await settled();
      expect(it.p.appointments.single, server.holds);
      expect(it.p.selectedAppointment, server.holds);
      expect(told, 1);
    });

    test('the salon confirms, and the list is read: the read behind the '
        'proof, served before and answered last, does not put the card back '
        'to « en attente »', () async {
      final it = await theReadBehindAProofIsOut();
      server.salonSets({'status': AppointmentStatus.confirmed.name});
      await it.p.loadAppointments();
      expect(it.p.appointments.single, server.holds, reason: 'the scenario');

      it.quiet.complete(it.served);
      await settled();
      expect(it.p.appointments.single.status, AppointmentStatus.confirmed);
      expect(it.p.appointments.single, server.holds);
    });

    test('a list asked for BEFORE the write’s answer and laid after it: the '
        'read behind the write, served before that list and answered after '
        'it, leaves the card alone — laid there, it gave the salon back a '
        'number it had just removed. And the booking is read '
        'again', () async {
      final p = await opened();
      final first = theNextListIsSlow();
      final listing = p.loadAppointments();
      final quiet = theNextReadIsSlow();
      expect(await p.cancelAppointment('a1'), isTrue);
      await settled();
      // The read behind the cancellation is served; the salon removes its
      // number; the list is served after that, and comes back first.
      final servedBehind = server.read();
      server.salonSets({'providerWhatsapp': null});
      final after = theNextReadIsSlow();
      first.complete(server.list());
      await listing;
      await settled();
      expect(p.appointments.single, server.holds, reason: 'the scenario');

      quiet.complete(servedBehind);
      await settled();
      expect(p.appointments.single.providerWhatsapp, isNull);
      expect(p.appointments.single, server.holds);

      after.complete(server.read());
      await settled();
      expect(p.appointments.single, server.holds);
      expect(p.selectedAppointment, server.holds);
    });

    test('the same for her page: its read, asked before the write’s answer, '
        'is served after the salon confirmed and laid first; the read '
        'behind the write, served before, leaves the page alone — laid '
        'there, it took the confirmation back off the page', () async {
      final p = await opened();
      var reads = 0;
      final first = Completer<ApiResponse<Appointment>>();
      final quiet = Completer<ApiResponse<Appointment>>();
      final after = Completer<ApiResponse<Appointment>>();
      onRead = () {
        reads++;
        // 1: the page's read. 2: the read behind the proof.
        // 3: the read asked once both are back.
        if (reads == 1) return first.future;
        if (reads == 2) return quiet.future;
        return after.future;
      };
      final opening = p.loadAppointmentById('a1');
      expect((await send(p)).sent, isTrue);
      await settled();
      final servedBehind = server.read();
      server.salonSets({'status': AppointmentStatus.confirmed.name});
      first.complete(server.read());
      await opening;
      await settled();
      expect(p.selectedAppointment, server.holds, reason: 'the scenario');

      quiet.complete(servedBehind);
      await settled();
      expect(p.selectedAppointment!.status, AppointmentStatus.confirmed);
      expect(p.selectedAppointment, server.holds);
      expect(reads, 3);

      after.complete(server.read());
      await settled();
      expect(p.appointments.single, server.holds);
    });

    test('the read asked after a read that crossed is held to the same: '
        'served before the salon confirmed and answered after the list was '
        'read again, it leaves the card alone', () async {
      final p = await opened();
      var reads = 0;
      final first = Completer<ApiResponse<Appointment>>();
      final after = Completer<ApiResponse<Appointment>>();
      onRead = () {
        reads++;
        // 1: the page's read. 2: the read behind the proof: nobody.
        // 3: the read asked once the page's is back.
        if (reads == 1) return first.future;
        if (reads == 2) return noNetwork();
        return after.future;
      };
      final opening = p.loadAppointmentById('a1');
      final servedBefore = server.read();
      expect((await send(p)).sent, isTrue);
      await settled();
      first.complete(servedBefore);
      await opening;
      await settled();
      expect(reads, 3, reason: 'the scenario: the read asked after is out');
      // It is served; the salon confirms; the list is read again.
      final servedAfter = server.read();
      server.salonSets({'status': AppointmentStatus.confirmed.name});
      await p.loadAppointments();
      expect(p.appointments.single, server.holds, reason: 'the scenario');

      after.complete(servedAfter);
      await settled();
      expect(p.appointments.single.status, AppointmentStatus.confirmed);
      expect(p.appointments.single, server.holds);
    });

    test('the read behind a write that FAILED is laid on her page over a '
        'read laid there since, when nothing else has left since, as it '
        'always was: a move nobody answered, recorded late, after a read of '
        'the page asked before it was served and laid — kept off the page, '
        'that read left the booking at its old time', () async {
      final p = await opened();
      var reads = 0;
      final pageRead = Completer<ApiResponse<Appointment>>();
      final quiet = Completer<ApiResponse<Appointment>>();
      onRead = () {
        reads++;
        // 1: the page's read. 2: the read behind the failed move.
        return reads == 1 ? pageRead.future : quiet.future;
      };
      // She taps the booking again, then moves it: nobody answers the move.
      final opening = p.loadAppointmentById('a1');
      onMove = (_) => noNetwork();
      expect(
        await p.rescheduleAppointment(id: 'a1', newDateTime: thisEvening),
        isFalse,
      );
      await settled();
      expect(reads, 2, reason: 'the scenario: the read behind the failure');
      // The page's read is served, and back; the move is recorded after it.
      pageRead.complete(server.read());
      await opening;
      expect(p.selectedAppointment!.appointmentDate, tomorrow);
      server.move(thisEvening);
      quiet.complete(server.read());
      await settled();
      expect(p.selectedAppointment!.appointmentDate, thisEvening);
      expect(p.selectedAppointment, server.holds);
    });

    test('the read behind a write that FAILED is laid on the card over a '
        'list laid since, when nothing else has left since, as it always '
        'was: a cancellation nobody answered, recorded late, after the list '
        'was read again — kept off the card, that read left the booking '
        '« en attente »', () async {
      final p = await opened();
      onCancel = noNetwork;
      final quiet = theNextReadIsSlow();
      expect(await p.cancelAppointment('a1'), isFalse);
      await settled();
      // She reads the list again: served before the cancellation is
      // recorded.
      await p.loadAppointments();
      expect(
        p.appointments.single.status,
        AppointmentStatus.pending,
        reason: 'the scenario',
      );
      // Recorded now, late. The read behind the failure is served after.
      server.cancel();
      quiet.complete(server.read());
      await settled();
      expect(p.appointments.single.status, AppointmentStatus.cancelled);
      expect(p.appointments.single, server.holds);
    });

    test('…and the same for a PROOF nobody answered, recorded late, after '
        'the list was read again: its card shows the proof — kept off the '
        'card, that read left « Envoyer l’acompte » on a proof the server '
        'holds', () async {
      final p = await opened();
      onProof = noNetwork;
      final quiet = theNextReadIsSlow();
      expect((await send(p)).sent, isFalse);
      await settled();
      // She reads the list again: served before the proof is recorded.
      await p.loadAppointments();
      expect(
        p.appointments.single.depositScreenshotUrl,
        isNull,
        reason: 'the scenario',
      );
      // Recorded now, late. The read behind the failure is served after.
      server.proof('deposit/x');
      quiet.complete(server.read());
      await settled();
      expect(p.appointments.single.depositScreenshotUrl, 'deposit/x');
      expect(p.appointments.single, server.holds);
      expect(p.selectedAppointment, server.holds);
    });

    test('…and not when something else has left since, as it always was: a '
        'cancellation nobody answered; the read behind it is served; the '
        'salon confirms; she reads the list, then opens the booking; that '
        'read comes back last — laid on the card, it put « en attente » '
        'back over « confirmé »', () async {
      final p = await opened();
      onCancel = noNetwork;
      final quiet = theNextReadIsSlow();
      expect(await p.cancelAppointment('a1'), isFalse);
      await settled();
      final servedBehind = server.read();
      server.salonSets({'status': AppointmentStatus.confirmed.name});
      await p.loadAppointments();
      await p.loadAppointmentById('a1');
      expect(p.appointments.single, server.holds, reason: 'the scenario');

      quiet.complete(servedBehind);
      await settled();
      expect(p.appointments.single.status, AppointmentStatus.confirmed);
      expect(p.appointments.single, server.holds);
      expect(p.selectedAppointment, server.holds);
    });
  });

  group('what was built: the server’s word, after a move', () {
    /// The app holds the booking at [held]. The salon has moved it to this
    /// morning since, which the app has not read: the server refuses her
    /// proof for THAT time, and the read behind the message is answered by
    /// nobody. The word is on the time held.
    Future<AppointmentProvider> refusedAt(DateTime held) async {
      server = _Server(whole(time: held));
      final p = await opened();
      server.salonSets({'appointmentDate': thisMorning.toIso8601String()});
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

    test('the word follows a read of the page as the SERVER answered it, '
        'not as it is laid with her move put back: the read that carried '
        'the time the server had refused crossed her move — brought down to '
        'her move’s later time instead, the word stayed on a time the '
        'server never refused, and read a booking the salon then moved '
        'under it, still ahead, as passed', () async {
      // The word is on tomorrow, the time the app held; the server refused
      // this morning's, which the app has not read.
      final p = await refusedAt(tomorrow);
      // She taps the booking: that read is served now, with this morning's
      // time, and comes back late.
      final read = theNextReadIsSlow();
      final opening = p.loadAppointmentById('a1');
      final servedThisMorning = server.read();
      // The salon moves the booking two days ahead, and she taps it again.
      server.salonSets({'appointmentDate': theDayAfter.toIso8601String()});
      await p.loadAppointmentById('a1');
      expect(p.selectedAppointment!.appointmentDate, theDayAfter);
      // She moves it two hours later: accepted. The word, on an earlier
      // time than the new one, is kept.
      final later = theDayAfter.add(const Duration(hours: 2));
      expect(
        await p.rescheduleAppointment(id: 'a1', newDateTime: later),
        isTrue,
      );
      await settled();
      expect(p.timePassedByServer('a1', tomorrow), isTrue, reason: 'so far');

      read.complete(servedThisMorning);
      await opening;
      await settled();
      expect(p.selectedAppointment!.appointmentDate, later);

      // The salon moves it to this evening: after the time the server
      // refused, before the one the word was kept on. She taps it.
      server.salonSets({'appointmentDate': thisEvening.toIso8601String()});
      await p.loadAppointmentById('a1');
      await settled();
      expect(p.selectedAppointment!.appointmentDate, thisEvening);
      expect(p.timePassedByServer('a1', thisEvening), isFalse);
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

    test('a change of account forgets the writes out: she signs in again, '
        'and her booking is not busy for a write of the last sign-in, whose '
        'answer does not end a write of this one', () async {
      final p = await opened();
      final old = theNextMoveIsSlow();
      final movingOld = p.rescheduleAppointment(
        id: 'a1',
        newDateTime: thisEvening,
      );
      expect(p.writeLeaving('a1'), isTrue, reason: 'the scenario');

      p.resetForAccountChange();
      expect(p.writeLeaving('a1'), isFalse);

      // Signed in again, she moves the booking.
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

    test('the same for a cancellation: the last sign-in’s answer does not '
        'end a cancellation of this one', () async {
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

  group('what was built: nothing is read again for a read of the LAST '
      'account', () {
    test('the list’s: a write is accepted under the next account while it is '
        'out; back, it is dropped, and no booking is read again for '
        'it', () async {
      final p = await opened();
      var listReads = 0;
      var reads = 0;
      final first = Completer<ApiResponse<List<Appointment>>>();
      onList = () {
        listReads++;
        return listReads == 1 ? first.future : listAtOnce();
      };
      onRead = () {
        reads++;
        return readAtOnce();
      };
      final listing = p.loadAppointments();
      final served = server.list();

      p.resetForAccountChange();
      expect((await send(p)).sent, isTrue);
      await settled();
      expect(reads, 1, reason: 'the scenario: the read behind the proof');

      first.complete(served);
      await listing;
      await settled();
      expect(listReads, 1);
      expect(reads, 1);
      expect(p.appointments, isEmpty);
    });

    test('the read behind a write of the last sign-in lays nothing under '
        'the next: she signs in again and reads her list, nothing else, and '
        'that read, served before, comes back', () async {
      final p = await opened();
      onMove = (_) => noNetwork();
      final quiet = theNextReadIsSlow();
      expect(
        await p.rescheduleAppointment(id: 'a1', newDateTime: thisEvening),
        isFalse,
      );
      await settled();
      final servedBefore = server.read();

      // Nothing else leaves under the next sign-in: no rule on what left
      // since stands between that read and the card.
      p.resetForAccountChange();
      server.salonSets({'status': AppointmentStatus.confirmed.name});
      await p.loadAppointments();
      expect(p.appointments.single, server.holds, reason: 'the scenario');

      quiet.complete(servedBefore);
      await settled();
      expect(p.appointments.single, server.holds);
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

  group('nobody answers, as the app’s own service says it: an answer with '
      'the code « network », where the tests above throw', () {
    test('a cancellation the service answers « network », recorded late: '
        'the read behind it is asked and laid, as when it threw', () async {
      final p = await opened();
      onCancel = () async => networkError();
      final quiet = theNextReadIsSlow();
      expect(await p.cancelAppointment('a1'), isFalse);
      await settled();
      expect(p.error, networkError<void>().error, reason: 'its sentence');
      expect(p.selectedAppointment!.status, AppointmentStatus.pending);

      server.cancel();
      quiet.complete(server.read());
      await settled();
      expect(p.selectedAppointment!.status, AppointmentStatus.cancelled);
      expect(p.selectedAppointment, server.holds);
      expect(p.appointments.single, server.holds);
    });

    test('the read behind an accepted move is answered « network »: the '
        'answer stays, nothing is said, nothing is busy', () async {
      final p = await opened();
      var reads = 0;
      onRead = () async {
        reads++;
        return networkError();
      };
      expect(
        await p.rescheduleAppointment(id: 'a1', newDateTime: thisEvening),
        isTrue,
      );
      await settled();
      expect(reads, 1, reason: 'the scenario: the read behind the move');
      expect(p.selectedAppointment!.appointmentDate, thisEvening);
      expect(p.appointments.single.appointmentDate, thisEvening);
      expect(p.error, isNull);
      expect(p.isLoading, isFalse);
      expect(p.writeLeaving('a1'), isFalse);
    });

    test(
      'a read of the page crossed an accepted move, and the read asked '
      'after it is answered « network »: her move stays on the page',
      () async {
        final p = await opened();
        final read = Completer<ApiResponse<Appointment>>();
        var reads = 0;
        onRead = () async => ++reads == 1 ? read.future : networkError();
        final opening = p.loadAppointmentById('a1');
        final servedBefore = server.read();
        expect(
          await p.rescheduleAppointment(id: 'a1', newDateTime: thisEvening),
          isTrue,
        );
        await settled();

        read.complete(servedBefore);
        await opening;
        await settled();
        expect(reads, 3, reason: 'the page, behind the move, after the page');
        expect(p.selectedAppointment!.appointmentDate, thisEvening);
        expect(p.selectedAppointment, server.holds);
        expect(p.error, isNull);
      },
    );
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
