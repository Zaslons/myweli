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
import '../demo/demo_client_contract.dart';

/// The store-review account of the client app (T90) against a real Postgres:
/// the upsert that puts it back, the cascade of its deletion, the read of its
/// bookings.
///
/// **On a database of its own,** as `postgres_client_contact_test.dart`:
/// `postgres_repositories_test.dart` TRUNCATEs these tables, and `dart test`
/// runs the files concurrently.
void main() {
  final url = Platform.environment['DATABASE_URL'];
  if (url == null || url.isEmpty) {
    test(
      'postgres review account (skipped — set DATABASE_URL to run)',
      () {},
      skip: 'requires DATABASE_URL',
    );
    return;
  }

  late Pool<void> pool;
  final ownDb = 'myweli_demo_${DateTime.now().microsecondsSinceEpoch}';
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

  demoClientContract(
    () async {
      await pool.execute(
        'TRUNCATE appointments, users, otp_codes, email_otp_codes, '
        'refresh_tokens, provider_users, provider_refresh_tokens, '
        'provider_members, salon_clients, provider_audit_log CASCADE',
      );
      return DemoWorld(
        ContactWorld(
          users: PostgresAuthRepository(
            pool,
            tokens: tokens,
            echoDevCode: true,
          ),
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
          setTimezone: (_, _) async {},
        ),
      );
    },
    plantEmail: (w, id, email, {required proven}) async {
      await pool.execute(
        Sql.named('UPDATE users SET email = NULL WHERE lower(email) = @e'),
        parameters: {'e': email},
      );
      await pool.execute(
        Sql.named(
          'UPDATE users SET email = @e, email_verified = @v WHERE id = @id',
        ),
        parameters: {'e': email, 'v': proven, 'id': id},
      );
    },
  );
}
