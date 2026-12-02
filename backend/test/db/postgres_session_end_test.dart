@Tags(['postgres'])
library;

import 'dart:async';
import 'dart:io';

import 'package:myweli_backend/src/auth/auth_repository.dart';
import 'package:myweli_backend/src/auth/tokens.dart';
import 'package:myweli_backend/src/db/database.dart';
import 'package:myweli_backend/src/db/migrations.dart';
import 'package:myweli_backend/src/db/postgres_admin_auth_repository.dart';
import 'package:myweli_backend/src/db/postgres_auth_repository.dart';
import 'package:myweli_backend/src/db/postgres_login_throttle.dart';
import 'package:myweli_backend/src/db/postgres_provider_auth_repository.dart';
import 'package:myweli_backend/src/db/refresh_exchange.dart';
import 'package:myweli_backend/src/maintenance/refresh_token_prune.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

/// One principal's Postgres twin, behind what this file needs.
typedef _P = ({
  String name,
  RefreshTable on,
  Future<TokenPair> Function() login,

  /// A second session of the owner of the last [login], on another device.
  Future<TokenPair> Function() loginAgain,
  Future<RefreshResult> Function(Pool<void> on, String token) refresh,
  Future<LogoutResult> Function(String token) logout,

  /// The status that suspends this principal's owner, or null (MyWeli Pro has
  /// no account-level status).
  String? suspended,
});

