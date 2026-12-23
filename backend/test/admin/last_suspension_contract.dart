import 'package:myweli_backend/src/admin/audit_log_repository.dart';
import 'package:test/test.dart';

/// Adds one line to the store under test and answers the time it carries.
/// Called in the order of the story; Postgres's plants its own times, each
/// later than the last.
typedef PlantLine =
    Future<DateTime> Function(
      String action,
      String targetId, {
      String targetType,
      String? reason,
    });

/// [AuditLogRepository.lastSuspension], run against BOTH stores:
/// `last_suspension_test.dart` and `db/postgres_admin_clients_auth_test.dart`.
/// Not a test file itself. docs/design/admin-clients-page-erase.md §8.1.
void lastSuspensionContract({
  required AuditLogRepository Function() repo,
  required PlantLine plant,
}) {
  final run = DateTime.now().microsecondsSinceEpoch;
  var n = 0;
  late String id;
  setUp(() => id = 'user_susp_${n++}_$run');

  test('no ban: null, a lone reactivation included', () async {
    expect(await repo().lastSuspension(id), isNull);
    await plant('user.unban', id);
    expect(await repo().lastSuspension(id), isNull);
  });

  test('a ban that holds: its date in UTC, its reason, not lifted', () async {
    final at = await plant('user.ban', id, reason: 'Abus');
    final s = (await repo().lastSuspension(id))!;
    expect(s, (at: at, reason: 'Abus', liftedAt: null));
    expect(s.at.isUtc, isTrue);
  });

  test('a ban without a reason', () async {
    final at = await plant('user.ban', id);
    expect(await repo().lastSuspension(id), (
      at: at,
      reason: null,
      liftedAt: null,
    ));
  });

  test('a ban lifted: the first reactivation after it, in UTC', () async {
    final at = await plant('user.ban', id, reason: 'Abus');
    final lifted = await plant('user.unban', id);
    await plant('user.unban', id);
    final s = (await repo().lastSuspension(id))!;
    expect(s, (at: at, reason: 'Abus', liftedAt: lifted));
    expect(s.liftedAt!.isUtc, isTrue);
  });

  test('two bans, the second holds: the second, not lifted by the first\'s '
      'reactivation; then lifted by its own', () async {
    await plant('user.ban', id, reason: 'Premier');
    await plant('user.unban', id);
    final at = await plant('user.ban', id, reason: 'Second');
    expect(await repo().lastSuspension(id), (
      at: at,
      reason: 'Second',
      liftedAt: null,
    ));
    final lifted = await plant('user.unban', id);
    expect(await repo().lastSuspension(id), (
      at: at,
      reason: 'Second',
      liftedAt: lifted,
    ));
  });

  test('lines of another client, and of a salon with the same id, never '
      'count', () async {
    await plant('user.ban', '$id-other', reason: 'Autre');
    await plant('user.ban', id, targetType: 'provider', reason: 'Salon');
    expect(await repo().lastSuspension(id), isNull);
    final at = await plant('user.ban', id, reason: 'Abus');
    await plant('user.unban', '$id-other');
    await plant('user.unban', id, targetType: 'provider');
    await plant('user.erase', id);
    expect(await repo().lastSuspension(id), (
      at: at,
      reason: 'Abus',
      liftedAt: null,
    ));
  });
}
