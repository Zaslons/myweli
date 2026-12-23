import 'dart:convert';
import 'dart:io';

import 'package:dart_frog/dart_frog.dart';
import 'package:mocktail/mocktail.dart';
import 'package:myweli_backend/src/access/membership_repository.dart';
import 'package:myweli_backend/src/admin/admin_auth_repository.dart';
import 'package:myweli_backend/src/admin/admin_kyc_service.dart';
import 'package:myweli_backend/src/admin/audit_log_repository.dart';
import 'package:myweli_backend/src/auth/auth_repository.dart'
    show kRefreshReuseGrace;
import 'package:myweli_backend/src/auth/login_throttle.dart';
import 'package:myweli_backend/src/auth/provider_auth_repository.dart';
import 'package:myweli_backend/src/auth/tokens.dart';
import 'package:myweli_backend/src/providers_repository.dart';
import 'package:myweli_backend/src/storage/storage_service.dart';
import 'package:test/test.dart';

import '../routes/admin/_middleware.dart' as mw;
import '../routes/admin/auth/login.dart' as login_route;
import '../routes/admin/kyc/[accountId]/approve.dart' as approve_route;
import '../routes/admin/kyc/[accountId]/reject.dart' as reject_route;

class _MockRequestContext extends Mock implements RequestContext {}

