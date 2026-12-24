@Tags(['postgres'])
library;

import 'dart:async';
import 'dart:io';

import 'package:myweli_backend/src/auth/tokens.dart';
import 'package:myweli_backend/src/db/database.dart';
import 'package:myweli_backend/src/db/migrations.dart';
import 'package:myweli_backend/src/db/postgres_auth_repository.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import '../auth/phone_proven_contract.dart';

/// « One proven number, one account » against a real Postgres
/// (docs/design/phone-number-one-account.md §3.2, §3.3, §9.1): the contract,
/// and what memory cannot attest — the index of migration 0056, two codes at
/// the same instant, a profile save that crosses another write, and the
/// migration over rows that already break its rule.
///
/// **On a database of its own**, created and dropped here, as
/// `postgres_admin_clients_auth_test.dart`: another file empties `users`
/// while this one runs.
void main() {
  final url = Platform.environment['DATABASE_URL'];
  if (url == null || url.isEmpty) {
    test(
      'postgres phone proven (skipped — set DATABASE_URL to run)',
      () {},
      skip: 'requires DATABASE_URL',
    );
    return;
  }

  late Pool<void> pool;

  /// The test's own hands: it holds a lock, plays the other side, and probes.
  late Pool<void> side;
  final run = DateTime.now().microsecondsSinceEpoch;
  final ownDb = 'myweli_phone_proven_$run';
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

  Future<Result> sql(Session on, String query, [Map<String, Object?>? p]) =>
      on.execute(Sql.named(query), parameters: p ?? const {});

  String number() =>
      '+22505${((run + seq++) % 100000000).toString().padLeft(8, '0')}';
  String newId() => 'user_test_${run}_${seq++}';

  /// A row written by hand, the way no code path writes it.
  Future<void> plant(
    Session on,
    String id,
    String? phone, {
    required bool proven,
  }) => sql(
    on,
    'INSERT INTO users (id, phone_number, phone_verified, auth_provider) '
    "VALUES (@id, @p:text, @v, 'phone')",
    {'id': id, 'p': phone, 'v': proven},
  );

  Future<(String?, bool, String?)> rowOf(String id) async {
    final r = await sql(
      pool,
      'SELECT phone_number, phone_verified, name FROM users WHERE id = @id',
      {'id': id},
    );
    final row = r.first;
    return (row[0] as String?, row[1]! as bool, row[2] as String?);
  }

  Future<List<String>> provenOn(String phone) async => [
    for (final r in await sql(
      pool,
      'SELECT id FROM users WHERE phone_number = @p AND phone_verified '
      'ORDER BY id',
      {'p': phone},
    ))
      r[0]! as String,
  ];

  Future<String> provenHolder(String phone) async {
    final code = (await repo.requestOtp(phone)).devCode!;
    final r = await repo.verifyOtp(phone, code);
    expect(r.ok, isTrue, reason: 'the premise: ${r.error}');
    return r.user!.id;
  }

  /// Completes [gate] when the test ends, whatever happened: a failed premise
  /// must not leave a transaction open, or closing its pool waits for ever.
  void releaseAtEnd(Completer<void> gate) => addTearDown(() {
    if (!gate.isCompleted) gate.complete();
  });

  /// Waits until one statement like [pattern] waits on a lock in this file's
  /// own database.
  Future<void> blockedOn(String pattern) async {
    for (var i = 0; i < 500; i++) {
      final w = await sql(
        side,
        'SELECT count(*)::int FROM pg_stat_activity '
        "WHERE datname = current_database() AND wait_event_type = 'Lock' "
        'AND query LIKE @q',
        {'q': pattern},
      );
      if (w.first[0] == 1) return;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    fail('the premise: nothing blocked on « $pattern »');
  }

  /// [f]'s value, or a failure that says a client would have read a 500.
  Future<T> no500<T>(Future<T> f, String who) async {
    try {
      return await f;
    } on Object catch (e) {
      fail('$who threw (${e is ServerException ? e.code : e.runtimeType})');
    }
  }

  /// Runs [hold] in a transaction of `side`, answers once it has run, keeps
  /// the transaction open until `release` completes, then runs [then] in it;
  /// `done` is its end.
  Future<({Future<void> done, Completer<void> release})> holding(
    Future<void> Function(Session tx) hold, {
    Future<void> Function(Session tx)? then,
  }) async {
    final held = Completer<void>();
    final release = Completer<void>();
    releaseAtEnd(release);
    final done = side.runTx((tx) async {
      await hold(tx);
      held.complete();
      await release.future;
      if (then != null) await then(tx);
    });
    await held.future;
    return (done: done, release: release);
  }

  group('the accounts\' store contract', () {
    phoneProvenContract(repo: () => repo);
  });

  group('the index of migration 0056', () {
    test('is there, unique, and over the proven numbers only', () async {
      final r = await sql(
        pool,
        'SELECT indexdef FROM pg_indexes '
        "WHERE tablename = 'users' AND indexname = 'users_phone_proven_key'",
      );
      expect(r, hasLength(1));
      final def = r.first[0]! as String;
      expect(def, contains('UNIQUE INDEX'));
      expect(def, contains('(phone_number)'));
      expect(def, contains('phone_verified'));
    });

    test('a number may be TYPED on any number of accounts, beside one that '
        'proved it', () async {
      final x = number();
      await plant(pool, newId(), x, proven: false);
      await plant(pool, newId(), x, proven: false);
      final h = newId();
      await plant(pool, h, x, proven: true);
      await plant(pool, newId(), x, proven: false);
      expect(await provenOn(x), [h]);
    });

    test('a second proven holder is refused: inserted, or marked', () async {
      final x = number();
      final h = newId();
      final typer = newId();
      await plant(pool, h, x, proven: true);
      await plant(pool, typer, x, proven: false);

      await expectLater(
        plant(pool, newId(), x, proven: true),
        throwsA(isA<UniqueViolationException>()),
      );
      await expectLater(
        sql(pool, 'UPDATE users SET phone_verified = true WHERE id = @id', {
          'id': typer,
        }),
        throwsA(isA<UniqueViolationException>()),
      );
      expect(await provenOn(x), [h]);
      // The control: once the holder leaves the number, the typer may be the
      // one that proves it.
      await sql(pool, 'UPDATE users SET phone_number = NULL WHERE id = @id', {
        'id': h,
      });
      await sql(pool, 'UPDATE users SET phone_verified = true WHERE id = @id', {
        'id': typer,
      });
      expect(await provenOn(x), [typer]);
    });
  });

  group('the sign-in reads the proven holder, not the first row the database '
      'gives', () {
    // The shared contract cannot show this here. When the holder's row was
    // written before the typer's, a lookup by number alone returns the holder
    // first, by the order of rows: the old sign-in then looked right on
    // Postgres, and « the holder is opened, whoever typed the number since »
    // stayed green on it. So the typer's row is written first, by hand.
    test('the typer\'s row is listed first: the holder is the one opened, and '
        'the typer is not marked', () async {
      final x = number();
      final typer = newId();
      final h = newId();
      await plant(pool, typer, x, proven: false);
      await plant(pool, h, x, proven: true);
      final first = await sql(
        pool,
        'SELECT id FROM users WHERE phone_number = @p LIMIT 1',
        {'p': x},
      );
      expect(first.first[0], typer, reason: 'the premise: the typer is first');

      final code = (await repo.requestOtp(x)).devCode!;
      final r = await no500(repo.verifyOtp(x, code), 'the sign-in');
      expect(r.ok, isTrue);
      expect(r.user!.id, h);
      expect(await rowOf(typer), (x, false, null));
      expect(await provenOn(x), [h]);
    });
  });

  group('another account proves the number while a sign-in is making its '
      'own', () {
    // Two real sign-ins for one number do not meet here: each deletes the
    // code's row first, so the second waits for the first, then finds its
    // account. They meet when that row is already gone for both (consumed,
    // expired, or deleted between their check and their transaction): both
    // find no proven holder, and both insert.
    //
    // `side` plays the other one: it has made the account and not yet
    // committed, and it has not touched the code's row. The sign-in under
    // test finds no holder, inserts, and waits on the index; when `side`
    // commits, Postgres refuses it (23505). What is pinned is that the
    // refusal is run again, not surfaced.
    test('the refused sign-in is run again and opens that account: one '
        'account, no 500', () async {
      final x = number();
      final first = newId();
      final code = (await repo.requestOtp(x)).devCode!;
      final held = await holding((tx) => plant(tx, first, x, proven: true));

      final signIn = repo.verifyOtp(x, code);
      await blockedOn('INSERT INTO users (id, phone_number, phone_verified%');
      held.release.complete();
      await held.done;

      final r = await no500(signIn, 'the sign-in');
      expect(r.ok, isTrue, reason: '${r.error}');
      expect(r.user!.id, first);
      expect(await provenOn(x), [first]);
      expect(
        (await sql(
          pool,
          'SELECT count(*)::int FROM users '
          'WHERE phone_number = @p',
          {'p': x},
        )).first[0],
        1,
      );
    });
  });

  group('a profile save that crosses another write of the same account', () {
    // `side` holds the account's row. The save under test is started and
    // waits on it; `side` then changes the number and commits. A save that
    // wrote what it had READ before waiting would put the old number, and its
    // proven state, back.
    for (final (what, save) in [
      ('the name', (String id) => repo.updateUser(id, name: 'Awa')),
      (
        'the photo',
        (String id) => repo.updateUser(id, avatarUrl: 'https://x.test/a'),
      ),
    ]) {
      test('a save of $what does not put the old number, or its proven '
          'state, back', () async {
        final x = number();
        final y = number();
        final h = await provenHolder(x);
        final held = await holding(
          (tx) => sql(tx, 'SELECT 1 FROM users WHERE id = @id FOR UPDATE', {
            'id': h,
          }),
          then: (tx) => sql(
            tx,
            'UPDATE users SET phone_number = @y, phone_verified = false '
            'WHERE id = @id',
            {'id': h, 'y': y},
          ),
        );

        final saved = save(h);
        await blockedOn('UPDATE users SET name =%');
        held.release.complete();
        await held.done;
        final result = await no500(saved, 'the save');

        expect((result!.phoneNumber, result.phoneVerified), (y, false));
        final row = await rowOf(h);
        expect((row.$1, row.$2), (y, false));
      });
    }

    test('and when another account has proved the old number meanwhile, the '
        'save is not refused by the index: no 500, one holder', () async {
      final x = number();
      final y = number();
      final h = await provenHolder(x);
      final taker = newId();
      final held = await holding(
        (tx) =>
            sql(tx, 'SELECT 1 FROM users WHERE id = @id FOR UPDATE', {'id': h}),
        then: (tx) async {
          await sql(
            tx,
            'UPDATE users SET phone_number = @y, phone_verified = false '
            'WHERE id = @id',
            {'id': h, 'y': y},
          );
          await plant(tx, taker, x, proven: true);
        },
      );

      final saved = repo.updateUser(h, name: 'Awa');
      await blockedOn('UPDATE users SET name =%');
      held.release.complete();
      await held.done;
      final result = await no500(saved, 'the save');

      expect((result!.phoneNumber, result.phoneVerified), (y, false));
      expect(result.name, 'Awa');
      expect(await provenOn(x), [taker]);
    });
  });

  group('migration 0056 over rows that already break its rule', () {
    // What the counts-only read of production is for (spec §9.2): were a
    // number proven on two accounts there, the new revision would not start.
    late Pool<void> own;
    final db = 'myweli_phone_0056_$run';

    setUpAll(() async {
      final admin = createPool(url);
      await admin.execute('CREATE DATABASE $db');
      await admin.close();
      own = createPool(Uri.parse(url).replace(path: '/$db').toString());
      await withSchemaLock(own, () => runMigrations(own));
      // Back to the schema of the image before this one.
      await own.execute('DROP INDEX users_phone_proven_key');
      await own.execute("DELETE FROM schema_migrations WHERE id LIKE '0056_%'");
    });

    tearDownAll(() async {
      await own.close();
      final admin = createPool(url);
      await admin.execute('DROP DATABASE IF EXISTS $db WITH (FORCE)');
      await admin.close();
    });

    Future<bool> recorded() async => (await own.execute(
      "SELECT 1 FROM schema_migrations WHERE id LIKE '0056_%'",
    )).isNotEmpty;

    test('two accounts proven on one number: it refuses, nothing is '
        'recorded, and it goes in once one of them is not', () async {
      const x = '+2250500000001';
      await plant(own, 'user_a', x, proven: true);
      await plant(own, 'user_b', x, proven: true);
      // The control: typed duplicates alone would not stop it.
      await plant(own, 'user_c', '+2250500000002', proven: false);
      await plant(own, 'user_d', '+2250500000002', proven: false);

      await expectLater(
        runMigrations(own),
        throwsA(isA<UniqueViolationException>()),
      );
      expect(await recorded(), isFalse);

      await own.execute(
        "UPDATE users SET phone_verified = false WHERE id = 'user_b'",
      );
      await runMigrations(own);
      expect(await recorded(), isTrue);
      await expectLater(
        own.execute(
          "UPDATE users SET phone_verified = true WHERE id = 'user_b'",
        ),
        throwsA(isA<UniqueViolationException>()),
      );
    });
  });
}
