import 'dart:io';

import 'package:myweli_backend/src/auth/tokens.dart';
import 'package:myweli_backend/src/db/database.dart';
import 'package:myweli_backend/src/db/migrations.dart';
import 'package:myweli_backend/src/db/postgres_auth_repository.dart';
import 'package:myweli_backend/src/db/postgres_messaging_outbox_repository.dart';
import 'package:myweli_backend/src/maintenance/expired_code_prune.dart';
import 'package:myweli_backend/src/messaging/messaging_outbox_repository.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

/// B2 against a real Postgres (docs/design/consumer-privacy-truth.md §3.1,
/// §3.3): the message log's 90 days, migration 0053's deletion of the rows a
/// switched-off provider wrote, and the expired sign-in codes' nightly prune.
///
/// **What memory cannot attest:** the `created_at` the database writes, the
/// `timestamptz` comparison of the cutoff, the batched `ctid` delete, a
/// migration run by the real runner, and three real tables.
///
/// **On a database of its own**, created and dropped here: `dart test` runs
/// files concurrently on one database, `postgres_repositories_test.dart`
/// TRUNCATEs `otp_codes` before each of its tests, and this file's prunes and
/// migration delete table-wide — sharing would flake both ways (the pattern of
/// `migration_timeouts_postgres_test.dart`).
void main() {
  final url = Platform.environment['DATABASE_URL'];
  if (url == null || url.isEmpty) {
    test(
      'postgres B2 retention (skipped — set DATABASE_URL to run)',
      () {},
      skip: 'requires DATABASE_URL',
    );
    return;
  }

  late Pool<void> pool;
  final run = DateTime.now().microsecondsSinceEpoch;
  final ownDb = 'myweli_b2_$run';
  var seq = 0;
  String fresh(String what) => 'b2-$what-$run-${seq++}';

  setUpAll(() async {
    final admin = createPool(url);
    await admin.execute('CREATE DATABASE $ownDb');
    await admin.close();
    pool = createPool(Uri.parse(url).replace(path: '/$ownDb').toString());
    await withSchemaLock(pool, () => runMigrations(pool));
  });

  tearDownAll(() async {
    await pool.close();
    final admin = createPool(url);
    await admin.execute('DROP DATABASE IF EXISTS $ownDb WITH (FORCE)');
    await admin.close();
  });

  Future<void> insertMessage(
    String id, {
    required String status,
    required Duration age,
  }) => pool.execute(
    Sql.named(
      'INSERT INTO outbound_messages '
      '(id, recipient_phone, channel, template, body, status, created_at) '
      "VALUES (@id, '+2250700000000', 'sms', 'cancelled', 'x', @st, "
      'now() - make_interval(secs => @age))',
    ),
    parameters: {'id': id, 'st': status, 'age': age.inSeconds},
  );

  Future<bool> messageExists(String id) async => (await pool.execute(
    Sql.named('SELECT 1 FROM outbound_messages WHERE id = @id'),
    parameters: {'id': id},
  )).isNotEmpty;

  group('the message log', () {
    test('the prune: a row of 91 days goes, one of 89 days stays', () async {
      final old = fresh('msg-old');
      final recent = fresh('msg-recent');
      await insertMessage(old, status: 'sent', age: const Duration(days: 91));
      await insertMessage(
        recent,
        status: 'sent',
        age: const Duration(days: 89),
      );
      final pruned = await PostgresMessagingOutboxRepository(
        pool,
      ).prune(kOutboundMessageRetention);
      expect(pruned, greaterThanOrEqualTo(1));
      expect(await messageExists(old), isFalse);
      expect(await messageExists(recent), isTrue);
    });

    test('migration 0053, run by the real runner: every `failed` row goes, '
        'a `sent` one stays', () async {
      final unsent = fresh('msg-unsent');
      final sent = fresh('msg-sent');
      await insertMessage(unsent, status: 'failed', age: Duration.zero);
      await insertMessage(sent, status: 'sent', age: Duration.zero);
      // Forget that 0053 ran, then let the runner apply it again — the only
      // way to watch the statement the list holds, not a copy of it.
      await withSchemaLock(pool, () async {
        await pool.execute(
          "DELETE FROM schema_migrations WHERE id = '0053_outbound_messages_unsent'",
        );
        await runMigrations(pool);
      });
      expect(await messageExists(unsent), isFalse);
      expect(await messageExists(sent), isTrue);
      final recorded = await pool.execute(
        "SELECT 1 FROM schema_migrations WHERE id = '0053_outbound_messages_unsent'",
      );
      expect(recorded, isNotEmpty, reason: 'recorded again, never run twice');
    });
  });

  // B2's review: the photo is written only when a save names one (the race
  // itself is pinned on the statement, `b2_avatar_write_test.dart`).
  test('the photo write: a name save keeps it, a photo save sets it, '
      "'' clears it", () async {
    final id = fresh('user');
    await pool.execute(
      Sql.named(
        'INSERT INTO users (id, email, avatar_url) VALUES (@id, @e, @a)',
      ),
      parameters: {'id': id, 'e': '$id@example.test', 'a': 'https://cdn/a'},
    );
    final repo = PostgresAuthRepository(
      pool,
      tokens: TokenService(secret: 'test-secret'),
      echoDevCode: true,
    );
    expect(
      (await repo.updateUser(id, name: 'Awa'))!.avatarUrl,
      'https://cdn/a',
    );
    expect(
      (await repo.updateUser(id, avatarUrl: 'https://cdn/b'))!.avatarUrl,
      'https://cdn/b',
    );
    expect((await repo.updateUser(id, avatarUrl: ''))!.avatarUrl, '');
  });

  group('the expired sign-in codes (decision 293)', () {
    /// One row per table at [expiresIn] from now (negative = already expired).
    Future<Map<String, String>> insertCodes(Duration expiresIn) async {
      final keys = <String, String>{};
      for (final table in kSignInCodeTables) {
        final key = table == 'otp_codes'
            ? '+225${fresh('p').hashCode.abs()}'
            : '${fresh('mail')}@example.test';
        final column = table == 'otp_codes' ? 'phone_number' : 'email';
        await pool.execute(
          Sql.named(
            'INSERT INTO $table ($column, code_hash, expires_at, '
            'attempts_left, resends_left) VALUES (@k, @h, '
            'now() + make_interval(secs => @s), 5, 3)',
          ),
          parameters: {'k': key, 'h': 'hash', 's': expiresIn.inSeconds},
        );
        keys[table] = key;
      }
      return keys;
    }

    Future<bool> codeExists(String table, String key) async {
      final column = table == 'otp_codes' ? 'phone_number' : 'email';
      return (await pool.execute(
        Sql.named('SELECT 1 FROM $table WHERE $column = @k'),
        parameters: {'k': key},
      )).isNotEmpty;
    }

    test('expired 25 h ago: gone, on all three tables; expired 23 h ago or '
        'unexpired: kept', () async {
      final old = await insertCodes(const Duration(hours: -25));
      final recent = await insertCodes(const Duration(hours: -23));
      final live = await insertCodes(const Duration(minutes: 5));

      final pruned = await PostgresExpiredCodePrune(
        pool,
      ).prune(kExpiredCodeGrace);
      expect(pruned, greaterThanOrEqualTo(3));

      for (final table in kSignInCodeTables) {
        expect(await codeExists(table, old[table]!), isFalse, reason: table);
        expect(await codeExists(table, recent[table]!), isTrue, reason: table);
        expect(await codeExists(table, live[table]!), isTrue, reason: table);
      }
    });

    test('the grace is the policy’s day', () {
      expect(kExpiredCodeGrace, const Duration(days: 1));
      expect(kSignInCodeTables, [
        'otp_codes',
        'email_otp_codes',
        'provider_email_otp_codes',
      ]);
    });
  });
}
