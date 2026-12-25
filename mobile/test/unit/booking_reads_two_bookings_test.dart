import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:myweli/core/di/dependency_injection.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/models/api_response.dart';
import 'package:myweli/models/appointment.dart';
import 'package:myweli/providers/appointment_provider.dart';
import 'package:myweli/services/interfaces/appointment_service_interface.dart';

import '../support/write_answer.dart';

class _Service extends Mock implements AppointmentServiceInterface {}

/// The server, for these tests: TWO bookings, as it stores them.
///
/// A read answers the row and the salon's facts. A write records, then
/// answers the stored row without them ([rowAsAWriteAnswers]).
class _Server {
  _Server(List<Appointment> whole)
    : _rows = {for (final a in whole) a.id: a.toJson()};

  final Map<String, Map<String, dynamic>> _rows;

  Appointment holds(String id) => Appointment.fromJson(_rows[id]!);

  ApiResponse<Appointment> read(String id) => ApiResponse.success(holds(id));

  ApiResponse<List<Appointment>> list() =>
      ApiResponse.success([for (final id in _rows.keys) holds(id)]);

  ApiResponse<Appointment> _written(String id) =>
      ApiResponse.success(Appointment.fromJson(rowAsAWriteAnswers(_rows[id]!)));

  ApiResponse<Appointment> move(String id, DateTime to) {
    _rows[id] = {
      ..._rows[id]!,
      'appointmentDate': to.toUtc().toIso8601String(),
    };
    return _written(id);
  }

  ApiResponse<Appointment> proof(String id, String key) {
    _rows[id] = {..._rows[id]!, 'depositScreenshotUrl': key};
    return _written(id);
  }

  ApiResponse<void> cancel(String id) {
    _rows[id] = {..._rows[id]!, 'status': AppointmentStatus.cancelled.name};
    return ApiResponse.success(null);
  }

  /// The salon changed something, of the booking or of itself.
  void salonSets(String id, Map<String, dynamic> changes) =>
      _rows[id] = {..._rows[id]!, ...changes};
}

