import 'dart:async';
import 'dart:io';

import 'package:dart_frog/dart_frog.dart';
import 'package:mocktail/mocktail.dart';
import 'package:myweli_backend/src/access/membership_repository.dart';
import 'package:myweli_backend/src/access/membership_service.dart';
import 'package:myweli_backend/src/access/salon_owner_contacts.dart';
import 'package:myweli_backend/src/admin/admin_provider_service.dart';
import 'package:myweli_backend/src/admin/audit_log_repository.dart';
import 'package:myweli_backend/src/admin/disputes_repository.dart';
import 'package:myweli_backend/src/appointments/appointment_repository.dart';
import 'package:myweli_backend/src/auth/auth_repository.dart';
import 'package:myweli_backend/src/auth/demo_seam.dart';
import 'package:myweli_backend/src/auth/provider_auth_repository.dart';
import 'package:myweli_backend/src/auth/tokens.dart';
import 'package:myweli_backend/src/providers_repository.dart';
import 'package:myweli_backend/src/salon_provisioning_service.dart';
import 'package:myweli_backend/src/subscription/salon_subscription_repository.dart';
import 'package:myweli_backend/src/subscription/salon_subscription_service.dart';
import 'package:myweli_backend/src/validation/salon_validation_repository.dart';
import 'package:test/test.dart';

import '../../routes/admin/_middleware.dart' as admin_mw;
import '../../routes/admin/providers/[id]/subscription/paid.dart' as paid_route;
import '../../routes/providers/[id]/publish.dart' as publish_route;
import '../../routes/providers/[id]/subscription.dart' as sub_route;
import '../http/observed.dart';

class _MockRequestContext extends Mock implements RequestContext {}

/// An audit log whose write fails once [failing], with the entry in the
/// message, as a database error may carry row values.
class _FailableAuditLog extends InMemoryAuditLogRepository {
  bool failing = false;

  @override
  void appendNow(AuditEntry entry) {
    if (failing) throw StateError('refused: $entry');
    super.appendNow(entry);
  }
}

