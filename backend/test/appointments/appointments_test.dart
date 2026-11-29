import 'dart:convert';
import 'dart:io';

import 'package:dart_frog/dart_frog.dart';
import 'package:mocktail/mocktail.dart';
import 'package:myweli_backend/src/access/membership_repository.dart';
import 'package:myweli_backend/src/access/membership_service.dart';
import 'package:myweli_backend/src/appointments/appointment_repository.dart';
import 'package:myweli_backend/src/appointments/booking_service.dart';
import 'package:myweli_backend/src/appointments/slot_service.dart';
import 'package:myweli_backend/src/auth/auth_repository.dart';
import 'package:myweli_backend/src/auth/provider_auth_repository.dart';
import 'package:myweli_backend/src/auth/tokens.dart';
import 'package:myweli_backend/src/clients/clients_repository.dart';
import 'package:myweli_backend/src/clients/clients_service.dart';
import 'package:myweli_backend/src/clients/provider_audit_log.dart';
import 'package:myweli_backend/src/email/email_provider.dart';
import 'package:myweli_backend/src/idempotency/idempotency_store.dart';
import 'package:myweli_backend/src/messaging/salon_notifier.dart';
import 'package:myweli_backend/src/notifications/notification_prefs_repository.dart';
import 'package:myweli_backend/src/notifications/notifications_repository.dart';
import 'package:myweli_backend/src/provider_catalog_service.dart';
import 'package:myweli_backend/src/providers_repository.dart';
import 'package:myweli_backend/src/push/device_token_repository.dart';
import 'package:myweli_backend/src/push/push_provider.dart';
import 'package:myweli_backend/src/push/push_service.dart';
import 'package:test/test.dart';

import '../../routes/appointments/[id]/index.dart' as detail;
import '../../routes/appointments/index.dart' as list;
import '../contract/openapi_shape.dart';

class _MockRequestContext extends Mock implements RequestContext {}

class _MockAuth extends Mock implements AuthRepository {}

/// A future Mon–Sat at [hour]:00 UTC — an open slot in the seed schedule.
///
/// Today + 7 days, moved off a Sunday: 7 days + [hour] away on six days of the
/// week, but 8 days + [hour] on a Sunday. Its distance from now is not a
/// constant, so a window tested against it must be DERIVED from it
/// ([_noticeCovering]) — a fixed 8-day notice missed it every Sunday from
/// 00:00 to 09:00 UTC (docs/design/backend-a14d-notice-fixture.md).
DateTime _slotAt(int hour, {DateTime? now}) {
  final today = (now ?? DateTime.now()).toUtc();
  var d = DateTime.utc(
    today.year,
    today.month,
    today.day,
  ).add(const Duration(days: 7));
  while (d.weekday == DateTime.sunday) {
    d = d.add(const Duration(days: 1));
  }
  return DateTime.utc(d.year, d.month, d.day, hour);
}

/// A minimum notice that [slot] falls inside, seen from [now], whatever the
/// weekday and the hour: the minutes until it, plus a day.
int _noticeCovering(DateTime slot, DateTime now) =>
    slot.difference(now).inMinutes + 24 * 60;

/// Every hour of the coming week, Sunday 00:00 UTC first, plus the edges of
/// the window a fixed notice missed: Sunday 00:24, 08:59:59.999 and 09:00
/// exactly (main's run 46204548149 failed at 00:04 UTC on 2026-11-29), and
/// Saturday 23:59:59.999. Anchored to the NEXT Sunday so every instant, and
/// every slot derived from it, is in the real future: the tokens and the slot
/// gate keep the wall clock.
List<DateTime> _aWeekOfInstants() {
  final now = DateTime.now().toUtc();
  var sunday = DateTime.utc(now.year, now.month, now.day + 1);
  while (sunday.weekday != DateTime.sunday) {
    sunday = sunday.add(const Duration(days: 1));
  }
  const ms = Duration(milliseconds: 1);
  return [
    for (var h = 0; h < 7 * 24; h++) sunday.add(Duration(hours: h)),
    sunday.add(const Duration(minutes: 24)),
    sunday.add(const Duration(hours: 9) - ms),
    sunday.add(const Duration(hours: 9)),
    sunday.add(const Duration(days: 7) - ms),
  ];
}

