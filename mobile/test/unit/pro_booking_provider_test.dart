import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:myweli/core/access/pro_access_guard.dart';
import 'package:myweli/core/access/pro_salon_scope.dart';
import 'package:myweli/core/constants/failure_messages.dart';
import 'package:myweli/core/di/dependency_injection.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/models/api_response.dart';
import 'package:myweli/models/appointment.dart';
import 'package:myweli/providers/pro_appointment_provider.dart';
import 'package:myweli/providers/pro_booking_provider.dart';
import 'package:myweli/providers/pro_journal_provider.dart';
import 'package:myweli/services/interfaces/pro_service_interface.dart';

class _Pro extends Mock implements ProServiceInterface {}

/// The state behind « Détails » in MyWeli Pro: one booking, read for itself
/// (docs/design/client-phone-for-salon.md §3.5).
void main() {
  final service = _Pro();
  const contact = ClientContact(phone: '+2250700000101', verified: false);

  Appointment row({AppointmentStatus status = AppointmentStatus.pending}) =>
      Appointment(
        id: 'b1',
        userId: 'u1',
        providerId: const SalonId('p1'),
        serviceIds: const ['s1'],
        appointmentDate: DateTime.utc(2026, 12, 4, 10),
        status: status,
        totalPrice: 15000,
        clientDisplayName: 'Awa',
        createdAt: DateTime.utc(2026, 12),
      );

  setUpAll(() {
    registerFallbackValue(const SalonId(''));
    serviceLocator.proService = service;
  });
  var probes = 0;
  setUp(() {
    reset(service);
    ProSalonScope.clear();
    probes = 0;
    ProAccessGuard.onForbidden = () async => probes++;
  });
  tearDown(() => ProAccessGuard.onForbidden = null);

  void answer(ApiResponse<Appointment> r) =>
      when(() => service.getAppointment('b1')).thenAnswer((_) async => r);

  test('a known row shows before the answer; the answer brings the number and '
      'whatever changed', () async {
    final held = Completer<ApiResponse<Appointment>>();
    when(() => service.getAppointment('b1')).thenAnswer((_) => held.future);
    final p = ProBookingProvider('b1', known: row());
    expect((p.booking, p.read), (row(), ProBookingRead.loading));
    final loading = p.load();
    expect(p.booking, row());
    held.complete(
      ApiResponse.success(
        row(
          status: AppointmentStatus.confirmed,
        ).copyWith(clientContact: contact),
      ),
    );
    await loading;
    expect(p.read, ProBookingRead.done);
    expect(p.booking!.clientContact, contact);
    expect(p.booking!.status, AppointmentStatus.confirmed);
    verifyNever(
      () => service.getProviderAppointments(
        any(),
        status: any(named: 'status'),
        startDate: any(named: 'startDate'),
        endDate: any(named: 'endDate'),
      ),
    );
  });

  test('a failure keeps the known row, says why, and « Réessayer » reads '
      'again', () async {
    for (final (failure, said) in [
      (
        ApiResponse<Appointment>.error(kNoConnectionMessage, code: 'network'),
        kNoConnectionMessage,
      ),
      (
        ApiResponse<Appointment>.error(
          kGenericErrorMessage,
          code: 'unreadable',
        ),
        kGenericErrorMessage,
      ),
    ]) {
      final p = ProBookingProvider('b1', known: row());
      answer(failure);
      await p.load();
      expect((p.read, p.error), (ProBookingRead.failed, said));
      expect(p.booking, row());
      answer(ApiResponse.success(row().copyWith(clientContact: contact)));
      await p.load();
      expect((p.read, p.error), (ProBookingRead.done, null));
      expect(p.booking!.clientContact, contact);
    }
    expect(probes, 0);
  });

  test('a call that throws is a failure, not a crash', () async {
    when(() => service.getAppointment('b1')).thenThrow(StateError('x'));
    final p = ProBookingProvider('b1');
    await p.load();
    expect((p.read, p.error), (ProBookingRead.failed, kGenericErrorMessage));
  });

  test('refused or unknown: nothing of the booking is left, known or not; a '
      'refusal has the membership checked', () async {
    for (final (code, probed) in [('not_found', 0), ('forbidden', 1)]) {
      probes = 0;
      answer(ApiResponse.error('x', code: code));
      final p = ProBookingProvider('b1', known: row());
      await p.load();
      expect((p.read, p.booking), (ProBookingRead.gone, null), reason: code);
      expect(probes, probed, reason: code);
    }
  });

  test('only the newest read is applied', () async {
    final first = Completer<ApiResponse<Appointment>>();
    final answers = [
      first.future,
      Future.value(ApiResponse.success(row().copyWith(clientContact: contact))),
    ];
    when(
      () => service.getAppointment('b1'),
    ).thenAnswer((_) => answers.removeAt(0));
    final p = ProBookingProvider('b1');
    final old = p.load();
    expect(await p.load(), isTrue);
    first.complete(ApiResponse.error(kNoConnectionMessage, code: 'network'));
    expect(await old, isFalse, reason: 'not the answer shown');
    expect(p.read, ProBookingRead.done);
    expect(p.booking!.clientContact, contact);
  });

  // « Client arrivé » pressed while the number is still on its way.
  test(
    'a change heard while the read is out is laid over its answer, which may '
    'be older; the next read’s own answer stands',
    () async {
      final at = DateTime.utc(2026, 12, 4, 9, 55);
      for (final known in [row(status: AppointmentStatus.confirmed), null]) {
        final held = Completer<ApiResponse<Appointment>>();
        when(() => service.getAppointment('b1')).thenAnswer((_) => held.future);
        final p = ProSalonScope.track(ProBookingProvider('b1', known: known));
        final loading = p.load();
        ProSalonScope.bookingChanged(
          BookingChange(
            appointmentId: 'b1',
            providerId: const SalonId('p1'),
            kind: BookingChangeKind.arrived,
            arrivedAt: at,
          ),
        );
        final older = row(
          status: AppointmentStatus.confirmed,
        ).copyWith(clientContact: contact);
        held.complete(ApiResponse.success(older));
        expect(await loading, isTrue);
        expect(p.booking, older.copyWith(arrivedAt: at));

        answer(ApiResponse.success(older));
        await p.load();
        expect(p.booking, older, reason: 'undone since, by someone else');
      }
    },
  );

  test('« Réessayer » on another salon’s booking: the page waits while the app '
      'changes salon', () async {
    final p = ProBookingProvider('b1')..failedBefore(kNoConnectionMessage);
    var told = 0;
    p.addListener(() => told++);
    p.changingSalon();
    expect((p.read, p.error, told), (ProBookingRead.loading, null, 1));
  });

  test('another salon or another person: the booking leaves at once, and an '
      'answer on its way lands on nothing', () async {
    final held = Completer<ApiResponse<Appointment>>();
    when(() => service.getAppointment('b1')).thenAnswer((_) => held.future);
    final p = ProSalonScope.track(ProBookingProvider('b1', known: row()));
    final loading = p.load();
    ProSalonScope.resetAll();
    expect((p.read, p.booking), (ProBookingRead.gone, null));
    held.complete(ApiResponse.success(row().copyWith(clientContact: contact)));
    await loading;
    expect((p.read, p.booking), (ProBookingRead.gone, null));
  });

  test(
    'once its page is gone it holds no number, and nothing reaches it',
    () async {
      final held = Completer<ApiResponse<Appointment>>();
      when(() => service.getAppointment('b1')).thenAnswer((_) => held.future);
      final p = ProSalonScope.track(ProBookingProvider('b1', known: row()));
      final loading = p.load();
      p.dispose();
      held.complete(
        ApiResponse.success(row().copyWith(clientContact: contact)),
      );
      await loading;
      expect(p.booking, isNull);
      ProSalonScope.bookingChanged(
        const BookingChange(
          appointmentId: 'b1',
          providerId: SalonId('p1'),
          kind: BookingChangeKind.accepted,
        ),
      );
      ProSalonScope.resetAll();
      expect(p.booking, isNull);
    },
  );

  test('a change to this booking shows, with the number kept; another’s does '
      'not', () async {
    answer(ApiResponse.success(row().copyWith(clientContact: contact)));
    final p = ProSalonScope.track(ProBookingProvider('b1'));
    await p.load();
    void change(String id, BookingChangeKind kind) =>
        ProSalonScope.bookingChanged(
          BookingChange(
            appointmentId: id,
            providerId: const SalonId('p1'),
            kind: kind,
          ),
        );
    change('b2', BookingChangeKind.rejected);
    expect(p.booking!.status, AppointmentStatus.pending);
    change('b1', BookingChangeKind.accepted);
    expect(p.booking!.status, AppointmentStatus.confirmed);
    expect(p.booking!.clientContact, contact);
  });

  // « Détails » opened from a notification: neither the list nor « Ma journée »
  // has loaded, so only the page knows the booking's salon — and the list, the
  // day, « Accueil » and the client card find their own by it.
  group('a page opened cold still tells the others', () {
    late List<BookingChange> heard;
    // Held here: the scope keeps its stores weakly.
    late _Ear ear;
    setUp(() {
      heard = [];
      ear = ProSalonScope.track(_Ear(heard));
    });
    tearDown(() => expect(ProSalonScope.isTracked(ear), isTrue));

    final known = Appointment(
      id: 'b1',
      userId: 'manual',
      providerId: const SalonId('p1'),
      serviceIds: const ['s1'],
      appointmentDate: DateTime.utc(2026, 12, 4, 10),
      status: AppointmentStatus.pending,
      totalPrice: 15000,
      clientPhone: '+2250700000202',
      createdAt: DateTime.utc(2026, 12),
    );
    final ok = ApiResponse.success(true);

    for (final (name, kind, act) in [
      (
        'Accepter',
        BookingChangeKind.accepted,
        (ProAppointmentProvider p) => p.acceptAppointment('b1', known: known),
      ),
      (
        'Rejeter',
        BookingChangeKind.rejected,
        (ProAppointmentProvider p) =>
            p.rejectAppointment('b1', null, known: known),
      ),
      (
        'Marquer comme terminé',
        BookingChangeKind.completed,
        (ProAppointmentProvider p) => p.markComplete('b1', known: known),
      ),
      (
        'Marquer comme absent',
        BookingChangeKind.noShow,
        (ProAppointmentProvider p) => p.markNoShow('b1', known: known),
      ),
    ]) {
      test(name, () async {
        when(() => service.acceptAppointment('b1')).thenAnswer((_) async => ok);
        when(
          () => service.rejectAppointment('b1', null),
        ).thenAnswer((_) async => ok);
        when(
          () => service.markAppointmentComplete('b1'),
        ).thenAnswer((_) async => ok);
        when(() => service.markNoShow('b1')).thenAnswer((_) async => ok);
        expect(await act(ProAppointmentProvider()), isTrue);
        final change = heard.single;
        expect((change.kind, change.providerId), (kind, const SalonId('p1')));
        expect(change.clientPhone, '+2250700000202');
      });
    }

    test('Client arrivé', () async {
      when(() => service.markArrived('b1')).thenAnswer((_) async => ok);
      final journal = ProJournalProvider();
      expect(await journal.arrive('b1', salonId: const SalonId('p1')), isTrue);
      expect(
        (heard.single.kind, heard.single.providerId),
        (BookingChangeKind.arrived, const SalonId('p1')),
      );
    });
  });
}

class _Ear implements HearsBookingChanges {
  _Ear(this.heard);
  final List<BookingChange> heard;
  @override
  void bookingChanged(BookingChange change) => heard.add(change);
  @override
  void resetForSalonSwitch() {}
}
