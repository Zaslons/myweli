import 'package:myweli_backend/src/admin/admin_booking_views.dart';
import 'package:myweli_backend/src/admin/disputes_repository.dart';
import 'package:myweli_backend/src/appointments/appointment_repository.dart';
import 'package:myweli_backend/src/auth/auth_repository.dart';
import 'package:myweli_backend/src/privacy/anonymized_identity.dart';
import 'package:test/test.dart';

/// What the admin pages say of a booking
/// (docs/design/admin-clients-page-erase.md §3.1, §8.1).
void main() {
  AdminBookingRow row({String userId = 'u1', String? clientName}) => (
    id: 'a1',
    userId: userId,
    providerId: 'p1',
    // Given in local time: the answer is UTC whatever a store hands over.
    appointmentDate: DateTime.utc(2027, 3, 1, 9).toLocal(),
    status: 'confirmed',
    totalPrice: 15000,
    clientName: clientName,
  );
  final account = AuthUser(
    id: 'u1',
    createdAt: DateTime.utc(2026),
    name: 'Awa Test',
  );

  group('the dispute a booking is marked with', () {
    DisputeMark mark(String id, String status, {String on = 'a1'}) => (
      id: id,
      appointmentId: on,
      status: status,
      createdAt: DateTime.utc(2027),
    );
    String? chosen(List<DisputeMark> marks) =>
        disputeByAppointment(marks)['a1']?.id;

    test('none', () => expect(chosen([mark('x', 'open', on: 'a2')]), isNull));
    test('one open', () => expect(chosen([mark('x', 'open')]), 'x'));
    test('one resolved', () => expect(chosen([mark('x', 'resolved')]), 'x'));
    test('one resolved and one open, either first: the open one', () {
      expect(chosen([mark('x', 'resolved'), mark('y', 'open')]), 'y');
      expect(chosen([mark('x', 'open'), mark('y', 'resolved')]), 'x');
    });
    test('two open: the oldest', () {
      expect(chosen([mark('x', 'open'), mark('y', 'open')]), 'x');
    });
    test('two resolved: the last created', () {
      expect(chosen([mark('x', 'resolved'), mark('y', 'resolved')]), 'y');
    });
  });

  group('the client of a booking', () {
    test('an account: its id and its own name', () {
      expect(adminBookingClient(row(clientName: 'Autre'), account), {
        'kind': 'account',
        'id': 'u1',
        'name': 'Awa Test',
      });
    });

    test('entered by the salon: the name typed there, no id', () {
      expect(
        adminBookingClient(row(userId: 'manual', clientName: 'Koffi'), null),
        {'kind': 'manual', 'id': null, 'name': 'Koffi'},
      );
    });

    test('an account that is gone: nothing, not even a name kept', () {
      expect(adminBookingClient(row(clientName: 'Reste'), null), {
        'kind': 'gone',
        'id': null,
        'name': null,
      });
    });

    test('the accounts to read: each once, neither the salon\'s own bookings '
        'nor the tombstone', () {
      expect(
        adminBookingAccountIds([
          row(),
          row(),
          row(userId: 'u2'),
          row(userId: 'manual'),
          row(userId: deletedUserId),
        ]),
        {'u1', 'u2'},
      );
    });
  });

  test('a booking on each page, a section, a legacy row and an open dispute '
      'hold exactly their keys', () {
    final salon = adminBookingSalon({
      'id': 'p1',
      'name': 'Salon',
      'status': 'active',
      'timezone': 'Africa/Abidjan',
      'phoneNumber': '+12025550177',
    });
    expect(salon, {
      'id': 'p1',
      'name': 'Salon',
      'status': 'active',
      'timezone': 'Africa/Abidjan',
    });
    expect(adminBookingSalon(null), isNull);
    final dispute = (
      id: 'd1',
      appointmentId: 'a1',
      status: 'open',
      createdAt: DateTime.utc(2027),
    );
    const booking = {
      'id': 'a1',
      'appointmentDate': '2027-03-01T09:00:00.000Z',
      'status': 'confirmed',
      'totalPrice': 15000,
    };
    expect(adminBookingForClient(row(), salon: salon, dispute: dispute), {
      ...booking,
      'dispute': {'id': 'd1', 'status': 'open'},
      'salon': salon,
    });
    expect(adminBookingForSalon(row(), account: account, dispute: null), {
      ...booking,
      'dispute': null,
      'client': {'kind': 'account', 'id': 'u1', 'name': 'Awa Test'},
    });
    expect(adminBookingSection([booking], 25), {
      'items': [booking],
      'total': 25,
    });
    expect(adminRecentAppointment(row(), 'Awa Test'), {
      ...booking,
      'clientName': 'Awa Test',
    });
    expect(
      adminOpenDispute((
        id: 'd1',
        appointmentId: 'a1',
        appointmentDate: DateTime.utc(2027, 3, 1, 9).toLocal(),
        providerId: 'p1',
      ), null),
      {
        'id': 'd1',
        'appointmentId': 'a1',
        'appointmentDate': '2027-03-01T09:00:00.000Z',
        'salon': null,
      },
    );
  });
}