void main() {
  final tokens = TokenService(secret: 'test-secret');

  group('InMemoryAdminAuthRepository', () {
    late InMemoryAdminAuthRepository repo;
    late DateTime now;

    setUp(() async {
      now = DateTime.utc(2026, 10, 12, 9);
      repo = InMemoryAdminAuthRepository(
        tokens: tokens,
        throttle: InMemoryLoginThrottle(maxAttempts: 3),
        clock: () => now,
      );
      await repo.ensureSeedAdmin(
        email: 'Admin@Myweli.ci',
        password: 'secret123',
      );
    });

    test(
      'login succeeds (case-insensitive email) → admin-role token',
      () async {
        final r = await repo.login('admin@myweli.ci', 'secret123');
        expect(r.ok, isTrue);
        final jwt = tokens.verifyAccessToken(r.tokens!.accessToken);
        expect((jwt!.payload as Map)['role'], 'admin');
      },
    );

    test('wrong password fails; locks out after the attempt budget', () async {
      for (var i = 0; i < 3; i++) {
        expect(
          (await repo.login('admin@myweli.ci', 'nope')).error,
          'invalid_credentials',
        );
      }
      // Even the correct password is refused while locked.
      expect(
        (await repo.login('admin@myweli.ci', 'secret123')).error,
        'locked_out',
      );
    });

    test(
      'refresh rotates; reusing a rotated token revokes the family',
      () async {
        final first = (await repo.login(
          'admin@myweli.ci',
          'secret123',
        )).tokens!;
        final rotated = await repo.refresh(first.refreshToken);
        expect(rotated.ok, isTrue);
        // Past the 30 s grace — inside it a replay gets a sibling
        // (test/auth/refresh_rotation_test.dart).
        now = now.add(kRefreshReuseGrace + const Duration(seconds: 1));
        expect(
          (await repo.refresh(first.refreshToken)).error,
          'refresh_reused',
        );
        // The whole family is gone, including the rotated token.
        expect(
          (await repo.refresh(rotated.tokens!.refreshToken)).error,
          'refresh_invalid',
        );
      },
    );

    test('ensureSeedAdmin is idempotent (does not overwrite)', () async {
      await repo.ensureSeedAdmin(email: 'admin@myweli.ci', password: 'changed');
      expect((await repo.login('admin@myweli.ci', 'secret123')).ok, isTrue);
    });
  });

  group('AdminKycService', () {
    late InMemoryProviderAuthRepository providers;
    late InMemoryAuditLogRepository audit;
    late AdminKycService svc;
    late InMemoryProvidersRepository listings;
    late InMemoryMembershipRepository members;
    late String accountId;

    setUp(() async {
      providers = InMemoryProviderAuthRepository(
        tokens: tokens,
        echoDevCode: true,
      );
      audit = InMemoryAuditLogRepository();
      listings = InMemoryProvidersRepository([]);
      members = InMemoryMembershipRepository();
      svc = AdminKycService(
        providers,
        FakeStorageService(),
        audit,
        listings,
        members,
      );
      final reg = await providers.register(
        email: 'reg5@test.pro',
        authProvider: 'google',
        googleSub: 'reg-sub-5',
        phoneNumber: '+2250500000090',
        businessName: 'Salon X',
        businessType: 'salon',
        providerId: 'p1',
      );
      final salon = await listings.createSalon(
        name: 'Salon Badge',
        category: 'salon',
        phoneNumber: '+2250700000042',
      );
      await providers.linkProvider(reg.provider!.id, salon['id'] as String);
      accountId = reg.provider!.id;
      await providers.submitKyc(accountId, [
        {'type': 'id_card', 'key': 'pending/kyc/$accountId/x.jpg'},
      ]);
    });

    test('queue lists pending accounts', () async {
      final data = (await svc.queue()).data! as Map;
      expect(data['total'], 1);
      expect((data['items'] as List).first['accountId'], accountId);
    });

    test('detail returns each doc with a signed view URL', () async {
      final docs = ((await svc.detail(accountId)).data! as Map)['docs'] as List;
      expect(
        (docs.first as Map)['viewUrl'],
        startsWith('https://fake-storage.local'),
      );
    });

    test('approve verifies + writes exactly one audit row', () async {
      final r = await svc.approve('admin_1', accountId);
      expect((r.data! as Map)['verificationStatus'], 'verified');

      final log = await audit.list();
      expect(log.total, 1);
      expect(log.items.first['action'], 'kyc.approve');
      expect(log.items.first['actorAdminId'], 'admin_1');

      // Audit 15.1: approval denormalizes the « Vérifié » badge onto the
      // public listing (and reject flips it back off).
      final acct = (r.data! as Map)['providerId'] as String;
      expect((await listings.byId(acct))!['verified'], isTrue);
      // Rejecting the verified account straight away is refused now
      // (admin-kyc-queue-submitted.md §4.5); the badge turns off when a
      // NEW submission is refused.
      await providers.submitKyc(accountId, [
        {'type': 'idCard', 'key': 'kyc/$accountId/again.jpg'},
      ]);
      await svc.reject('admin_1', accountId, 'photos illisibles');
      expect((await listings.byId(acct))!['verified'], isFalse);
    });

    test('reject requires a reason and records it', () async {
      expect(
        (await svc.reject('admin_1', accountId, '')).error,
        'invalid_input',
      );
      final r = await svc.reject('admin_1', accountId, 'Document illisible');
      expect((r.data! as Map)['verificationStatus'], 'rejected');
      expect((r.data! as Map)['rejectionReason'], 'Document illisible');
      expect((await audit.list()).items.first['reason'], 'Document illisible');
    });

    test('approving an unknown account → not_found', () async {
      expect((await svc.approve('admin_1', 'nope')).error, 'not_found');
    });

    test('R6: the badge fans out to EVERY owned salon; member-only salons '
        'stay untouched', () async {
      // A second OWNED salon + one where the account is only a manager.
      final second = await listings.createSalon(
        name: 'Salon Deux',
        category: 'salon',
        phoneNumber: '+2250700000042',
      );
      final secondId = second['id'] as String;
      await members.ensureOwner(
        providerId: secondId,
        accountId: accountId,
        email: 'reg5@test.pro',
      );
      final managed = await listings.createSalon(
        name: 'Salon Géré',
        category: 'salon',
        phoneNumber: '+2250700000043',
      );
      final managedId = managed['id'] as String;
      final inv = await members.invite(
        providerId: managedId,
        email: 'reg5@test.pro',
        role: 'manager',
        expiresAt: DateTime.now().add(const Duration(days: 7)),
      );
      await members.activate(inv!.id, accountId);

      await svc.approve('admin_1', accountId);
      final linked = (await providers.accountById(accountId))!.providerId!;
      expect((await listings.byId(linked))!['verified'], isTrue);
      expect((await listings.byId(secondId))!['verified'], isTrue);
      expect((await listings.byId(managedId))!['verified'], isNot(isTrue));

      // A new submission, refused (a verified account cannot be rejected
      // as such — admin-kyc-queue-submitted.md §4.5).
      await providers.submitKyc(accountId, [
        {'type': 'idCard', 'key': 'kyc/$accountId/again.jpg'},
      ]);
      await svc.reject('admin_1', accountId, 'photos illisibles');
      expect((await listings.byId(linked))!['verified'], isFalse);
      expect((await listings.byId(secondId))!['verified'], isFalse);
      expect((await listings.byId(managedId))!['verified'], isNot(isTrue));
    });

    // --- docs/design/admin-kyc-queue-submitted.md --------------------------

    /// A salon account with no KYC — `pending` by the column default.
    Future<String> salon(String tag) async => (await providers.register(
      email: '$tag@test.pro',
      authProvider: 'google',
      googleSub: 'sub-$tag',
      phoneNumber: '+2250500000091',
      businessName: 'Salon $tag',
      businessType: 'salon',
    )).provider!.id;

    /// A submission whose documents carry [at] as their server stamp.
    Future<void> submitAt(String id, DateTime at, {String ext = 'jpg'}) =>
        providers.submitKyc(id, [
          {
            'type': 'idCard',
            'key': 'kyc/$id/id.$ext',
            'submittedAt': at.toUtc().toIso8601String(),
          },
          {
            'type': 'selfie',
            'key': 'kyc/$id/selfie.jpg',
            'submittedAt': at.toUtc().toIso8601String(),
          },
        ]);

    List<String> ids(Map<dynamic, dynamic> data) => [
      for (final i in data['items'] as List) (i as Map)['accountId'] as String,
    ];

    test('the queue holds only submissions: a salon that never sent a '
        'document and a bare team member are not in it', () async {
      await salon('never');
      await providers.createMemberAccount(
        email: 'member@test.pro',
        authProvider: 'google',
        googleSub: 'sub-member',
      );
      final data = (await svc.queue()).data! as Map;
      expect(ids(data), [accountId]);
      expect(data['total'], 1);
    });

    test('oldest SUBMISSION first, whatever the account age; a document '
        'with no stamp is last, with submittedAt null', () async {
      final older = await salon('older');
      final newer = await salon('newer');
      // The older account submits first, the newer one later.
      await submitAt(older, DateTime.utc(2030, 1, 1, 9));
      await submitAt(newer, DateTime.utc(2030, 1, 2, 9));
      final data = (await svc.queue()).data! as Map;
      // setUp's submission carries no stamp → last.
      expect(ids(data), [older, newer, accountId]);
      final items = (data['items'] as List).cast<Map<String, dynamic>>();
      expect(items[0]['submittedAt'], '2030-01-01T09:00:00.000Z');
      expect(items[1]['submittedAt'], '2030-01-02T09:00:00.000Z');
      expect(items[2]['submittedAt'], isNull);
      expect(items[0]['docCount'], 2);
    });

    test(
      'submittedAt is the submission time, not the account creation',
      () async {
        final id = await salon('stamp');
        final created = (await providers.accountById(id))!.createdAt;
        final at = DateTime.utc(2031, 3, 4, 5, 6, 7);
        await submitAt(id, at);
        final item = ((await svc.queue()).data! as Map)['items'] as List;
        final mine = item.cast<Map<String, dynamic>>().firstWhere(
          (i) => i['accountId'] == id,
        );
        expect(mine['submittedAt'], at.toIso8601String());
        expect(mine['submittedAt'], isNot(created.toIso8601String()));
      },
    );

    test('a resubmission after a refusal re-enters at its NEW time', () async {
      // b's account is OLDER than a's, so account age alone would put a
      // first (it did: newest account first) — only the submission times
      // put b first.
      final b = await salon('between');
      final a = await salon('again');
      await submitAt(a, DateTime.utc(2030, 1, 1));
      await svc.reject('admin_1', a, 'illisible');
      await submitAt(b, DateTime.utc(2030, 1, 2));
      await submitAt(a, DateTime.utc(2030, 1, 3));
      expect(ids((await svc.queue()).data! as Map), [b, a, accountId]);
    });

    test("the demo reset's empty `pending` leaves the queue", () async {
      // demo_reset_service.dart erases a reviewer's KYC this way.
      await providers.submitKyc(accountId, const []);
      final data = (await svc.queue()).data! as Map;
      expect(data['total'], 0);
      expect(data['items'], isEmpty);
    });

    test('pagination: pages and total agree, no row twice', () async {
      final a = await salon('p1');
      final b = await salon('p2');
      await submitAt(a, DateTime.utc(2030, 1, 1));
      await submitAt(b, DateTime.utc(2030, 1, 2));
      final p1 = (await svc.queue(pageSize: 2)).data! as Map;
      final p2 = (await svc.queue(page: 2, pageSize: 2)).data! as Map;
      expect(p1['total'], 3);
      expect(p2['total'], 3);
      expect([...ids(p1), ...ids(p2)], [a, b, accountId]);
    });

    test('approve and reject REFUSE an account that never submitted: '
        'invalid_state, no audit row, no badge', () async {
      final id = await salon('empty');
      final listing = await listings.createSalon(
        name: 'Salon Vide',
        category: 'salon',
        phoneNumber: '+2250700000044',
      );
      await providers.linkProvider(id, listing['id'] as String);

      expect((await svc.approve('admin_1', id)).error, 'invalid_state');
      expect((await svc.reject('admin_1', id, 'x')).error, 'invalid_state');
      expect((await providers.accountById(id))!.verificationStatus, 'pending');
      expect((await audit.list()).total, 0);
      expect(
        (await listings.byId(listing['id'] as String))!['verified'],
        isNot(isTrue),
      );
    });

    test('approve and reject refuse a verified or a refused account', () async {
      expect((await svc.approve('admin_1', accountId)).ok, isTrue);
      expect((await svc.approve('admin_1', accountId)).error, 'invalid_state');
      expect(
        (await svc.reject('admin_1', accountId, 'x')).error,
        'invalid_state',
      );

      final other = await salon('refused');
      await submitAt(other, DateTime.utc(2030));
      expect((await svc.reject('admin_1', other, 'flou')).ok, isTrue);
      expect((await svc.approve('admin_1', other)).error, 'invalid_state');
      expect((await svc.reject('admin_1', other, 'x')).error, 'invalid_state');

      // One approve + one reject: the refusals wrote nothing.
      expect((await audit.list()).total, 2);
    });

    test('an empty reason is still invalid_input before the state check; '
        'an unknown account still not_found', () async {
      final id = await salon('reason');
      expect((await svc.reject('admin_1', id, ' ')).error, 'invalid_input');
      expect((await svc.reject('admin_1', 'nope', 'x')).error, 'not_found');
    });

    test('detail: each document says pdf or image; awaitingReview follows '
        'the queue', () async {
      final id = await salon('pdf');
      await submitAt(id, DateTime.utc(2030), ext: 'pdf');
      final d = (await svc.detail(id)).data! as Map;
      final docs = (d['docs'] as List).cast<Map<String, dynamic>>();
      expect(docs.map((x) => x['format']), ['pdf', 'image']);
      expect(d['awaitingReview'], isTrue);

      await svc.approve('admin_1', id);
      expect(((await svc.detail(id)).data! as Map)['awaitingReview'], isFalse);
      final never = await salon('nodoc');
      final n = (await svc.detail(never)).data! as Map;
      expect(n['awaitingReview'], isFalse);
      expect(n['docs'], isEmpty);
    });

    group('routes', () {
      RequestContext post(String path, Object? body) {
        final c = _MockRequestContext();
        final adminTok = tokens
            .issueAccessToken(subject: 'admin_1', role: 'admin')
            .token;
        when(() => c.request).thenReturn(
          Request.post(
            Uri.parse('http://localhost$path'),
            headers: {'Authorization': 'Bearer $adminTok'},
            body: body == null ? null : jsonEncode(body),
          ),
        );
        when(() => c.read<TokenService>()).thenReturn(tokens);
        when(() => c.read<AdminKycService>()).thenReturn(svc);
        return c;
      }

      test('approve / reject a never-submitted account → 409 invalid_state '
          'in the standard envelope', () async {
        final id = await salon('route');
        final a = await approve_route.onRequest(
          post('/admin/kyc/$id/approve', null),
          id,
        );
        expect(a.statusCode, HttpStatus.conflict);
        expect(jsonDecode(await a.body()), {'error': 'invalid_state'});
        final r = await reject_route.onRequest(
          post('/admin/kyc/$id/reject', {'reason': 'x'}),
          id,
        );
        expect(r.statusCode, HttpStatus.conflict);
        expect(jsonDecode(await r.body()), {'error': 'invalid_state'});
      });
    });
  });

  group('admin trust boundary', () {
    Response okHandler(RequestContext _) => Response(body: 'ok');

    RequestContext ctx(String path, {String? bearer}) {
      final c = _MockRequestContext();
      when(() => c.request).thenReturn(
        Request.get(
          Uri.parse('http://localhost$path'),
          headers: {if (bearer != null) 'Authorization': 'Bearer $bearer'},
        ),
      );
      when(() => c.read<TokenService>()).thenReturn(tokens);
      return c;
    }

    test(
      'non-admin → 403, no token → 401, admin → pass, /auth bypasses',
      () async {
        final handler = mw.middleware(okHandler);
        final userTok = tokens
            .issueAccessToken(subject: 'u1', role: 'user')
            .token;
        final adminTok = tokens
            .issueAccessToken(subject: 'admin_1', role: 'admin')
            .token;

        expect(
          (await handler(ctx('/admin/kyc', bearer: userTok))).statusCode,
          HttpStatus.forbidden,
        );
        expect(
          (await handler(ctx('/admin/kyc'))).statusCode,
          HttpStatus.unauthorized,
        );
        expect(
          (await handler(ctx('/admin/kyc', bearer: adminTok))).statusCode,
          HttpStatus.ok,
        );
        // The login/refresh path is reachable without an admin token.
        expect(
          (await handler(ctx('/admin/auth/login'))).statusCode,
          HttpStatus.ok,
        );
      },
    );
  });

  group('admin login route', () {
    late InMemoryAdminAuthRepository repo;

    RequestContext ctx(Object body) {
      final c = _MockRequestContext();
      when(() => c.request).thenReturn(
        Request.post(
          Uri.parse('http://localhost/admin/auth/login'),
          body: jsonEncode(body),
        ),
      );
      when(() => c.read<AdminAuthRepository>()).thenReturn(repo);
      return c;
    }

    setUp(() async {
      repo = InMemoryAdminAuthRepository(tokens: tokens);
      await repo.ensureSeedAdmin(email: 'a@myweli.ci', password: 'pw12345');
    });

    test('valid creds → 200 token pair; bad creds → 401', () async {
      final ok = await login_route.onRequest(
        ctx({'email': 'a@myweli.ci', 'password': 'pw12345'}),
      );
      expect(ok.statusCode, HttpStatus.ok);
      expect((await ok.json() as Map)['accessToken'], isNotNull);

      final bad = await login_route.onRequest(
        ctx({'email': 'a@myweli.ci', 'password': 'wrong'}),
      );
      expect(bad.statusCode, HttpStatus.unauthorized);
    });

    test('AN OVERSIZED EMAIL IS REFUSED BEFORE IT BECOMES A KEY', () async {
      // RFC 5321's maximum, and a boundary this route never had. The address is
      // the caller's own input on an unauthenticated endpoint and it becomes a
      // throttle key — unknown addresses are counted deliberately, so
      // `locked_out` cannot become an admin-address oracle. Without a cap a
      // 1 MB address is a legal request, and the key set is unbounded in WIDTH
      // as well as in count.
      final huge = '${'a' * 250}@myweli.test'; // 262 chars
      final r = await login_route.onRequest(
        ctx({'email': huge, 'password': 'pw12345'}),
      );
      expect(r.statusCode, HttpStatus.badRequest);
      expect(await r.json(), {'error': 'invalid_input'});

      // …and 254 exactly is still accepted, so the cap is a boundary rather
      // than an approximation.
      final atLimit = '${'a' * 241}@myweli.test'; // 253 chars
      expect(atLimit.length, lessThanOrEqualTo(254));
      final ok = await login_route.onRequest(
        ctx({'email': atLimit, 'password': 'pw12345'}),
      );
      expect(
        ok.statusCode,
        isNot(HttpStatus.badRequest),
        reason: 'a legal address must reach the credential check',
      );
    });

    test('a locked account → 429 locked_out', () async {
      // The route's 429 arm was unasserted: the only lockout test drove the
      // REPOSITORY and checked the error string, so nothing anywhere proved
      // the wire contract the mobile client reads.
      repo = InMemoryAdminAuthRepository(
        tokens: tokens,
        throttle: InMemoryLoginThrottle(maxAttempts: 2),
      );
      await repo.ensureSeedAdmin(email: 'a@myweli.ci', password: 'pw12345');
      for (var i = 0; i < 2; i++) {
        await login_route.onRequest(
          ctx({'email': 'a@myweli.ci', 'password': 'wrong'}),
        );
      }
      final locked = await login_route.onRequest(
        ctx({'email': 'a@myweli.ci', 'password': 'pw12345'}),
      );
      expect(locked.statusCode, HttpStatus.tooManyRequests);
      expect(await locked.json(), {'error': 'locked_out'});
    });

    test('A THROTTLE THAT CANNOT ANSWER → 503, not 401 and not 429', () async {
      // Fail closed, with a code of its own. Three distinct wrong answers this
      // guards against: 401 would tell the admin their password is wrong when
      // it is not; 429 would tell an operator someone guessed too often when
      // the truth is that Postgres is sick; and letting it through would remove
      // the only brute-force bound on the staff credential, silently.
      repo = InMemoryAdminAuthRepository(
        tokens: tokens,
        throttle: _BrokenThrottle(),
      );
      await repo.ensureSeedAdmin(email: 'a@myweli.ci', password: 'pw12345');
      final r = await login_route.onRequest(
        ctx({'email': 'a@myweli.ci', 'password': 'pw12345'}),
      );
      expect(r.statusCode, HttpStatus.serviceUnavailable);
      expect(await r.json(), {'error': 'throttle_unavailable'});
      expect(
        r.headers['retry-after'],
        isNotNull,
        reason: 'a retryable outage, not a verdict about the caller',
      );
    });

    test('…and a failed COUNT is 503 too, not a free guess', () async {
      // The subtler half. If bcrypt rejects the password but the store fails to
      // RECORD it, the attempt was never counted — repeatable, and unlimited
      // free guesses for anyone who can break the write.
      repo = InMemoryAdminAuthRepository(
        tokens: tokens,
        throttle: _BrokenThrottle(onlyOnWrite: true),
      );
      await repo.ensureSeedAdmin(email: 'a@myweli.ci', password: 'pw12345');
      final r = await login_route.onRequest(
        ctx({'email': 'a@myweli.ci', 'password': 'wrong'}),
      );
      expect(r.statusCode, HttpStatus.serviceUnavailable);
      expect(await r.json(), {'error': 'throttle_unavailable'});
    });
  });

  group('the composition root wires the SHARED throttle', () {
    // `required` catches a forgotten argument at compile time, but it cannot
    // catch handing over the in-memory implementation in production — which
    // would look correct, compile, pass every behavioural test, and leave the
    // per-instance defect exactly where it was.
    final src = File('lib/src/dependencies.dart').readAsStringSync();

    test('the Postgres branch gets PostgresLoginThrottle', () {
      expect(src, contains('PostgresLoginThrottle(_pool!)'));
      expect(src, contains('throttle: adminLoginThrottle'));
    });

    test('and the daily cron actually calls the prune', () {
      // Found by mutation: removing the prune from the cron left every test
      // green, because the DB suite exercises `prune()` directly and nothing
      // asserted that anything CALLS it. A counter with no decay is the defect
      // the prune exists to prevent, so its absence must not be silent.
      // Since the maintenance cron (docs/design/infra-cron-maintenance.md):
      // the tick is built with the prune, and says its count.
      expect(
        src,
        contains(
          'pruneThrottle: () => pruneAdminLoginThrottle(const Duration(hours: 24))',
        ),
      );
      expect(
        File('lib/src/maintenance/maintenance_tick.dart').readAsStringSync(),
        contains("'throttleRowsPruned'"),
        reason:
            'the count is returned so the operation is observable — a prune '
            'nobody can see is the shape this repo keeps finding',
      );
    });

    test('and it is NOT wrapped in a fail-open decorator', () {
      // The booking limiter is, deliberately. This one must not be: there,
      // every real control still holds without the limiter; here the password
      // and the throttle are the whole control set.
      final block = src.substring(
        src.indexOf('final LoginThrottle adminLoginThrottle'),
        src.indexOf('final AdminAuthRepository adminAuthRepository'),
      );
      expect(block, isNot(contains('FailOpen')));
    });
  });
}

/// A throttle whose store never answers.
class _BrokenThrottle implements LoginThrottle {
  _BrokenThrottle({this.onlyOnWrite = false});

  /// When true, reads succeed and only the COUNT fails — the free-guess path.
  final bool onlyOnWrite;

  @override
  Future<bool> isLocked(String key) async {
    if (onlyOnWrite) return false;
    throw StateError('throttle store is down');
  }

  @override
  Future<void> recordFailure(String key) async =>
      throw StateError('throttle store is down');

  @override
  Future<bool> takeTry(String key) async =>
      throw StateError('throttle store is down');

  @override
  Future<void> reset(String key) async =>
      throw StateError('throttle store is down');
}
