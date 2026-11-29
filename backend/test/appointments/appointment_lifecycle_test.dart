import 'dart:convert';
import 'dart:io';

import 'package:dart_frog/dart_frog.dart';
import 'package:mocktail/mocktail.dart';
import 'package:myweli_backend/src/access/membership_repository.dart';
import 'package:myweli_backend/src/access/membership_service.dart';
import 'package:myweli_backend/src/appointments/appointment_lifecycle_service.dart';
import 'package:myweli_backend/src/appointments/appointment_repository.dart';
import 'package:myweli_backend/src/appointments/slot_service.dart';
import 'package:myweli_backend/src/auth/provider_auth_repository.dart';
import 'package:myweli_backend/src/auth/tokens.dart';
import 'package:myweli_backend/src/messaging/booking_notifier.dart';
import 'package:myweli_backend/src/messaging/messaging_models.dart';
import 'package:myweli_backend/src/messaging/salon_notifier.dart';
import 'package:myweli_backend/src/providers_repository.dart';
import 'package:test/test.dart';

import '../../routes/appointments/[id]/cancel.dart' as cancel_route;
import '../../routes/appointments/[id]/reschedule.dart' as reschedule_route;
import '../http/observed.dart';

class _MockRequestContext extends Mock implements RequestContext {}

class _MockNotifier extends Mock implements BookingNotifier {}

class _MockSalonNotifier extends Mock implements SalonNotifier {}

/// A future Mon–Sat at 09:00 UTC — an open slot in the seed schedule.
DateTime _slotAt(int hour) {
  final now = DateTime.now().toUtc();
  var d = DateTime.utc(
    now.year,
    now.month,
    now.day,
  ).add(const Duration(days: 7));
  while (d.weekday == DateTime.sunday) {
    d = d.add(const Duration(days: 1));
  }
  return DateTime.utc(d.year, d.month, d.day, hour);
}

/// Mon–Sun 09:00–18:00 in 30-minute openings — inline so these fixtures never
/// borrow the shared mutable `seedProviders`.
Map<String, dynamic> _openAvailability() {
  final slots = <Map<String, dynamic>>[];
  for (var m = 9 * 60; m < 18 * 60; m += 30) {
    final start = DateTime.utc(2024, 1, 1, m ~/ 60, m % 60);
    slots.add({
      'startTime': start.toIso8601String(),
      'endTime': start.add(const Duration(minutes: 30)).toIso8601String(),
      'isAvailable': true,
    });
  }
  return {
    'weeklySchedule': {for (var d = 0; d <= 6; d++) '$d': slots},
    'blockedDates': <String>[],
    'bufferMinutes': 0,
  };
}

