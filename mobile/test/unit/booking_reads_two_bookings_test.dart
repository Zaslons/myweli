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

  test('a write out for one booking does not make another booking’s page '
      'busy', () async {
    final p = await aProofForA1IsOut();
    expect(p.writeLeaving('a1'), isTrue, reason: 'the scenario');
    expect(p.writeLeaving('a2'), isFalse);
    await theServerAcceptsIt();
    expect(p.writeLeaving('a1'), isFalse);
  });
}
