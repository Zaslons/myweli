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

/// A write's answer that comes LATE (docs/design/booking-write-answers.md
/// §4.1 and §13).
///
/// A write's answer is the whole stored booking, as it was when the server
/// wrote it. Taken whole however late it came, it put a booking back where it
/// was before something newer: a proof whose answer was slow gave a booking
/// its client had moved since its old time back, and one she had cancelled
/// its « en attente ».
///
/// So a place whose booking was REPLACED while the answer was out — read
/// again, moved, cancelled — takes from that answer only what its write
/// changed. A place that still holds the booking the write left with takes the
/// answer whole: nothing came since.
///
/// **What no test here says**, because the app cannot do it: which of an
/// answer and a read is the newer. The stored booking carries no stamp for
/// that. So what a write changed is taken even over a newer read (a move's
/// late answer sets its time over one the salon changed meanwhile), and two
/// moves end on the time of the one answered last (§10 of the spec).
///
/// Every answer here is the stored row, as the server answers a write
/// ([asAWriteAnswers]). Every read answers a new booking, as a parsed answer
/// is.
///
/// **The read the store makes behind an accepted write is answered by nobody
/// here** (docs/design/booking-reads-and-answers.md §3): only the reads a test
/// makes are answered. These tests hold what an answer gives AT THE MOMENT IT
/// IS TAKEN, which is what the page shows until that read is back, and for
/// good when it fails. Answered by this double, which holds what each test
/// says the server holds, that read would put the booking right for every
/// test that looks after it is laid. The tests that look in the very turn
/// the write returns were not hidden by it (tried on 2026-12-24): an
/// accident of ordering, which one `await` more would end. What that read
/// brings is held by `booking_reads_and_answers_test.dart`.
///
/// **How « only what its write changed » is held.** An answer that comes
/// after something else is, in these tests, another row in every field a
/// client's proof or move does not write (`otherwise`: the specialist, the
/// services, the prices, the duration, the note, the cancellation window),
/// and the place it must not replace is compared WHOLE with what it held
/// just before, the one field apart. An answer that also gave back an old
/// specialist or an old price would not equal it.
void main() {
  final service = _Service();

  setUpAll(() {
    serviceLocator.appointmentService = service;
    registerFallbackValue(DateTime(2024));
  });

  /// Whether the next read of the booking is one the test makes. The others
  /// — the store's own, behind an accepted write — reach nobody.
  var answered = false;

  setUp(() {
    reset(service);
    answered = false;
  });

  final at = DateTime.utc(2030, 6, 24, 10);
  final thisEvening = at.add(const Duration(hours: 8));
  final tomorrow = at.add(const Duration(days: 1));

  /// The booking as a READ answers it: with the salon's facts.
  Appointment read({
    DateTime? time,
    AppointmentStatus status = AppointmentStatus.pending,
    String? proof,
    String phone = '+2250700000002',
  }) => Appointment(
    id: 'a1',
    userId: 'u1',
    providerId: const SalonId('p1'),
    serviceIds: const ['s1'],
    artistId: 'artist1',
    appointmentDate: time ?? at,
    status: status,
    totalPrice: 20000,
    depositAmount: 6000,
    balanceDue: 14000,
    durationMinutes: 180,
    depositScreenshotUrl: proof,
    createdAt: DateTime.utc(2024),
    providerName: 'Beauté Divine',
    providerStatus: 'active',
    providerPhone: phone,
    providerAddress: 'Rue des Jardins, Cocody',
    providerTimezone: 'Africa/Abidjan',
    depositMobileMoneyOperator: 'wave',
    depositMobileMoneyNumber: '+2250700000003',
    artistName: 'Awa',
    serviceNames: const ['Tresses'],
  );

  /// The same row, another one in every stored field a client's proof or
  /// move does NOT write. An answer built on it is told from the booking a
  /// place holds by each of them.
  Appointment otherwise(Appointment row) => row.copyWith(
    artistId: 'artist7',
    serviceIds: const ['s7'],
    totalPrice: 77000,
    depositAmount: 7000,
    balanceDue: 70000,
    cancellationWindowHours: 7,
    durationMinutes: 77,
    notes: 'Une autre note',
  );

  /// What the server holds now: a read the test makes answers it, as a new
  /// booking.
  late Appointment Function() theServerHolds;

  void theReadsAnswer() {
    when(() => service.getAppointmentById('a1')).thenAnswer((_) async {
      if (!answered) throw const SocketException('no network');
      return ApiResponse.success(theServerHolds());
    });
    when(
      () => service.getUserAppointments(status: any(named: 'status')),
    ).thenAnswer((_) async => ApiResponse.success([theServerHolds()]));
  }

  /// A proof whose answer is held until the test gives it.
  Completer<ApiResponse<Appointment>> aSlowProof() {
    final answer = Completer<ApiResponse<Appointment>>();
    when(
      () => service.submitDeposit(
        appointmentId: any(named: 'appointmentId'),
        screenshotKey: any(named: 'screenshotKey'),
      ),
    ).thenAnswer((_) => answer.future);
    return answer;
  }

  /// A move whose answer is held until the test gives it.
  Completer<ApiResponse<Appointment>> aSlowMove() {
    final answer = Completer<ApiResponse<Appointment>>();
    when(
      () => service.rescheduleAppointment(
        id: any(named: 'id'),
        newDateTime: any(named: 'newDateTime'),
      ),
    ).thenAnswer((_) => answer.future);
    return answer;
  }

  /// The page read by the test: answered.
  Future<void> readsItsPage(AppointmentProvider p) async {
    answered = true;
    await p.loadAppointmentById('a1');
    answered = false;
  }

  /// The store with the booking in its list and under its page.
  Future<AppointmentProvider> opened() async {
    theServerHolds = read;
    theReadsAnswer();
    final p = AppointmentProvider();
    await p.loadAppointments();
    await readsItsPage(p);
    return p;
  }

  /// Lets a read nobody awaits come back.
  Future<void> settled() => Future<void>.delayed(Duration.zero);

  /// The proof was recorded at [at], while the booking was still « en
  /// attente »: what its answer says, however late it comes. Another row
  /// than any held here in everything a proof does not write ([otherwise]).
  ApiResponse<Appointment> theProofsAnswer() =>
      ApiResponse.success(asAWriteAnswers(otherwise(read(proof: 'deposit/x'))));

  /// The list's booking and the page's, as they are now.
  ({Appointment listed, Appointment? open}) held(AppointmentProvider p) =>
      (listed: p.appointments.single, open: p.selectedAppointment);

  group('a proof whose answer comes after something newer', () {
    test('the control: nothing came meanwhile — the answer is taken whole, '
        'and a time the salon had changed shows at once', () async {
      final p = await opened();
      final answer = aSlowProof();
      final sending = p.submitDeposit(appointmentId: 'a1', screenshotKey: 'k');
      answer.complete(
        ApiResponse.success(
          asAWriteAnswers(read(proof: 'deposit/x'), appointmentDate: tomorrow),
        ),
      );
      await sending;

      for (final held in [p.selectedAppointment!, p.appointments.single]) {
        expect(held.appointmentDate, tomorrow);
        expect(held.depositScreenshotUrl, 'deposit/x');
        expect(factsLost(read(), held), isEmpty);
      }
    });

    test('her own move, made and answered while the proof’s answer was out: '
        'the booking stays at its new time — it went back to the old '
        'one', () async {
      final p = await opened();
      final answer = aSlowProof();
      final sending = p.submitDeposit(appointmentId: 'a1', screenshotKey: 'k');

      // The proof is recorded; its answer is slow. She moves the booking.
      when(
        () => service.rescheduleAppointment(
          id: any(named: 'id'),
          newDateTime: any(named: 'newDateTime'),
        ),
      ).thenAnswer(
        (_) async => ApiResponse.success(
          asAWriteAnswers(
            read(proof: 'deposit/x'),
            appointmentDate: thisEvening,
          ),
        ),
      );
      expect(
        await p.rescheduleAppointment(id: 'a1', newDateTime: thisEvening),
        isTrue,
      );
      expect(p.selectedAppointment!.appointmentDate, thisEvening);
      final before = held(p);

      answer.complete(theProofsAnswer());
      expect((await sending).sent, isTrue);

      for (final now in [p.selectedAppointment!, p.appointments.single]) {
        expect(now.appointmentDate, thisEvening);
        expect(now.depositScreenshotUrl, 'deposit/x');
        expect(factsLost(read(), now), isEmpty);
      }
      // Nothing else of the late answer: each place is what it was.
      expect(p.selectedAppointment, before.open);
      expect(p.appointments.single, before.listed);
    });

    test('her own cancellation meanwhile: the booking stays cancelled — it '
        'went back to « en attente », on its page and in the list', () async {
      final p = await opened();
      final answer = aSlowProof();
      final sending = p.submitDeposit(appointmentId: 'a1', screenshotKey: 'k');

      when(
        () => service.cancelAppointment('a1'),
      ).thenAnswer((_) async => ApiResponse.success(null));
      expect(await p.cancelAppointment('a1'), isTrue);
      final before = held(p);
      expect(before.open!.depositScreenshotUrl, isNull, reason: 'the scenario');

      answer.complete(theProofsAnswer());
      await sending;

      for (final now in [p.selectedAppointment!, p.appointments.single]) {
        expect(now.status, AppointmentStatus.cancelled);
        expect(now.depositScreenshotUrl, 'deposit/x');
        expect(factsLost(read(), now), isEmpty);
      }
      // The proof, and nothing else of the late answer.
      expect(
        p.selectedAppointment,
        before.open!.copyWith(depositScreenshotUrl: 'deposit/x'),
      );
      expect(
        p.appointments.single,
        before.listed.copyWith(depositScreenshotUrl: 'deposit/x'),
      );
    });

    test('its page read again meanwhile, after the salon accepted it and '
        'moved it: the page keeps what that read brought', () async {
      final p = await opened();
      final answer = aSlowProof();
      final sending = p.submitDeposit(appointmentId: 'a1', screenshotKey: 'k');

      theServerHolds = () => read(
        time: tomorrow,
        status: AppointmentStatus.confirmed,
        proof: 'deposit/x',
      );
      await readsItsPage(p);
      expect(p.selectedAppointment!.status, AppointmentStatus.confirmed);
      final before = held(p);

      answer.complete(theProofsAnswer());
      await sending;

      final page = p.selectedAppointment!;
      expect(page.status, AppointmentStatus.confirmed);
      expect(page.appointmentDate, tomorrow);
      expect(page.depositScreenshotUrl, 'deposit/x');
      // What that read brought, whole: nothing of the late answer but the
      // proof, which the read had brought already.
      expect(page, before.open);
    });

    test('the list alone read again meanwhile, no page open: the list keeps '
        'what that read brought', () async {
      theServerHolds = read;
      theReadsAnswer();
      final p = AppointmentProvider();
      await p.loadAppointments();
      final answer = aSlowProof();
      final sending = p.submitDeposit(appointmentId: 'a1', screenshotKey: 'k');

      theServerHolds = () =>
          read(status: AppointmentStatus.confirmed, proof: 'deposit/x');
      await p.loadAppointments();
      final before = held(p);

      answer.complete(theProofsAnswer());
      await sending;

      expect(p.appointments.single.status, AppointmentStatus.confirmed);
      expect(p.appointments.single.depositScreenshotUrl, 'deposit/x');
      expect(p.appointments.single, before.listed);
    });

    test('a cancellation nobody answered, read again behind its message: '
        'the booking stays cancelled', () async {
      final p = await opened();
      final answer = aSlowProof();
      final sending = p.submitDeposit(appointmentId: 'a1', screenshotKey: 'k');

      // Recorded by the server, its answer lost: the quiet read brings it.
      when(
        () => service.cancelAppointment('a1'),
      ).thenThrow(const SocketException('no network'));
      theServerHolds = () =>
          read(status: AppointmentStatus.cancelled, proof: 'deposit/x');
      answered = true;
      expect(await p.cancelAppointment('a1'), isFalse);
      await settled();
      answered = false;
      expect(
        p.selectedAppointment!.status,
        AppointmentStatus.cancelled,
        reason: 'the scenario: read again behind the message',
      );

      final before = held(p);

      answer.complete(theProofsAnswer());
      await sending;

      for (final now in [p.selectedAppointment!, p.appointments.single]) {
        expect(now.status, AppointmentStatus.cancelled);
      }
      expect(p.selectedAppointment, before.open);
      expect(p.appointments.single, before.listed);
    });

    test('several bookings in the list: what is remembered is the booking '
        'the write is about, wherever it stands — its answer, on time, is '
        'taken whole, and the others are left alone', () async {
      // Before and after it, so that it is neither first nor last however
      // the list is ordered.
      final earlier = read(
        time: at.subtract(const Duration(days: 1)),
      ).copyWith(id: 'a0');
      final later = read(
        time: at.add(const Duration(days: 5)),
      ).copyWith(id: 'a2');
      when(
        () => service.getUserAppointments(status: any(named: 'status')),
      ).thenAnswer((_) async => ApiResponse.success([earlier, read(), later]));
      final p = AppointmentProvider();
      await p.loadAppointments();
      expect(p.appointments.first.id, isNot('a1'), reason: 'the scenario');
      expect(p.appointments.last.id, isNot('a1'), reason: 'the scenario');

      final answer = aSlowProof();
      final sending = p.submitDeposit(appointmentId: 'a1', screenshotKey: 'k');
      answer.complete(
        ApiResponse.success(
          asAWriteAnswers(read(proof: 'deposit/x'), appointmentDate: tomorrow),
        ),
      );
      await sending;

      final listed = p.appointments.singleWhere((a) => a.id == 'a1');
      expect(listed.appointmentDate, tomorrow);
      expect(listed.depositScreenshotUrl, 'deposit/x');
      expect(factsLost(read(), listed), isEmpty);
      expect(p.appointments.singleWhere((a) => a.id == 'a0'), earlier);
      expect(p.appointments.singleWhere((a) => a.id == 'a2'), later);
    });

    test('each place answers for itself: the page was read again meanwhile, '
        'the list was not — the list takes the answer whole, the page only '
        'the proof', () async {
      final p = await opened();
      final answer = aSlowProof();
      final sending = p.submitDeposit(appointmentId: 'a1', screenshotKey: 'k');

      // The page's read is the older of the two here: it shows the booking
      // before the salon moved it, and the proof's answer after.
      await readsItsPage(p);
      final before = held(p);

      answer.complete(
        ApiResponse.success(
          asAWriteAnswers(
            otherwise(read(proof: 'deposit/x')),
            appointmentDate: tomorrow,
          ),
        ),
      );
      await sending;

      // The list: the answer whole, the specialist and the price it says too.
      expect(p.appointments.single.appointmentDate, tomorrow);
      expect(p.appointments.single.depositScreenshotUrl, 'deposit/x');
      expect(p.appointments.single.artistId, 'artist7');
      expect(p.appointments.single.totalPrice, 77000);
      // The page: what it held, and the proof.
      expect(p.selectedAppointment!.appointmentDate, at);
      expect(
        p.selectedAppointment,
        before.open!.copyWith(depositScreenshotUrl: 'deposit/x'),
      );
    });

    test('its page opened while the answer was out: no page held the booking '
        'when the proof left, so the page that opened since takes the proof '
        'only', () async {
      theServerHolds = read;
      theReadsAnswer();
      final p = AppointmentProvider();
      await p.loadAppointments();
      expect(p.selectedAppointment, isNull, reason: 'the scenario');
      final answer = aSlowProof();
      final sending = p.submitDeposit(appointmentId: 'a1', screenshotKey: 'k');

      // Opened on a read served before the proof was recorded.
      await readsItsPage(p);
      expect(p.selectedAppointment!.depositScreenshotUrl, isNull);
      final before = held(p);

      answer.complete(
        ApiResponse.success(
          asAWriteAnswers(
            otherwise(read(proof: 'deposit/x')),
            appointmentDate: tomorrow,
          ),
        ),
      );
      await sending;

      expect(p.selectedAppointment!.appointmentDate, at);
      expect(
        p.selectedAppointment,
        before.open!.copyWith(depositScreenshotUrl: 'deposit/x'),
      );
      expect(p.appointments.single.appointmentDate, tomorrow);
      expect(p.appointments.single.depositScreenshotUrl, 'deposit/x');
      expect(p.appointments.single.artistId, 'artist7');
    });

    test('…and the other way round: the list was read again, the page was '
        'not', () async {
      final p = await opened();
      final answer = aSlowProof();
      final sending = p.submitDeposit(appointmentId: 'a1', screenshotKey: 'k');

      await p.loadAppointments();
      final before = held(p);

      answer.complete(
        ApiResponse.success(
          asAWriteAnswers(
            otherwise(read(proof: 'deposit/x')),
            appointmentDate: tomorrow,
          ),
        ),
      );
      await sending;

      expect(p.selectedAppointment!.appointmentDate, tomorrow);
      expect(p.selectedAppointment!.depositScreenshotUrl, 'deposit/x');
      expect(p.selectedAppointment!.artistId, 'artist7');
      expect(p.appointments.single.appointmentDate, at);
      expect(
        p.appointments.single,
        before.listed.copyWith(depositScreenshotUrl: 'deposit/x'),
      );
    });
  });

  group('a move whose answer comes after something newer', () {
    /// The move was recorded while the booking was still « en attente ».
    /// Another row than any held here in everything a move does not write,
    /// its proof included.
    ApiResponse<Appointment> theMovesAnswer() => ApiResponse.success(
      asAWriteAnswers(
        otherwise(read(proof: 'deposit/older')),
        appointmentDate: thisEvening,
      ),
    );

    test('her own cancellation meanwhile: the booking stays cancelled, at '
        'the time it was moved to, with its salon', () async {
      final p = await opened();
      final answer = aSlowMove();
      final moving = p.rescheduleAppointment(
        id: 'a1',
        newDateTime: thisEvening,
      );

      when(
        () => service.cancelAppointment('a1'),
      ).thenAnswer((_) async => ApiResponse.success(null));
      expect(await p.cancelAppointment('a1'), isTrue);
      final before = held(p);

      answer.complete(theMovesAnswer());
      expect(await moving, isTrue);

      for (final now in [p.selectedAppointment!, p.appointments.single]) {
        expect(now.status, AppointmentStatus.cancelled);
        expect(now.appointmentDate, thisEvening);
        expect(factsLost(read(), now), isEmpty);
      }
      // The time, and nothing else of the late answer.
      expect(
        p.selectedAppointment,
        before.open!.copyWith(appointmentDate: thisEvening),
      );
      expect(
        p.appointments.single,
        before.listed.copyWith(appointmentDate: thisEvening),
      );
    });

    test('its page read again meanwhile, by a read served before the move '
        'was recorded, after the salon accepted the booking and changed its '
        'number: the page keeps what that read brought, and takes the time '
        'the move asked for', () async {
      final p = await opened();
      final answer = aSlowMove();
      final moving = p.rescheduleAppointment(
        id: 'a1',
        newDateTime: thisEvening,
      );

      // Still at its old time: the server had not recorded the move yet.
      theServerHolds = () =>
          read(status: AppointmentStatus.confirmed, phone: '+2250700000009');
      await readsItsPage(p);
      expect(
        p.selectedAppointment!.appointmentDate,
        at,
        reason: 'the scenario',
      );
      final before = held(p);

      // Recorded after the salon accepted: the row answered is accepted too.
      answer.complete(
        ApiResponse.success(
          asAWriteAnswers(
            otherwise(
              read(status: AppointmentStatus.confirmed, proof: 'deposit/older'),
            ),
            appointmentDate: thisEvening,
          ),
        ),
      );
      await moving;

      final page = p.selectedAppointment!;
      expect(page.appointmentDate, thisEvening);
      expect(page.status, AppointmentStatus.confirmed);
      expect(page.providerPhone, '+2250700000009');
      // What that read brought, and the time: nothing else of the answer.
      expect(page, before.open!.copyWith(appointmentDate: thisEvening));
      // The list heard nothing since the move left: the answer whole, with
      // the number it held.
      expect(p.appointments.single.appointmentDate, thisEvening);
      expect(p.appointments.single.status, AppointmentStatus.confirmed);
      expect(p.appointments.single.providerPhone, '+2250700000002');
      expect(p.appointments.single.totalPrice, 77000);
    });

    test('the control: nothing came meanwhile — the answer is taken whole, '
        'and a proof the server holds shows with it', () async {
      final p = await opened();
      final answer = aSlowMove();
      final moving = p.rescheduleAppointment(
        id: 'a1',
        newDateTime: thisEvening,
      );
      answer.complete(
        ApiResponse.success(
          asAWriteAnswers(
            read(proof: 'deposit/x'),
            appointmentDate: thisEvening,
          ),
        ),
      );
      await moving;

      for (final held in [p.selectedAppointment!, p.appointments.single]) {
        expect(held.appointmentDate, thisEvening);
        expect(held.depositScreenshotUrl, 'deposit/x');
        expect(factsLost(read(), held), isEmpty);
      }
    });
  });
}
