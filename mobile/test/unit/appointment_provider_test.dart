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

class _MockAppointmentService extends Mock
    implements AppointmentServiceInterface {}

void main() {
  late _MockAppointmentService appointments;

  setUpAll(() {
    appointments = _MockAppointmentService();
    serviceLocator.appointmentService = appointments;
    registerFallbackValue(<String>[]);
    registerFallbackValue(DateTime(2024));
  });

  setUp(() => reset(appointments));

  Appointment confirmed() => Appointment(
    id: 'a1',
    userId: 'u1',
    providerId: SalonId('p1'),
    serviceIds: const ['s1'],
    appointmentDate: DateTime(2024, 6, 24, 10),
    status: AppointmentStatus.confirmed,
    totalPrice: 20000,
    depositAmount: 6000,
    balanceDue: 14000,
    createdAt: DateTime(2024),
  );

  group('getAvailableTimeSlots distinguishes "closed" from "broken"', () {
    // **The block that renders this had three states, not four.** The provider
    // swallowed every failure into `return []`, so « Aucun créneau disponible »
    // was the sentence for a fully-booked Saturday AND for a dead network. On a
    // screen someone opens to move an appointment, that is the wrong sentence:
    // it says "the salon has no room" when the truth is "we could not ask".
    //
    // The layer below already knows — `ApiResponse` carries `error` and `code`.
    // Only the provider was throwing it away.

    test('a failure surfaces the error instead of an empty day', () async {
      when(
        () => appointments.getAvailableTimeSlots(
          providerId: any(named: 'providerId'),
          date: any(named: 'date'),
          serviceIds: any(named: 'serviceIds'),
          artistId: any(named: 'artistId'),
          durationMinutes: any(named: 'durationMinutes'),
        ),
      ).thenAnswer(
        (_) async => ApiResponse<List<DateTime>>.error('Hors ligne'),
      );

      final res = await AppointmentProvider().getAvailableTimeSlots(
        providerId: SalonId('p1'),
        date: DateTime(2026, 3, 11),
      );

      expect(res.slots, isEmpty);
      expect(
        res.error,
        'Hors ligne',
        reason:
            'without this the caller cannot tell a closed salon from a failed '
            'request, and both render the same reassuring lie',
      );
    });

    test('a real empty day is empty WITHOUT an error', () async {
      when(
        () => appointments.getAvailableTimeSlots(
          providerId: any(named: 'providerId'),
          date: any(named: 'date'),
          serviceIds: any(named: 'serviceIds'),
          artistId: any(named: 'artistId'),
          durationMinutes: any(named: 'durationMinutes'),
        ),
      ).thenAnswer((_) async => ApiResponse<List<DateTime>>.success(const []));

      final res = await AppointmentProvider().getAvailableTimeSlots(
        providerId: SalonId('p1'),
        date: DateTime(2026, 3, 11),
      );

      expect(res.slots, isEmpty);
      expect(
        res.error,
        isNull,
        reason:
            'the other direction: a genuinely full day must NOT be reported as '
            'an error, or the fix trades one wrong sentence for another',
      );
    });
  });

  test(
    'bookAppointment stores the returned booking + threads the deposit',
    () async {
      when(
        () => appointments.bookAppointment(
          providerId: any(named: 'providerId'),
          serviceIds: any(named: 'serviceIds'),
          appointmentDateTime: any(named: 'appointmentDateTime'),
          artistId: any(named: 'artistId'),
          notes: any(named: 'notes'),
          depositAmount: any(named: 'depositAmount'),
          depositScreenshotUrl: any(named: 'depositScreenshotUrl'),
          idempotencyKey: any(named: 'idempotencyKey'),
        ),
      ).thenAnswer((_) async => ApiResponse.success(confirmed()));

      final provider = AppointmentProvider();
      final booked = await provider.bookAppointment(
        providerId: SalonId('p1'),
        serviceIds: const ['s1'],
        appointmentDateTime: DateTime(2024, 6, 24, 10),
        depositAmount: 6000,
        depositScreenshotUrl: 'asset:proof.png',
      );

      // The booking itself: « Confirmer » reads its id and its deposit
      // (docs/design/client-book-then-deposit.md §5).
      expect(booked, confirmed());
      expect(provider.appointments, [booked]);
      verify(
        () => appointments.bookAppointment(
          providerId: SalonId('p1'),
          serviceIds: const ['s1'],
          appointmentDateTime: DateTime(2024, 6, 24, 10),
          artistId: null,
          notes: null,
          depositAmount: 6000,
          depositScreenshotUrl: 'asset:proof.png',
          // One per submission (docs/design/write-idempotency.md §4).
          idempotencyKey: any(named: 'idempotencyKey', that: isNotNull),
        ),
      ).called(1);
    },
  );

  // « Confirmer » opens the deposit sheet on what this returns: a refusal
  // must not look like a booking (client-book-then-deposit.md §2).
  test(
    'a refused booking returns no booking, and keeps its sentence',
    () async {
      when(
        () => appointments.bookAppointment(
          providerId: any(named: 'providerId'),
          serviceIds: any(named: 'serviceIds'),
          appointmentDateTime: any(named: 'appointmentDateTime'),
          artistId: any(named: 'artistId'),
          notes: any(named: 'notes'),
          depositAmount: any(named: 'depositAmount'),
          depositScreenshotUrl: any(named: 'depositScreenshotUrl'),
          idempotencyKey: any(named: 'idempotencyKey'),
        ),
      ).thenAnswer(
        (_) async => ApiResponse.error(
          'Ce créneau n’est plus disponible. Choisissez un autre horaire.',
          code: 'slot_unavailable',
        ),
      );

      final provider = AppointmentProvider();
      final booked = await provider.bookAppointment(
        providerId: SalonId('p1'),
        serviceIds: const ['s1'],
        appointmentDateTime: DateTime(2024, 6, 24, 10),
        depositAmount: 6000,
      );

      expect(booked, isNull);
      expect(provider.appointments, isEmpty);
      expect(provider.errorCode, 'slot_unavailable');
      expect(provider.error, startsWith('Ce créneau n’est plus disponible'));
    },
  );

  test(
    'rescheduleAppointment moves the stored appointment on success',
    () async {
      when(
        () => appointments.getUserAppointments(status: any(named: 'status')),
      ).thenAnswer((_) async => ApiResponse.success([confirmed()]));
      final newDate = DateTime(2024, 6, 25, 14);
      when(
        () => appointments.rescheduleAppointment(
          id: any(named: 'id'),
          newDateTime: any(named: 'newDateTime'),
        ),
      ).thenAnswer(
        (_) async =>
            ApiResponse.success(confirmed().copyWith(appointmentDate: newDate)),
      );

      final provider = AppointmentProvider();
      await provider.loadAppointments();
      final ok = await provider.rescheduleAppointment(
        id: 'a1',
        newDateTime: newDate,
      );

      expect(ok, isTrue);
      expect(provider.appointments.single.appointmentDate, newDate);
    },
  );

  test(
    'rescheduleAppointment keeps the date and surfaces the error on failure',
    () async {
      when(
        () => appointments.getUserAppointments(status: any(named: 'status')),
      ).thenAnswer((_) async => ApiResponse.success([confirmed()]));
      when(
        () => appointments.rescheduleAppointment(
          id: any(named: 'id'),
          newDateTime: any(named: 'newDateTime'),
        ),
      ).thenAnswer((_) async => ApiResponse.error('boom'));

      final provider = AppointmentProvider();
      await provider.loadAppointments();
      final ok = await provider.rescheduleAppointment(
        id: 'a1',
        newDateTime: DateTime(2024, 6, 25, 14),
      );

      expect(ok, isFalse);
      expect(
        provider.appointments.single.appointmentDate,
        DateTime(2024, 6, 24, 10),
      );
      expect(provider.error, 'boom');
    },
  );

  test(
    'the three tabs follow the client rule (consumer-app-truth.md §2.7)',
    () async {
      final past = confirmed(); // 2024 → elapsed
      final cancelled = confirmed().copyWith(
        id: 'a2',
        status: AppointmentStatus.cancelled,
      );
      final future = confirmed().copyWith(
        id: 'a3',
        appointmentDate: DateTime.now().add(const Duration(days: 7)),
      );
      when(
        () => appointments.getUserAppointments(status: any(named: 'status')),
      ).thenAnswer((_) async => ApiResponse.success([past, cancelled, future]));

      final provider = AppointmentProvider();
      await provider.loadAppointments();

      expect(provider.pastAppointments.map((a) => a.id), ['a1']);
      expect(provider.upcomingAppointments.map((a) => a.id), ['a3']);
      expect(provider.cancelledAppointments.map((a) => a.id), ['a2']);
    },
  );

  test(
    'submitDeposit refreshes the stored appointment with the screenshot',
    () async {
      final pending = confirmed().copyWith(status: AppointmentStatus.pending);
      when(
        () => appointments.getUserAppointments(status: any(named: 'status')),
      ).thenAnswer((_) async => ApiResponse.success([pending]));
      when(
        () => appointments.submitDeposit(
          appointmentId: any(named: 'appointmentId'),
          screenshotKey: any(named: 'screenshotKey'),
        ),
      ).thenAnswer(
        (_) async => ApiResponse.success(
          pending.copyWith(depositScreenshotUrl: 'deposit/u1/x.jpg'),
        ),
      );

      final provider = AppointmentProvider();
      await provider.loadAppointments();
      final ended = await provider.submitDeposit(
        appointmentId: 'a1',
        screenshotKey: 'deposit/u1/x.jpg',
      );

      expect(ended.sent, isTrue);
      expect(
        provider.appointments.single.depositScreenshotUrl,
        'deposit/u1/x.jpg',
      );
    },
  );

  // The detail page reads the selection, and may be on another booking by the
  // time the server answers (consumer-account-scope.md §12.3).
  test('a cancelled booking is cancelled on its own page, and on no '
      'other', () async {
    when(
      () => appointments.cancelAppointment(any()),
    ).thenAnswer((_) async => ApiResponse.success(null));
    when(
      () => appointments.getAppointmentById('a1'),
    ).thenAnswer((_) async => ApiResponse.success(confirmed()));
    final provider = AppointmentProvider();
    await provider.loadAppointmentById('a1');
    // The store reads a booking again behind an accepted cancellation
    // (booking-reads-and-answers.md §3). Here that read reaches nobody: what
    // is held is what the ANSWER gives. Answered « confirmé », as this double
    // did, it said what no server holds after a cancellation, and this test
    // passed only because it looked before that answer was laid.
    when(
      () => appointments.getAppointmentById(any()),
    ).thenThrow(const SocketException('no network'));

    await provider.cancelAppointment('another');
    await pumpEventQueue();
    expect(provider.selectedAppointment?.status, AppointmentStatus.confirmed);

    await provider.cancelAppointment('a1');
    await pumpEventQueue();
    expect(provider.selectedAppointment?.status, AppointmentStatus.cancelled);
  });

  // docs/design/network-time-limits.md §4.2: the server may have cancelled or
  // moved it and lost only the answer. The page reads the booking again behind
  // the message, so what it shows is true.
  group('a cancellation or a move that got no answer', () {
    Future<AppointmentProvider> opened() async {
      when(
        () => appointments.getAppointmentById('a1'),
      ).thenAnswer((_) async => ApiResponse.success(confirmed()));
      final provider = AppointmentProvider();
      await provider.loadAppointmentById('a1');
      return provider;
    }

    void unanswered() {
      when(() => appointments.cancelAppointment(any())).thenAnswer(
        (_) async => ApiResponse.error('Peut-être', code: 'network'),
      );
      when(
        () => appointments.rescheduleAppointment(
          id: any(named: 'id'),
          newDateTime: any(named: 'newDateTime'),
        ),
      ).thenAnswer((_) async => ApiResponse.error('Peut-être'));
    }

    test('it had been cancelled: the page says so', () async {
      final provider = await opened();
      unanswered();
      when(() => appointments.getAppointmentById('a1')).thenAnswer(
        (_) async => ApiResponse.success(
          confirmed().copyWith(status: AppointmentStatus.cancelled),
        ),
      );
      expect(await provider.cancelAppointment('a1'), isFalse);
      await pumpEventQueue();
      expect(provider.selectedAppointment?.status, AppointmentStatus.cancelled);
      expect(provider.error, 'Peut-être', reason: 'the message stays');
      expect(provider.isLoading, isFalse);
    });

    test('it had been moved: the page has the new hour', () async {
      final provider = await opened();
      unanswered();
      final moved = DateTime(2024, 6, 25, 11);
      when(() => appointments.getAppointmentById('a1')).thenAnswer(
        (_) async =>
            ApiResponse.success(confirmed().copyWith(appointmentDate: moved)),
      );
      await provider.rescheduleAppointment(id: 'a1', newDateTime: moved);
      await pumpEventQueue();
      expect(provider.selectedAppointment?.appointmentDate, moved);
    });

    test('that read fails: the booking stays as it was', () async {
      final provider = await opened();
      unanswered();
      when(
        () => appointments.getAppointmentById('a1'),
      ).thenAnswer((_) async => ApiResponse.error('Hors ligne'));
      await provider.cancelAppointment('a1');
      await pumpEventQueue();
      expect(provider.selectedAppointment?.status, AppointmentStatus.confirmed);
      expect(provider.error, 'Peut-être');
    });

    // Three things outdate a quiet read that is still out: each leaves the
    // page with something newer than what that read was asked for.
    final moved = DateTime(2024, 6, 25, 11);
    //
    // `status` and `date` are what the page must hold once the act is done.
    // After a write that works, the store reads the booking again
    // (booking-reads-and-answers.md §3): here that read reaches nobody
    // (`aWrite`), so that what is held comes from the write's ANSWER.
    // Answered with the finished booking, it repainted a page the answer had
    // not marked, and these passed with the answer not taken.
    //
    // These three bring the late read back AFTER the act is answered. What
    // drops it then is the turn moved by the act's own read; the turn moved
    // when a write LEAVES shows only while that write is out, and
    // `booking_reads_and_answers_test.dart` holds that.
    for (final (what, act, status, date, aWrite) in [
      (
        'a second « Annuler » that works',
        (AppointmentProvider p) => p.cancelAppointment('a1'),
        AppointmentStatus.cancelled,
        DateTime(2024, 6, 24, 10),
        true,
      ),
      (
        'a second « Reporter » that works',
        (AppointmentProvider p) =>
            p.rescheduleAppointment(id: 'a1', newDateTime: moved),
        AppointmentStatus.confirmed,
        moved,
        true,
      ),
      (
        'the page read again',
        (AppointmentProvider p) => p.loadAppointmentById('a1'),
        AppointmentStatus.completed,
        DateTime(2024, 6, 24, 10),
        false,
      ),
    ]) {
      test('$what is not undone by the first press’s late read', () async {
        final provider = await opened();
        unanswered();
        final late = Completer<ApiResponse<Appointment>>();
        when(
          () => appointments.getAppointmentById('a1'),
        ).thenAnswer((_) => late.future);
        await provider.cancelAppointment('a1');

        when(
          () => appointments.cancelAppointment(any()),
        ).thenAnswer((_) async => ApiResponse.success(null));
        when(
          () => appointments.rescheduleAppointment(
            id: any(named: 'id'),
            newDateTime: any(named: 'newDateTime'),
          ),
        ).thenAnswer(
          (_) async =>
              ApiResponse.success(confirmed().copyWith(appointmentDate: moved)),
        );
        when(() => appointments.getAppointmentById('a1')).thenAnswer((_) async {
          if (aWrite) throw const SocketException('no network');
          return ApiResponse.success(
            confirmed().copyWith(status: status, appointmentDate: date),
          );
        });
        await act(provider);
        await pumpEventQueue();
        expect(
          provider.selectedAppointment?.status,
          status,
          reason: 'scenario',
        );
        expect(
          provider.selectedAppointment?.appointmentDate,
          date,
          reason: 'scenario',
        );

        late.complete(ApiResponse.success(confirmed())); // the old answer
        await pumpEventQueue();
        expect(provider.selectedAppointment?.status, status);
        expect(provider.selectedAppointment?.appointmentDate, date);
      });
    }

    test('« Mes rendez-vous » under the page learns it too', () async {
      final provider = await opened();
      when(
        () => appointments.getUserAppointments(status: any(named: 'status')),
      ).thenAnswer((_) async => ApiResponse.success([confirmed()]));
      await provider.loadAppointments();
      unanswered();
      when(() => appointments.getAppointmentById('a1')).thenAnswer(
        (_) async => ApiResponse.success(
          confirmed().copyWith(status: AppointmentStatus.cancelled),
        ),
      );
      await provider.cancelAppointment('a1');
      await pumpEventQueue();
      expect(provider.appointments.single.status, AppointmentStatus.cancelled);
    });
  });
}