/// F3 against a real Postgres (docs/design/backend-session-end.md §6): what
/// memory cannot attest — the database clock and its inclusive boundaries,
/// migration 0054's `COALESCE`, the `EXISTS` predicate, the repeated DELETEs
/// under a real lock, the prune's batches. The in-memory twins hold the same
/// table in test/auth/session_end_test.dart.
///
/// **On a database of its own**, created and dropped here: `dart test` runs
/// files concurrently on one database, `postgres_repositories_test.dart`
/// TRUNCATEs `users`, `refresh_tokens` and `provider_users` before each of its
/// tests, and this file's prune deletes table-wide — sharing would flake both
/// ways (the pattern of `postgres_b2_retention_test.dart`).
void main() {
  final url = Platform.environment['DATABASE_URL'];
  if (url == null || url.isEmpty) {
    test(
      'postgres session end (skipped — set DATABASE_URL to run)',
      () {},
      skip: 'requires DATABASE_URL',
    );
    return;
  }

  late Pool<void> pool;
  late Pool<void> pool2;
  final run = DateTime.now().microsecondsSinceEpoch;
  final ownDb = 'myweli_f3_$run';
  final tokens = TokenService(secret: 'test-secret');
  var seq = 0;

  setUpAll(() async {
    final admin = createPool(url);
    await admin.execute('CREATE DATABASE $ownDb');
    await admin.close();
    final own = Uri.parse(url).replace(path: '/$ownDb').toString();
    pool = createPool(own);
    // A second pool, so a racing exchange, a revoke and this test's own
    // probes can hold connections at once (one pool is capped at four).
    pool2 = createPool(own);
    await withSchemaLock(pool, () => runMigrations(pool));
  });

  tearDownAll(() async {
    await pool.close();
    await pool2.close();
    final admin = createPool(url);
    await admin.execute('DROP DATABASE IF EXISTS $ownDb WITH (FORCE)');
    await admin.close();
  });

  PostgresAuthRepository consumerRepo(Pool<void> on) =>
      PostgresAuthRepository(on, tokens: tokens, echoDevCode: true);
  PostgresProviderAuthRepository proRepo(Pool<void> on) =>
      PostgresProviderAuthRepository(on, tokens: tokens, echoDevCode: true);
  PostgresAdminAuthRepository adminRepo(Pool<void> on) =>
      PostgresAdminAuthRepository(
        on,
        tokens: tokens,
        throttle: PostgresLoginThrottle(
          on,
          maxAttempts: 5,
          lockout: const Duration(minutes: 15),
        ),
      );

  _P consumer() {
    final email = 'f3c${seq++}-$run@myweli.test';
    Future<TokenPair> signIn() async {
      final r = consumerRepo(pool);
      final code = (await r.requestEmailOtp(email)).devCode!;
      return (await r.verifyEmailOtp(email, code)).tokens!;
    }

    return (
      name: 'consumer',
      on: kClientRefreshTable,
      login: signIn,
      loginAgain: signIn,
      refresh: (on, t) => consumerRepo(on).refresh(t),
      logout: (t) => consumerRepo(pool2).logout(t),
      suspended: 'banned',
    );
  }

  _P provider() {
    final i = seq++;
    return (
      name: 'provider',
      on: kProRefreshTable,
      login: () async => (await proRepo(pool).register(
        email: 'f3p$i-$run@test.pro',
        authProvider: 'google',
        googleSub: 'f3-sub-$i-$run',
        phoneNumber: '+2250577${i.toString().padLeft(6, '0')}',
        businessName: 'F3 $i',
        businessType: 'salon',
      )).tokens!,
      loginAgain: () async => (await proRepo(
        pool,
      ).loginWithSocial(provider: 'google', sub: 'f3-sub-$i-$run')).tokens!,
      refresh: (on, t) => proRepo(on).refresh(t),
      logout: (t) => proRepo(pool2).logout(t),
      suspended: null,
    );
  }

  _P admin() {
    final email = 'f3a${seq++}-$run@myweli.test';
    Future<TokenPair> signIn() async =>
        (await adminRepo(pool).login(email, 'secret123456')).tokens!;
    return (
      name: 'admin',
      on: kAdminRefreshTable,
      login: () async {
        await adminRepo(
          pool,
        ).ensureSeedAdmin(email: email, password: 'secret123456');
        return signIn();
      },
      loginAgain: signIn,
      refresh: (on, t) => adminRepo(on).refresh(t),
      logout: (t) => adminRepo(pool2).logout(t),
      suspended: 'disabled',
    );
  }

  String hash(String token) => tokens.hashToken(token);

  /// The row of [token], or null once it is gone.
  Future<Map<String, dynamic>?> rowOf(RefreshTable on, String token) async {
    final r = await pool.execute(
      Sql.named(
        'SELECT ${on.ownerColumn} AS owner, family_id, rotated, rotated_at, '
        'created_at, family_started_at FROM ${on.table} WHERE token_hash = @h',
      ),
      parameters: {'h': hash(token)},
    );
    return r.isEmpty ? null : r.first.toColumnMap();
  }

  Future<int> familySize(RefreshTable on, String familyId) async {
    final r = await pool.execute(
      Sql.named(
        'SELECT count(*)::int AS n FROM ${on.table} WHERE family_id = @f',
      ),
      parameters: {'f': familyId},
    );
    return r.first.toColumnMap()['n'] as int;
  }

  Future<int> ownerRows(RefreshTable on, String owner) async {
    final r = await pool.execute(
      Sql.named(
        'SELECT count(*)::int AS n FROM ${on.table} '
        'WHERE ${on.ownerColumn} = @o',
      ),
      parameters: {'o': owner},
    );
    return r.first.toColumnMap()['n'] as int;
  }

  /// Sets [token]'s clocks on the DATABASE clock: [created] and [started] are
  /// ages (`now() - age`); [nullStart] clears `family_started_at` the way a
  /// row from before migration 0054 has it; [rotatedAgo] marks it rotated.
  Future<void> age(
    Session on,
    RefreshTable t,
    String token, {
    Duration? created,
    Duration? started,
    bool nullStart = false,
    Duration? rotatedAgo,
  }) => on.execute(
    Sql.named(
      'UPDATE ${t.table} SET '
      'created_at = ${created == null ? 'created_at' : 'now() - @c:interval'}, '
      'family_started_at = ${nullStart ? 'NULL' : (started == null ? 'family_started_at' : 'now() - @s:interval')}'
      '${rotatedAgo == null ? '' : ', rotated = true, rotated_at = now() - @r:interval'} '
      'WHERE token_hash = @h',
    ),
    parameters: {
      'h': hash(token),
      'c': ?created,
      's': ?started,
      'r': ?rotatedAgo,
    },
  );

  /// A child that is never inserted: for an exchange run inside a test's own
  /// transaction, where only the outcome is asked.
  Future<TokenPair> noChild(Map<String, dynamic> _) async =>
      (accessToken: 'a', refreshToken: 'r', expiresAt: DateTime.utc(2030));

  test('migration 0054 adds a nullable `family_started_at` with no default '
      'on the three tables', () async {
    for (final on in kRefreshTables) {
      final r = await pool.execute(
        Sql.named(
          'SELECT is_nullable, column_default, data_type '
          'FROM information_schema.columns '
          "WHERE table_name = @t AND column_name = 'family_started_at'",
        ),
        parameters: {'t': on.table},
      );
      expect(r, hasLength(1), reason: on.table);
      final c = r.first.toColumnMap();
      expect(c['is_nullable'], 'YES', reason: on.table);
      expect(c['column_default'], isNull, reason: on.table);
      expect(c['data_type'], 'timestamp with time zone', reason: on.table);
    }
    // And nothing else: no default, no backfill, no index — the catalogue
    // change that takes no long lock (§3.1).
    final src = File('lib/src/db/migrations.dart').readAsStringSync();
    final start = src.indexOf("id: '0054_refresh_family_started_at'");
    expect(start, greaterThan(0));
    final end = src.indexOf('\n  ),', start);
    final statements = src
        .substring(start, end)
        .split('\n')
        .where((l) => !l.trimLeft().startsWith('//'))
        .join('\n');
    expect(
      RegExp("'(ALTER TABLE|ADD COLUMN)").allMatches(statements),
      hasLength(6),
    );
    for (final forbidden in ['UPDATE', 'DEFAULT', 'INDEX', 'NOT NULL']) {
      expect(statements, isNot(contains(forbidden)), reason: forbidden);
    }
  });

  for (final make in [consumer, provider, admin]) {
    final name = make().name;
    group('$name:', () {
      test('a new session starts its clock at its first token', () async {
        final p = make();
        final first = await p.login();
        final row = (await rowOf(p.on, first.refreshToken))!;
        expect(row['family_started_at'], isNotNull);
        expect(row['family_started_at'], row['created_at']);
      });

      test('an unrotated token idle past the limit → expired, '
          'refresh_invalid; not rotated, the family intact', () async {
        final p = make();
        final first = await p.login();
        await age(
          pool,
          p.on,
          first.refreshToken,
          created: p.on.limits.idle + const Duration(minutes: 1),
        );
        final r = await p.refresh(pool, first.refreshToken);
        expect(r.outcome, RefreshOutcome.expired);
        expect(r.error, 'refresh_invalid');
        final row = (await rowOf(p.on, first.refreshToken))!;
        expect(row['rotated'], isFalse, reason: 'never claimed');
        expect(await familySize(p.on, row['family_id'] as String), 1);

        // Younger again, it rotates: nothing was revoked.
        await age(pool, p.on, first.refreshToken, created: Duration.zero);
        expect(
          (await p.refresh(pool, first.refreshToken)).outcome,
          RefreshOutcome.rotated,
        );
      });

      test('the limits are inclusive, on the DATABASE clock: exactly the '
          'limit survives, a microsecond more does not', () async {
        final p = make();
        Future<RefreshOutcome> at({
          required Duration created,
          required Duration started,
        }) async {
          // A fresh owner each time: a Pro account registers once.
          final t = await make().login();
          // One transaction: `now()` is its start, the same instant for the
          // ageing and for the exchange — so the boundary is exact.
          return pool.runTx((tx) async {
            await age(
              tx,
              p.on,
              t.refreshToken,
              created: created,
              started: started,
            );
            return (await exchangeRefreshToken(
              tx,
              on: p.on,
              tokenHash: hash(t.refreshToken),
              issueChild: noChild,
            )).outcome;
          });
        }

        const us = Duration(microseconds: 1);
        final l = p.on.limits;
        expect(
          await at(created: l.idle, started: l.idle),
          RefreshOutcome.rotated,
        );
        expect(
          await at(created: l.idle + us, started: l.idle + us),
          RefreshOutcome.expired,
        );
        expect(
          await at(created: Duration.zero, started: l.absolute),
          RefreshOutcome.rotated,
        );
        expect(
          await at(created: Duration.zero, started: l.absolute + us),
          RefreshOutcome.expired,
        );
      });

      test('a session past the absolute limit is refused even with a FRESH '
          'token', () async {
        final p = make();
        final first = await p.login();
        await age(
          pool,
          p.on,
          first.refreshToken,
          created: Duration.zero,
          started: p.on.limits.absolute + const Duration(minutes: 1),
        );
        final r = await p.refresh(pool, first.refreshToken);
        expect(r.outcome, RefreshOutcome.expired);
        expect((await rowOf(p.on, first.refreshToken))!['rotated'], isFalse);
      });

      test('a row from before 0054 (no family_started_at) uses its own '
          'created_at — and its child starts the clock there', () async {
        final p = make();
        final first = await p.login();
        await age(
          pool,
          p.on,
          first.refreshToken,
          created: p.on.limits.idle ~/ 2,
          nullStart: true,
        );
        final parent = (await rowOf(p.on, first.refreshToken))!;
        final r = await p.refresh(pool, first.refreshToken);
        expect(r.outcome, RefreshOutcome.rotated);
        final child = (await rowOf(p.on, r.tokens!.refreshToken))!;
        expect(child['family_started_at'], parent['created_at']);
      });

      test(
        'a child and a grace sibling copy their parent\'s '
        'family_started_at — a refresh never resets the absolute clock',
        () async {
          final p = make();
          final first = await p.login();
          await age(
            pool,
            p.on,
            first.refreshToken,
            created: Duration.zero,
            started: p.on.limits.absolute ~/ 2,
          );
          final started = (await rowOf(
            p.on,
            first.refreshToken,
          ))!['family_started_at'];
          final child = await p.refresh(pool, first.refreshToken);
          expect(child.outcome, RefreshOutcome.rotated);
          final sibling = await p.refresh(pool, first.refreshToken);
          expect(sibling.outcome, RefreshOutcome.grace);
          for (final t in [child, sibling]) {
            expect(
              (await rowOf(p.on, t.tokens!.refreshToken))!['family_started_at'],
              started,
            );
          }
        },
      );

      test('a ROTATED token past the grace is reuse WHATEVER its age: the '
          'family is revoked (the thief\'s branch dies)', () async {
        final p = make();
        final first = await p.login();
        final child = await p.refresh(pool, first.refreshToken);
        final family =
            (await rowOf(p.on, first.refreshToken))!['family_id'] as String;
        await age(
          pool,
          p.on,
          first.refreshToken,
          created: p.on.limits.absolute + const Duration(days: 1),
          started: p.on.limits.absolute + const Duration(days: 1),
          rotatedAgo: p.on.limits.idle + const Duration(minutes: 1),
        );
        final r = await p.refresh(pool, first.refreshToken);
        expect(r.outcome, RefreshOutcome.reused);
        expect(r.error, 'refresh_reused');
        expect(await familySize(p.on, family), 0);
        expect(
          (await p.refresh(pool, child.tokens!.refreshToken)).outcome,
          RefreshOutcome.invalid,
        );
      });

      test('a rotated token in the grace gets a sibling even when the parent '
          'crossed the idle limit within those seconds', () async {
        final p = make();
        final first = await p.login();
        await p.refresh(pool, first.refreshToken);
        await age(
          pool,
          p.on,
          first.refreshToken,
          created: p.on.limits.idle + const Duration(seconds: 5),
          rotatedAgo: const Duration(seconds: 5),
        );
        final r = await p.refresh(pool, first.refreshToken);
        expect(r.outcome, RefreshOutcome.grace);
        expect(r.ok, isTrue);
      });

      test('logout deletes the whole family through an ANCESTOR, an expired '
          'one included; another family of the owner survives', () async {
        final p = make();
        final first = await p.login();
        final child = await p.refresh(pool, first.refreshToken);
        final other = await p.loginAgain();
        final family =
            (await rowOf(p.on, first.refreshToken))!['family_id'] as String;
        await age(
          pool,
          p.on,
          first.refreshToken,
          created: p.on.limits.absolute + const Duration(days: 1),
        );

        final out = await p.logout(first.refreshToken);
        expect(out.revoked, isTrue);
        expect(out.ownerId, (await rowOf(p.on, other.refreshToken))!['owner']);
        expect(await familySize(p.on, family), 0);
        expect(
          (await p.refresh(pool, child.tokens!.refreshToken)).outcome,
          RefreshOutcome.invalid,
        );
        expect(
          (await p.refresh(pool, other.refreshToken)).outcome,
          RefreshOutcome.rotated,
          reason: 'the other device stays signed in',
        );
      });

      test('logout with an unknown token deletes nothing', () async {
        final p = make();
        final first = await p.login();
        final before = await ownerRows(
          p.on,
          (await rowOf(p.on, first.refreshToken))!['owner'] as String,
        );
        expect(await p.logout('never-issued'), logoutUnknown);
        expect(
          await ownerRows(
            p.on,
            (await rowOf(p.on, first.refreshToken))!['owner'] as String,
          ),
          before,
        );
      });

      if (make().suspended case final status?) {
        final owners = name == 'admin' ? 'admins' : 'users';
        Future<void> setStatus(String owner, String s) => pool.execute(
          Sql.named('UPDATE $owners SET status = @s WHERE id = @id'),
          parameters: {'s': s, 'id': owner},
        );

        test('the predicate alone: a $status owner\'s surviving rows are '
            'refused — not rotated, not graced, not « reused »', () async {
          final p = make();
          final first = await p.login();
          final child = await p.refresh(pool, first.refreshToken);
          final row = (await rowOf(p.on, first.refreshToken))!;
          final family = row['family_id'] as String;
          await setStatus(row['owner'] as String, status);

          final unrotated = await p.refresh(pool, child.tokens!.refreshToken);
          expect(unrotated.outcome, RefreshOutcome.suspended);
          expect(unrotated.error, 'refresh_invalid');
          expect(
            (await rowOf(p.on, child.tokens!.refreshToken))!['rotated'],
            isFalse,
          );
          // The parent is in the grace: no sibling.
          expect(
            (await p.refresh(pool, first.refreshToken)).outcome,
            RefreshOutcome.suspended,
          );
          expect(await familySize(p.on, family), 2);
          // Past the grace: not taken for theft, nothing revoked.
          await age(
            pool,
            p.on,
            first.refreshToken,
            rotatedAgo: const Duration(minutes: 5),
          );
          expect(
            (await p.refresh(pool, first.refreshToken)).outcome,
            RefreshOutcome.suspended,
          );
          expect(await familySize(p.on, family), 2);
        });
      }
    });
  }

  group('a client ban (PostgresAuthRepository.setStatus)', () {
    test('ends every session of the client, in one transaction, and says how '
        'many rows went; another client is untouched', () async {
      final p = consumer();
      final a = await p.login();
      await p.refresh(pool, a.refreshToken);
      final b = await p.loginAgain();
      final owner =
          (await rowOf(kClientRefreshTable, a.refreshToken))!['owner']
              as String;
      final keep = await consumer().login();

      final changed = await consumerRepo(pool).setStatus(owner, 'banned');
      expect(changed!.user.status, 'banned');
      expect(changed.sessionsEnded, 3);
      expect(await ownerRows(kClientRefreshTable, owner), 0);
      expect(
        (await p.refresh(pool, b.refreshToken)).outcome,
        RefreshOutcome.invalid,
      );
      expect(
        (await consumerRepo(pool).refresh(keep.refreshToken)).outcome,
        RefreshOutcome.rotated,
      );
    });

    test('lifting the ban deletes a row minted in a race with it', () async {
      final p = consumer();
      final a = await p.login();
      final owner =
          (await rowOf(kClientRefreshTable, a.refreshToken))!['owner']
              as String;
      await consumerRepo(pool).setStatus(owner, 'banned');
      // The race: a sign-in that read « active » before the ban committed,
      // and committed its row after the ban's last DELETE.
      await pool.execute(
        Sql.named("UPDATE users SET status = 'active' WHERE id = @id"),
        parameters: {'id': owner},
      );
      final raced = await p.loginAgain();
      await pool.execute(
        Sql.named("UPDATE users SET status = 'banned' WHERE id = @id"),
        parameters: {'id': owner},
      );
      expect(
        (await p.refresh(pool, raced.refreshToken)).outcome,
        RefreshOutcome.suspended,
        reason: 'the predicate holds the raced row until the lift',
      );

      final lifted = await consumerRepo(pool).setStatus(owner, 'active');
      expect(lifted!.sessionsEnded, 1);
      expect(await ownerRows(kClientRefreshTable, owner), 0);
    });

    test('« active » on an active client deletes nothing', () async {
      final p = consumer();
      final a = await p.login();
      final owner =
          (await rowOf(kClientRefreshTable, a.refreshToken))!['owner']
              as String;
      final changed = await consumerRepo(pool).setStatus(owner, 'active');
      expect(changed!.sessionsEnded, 0);
      expect(await ownerRows(kClientRefreshTable, owner), 1);
    });

    test('an unknown id → null, nothing written', () async {
      expect(await consumerRepo(pool).setStatus('nobody', 'banned'), isNull);
    });
  });

  // A refresh that already holds a row of the family when the revoke begins:
  // the revoke's DELETE waits on that row, and its snapshot predates the child
  // the refresh then commits — so ONE DELETE would leave the child alive. The
  // logout and the ban repeat until nothing is left. Ordered with an advisory
  // lock the child insert must take (a trigger scoped to this family), not
  // with sleeps — the rotation suite's method.
  group('a revoke racing a refresh takes the child it commits', () {
    const kHoldClass = 0x4D58;
    var nextHoldKey = 2000;

    Future<int> holdChildInserts(String table, String family) async {
      final key = nextHoldKey++;
      await pool.execute(
        r'CREATE OR REPLACE FUNCTION mw_test_hold_child() RETURNS trigger '
        r'LANGUAGE plpgsql AS $$ BEGIN '
        r'PERFORM pg_advisory_xact_lock(TG_ARGV[0]::int, TG_ARGV[1]::int); '
        r'RETURN NEW; END $$',
      );
      addTearDown(
        () =>
            pool.execute('DROP TRIGGER IF EXISTS mw_test_hold_child ON $table'),
      );
      await pool.execute(
        'CREATE TRIGGER mw_test_hold_child BEFORE INSERT ON $table '
        "FOR EACH ROW WHEN (NEW.family_id = '$family') "
        "EXECUTE FUNCTION mw_test_hold_child('$kHoldClass', '$key')",
      );
      return key;
    }

    Future<bool> childInsertWaiting(int key) async {
      final r = await pool.execute(
        'SELECT count(*)::int AS n FROM pg_locks '
        "WHERE locktype = 'advisory' AND NOT granted "
        'AND classid = $kHoldClass AND objid = $key AND objsubid = 2',
      );
      return r.first.toColumnMap()['n'] == 1;
    }

    Future<bool> deleteWaiting(String prefix) async {
      final r = await pool.execute(
        Sql.named(
          'SELECT count(*)::int AS n FROM pg_stat_activity '
          "WHERE wait_event_type = 'Lock' AND query LIKE @q",
        ),
        parameters: {'q': '$prefix%'},
      );
      return r.first.toColumnMap()['n'] == 1;
    }

    Future<void> until(Future<bool> Function() probe, String what) async {
      final deadline = DateTime.now().add(const Duration(seconds: 15));
      while (!await probe()) {
        if (DateTime.now().isAfter(deadline)) fail('never reached: $what');
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    }

    for (final make in [consumer, provider, admin]) {
      final name = make().name;
      test('$name: logout', () async {
        final p = make();
        final t0 = await p.login();
        final t1 = (await p.refresh(pool, t0.refreshToken)).tokens!;
        final family =
            (await rowOf(p.on, t0.refreshToken))!['family_id'] as String;
        final key = await holdChildInserts(p.on.table, family);

        late Future<RefreshResult> minting;
        late Future<LogoutResult> revoking;
        await pool.runTx((hold) async {
          await hold.execute('SELECT pg_advisory_xact_lock($kHoldClass, $key)');
          minting = p.refresh(pool2, t1.refreshToken);
          await until(
            () => childInsertWaiting(key),
            'the refresh holds t1 and waits to insert its child',
          );
          revoking = p.logout(t0.refreshToken);
          await until(
            () => deleteWaiting('DELETE FROM ${p.on.table} WHERE family_id'),
            'the logout DELETE waits on the row the refresh holds',
          );
        }); // the hold ends: the child commits, then the DELETE resumes

        expect((await minting).outcome, RefreshOutcome.rotated);
        expect((await revoking).revoked, isTrue);
        expect(
          await familySize(p.on, family),
          0,
          reason: 'the child committed while the logout waited went too',
        );
      });
    }

    test('admin: a password change (one DELETE before F3\'s review)', () async {
      final p = admin();
      final t0 = await p.login();
      final row = (await rowOf(kAdminRefreshTable, t0.refreshToken))!;
      final owner = row['owner'] as String;
      final key = await holdChildInserts(
        'admin_refresh_tokens',
        row['family_id'] as String,
      );

      late Future<RefreshResult> minting;
      late Future<Object?> changing;
      await pool.runTx((hold) async {
        await hold.execute('SELECT pg_advisory_xact_lock($kHoldClass, $key)');
        minting = p.refresh(pool2, t0.refreshToken);
        await until(
          () => childInsertWaiting(key),
          'the refresh holds t0 and waits to insert its child',
        );
        changing = adminRepo(pool2).changePassword(
          adminId: owner,
          currentPassword: 'secret123456',
          newPassword: 'another-secret-12',
        );
        await until(
          () =>
              deleteWaiting('DELETE FROM admin_refresh_tokens WHERE admin_id'),
          'the password change DELETE waits on the row the refresh holds',
        );
      });

      expect((await minting).outcome, RefreshOutcome.rotated);
      expect(await changing, (ok: true, error: null));
      expect(
        await ownerRows(kAdminRefreshTable, owner),
        0,
        reason: 'the child committed while the change waited went too',
      );
    });

    test('consumer: a ban', () async {
      final p = consumer();
      final t0 = await p.login();
      final row = (await rowOf(kClientRefreshTable, t0.refreshToken))!;
      final owner = row['owner'] as String;
      final key = await holdChildInserts(
        'refresh_tokens',
        row['family_id'] as String,
      );

      late Future<RefreshResult> minting;
      late Future<StatusChange?> banning;
      await pool.runTx((hold) async {
        await hold.execute('SELECT pg_advisory_xact_lock($kHoldClass, $key)');
        minting = p.refresh(pool2, t0.refreshToken);
        await until(
          () => childInsertWaiting(key),
          'the refresh holds t0 and waits to insert its child',
        );
        banning = consumerRepo(pool2).setStatus(owner, 'banned');
        await until(
          () => deleteWaiting('DELETE FROM refresh_tokens WHERE user_id'),
          'the ban DELETE waits on the row the refresh holds',
        );
      });

      expect((await minting).outcome, RefreshOutcome.rotated);
      expect((await banning)!.sessionsEnded, 2);
      expect(
        await ownerRows(kClientRefreshTable, owner),
        0,
        reason: 'the child committed while the ban waited went too',
      );
    });
  });

  group('the nightly prune (§3.4)', () {
    // Owners for rows planted directly, one per principal.
    late Map<String, String> owner;
    setUpAll(() async {
      final u = 'f3-prune-user-$run';
      final a = 'f3-prune-pro-$run';
      final ad = 'f3-prune-admin-$run';
      await pool.execute(
        Sql.named("INSERT INTO users (id, email) VALUES (@u, @e)"),
        parameters: {'u': u, 'e': '$u@myweli.test'},
      );
      await pool.execute(
        Sql.named(
          'INSERT INTO provider_users '
          '(id, phone_number, business_name, business_type) '
          "VALUES (@a, '+2250599000000', 'Prune', 'salon')",
        ),
        parameters: {'a': a},
      );
      await pool.execute(
        Sql.named(
          "INSERT INTO admins (id, email, password_hash) VALUES (@a, @e, 'x')",
        ),
        parameters: {'a': ad, 'e': '$ad@myweli.test'},
      );
      owner = {
        'refresh_tokens': u,
        'provider_refresh_tokens': a,
        'admin_refresh_tokens': ad,
      };
    });

    /// Plants a row with its clocks as ages on the database clock.
    Future<String> plant(
      RefreshTable on, {
      required Duration created,
      Duration? started,
      bool rotated = false,
      Duration? rotatedAgo,
    }) async {
      final h = 'f3-prune-${seq++}-$run';
      await pool.execute(
        Sql.named(
          'INSERT INTO ${on.table} (token_hash, ${on.ownerColumn}, '
          '${on.table == 'refresh_tokens' ? 'role, ' : ''}family_id, rotated, '
          'rotated_at, created_at, family_started_at) VALUES (@h, @o, '
          "${on.table == 'refresh_tokens' ? "'user', " : ''}@f, @rot, "
          '${rotatedAgo == null ? 'NULL' : 'now() - @ra:interval'}, '
          'now() - @c:interval, '
          '${started == null ? 'now() - @c:interval' : 'now() - @s:interval'})',
        ),
        parameters: {
          'h': h,
          'o': owner[on.table],
          'f': 'fam-$h',
          'rot': rotated,
          'ra': ?rotatedAgo,
          'c': created,
          's': ?started,
        },
      );
      return h;
    }

    Future<bool> exists(RefreshTable on, String h) async => (await pool.execute(
      Sql.named('SELECT 1 FROM ${on.table} WHERE token_hash = @h'),
      parameters: {'h': h},
    )).isNotEmpty;

    test('the three rules on each table, with each principal\'s limits; '
        'live and recent rows kept', () async {
      const m = Duration(minutes: 1);
      final planted = <(RefreshTable, String, bool, String)>[];
      for (final on in kRefreshTables) {
        final l = on.limits;
        final rows = <(String, Future<String>, bool)>[
          ('a fresh live token', plant(on, created: Duration.zero), false),
          (
            'a live token just inside idle',
            plant(on, created: l.idle - m),
            false,
          ),
          ('A: a live token past idle', plant(on, created: l.idle + m), true),
          (
            'a rotated row inside idle of its rotation',
            plant(
              on,
              created: l.idle + m,
              started: l.idle + m,
              rotated: true,
              rotatedAgo: l.idle - m,
            ),
            false,
          ),
          (
            'B: a rotated row past idle of its rotation',
            plant(
              on,
              created: l.idle + m,
              started: l.idle + m,
              rotated: true,
              rotatedAgo: l.idle + m,
            ),
            true,
          ),
          (
            'B: a rotated row from before 0037 (no rotated_at)',
            plant(on, created: Duration.zero, rotated: true),
            true,
          ),
          (
            'C: a fresh token in a session past absolute',
            plant(on, created: Duration.zero, started: l.absolute + m),
            true,
          ),
          (
            'a fresh token in a session just inside absolute',
            plant(on, created: Duration.zero, started: l.absolute - m),
            false,
          ),
        ];
        for (final (what, h, gone) in rows) {
          planted.add((on, await h, gone, what));
        }
      }

      final pruned = await PostgresRefreshTokenPrune(pool).prune();
      expect(pruned, greaterThanOrEqualTo(12), reason: 'four per table');
      for (final (on, h, gone, what) in planted) {
        expect(
          await exists(on, h),
          !gone,
          reason: '${on.table}: $what should ${gone ? 'go' : 'stay'}',
        );
      }
    });

    test('bounded: batches of N, at most M a rule a night — the rest the '
        'next night', () async {
      const on = kClientRefreshTable;
      final dead = [
        for (var i = 0; i < 5; i++)
          await plant(on, created: on.limits.idle + const Duration(days: 1)),
      ];
      final first = await PostgresRefreshTokenPrune(
        pool,
        batch: 2,
        maxBatches: 2,
      ).prune();
      expect(first, 4);
      var left = 0;
      for (final h in dead) {
        if (await exists(on, h)) left++;
      }
      expect(left, 1);
      expect(
        await PostgresRefreshTokenPrune(pool, batch: 2, maxBatches: 2).prune(),
        1,
      );
    });

    test('the batch and the bound are the owner\'s numbers', () {
      expect(kRefreshPruneBatch, 5000);
      expect(kRefreshPruneMaxBatches, 20);
    });
  });
}
