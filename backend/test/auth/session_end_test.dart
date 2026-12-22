import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dart_frog/dart_frog.dart';
import 'package:mocktail/mocktail.dart';
import 'package:myweli_backend/src/admin/admin_auth_repository.dart';
import 'package:myweli_backend/src/admin/admin_user_service.dart';
import 'package:myweli_backend/src/admin/audit_log_repository.dart';
import 'package:myweli_backend/src/admin/disputes_repository.dart';
import 'package:myweli_backend/src/appointments/appointment_repository.dart';
import 'package:myweli_backend/src/auth/auth_repository.dart';
import 'package:myweli_backend/src/auth/provider_auth_repository.dart';
import 'package:myweli_backend/src/auth/tokens.dart';
import 'package:myweli_backend/src/observability/request_middleware.dart';
import 'package:myweli_backend/src/privacy/user_erasure_service.dart';
import 'package:myweli_backend/src/providers_repository.dart';
import 'package:myweli_backend/src/push/device_token_repository.dart';
import 'package:myweli_backend/src/security/origin_front_door.dart';
import 'package:test/test.dart';

import '../../routes/admin/auth/logout.dart' as admin_logout;
import '../../routes/auth/logout.dart' as consumer_logout;
import '../../routes/auth/provider/logout.dart' as provider_logout;
import '../../routes/auth/refresh.dart' as consumer_refresh;
import '../http/observed.dart';

class _MockRequestContext extends Mock implements RequestContext {}

class _MockErasure extends Mock implements UserErasureService {}

/// A device store that cannot answer.
class _FailingDevices extends InMemoryDeviceTokenRepository {
  @override
  Future<int> deleteForUser(String userId) async =>
      throw StateError('storage down');
}

/// One principal's in-memory twin, behind the calls this file needs.
typedef _Twin = ({
  String name,
  SessionLimits limits,
  Future<TokenPair> Function() login,

  /// A second session of the SAME owner, on another device.
  Future<TokenPair> Function() loginAgain,
  Future<RefreshResult> Function(String token) refresh,
  Future<LogoutResult> Function(String token) logout,

  /// Sets the owner's status the way a ban or an operator's SQL does, WITHOUT
  /// deleting a row — so the refresh predicate is tested on its own. Null for
  /// MyWeli Pro, which has no account-level status.
  Future<void> Function(String status)? setOwnerStatus,
});

