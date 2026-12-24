@Tags(['postgres'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:myweli_backend/src/access/membership_repository.dart';
import 'package:myweli_backend/src/access/membership_service.dart';
import 'package:myweli_backend/src/admin/admin_user_service.dart';
import 'package:myweli_backend/src/admin/audit_log_repository.dart';
import 'package:myweli_backend/src/admin/dispute_service.dart';
import 'package:myweli_backend/src/auth/auth_repository.dart';
import 'package:myweli_backend/src/auth/provider_auth_repository.dart';
import 'package:myweli_backend/src/auth/tokens.dart';
import 'package:myweli_backend/src/clients/clients_repository.dart';
import 'package:myweli_backend/src/clients/clients_service.dart';
import 'package:myweli_backend/src/clients/provider_audit_log.dart';
import 'package:myweli_backend/src/db/database.dart';
import 'package:myweli_backend/src/db/migrations.dart';
import 'package:myweli_backend/src/db/postgres_admin_auth_repository.dart';
import 'package:myweli_backend/src/db/postgres_appointment_repository.dart';
import 'package:myweli_backend/src/db/postgres_audit_log_repository.dart';
import 'package:myweli_backend/src/db/postgres_auth_repository.dart';
import 'package:myweli_backend/src/db/postgres_device_token_repository.dart';
import 'package:myweli_backend/src/db/postgres_disputes_repository.dart';
import 'package:myweli_backend/src/db/postgres_login_throttle.dart';
import 'package:myweli_backend/src/db/postgres_providers_repository.dart';
import 'package:myweli_backend/src/deposit_service.dart';
import 'package:myweli_backend/src/favorites_repository.dart';
import 'package:myweli_backend/src/notifications/notification_prefs_repository.dart';
import 'package:myweli_backend/src/notifications/notifications_repository.dart';
import 'package:myweli_backend/src/privacy/user_erasure_service.dart';
import 'package:myweli_backend/src/reviews_repository.dart';
import 'package:myweli_backend/src/storage/storage_service.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import '../admin/last_suspension_contract.dart';
import '../admin/verify_password_contract.dart';
import '../auth/admin_clients_auth_contract.dart';

/// The Clients page's account stores against a real Postgres
/// (docs/design/admin-clients-page-erase.md §8.2): the three contracts, and
/// what memory cannot attest — one transaction, its locks, its retry.
///
/// **On a database of its own**, created and dropped here, as
/// `postgres_session_end_test.dart`: another file empties `users` while this
/// one runs.
void main() {
  final url = Platform.environment['DATABASE_URL'];
  if (url == null || url.isEmpty) {
    test(
      'postgres admin clients auth (skipped — set DATABASE_URL to run)',
      () {},
      skip: 'requires DATABASE_URL',
    );
    return;
  }

  late Pool<void> pool;

  /// The test's own hands: it holds a lock, plays the other side, and probes.
  late Pool<void> side;
  final run = DateTime.now().microsecondsSinceEpoch;
  final ownDb = 'myweli_clients_auth_$run';
  final tokens = TokenService(secret: 'test-secret');
  var seq = 0;

  setUpAll(() async {
    final admin = createPool(url);
    await admin.execute('CREATE DATABASE $ownDb');
    await admin.close();
    final own = Uri.parse(url).replace(path: '/$ownDb').toString();
    pool = createPool(own);
    side = createPool(own);
    await withSchemaLock(pool, () => runMigrations(pool));
  });

  tearDownAll(() async {
    await pool.close();
    await side.close();
    final admin = createPool(url);
    await admin.execute('DROP DATABASE IF EXISTS $ownDb WITH (FORCE)');
    await admin.close();
  });

  // Lazily: declared before setUpAll opens the pools.
  late final repo = PostgresAuthRepository(
    pool,
    tokens: tokens,
    echoDevCode: true,
  );
  late final audit = PostgresAuditLogRepository(pool);

  Future<void> sql(Session on, String query, Map<String, Object?> p) =>
      on.execute(Sql.named(query), parameters: p);

  group('the accounts\' store contract', () {
    adminClientsAuthContract(
      repo: () => repo,
      audit: () => audit,
      storeAddress: (id, email) => sql(
        pool,
        'UPDATE users SET email = @e, email_verified = false WHERE id = @id',
        {'id': id, 'e': email},
      ),
      forceStatus: (id, status) => sql(
        pool,
        'UPDATE users SET status = @s WHERE id = @id',
        {'id': id, 's': status},
      ),
    );
  });

  group('the last suspension\'s contract', () {
    lastSuspensionContract(
      repo: () => audit,
      plant: (action, targetId, {targetType = 'user', reason}) async {
        // Ids that sort against the dates, so the order is the dates'.
        final k = seq++;
        final at = DateTime.utc(2027).add(Duration(minutes: k));
        await sql(
          pool,
          'INSERT INTO audit_log (id, actor_admin_id, action, target_type, '
          'target_id, reason, metadata, created_at) VALUES (@id, @actor, '
          "@action, @tt, @ti, @reason, '{}', @at)",
          {
            'id': 'audit_${(99999 - k).toString().padLeft(5, '0')}',
            'actor': 'admin_1',
            'action': action,
            'tt': targetType,
            'ti': targetId,
            'reason': reason,
            'at': at,
          },
        );
        return at;
      },
    );
  });

  group('the password check\'s contract', () {
    late ProbedThrottle throttle;
    setUp(() => throttle = ProbedThrottle(PostgresLoginThrottle(pool)));
    verifyPasswordContract(
      repo: () =>
          PostgresAdminAuthRepository(pool, tokens: tokens, throttle: throttle),
      throttle: () => throttle,
      idOf: (email) async =>
          (await pool.execute(
                Sql.named('SELECT id FROM admins WHERE email = @e'),
                parameters: {'e': email},
              )).first[0]!
              as String,
      disable: (id) => sql(
        pool,
        "UPDATE admins SET status = 'disabled' WHERE id = @id",
        {'id': id},
      ),
    );
  });

  // --- One transaction, its locks, its retry -------------------------------

  AuditEntry line(String action, String id, {int? ended}) => (
    actorAdminId: 'admin_1',
    action: action,
    targetType: 'user',
    targetId: id,
    reason: null,
    metadata: {'sessionsEnded': ?ended},
  );

  Future<List<String>> actionsOn(String id) async => [
    for (final r in await pool.execute(
      Sql.named('SELECT action FROM audit_log WHERE target_id = @id'),
      parameters: {'id': id},
    ))
      r[0]! as String,
  ];

  Future<int> sessionsOf(String id) async =>
      (await pool.execute(
            Sql.named(
              'SELECT count(*)::int FROM refresh_tokens WHERE user_id = @id',
            ),
            parameters: {'id': id},
          )).first[0]!
          as int;

  /// An account with a proven address and a number.
  Future<({String id, String email, String phone})> client() async {
    final k = seq++;
    final email = 'race$k-$run@example.test';
    final phone = '+22507${((run + k) % 100000000).toString().padLeft(8, '0')}';
    final code = (await repo.requestEmailOtp(email)).devCode!;
    final id = (await repo.verifyEmailOtp(email, code)).user!.id;
    await repo.updateUser(id, phone: phone);
    return (id: id, email: email, phone: phone);
  }

  /// Completes [gates] when the test ends, whatever happened: a failed premise
  /// must not leave a transaction open, or closing its pool waits for ever.
  void releaseAtEnd(List<Completer<void>> gates) => addTearDown(() {
    for (final g in gates) {
      if (!g.isCompleted) g.complete();
    }
  });

  /// Waits until [count] statements like [pattern] wait on a lock in this
  /// file's own database.
  Future<void> blockedOn(String pattern, {int count = 1}) async {
    for (var i = 0; i < 500; i++) {
      final w = await side.execute(
        Sql.named(
          'SELECT count(*)::int FROM pg_stat_activity '
          "WHERE datname = current_database() AND wait_event_type = 'Lock' "
          'AND query LIKE @q',
        ),
        parameters: {'q': pattern},
      );
      if (w.first[0] == count) return;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    fail('the premise: $count blocked on « $pattern »');
  }

  /// [f]'s value, or a failure that says a client would have read a 500.
  Future<T> no500<T>(Future<T> f, String who) async {
    try {
      return await f;
    } on Object catch (e) {
      fail('$who threw (${e is ServerException ? e.code : e.runtimeType})');
    }
  }

  /// The end of a transaction this test plays by hand: true when it committed,
  /// false when it was the one Postgres aborted. That happens on a machine so
  /// slow that the call under test had looked for a deadlock before there was
  /// one; the call then succeeds, which is what is asked of it.
  Future<bool> committed(Future<void> played) async {
    try {
      await played;
      return true;
    } on ServerException catch (e) {
      if (e.code != '40P01') rethrow;
      return false;
    }
  }

  /// Runs [hold] in a transaction of `side`, answers once it has run, and
  /// keeps the transaction open until [release] completes; `done` is its end.
  Future<({Future<void> done, Completer<void> release})> holding(
    Future<void> Function(Session tx) hold, {
    Future<void> Function(Session tx)? then,
  }) async {
    final held = Completer<void>();
    final release = Completer<void>();
    releaseAtEnd([release]);
    final done = side.runTx((tx) async {
      await hold(tx);
      held.complete();
      await release.future;
      if (then != null) await then(tx);
    });
    await held.future;
    return (done: done, release: release);
  }

  group('the change and its line are one transaction', () {
    // The contract's failing line cannot tell an insert inside the transaction
    // from one sent beside it: both throw, and the change is rolled back.
    // Here the line is good and the COMMIT fails.
    setUpAll(() async {
      await pool.execute(
        r'CREATE FUNCTION mw_test_no_commit() RETURNS trigger '
        r"LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'no commit'; END $$",
      );
      await pool.execute(
        'CREATE CONSTRAINT TRIGGER mw_test_no_commit '
        'AFTER UPDATE OR DELETE ON users DEFERRABLE INITIALLY DEFERRED '
        "FOR EACH ROW WHEN (OLD.name = 'no-commit') "
        'EXECUTE FUNCTION mw_test_no_commit()',
      );
    });

    for (final (name, act) in [
      (
        'setStatus',
        (String id) => repo.setStatus(
          id,
          'banned',
          audit: (n) => line('user.ban', id, ended: n),
        ),
      ),
      (
        'deleteUser',
        (String id) => repo.deleteUser(id, audit: line('user.erase', id)),
      ),
    ]) {
      test('$name: the commit fails, and no line is left', () async {
        final c = await client();
        await repo.updateUser(c.id, name: 'no-commit');
        await expectLater(act(c.id), throwsA(isA<ServerException>()));
        expect((await repo.userById(c.id))!.status, 'active');
        expect(await sessionsOf(c.id), 1);
        expect(await actionsOn(c.id), isEmpty);
      });
    }
  });

  group('two at once', () {
    Future<List<bool>> eraseTwice(String id) => Future.wait([
      for (var i = 0; i < 2; i++)
        repo.deleteUser(id, audit: line('user.erase', id)),
    ]);

    test('two erases: one true, one false, one line', () async {
      final c = await client();
      expect(await eraseTwice(c.id), unorderedEquals([true, false]));
      expect(await actionsOn(c.id), ['user.erase']);
    });

    test('two erases, both waiting on the account: the same', () async {
      final c = await client();
      final held = await holding(
        (tx) => sql(tx, 'SELECT 1 FROM users WHERE id = @id FOR UPDATE', {
          'id': c.id,
        }),
      );
      final both = eraseTwice(c.id);
      await blockedOn('%FROM users WHERE id = %', count: 2);
      held.release.complete();
      await held.done;
      expect(await both, unorderedEquals([true, false]));
      expect(await actionsOn(c.id), ['user.erase']);
    });

    test('two bans, both waiting on the account: one line', () async {
      final c = await client();
      final held = await holding(
        (tx) => sql(tx, 'SELECT 1 FROM users WHERE id = @id FOR UPDATE', {
          'id': c.id,
        }),
      );
      final both = Future.wait([
        for (var i = 0; i < 2; i++)
          repo.setStatus(
            c.id,
            'banned',
            audit: (n) => line('user.ban', c.id, ended: n),
          ),
      ]);
      await blockedOn('%users%', count: 2);
      held.release.complete();
      await held.done;
      expect(
        [for (final r in await both) r!.user.status],
        ['banned', 'banned'],
      );
      expect(await actionsOn(c.id), ['user.ban']);
    });
  });

  // A sign-in reads « active », the ban commits, the sign-in commits: its row
  // is there, and useless. docs/design/backend-session-end.md §3.3.
  group('a ban and a sign-in at once', () {
    Future<StatusChange?> set(String id, String status) => repo.setStatus(
      id,
      status,
      audit: (n) =>
          line(status == 'banned' ? 'user.ban' : 'user.unban', id, ended: n),
    );

    test('no session that works, and none left once lifted', () async {
      final c = await client();
      final code = (await repo.requestEmailOtp(c.email)).devCode!;
      final signIn = repo.verifyEmailOtp(c.email, code);
      final ban = set(c.id, 'banned');
      final v = await no500(signIn, 'the sign-in');
      await no500(ban, 'the ban');
      if (v.ok) {
        expect((await repo.refresh(v.tokens!.refreshToken)).ok, isFalse);
      }
      await set(c.id, 'active');
      expect(await sessionsOf(c.id), 0);
      expect(
        await actionsOn(c.id),
        unorderedEquals(['user.ban', 'user.unban']),
      );
    });

    test('the sign-in commits after the ban: its session is refused, and the '
        'lifting deletes it and says so', () async {
      final c = await client();
      final token = 'late-$run';
      final held = await holding(
        (tx) => sql(
          tx,
          'INSERT INTO refresh_tokens '
          '(token_hash, user_id, role, family_id, family_started_at) '
          "VALUES (@h, @u, 'user', @f, now())",
          {'h': tokens.hashToken(token), 'u': c.id, 'f': 'fam_late_$run'},
        ),
      );
      expect((await set(c.id, 'banned'))!.sessionsEnded, 1);
      held.release.complete();
      await held.done;
      expect(await sessionsOf(c.id), 1, reason: 'the premise: it came after');
      expect((await repo.refresh(token)).outcome, RefreshOutcome.suspended);
      expect((await set(c.id, 'active'))!.sessionsEnded, 1);
      expect(await sessionsOf(c.id), 0);
      final unban = (await pool.execute(
        Sql.named(
          'SELECT metadata FROM audit_log '
          "WHERE target_id = @id AND action = 'user.unban'",
        ),
        parameters: {'id': c.id},
      )).single[0];
      expect(unban is String ? jsonDecode(unban) : unban, {'sessionsEnded': 1});
    });
  });

  test('a ban that began first and got the account second is dated after the '
      'lifting it follows: not lifted', () async {
    final c = await client();
    Future<void> set(String status) => repo.setStatus(
      c.id,
      status,
      audit: (n) =>
          line(status == 'banned' ? 'user.ban' : 'user.unban', c.id, ended: n),
    );
    await set('banned');
    // `side` plays the second ban: it has begun, not yet asked for the account.
    final held = await holding(
      (tx) => sql(tx, 'SELECT now(), @id::text', {'id': c.id}),
      then: (tx) async {
        await sql(tx, "UPDATE users SET status = 'banned' WHERE id = @id", {
          'id': c.id,
        });
        await PostgresAuditLogRepository.insert(tx, line('user.ban', c.id));
      },
    );
    await set('active');
    expect((await audit.lastSuspension(c.id))!.liftedAt, isNotNull);
    held.release.complete();
    await held.done;
    expect((await repo.userById(c.id))!.status, 'banned');
    expect((await audit.lastSuspension(c.id))!.liftedAt, isNull);
  });

  group('an erase and the account\'s other requests at once', () {
    test('a session renewal has its row and waits on the account, the erase '
        'goes for that row: no 500', () async {
      final c = await client();
      final code = (await repo.requestEmailOtp(c.email)).devCode!;
      final session = (await repo.verifyEmailOtp(c.email, code)).tokens!;
      final held = await holding(
        (tx) => sql(tx, 'SELECT 1 FROM users WHERE id = @id FOR UPDATE', {
          'id': c.id,
        }),
        then: (tx) => sql(tx, 'DELETE FROM users WHERE id = @id', {'id': c.id}),
      );
      final renewal = repo.refresh(session.refreshToken);
      await blockedOn('INSERT INTO refresh_tokens%');
      held.release.complete();
      final (r, erased) = await (
        no500(renewal, 'the renewal'),
        committed(held.done),
      ).wait;
      if (erased) {
        expect(r.outcome, RefreshOutcome.invalid);
        expect(await repo.userById(c.id), isNull);
      }
    });

    test('a Google sign-in read the account before the erase: it is run again, '
        'and gets an account of its own', () async {
      final sub = 'sub-erased-$run';
      Future<OtpVerifyResult> google() =>
          repo.loginWithSocial(provider: 'google', sub: sub);
      final id = (await google()).user!.id;
      final held = await holding(
        (tx) => sql(tx, 'DELETE FROM users WHERE id = @id', {'id': id}),
      );
      final signIn = google();
      await blockedOn('INSERT INTO refresh_tokens%');
      held.release.complete();
      await held.done;
      final r = await no500(signIn, 'the sign-in');
      expect(r.ok, isTrue);
      expect(r.user!.id, isNot(id));
      expect(await repo.userById(id), isNull);
    });
  });

  // A code sign-in locks the code, then the account; an erase locks the
  // account, then the codes. Postgres aborts one of the two.
  group('an erase and a code sign-in at the same address', () {
    for (final audited in [true, false]) {
      final how = audited ? 'by the console' : 'as DELETE /me';
      Future<bool> erase(String id) =>
          repo.deleteUser(id, audit: audited ? line('user.erase', id) : null);
      final lines = audited ? ['user.erase'] : <String>[];

      for (final signInFirst in [true, false]) {
        test('$how, together, ${signInFirst ? 'the sign-in' : 'the erase'} '
            'first: no 500, the account gone', () async {
          for (var i = 0; i < 2; i++) {
            final c = await client();
            final code = (await repo.requestEmailOtp(c.email)).devCode!;
            late final Future<OtpVerifyResult> signIn;
            late final Future<bool> erasure;
            if (signInFirst) {
              signIn = repo.verifyEmailOtp(c.email, code);
              erasure = erase(c.id);
            } else {
              erasure = erase(c.id);
              signIn = repo.verifyEmailOtp(c.email, code);
            }
            // Both awaited together: a throw of either is read, not lost.
            final (gone, _) = await (
              no500(erasure, 'the erase'),
              no500(signIn, 'the sign-in'),
            ).wait;
            expect(gone, isTrue);
            expect(await repo.userById(c.id), isNull);
            expect(await actionsOn(c.id), lines);
          }
        });
      }

      // Held, the erase aborted: it waits first, so Postgres's check fires in
      // it. `side` plays the sign-in.
      for (final (kind, table, key) in [
        ('e-mail', 'email_otp_codes', 'email'),
        ('phone', 'otp_codes', 'phone_number'),
      ]) {
        test('$how, the erase waits on the $kind code while the sign-in goes '
            'for the account: the erase is run again', () async {
          final c = await client();
          final address = kind == 'phone' ? c.phone : c.email;
          await (kind == 'phone'
              ? repo.requestOtp(address)
              : repo.requestEmailOtp(address));
          final held = await holding(
            (tx) =>
                sql(tx, 'DELETE FROM $table WHERE $key = @k', {'k': address}),
            then: (tx) => sql(
              tx,
              'SELECT 1 FROM users WHERE id = @id FOR KEY SHARE',
              {'id': c.id},
            ),
          );
          final erasure = erase(c.id);
          await blockedOn('DELETE FROM $table%');
          held.release.complete();
          final (gone, _) = await (
            no500(erasure, 'the erase'),
            committed(held.done),
          ).wait;
          expect(gone, isTrue);
          expect(await repo.userById(c.id), isNull);
          expect(await actionsOn(c.id), lines);
        });
      }

      // Held, the sign-in aborted. The erase is the real one: `side` holds the
      // account's PHONE code, which it deletes before the e-mail one, so it
      // has the account and not yet the code the sign-in holds.
      test(
        '$how, the e-mail sign-in waits on the account while the erase goes '
        'for its code: the sign-in is run again, and finds no code',
        () async {
          final c = await client();
          await repo.requestOtp(c.phone);
          final code = (await repo.requestEmailOtp(c.email)).devCode!;
          final held = await holding(
            (tx) => sql(
              tx,
              'SELECT 1 FROM otp_codes WHERE phone_number = @p FOR UPDATE',
              {'p': c.phone},
            ),
          );
          final erasure = erase(c.id);
          await blockedOn('DELETE FROM otp_codes%');
          final signIn = repo.verifyEmailOtp(c.email, code);
          await blockedOn('INSERT INTO refresh_tokens%');
          held.release.complete();
          final (gone, v, _) = await (
            no500(erasure, 'the erase'),
            no500(signIn, 'the sign-in'),
            held.done,
          ).wait;
          expect(gone, isTrue);
          // Run again, it finds no code. On a machine slow enough for the erase
          // to be the one aborted, it succeeds and its session goes after it.
          if (!v.ok) expect(v.error, 'otp_none');
          expect(await sessionsOf(c.id), 0);
          expect(await repo.userById(c.id), isNull);
          expect(await actionsOn(c.id), lines);
        },
      );
    }

    // `side` plays the erase: the phone code is the first it deletes, so the
    // real one cannot be stopped between the account and that code.
    test('the phone sign-in waits on the account while the erase goes for its '
        'code: the sign-in is run again, no 500', () async {
      // The account that PROVED the number: the only one a phone code opens
      // (docs/design/phone-number-one-account.md §3.2). `client()` types its
      // number, and a typed number's account is not read by the sign-in, so
      // that account would not be waited on at all.
      final phone =
          '+22501${((run + seq++) % 100000000).toString().padLeft(8, '0')}';
      final id = (await repo.verifyOtp(
        phone,
        (await repo.requestOtp(phone)).devCode!,
      )).user!.id;
      final code = (await repo.requestOtp(phone)).devCode!;
      final held = await holding(
        (tx) => sql(tx, 'SELECT 1 FROM users WHERE id = @id FOR UPDATE', {
          'id': id,
        }),
        then: (tx) async {
          await sql(tx, 'DELETE FROM otp_codes WHERE phone_number = @p', {
            'p': phone,
          });
          await sql(tx, 'DELETE FROM users WHERE id = @id', {'id': id});
        },
      );
      final signIn = repo.verifyOtp(phone, code);
      // The sign-in holds the code's row and writes the account's session,
      // whose foreign key waits on the account's row.
      await blockedOn('INSERT INTO refresh_tokens%');
      held.release.complete();
      final (r, erased) = await (
        no500(signIn, 'the sign-in'),
        committed(held.done),
      ).wait;
      if (erased) {
        expect(await repo.userById(id), isNull);
        // Run again, it found no code, or no holder and made a new account:
        // never a session of the erased one.
        if (r.ok) expect(r.user!.id, isNot(id));
        expect(await sessionsOf(id), 0);
      } else {
        // The erase was the one Postgres stopped: the account is there, and
        // the sign-in opened it.
        expect((r.ok, r.user?.id), (true, id));
        expect(await repo.userById(id), isNotNull);
      }
    });
  });

  // --- The Clients service over the real tables ----------------------------

  test('a client\'s page, the refusals and the erase, over the real '
      'tables', () async {
    final appointments = PostgresAppointmentRepository(pool);
    final providers = PostgresProvidersRepository(pool);
    final disputes = PostgresDisputesRepository(pool);
    final devices = PostgresDeviceTokenRepository(pool);
    final adminAuth = PostgresAdminAuthRepository(
      pool,
      tokens: tokens,
      throttle: PostgresLoginThrottle(pool),
    );
    final accounts = InMemoryProviderAuthRepository(
      tokens: tokens,
      echoDevCode: true,
    );
    final users = AdminUserService(
      repo,
      appointments,
      audit,
      UserErasureService(
        repo,
        devices,
        InMemoryNotificationsRepository(),
        InMemoryNotificationPrefsRepository(),
        InMemoryFavoritesRepository(),
        InMemoryReviewsRepository(),
        appointments,
        ClientsService(
          accounts,
          MembershipService(InMemoryMembershipRepository(), accounts),
          repo,
          InMemoryClientsRepository(),
          appointments,
          InMemoryProviderAuditLogRepository(),
        ),
        FakeStorageService(),
      ),
      devices,
      providers: providers,
      disputes: disputes,
      adminAuth: adminAuth,
      reviewSignInOpen: false,
    );
    const password = 'the-right-password';
    final adminEmail = 'admin-page-$run@example.test';
    await adminAuth.ensureSeedAdmin(email: adminEmail, password: password);
    final admin =
        (await pool.execute(
              Sql.named('SELECT id FROM admins WHERE email = @e'),
              parameters: {'e': adminEmail},
            )).first[0]!
            as String;
    final salon = await providers.createSalon(
      name: 'Salon Test',
      category: 'salon',
      phoneNumber: '+12025550177',
      address: 'Cocody',
    );
    final c = await client();
    final now = DateTime.now().toUtc();
    for (final (id, at, status) in [
      ('page-past-$run', now.subtract(const Duration(days: 1)), 'completed'),
      ('page-next-$run', now.add(const Duration(days: 1)), 'confirmed'),
    ]) {
      expect(
        await appointments.create({
          'id': id,
          'userId': c.id,
          'providerId': salon['id'],
          'serviceIds': ['s1'],
          'appointmentDate': at.toIso8601String(),
          'status': status,
          'totalPrice': 15000,
          'currency': 'XOF',
          'createdAt': now.toIso8601String(),
        }),
        isNotNull,
      );
    }
    await users.ban(admin, c.id, 'abus');
    await users.unban(admin, c.id);
    final opening = await DisputeService(
      disputes,
      appointments,
      DepositService(
        appointments,
        MembershipService(InMemoryMembershipRepository(), accounts),
        FakeStorageService(),
      ),
      audit,
    ).open(admin, 'page-past-$run', 'r');
    final dispute = (opening.data! as Map)['id'] as String;

    final page = (await users.detail(c.id)).data! as Map;
    // As the route sends it.
    expect(jsonDecode(jsonEncode(page)), page);
    expect(page['signInMethods'], ['email']);
    final bookings = page['bookings'] as Map;
    final past = ((bookings['past'] as Map)['items'] as List).single as Map;
    expect(past['id'], 'page-past-$run');
    expect(past['totalPrice'], 15000);
    expect(past['dispute'], {'id': dispute, 'status': 'open'});
    expect(past['salon'], {
      'id': salon['id'],
      'name': 'Salon Test',
      'status': 'draft',
      'timezone': 'Africa/Abidjan',
    });
    expect((bookings['upcoming'] as Map)['total'], 1);
    expect(((page['openDisputes'] as List).single as Map)['id'], dispute);
    final suspension = page['lastSuspension'] as Map;
    expect(suspension['reason'], 'abus');
    expect(suspension['liftedAt'], endsWith('Z'));

    Future<String?> erase() async => (await users.erase(
      admin,
      c.id,
      confirmEmail: c.email.toUpperCase(),
      reason: 'support_request',
      caseRef: 'MWC-A1B2C3',
      password: password,
    )).error;
    expect(await erase(), 'future_bookings');
    await appointments.update('page-next-$run', {'status': 'cancelled'});
    expect(await erase(), 'open_dispute');
    await disputes.resolve(dispute, resolution: 'ok', resolvedBy: admin);
    expect(await erase(), isNull);
    expect(await erase(), 'not_found');
    expect(await actionsOn(c.id), ['user.ban', 'user.unban', 'user.erase']);
  });
}
