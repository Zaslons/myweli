@Tags(['postgres'])
library;

import 'dart:io';

import 'package:myweli_backend/src/auth/tokens.dart';
import 'package:myweli_backend/src/boot_config.dart';
import 'package:myweli_backend/src/db/database.dart';
import 'package:myweli_backend/src/db/migrations.dart';
import 'package:myweli_backend/src/db/postgres_appointment_repository.dart';
import 'package:myweli_backend/src/db/postgres_auth_repository.dart';
import 'package:myweli_backend/src/db/postgres_clients_repository.dart';
import 'package:myweli_backend/src/db/postgres_membership_repository.dart';
import 'package:myweli_backend/src/db/postgres_provider_audit_repository.dart';
import 'package:myweli_backend/src/db/postgres_provider_auth_repository.dart';
import 'package:myweli_backend/src/db/postgres_providers_repository.dart';
import 'package:myweli_backend/src/salon_time.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import '../appointments/client_contact_contract.dart';

/// Decision 297 against a real Postgres: the number is a read of `users`, its
/// trace an insert into `provider_audit_log`, and the role a read of the
/// members — the production path end to end.
///
/// **On a database of its own** (the pattern of
/// `postgres_session_end_test.dart`): `postgres_repositories_test.dart`
/// TRUNCATEs these very tables before each of its tests, and `dart test` runs
/// the files concurrently.
void main() {
  final url = Platform.environment['DATABASE_URL'];
  if (url == null || url.isEmpty) {
    test(
      'postgres client contact (skipped — set DATABASE_URL to run)',
      () {},
      skip: 'requires DATABASE_URL',
    );
    return;
  }

  late Pool<void> pool;
  final ownDb = 'myweli_contact_${DateTime.now().microsecondsSinceEpoch}';
  final tokens = TokenService(secret: 'test-secret');

  setUpAll(() async {
    initSalonTime();
    final admin = createPool(url);
    await admin.execute('CREATE DATABASE $ownDb');
    await admin.close();
    pool = createPool(Uri.parse(url).replace(path: '/$ownDb').toString());
    await withSchemaLock(pool, () async {
      await runMigrations(pool);
      await seedProvidersIfEmpty(pool, env: Env.dev);
      await backfillCatalogueIfNeeded(pool);
    });
  });

  tearDownAll(() async {
    await pool.close();
    final admin = createPool(url);
    await admin.execute('DROP DATABASE IF EXISTS $ownDb WITH (FORCE)');
    await admin.close();
  });

  clientContactContract(() async {
    await pool.execute(
      'TRUNCATE appointments, users, otp_codes, refresh_tokens, '
      'provider_users, provider_refresh_tokens, salon_clients, '
      'provider_audit_log CASCADE',
    );
    return ContactWorld(
      users: PostgresAuthRepository(pool, tokens: tokens, echoDevCode: true),
      providerAuth: PostgresProviderAuthRepository(
        pool,
        tokens: tokens,
        echoDevCode: true,
      ),
      memberships: PostgresMembershipRepository(pool),
      providers: PostgresProvidersRepository(pool),
      appts: PostgresAppointmentRepository(pool),
      cards: PostgresClientsRepository(pool),
      audit: PostgresProviderAuditLogRepository(pool),
      setTimezone: (id, tzName) => pool.execute(
        Sql.named(
          // The seed stores its document as a JSON string; the repository
          // reads either form.
          "UPDATE providers SET data = jsonb_set(CASE jsonb_typeof(data) "
          "WHEN 'string' THEN (data #>> '{}')::jsonb ELSE data END, "
          "'{timezone}', to_jsonb(@tz:text)) WHERE id = @id",
        ),
        parameters: {'id': id, 'tz': tzName},
      ),
    );
  });
}
