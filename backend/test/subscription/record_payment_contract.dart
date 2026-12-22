import 'package:myweli_backend/src/admin/audit_log_repository.dart';
import 'package:myweli_backend/src/subscription/salon_subscription_repository.dart';
import 'package:test/test.dart';

/// The contract of [SalonSubscriptionRepository.recordPayment], run against
/// BOTH twins — the in-memory one (`record_payment_test.dart`) and Postgres
/// (`db/postgres_repositories_test.dart`). Not a test file itself: each
/// caller runs it inside its own group.
///
/// docs/design/admin-salon-page-offer-payment.md §5.1: the date, the cleared
/// notices and the Journal line are one write, conditional on the paid-until
/// date the caller read.
///
/// [repo] and [audit] are the store under test and the audit log it writes
/// to. [salon] makes a salon the store accepts, with no offer row. The audit
/// log must refuse a reason holding [nul], as Postgres's `text` does: it is
/// how a payment's last write is made to fail here.
void recordPaymentContract({
  required SalonSubscriptionRepository Function() repo,
  required AuditLogRepository Function() audit,
  required Future<String> Function() salon,
}) {
  final trialEndsAt = DateTime.utc(2027, 2, 23, 9);
  // Microseconds, as both stores keep them.
  final before = DateTime.utc(2027, 1, 4, 9, 12, 44, 301, 456);
  final after = DateTime.utc(2027, 5, 24, 9);

  AuditEntry line(String id, {String? reason = 'Wave'}) => (
    actorAdminId: 'admin_1',
    action: 'subscription.paid',
    targetType: 'provider',
    targetId: id,
    reason: reason,
    metadata: const {'months': 3, 'paidUntilBefore': null},
  );

  /// A salon on a trial, paid until [paidUntil], one warning already sent.
  Future<String> offer({DateTime? paidUntil}) async {
    final id = await salon();
    await repo().createIfAbsent(
      providerId: id,
      tier: 'business',
      trialEndsAt: trialEndsAt,
    );
    if (paidUntil != null) await repo().update(id, paidUntil: paidUntil);
    expect(await repo().markNoticeIfNew(id, 'grace'), isTrue);
    return id;
  }

  Future<DateTime?> storedDate(String id) async =>
      (await repo().byProvider(id))!.paidUntil?.toUtc();

  Future<List<Map<String, dynamic>>> linesOf(String id) async => [
    for (final l in (await audit().list(
      pageSize: 1000,
      action: 'subscription.paid',
    )).items)
      if (l['targetId'] == id) l,
  ];

  Future<void> nothingWritten(String id, {required DateTime? date}) async {
    expect(await storedDate(id), date);
    expect(
      await repo().markNoticeIfNew(id, 'grace'),
      isFalse,
      reason: 'the warnings are not cleared',
    );
    expect(await linesOf(id), isEmpty);
  }

  for (final read in [null, before]) {
    test('from ${read ?? 'no payment yet'}: the date, the cleared warnings '
        'and the line', () async {
      final id = await offer(paidUntil: read);
      final other = await offer();
      final row = (await repo().recordPayment(
        id,
        readPaidUntil: (await repo().byProvider(id))!.paidUntil,
        paidUntil: after,
        audit: line(id),
      ))!;
      expect(row.paidUntil?.toUtc(), after);
      expect(row.tier, 'business');
      expect(row.trialEndsAt.toUtc(), trialEndsAt);
      expect(await storedDate(id), after);
      expect(await repo().markNoticeIfNew(id, 'grace'), isTrue);
      final written = (await linesOf(id)).single;
      expect(written['actorAdminId'], 'admin_1');
      expect(written['targetType'], 'provider');
      expect(written['reason'], 'Wave');
      expect(written['metadata'], {'months': 3, 'paidUntilBefore': null});
      await nothingWritten(other, date: null);
    });
  }

  for (final (what, date, read) in [
    ('a payment landed since « no payment yet »', before, null),
    ('the date read is gone', null, before),
    (
      'one microsecond away',
      before,
      before.add(const Duration(microseconds: 1)),
    ),
  ]) {
    test('a stale read ($what): null, and none of the three', () async {
      final id = await offer(paidUntil: date);
      final row = await repo().recordPayment(
        id,
        readPaidUntil: read,
        paidUntil: after,
        audit: line(id),
      );
      expect(row, isNull);
      await nothingWritten(id, date: date);
    });
  }

  test('no offer row: null, no line, and no row made', () async {
    final id = await salon();
    final row = await repo().recordPayment(
      id,
      readPaidUntil: null,
      paidUntil: after,
      audit: line(id),
    );
    expect(row, isNull);
    expect(await repo().byProvider(id), isNull);
    expect(await linesOf(id), isEmpty);
  });

  test('the line cannot be written: it throws, and the date and the '
      'warnings are as they were', () async {
    final id = await offer(paidUntil: before);
    await expectLater(
      repo().recordPayment(
        id,
        readPaidUntil: before,
        paidUntil: after,
        audit: line(id, reason: 'a${nul}b'),
      ),
      throwsA(isA<Exception>()),
    );
    await nothingWritten(id, date: before);
  });

  test('two payments from the same read: one is recorded, the other answers '
      'null', () async {
    final id = await offer();
    final results = await Future.wait([
      for (final months in [30, 90])
        repo().recordPayment(
          id,
          readPaidUntil: null,
          paidUntil: trialEndsAt.add(Duration(days: months)),
          audit: line(id),
        ),
    ]);
    final recorded = results.nonNulls.single;
    expect(await storedDate(id), recorded.paidUntil?.toUtc());
    expect(await linesOf(id), hasLength(1));
  });
}

/// U+0000, which Postgres refuses in a `text` value.
final nul = String.fromCharCode(0);