void main() {
  late InMemoryAppointmentRepository appts;
  late InMemoryProvidersRepository providers;
  late BookingService booking;
  late InMemoryProviderAuthRepository providerAuth;
  late _MockAuth auth;
  // Provider-directed pushes (design §10): the salon team's feed + devices.
  late InMemoryMembershipRepository members;
  late InMemoryNotificationsRepository salonFeed;
  late InMemoryDeviceTokenRepository salonDevices;
  late SalonNotifier salonNotifier;
  late InMemoryIdempotencyStore idem;
  final tokens = TokenService(secret: 'test-secret');
  final accessA = tokens
      .issueAccessToken(subject: 'user_A', role: 'user')
      .token;
  final accessB = tokens
      .issueAccessToken(subject: 'user_B', role: 'user')
      .token;

  setUp(() {
    idem = InMemoryIdempotencyStore();
    providers = InMemoryProvidersRepository();
    appts = InMemoryAppointmentRepository();
    booking = BookingService(providers, appts, SlotService(providers, appts));
    providerAuth = InMemoryProviderAuthRepository(
      tokens: tokens,
      echoDevCode: true,
    );
    auth = _MockAuth();
    // By default a token subject has no consumer account on file → no phone →
    // auto-sync match is off (own bookings only).
    when(() => auth.userById(any())).thenAnswer((_) async => null);
    members = InMemoryMembershipRepository();
    salonFeed = InMemoryNotificationsRepository();
    salonDevices = InMemoryDeviceTokenRepository();
    salonNotifier = SalonNotifier(
      members,
      PushService(LogPushProvider(), salonDevices),
      salonFeed,
      InMemoryNotificationPrefsRepository(),
      providers,
      email: LogEmailProvider(),
    );
  });

  /// Registers a provider account (optionally linked to [providerId]) and
  /// returns a provider-role access token for it.
  Future<String> providerToken(String phone, {String? providerId}) async {
    final reg = await providerAuth.register(
      email: '\$phone@test.pro',
      authProvider: 'google',
      googleSub: 'sub-\$phone',
      phoneNumber: phone,
      businessName: 'Salon',
      businessType: 'salon',
      providerId: providerId,
    );
    return tokens
        .issueAccessToken(subject: reg.provider!.id, role: 'provider')
        .token;
  }

  Map<String, Object?> bookBody(DateTime when, {String service = 'service1'}) =>
      {
        'providerId': 'provider1',
        'serviceIds': [service],
        'appointmentDateTime': when.toIso8601String(),
      };

  group('BookingService', () {
    test(
      'server prices + applies the deposit policy on an available slot',
      () async {
        // provider2 (Élégance) requires a 50% deposit; service4 = 25000, 90 min.
        final res = await booking.book(
          userId: 'user_A',
          providerId: 'provider2',
          serviceIds: const ['service4'],
          appointmentDateTime: _slotAt(9),
        );
        expect(res.ok, isTrue);
        expect(res.appointment!['totalPrice'], 25000);
        expect(res.appointment!['depositAmount'], 12500);
        expect(res.appointment!['durationMinutes'], 90); // service4 = 90 min
        expect(res.appointment!['status'], 'pending');
      },
    );

    test(
      'a saved deposit policy drives the next booking (server authority)',
      () async {
        final catalog = ProviderCatalogService(
          providers,
          providerAuth,
          MembershipService(InMemoryMembershipRepository(), providerAuth),
        );
        final reg = await providerAuth.register(
          email: '\$phone@test.pro',
          authProvider: 'google',
          googleSub: 'sub-\$phone',
          phoneNumber: '+2250500000099',
          businessName: 'Salon',
          businessType: 'salon',
          providerId: 'provider1',
        );

        // provider1's seed policy has no deposit.
        final before = await booking.book(
          userId: 'user_A',
          providerId: 'provider1',
          serviceIds: const ['service1'],
          appointmentDateTime: _slotAt(9),
        );
        expect(before.appointment!['depositAmount'], 0);
        final total = before.appointment!['totalPrice'] as num;

        // T52: enabling deposits requires a verified account.
        await providerAuth.setVerification(
          reg.provider!.id,
          status: 'verified',
        );

        // The salon turns on a 40% deposit (with a Mobile Money destination).
        final upd = await catalog
            .updateDepositPolicy(reg.provider!.id, 'provider1', {
              'depositRequired': true,
              'depositPercentage': 0.4,
              'cancellationWindowHours': 24,
              'mobileMoneyOperator': 'wave',
              'mobileMoneyNumber': '+2250700000000',
            });
        expect(upd.ok, isTrue);

        // A new (non-overlapping) booking now carries the 40% deposit — no
        // booking change needed (service1 is 180 min, so 09:00 runs to 12:00).
        final after = await booking.book(
          userId: 'user_B',
          providerId: 'provider1',
          serviceIds: const ['service1'],
          appointmentDateTime: _slotAt(14),
        );
        expect(after.appointment!['depositAmount'], total * 0.4);
        expect(after.appointment!['balanceDue'], total - total * 0.4);
      },
    );

    test('rejects unknown provider / service / empty selection', () async {
      expect(
        (await booking.book(
          userId: 'u',
          providerId: 'nope',
          serviceIds: const ['service1'],
          appointmentDateTime: _slotAt(9),
        )).error,
        'provider_not_found',
      );
      expect(
        (await booking.book(
          userId: 'u',
          providerId: 'provider1',
          serviceIds: const ['not_a_service'],
          appointmentDateTime: _slotAt(9),
        )).error,
        'invalid_service',
      );
      expect(
        (await booking.book(
          userId: 'u',
          providerId: 'provider1',
          serviceIds: const [],
          appointmentDateTime: _slotAt(9),
        )).error,
        'no_services',
      );
    });

    test(
      'rejects a non-aligned / closed-day time as slot_unavailable',
      () async {
        // 09:15 is not a 30-min opening slot.
        final nonAligned = _slotAt(9).add(const Duration(minutes: 15));
        expect(
          (await booking.book(
            userId: 'u',
            providerId: 'provider1',
            serviceIds: const ['service1'],
            appointmentDateTime: nonAligned,
          )).error,
          'slot_unavailable',
        );
      },
    );

    // ---- A14d — the write path says WHY, not just « unavailable » --------
    //
    // The slot gate alone yields `slot_unavailable`, which tells the client
    // « that time isn't free » when the truth is « we don't take bookings that
    // far out » or « not that soon ». Five sentences in the product render
    // that code as some version of « someone else just took your slot », and
    // none of them is true for a window breach — which is why `book` carries
    // its own explicit checks with distinct codes.
    test(
      'A14d: booking beyond the salon horizon says beyond_horizon',
      () async {
        // setUp does NOT isolate this: InMemoryProvidersRepository defaults to
        // the top-level MUTABLE seedProviders list, so a write here leaks into
        // every test that follows. A draft of this test left provider1 with a
        // 3-day horizon and reddened eight unrelated bookings downstream.
        final avail =
            (await providers.byId('provider1'))!['availability'] as Map;
        final restore = avail['bookingHorizonDays'];
        addTearDown(() => avail['bookingHorizonDays'] = restore);
        avail['bookingHorizonDays'] = 3;

        final r = await booking.book(
          userId: 'u',
          providerId: 'provider1',
          serviceIds: const ['service1'],
          // The file-wide fixture is 7 or 8 days out: past a 3-day horizon
          // whatever the weekday, so no clock is pinned here.
          appointmentDateTime: _slotAt(9),
        );
        expect(r.ok, isFalse);
        expect(
          r.error,
          'beyond_horizon',
          reason:
              'NOT slot_unavailable — the slot is free, the date is refused',
        );
      },
    );

    test('A14d: booking inside the notice says too_soon — at every hour of the '
        'week, Sunday included', () async {
      // Until 2026-11-29 this set a FIXED 8-day notice against `_slotAt(9)`.
      // On a Sunday that slot is the Monday after next, 8 days + 9 h out, so
      // from Sunday 00:00 to 09:00 UTC it sat OUTSIDE the notice and the
      // booking went through: main's required check failed at 00:04 UTC
      // (run 46204548149) and blocked every merge. Now the notice is derived
      // from the slot, and the service clock is pinned at each instant of a
      // week — the weekday and the hour are swept, not left to the day CI
      // happens to run.
      final avail = (await providers.byId('provider1'))!['availability'] as Map;
      final restore = avail['minimumNoticeMinutes'];
      addTearDown(() => avail['minimumNoticeMinutes'] = restore);

      final instants = _aWeekOfInstants();
      expect(instants.first.weekday, DateTime.sunday, reason: 'not vacuous');
      final missed = <String>[];
      for (final now in instants) {
        final slot = _slotAt(9, now: now);
        avail['minimumNoticeMinutes'] = _noticeCovering(slot, now);
        final r =
            await BookingService(
              providers,
              appts,
              SlotService(providers, appts),
              clock: () => now,
            ).book(
              userId: 'u',
              providerId: 'provider1',
              serviceIds: const ['service1'],
              appointmentDateTime: slot,
            );
        if (r.error != 'too_soon') {
          missed.add('$now (weekday ${now.weekday}) → ${r.error ?? 'booked'}');
        }
      }
      expect(missed, isEmpty);
    });

    test(
      'A14d: a salon with the default window still books normally',
      () async {
        // The control. Without it both assertions above pass for a salon that
        // simply cannot be booked at all.
        final r = await booking.book(
          userId: 'u',
          providerId: 'provider1',
          serviceIds: const ['service1'],
          appointmentDateTime: _slotAt(9),
        );
        expect(
          r.ok,
          isTrue,
          reason: 'the fixture is 7 or 8 days out, well inside 365',
        );
      },
    );

    test(
      'double-booking is prevented (same slot, second client → conflict)',
      () async {
        final slot = _slotAt(14); // service1 is 180 min → 14:00..17:00 fits
        expect(
          (await booking.book(
            userId: 'user_A',
            providerId: 'provider1',
            serviceIds: const ['service1'],
            appointmentDateTime: slot,
          )).ok,
          isTrue,
        );
        expect(
          (await booking.book(
            userId: 'user_B',
            providerId: 'provider1',
            serviceIds: const ['service1'],
            appointmentDateTime: slot,
          )).error,
          'slot_unavailable',
        );
      },
    );
  });

  group('listForUser (auto-sync match)', () {
    Map<String, dynamic> manual(
      String id,
      String phone, {
      String status = 'confirmed',
    }) => {
      'id': id,
      'userId': 'manual',
      'providerId': 'provider1',
      'serviceIds': ['service1'],
      'clientName': 'Awa',
      'clientPhone': phone,
      'status': status,
      'appointmentDate': _slotAt(10).toIso8601String(),
      'totalPrice': 1000,
    };

    test('returns own + phone-matched manual; isolates by phone', () async {
      await booking.book(
        userId: 'user_A',
        providerId: 'provider1',
        serviceIds: const ['service1'],
        appointmentDateTime: _slotAt(9),
      );
      await appts.create(manual('m1', '+2250777000111'));

      expect(
        (await appts.listForUser(
          'user_A',
          matchPhone: '+2250777000111',
        )).length,
        2, // own + matched manual
      );
      expect((await appts.listForUser('user_A')).length, 1); // own only
      expect(
        (await appts.listForUser(
          'user_A',
          matchPhone: '+2250700000000',
        )).length,
        1, // different phone → own only
      );
    });

    test('honours the status filter across matched rows', () async {
      await appts.create(manual('m2', '+2250777000222'));
      expect(
        (await appts.listForUser(
          'userX',
          matchPhone: '+2250777000222',
          status: 'confirmed',
        )).length,
        1,
      );
      expect(
        await appts.listForUser(
          'userX',
          matchPhone: '+2250777000222',
          status: 'pending',
        ),
        isEmpty,
      );
    });
  });

  group('routes', () {
    RequestContext ctx(Request request) {
      final context = _MockRequestContext();
      when(() => context.request).thenReturn(request);
      when(() => context.read<TokenService>()).thenReturn(tokens);
      when(() => context.read<BookingService>()).thenReturn(booking);
      when(() => context.read<AppointmentRepository>()).thenReturn(appts);
      when(
        () => context.read<ProviderAuthRepository>(),
      ).thenReturn(providerAuth);
      when(() => context.read<MembershipService>()).thenReturn(
        MembershipService(InMemoryMembershipRepository(), providerAuth),
      );
      when(() => context.read<AuthRepository>()).thenReturn(auth);
      when(() => context.read<SalonNotifier>()).thenReturn(salonNotifier);
      when(() => context.read<IdempotencyStore>()).thenReturn(idem);
      // Multi-pays MP1: the market enrichment + off-day masking read the
      // salon's timezone/currency from the providers repo.
      when(() => context.read<ProvidersRepository>()).thenReturn(providers);
      when(() => context.read<ClientsService>()).thenReturn(
        ClientsService(
          providerAuth,
          MembershipService(InMemoryMembershipRepository(), providerAuth),
          auth,
          InMemoryClientsRepository(),
          appts,
          InMemoryProviderAuditLogRepository(),
        ),
      );
      return context;
    }

    Request getReq(String token, {String query = ''}) => Request.get(
      Uri.parse('http://localhost/appointments$query'),
      headers: {'Authorization': 'Bearer $token'},
    );

    Request bookReq(String token, Map<String, Object?> body) => Request.post(
      Uri.parse('http://localhost/appointments'),
      headers: {'Authorization': 'Bearer $token'},
      body: jsonEncode(body),
    );

    Future<Map<String, dynamic>> jsonOf(Response r) async =>
        await r.json() as Map<String, dynamic>;

    test('POST without a token → 401', () async {
      final res = await list.onRequest(
        ctx(
          Request.post(
            Uri.parse('http://localhost/appointments'),
            body: jsonEncode(bookBody(_slotAt(9))),
          ),
        ),
      );
      expect(res.statusCode, HttpStatus.unauthorized);
    });

    // docs/design/backend-integrity-batch6.md §2.1 (B6.1): booking is a
    // client's act. A salon or admin token used to book through this route —
    // written under its own id (`user_id` has no foreign key): a booking no
    // client ever sees, which still notified the salon.
    for (final role in ['provider', 'admin']) {
      test('POST with a $role token → 403 forbidden, nothing booked', () async {
        final token = tokens
            .issueAccessToken(subject: '${role}_X', role: role)
            .token;
        final res = await list.onRequest(
          ctx(bookReq(token, bookBody(_slotAt(9)))),
        );
        expect(res.statusCode, HttpStatus.forbidden);
        expect((await jsonOf(res))['error'], 'forbidden');
        expect(await appts.listForProvider('provider1'), isEmpty);
      });
    }

    test('POST books a pending, server-priced appointment → 201', () async {
      final res = await list.onRequest(
        ctx(
          bookReq(accessA, {
            ...bookBody(_slotAt(9)),
            'totalPrice': 1, // hostile client price — ignored
          }),
        ),
      );
      expect(res.statusCode, HttpStatus.created);
      final body = await jsonOf(res);
      expect(body['userId'], 'user_A');
      expect(body['status'], 'pending');
    });

    test(
      'A14d: the route answers 409, not 400, for both window codes',
      () async {
        // The switch in routes/appointments/index.dart falls back to
        // badRequest, and the 409-for-invalid_state convention it might have
        // inherited lives in responses.dart, which this route does not use. A
        // code added without an explicit case ships as a 400 — so the STATUS is
        // asserted here, not just the service-level error string.
        final avail =
            (await providers.byId('provider1'))!['availability'] as Map;
        final restoreH = avail['bookingHorizonDays'];
        final restoreN = avail['minimumNoticeMinutes'];
        addTearDown(() {
          avail['bookingHorizonDays'] = restoreH;
          avail['minimumNoticeMinutes'] = restoreN;
        });

        // Pinned at every instant of a week, like the service test above: this
        // one went red with it on 2026-11-29 (a 201 where 409 was expected).
        final missed = <String>[];
        for (final now in _aWeekOfInstants()) {
          booking = BookingService(
            providers,
            appts,
            SlotService(providers, appts),
            clock: () => now,
          );
          final slot = _slotAt(9, now: now);

          avail['bookingHorizonDays'] = 3;
          avail['minimumNoticeMinutes'] = restoreN;
          final far = await list.onRequest(
            ctx(bookReq(accessA, bookBody(slot))),
          );
          final farCode = (await jsonOf(far))['error'];
          if (far.statusCode != HttpStatus.conflict ||
              farCode != 'beyond_horizon') {
            missed.add('$now far → ${far.statusCode} $farCode');
          }

          avail['bookingHorizonDays'] = restoreH;
          avail['minimumNoticeMinutes'] = _noticeCovering(slot, now);
          final soon = await list.onRequest(
            ctx(bookReq(accessA, bookBody(slot))),
          );
          final soonCode = (await jsonOf(soon))['error'];
          if (soon.statusCode != HttpStatus.conflict ||
              soonCode != 'too_soon') {
            missed.add('$now soon → ${soon.statusCode} $soonCode');
          }
        }
        expect(missed, isEmpty);
      },
    );

    test(
      'POST notifies the SALON team (design §10): the owner gets a feed '
      'row + a device push; the client’s own push is BookingNotifier’s job',
      () async {
        // An owner of provider1 with a registered device.
        await members.ensureOwner(
          providerId: 'provider1',
          accountId: 'acc-owner',
          email: 'owner@salon.test',
        );
        await salonDevices.upsert(
          token: 'tok-owner',
          userId: 'acc-owner',
          role: 'provider',
          platform: 'android',
        );

        final res = await list.onRequest(
          ctx(bookReq(accessA, bookBody(_slotAt(9)))),
        );
        expect(res.statusCode, HttpStatus.created);
        final id = (await jsonOf(res))['id'];

        // The hook is fire-and-forget (unawaited) — let the microtasks land.
        await Future<void>.delayed(const Duration(milliseconds: 20));

        final rows = await salonFeed.listForUser('acc-owner');
        expect(rows, hasLength(1));
        expect(rows.single['title'], 'Nouvelle réservation');
        expect(rows.single['route'], '/pro/appointment/$id?salon=provider1');
        // The device survived (LogPushProvider reports nothing invalid).
        expect(await salonDevices.tokensForUser('acc-owner'), ['tok-owner']);
      },
    );

    // docs/design/write-idempotency.md §1, §3: the client's answer was lost
    // and they try again. « Sans préférence » (no artist) could book a SECOND
    // chair; an artist's slot answered 409 for their own booking.
    test('POST twice with the same Idempotency-Key: ONE booking, ONE salon '
        'notification, the same answer replayed', () async {
      await members.ensureOwner(
        providerId: 'provider1',
        accountId: 'acc-owner',
        email: 'owner@salon.test',
      );
      Request keyed() => Request.post(
        Uri.parse('http://localhost/appointments'),
        headers: {
          'Authorization': 'Bearer $accessA',
          'Idempotency-Key': 'book-key-0000000001',
        },
        body: jsonEncode(bookBody(_slotAt(9))),
      );
      final first = await list.onRequest(ctx(keyed()));
      final second = await list.onRequest(ctx(keyed()));
      expect(first.statusCode, HttpStatus.created);
      expect(second.statusCode, HttpStatus.created);
      expect((await jsonOf(second))['id'], (await jsonOf(first))['id']);
      expect(second.headers['idempotent-replayed'], 'true');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(
        (await appts.listForProvider(
          'provider1',
        )).where((a) => a['status'] == 'pending'),
        hasLength(1),
      );
      expect(await salonFeed.listForUser('acc-owner'), hasLength(1));
    });

    // docs/design/pro-revenue-analytics.md §8.2 (R1, decision 243): the
    // website's booking BFF says `X-Myweli-Channel: web` (R0w), the app says
    // nothing. Exactly `web` is the website and anything else is the app: the
    // header is the client's word, so it may only ever label the salon's own
    // statistics — never `salon`, never anything new (T85).
    for (final (sent, stored) in <(String?, String)>[
      ('web', 'web'),
      (null, 'app'),
      ('WEB', 'app'),
      ('Web', 'app'),
      ('salon', 'app'),
      ('web, web', 'app'),
      ('', 'app'),
    ]) {
      test('POST with X-Myweli-Channel ${sent == null ? 'absent' : '« $sent »'}'
          ' → stored « $stored »', () async {
        final res = await list.onRequest(
          ctx(
            Request.post(
              Uri.parse('http://localhost/appointments'),
              headers: {
                'Authorization': 'Bearer $accessA',
                'X-Myweli-Channel': ?sent,
              },
              body: jsonEncode(bookBody(_slotAt(9))),
            ),
          ),
        );
        expect(res.statusCode, HttpStatus.created);
        final body = await jsonOf(res);
        expect(body['channel'], stored, reason: 'the answer');
        expect(
          (await appts.byId(body['id'] as String))!['channel'],
          stored,
          reason: 'what is stored',
        );
      });
    }

    test('POST an unavailable slot → 409', () async {
      final res = await list.onRequest(
        ctx(
          bookReq(
            accessA,
            bookBody(_slotAt(9).add(const Duration(minutes: 15))),
          ),
        ),
      );
      expect(res.statusCode, HttpStatus.conflict);
      expect((await jsonOf(res))['error'], 'slot_unavailable');
    });

    test('GET lists only the caller’s appointments', () async {
      await list.onRequest(ctx(bookReq(accessA, bookBody(_slotAt(9)))));
      await list.onRequest(ctx(bookReq(accessB, bookBody(_slotAt(14)))));

      final res = await list.onRequest(
        ctx(
          Request.get(
            Uri.parse('http://localhost/appointments'),
            headers: {'Authorization': 'Bearer $accessA'},
          ),
        ),
      );
      final body = await jsonOf(res);
      expect(body['total'], 1);
      expect((body['items'] as List).single['userId'], 'user_A');
    });

    // docs/design/appointment-currency-stamp.md §8.2.3. The naming rule of
    // `appointment_enrichment.dart`: an unprefixed key is the booking's own
    // stamp, a `provider*` key the salon's LIVE fact. A booking made in XAF at
    // a salon that is XOF now must come back saying both. Green before the
    // fix too (this runs on the in-memory twin, which kept the stamp): it is a
    // pin on the enrichment, and turning it into `'currency': p?['currency']`
    // is what makes it red.
    test('GET returns the booking\'s stamped currency beside the salon\'s '
        'live one', () async {
      await appts.create({
        'id': 'stamped_xaf',
        'currency': 'XAF',
        'userId': 'user_A',
        'providerId': 'provider1', // the seed salon is XOF
        'serviceIds': ['service1'],
        'status': 'confirmed',
        'appointmentDate': _slotAt(10).toIso8601String(),
        'totalPrice': 15000,
      });
      final body = await jsonOf(await list.onRequest(ctx(getReq(accessA))));
      final item = (body['items'] as List).single as Map<String, dynamic>;
      expect(item['currency'], 'XAF', reason: 'the stamp, never overwritten');
      expect(item['providerCurrency'], 'XOF', reason: 'the salon today');
    });

    test(
      'GET auto-syncs a provider-entered booking matched by verified phone',
      () async {
        const phone = '+2250777000111';
        // A salon manually booked this number (no app account).
        await appts.create({
          'id': 'manual_1',
          'userId': 'manual',
          'providerId': 'provider1',
          'serviceIds': ['service1'],
          'clientName': 'Awa',
          'clientPhone': phone,
          'status': 'confirmed',
          'appointmentDate': _slotAt(11).toIso8601String(),
          'totalPrice': 1000,
        });
        // user_C's account VERIFIED that same phone → it should appear.
        // (An unverified contact phone must not match — threat model T34.)
        when(() => auth.userById('user_C')).thenAnswer(
          (_) async => AuthUser(
            id: 'user_C',
            phoneNumber: phone,
            phoneVerified: true,
            createdAt: DateTime.utc(2026),
          ),
        );
        final token = tokens
            .issueAccessToken(subject: 'user_C', role: 'user')
            .token;

        final res = await list.onRequest(ctx(getReq(token)));
        final body = await jsonOf(res);
        expect(body['total'], 1);
        expect((body['items'] as List).single['id'], 'manual_1');

        // A different verified phone must not see it.
        when(() => auth.userById('user_D')).thenAnswer(
          (_) async => AuthUser(
            id: 'user_D',
            phoneNumber: '+2250799999999',
            createdAt: DateTime.utc(2026),
          ),
        );
        final other = await list.onRequest(
          ctx(
            getReq(
              tokens.issueAccessToken(subject: 'user_D', role: 'user').token,
            ),
          ),
        );
        expect((await jsonOf(other))['total'], 0);
      },
    );

    test('GET as a STAFF member lists own-artist bookings only, phones masked '
        'off-day (T40/T39 — access R4a)', () async {
      // A shared membership store so the route sees the staff row.
      final memberships = InMemoryMembershipRepository();
      final members = MembershipService(memberships, providerAuth);
      RequestContext staffCtx(Request request) {
        final context = _MockRequestContext();
        when(() => context.request).thenReturn(request);
        when(() => context.read<TokenService>()).thenReturn(tokens);
        when(() => context.read<AppointmentRepository>()).thenReturn(appts);
        when(
          () => context.read<ProviderAuthRepository>(),
        ).thenReturn(providerAuth);
        when(() => context.read<MembershipService>()).thenReturn(members);
        when(() => context.read<AuthRepository>()).thenReturn(auth);
        when(() => context.read<ProvidersRepository>()).thenReturn(providers);
        when(() => context.read<ClientsService>()).thenReturn(
          ClientsService(
            providerAuth,
            members,
            auth,
            InMemoryClientsRepository(),
            appts,
            InMemoryProviderAuditLogRepository(),
          ),
        );
        return context;
      }

      final sent = await providerAuth.requestEmailOtp('staff@list.pro');
      final created = await providerAuth.createMemberAccount(
        email: 'staff@list.pro',
        authProvider: 'email',
        emailCode: sent.devCode,
      );
      final row = await memberships.invite(
        providerId: 'provider1',
        email: 'staff@list.pro',
        role: 'staff',
        artistId: 'artist1',
        expiresAt: DateTime.now().add(const Duration(days: 7)),
      );
      await memberships.activate(row!.id, created.provider!.id);

      final today = DateTime.now().toUtc();
      Future<void> seedRow(String id, String? artistId, DateTime when) =>
          appts.create({
            'id': id,
            'userId': 'manual',
            'providerId': 'provider1',
            'serviceIds': ['service1'],
            'artistId': artistId,
            'clientName': 'Koffi',
            'clientPhone': '+2250700000042',
            'status': 'confirmed',
            'appointmentDate': when.toIso8601String(),
            'totalPrice': 1000,
          });
      await seedRow('own-today', 'artist1', today);
      await seedRow('own-later', 'artist1', today.add(const Duration(days: 3)));
      await seedRow('foreign', 'artist2', today);

      final token = tokens
          .issueAccessToken(subject: created.provider!.id, role: 'provider')
          .token;
      final res = await list.onRequest(staffCtx(getReq(token)));
      final body = await jsonOf(res);

      final items = (body['items'] as List).cast<Map<String, dynamic>>();
      expect(items.map((a) => a['id']).toSet(), {'own-today', 'own-later'});
      final byId = {for (final a in items) a['id']: a};
      // Same-day contact rule: today's phone stays, the future one masks.
      expect(byId['own-today']!['clientPhone'], '+2250700000042');
      expect(byId['own-later']!.containsKey('clientPhone'), isFalse);
    });

    test(
      'GET as a provider lists its salon’s appointments (not by user)',
      () async {
        // Two different users book provider1; the linked salon sees both.
        await list.onRequest(ctx(bookReq(accessA, bookBody(_slotAt(9)))));
        await list.onRequest(ctx(bookReq(accessB, bookBody(_slotAt(14)))));
        final token = await providerToken(
          '+2250500000001',
          providerId: 'provider1',
        );

        final res = await list.onRequest(ctx(getReq(token)));

        final body = await jsonOf(res);
        expect(body['total'], 2);
        expect(
          (body['items'] as List).every((a) => a['providerId'] == 'provider1'),
          isTrue,
        );
      },
    );

    test('GET as a provider honors ?status=', () async {
      final booked = await list.onRequest(
        ctx(bookReq(accessA, bookBody(_slotAt(9)))),
      );
      await appts.update((await jsonOf(booked))['id'] as String, {
        'status': 'confirmed',
      });
      await list.onRequest(
        ctx(bookReq(accessB, bookBody(_slotAt(14)))),
      ); // pending
      final token = await providerToken(
        '+2250500000002',
        providerId: 'provider1',
      );

      final res = await list.onRequest(
        ctx(getReq(token, query: '?status=confirmed')),
      );

      final body = await jsonOf(res);
      expect(body['total'], 1);
      expect((body['items'] as List).single['status'], 'confirmed');
    });

    test('GET as an unlinked provider → 403', () async {
      final token = await providerToken('+2250500000003'); // no providerId

      final res = await list.onRequest(ctx(getReq(token)));

      expect(res.statusCode, HttpStatus.forbidden);
      expect((await jsonOf(res))['error'], 'forbidden');
    });

    test('R6: GET as a provider with a forged ?salonId= → 403 '
        'forbidden (T55)', () async {
      final token = await providerToken(
        '+2250500000004',
        providerId: 'provider1',
      );
      final res = await list.onRequest(
        ctx(getReq(token, query: '?salonId=provider9')),
      );
      expect(res.statusCode, HttpStatus.forbidden);
      expect((await jsonOf(res))['error'], 'forbidden');
    });

    test('R6: GET with the OWN salon selected explicitly behaves like the '
        'default', () async {
      await list.onRequest(ctx(bookReq(accessA, bookBody(_slotAt(9)))));
      final token = await providerToken(
        '+2250500000005',
        providerId: 'provider1',
      );
      final res = await list.onRequest(
        ctx(getReq(token, query: '?salonId=provider1')),
      );
      final body = await jsonOf(res);
      expect(res.statusCode, HttpStatus.ok);
      expect(
        (body['items'] as List).every((a) => a['providerId'] == 'provider1'),
        isTrue,
      );
    });

    // A2 (appointment-detail-complete.md §2.1, decision 194): the detail the
    // client opens on the day carries the salon's place and cover, through
    // the real handler — not only the enrichment function.
    test('GET /{id} carries the place and the cover of a live salon', () async {
      final created = await jsonOf(
        await list.onRequest(ctx(bookReq(accessA, bookBody(_slotAt(9))))),
      );
      final id = created['id'] as String;
      final res = await detail.onRequest(
        ctx(
          Request.get(
            Uri.parse('http://localhost/appointments/$id'),
            headers: {'Authorization': 'Bearer $accessA'},
          ),
        ),
        id,
      );
      expect(res.statusCode, HttpStatus.ok);
      final body = await jsonOf(res);
      final salon = (await providers.byId(body['providerId'] as String))!;
      expect(salon['latitude'], isNotNull, reason: 'the seed has a position');
      expect(body['providerLatitude'], (salon['latitude'] as num).toDouble());
      expect(body['providerLongitude'], (salon['longitude'] as num).toDouble());
      expect(body['providerCommune'], salon['commune']);
      expect(body['providerCity'], salon['city']);
      expect(body['providerPhotoUrl'], (salon['imageUrls'] as List).first);
      // The gallery itself never rides along.
      expect(body.containsKey('imageUrls'), isFalse);
      // And the contract names every key the handler sent: it is closed by
      // default, so a key added to the enrichment and not to openapi.yaml
      // (or the reverse) turns this red.
      expect(
        OpenApiShape().checkResponse('/appointments/{id}', 'get', 200, body),
        isEmpty,
      );
    });

    test('GET /{id} enforces ownership (403) + 404 for unknown', () async {
      final created = await jsonOf(
        await list.onRequest(ctx(bookReq(accessA, bookBody(_slotAt(9))))),
      );
      final id = created['id'] as String;

      final mine = await detail.onRequest(
        ctx(
          Request.get(
            Uri.parse('http://localhost/appointments/$id'),
            headers: {'Authorization': 'Bearer $accessA'},
          ),
        ),
        id,
      );
      expect(mine.statusCode, HttpStatus.ok);

      final theirs = await detail.onRequest(
        ctx(
          Request.get(
            Uri.parse('http://localhost/appointments/$id'),
            headers: {'Authorization': 'Bearer $accessB'},
          ),
        ),
        id,
      );
      expect(theirs.statusCode, HttpStatus.forbidden);

      final missing = await detail.onRequest(
        ctx(
          Request.get(
            Uri.parse('http://localhost/appointments/nope'),
            headers: {'Authorization': 'Bearer $accessA'},
          ),
        ),
        'nope',
      );
      expect(missing.statusCode, HttpStatus.notFound);
    });
  });
}
