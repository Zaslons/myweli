import 'dart:io';

import 'package:myweli_backend/src/admin/audit_log_repository.dart';
import 'package:myweli_backend/src/db/postgres_salon_subscription_repository.dart';
import 'package:myweli_backend/src/dependencies.dart' as deps;
import 'package:myweli_backend/src/subscription/salon_subscription_repository.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import 'record_payment_contract.dart';

/// Refuses what Postgres's `text` refuses, so the contract can make the
/// line's write fail on this twin too.
class _TextLikePostgres extends InMemoryAuditLogRepository {
  @override
  void appendNow(AuditEntry entry) {
    if (entry.reason?.contains(nul) ?? false) {
      throw const FormatException('invalid byte sequence');
    }
    super.appendNow(entry);
  }
}

/// A pool that runs a transaction and refuses any statement sent outside it.
/// Every statement answers the one offer row.
class _TransactionOnlyPool implements Pool<void> {
  final tx = _RecordingTx();

  @override
  Future<R> runTx<R>(
    Future<R> Function(TxSession session) fn, {
    TransactionSettings? settings,
    void locality,
  }) => fn(tx);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('outside the transaction: ${invocation.memberName}');
}

class _RecordingTx implements TxSession {
  int statements = 0;

  @override
  Future<Result> execute(
    Object query, {
    Object? parameters,
    bool ignoreRows = false,
    QueryMode? queryMode,
    Duration? timeout,
  }) async {
    statements++;
    final at = DateTime.utc(2027, 2, 23);
    final row = <String, Object?>{
      'provider_id': 'p1',
      'tier': 'pro',
      'trial_ends_at': at,
      'chosen_at': at,
      'paid_until': at,
      'unpublished_at': null,
    };
    final schema = ResultSchema([
      for (final name in row.keys)
        ResultSchemaColumn(
          typeOid: 0,
          type: Type.unspecified,
          columnName: name,
        ),
    ]);
    return Result(
      rows: [ResultRow(values: row.values.toList(), schema: schema)],
      affectedRows: 1,
      schema: schema,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('recordPayment — the twin contract (in-memory)', () {
    late InMemoryAuditLogRepository audit;
    late InMemorySalonSubscriptionRepository repo;
    var n = 0;

    setUp(() {
      audit = _TextLikePostgres();
      repo = InMemorySalonSubscriptionRepository(audit: audit);
    });

    recordPaymentContract(
      repo: () => repo,
      audit: () => audit,
      salon: () async => 'salon_${n++}',
    );
  });

  test('a store built without an audit log refuses to record a payment: it '
      'throws, and the date is unchanged', () async {
    final repo = InMemorySalonSubscriptionRepository();
    await repo.create(
      providerId: 'p1',
      tier: 'pro',
      trialEndsAt: DateTime.utc(2027, 2, 23),
    );
    await expectLater(
      repo.recordPayment(
        'p1',
        readPaidUntil: null,
        paidUntil: DateTime.utc(2027, 5, 24),
        audit: (
          actorAdminId: 'admin_1',
          action: 'subscription.paid',
          targetType: 'provider',
          targetId: 'p1',
          reason: null,
          metadata: const {},
        ),
      ),
      throwsStateError,
    );
    expect((await repo.byProvider('p1'))!.paidUntil, isNull);
  });

  // The line is the last statement, so the contract's failing line cannot
  // tell an insert inside the transaction from one sent beside it: both throw
  // and roll the date back. Beside it, a commit that fails would leave a line
  // for a payment nobody recorded.
  test('Postgres: the date, the warnings and the line are sent on the one '
      'transaction', () async {
    final pool = _TransactionOnlyPool();
    final row = await PostgresSalonSubscriptionRepository(pool).recordPayment(
      'p1',
      readPaidUntil: null,
      paidUntil: DateTime.utc(2027, 5, 24),
      audit: (
        actorAdminId: 'admin_1',
        action: 'subscription.paid',
        targetType: 'provider',
        targetId: 'p1',
        reason: null,
        metadata: const {},
      ),
    );
    expect(row, isNotNull);
    expect(pool.tx.statements, 3);
  });

  group('the composition root', () {
    test(
      'a payment recorded through it is in the Journal it serves',
      () async {
        const id = 'provider1'; // a seeded salon
        await deps.salonSubscriptionRepository.createIfAbsent(
          providerId: id,
          tier: 'pro',
          trialEndsAt: DateTime.now().toUtc().add(const Duration(days: 90)),
        );
        final r = await deps.adminProviderService.markSubscriptionPaid(
          'admin_1',
          id,
          3,
          note: 'Wave',
        );
        expect(r.ok, isTrue, reason: '${r.error}');
        final line = (await deps.auditLogRepository.list()).items.single;
        expect(line['action'], 'subscription.paid');
        expect(line['targetId'], id);
        expect(line['reason'], 'Wave');
      },
      skip: Platform.environment['DATABASE_URL'] == null
          ? null
          : 'the composition root is in memory only without DATABASE_URL',
    );

    // CI's test job sets DATABASE_URL, so the case above does not run there:
    // this one reads the wiring from the source, in every run.
    test('its in-memory store is given the audit log', () {
      final src = File('lib/src/dependencies.dart')
          .readAsStringSync()
          .replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), '')
          .replaceAll(RegExp(r'//[^\n]*'), '')
          .replaceAll(RegExp(r'\s+'), ' ');
      expect(
        src,
        contains(
          'InMemorySalonSubscriptionRepository( '
          'audit: auditLogRepository as InMemoryAuditLogRepository, )',
        ),
      );
    });
  });
}
