@Tags(['postgres'])
library;

import 'dart:async';
import 'dart:io';

import 'package:myweli_backend/src/admin/disputes_repository.dart';
import 'package:myweli_backend/src/db/database.dart';
import 'package:myweli_backend/src/db/migrations.dart';
import 'package:myweli_backend/src/db/postgres_appointment_repository.dart';
import 'package:myweli_backend/src/db/postgres_audit_log_repository.dart';
import 'package:myweli_backend/src/db/postgres_disputes_repository.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import '../admin/disputes_repository_contract.dart';

/// The disputes' store against a real Postgres
/// (docs/design/admin-clients-page-erase.md §8.2): the contract, and what
/// memory cannot attest — one transaction, its lock, its retry.
///
/// **On a database of its own**, created and dropped here: another file
/// empties `appointments` while this one runs.
void main() {
  final url = Platform.environment['DATABASE_URL'];
  if (url == null || url.isEmpty) {
    test(
      'postgres disputes (skipped — set DATABASE_URL to run)',
      () {},
      skip: 'requires DATABASE_URL',
    );
    return;
  }

  late Pool<void> pool;

  /// The test's own hands: it holds the lock, and probes.
  late Pool<void> side;
  final run = DateTime.now().microsecondsSinceEpoch;
  final ownDb = 'myweli_disputes_$run';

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
  late final repo = PostgresDisputesRepository(pool);
  late final appointments = PostgresAppointmentRepository(pool);
  late final audit = PostgresAuditLogRepository(pool);

  disputesRepositoryContract(
    repo: () => repo,
    appointments: () => appointments,
    audit: () => audit,
    plant:
        ({
          required id,
          required appointmentId,
          required status,
          required createdAt,
        }) => pool.execute(
          Sql.named(
            'INSERT INTO disputes '
            '(id, appointment_id, opened_by, reason, status, created_at) '
            "VALUES (@id, @a, 'admin_planted', 'planted', @s, @at)",
          ),
          parameters: {
            'id': id,
            'a': appointmentId,
            's': status,
            'at': createdAt,
          },
        ),
  );

  group('one transaction', () {
    var seq = 0;
    late String booking;
    setUp(() async {
      booking = 'appt_tx_${seq++}';
      await appointments.create({
        'id': booking,
        'currency': 'XOF',
        'userId': 'user_tx',
        'providerId': 'p_tx',
        'serviceIds': ['s1'],
        'appointmentDate': DateTime.utc(2026, 3).toIso8601String(),
        'status': 'completed',
        'totalPrice': 1000,
        'createdAt': DateTime.utc(2026, 2).toIso8601String(),
      });
    });

    Future<DisputeOpening> open({String reason = 'Absence'}) => repo.openIfNone(
      appointmentId: booking,
      openedBy: 'admin_1',
      reason: reason,
      audit: (id) => (
        actorAdminId: 'admin_1',
        action: 'dispute.open',
        targetType: 'appointment',
        targetId: booking,
        reason: reason,
        metadata: {'disputeId': id},
      ),
    );

    Future<List<String>> disputes() async => [
      for (final d in await repo.forAppointments([booking])) d.id,
    ];
    Future<List<Object?>> lines() async => [
      for (final l in (await audit.list(pageSize: 1000)).items)
        if (l['targetId'] == booking) (l['metadata'] as Map)['disputeId'],
    ];

    // Two calls started together may not overlap: here the test holds the
    // booking until both wait for it.
    test('two waiting on the booking: one is opened, the other told of '
        'it', () async {
      final held = Completer<void>();
      final release = Completer<void>();
      addTearDown(() {
        if (!release.isCompleted) release.complete();
      });
      final holder = side.runTx((tx) async {
        await tx.execute(
          Sql.named(
            'SELECT 1 FROM appointments WHERE id = @a FOR NO KEY UPDATE',
          ),
          parameters: {'a': booking},
        );
        held.complete();
        await release.future;
      });
      await held.future;
      final both = Future.wait([open(), open()]);
      var waiting = 0;
      for (var i = 0; i < 500 && waiting != 2; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        waiting =
            (await side.execute(
                  'SELECT count(*)::int FROM pg_stat_activity '
                  'WHERE datname = current_database() '
                  "AND wait_event_type = 'Lock' "
                  "AND query LIKE 'SELECT id FROM appointments%'",
                )).first[0]!
                as int;
      }
      release.complete();
      await holder;
      final done = await both;
      expect(waiting, 2, reason: 'the premise: both wait on the booking');
      final id = done.whereType<DisputeOpened>().single.row['id'];
      expect(done.whereType<DisputeAlreadyOpen>().single.id, id);
      expect(await disputes(), [id]);
      expect(await lines(), [id]);
    });

    // The contract's refused line cannot tell an insert inside the transaction
    // from one sent beside it: both throw, and the dispute is rolled back.
    // Here the line is good and the COMMIT fails.
    test('the commit fails: no dispute, and no line either', () async {
      await pool.execute(
        r'CREATE FUNCTION mw_test_no_commit() RETURNS trigger '
        r"LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'no commit'; END $$",
      );
      await pool.execute(
        'CREATE CONSTRAINT TRIGGER mw_test_no_commit AFTER INSERT ON disputes '
        'DEFERRABLE INITIALLY DEFERRED FOR EACH ROW '
        "WHEN (NEW.reason = 'no-commit') EXECUTE FUNCTION mw_test_no_commit()",
      );
      await expectLater(
        open(reason: 'no-commit'),
        throwsA(isA<ServerException>()),
      );
      expect(await disputes(), isEmpty);
      expect(await lines(), isEmpty);
    });

    test('aborted once by a deadlock: run again, one dispute, one '
        'line', () async {
      // A sequence is not rolled back, so only the first run is aborted.
      await pool.execute('CREATE SEQUENCE mw_test_runs');
      await pool.execute(
        r'CREATE FUNCTION mw_test_deadlock() RETURNS trigger '
        r"LANGUAGE plpgsql AS $$ BEGIN IF nextval('mw_test_runs') = 1 THEN "
        r"RAISE EXCEPTION 'deadlock' USING ERRCODE = '40P01'; END IF; "
        r'RETURN NULL; END $$',
      );
      await pool.execute(
        'CREATE CONSTRAINT TRIGGER mw_test_deadlock AFTER INSERT ON disputes '
        'DEFERRABLE INITIALLY DEFERRED FOR EACH ROW '
        "WHEN (NEW.reason = 'deadlock') EXECUTE FUNCTION mw_test_deadlock()",
      );
      final opened = await open(reason: 'deadlock');
      final id = (opened as DisputeOpened).row['id'];
      expect(await disputes(), [id]);
      expect(await lines(), [id]);
    });
  });
}