/// F3 — a session ends (docs/design/backend-session-end.md §6), on the three
/// in-memory twins, on an injected clock so a test steps past 90 days without
/// sleeping; the logout routes; the ban; the per-IP exception. The Postgres
/// twins hold the same table in test/db/postgres_session_end_test.dart.
void main() {
  final tokens = TokenService(secret: 'test-secret');
  late DateTime now;
  DateTime clock() => now;

  setUp(() => now = DateTime.utc(2026, 12, 1, 9));

  var seq = 0;

  _Twin consumer() {
    final repo = InMemoryAuthRepository(
      tokens: tokens,
      echoDevCode: true,
      clock: clock,
    );
    final email = 'se${seq++}@myweli.test';
    Future<TokenPair> signIn() async {
      final code = (await repo.requestEmailOtp(email)).devCode!;
      return (await repo.verifyEmailOtp(email, code)).tokens!;
    }

    String? userId;
    return (
      name: 'consumer',
      limits: kClientSessionLimits,
      login: () async {
        final t = await signIn();
        userId = tokens.verifyAccessToken(t.accessToken)!.subject!;
        return t;
      },
      loginAgain: signIn,
      refresh: repo.refresh,
      logout: repo.logout,
      setOwnerStatus: (status) async {
        (await repo.userById(userId!))!.status = status;
      },
    );
  }

  _Twin provider() {
    final repo = InMemoryProviderAuthRepository(
      tokens: tokens,
      echoDevCode: true,
      clock: clock,
    );
    final n = seq++;
    return (
      name: 'provider',
      limits: kProSessionLimits,
      login: () async => (await repo.register(
        businessName: 'Salon $n',
        businessType: 'salon',
        phoneNumber: '+22507001000$n',
        email: 'sp$n@myweli.test',
        authProvider: 'google',
        googleSub: 'se-g-$n',
      )).tokens!,
      loginAgain: () async => (await repo.loginWithSocial(
        provider: 'google',
        sub: 'se-g-$n',
      )).tokens!,
      refresh: repo.refresh,
      logout: repo.logout,
      setOwnerStatus: null,
    );
  }

  _Twin admin() {
    final repo = InMemoryAdminAuthRepository(tokens: tokens, clock: clock);
    final email = 'sa${seq++}@myweli.test';
    Future<TokenPair> signIn() async =>
        (await repo.login(email, 'secret123')).tokens!;
    String? adminId;
    return (
      name: 'admin',
      limits: kAdminSessionLimits,
      login: () async {
        await repo.ensureSeedAdmin(email: email, password: 'secret123');
        final t = await signIn();
        adminId = tokens.verifyAccessToken(t.accessToken)!.subject!;
        return t;
      },
      loginAgain: signIn,
      refresh: repo.refresh,
      logout: repo.logout,
      setOwnerStatus: (status) async => repo.setStatusForTest(adminId!, status),
    );
  }

  test('the owner\'s limits, pinned (decisions 306–309)', () {
    expect(kClientSessionLimits, (
      idle: const Duration(days: 90),
      absolute: const Duration(days: 365),
    ));
    expect(kProSessionLimits, (
      idle: const Duration(days: 30),
      absolute: const Duration(days: 365),
    ));
    expect(kAdminSessionLimits, (
      idle: const Duration(minutes: 30),
      absolute: const Duration(hours: 12),
    ));
  });

  for (final make in [consumer, provider, admin]) {
    group('in-memory twin: ${make().name}', () {
      test('an unrotated token idle past the limit → expired, refresh_invalid; '
          'nothing rotated, nothing revoked', () async {
        final t = make();
        final first = await t.login();
        final start = now;

        now = start.add(t.limits.idle + const Duration(seconds: 1));
        final r = await t.refresh(first.refreshToken);
        expect(r.outcome, RefreshOutcome.expired);
        expect(r.ok, isFalse);
        expect(r.error, 'refresh_invalid');
        expect(r.tokens, isNull);

        // Back within the limit, the same token still rotates: the refusal
        // neither rotated it (that would make this a grace or a reuse) nor
        // revoked its family (that would make it invalid).
        now = start.add(t.limits.idle - const Duration(seconds: 1));
        expect(
          (await t.refresh(first.refreshToken)).outcome,
          RefreshOutcome.rotated,
        );
      });

      test('the idle limit is inclusive: exactly the limit survives', () async {
        final t = make();
        final first = await t.login();
        now = now.add(t.limits.idle);
        expect(
          (await t.refresh(first.refreshToken)).outcome,
          RefreshOutcome.rotated,
        );
      });

      test('a session past the absolute limit is refused even with a FRESH '
          'token — each child carries the session\'s start', () async {
        final t = make();
        var token = (await t.login()).refreshToken;
        final start = now;
        // Refresh well inside the idle limit, again and again.
        final step = t.limits.idle * 0.9;
        var steps = 0;
        while (true) {
          now = now.add(step);
          steps++;
          final r = await t.refresh(token);
          if (now.difference(start) <= t.limits.absolute) {
            expect(r.outcome, RefreshOutcome.rotated, reason: 'step $steps');
            token = r.tokens!.refreshToken;
            continue;
          }
          // The token presented here is one step old — well inside the idle
          // limit — so only the session's age refuses it.
          expect(r.outcome, RefreshOutcome.expired, reason: 'step $steps');
          expect(r.error, 'refresh_invalid');
          break;
        }
        expect(steps, greaterThan(1), reason: 'children were minted');
      });

      test('a ROTATED token presented past the grace is reuse WHATEVER its '
          'age: the family is revoked, not "expired"', () async {
        final t = make();
        final first = await t.login();
        final child = (await t.refresh(first.refreshToken)).tokens!;

        now = now.add(t.limits.absolute + const Duration(days: 1));
        final r = await t.refresh(first.refreshToken);
        expect(r.outcome, RefreshOutcome.reused);
        expect(r.error, 'refresh_reused');
        expect(
          (await t.refresh(child.refreshToken)).outcome,
          RefreshOutcome.invalid,
          reason: 'the thief\'s branch is revoked',
        );
      });

      test('a rotated token in the grace gets a sibling even when the parent '
          'crossed the idle limit within those seconds', () async {
        final t = make();
        final first = await t.login();
        final start = now;
        now = start.add(t.limits.idle - const Duration(seconds: 10));
        expect(
          (await t.refresh(first.refreshToken)).outcome,
          RefreshOutcome.rotated,
        );
        now = start.add(t.limits.idle + const Duration(seconds: 10));
        final again = await t.refresh(first.refreshToken);
        expect(again.outcome, RefreshOutcome.grace);
        expect(again.ok, isTrue);
      });

      test('logout deletes the whole family — through an ANCESTOR token — and '
          'another family of the same owner survives', () async {
        final t = make();
        final first = await t.login();
        final child = (await t.refresh(first.refreshToken)).tokens!;
        final other = await t.loginAgain();

        final out = await t.logout(first.refreshToken);
        expect(out.revoked, isTrue);
        expect(out.ownerId, isNotNull);
        expect(
          (await t.refresh(child.refreshToken)).outcome,
          RefreshOutcome.invalid,
        );
        expect(
          (await t.refresh(other.refreshToken)).outcome,
          RefreshOutcome.rotated,
          reason: 'the other device stays signed in',
        );
        expect((await t.logout(first.refreshToken)).revoked, isFalse);
      });

      test('logout with an expired token still revokes; an unknown one does '
          'nothing', () async {
        final t = make();
        final first = await t.login();
        now = now.add(t.limits.idle + const Duration(days: 1));
        expect((await t.logout(first.refreshToken)).revoked, isTrue);
        expect(await t.logout('never-issued'), logoutUnknown);
      });

      final setStatus = make().setOwnerStatus;
      if (setStatus != null) {
        test('the predicate alone: a suspended owner\'s surviving rows are '
            'refused — not rotated, not graced, not « reused »', () async {
          final t = make();
          final first = await t.login();
          final child = (await t.refresh(first.refreshToken)).tokens!;
          await t.setOwnerStatus!(t.name == 'admin' ? 'disabled' : 'banned');

          // Unrotated.
          expect(
            (await t.refresh(child.refreshToken)).outcome,
            RefreshOutcome.suspended,
          );
          // Rotated, in the grace: no sibling.
          final graced = await t.refresh(first.refreshToken);
          expect(graced.outcome, RefreshOutcome.suspended);
          expect(graced.error, 'refresh_invalid');
          // Rotated, past the grace: not taken for theft.
          now = now.add(kRefreshReuseGrace + const Duration(seconds: 1));
          expect(
            (await t.refresh(first.refreshToken)).outcome,
            RefreshOutcome.suspended,
          );

          // The family was left alone: restored, the child still rotates.
          await t.setOwnerStatus!('active');
          expect(
            (await t.refresh(child.refreshToken)).outcome,
            RefreshOutcome.rotated,
          );
        });
      }
    });
  }

  group('a client ban (setStatus)', () {
    late InMemoryAuthRepository repo;
    late String id;
    Future<TokenPair> signIn() async {
      final code = (await repo.requestEmailOtp('ban@myweli.test')).devCode!;
      return (await repo.verifyEmailOtp('ban@myweli.test', code)).tokens!;
    }

    setUp(() async {
      repo = InMemoryAuthRepository(
        tokens: tokens,
        echoDevCode: true,
        clock: clock,
      );
      final t = await signIn();
      id = tokens.verifyAccessToken(t.accessToken)!.subject!;
    });

    test('deletes every family of the client and says how many rows went; '
        'another client is untouched', () async {
      final a = await signIn();
      await repo.refresh(a.refreshToken); // a family of two rows
      final code = (await repo.requestEmailOtp('keep@myweli.test')).devCode!;
      final keep = (await repo.verifyEmailOtp(
        'keep@myweli.test',
        code,
      )).tokens!;

      final changed = await repo.setStatus(id, 'banned');
      expect(changed!.user.status, 'banned');
      // The setUp session (1 row) + `a` and its child (2 rows).
      expect(changed.sessionsEnded, 3);
      expect(
        (await repo.refresh(a.refreshToken)).outcome,
        RefreshOutcome.invalid,
      );
      expect(
        (await repo.refresh(keep.refreshToken)).outcome,
        RefreshOutcome.rotated,
      );
    });

    test('lifting the ban deletes a row minted in a race with it', () async {
      await repo.setStatus(id, 'banned');
      // The race: a sign-in that read « active » before the ban committed.
      (await repo.userById(id))!.status = 'active';
      final raced = await signIn();
      (await repo.userById(id))!.status = 'banned';

      final lifted = await repo.setStatus(id, 'active');
      expect(lifted!.sessionsEnded, 1);
      expect(
        (await repo.refresh(raced.refreshToken)).outcome,
        RefreshOutcome.invalid,
      );
    });

    test('« active » on an active client deletes nothing — no « sign out '
        'everywhere » under the name of an unban', () async {
      final a = await signIn();
      final changed = await repo.setStatus(id, 'active');
      expect(changed!.sessionsEnded, 0);
      expect(
        (await repo.refresh(a.refreshToken)).outcome,
        RefreshOutcome.rotated,
      );
    });

    test('an unknown id → null', () async {
      expect(await repo.setStatus('nobody', 'banned'), isNull);
    });
  });

  group('the ban service: sessions and devices, audited', () {
    test('a ban removes the client\'s devices and records both counts; an '
        'unban removes no device', () async {
      final audit = InMemoryAuditLogRepository();
      final auth = InMemoryAuthRepository(
        tokens: tokens,
        echoDevCode: true,
        clock: clock,
        audit: audit,
      );
      final code = (await auth.requestEmailOtp('dev@myweli.test')).devCode!;
      final t = (await auth.verifyEmailOtp('dev@myweli.test', code)).tokens!;
      final id = tokens.verifyAccessToken(t.accessToken)!.subject!;
      final devices = InMemoryDeviceTokenRepository();
      for (final token in ['d1', 'd2']) {
        await devices.upsert(
          token: token,
          userId: id,
          role: 'user',
          platform: 'android',
        );
      }
      await devices.upsert(
        token: 'other',
        userId: 'someone_else',
        role: 'user',
        platform: 'ios',
      );
      final svc = AdminUserService(
        auth,
        InMemoryAppointmentRepository(),
        audit,
        _MockErasure(),
        devices,
        providers: InMemoryProvidersRepository([]),
        disputes: InMemoryDisputesRepository(),
        adminAuth: InMemoryAdminAuthRepository(tokens: tokens),
        reviewSignInOpen: false,
      );

      expect((await svc.ban('admin_1', id, 'abus')).ok, isTrue);
      expect(await devices.tokensForUser(id), isEmpty);
      expect(await devices.tokensForUser('someone_else'), ['other']);
      final ban = (await audit.list()).items.single;
      expect(ban['action'], 'user.ban');
      expect(ban['metadata'], {'sessionsEnded': 1, 'devicesRemoved': 2});

      await devices.upsert(
        token: 'd3',
        userId: id,
        role: 'user',
        platform: 'android',
      );
      expect((await svc.unban('admin_1', id)).ok, isTrue);
      expect(await devices.tokensForUser(id), ['d3']);
      final unban = (await audit.list()).items.firstWhere(
        (e) => e['action'] == 'user.unban',
      );
      expect(unban['metadata'], {'sessionsEnded': 0});
    });
  });

  group('the ban service when the device store fails', () {
    test('the ban still answers ok and is audited, devicesRemoved null, and '
        'one line names the failure by its type only', () async {
      final audit = InMemoryAuditLogRepository();
      final auth = InMemoryAuthRepository(
        tokens: tokens,
        echoDevCode: true,
        clock: clock,
        audit: audit,
      );
      final code = (await auth.requestEmailOtp('fail@myweli.test')).devCode!;
      final t = (await auth.verifyEmailOtp('fail@myweli.test', code)).tokens!;
      final id = tokens.verifyAccessToken(t.accessToken)!.subject!;
      final svc = AdminUserService(
        auth,
        InMemoryAppointmentRepository(),
        audit,
        _MockErasure(),
        _FailingDevices(),
        providers: InMemoryProvidersRepository([]),
        disputes: InMemoryDisputesRepository(),
        adminAuth: InMemoryAdminAuthRepository(tokens: tokens),
        reviewSignInOpen: false,
      );

      final lines = <String>[];
      final r = await runZoned(
        () => svc.ban('admin_1', id, 'abus'),
        zoneSpecification: ZoneSpecification(
          print: (_, _, _, line) => lines.add(line),
        ),
      );
      expect(r.ok, isTrue);
      final ban = (await audit.list()).items.single;
      expect(ban['action'], 'user.ban');
      expect(ban['metadata'], {'sessionsEnded': 1, 'devicesRemoved': null});
      expect(lines, ['ban_devices_delete_failed type=StateError']);
      expect(lines.single, isNot(contains('storage down')));
    });
  });

  group('the logout routes', () {
    Request post(String path, Object? body) => Request.post(
      Uri.parse('http://localhost$path'),
      body: body is String ? body : jsonEncode(body),
    );

    Future<(Response, List<String>)> run(
      FutureOr<Response> Function() handler,
    ) async {
      final lines = <String>[];
      final res = await runZoned(
        () async => handler(),
        zoneSpecification: ZoneSpecification(
          print: (_, _, _, line) => lines.add(line),
        ),
      );
      return (res, lines);
    }

    RequestContext ctx(Request request, Map<Type, Object> reads) {
      final c = _MockRequestContext();
      when(() => c.request).thenReturn(request);
      when(() => c.read<RequestId>()).thenReturn(const RequestId('req-l1'));
      for (final MapEntry(:key, :value) in reads.entries) {
        switch (key) {
          case const (AuthRepository):
            when(
              () => c.read<AuthRepository>(),
            ).thenReturn(value as AuthRepository);
          case const (ProviderAuthRepository):
            when(
              () => c.read<ProviderAuthRepository>(),
            ).thenReturn(value as ProviderAuthRepository);
          case const (AdminAuthRepository):
            when(
              () => c.read<AdminAuthRepository>(),
            ).thenReturn(value as AdminAuthRepository);
          case const (AuditLogRepository):
            when(
              () => c.read<AuditLogRepository>(),
            ).thenReturn(value as AuditLogRepository);
        }
      }
      return c;
    }

    final routes = <(String, Handler, String)>[
      ('/auth/logout', consumer_logout.onRequest, 'consumer'),
      ('/auth/provider/logout', provider_logout.onRequest, 'provider'),
      ('/admin/auth/logout', admin_logout.onRequest, 'admin'),
    ];

    for (final (path, route, principal) in routes) {
      test('$path: 204 and outcome=revoked, then 204 and outcome=unknown — '
          'no oracle, and no token in the log', () async {
        final audit = InMemoryAuditLogRepository();
        final repo = switch (principal) {
          'consumer' => InMemoryAuthRepository(
            tokens: tokens,
            echoDevCode: true,
            clock: clock,
          ),
          'provider' => InMemoryProviderAuthRepository(
            tokens: tokens,
            echoDevCode: true,
            clock: clock,
          ),
          _ => InMemoryAdminAuthRepository(tokens: tokens, clock: clock),
        };
        final TokenPair pair;
        switch (repo) {
          case final InMemoryAuthRepository r:
            final code = (await r.requestEmailOtp('rt@myweli.test')).devCode!;
            pair = (await r.verifyEmailOtp('rt@myweli.test', code)).tokens!;
          case final InMemoryProviderAuthRepository r:
            pair = (await r.register(
              businessName: 'Route',
              businessType: 'salon',
              phoneNumber: '+2250700999999',
              email: 'rt@myweli.test',
              authProvider: 'google',
              googleSub: 'rt-g',
            )).tokens!;
          case final InMemoryAdminAuthRepository r:
            await r.ensureSeedAdmin(
              email: 'rt@myweli.test',
              password: 'secret123',
            );
            pair = (await r.login('rt@myweli.test', 'secret123')).tokens!;
          default:
            fail('no repository');
        }
        final reads = <Type, Object>{
          switch (principal) {
            'consumer' => AuthRepository,
            'provider' => ProviderAuthRepository,
            _ => AdminAuthRepository,
          }: repo,
          AuditLogRepository: audit,
        };

        final (res, lines) = await run(
          () => route(
            ctx(post(path, {'refreshToken': pair.refreshToken}), reads),
          ),
        );
        expect(res.statusCode, HttpStatus.noContent);
        expect(await res.body(), isEmpty);
        expect(lines, [
          'INFO: auth_logout principal=$principal outcome=revoked '
              'request_id=req-l1',
        ]);

        final (again, againLines) = await run(
          () => route(
            ctx(post(path, {'refreshToken': pair.refreshToken}), reads),
          ),
        );
        expect(again.statusCode, HttpStatus.noContent);
        expect(againLines, [
          'INFO: auth_logout principal=$principal outcome=unknown '
              'request_id=req-l1',
        ]);
        for (final line in [...lines, ...againLines]) {
          expect(line, isNot(contains(pair.refreshToken)));
          expect(line, isNot(contains(tokens.hashToken(pair.refreshToken))));
        }

        // The admin's sign-out is audited once — the second, unknown, is not.
        final entries = (await audit.list()).items;
        if (principal == 'admin') {
          expect(entries, hasLength(1));
          final sub = tokens.verifyAccessToken(pair.accessToken)!.subject!;
          expect(entries.single['action'], 'admin.logout');
          expect(entries.single['actorAdminId'], sub);
          expect(entries.single['targetType'], 'admin');
          expect(entries.single['targetId'], sub);
          expect(entries.single['metadata'], isEmpty);
        } else {
          expect(entries, isEmpty);
        }
      });

      test('$path: a malformed body → 400 invalid_body; GET → 405', () async {
        for (final body in <Object?>[
          <String, Object?>{},
          {'refreshToken': ''},
          {'refreshToken': '   '},
          'not json',
          <Object?>[],
        ]) {
          // No repository: the body is refused before any is read.
          final res = await route(ctx(post(path, body), const {}));
          expect(res.statusCode, HttpStatus.badRequest, reason: '$body');
          expect(
            (jsonDecode(await res.body()) as Map)['error'],
            'invalid_body',
          );
        }
        final nonText = await observed(
          route,
          ctx(post(path, {'refreshToken': 12345}), const {}),
        );
        expect(nonText.statusCode, HttpStatus.badRequest);
        expect(
          (jsonDecode(await nonText.body()) as Map)['error'],
          'invalid_body',
        );

        final get = await route(
          ctx(Request.get(Uri.parse('http://localhost$path')), const {}),
        );
        expect(get.statusCode, HttpStatus.methodNotAllowed);
      });
    }
  });

  group('the refresh route logs the two new outcomes', () {
    test('expired and suspended → 401 refresh_invalid, told apart only in '
        'the log line', () async {
      final repo = InMemoryAuthRepository(
        tokens: tokens,
        echoDevCode: true,
        clock: clock,
      );
      Future<TokenPair> signIn() async {
        final code = (await repo.requestEmailOtp('lg@myweli.test')).devCode!;
        return (await repo.verifyEmailOtp('lg@myweli.test', code)).tokens!;
      }

      Future<(int, String, List<String>)> refresh(String token) async {
        final c = _MockRequestContext();
        when(() => c.request).thenReturn(
          Request.post(
            Uri.parse('http://localhost/auth/refresh'),
            body: jsonEncode({'refreshToken': token}),
          ),
        );
        when(() => c.read<AuthRepository>()).thenReturn(repo);
        when(() => c.read<RequestId>()).thenReturn(const RequestId('req-r'));
        final lines = <String>[];
        final res = await runZoned(
          () => consumer_refresh.onRequest(c),
          zoneSpecification: ZoneSpecification(
            print: (_, _, _, line) => lines.add(line),
          ),
        );
        final error =
            (jsonDecode(await res.body()) as Map)['error'] as String? ?? '';
        return (res.statusCode, error, lines);
      }

      final old = await signIn();
      now = now.add(kClientSessionLimits.idle + const Duration(seconds: 1));
      final (s1, e1, l1) = await refresh(old.refreshToken);
      expect((s1, e1), (HttpStatus.unauthorized, 'refresh_invalid'));
      expect(l1, [
        'INFO: auth_refresh principal=consumer outcome=expired request_id=req-r',
      ]);

      final fresh = await signIn();
      final id = tokens.verifyAccessToken(fresh.accessToken)!.subject!;
      (await repo.userById(id))!.status = 'banned';
      final (s2, e2, l2) = await refresh(fresh.refreshToken);
      expect((s2, e2), (HttpStatus.unauthorized, 'refresh_invalid'));
      expect(l2, [
        'INFO: auth_refresh principal=consumer outcome=suspended '
            'request_id=req-r',
      ]);
    });
  });

  group('the per-IP limit (decision 311)', () {
    test('the three logout paths are outside it, matched exactly', () {
      for (final path in [
        '/auth/logout',
        '/auth/provider/logout',
        '/admin/auth/logout',
      ]) {
        expect(isIpLimitedPath(path), isFalse, reason: path);
      }
    });

    test('everything else under the prefixes is still inside it', () {
      for (final path in [
        '/auth/refresh',
        '/auth/provider/refresh',
        '/admin/auth/refresh',
        '/admin/auth/login',
        '/auth/email/otp/request',
        '/auth/logoutx',
        '/auth/logout/',
        '/auth/logout/extra',
        '/admin/auth/logout2',
        '/me/email/otp/request',
      ]) {
        expect(isIpLimitedPath(path), isTrue, reason: path);
      }
    });
  });
}
