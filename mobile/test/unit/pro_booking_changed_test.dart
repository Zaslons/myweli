import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myweli/core/access/pro_salon_scope.dart';
import 'package:myweli/core/di/dependency_injection.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/core/utils/salon_time.dart';
import 'package:myweli/models/api_response.dart';
import 'package:myweli/models/appointment.dart';
import 'package:myweli/models/journal_day.dart';
import 'package:myweli/providers/pro_appointment_provider.dart';
import 'package:myweli/providers/pro_journal_provider.dart';
import 'package:myweli/services/mock/mock_pro_service.dart';

/// docs/design/app-pro-home-journal-fresh.md §2.1 (owner decision 8: every
/// screen that shows the booking, at once) — a booking whose status or time
/// changes is announced ONCE, after the server's success, and every store that
/// shows the salon's bookings applies it, then reloads quietly.
class _Server extends MockProService {
  final List<Appointment> bookings = [];
  int journalCalls = 0;
  int listCalls = 0;

  /// While set, journal answers wait for it.
  Completer<void>? journalGate;

  /// While set, list answers wait for it.
  Completer<void>? listGate;
  bool listFails = false;

  /// null = answers; 'error' = refusal; 'throw' = no answer at all.
  String? journalFailure;

  /// When set, every status write is refused.
  bool refuseWrites = false;

  /// While set, writes wait for it.
  Completer<void>? writeGate;

  void reset() {
    bookings.clear();
    journalCalls = 0;
    listCalls = 0;
    journalGate = null;
    listGate = null;
    listFails = false;
    journalFailure = null;
    refuseWrites = false;
    writeGate = null;
  }

  @override
  Future<ApiResponse<JournalDay>> getJournalDay(
    SalonId providerId,
    DateTime date,
  ) async {
    journalCalls++;
    final failure = journalFailure;
    final key = salonDayKey(date);
    final snapshot = [
      for (final a in bookings)
        if (a.providerId == providerId && salonDayKey(a.appointmentDate) == key)
          a,
    ];
    final gate = journalGate;
    if (gate != null) await gate.future;
    if (failure == 'throw') throw Exception('SocketException');
    if (failure == 'error') return ApiResponse.error('Erreur réseau.');
    return ApiResponse.success(
      JournalDay(date: key, artists: const [], appointments: snapshot),
    );
  }

  @override
  Future<ApiResponse<List<Appointment>>> getProviderAppointments(
    SalonId providerId, {
    AppointmentStatus? status,
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    listCalls++;
    await listGate?.future;
    if (listFails) return ApiResponse.error('Erreur réseau.');
    return ApiResponse.success([
      for (final a in bookings)
        if (a.providerId == providerId &&
            (status == null || a.status == status))
          a,
    ]);
  }

  Future<ApiResponse<bool>> _write(
    String id,
    Appointment Function(Appointment) f,
  ) async {
    await writeGate?.future;
    if (refuseWrites) {
      return ApiResponse.error('Refusé', code: 'invalid_transition');
    }
    final i = bookings.indexWhere((a) => a.id == id);
    if (i == -1) return ApiResponse.error('Introuvable', code: 'not_found');
    bookings[i] = f(bookings[i]);
    return ApiResponse.success(true);
  }

  @override
  Future<ApiResponse<bool>> acceptAppointment(String appointmentId) => _write(
    appointmentId,
    (a) => a.copyWith(status: AppointmentStatus.confirmed),
  );

  @override
  Future<ApiResponse<bool>> rejectAppointment(
    String appointmentId,
    String? reason,
  ) => _write(
    appointmentId,
    (a) => a.copyWith(status: AppointmentStatus.cancelled),
  );

  @override
  Future<ApiResponse<bool>> markAppointmentComplete(String appointmentId) =>
      _write(
        appointmentId,
        (a) => a.copyWith(status: AppointmentStatus.completed),
      );

  @override
  Future<ApiResponse<bool>> markNoShow(String appointmentId) => _write(
    appointmentId,
    (a) => a.copyWith(status: AppointmentStatus.noShow),
  );

  @override
  Future<ApiResponse<bool>> markArrived(String appointmentId) => _write(
    appointmentId,
    (a) => a.copyWith(arrivedAt: DateTime.utc(2026, 7, 13, 9, 55)),
  );

  @override
  Future<ApiResponse<bool>> rescheduleAppointment(
    String appointmentId,
    DateTime newDateTime,
  ) => _write(appointmentId, (a) => a.copyWith(appointmentDate: newDateTime));
}

/// A store that only records what it hears.
class _Ear extends ChangeNotifier implements HearsBookingChanges {
  final heard = <BookingChange>[];
  bool explode = false;