void main() {
  setUpAll(() {
    registerFallbackValue(MessageTemplate.bookingConfirmed);
    registerFallbackValue(SalonEvent.newBooking);
  });
  late InMemoryAppointmentRepository appts;
  late AppointmentLifecycleService lifecycle;
  final salonNotifier = _MockSalonNotifier();
  late InMemoryProviderAuthRepository providerAuth;
  final tokens = TokenService(secret: 'test-secret');
  final accessA = tokens
      .issueAccessToken(subject: 'user_A', role: 'user')
      .token;
  final accessB = tokens
      .issueAccessToken(subject: 'user_B', role: 'user')
      .token;
  // Provider tokens: pro1 manages provider1 (owns the seeded bookings); pro2
  // manages provider2 (cross-salon).
  late InMemoryProvidersRepository providers;
  late String proAccess1;
  late String proAccess2;

  setUp(() async {
    providers = InMemoryProvidersRepository();
    appts = InMemoryAppointmentRepository();
    lifecycle = AppointmentLifecycleService(
      appts,
      SlotService(providers, appts),
      providers,
    );
    providerAuth = InMemoryProviderAuthRepository(
      tokens: tokens,
      echoDevCode: true,
    );
    final pro1 = await providerAuth.register(
      email: 'reg16@test.pro',
      authProvider: 'google',
      googleSub: 'reg-sub-16',
      phoneNumber: '+2250500000050',
      businessName: 'Salon 1',
      businessType: 'salon',
      providerId: 'provider1',
    );
    final pro2 = await providerAuth.register(
      email: 'reg17@test.pro',
      authProvider: 'google',
      googleSub: 'reg-sub-17',
      phoneNumber: '+2250500000051',
      businessName: 'Salon 2',
      businessType: 'salon',
      providerId: 'provider2',
    );
    proAccess1 = tokens
        .issueAccessToken(subject: pro1.provider!.id, role: 'provider')
        .token;
    proAccess2 = tokens
        .issueAccessToken(subject: pro2.provider!.id, role: 'provider')
        .token;
  });

  Future<String> seedFor(String userId, {String status = 'pending'}) async {
    final created = await appts.create({
      'id': 'appt_${DateTime.now().microsecondsSinceEpoch}',
      'userId': userId,
      'providerId': 'provider1',
      'serviceIds': ['service1'],
      'appointmentDate': DateTime.now()
          .toUtc()
          .add(const Duration(days: 3))
          .toIso8601String(),
      'status': status,
      'depositAmount': 6000,
      'balanceDue': 9000,
    });
    return created!['id'] as String;
  }

  group('the closure, and the calendar a salon still owns (Decision A/C)', () {
    // Isolated salons — never the shared mutable `seedProviders`.
    late InMemoryProvidersRepository salons;
    late InMemoryAppointmentRepository store;
    late AppointmentLifecycleService svc;
    late DateTime target;

    Map<String, dynamic> salon(String id, String? status) => {
      'id': id,
      'name': id,
      if (status != null) 'status': status,
      'services': <Map<String, dynamic>>[
        {'id': 's1', 'name': 'Coupe', 'durationMinutes': 30, 'price': 5000},
      ],
      'availability': _openAvailability(),
    };

    setUp(() async {
      salons = InMemoryProvidersRepository([
        salon('live', 'active'),
        salon('unpublished', 'draft'),
        salon('stopped', 'suspended'),
      ]);
      store = InMemoryAppointmentRepository();
      svc = AppointmentLifecycleService(
        store,
        SlotService(salons, store),
        salons,
      );
      var d = DateTime.now().toUtc().add(const Duration(days: 7));
      d = DateTime.utc(d.year, d.month, d.day, 10);
      target = d;
    });

    Future<String> booking(String providerId) async {
      final a = await store.create({
        'id': 'a_$providerId',
        'userId': 'u1',
        'providerId': providerId,
        'serviceIds': <String>['s1'],
        'appointmentDate': target
            .subtract(const Duration(days: 1))
            .toIso8601String(),
        'status': 'confirmed',
        'totalPrice': 5000,
        'createdAt': DateTime.now().toUtc().toIso8601String(),
      });
      return a!['id'] as String;
    }

    test('the CLIENT is refused, and told WHICH state', () async {
      // The precise codes, not `provider_not_found`: the caller owns this
      // booking, so naming the state leaks nothing they do not already know.
      // Both sentences already ship (`_messageFor`, `conflictMessage`), and
      // `appointment_detail_screen.dart` already CLAIMS this behaviour in a
      // comment — PR1d is what makes the claim true.
      expect(
        (await svc.reschedule(
          await booking('unpublished'),
          'u1',
          target,
        )).error,
        'provider_not_published',
      );
      expect(
        (await svc.reschedule(await booking('stopped'), 'u1', target)).error,
        'provider_suspended',
      );
      // The pair.
      expect(
        (await svc.reschedule(await booking('live'), 'u1', target)).ok,
        isTrue,
      );
    });

    test('the SALON may still move a booking in its DRAFT calendar', () async {
      // Decision A, and the assertion that dies if the closure over-reaches.
      // Direct sibling of the A14d window pair above.
      final r = await svc.rescheduleByProvider(
        await booking('unpublished'),
        'unpublished',
        target,
      );
      expect(r.ok, isTrue, reason: r.error);
    });

    test(
      'but a SUSPENDED salon does not — Decision A, the other half',
      () async {
        // « A salon that has not published yet owns its calendar. A salon that
        // has been suspended does not. » `bookManual` has always obeyed that
        // sentence; this path never checked at all, so the rule was half true.
        final r = await svc.rescheduleByProvider(
          await booking('stopped'),
          'stopped',
          target,
        );
        expect(r.ok, isFalse);
        expect(r.error, 'provider_suspended');
      },
    );
  });

  group('AppointmentLifecycleService', () {
    test(
      'cancel sets status; reschedule moves the date (deposit carries)',
      () async {
        final id = await seedFor('user_A');
        final newDate = _slotAt(9);

        final before = (await appts.byId(id))!['appointmentDate'];
        final r = await lifecycle.reschedule(id, 'user_A', newDate);
        expect(r.ok, isTrue);
        expect(r.appointment!['appointmentDate'], newDate.toIso8601String());
        expect(r.appointment!['depositAmount'], 6000); // unchanged
        // The salon's push says which slot frees up (spec
        // salon-client-reschedule-notify §3.1, N2) — the service already
        // holds the booking it moved, so the old date rides out with it.
        expect(r.previousAppointmentDate, before);

        final c = await lifecycle.cancel(id, 'user_A');
        expect(c.ok, isTrue);
        expect(c.appointment!['status'], 'cancelled');
      },
    );

    test('ownership + state guards', () async {
      final id = await seedFor('user_A');
      expect((await lifecycle.cancel(id, 'user_B')).error, 'forbidden');
      expect((await lifecycle.cancel('nope', 'user_A')).error, 'not_found');

      await lifecycle.cancel(id, 'user_A');
      // Already cancelled → terminal.
      expect((await lifecycle.cancel(id, 'user_A')).error, 'invalid_state');
      expect(
        (await lifecycle.reschedule(id, 'user_A', DateTime.now())).error,
        'invalid_state',
      );
    });

    test(
      'reschedule rejects an unavailable new time → slot_unavailable',
      () async {
        final id = await seedFor('user_A');
        // 09:15 is not an aligned opening slot.
        final res = await lifecycle.reschedule(
          id,
          'user_A',
          _slotAt(9).add(const Duration(minutes: 15)),
        );
        expect(res.error, 'slot_unavailable');
      },
    );

    test(
      'A14d: the SALON may move a booking past its own window; the CLIENT may not',
      () async {
        // The exemption is asserted at SlotService in slot_service_test, but
        // that proves only that the flag WORKS — not that this caller passes
        // it. Without this, `rescheduleByProvider` could silently start
        // enforcing the window and every existing test would stay green,
        // because they all move bookings a few days out.
        final id = await seedFor('user_A');
        final avail =
            (await providers.byId('provider1'))!['availability'] as Map;
        final restoreH = avail['bookingHorizonDays'];
        final restoreN = avail['minimumNoticeMinutes'];
        addTearDown(() {
          avail['bookingHorizonDays'] = restoreH;
          avail['minimumNoticeMinutes'] = restoreN;
        });

        // The client's target sits CLEAR of the booking's own window: the
        // salon moves it to 10:00 just below, and service1 is 180 min, so it
        // holds 10:00–13:00. Until 2026-11-29 the client asked for 11:00,
        // inside that window, and was refused for the overlap alone — this
        // half passed with no window at all, and with the client exempt from
        // it (docs/design/backend-a14d-notice-fixture.md §5).
        final clientSlot = _slotAt(14);
        // Derived from the slot, never a constant: `_slotAt` is 7 days + hour
        // out, but 8 days + hour on a Sunday, which a fixed 8-day notice
        // stopped covering every Sunday morning.
        final notice =
            clientSlot.difference(DateTime.now().toUtc()).inMinutes + 24 * 60;

        // Both ends at once: past a 2-day horizon AND inside the notice.
        avail['bookingHorizonDays'] = 2;
        avail['minimumNoticeMinutes'] = notice;
        final asSalon = await lifecycle.rescheduleByProvider(
          id,
          'provider1',
          _slotAt(10),
        );
        expect(
          asSalon.ok,
          isTrue,
          reason:
              'the salon owns its calendar — same principle that exempts '
              'bookManual from the slot engine entirely',
        );

        // The consumer path shares `_moveTo` and must still be bound — by
        // EACH end alone, so neither can pass for the other.
        avail['minimumNoticeMinutes'] = restoreN;
        final pastHorizon = await lifecycle.reschedule(
          id,
          'user_A',
          clientSlot,
        );
        expect(pastHorizon.error, 'slot_unavailable', reason: 'the horizon');

        avail['bookingHorizonDays'] = restoreH;
        avail['minimumNoticeMinutes'] = notice;
        final tooSoon = await lifecycle.reschedule(id, 'user_A', clientSlot);
        expect(tooSoon.error, 'slot_unavailable', reason: 'the notice');

        // The control: with neither end in the way, the same move goes
        // through — so the two refusals above were the window's, not the
        // calendar's.
        avail['minimumNoticeMinutes'] = restoreN;
        final allowed = await lifecycle.reschedule(id, 'user_A', clientSlot);
        expect(allowed.ok, isTrue, reason: 'no window → the slot is free');
      },
    );

    test(
      'rescheduleByProvider: salon ownership + state + slot guards',
      () async {
        final id = await seedFor('user_A'); // provider1's booking
        final newDate = _slotAt(10);

        // Owning salon moves it; deposit carries over.
        final r = await lifecycle.rescheduleByProvider(
          id,
          'provider1',
          newDate,
        );
        expect(r.ok, isTrue);
        expect(r.appointment!['appointmentDate'], newDate.toIso8601String());
        expect(r.appointment!['depositAmount'], 6000);

        // Another salon cannot move it.
        expect(
          (await lifecycle.rescheduleByProvider(
            id,
            'provider2',
            _slotAt(11),
          )).error,
          'forbidden',
        );
        // Off-grid time → slot_unavailable.
        expect(
          (await lifecycle.rescheduleByProvider(
            id,
            'provider1',
            _slotAt(10).add(const Duration(minutes: 15)),
          )).error,
          'slot_unavailable',
        );
        // Terminal → invalid_state.
        await lifecycle.cancel(id, 'user_A');
        expect(
          (await lifecycle.rescheduleByProvider(
            id,
            'provider1',
            _slotAt(12),
          )).error,
          'invalid_state',
        );
      },
    );
  });

  group('routes', () {
    RequestContext ctx(Request request) {
      final context = _MockRequestContext();
      when(() => context.request).thenReturn(request);
      when(() => context.read<TokenService>()).thenReturn(tokens);
      when(
        () => context.read<AppointmentLifecycleService>(),
      ).thenReturn(lifecycle);
      when(
        () => context.read<ProviderAuthRepository>(),
      ).thenReturn(providerAuth);
      when(() => context.read<MembershipService>()).thenReturn(
        MembershipService(InMemoryMembershipRepository(), providerAuth),
      );
      final notifier = _MockNotifier();
      when(() => notifier.notify(any(), any())).thenAnswer((_) async {});
      when(() => context.read<BookingNotifier>()).thenReturn(notifier);
      // Provider-directed events (design §10) — the client-cancel route also
      // tells the salon team.
      when(
        () => salonNotifier.notify(
          any(),
          any(),
          previousAppointmentDate: any(named: 'previousAppointmentDate'),
        ),
      ).thenAnswer((_) async {});
      when(() => context.read<SalonNotifier>()).thenReturn(salonNotifier);
      return context;
    }

    Request post(String path, String token, [Object? body]) => Request.post(
      Uri.parse('http://localhost$path'),
      headers: {'Authorization': 'Bearer $token'},
      body: jsonEncode(body ?? const {}),
    );

    test('a stopped salon refuses the move as a 409, not a 400', () async {
      // The route's switch has no case for these codes — its DEFAULT is 409,
      // and that default is load-bearing. `routes/appointments/index.dart:157`
      // defaults to 400 instead, with a comment warning that a new conflict
      // code added without its own case « silently ships as a bad request ».
      // This asserts which of the two shapes this route has.
      await providers.setStatus('provider1', 'suspended');
      addTearDown(() => providers.setStatus('provider1', 'active'));
      final id = await seedFor('user_A');

      final res = await reschedule_route.onRequest(
        ctx(
          post('/appointments/$id/reschedule', accessA, {
            'newDateTime': DateTime.now()
                .toUtc()
                .add(const Duration(days: 8))
                .toIso8601String(),
          }),
        ),
        id,
      );
      expect(res.statusCode, HttpStatus.conflict);
      expect((await res.json() as Map)['error'], 'provider_suspended');
    });

    test(
      'cancel: 401 without token; 403 for another user; 200 for owner',
      () async {
        final id = await seedFor('user_A');

        final noAuth = await cancel_route.onRequest(
          ctx(
            Request.post(Uri.parse('http://localhost/appointments/$id/cancel')),
          ),
          id,
        );
        expect(noAuth.statusCode, HttpStatus.unauthorized);

        final other = await cancel_route.onRequest(
          ctx(post('/appointments/$id/cancel', accessB)),
          id,
        );
        expect(other.statusCode, HttpStatus.forbidden);

        final owner = await cancel_route.onRequest(
          ctx(post('/appointments/$id/cancel', accessA)),
          id,
        );
        expect(owner.statusCode, HttpStatus.ok);
        expect((await owner.json() as Map)['status'], 'cancelled');
      },
    );

    test('reschedule: 200 moves the date; bad body → 400', () async {
      final id = await seedFor('user_A');
      final newDate = _slotAt(9).toIso8601String();

      final ok = await reschedule_route.onRequest(
        ctx(
          post('/appointments/$id/reschedule', accessA, {
            'newDateTime': newDate,
          }),
        ),
        id,
      );
      expect(ok.statusCode, HttpStatus.ok);
      expect((await ok.json() as Map)['appointmentDate'], newDate);

      final bad = await reschedule_route.onRequest(
        ctx(post('/appointments/$id/reschedule', accessA, {'nope': 1})),
        id,
      );
      expect(bad.statusCode, HttpStatus.badRequest);

      // A field of the wrong JSON type → 400 invalid_body, not 500
      // (docs/design/phone-leftovers.md §3), and the date does not move.
      for (final body in <Map<String, Object?>>[
        {'newDateTime': 1760000000},
        {'newDateTime': _slotAt(11).toIso8601String(), 'artistId': 5},
      ]) {
        final res = await observed(
          (c) => reschedule_route.onRequest(c, id),
          ctx(post('/appointments/$id/reschedule', accessA, body)),
        );
        expect(res.statusCode, HttpStatus.badRequest, reason: '$body');
        expect((await res.json() as Map)['error'], 'invalid_body');
      }
      expect((await appts.byId(id))!['appointmentDate'], newDate);
    });

    test('reschedule (client) tells the SALON, with the slot it frees '
        '(spec salon-client-reschedule-notify §2)', () async {
      clearInteractions(salonNotifier);
      final id = await seedFor('user_A');
      final before = (await appts.byId(id))!['appointmentDate'] as String;
      final newDate = _slotAt(9).toIso8601String();

      final res = await reschedule_route.onRequest(
        ctx(
          post('/appointments/$id/reschedule', accessA, {
            'newDateTime': newDate,
          }),
        ),
        id,
      );
      expect(res.statusCode, HttpStatus.ok);

      final captured = verify(
        () => salonNotifier.notify(
          captureAny(),
          SalonEvent.clientRescheduled,
          previousAppointmentDate: before,
        ),
      ).captured;
      expect(captured, hasLength(1));
      expect((captured.single as Map)['appointmentDate'], newDate);
    });

    test('reschedule: the salon moving its OWN booking never notifies '
        'itself; a refused move notifies no one', () async {
      clearInteractions(salonNotifier);
      final id = await seedFor('user_A'); // provider1's booking

      final bySalon = await reschedule_route.onRequest(
        ctx(
          post('/appointments/$id/reschedule', proAccess1, {
            'newDateTime': _slotAt(10).toIso8601String(),
          }),
        ),
        id,
      );
      expect(bySalon.statusCode, HttpStatus.ok);

      // A client move to a slot that is gone → 409, no event.
      final refused = await reschedule_route.onRequest(
        ctx(
          post('/appointments/$id/reschedule', accessA, {
            'newDateTime': _slotAt(10).toIso8601String(),
          }),
        ),
        id,
      );
      expect(refused.statusCode, HttpStatus.conflict);

      // Another client's booking → 403, no event.
      final cross = await reschedule_route.onRequest(
        ctx(
          post('/appointments/$id/reschedule', accessB, {
            'newDateTime': _slotAt(11).toIso8601String(),
          }),
        ),
        id,
      );
      expect(cross.statusCode, HttpStatus.forbidden);

      verifyNever(
        () => salonNotifier.notify(
          any(),
          any(),
          previousAppointmentDate: any(named: 'previousAppointmentDate'),
        ),
      );
    });

    test(
      'reschedule (provider): owning salon → 200; cross-salon → 403',
      () async {
        final id = await seedFor('user_A'); // provider1's booking
        final newDate = _slotAt(10).toIso8601String();

        final owner = await reschedule_route.onRequest(
          ctx(
            post('/appointments/$id/reschedule', proAccess1, {
              'newDateTime': newDate,
            }),
          ),
          id,
        );
        expect(owner.statusCode, HttpStatus.ok);
        expect((await owner.json() as Map)['appointmentDate'], newDate);

        final cross = await reschedule_route.onRequest(
          ctx(
            post('/appointments/$id/reschedule', proAccess2, {
              'newDateTime': _slotAt(11).toIso8601String(),
            }),
          ),
          id,
        );
        expect(cross.statusCode, HttpStatus.forbidden);
      },
    );

    test('cancel on a missing appointment → 404', () async {
      final res = await cancel_route.onRequest(
        ctx(post('/appointments/nope/cancel', accessA)),
        'nope',
      );
      expect(res.statusCode, HttpStatus.notFound);
    });
  });
}
