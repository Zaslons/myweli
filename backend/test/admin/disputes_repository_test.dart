import 'package:myweli_backend/src/admin/audit_log_repository.dart';
import 'package:myweli_backend/src/admin/disputes_repository.dart';
import 'package:myweli_backend/src/appointments/appointment_repository.dart';
import 'package:test/test.dart';

import 'disputes_repository_contract.dart';
import 'text_like_audit_log.dart';

/// The in-memory half of [disputesRepositoryContract].
void main() {
  late InMemoryAppointmentRepository appointments;
  late InMemoryAuditLogRepository audit;
  late InMemoryDisputesRepository repo;
  setUp(() {
    appointments = InMemoryAppointmentRepository();
    audit = TextLikeAuditLog();
    repo = InMemoryDisputesRepository(audit: audit, appointments: appointments);
  });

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
        }) async => repo.plantForTest(
          id: id,
          appointmentId: appointmentId,
          status: status,
          createdAt: createdAt,
        ),
  );

  group('a store that was not given what a call needs throws', () {
    Future<void> open(InMemoryDisputesRepository r) => r.openIfNone(
      appointmentId: 'a',
      openedBy: 'admin_1',
      reason: 'Absence',
      audit: (id) => fail('no line is built'),
    );

    test('openIfNone without the audit log', () async {
      await expectLater(
        open(InMemoryDisputesRepository(appointments: appointments)),
        throwsStateError,
      );
    });

    test('openIfNone without the bookings', () async {
      await expectLater(
        open(InMemoryDisputesRepository(audit: audit)),
        throwsStateError,
      );
    });

    test('openForUser without the bookings', () async {
      await expectLater(
        InMemoryDisputesRepository().openForUser('u'),
        throwsStateError,
      );
    });
  });
}