  @override
  void bookingChanged(BookingChange change) {
    if (explode) throw StateError('boom');
    heard.add(change);
  }

  @override
  void resetForSalonSwitch() {}
}

/// A store that keeps a salon's state but shows no bookings.
class _Deaf extends ChangeNotifier implements SalonScoped {
  @override
  void resetForSalonSwitch() {}
}

void main() {
  final server = _Server();

  setUpAll(() {
    serviceLocator.proService = server; // late final — one fake for the file
  });
  setUp(() {
    server.reset();
    ProSalonScope.clear();
  });

  Appointment appt({
    required String id,
    String time = '10:00',
    int day = 13,
    String status = 'pending',
    SalonId providerId = const SalonId('p1'),
    String? phone,
  }) => Appointment(
    id: id,
    userId: 'u-$id',
    providerId: providerId,
    serviceIds: const ['s1'],
    appointmentDate: DateTime.parse('2026-07-${day}T$time:00.000Z'),
    status: AppointmentStatus.values.byName(status),
    totalPrice: 10000,
    clientPhone: phone,
    createdAt: DateTime.utc(2026, 7, 1),
  );

  BookingChange change(
    String id,
    BookingChangeKind kind, {
    SalonId providerId = const SalonId('p1'),
    DateTime? newDate,
    DateTime? arrivedAt,
  }) => BookingChange(
    appointmentId: id,
    providerId: providerId,
    kind: kind,
    newDate: newDate,
    arrivedAt: arrivedAt,
  );

  group('ProSalonScope.bookingChanged — one announcement', () {
    test(
      'every store that hears booking changes is told; the others are not',
      () {
        final a = ProSalonScope.track(_Ear());
        final b = ProSalonScope.track(_Ear());
        ProSalonScope.track(_Deaf());
        ProSalonScope.bookingChanged(change('a1', BookingChangeKind.accepted));
        expect(a.heard.single.appointmentId, 'a1');
        expect(b.heard.single.kind, BookingChangeKind.accepted);
      },
    );

    test('the store that made the change is not told again (`except`)', () {
      final maker = ProSalonScope.track(_Ear());
      final other = ProSalonScope.track(_Ear());
      ProSalonScope.bookingChanged(
        change('a1', BookingChangeKind.completed),
        except: maker,
      );
      expect(maker.heard, isEmpty);
      expect(other.heard, hasLength(1));
    });

    test(
      'a store that throws is skipped — the next one still hears, nothing escapes',
      () {
        ProSalonScope.track(_Ear()..explode = true);
        final after = ProSalonScope.track(_Ear());
        expect(
          () => ProSalonScope.bookingChanged(
            change('a1', BookingChangeKind.noShow),
          ),
          returnsNormally,
        );
        expect(after.heard, hasLength(1));
      },
    );
  });

  group('« Ma journée » hears a change', () {
    Future<ProJournalProvider> openDay(List<Appointment> rows) async {
      server.bookings.addAll(rows);
      final p = ProJournalProvider();
      addTearDown(p.dispose);
      await p.load(SalonId('p1'), date: DateTime.utc(2026, 7, 13));
      return p;
    }

    Appointment row(ProJournalProvider p, String id) =>
        p.day!.appointments.firstWhere((a) => a.id == id);

    test(
      'accepted: the row says confirmed AT ONCE, before the reload answers',
      () async {
        final p = await openDay([appt(id: 'a1')]);
        final before = server.journalCalls;
        server.journalGate = Completer<void>();
        // The server already holds the new state (the write succeeded).
        server.bookings[0] = server.bookings[0].copyWith(
          status: AppointmentStatus.confirmed,
        );
        p.bookingChanged(change('a1', BookingChangeKind.accepted));
        expect(row(p, 'a1').status, AppointmentStatus.confirmed);
        expect(p.isLoading, isFalse, reason: 'no loader');
        expect(
          server.journalCalls,
          before + 1,
          reason: 'a quiet reload was asked',
        );
        server.journalGate!.complete();
        await pumpEventQueue();
        expect(row(p, 'a1').status, AppointmentStatus.confirmed);
      },
    );

    // docs/design/network-time-limits.md §4.2.
    test('a gesture that failed: the message, and the day is read again '
        'quietly — it may have gone through', () async {
      final p = await openDay([appt(id: 'a1')]);
      final before = server.journalCalls;
      server
        ..refuseWrites = true
        // Another phone accepted it, or this one did and never heard.
        ..bookings[0] = server.bookings[0].copyWith(
          status: AppointmentStatus.confirmed,
        );
      expect(await p.accept('a1'), isFalse);
      expect(p.error, 'Refusé');
      expect(p.isLoading, isFalse, reason: 'no loader');
      await pumpEventQueue();
      expect(server.journalCalls, greaterThan(before));
      expect(row(p, 'a1').status, AppointmentStatus.confirmed);
      expect(p.error, 'Refusé', reason: 'the message stays');
    });

    test('a refresh of the day that was out does not leave its loader up: '
        'the quiet read replaces it', () async {
      final p = await openDay([appt(id: 'a1')]);
      server
        ..refuseWrites = true
        ..journalGate = Completer<void>();
      unawaited(p.load(SalonId('p1'), date: DateTime.utc(2026, 7, 13)));
      await pumpEventQueue();
      expect(p.isLoading, isTrue, reason: 'the case this is about');
      await p.accept('a1');
      expect(p.isLoading, isFalse);
      server.journalGate!.complete();
      await pumpEventQueue();
      expect(p.isLoading, isFalse);
      expect(row(p, 'a1').id, 'a1');
    });

    test('and when that read fails too, the day stays on screen', () async {
      final p = await openDay([appt(id: 'a1')]);
      server
        ..refuseWrites = true
        ..journalFailure = 'error';
      await p.accept('a1');
      await pumpEventQueue();
      expect(row(p, 'a1').status, AppointmentStatus.pending);
    });

    test(
      'rejected: cancelled, so hidden by default, and the day’s dot drops',
      () async {
        final p = await openDay([
          appt(id: 'a1'),
          appt(id: 'a2', time: '11:00'),
        ]);
        await pumpEventQueue();
        final key = p.keyOf(DateTime.utc(2026, 7, 13));
        expect(p.weekCounts[key], 2);
        server.journalGate = Completer<void>();
        p.bookingChanged(change('a1', BookingChangeKind.rejected));
        expect(row(p, 'a1').status, AppointmentStatus.cancelled);
        expect(p.visibleAppointments.map((a) => a.id), ['a2']);
        expect(p.weekCounts[key], 1);
      },
    );

    test(
      'completed, no-show, arrived: each lands on the row at once',
      () async {
        final p = await openDay([
          appt(id: 'c', status: 'confirmed'),
          appt(id: 'n', status: 'confirmed', time: '08:00'),
          appt(id: 'r', status: 'confirmed', time: '11:00'),
        ]);
        server.journalGate = Completer<void>();
        p.bookingChanged(change('c', BookingChangeKind.completed));
        p.bookingChanged(change('n', BookingChangeKind.noShow));
        final at = DateTime.utc(2026, 7, 13, 10, 58);
        p.bookingChanged(change('r', BookingChangeKind.arrived, arrivedAt: at));
        expect(row(p, 'c').status, AppointmentStatus.completed);
        expect(row(p, 'n').status, AppointmentStatus.noShow);
        expect(row(p, 'r').arrivedAt, at);
      },
    );

    test(
      'rescheduled to another day: it leaves this day and its dot moves',
      () async {
        final p = await openDay([appt(id: 'a1', status: 'confirmed')]);
        await pumpEventQueue();
        final today = p.keyOf(DateTime.utc(2026, 7, 13));
        final wednesday = p.keyOf(DateTime.utc(2026, 7, 15));
        server.journalGate = Completer<void>();
        p.bookingChanged(
          change(
            'a1',
            BookingChangeKind.rescheduled,
            newDate: DateTime.utc(2026, 7, 15, 14),
          ),
        );
        expect(p.day!.appointments.where((a) => a.id == 'a1'), isEmpty);
        expect(p.weekCounts[today] ?? 0, 0);
        expect(p.weekCounts[wednesday], 1);
      },
    );

    test(
      'the quiet reload fails: the updated row stays — no error, no loader',
      () async {
        final p = await openDay([appt(id: 'a1')]);
        server.journalFailure = 'throw';
        p.bookingChanged(change('a1', BookingChangeKind.accepted));
        await pumpEventQueue();
        expect(row(p, 'a1').status, AppointmentStatus.confirmed);
        expect(p.error, isNull);
        expect(p.isLoading, isFalse);
      },
    );

    test(
      'another salon’s booking: nothing changes, nothing is asked',
      () async {
        final p = await openDay([appt(id: 'a1')]);
        final before = server.journalCalls;
        p.bookingChanged(
          change('a1', BookingChangeKind.accepted, providerId: SalonId('p2')),
        );
        expect(row(p, 'a1').status, AppointmentStatus.pending);
        expect(server.journalCalls, before);
      },
    );
  });

  group('« Ma journée »’s own gestures', () {
    Future<ProJournalProvider> trackedDay(List<Appointment> rows) async {
      server.bookings.addAll(rows);
      final p = ProSalonScope.track(ProJournalProvider());
      addTearDown(p.dispose);
      await p.load(SalonId('p1'), date: DateTime.utc(2026, 7, 13));
      return p;
    }

    test(
      'a gesture the server accepted, whose reload then FAILS, keeps the day — '
      'it used to drop it for « Une erreur est survenue »',
      () async {
        final p = await trackedDay([appt(id: 'a1')]);
        server.journalFailure = 'throw';
        expect(await p.accept('a1'), isTrue);
        await pumpEventQueue();
        expect(p.error, isNull);
        expect(p.day, isNotNull);
        expect(p.day!.appointments.single.status, AppointmentStatus.confirmed);
      },
    );

    test(
      'a gesture is announced to the other stores, after the server’s success',
      () async {
        final p = await trackedDay([
          appt(id: 'a1', status: 'confirmed', phone: '+2250700000001'),
        ]);
        final ear = ProSalonScope.track(_Ear());
        expect(await p.complete('a1'), isTrue);
        expect(ear.heard.single.kind, BookingChangeKind.completed);
        expect(ear.heard.single.appointmentId, 'a1');
        expect(ear.heard.single.providerId, 'p1');
        expect(ear.heard.single.clientPhone, '+2250700000001');
      },
    );

    test('a refused gesture announces nothing and says so', () async {
      final p = await trackedDay([appt(id: 'a1')]);
      final ear = ProSalonScope.track(_Ear());
      server.refuseWrites = true;
      expect(await p.accept('a1'), isFalse);
      expect(ear.heard, isEmpty);
      expect(p.error, isNotNull);
      expect(p.day!.appointments.single.status, AppointmentStatus.pending);
    });
  });

  group('the « Rendez-vous » list (ProAppointmentProvider)', () {
    Future<ProAppointmentProvider> loadedList(
      List<Appointment> rows, {
      AppointmentStatus? status,
    }) async {
      server.bookings.addAll(rows);
      final p = ProSalonScope.track(ProAppointmentProvider());
      addTearDown(p.dispose);
      await p.loadAppointments(SalonId('p1'), status: status);
      return p;
    }

    // The four buttons of « Détails », over the list they opened from.
    for (final (name, from, to, act) in [
      (
        'Accepter',
        'pending',
        AppointmentStatus.confirmed,
        (ProAppointmentProvider p) => p.acceptAppointment('a1'),
      ),
      (
        'Rejeter',
        'pending',
        AppointmentStatus.cancelled,
        (ProAppointmentProvider p) => p.rejectAppointment('a1', null),
      ),
      (
        'Marquer comme terminé',
        'confirmed',
        AppointmentStatus.completed,
        (ProAppointmentProvider p) => p.markComplete('a1'),
      ),
      (
        'Marquer comme absent',
        'confirmed',
        AppointmentStatus.noShow,
        (ProAppointmentProvider p) => p.markNoShow('a1'),
      ),
    ]) {
      test('« $name »: the row follows in « Tous », and leaves the tab its new '
          'status is not in', () async {
        Appointment before() =>
            appt(id: 'a1', status: from, phone: '+2250700000001');
        final other = appt(id: 'a2', status: from, time: '11:00');
        final all = await loadedList([before(), other]);
        final shown = all.appointments;
        expect(await act(all), isTrue);
        expect(all.appointments.map((a) => (a.id, a.status)), [
          ('a1', to),
          ('a2', other.status),
        ]);
        expect(shown.first.status, isNot(to), reason: 'a list of its own');

        server.reset();
        final tab = await loadedList([before(), other], status: other.status);
        final ear = ProSalonScope.track(_Ear());
        expect(await act(tab), isTrue);
        expect(tab.appointments, [other]);
        // Read from the row before it left: how the client card finds its own.
        expect(ear.heard.single.clientPhone, '+2250700000001');
      });
    }

    group('« Détails » read a booking', () {
      const contact = ClientContact(phone: '+2250700000101', verified: false);

      test('its answer takes the row’s place, the number left out', () async {
        final p = await loadedList([
          appt(id: 'a0', time: '10:00'),
          appt(id: 'a1', time: '10:00'),
          appt(id: 'a2', time: '10:00'),
        ]);
        final calls = server.listCalls;
        final read = appt(
          id: 'a1',
          status: 'confirmed',
        ).copyWith(notes: 'Cheveux fragiles');
        p.bookingRead(read.copyWith(clientContact: contact));
        expect(p.appointments.map((a) => a.id), ['a0', 'a1', 'a2']);
        expect(p.appointments[1], read);
        expect(server.listCalls, calls, reason: 'nothing is read again');
      });

      test('moved to another time: it moves in the list', () async {
        // The server's order: the latest first.
        final p = await loadedList([
          appt(id: 'a3', time: '12:00'),
          appt(id: 'a2', time: '11:00'),
          appt(id: 'a1'),
        ]);
        p.bookingRead(appt(id: 'a1', time: '11:30'));
        expect(p.appointments.map((a) => a.id), ['a3', 'a1', 'a2']);
        p.bookingRead(appt(id: 'a1', time: '09:00'));
        expect(p.appointments.map((a) => a.id), ['a3', 'a2', 'a1']);
      });

      test('made after the list loaded (its notification): it joins the list, '
          'and only where the list would have had it', () async {
        final p = await loadedList([
          appt(id: 'a2', time: '12:00'),
          appt(id: 'a1'),
        ], status: AppointmentStatus.pending);
        p.bookingRead(
          appt(id: 'new', time: '11:00').copyWith(clientContact: contact),
        );
        expect(p.appointments.map((a) => a.id), ['a2', 'new', 'a1']);
        expect(p.appointments[1].clientContact, isNull);
        p.bookingRead(appt(id: 'done', status: 'confirmed'));
        expect(p.appointments.map((a) => a.id), ['a2', 'new', 'a1']);
        p.bookingRead(appt(id: 'a1', status: 'cancelled'));
        expect(p.appointments.map((a) => a.id), [
          'a2',
          'new',
        ], reason: 'answered elsewhere since');
      });

      // « Accepter » pressed before the page's own read answers.
      test('…while one of the page’s buttons is out: it is taken', () async {
        final p = await loadedList([
          appt(id: 'a1'),
        ], status: AppointmentStatus.pending);
        server
          ..refuseWrites = true
          ..writeGate = Completer();
        final accepting = p.acceptAppointment('a1');
        expect(p.isLoading, isTrue, reason: 'the scenario');
        p.bookingRead(appt(id: 'a1', status: 'cancelled'));
        expect(p.appointments, isEmpty, reason: 'cancelled by the client');
        server.writeGate!.complete();
        expect(await accepting, isFalse);
        expect(p.appointments, isEmpty);
      });

      test('made since the list loaded, and changed before that read answered: '
          'it joins changed, where the list would have it', () async {
        final known = appt(
          id: 'new',
          status: 'confirmed',
          time: '11:00',
        ).copyWith(clientContact: contact);
        final all = await loadedList([appt(id: 'a2', time: '12:00')]);
        server.bookings.add(known);
        expect(await all.markComplete('new', known: known), isTrue);
        expect(all.appointments.map((a) => (a.id, a.status, a.clientContact)), [
          ('a2', AppointmentStatus.pending, null),
          ('new', AppointmentStatus.completed, null),
        ]);

        server.reset();
        final tab = await loadedList([
          appt(id: 'a2', time: '12:00'),
        ], status: AppointmentStatus.pending);
        server.bookings.add(known);
        expect(await tab.markComplete('new', known: known), isTrue);
        expect(tab.appointments.map((a) => a.id), ['a2']);
      });

      test('there is no such booking: an old row leaves', () async {
        final p = await loadedList([appt(id: 'a1'), appt(id: 'a2')]);
        var told = 0;
        p.addListener(() => told++);
        p.bookingGone('a9');
        expect(told, 0);
        p.bookingGone('a1');
        expect(p.appointments.map((a) => a.id), ['a2']);
        expect(told, 1);
      });

      test('a list never loaded, failed, on its way, or another salon’s keeps '
          'its own answer', () async {
        final never = ProAppointmentProvider()..bookingRead(appt(id: 'a1'));
        expect(never.appointments, isEmpty);

        server.listFails = true;
        final failed = await loadedList([]);
        failed.bookingRead(appt(id: 'a1'));
        expect(failed.appointments, isEmpty);
        expect(failed.loadError, isNotNull);

        server.listFails = false;
        final p = await loadedList([appt(id: 'a1')]);
        p.bookingRead(appt(id: 'a9', providerId: SalonId('p2')));
        expect(p.appointments.map((a) => a.id), ['a1']);

        server.listGate = Completer();
        final loading = p.loadAppointments(
          SalonId('p1'),
          status: AppointmentStatus.pending,
        );
        p.bookingRead(appt(id: 'a9'));
        expect(p.appointments.map((a) => a.id), ['a1']);
        server.listGate!.complete();
        await loading;
      });
    });

    test('a change made elsewhere corrects its row — no reload', () async {
      final p = await loadedList([appt(id: 'a1')]);
      final calls = server.listCalls;
      p.bookingChanged(change('a1', BookingChangeKind.accepted));
      expect(p.appointments.single.status, AppointmentStatus.confirmed);
      expect(server.listCalls, calls);
    });

    test(
      'its own four writes are announced to the others, once, after success',
      () async {
        final p = await loadedList([
          appt(id: 'a', status: 'pending'),
          appt(id: 'r', status: 'pending', time: '11:00'),
          appt(id: 'c', status: 'confirmed', time: '08:00'),
          appt(id: 'n', status: 'confirmed', time: '07:00'),
        ]);
        final ear = ProSalonScope.track(_Ear());
        expect(await p.acceptAppointment('a'), isTrue);
        expect(await p.rejectAppointment('r', null), isTrue);
        expect(await p.markComplete('c'), isTrue);
        expect(await p.markNoShow('n'), isTrue);
        expect(ear.heard.map((c) => (c.appointmentId, c.kind)), [
          ('a', BookingChangeKind.accepted),
          ('r', BookingChangeKind.rejected),
          ('c', BookingChangeKind.completed),
          ('n', BookingChangeKind.noShow),
        ]);
      },
    );

    test('a refused write announces nothing', () async {
      final p = await loadedList([appt(id: 'a')]);
      final ear = ProSalonScope.track(_Ear());
      server.refuseWrites = true;
      expect(await p.acceptAppointment('a'), isFalse);
      expect(ear.heard, isEmpty);
    });
  });
}
