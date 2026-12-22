import 'dart:io';

import 'package:myweli_backend/src/admin/disputes_repository.dart';
import 'package:myweli_backend/src/dependencies.dart' as deps;
import 'package:test/test.dart';

/// The in-memory stores that write a line with their own change are given the
/// one audit log the console reads (docs/design/admin-clients-page-erase.md
/// §5.1): with a log of its own, a ban would never reach « Journal ».
void main() {
  // CI's test job sets DATABASE_URL, so the cases below do not run there: this
  // one reads the wiring from the source, in every run.
  for (final store in [
    'InMemoryAuthRepository',
    'InMemoryDisputesRepository',
  ]) {
    test('dependencies.dart gives $store the shared audit log', () {
      final src = File('lib/src/dependencies.dart')
          .readAsStringSync()
          .replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), '')
          .replaceAll(RegExp(r'//[^\n]*'), '')
          .replaceAll(RegExp(r'\s+'), ' ');
      final built = RegExp(
        ' $store'
        r'\(([^;]*?)\) : ',
      ).firstMatch(src);
      expect(built, isNotNull, reason: 'the in-memory branch is not found');
      expect(
        built!.group(1),
        contains('audit: auditLogRepository as InMemoryAuditLogRepository,'),
      );
    });
  }

  test('dependencies.dart ties the ban of the review account to its code', () {
    final src = File(
      'lib/src/dependencies.dart',
    ).readAsStringSync().replaceAll(RegExp(r'//[^\n]*'), '');
    final built = RegExp(
      r' = AdminUserService\((.*?)\n\);',
      dotAll: true,
    ).firstMatch(src);
    expect(built, isNotNull);
    expect(
      built!.group(1),
      contains('reviewSignInOpen: demoClientSeam.isActive,'),
    );
  });

  group(
    'through the composition root',
    () {
      test('what the console\'s services change is in the Journal: a dispute, '
          'a ban, its lifting, an erase', () async {
        const email = 'services@example.test';
        const password = 'the-right-password';
        const adminEmail = 'admin-wiring@example.test';
        await deps.adminAuthRepository.ensureSeedAdmin(
          email: adminEmail,
          password: password,
        );
        final session = await deps.adminAuthRepository.login(
          adminEmail,
          password,
        );
        final admin = deps.tokenService
            .verifyAccessToken(session.tokens!.accessToken)!
            .subject!;
        final code = (await deps.authRepository.requestEmailOtp(email)).code!;
        final id = (await deps.authRepository.verifyEmailOtp(
          email,
          code,
        )).user!.id;
        final salon =
            (await deps.providersRepository.createSalon(
                  name: 'Salon Wiring',
                  category: 'salon',
                  phoneNumber: '+12025550177',
                  address: 'Cocody',
                ))['id']
                as String;
        await deps.appointmentRepository.create({
          'id': 'appt_services',
          'userId': id,
          'providerId': salon,
          'serviceIds': <String>[],
          'appointmentDate': DateTime.utc(2026, 5, 12).toIso8601String(),
          'status': 'completed',
          'totalPrice': 1000,
          'currency': 'XOF',
        });
        final users = deps.adminUserService;
        Future<String?> erase() async => (await users.erase(
          admin,
          id,
          confirmEmail: email,
          reason: 'test_account',
          password: password,
        )).error;

        final dispute = await deps.disputeService.open(
          admin,
          'appt_services',
          'r',
        );
        expect(await erase(), 'open_dispute');

        // Both pages read the stores the rest writes to.
        final mark = {'id': (dispute.data! as Map)['id'], 'status': 'open'};
        Map<String, dynamic> booking(Object? page) =>
            (((((page! as Map)['bookings'] as Map)['past'] as Map)['items']
                        as List)
                    .single
                as Map<String, dynamic>);
        final byClient = booking((await users.detail(id)).data);
        expect((byClient['salon'] as Map)['name'], 'Salon Wiring');
        expect(byClient['dispute'], mark);
        final bySalon = booking(
          (await deps.adminProviderService.detail(salon)).data,
        );
        expect(bySalon['client'], containsPair('kind', 'account'));
        expect(bySalon['client'], containsPair('id', id));
        expect(bySalon['dispute'], mark);
        await deps.disputeService.resolve(
          admin,
          (dispute.data! as Map)['id'] as String,
          'réglé',
        );
        expect((await users.ban(admin, id, null)).ok, isTrue);
        expect((await users.unban(admin, id)).ok, isTrue);
        expect(await erase(), isNull);
        expect(
          [
            for (final l in (await deps.auditLogRepository.list()).items)
              if (l['targetId'] == id || l['targetId'] == 'appt_services')
                l['action'],
          ],
          ['user.erase', 'user.unban', 'user.ban', 'dispute.open'],
        );
      });

      test('a ban and an erase are in the Journal it serves', () async {
        const email = 'client@example.test';
        final code = (await deps.authRepository.requestEmailOtp(email)).code!;
        final id = (await deps.authRepository.verifyEmailOtp(
          email,
          code,
        )).user!.id;
        await deps.authRepository.setStatus(
          id,
          'banned',
          audit: (ended) => (
            actorAdminId: 'admin_1',
            action: 'user.ban',
            targetType: 'user',
            targetId: id,
            reason: null,
            metadata: {'sessionsEnded': ended},
          ),
        );
        await deps.authRepository.deleteUser(
          id,
          audit: (
            actorAdminId: 'admin_1',
            action: 'user.erase',
            targetType: 'user',
            targetId: id,
            reason: 'test_account',
            metadata: const {},
          ),
        );
        expect(
          [
            for (final l in (await deps.auditLogRepository.list()).items)
              if (l['targetId'] == id) l['action'],
          ],
          ['user.erase', 'user.ban'],
        );
      });

      test(
        'a dispute on a booking it stores is in the Journal it serves',
        () async {
          const id = 'appt_wiring';
          await deps.appointmentRepository.create({
            'id': id,
            'userId': 'user_wiring',
            'providerId': 'p_wiring',
            'serviceIds': <String>[],
            'appointmentDate': DateTime.utc(2031, 5, 12).toIso8601String(),
            'status': 'completed',
            'totalPrice': 1000,
            'currency': 'XOF',
          });
          final opening = await deps.disputesRepository.openIfNone(
            appointmentId: id,
            openedBy: 'admin_1',
            reason: 'Prestation contestée',
            audit: (disputeId) => (
              actorAdminId: 'admin_1',
              action: 'dispute.open',
              targetType: 'appointment',
              targetId: id,
              reason: 'Prestation contestée',
              metadata: {'disputeId': disputeId},
            ),
          );
          expect(opening, isA<DisputeOpened>());
          expect(
            [
              for (final l in (await deps.auditLogRepository.list()).items)
                if (l['targetId'] == id) l['metadata'],
            ],
            [
              {'disputeId': (opening as DisputeOpened).row['id']},
            ],
          );
        },
      );
    },
    skip: Platform.environment['DATABASE_URL'] == null
        ? null
        : 'the composition root is in memory only without DATABASE_URL',
  );
}
