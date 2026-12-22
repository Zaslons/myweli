import '../appointments/appointment_repository.dart';
import '../auth/auth_repository.dart';
import '../privacy/anonymized_identity.dart';
import 'disputes_repository.dart';

/// What the admin console reads of a booking, built key by key and in one
/// place: the client's page, the salon's page and the erase's refusal cannot
/// differ. Never the notes, a phone number, the deposit or the services
/// (docs/design/admin-clients-page-erase.md §3.1, §6.7).

/// The `user_id` of a booking the salon typed itself.
const String _enteredBySalon = 'manual';

/// A date-time as the contract gives it: UTC, ISO 8601.
String adminDate(DateTime at) => at.toUtc().toIso8601String();

/// `AdminBookingSalon`; null when the salon no longer exists.
Map<String, dynamic>? adminBookingSalon(Map<String, dynamic>? provider) =>
    provider == null
    ? null
    : {
        'id': provider['id'],
        'name': provider['name'],
        'status': provider['status'],
        'timezone': provider['timezone'],
      };

/// The accounts to read for the clients of [rows], each once. A booking
/// entered by the salon has none, and an erased one's id is nobody's.
Set<String> adminBookingAccountIds(Iterable<AdminBookingRow> rows) => {
  for (final r in rows)
    if (r.userId != _enteredBySalon && r.userId != deletedUserId) r.userId,
};

/// `AdminBookingClient`: `{kind, id, name}`. [account] is the booking's own
/// account, or null when none was found.
Map<String, dynamic> adminBookingClient(
  AdminBookingRow row,
  AuthUser? account,
) {
  if (row.userId == _enteredBySalon) {
    return {'kind': 'manual', 'id': null, 'name': row.clientName};
  }
  if (account == null) return {'kind': 'gone', 'id': null, 'name': null};
  return {'kind': 'account', 'id': account.id, 'name': account.name};
}

/// The one dispute each booking is marked with, by booking id: the first
/// open one, else the last created. [marks] come oldest first.
Map<String, DisputeMark> disputeByAppointment(List<DisputeMark> marks) {
  final chosen = <String, DisputeMark>{};
  for (final m in marks) {
    if (chosen[m.appointmentId]?.status != 'open') chosen[m.appointmentId] = m;
  }
  return chosen;
}

Map<String, dynamic> _booking(AdminBookingRow row, DisputeMark? dispute) => {
  'id': row.id,
  'appointmentDate': adminDate(row.appointmentDate),
  'status': row.status,
  'totalPrice': row.totalPrice,
  'dispute': dispute == null
      ? null
      : {'id': dispute.id, 'status': dispute.status},
};

/// `AdminBooking` on a client's page, and in an erase's refusal: with
/// [salon], an [adminBookingSalon].
Map<String, dynamic> adminBookingForClient(
  AdminBookingRow row, {
  required Map<String, dynamic>? salon,
  required DisputeMark? dispute,
}) => {..._booking(row, dispute), 'salon': salon};

/// `AdminBooking` on a salon's page: with its client.
Map<String, dynamic> adminBookingForSalon(
  AdminBookingRow row, {
  required AuthUser? account,
  required DisputeMark? dispute,
}) => {..._booking(row, dispute), 'client': adminBookingClient(row, account)};

/// `AdminBookingSection`: the bookings shown, and how many there are.
Map<String, dynamic> adminBookingSection(
  List<Map<String, dynamic>> items,
  int total,
) => {'items': items, 'total': total};

/// One row of the legacy `recentAppointments`: the five keys the console
/// before this one draws. Removed once the new console is live (§3.3).
Map<String, dynamic> adminRecentAppointment(
  AdminBookingRow row,
  String? clientName,
) => {
  'id': row.id,
  'appointmentDate': adminDate(row.appointmentDate),
  'status': row.status,
  'totalPrice': row.totalPrice,
  'clientName': clientName,
};

/// `AdminOpenDispute`.
Map<String, dynamic> adminOpenDispute(
  OpenDisputeRow row,
  Map<String, dynamic>? salon,
) => {
  'id': row.id,
  'appointmentId': row.appointmentId,
  'appointmentDate': adminDate(row.appointmentDate),
  'salon': salon,
};