/// R2a route handlers: the owner's GET/PUT + the audited admin paid action
/// (threat T54 — clients can never flip billing state).
void main() {
  final tokens = TokenService(secret: 'test-secret');
  late InMemoryProviderAuthRepository auth;
  late InMemoryMembershipRepository memberships;
  late InMemorySalonSubscriptionRepository subs;
  late InMemoryProvidersRepository providers;
  late _FailableAuditLog audit;
  late SalonSubscriptionService service;
  late InMemorySalonValidationRepository validations;
  late String ownerId;

  setUp(() async {
    auth = InMemoryProviderAuthRepository(tokens: tokens, echoDevCode: true);
    memberships = InMemoryMembershipRepository();
    audit = _FailableAuditLog();
    subs = InMemorySalonSubscriptionRepository(audit: audit);
    providers = InMemoryProvidersRepository();
    validations = InMemorySalonValidationRepository(
      providers: providers,
      members: memberships,
    );
    service = SalonSubscriptionService(
      subs,
      MembershipService(memberships, auth),
      memberships,
      providers,
      auth,
    );
    final reg = await auth.register(
      businessName: 'X',
      businessType: 'salon',
      phoneNumber: '+2250500000051',
      email: 'own@x.pro',
      authProvider: 'google',
      googleSub: 'sub-o',
      providerId: 'p1',
    );
    ownerId = reg.provider!.id;
    await memberships.ensureOwner(
      providerId: 'p1',
      accountId: ownerId,
      email: 'own@x.pro',
    );
  });

  RequestContext ctx(Request request) {
    final c = _MockRequestContext();
    when(() => c.request).thenReturn(request);
    when(() => c.read<TokenService>()).thenReturn(tokens);
    when(() => c.read<SalonSubscriptionService>()).thenReturn(service);
    when(
      () => c.read<MembershipService>(),
    ).thenReturn(MembershipService(memberships, auth));
    when(() => c.read<SalonProvisioningService>()).thenReturn(
      SalonProvisioningService(
        providers,
        auth,
        memberships,
        subscriptions: service,
        validations: validations,
      ),
    );
    when(() => c.read<AdminProviderService>()).thenReturn(
      AdminProviderService(
        providers,
        InMemoryAppointmentRepository(),
        audit,
        service,
        validations: validations,
        members: memberships,
        owners: SalonOwnerContacts(memberships, auth),
        users: InMemoryAuthRepository(tokens: tokens, echoDevCode: true),
        disputes: InMemoryDisputesRepository(),
      ),
    );
    return c;
  }

  Request req(String method, String path, {String? token, Object? body}) =>
      Request(
        method,
        Uri.parse('http://localhost$path'),
        headers: token == null ? null : {'Authorization': 'Bearer $token'},
        body: body == null ? null : '{"tier": "pro"}',
      );

  String tok(String sub, {String role = 'provider'}) =>
      tokens.issueAccessToken(subject: sub, role: role).token;

  group('GET/PUT /providers/{id}/subscription', () {
    test('setup state → GET 404; PUT pro → 200 trial; GET → 200', () async {
      final missing = await sub_route.onRequest(
        ctx(req('GET', '/providers/p1/subscription', token: tok(ownerId))),
        'p1',
      );
      expect(missing.statusCode, HttpStatus.notFound);

      final put = await sub_route.onRequest(
        ctx(
          Request(
            'PUT',
            Uri.parse('http://localhost/providers/p1/subscription'),
            headers: {'Authorization': 'Bearer ${tok(ownerId)}'},
            body: '{"tier": "business"}',
          ),
        ),
        'p1',
      );
      expect(put.statusCode, HttpStatus.ok);
      final state = await put.json() as Map;
      expect(state['tier'], 'business');
      expect(state['status'], 'trial');

      final got = await sub_route.onRequest(
        ctx(req('GET', '/providers/p1/subscription', token: tok(ownerId))),
        'p1',
      );
      expect(got.statusCode, HttpStatus.ok);
    });

    test('bad tier → 400; anon → 401; consumer/other salon → 403; '
        'DELETE → 405', () async {
      final bad = await sub_route.onRequest(
        ctx(
          Request(
            'PUT',
            Uri.parse('http://localhost/providers/p1/subscription'),
            headers: {'Authorization': 'Bearer ${tok(ownerId)}'},
            body: '{"tier": "gold"}',
          ),
        ),
        'p1',
      );
      expect(bad.statusCode, HttpStatus.badRequest);

      final anon = await sub_route.onRequest(
        ctx(req('GET', '/providers/p1/subscription')),
        'p1',
      );
      expect(anon.statusCode, HttpStatus.unauthorized);

      final consumer = await sub_route.onRequest(
        ctx(
          req(
            'GET',
            '/providers/p1/subscription',
            token: tok('u1', role: 'user'),
          ),
        ),
        'p1',
      );
      expect(consumer.statusCode, HttpStatus.forbidden);

      final foreign = await sub_route.onRequest(
        ctx(req('GET', '/providers/p9/subscription', token: tok(ownerId))),
        'p9',
      );
      expect(foreign.statusCode, HttpStatus.forbidden);

      final wrongMethod = await sub_route.onRequest(
        ctx(req('DELETE', '/providers/p1/subscription', token: tok(ownerId))),
        'p1',
      );
      expect(wrongMethod.statusCode, HttpStatus.methodNotAllowed);
    });
  });

  /// docs/design/admin-salon-page-offer-payment.md §3.1.
  group('POST /admin/providers/{id}/subscription/paid', () {
    /// The route behind the REAL admin gate and the outermost middleware (it
    /// answers a body field of the wrong JSON type). [body] is sent verbatim.
    Future<Response> pay(
      String body, {
      String id = 'p1',
      String method = 'POST',
      String? token,
      bool anonymous = false,
    }) => observed(
      admin_mw.middleware((c) => paid_route.onRequest(c, id)),
      ctx(
        Request(
          method,
          Uri.parse('http://localhost/admin/providers/$id/subscription/paid'),
          headers: {
            if (!anonymous)
              'Authorization': 'Bearer ${token ?? tok('adm1', role: 'admin')}',
          },
          body: method == 'GET' ? null : body,
        ),
      ),
    );

    Future<void> refused(Response res, int status, String error) async {
      expect(res.statusCode, status);
      expect(await res.json(), {'error': error});
      expect((await audit.list()).total, 0, reason: 'no line');
      expect((await subs.byProvider('p1'))?.paidUntil, isNull);
    }

    setUp(() => service.chooseOffer(ownerId, 'p1', 'pro'));

    test('200: the offer with `nextPaymentFrom`; one line, with the note and '
        'the admin', () async {
      final res = await pay(
        '{"months": 3, "reason": " Wave ", "expectedPaidUntil": null}',
      );
      expect(res.statusCode, HttpStatus.ok);
      final state = await res.json() as Map;
      expect(state['status'], 'paid');
      expect(state['nextPaymentFrom'], state['paidUntil']);
      final row = (await subs.byProvider('p1'))!;
      expect(row.paidUntil, row.trialEndsAt.add(const Duration(days: 90)));
      final line = (await audit.list()).items.single;
      expect(line['action'], 'subscription.paid');
      expect(line['actorAdminId'], 'adm1');
      expect(line['reason'], 'Wave');
    });

    test('GET → 405', () async {
      final res = await pay('', method: 'GET');
      expect(res.statusCode, HttpStatus.methodNotAllowed);
    });

    for (final body in [
      'not json',
      '',
      '[1]',
      'null',
      '"x"',
      '{"months": 1, "reason": 5}',
      '{"months": 1, "expectedPaidUntil": 5}',
      '{"months": 1, "expectedPaidUntil": {"value": null}}',
    ]) {
      test('$body → 400 invalid_body', () async {
        await refused(await pay(body), 400, 'invalid_body');
      });
    }

    for (final body in [
      '{"months": 0}',
      '{"months": 25}',
      '{"months": "3"}',
      '{"months": 1.5}',
      '{"months": null}',
      '{}',
      '{"months": 1, "expectedPaidUntil": "hier"}',
    ]) {
      test('$body → 400 invalid_input', () async {
        await refused(await pay(body), 400, 'invalid_input');
      });
    }

    test('a note over 500 → 400 note_too_long', () async {
      await refused(
        await pay('{"months": 1, "reason": "${'a' * 501}"}'),
        400,
        'note_too_long',
      );
    });

    test('no such salon → 404 not_found; a salon with no offer → 409 '
        'no_offer', () async {
      await refused(await pay('{"months": 1}', id: 'nope'), 404, 'not_found');
      final bare = await providers.createSalon(
        name: 'Salon sans offre',
        category: 'salon',
        phoneNumber: '+2250500000053',
      );
      await refused(
        await pay('{"months": 1}', id: bare['id'] as String),
        409,
        'no_offer',
      );
    });

    test('a date that moved → 409 paid_until_changed', () async {
      await refused(
        await pay(
          '{"months": 1, "expectedPaidUntil": "2027-01-04T09:12:44.301Z"}',
        ),
        409,
        'paid_until_changed',
      );
    });

    test('`expectedPaidUntil: null` is not « absent »: with a date stored, '
        'the first is refused and the second is recorded', () async {
      expect((await pay('{"months": 1}')).statusCode, 200);
      final once = (await subs.byProvider('p1'))!.paidUntil!;

      final withNull = await pay('{"months": 1, "expectedPaidUntil": null}');
      expect(withNull.statusCode, HttpStatus.conflict);
      expect((await subs.byProvider('p1'))!.paidUntil, once);

      expect((await pay('{"months": 1}')).statusCode, 200);
      expect(
        (await subs.byProvider('p1'))!.paidUntil,
        once.add(const Duration(days: 30)),
      );
    });

    test('the date the answer showed is accepted back', () async {
      final first = await (await pay('{"months": 1}')).json() as Map;
      final res = await pay(
        '{"months": 1, "expectedPaidUntil": "${first['paidUntil']}"}',
      );
      expect(res.statusCode, HttpStatus.ok);
    });

    test('no token → 401; a client, a salon member → 403: nothing is '
        'written', () async {
      await refused(
        await pay('{"months": 1}', anonymous: true),
        401,
        'unauthorized',
      );
      for (final token in [tok('u1', role: 'user'), tok(ownerId)]) {
        await refused(
          await pay('{"months": 1}', token: token),
          403,
          'forbidden',
        );
      }
    });

    test('the note is in no log line: recorded, refused, or failing in the '
        'store', () async {
      const note = 'reçu-4821';
      final lines = <String>[];
      final statuses = await runZoned(
        () async => [
          (await pay('{"months": 1, "reason": "$note"}')).statusCode,
          (await pay('{"months": 99, "reason": "$note"}')).statusCode,
          await () async {
            audit.failing = true;
            return (await pay('{"months": 1, "reason": "$note"}')).statusCode;
          }(),
        ],
        zoneSpecification: ZoneSpecification(
          print: (_, _, _, line) => lines.add(line),
        ),
      );
      expect(statuses, [200, 400, 500]);
      expect(lines, isNotEmpty, reason: 'control: the 500 is logged');
      expect(lines.join('\n'), isNot(contains(note)));
    });
  });

  group('PUT /providers/{id}/subscription — the demo lock (T69)', () {
    test('THE DEMO SALON → 403 demo_account_locked, no row written', () async {
      final demo = await providers.createSalon(
        name: 'Salon Démo MyWeli',
        category: 'salon',
        phoneNumber: '+2250700000100',
      );
      final id = demo['id'] as String;
      await memberships.ensureOwner(
        providerId: id,
        accountId: 'acc-demo',
        email: kDemoProviderEmail,
      );
      final res = await sub_route.onRequest(
        ctx(
          Request(
            'PUT',
            Uri.parse('http://localhost/providers/$id/subscription'),
            headers: {'Authorization': 'Bearer ${tok('acc-demo')}'},
            body: '{"tier": "reseau"}',
          ),
        ),
        id,
      );
      expect(res.statusCode, HttpStatus.forbidden);
      expect((await res.json() as Map)['error'], 'demo_account_locked');
      expect(await subs.byProvider(id), isNull);
    });
  });

  /// The companion path over the route (docs/design/pro-companion-path.md
  /// §3.1), since B0.18 (docs/design/salon-go-live-approval.md §3.6):
  /// publish is a request, and the trial starts at MyWeli's validation.
  group('POST /providers/{id}/publish — a request: no trial there', () {
    late String salonId;

    Future<void> complete(String id) => providers.updateProfile(id, {
      'description': 'desc',
      'address': 'Cocody',
      'commune': 'Cocody',
      'latitude': 5.3,
      'longitude': -4.0,
      'imageUrls': ['a', 'b', 'c'],
      'services': [
        {'id': 's1', 'name': 'A', 'active': true},
        {'id': 's2', 'name': 'B', 'active': true},
        {'id': 's3', 'name': 'C', 'active': true},
      ],
      'availability': {
        'weeklySchedule': {
          '0': [
            {'startTime': '09:00', 'endTime': '18:00'},
          ],
        },
      },
    });

    Future<Response> publish() => publish_route.onRequest(
      ctx(
        Request(
          'POST',
          Uri.parse('http://localhost/providers/$salonId/publish'),
          headers: {'Authorization': 'Bearer ${tok(ownerId)}'},
        ),
      ),
      salonId,
    );

    Future<Response> getSubscription() => sub_route.onRequest(
      ctx(req('GET', '/providers/$salonId/subscription', token: tok(ownerId))),
      salonId,
    );

    setUp(() async {
      final salon = await providers.createSalon(
        name: 'Salon Compagnon',
        category: 'salon',
        phoneNumber: '+2250500000052',
      );
      salonId = salon['id'] as String;
      await memberships.ensureOwner(
        providerId: salonId,
        accountId: ownerId,
        email: 'own@x.pro',
      );
    });

    test('no choice + complete → the REQUEST is recorded: still draft, and '
        'no trial — GET still 404 (B0.18: the trial starts at the '
        'validation, §3.6)', () async {
      await complete(salonId);
      expect((await getSubscription()).statusCode, HttpStatus.notFound);

      final res = await publish();
      expect(res.statusCode, HttpStatus.accepted);
      final body = await res.json() as Map;
      expect((body['validation'] as Map)['state'], 'pending');
      expect((await providers.byId(salonId))!['status'], 'draft');
      expect((await getSubscription()).statusCode, HttpStatus.notFound);
    });

    test('incomplete → 409 incomplete, `offer` NOT among the keys, GET '
        'still 404', () async {
      final res = await publish();
      expect(res.statusCode, HttpStatus.conflict);
      final body = await res.json() as Map;
      expect(body['error'], 'incomplete');
      expect(body['missing'], isNot(contains('offer')));
      expect((await getSubscription()).statusCode, HttpStatus.notFound);
    });

    test('a SUSPENDED salon → 403 provider_suspended (not a 409 the app '
        'reads as a missing step); GET still 404, still suspended', () async {
      await complete(salonId);
      await providers.setStatus(salonId, 'suspended');

      final res = await publish();
      expect(res.statusCode, HttpStatus.forbidden);
      expect((await res.json() as Map)['error'], 'provider_suspended');
      expect((await getSubscription()).statusCode, HttpStatus.notFound);
      expect((await providers.byId(salonId))!['status'], 'suspended');
    });

    test('an EXPIRED offer → 409 with `offer` — no second trial', () async {
      await complete(salonId);
      final expiredEnd = DateTime.now().toUtc().subtract(
        const Duration(days: 100),
      );
      await subs.create(
        providerId: salonId,
        tier: 'pro',
        trialEndsAt: expiredEnd,
      );

      final res = await publish();
      expect(res.statusCode, HttpStatus.conflict);
      expect((await res.json() as Map)['missing'], ['offer']);
      expect((await subs.byProvider(salonId))!.trialEndsAt, expiredEnd);
    });
  });
}