/// BACKLOG B12.18: what one booking's requests do to ANOTHER booking held by
/// the same store (docs/design/booking-reads-and-answers.md §3.1).
///
/// The store is one for the whole app. An independent review of the first
/// build found that two of its counters were shared by every booking: a
/// proof accepted for one booking made the page of another throw away a read
/// that had come back whole, and dropped the read behind a failed
/// cancellation of another. No test with ONE booking could see either.
void main() {
  final service = _Service();

  setUpAll(() {
    serviceLocator.appointmentService = service;
    registerFallbackValue(DateTime(2024));
  });

  final tomorrow = DateTime.utc(2030, 6, 25, 10);
  final thisEvening = DateTime.utc(2030, 6, 24, 18);
  final theDayAfter = DateTime.utc(2030, 6, 26, 10);

  Appointment whole(String id) => Appointment(
    id: id,
    userId: 'u1',
    providerId: const SalonId('p1'),
    serviceIds: const ['s1'],
    artistId: 'artist1',
    appointmentDate: tomorrow,
    status: AppointmentStatus.pending,
    totalPrice: 20000,
    depositAmount: 6000,
    balanceDue: 14000,
    durationMinutes: 180,
    createdAt: DateTime.utc(2024),
    providerName: 'Beauté Divine',
    providerStatus: 'active',
    providerPhone: '+2250700000002',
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
  late Map<String, Future<ApiResponse<Appointment>> Function()> onRead;
  late Future<ApiResponse<List<Appointment>>> Function() onList;
  late Future<ApiResponse<Appointment>> Function(String id) onProof;
  late Future<ApiResponse<void>> Function(String id) onCancel;

  /// Nobody answers: the request did not reach the server, or its answer
  /// did not reach the phone.
  Future<Never> noNetwork() async => throw const SocketException('no network');

  setUp(() {
    reset(service);
    server = _Server([whole('a1'), whole('a2')]);
    onRead = {
      'a1': () async => server.read('a1'),
      'a2': () async => server.read('a2'),
    };
    onList = () async => server.list();
    onProof = (id) async => server.proof(id, 'deposit/x');
    onCancel = (id) async => server.cancel(id);
    when(() => service.getAppointmentById(any())).thenAnswer(
      (call) => onRead[call.positionalArguments.single as String]!(),
    );
    when(
      () => service.getUserAppointments(status: any(named: 'status')),
    ).thenAnswer((_) => onList());
    when(
      () => service.rescheduleAppointment(
        id: any(named: 'id'),
        newDateTime: any(named: 'newDateTime'),
      ),
    ).thenAnswer(
      (call) async => server.move(
        call.namedArguments[#id] as String,
        call.namedArguments[#newDateTime] as DateTime,
      ),
    );
    when(
      () => service.submitDeposit(
        appointmentId: any(named: 'appointmentId'),
        screenshotKey: any(named: 'screenshotKey'),
      ),
    ).thenAnswer(
      (call) => onProof(call.namedArguments[#appointmentId] as String),
    );
    when(
      () => service.cancelAppointment(any()),
    ).thenAnswer((call) => onCancel(call.positionalArguments.single as String));
  });

  /// Every request answered so far has been taken.
  Future<void> settled() async {
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  /// The store with both bookings in its list, a1's page open, and a proof
  /// for a1 OUT: she closed the sheet by hand, the sending still leaving.
  /// Complete [proofAnswer] to have the server accept it.
  late Completer<ApiResponse<Appointment>> proofAnswer;
  late Future<Object> sending;
  Future<AppointmentProvider> aProofForA1IsOut() async {
    final p = AppointmentProvider();
    await p.loadAppointments();
    await p.loadAppointmentById('a1');
    proofAnswer = Completer();
    onProof = (_) => proofAnswer.future;
    sending = p.submitDeposit(appointmentId: 'a1', screenshotKey: 'k');
    return p;
  }

  Future<void> theServerAcceptsIt() async {
    proofAnswer.complete(server.proof('a1', 'deposit/x'));
    await sending;
    await settled();
  }

  test('a proof accepted for ANOTHER booking while a page’s read is out: '
      'that read came back whole, and is shown — it was thrown away, and '
      'the page said « Chargement impossible » when the second ask '
      'failed', () async {
    final p = await aProofForA1IsOut();

    // She goes back and opens a2. Its read is out.
    var readsOfA2 = 0;
    final first = Completer<ApiResponse<Appointment>>();
    onRead['a2'] = () {
      readsOfA2++;
      // A second ask would reach nobody.
      return readsOfA2 == 1 ? first.future : noNetwork();
    };
    final opening = p.loadAppointmentById('a2');

    await theServerAcceptsIt();

    first.complete(server.read('a2'));
    await opening;
    await settled();
    expect(readsOfA2, 1, reason: 'nothing was written about a2');
    expect(p.error, isNull);
    expect(p.selectedAppointment, server.holds('a2'));
    expect(p.isLoading, isFalse);
  });

  test('the read behind a cancellation nobody answered is laid, whatever is '
      'accepted for ANOTHER booking meanwhile — it was dropped, and the '
      'booking stayed « en attente » while the server held it '
      'cancelled', () async {
    final p = await aProofForA1IsOut();

    // a2's page. She cancels: the server records it, nobody answers.
    await p.loadAppointmentById('a2');
    expect(p.selectedAppointment!.status, AppointmentStatus.pending);
    onCancel = (id) {
      server.cancel(id);
      return noNetwork();
    };
    // The read behind the message is slow.
    final quiet = Completer<ApiResponse<Appointment>>();
    onRead['a2'] = () => quiet.future;
    expect(await p.cancelAppointment('a2'), isFalse);
    await settled();

    await theServerAcceptsIt();

    quiet.complete(server.read('a2'));
    await settled();
    expect(p.selectedAppointment!.status, AppointmentStatus.cancelled);
    expect(p.appointments.firstWhere((a) => a.id == 'a2'), server.holds('a2'));
  });

  test('the read behind an accepted move puts the booking’s CARD right, '
      'though she opened another booking before it was back — it was '
      'dropped, and the card kept the time she asked for', () async {
    final p = AppointmentProvider();
    await p.loadAppointments();
    await p.loadAppointmentById('a1');

    // Her move is accepted; the read behind it is slow.
    final quiet = Completer<ApiResponse<Appointment>>();
    onRead['a1'] = () => quiet.future;
    expect(
      await p.rescheduleAppointment(id: 'a1', newDateTime: thisEvening),
      isTrue,
    );
    // The salon then gives the booking another time.
    server.salonSets('a1', {'appointmentDate': theDayAfter.toIso8601String()});

    // She opens a2 before that read is back.
    await p.loadAppointmentById('a2');
    expect(p.selectedAppointment, server.holds('a2'), reason: 'the scenario');

    quiet.complete(server.read('a1'));
    await settled();
    final card = p.appointments.firstWhere((a) => a.id == 'a1');
    expect(card.appointmentDate, theDayAfter);
    expect(card, server.holds('a1'));
    // And a2's page is still a2's.
    expect(p.selectedAppointment, server.holds('a2'));
  });

  test('a page she LEFT while its read was out: a write accepted for its '
      'booking meanwhile has nothing read again for that page', () async {
    final p = AppointmentProvider();
    await p.loadAppointments();
    var readsOfA1 = 0;
    final first = Completer<ApiResponse<Appointment>>();
    onRead['a1'] = () {
      readsOfA1++;
      return readsOfA1 == 1 ? first.future : Future.value(server.read('a1'));
    };
    final opening = p.loadAppointmentById('a1');
    final servedBefore = server.read('a1');

    // She goes back and opens a2; a proof for a1 is accepted meanwhile.
    await p.loadAppointmentById('a2');
    expect(
      (await p.submitDeposit(appointmentId: 'a1', screenshotKey: 'k')).sent,
      isTrue,
    );
    await settled();
    expect(readsOfA1, 2, reason: 'the scenario: the read behind the proof');

    first.complete(servedBefore);
    await opening;
    await settled();
    expect(readsOfA1, 2);
    expect(p.selectedAppointment, server.holds('a2'));
  });

  test('the LIST’s read crossed a write about ONE booking: that one’s card '
      'is the read with her change on it, and the others are laid as they '
      'came — thrown away whole, it took with it the news of the salon’s '
      'about another booking', () async {
    final p = AppointmentProvider();
    await p.loadAppointments();
    await p.loadAppointmentById('a2');
    var listReads = 0;
    final first = Completer<ApiResponse<List<Appointment>>>();
    onList = () {
      listReads++;
      return first.future;
    };
    final listing = p.loadAppointments();
    // The salon confirms a2 and the list is served; then a proof for a1,
    // which is not the page's booking, is accepted.
    server.salonSets('a2', {'status': AppointmentStatus.confirmed.name});
    final served = server.list();
    expect(
      (await p.submitDeposit(appointmentId: 'a1', screenshotKey: 'k')).sent,
      isTrue,
    );
    await settled();
    // From here on nobody answers: what the list brought is all there is.
    onRead['a1'] = noNetwork;

    first.complete(served);
    await listing;
    await settled();
    expect(listReads, 1);
    expect(
      p.appointments.firstWhere((a) => a.id == 'a1'),
      served.data!
          .firstWhere((a) => a.id == 'a1')
          .copyWith(depositScreenshotUrl: 'deposit/x'),
    );
    expect(p.appointments.firstWhere((a) => a.id == 'a2'), server.holds('a2'));
    expect(
      p.appointments.firstWhere((a) => a.id == 'a2').depositScreenshotUrl,
      isNull,
    );
    expect(p.appointments, hasLength(2));
    expect(p.listError, isNull);
  });

  test('ONE read of the list crossed accepted writes about BOTH bookings: '
      'each card is the read with her change on it, and EACH booking is '
      'read again — with one alone, the other kept her change over what '
      'the salon did since', () async {
    final p = AppointmentProvider();
    await p.loadAppointments();
    final first = Completer<ApiResponse<List<Appointment>>>();
    onList = () => first.future;
    final listing = p.loadAppointments();
    final served = server.list();
    final reads = {'a1': 0, 'a2': 0};
    for (final id in ['a1', 'a2']) {
      onRead[id] = () async {
        reads[id] = reads[id]! + 1;
        return server.read(id);
      };
    }
    // A proof for each, with no page shown: both accepted, each followed
    // by its own read.
    for (final id in ['a1', 'a2']) {
      expect(
        (await p.submitDeposit(appointmentId: id, screenshotKey: 'k')).sent,
        isTrue,
      );
    }
    await settled();
    expect(reads, {'a1': 1, 'a2': 1}, reason: 'the scenario');
    // The salon confirms both since.
    for (final id in ['a1', 'a2']) {
      server.salonSets(id, {'status': AppointmentStatus.confirmed.name});
    }

    first.complete(served);
    await listing;
    await settled();
    expect(reads, {'a1': 2, 'a2': 2});
    expect(p.appointments, [server.holds('a1'), server.holds('a2')]);
  });

  test('the server’s word is brought down by the read behind a refusal '
      'while ANOTHER booking’s page is shown: nothing of the booking is on '
      'a page then — left where it was, the word read the booking as '
      'passed once the salon moved it under the time the app had held, '
      'still ahead', () async {
    final p = AppointmentProvider();
    await p.loadAppointments();
    await p.loadAppointmentById('a1');
    // The salon moved a1 to this evening, which the app has not read. That
    // time has come: her proof is refused, and the word is on tomorrow, the
    // time the app holds.
    server.salonSets('a1', {
      'appointmentDate': thisEvening.toUtc().toIso8601String(),
    });
    onProof = (_) async =>
        ApiResponse.error('Trop tard.', code: 'appointment_passed');
    final quiet = Completer<ApiResponse<Appointment>>();
    onRead['a1'] = () => quiet.future;
    expect(
      (await p.submitDeposit(appointmentId: 'a1', screenshotKey: 'k')).sent,
      isFalse,
    );
    await settled();
    expect(
      p.timePassedByServer('a1', tomorrow),
      isTrue,
      reason: 'the scenario',
    );
    final servedBehind = server.read('a1');

    // She opens a2; the read behind the refusal comes back under it.
    await p.loadAppointmentById('a2');
    quiet.complete(servedBehind);
    await settled();

    // The salon moves a1 two hours later: after the time the server refused,
    // before the one the app had held. She opens it.
    final between = thisEvening.add(const Duration(hours: 2));
    server.salonSets('a1', {
      'appointmentDate': between.toUtc().toIso8601String(),
    });
    onRead['a1'] = () async => server.read('a1');
    await p.loadAppointmentById('a1');
    expect(p.selectedAppointment!.appointmentDate, between);
    expect(p.timePassedByServer('a1', between), isFalse);
    expect(p.timePassedByServer('a1', thisEvening), isTrue);
  });

  test('the booking read again after an overtaken list is the one written, '
      'and no other', () async {
    final p = AppointmentProvider();
    await p.loadAppointments();
    final asked = <String>[];
    for (final id in ['a1', 'a2']) {
      onRead[id] = () {
        asked.add(id);
        return Future.value(server.read(id));
      };
    }
    final first = Completer<ApiResponse<List<Appointment>>>();
    onList = () => first.future;
    final listing = p.loadAppointments();
    final servedBefore = server.list();
    expect(
      (await p.submitDeposit(appointmentId: 'a1', screenshotKey: 'k')).sent,
      isTrue,
    );
    await settled();
    expect(asked, ['a1'], reason: 'the scenario: the read behind the proof');

    first.complete(servedBefore);
    await listing;
    await settled();
    expect(asked, ['a1', 'a1']);
    expect(p.appointments.firstWhere((a) => a.id == 'a1'), server.holds('a1'));
  });

  group('the read behind a write that FAILED, over a list laid since it '
      'left: laid only when nothing else has left since, as it always was '
      '— whatever the booking that something was about', () {
    late Completer<ApiResponse<Appointment>> quiet;
    late ApiResponse<Appointment> servedBehind;

    /// Her cancellation of a1 gets no answer, and the read behind the
    /// message is answered late. She reads the list meanwhile. Nothing says
    /// which of that read and the list was served last:
    /// - [recordedLate]: the list is served, THEN the server records the
    ///   cancellation, then that read is served. It is the newer of the two;
    /// - otherwise the cancellation is never recorded: that read is served,
    ///   THEN the salon confirms, then the list is served. It is the older.
    Future<void> aCancellationOfA1Failed(
      AppointmentProvider p, {
      required bool recordedLate,
    }) async {
      final others = onCancel;
      onCancel = (id) => id == 'a1' ? noNetwork() : others(id);
      quiet = Completer();
      onRead['a1'] = () => quiet.future;
      expect(await p.cancelAppointment('a1'), isFalse);
      await settled();
      if (recordedLate) {
        await p.loadAppointments();
        server.cancel('a1');
        servedBehind = server.read('a1');
      } else {
        servedBehind = server.read('a1');
        server.salonSets('a1', {'status': AppointmentStatus.confirmed.name});
        await p.loadAppointments();
      }
    }

    Future<AppointmentProvider> theStore() async {
      final p = AppointmentProvider();
      await p.loadAppointments();
      await p.loadAppointmentById('a1');
      return p;
    }

    Appointment cardOfA1(AppointmentProvider p) =>
        p.appointments.firstWhere((a) => a.id == 'a1');

    test('the control: nothing else has left, and that read is laid — the '
        'first to say the cancellation was recorded', () async {
      final p = await theStore();
      await aCancellationOfA1Failed(p, recordedLate: true);
      expect(cardOfA1(p).status, AppointmentStatus.pending, reason: 'so far');
      quiet.complete(servedBehind);
      await settled();
      expect(cardOfA1(p).status, AppointmentStatus.cancelled);
      expect(cardOfA1(p), server.holds('a1'));
    });

    test('ANOTHER booking was opened since: that read is left off the '
        'card', () async {
      final p = await theStore();
      await aCancellationOfA1Failed(p, recordedLate: false);
      await p.loadAppointmentById('a2');

      quiet.complete(servedBehind);
      await settled();
      expect(cardOfA1(p), server.holds('a1'));
    });

    test('a write about ANOTHER booking has left since: the same', () async {
      final p = await theStore();
      await aCancellationOfA1Failed(p, recordedLate: false);
      final proof = Completer<ApiResponse<Appointment>>();
      onProof = (_) => proof.future;
      final sending = p.submitDeposit(appointmentId: 'a2', screenshotKey: 'k');

      quiet.complete(servedBehind);
      await settled();
      expect(cardOfA1(p), server.holds('a1'));

      proof.complete(server.proof('a2', 'deposit/x'));
      await sending;
    });

    test('the read behind a failed write about ANOTHER booking has left '
        'since: the same', () async {
      final p = await theStore();
      // A cancellation of a2 is out before anything else.
      final cancelOfA2 = Completer<ApiResponse<void>>();
      onCancel = (_) => cancelOfA2.future;
      final cancelling = p.cancelAppointment('a2');
      await aCancellationOfA1Failed(p, recordedLate: false);
      // Nobody answers it either: the read behind IT leaves now.
      cancelOfA2.completeError(const SocketException('no network'));
      expect(await cancelling, isFalse);
      await settled();

      quiet.complete(servedBehind);
      await settled();
      expect(cardOfA1(p), server.holds('a1'));
    });

    test('the read behind an ACCEPTED write about another booking has left '
        'since: that one was never asked before, and counts for nothing — '
        'the read behind the failure is laid', () async {
      final p = await theStore();
      // A proof for a2 is out before anything else.
      final proof = Completer<ApiResponse<Appointment>>();
      onProof = (_) => proof.future;
      final sending = p.submitDeposit(appointmentId: 'a2', screenshotKey: 'k');
      await aCancellationOfA1Failed(p, recordedLate: true);
      // It is accepted: the read behind it leaves now.
      proof.complete(server.proof('a2', 'deposit/x'));
      await sending;
      await settled();

      quiet.complete(servedBehind);
      await settled();
      expect(cardOfA1(p).status, AppointmentStatus.cancelled);
      expect(cardOfA1(p), server.holds('a1'));
    });

    test('the same rule on her page: a read of it asked before the failure '
        'and laid after, and a write about another booking left since — '
        'the read behind the failure stays off the page', () async {
      final p = await theStore();
      // She taps a1 again, and that read is slow; then she cancels: nobody
      // answers, and the read behind the message is slow too.
      final pageRead = Completer<ApiResponse<Appointment>>();
      final behind = Completer<ApiResponse<Appointment>>();
      var reads = 0;
      onRead['a1'] = () => ++reads == 1 ? pageRead.future : behind.future;
      final opening = p.loadAppointmentById('a1');
      onCancel = (_) => noNetwork();
      expect(await p.cancelAppointment('a1'), isFalse);
      await settled();
      expect(reads, 2, reason: 'the scenario');
      final served = server.read('a1');
      // The salon confirms; the page's read is served after, and laid.
      server.salonSets('a1', {'status': AppointmentStatus.confirmed.name});
      pageRead.complete(server.read('a1'));
      await opening;
      expect(p.selectedAppointment, server.holds('a1'), reason: 'the scenario');
      // A proof for a2 leaves.
      final proof = Completer<ApiResponse<Appointment>>();
      onProof = (_) => proof.future;
      final sending = p.submitDeposit(appointmentId: 'a2', screenshotKey: 'k');

      behind.complete(served);
      await settled();
      expect(p.selectedAppointment, server.holds('a1'));

      proof.complete(server.proof('a2', 'deposit/x'));
      await sending;
    });
  });

  test('a write out for one booking does not make another booking’s page '
      'busy', () async {
    final p = await aProofForA1IsOut();
    expect(p.writeLeaving('a1'), isTrue, reason: 'the scenario');
    expect(p.writeLeaving('a2'), isFalse);
    await theServerAcceptsIt();
    expect(p.writeLeaving('a1'), isFalse);
  });
}
