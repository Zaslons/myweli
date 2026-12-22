import 'package:myweli_backend/src/admin/audit_log_repository.dart';
import 'package:myweli_backend/src/admin/disputes_repository.dart';
import 'package:myweli_backend/src/appointments/appointment_repository.dart';
import 'package:test/test.dart';

import 'text_like_audit_log.dart';

/// Puts a dispute in the store without [DisputesRepository.openIfNone], which
/// cannot make two open ones on a booking; old data may hold them.
typedef PlantDispute =
    Future<void> Function({
      required String id,
      required String appointmentId,
      required String status,
      required DateTime createdAt,
    });

/// The admin console's three calls on disputes, run against BOTH stores:
/// `disputes_repository_test.dart` and `db/postgres_disputes_test.dart`. Not a
/// test file itself. docs/design/admin-clients-page-erase.md §3.9, §8.2.
///
/// [audit] is the log [repo] writes to; it refuses a reason holding [nul].
void disputesRepositoryContract({
  required DisputesRepository Function() repo,
  required AppointmentRepository Function() appointments,
  required AuditLogRepository Function() audit,
  required PlantDispute plant,
}) {
  final run = DateTime.now().microsecondsSinceEpoch;
  final t0 = DateTime.utc(2026, 3, 1, 9);
  var n = 0;
  late String client;
  late String booking;

  Future<String> book({
    required String userId,
    String providerId = 'p_1',
    DateTime? at,
  }) async {
    final id = 'appt_${n++}_$run';
    final stored = await appointments().create({
      'id': id,
      'currency': 'XOF',
      'userId': userId,
      'providerId': providerId,
      'serviceIds': ['s1'],
      'appointmentDate': (at ?? t0).toIso8601String(),
      'status': 'completed',
      'totalPrice': 1000,
      'createdAt': t0.toIso8601String(),
    });
    expect(stored, isNotNull);
    return id;
  }

  setUp(() async {
    client = 'user_${n++}_$run';
    booking = await book(userId: client);
  });

  Future<DisputeOpening> open(String on, {String reason = 'Absence'}) =>
      repo().openIfNone(
        appointmentId: on,
        openedBy: 'admin_1',
        reason: reason,
        audit: (id) => (
          actorAdminId: 'admin_1',
          action: 'dispute.open',
          targetType: 'appointment',
          targetId: on,
          reason: reason,
          metadata: {'disputeId': id},
        ),
      );

  Future<List<String>> disputesOn(String on) async => [
    for (final d in await repo().forAppointments([on])) d.id,
  ];

  /// The disputes named by the log's lines on [on].
  Future<List<Object?>> linesOn(String on) async => [
    for (final l in (await audit().list(pageSize: 1000)).items)
      if (l['targetId'] == on) (l['metadata'] as Map)['disputeId'],
  ];

  group('openIfNone', () {
    test('opens a dispute, and one line names it', () async {
      final opened = await open(booking, reason: 'Pas de prestation');
      final row = (opened as DisputeOpened).row;
      expect(row, containsPair('appointmentId', booking));
      expect(row, containsPair('openedBy', 'admin_1'));
      expect(row, containsPair('status', 'open'));
      expect(row, containsPair('reason', 'Pas de prestation'));
      expect(row, containsPair('resolution', null));
      expect(await repo().byId(row['id'] as String), row);
      expect(await linesOn(booking), [row['id']]);
    });

    test('one is open already: its id, one dispute, one line', () async {
      final first = (await open(booking) as DisputeOpened).row['id'];
      final again = await open(booking, reason: 'Autre motif');
      expect((again as DisputeAlreadyOpen).id, first);
      expect(await disputesOn(booking), [first]);
      expect(await linesOn(booking), [first]);
    });

    test('old data holds two open ones: the id of the oldest', () async {
      final late = '$booking-a', early = '$booking-b';
      await plant(
        id: late,
        appointmentId: booking,
        status: 'open',
        createdAt: t0.add(const Duration(days: 1)),
      );
      await plant(
        id: early,
        appointmentId: booking,
        status: 'open',
        createdAt: t0,
      );
      expect((await open(booking) as DisputeAlreadyOpen).id, early);
    });

    test('two of one instant: the first by the bytes of its id', () async {
      // A linguistic collation puts « a » before « B ».
      for (final id in ['a', 'B']) {
        await plant(
          id: '$booking-$id',
          appointmentId: booking,
          status: 'open',
          createdAt: t0,
        );
      }
      expect((await open(booking) as DisputeAlreadyOpen).id, '$booking-B');
    });

    test('two at once: one is opened, the other told of it', () async {
      final both = await Future.wait([open(booking), open(booking)]);
      final id = both.whereType<DisputeOpened>().single.row['id'];
      expect(both.whereType<DisputeAlreadyOpen>().single.id, id);
      expect(await disputesOn(booking), [id]);
      expect(await linesOn(booking), [id]);
    });

    test('once resolved, another can be opened', () async {
      final first = (await open(booking) as DisputeOpened).row['id'] as String;
      await repo().resolve(first, resolution: 'Classé', resolvedBy: 'admin_1');
      final second = (await open(booking) as DisputeOpened).row['id'];
      expect(await disputesOn(booking), [first, second]);
    });

    test('another booking\'s open dispute does not count', () async {
      await open(await book(userId: client, at: t0));
      expect(await open(booking), isA<DisputeOpened>());
    });

    test('no such booking: nothing is written', () async {
      final missing = '$booking-missing';
      expect(await open(missing), isA<DisputeAppointmentMissing>());
      expect(await disputesOn(missing), isEmpty);
      expect(await linesOn(missing), isEmpty);
    });

    test('its line cannot be written: no dispute is left', () async {
      // The dispute's own reason is good: only the line is refused.
      await expectLater(
        repo().openIfNone(
          appointmentId: booking,
          openedBy: 'admin_1',
          reason: 'Absence',
          audit: (id) => (
            actorAdminId: 'admin_1',
            action: 'dispute.open',
            targetType: 'appointment',
            targetId: booking,
            reason: nul,
            metadata: {'disputeId': id},
          ),
        ),
        throwsA(isA<Exception>()),
      );
      expect(await disputesOn(booking), isEmpty);
      expect(await linesOn(booking), isEmpty);
    });
  });

  group('forAppointments', () {
    test('every dispute of the bookings asked for, oldest first, in UTC; '
        'nothing of another', () async {
      final second = await book(userId: client);
      final third = await book(userId: client);
      Future<void> at(String id, String on, int day, String status) => plant(
        id: '$booking-$id',
        appointmentId: on,
        status: status,
        createdAt: t0.add(Duration(days: day)),
      );
      // Neither in the order of their dates nor of their ids.
      await at('b', second, 3, 'resolved');
      await at('d', booking, 1, 'resolved');
      await at('c', booking, 2, 'open');
      await at('x', third, 0, 'open');
      final marks = await repo().forAppointments([
        booking,
        second,
        'appt_unknown',
      ]);
      expect(marks, [
        (
          id: '$booking-d',
          appointmentId: booking,
          status: 'resolved',
          createdAt: t0.add(const Duration(days: 1)),
        ),
        (
          id: '$booking-c',
          appointmentId: booking,
          status: 'open',
          createdAt: t0.add(const Duration(days: 2)),
        ),
        (
          id: '$booking-b',
          appointmentId: second,
          status: 'resolved',
          createdAt: t0.add(const Duration(days: 3)),
        ),
      ]);
      expect(marks.every((m) => m.createdAt.isUtc), isTrue);
    });

    test('two of one instant are ordered by the bytes of their id', () async {
      for (final id in ['c', 'a', 'B']) {
        await plant(
          id: '$booking-$id',
          appointmentId: booking,
          status: 'resolved',
          createdAt: t0,
        );
      }
      expect(await disputesOn(booking), [
        '$booking-B',
        '$booking-a',
        '$booking-c',
      ]);
    });

    test('no booking asked for, or none with a dispute: nothing', () async {
      await open(booking);
      expect(await repo().forAppointments(const []), isEmpty);
      expect(await repo().forAppointments(const ['appt_unknown']), isEmpty);
    });
  });

  group('openForUser', () {
    test('the open ones of this client, oldest first, with their booking\'s '
        'date in UTC and salon', () async {
      final day = t0.add(const Duration(days: 40));
      final elsewhere = await book(userId: client, providerId: 'p_2', at: day);
      final others = await book(userId: 'other_$client');
      Future<void> at(String id, String on, int day, String status) => plant(
        id: '$booking-$id',
        appointmentId: on,
        status: status,
        createdAt: t0.add(Duration(days: day)),
      );
      // The first dispute is on the later booking, and has the later id.
      await at('a', booking, 5, 'open');
      await at('z', elsewhere, 1, 'open');
      await at('r', booking, 0, 'resolved');
      await at('o', others, 0, 'open');
      final open = await repo().openForUser(client);
      expect(open, [
        (
          id: '$booking-z',
          appointmentId: elsewhere,
          appointmentDate: day,
          providerId: 'p_2',
        ),
        (
          id: '$booking-a',
          appointmentId: booking,
          appointmentDate: t0,
          providerId: 'p_1',
        ),
      ]);
      expect(open.every((d) => d.appointmentDate.isUtc), isTrue);
    });

    test('two of one instant are ordered by the bytes of their id', () async {
      for (final id in ['c', 'a', 'B']) {
        await plant(
          id: '$booking-$id',
          appointmentId: booking,
          status: 'open',
          createdAt: t0,
        );
      }
      expect(
        [for (final d in await repo().openForUser(client)) d.id],
        ['$booking-B', '$booking-a', '$booking-c'],
      );
    });

    test('a client without an open one: nothing', () async {
      expect(await repo().openForUser(client), isEmpty);
    });
  });
}
