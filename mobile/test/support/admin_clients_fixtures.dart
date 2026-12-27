/// The bodies of the client routes, as the backend builds them
/// (docs/design/admin-clients-page-erase.md §3; `AdminUserService`,
/// `admin_booking_views.dart`), and as a server from before them does.
///
/// No real person's address or number: `example.com`, and made-up numbers.
library;

import 'dart:convert';

import 'package:http/http.dart' as http;

/// The usual client's address. A relay one is `kRelayAddress`
/// (admin_salons_fixtures.dart).
const kClientEmail = 'awa.kone@example.com';

/// The marker for « the usual salon »: [bookingSalonJson] with its defaults.
/// `null` is another answer: the salon no longer exists.
const Object kUsualSalon = _Marker('the usual salon');

/// The marker for « the usual bookings »: [bookingsJson] with its defaults.
const Object kUsualBookings = _Marker('the usual bookings');

class _Marker {
  const _Marker(this.what);
  final String what;
}

/// A client as every client route sends it (`AdminClientRow`). [old]: a
/// server from before round 3, which says neither the ways to sign in nor
/// the review account.
Map<String, dynamic> clientRow({
  String id = 'user_1',
  String? name = 'Awa Koné',
  String? email = kClientEmail,
  bool emailVerified = true,
  String? phone = '+2250700000001',
  bool phoneVerified = true,
  List<String> signInMethods = const ['google', 'email', 'phone'],
  bool reviewAccount = false,
  String status = 'active',
  String createdAt = '2026-11-12T09:00:00.000Z',
  bool old = false,
}) => {
  'id': id,
  'name': name,
  'phoneNumber': phone,
  'status': status,
  if (!old) ...{
    'email': email,
    'emailVerified': emailVerified,
    'phoneVerified': phoneVerified,
    'authProvider': 'google',
    'signInMethods': signInMethods,
    'reviewAccount': reviewAccount,
    'createdAt': createdAt,
  },
};

/// A page of `GET /admin/users`. [total] defaults to the rows given.
///
/// Each row carries `phoneAlsoOn`, how many OTHER client accounts carry its
/// number (`AdminClientListRow`): [alsoOn]'s count for its id, else 0, as the
/// server sends it for a number nobody else has and for no number. A row that
/// already has the key keeps what it has. [counts] false leaves the key out
/// of every row: a server from before the count (B22.5).
///
/// **The count is given here, never to [clientRow]**, which a ban's answer
/// and a client's page are built on: a ban's answer has none, and the page
/// has its own ([clientDetailJson]).
Map<String, dynamic> clientsPage({
  List<Map<String, dynamic>>? items,
  int? total,
  int page = 1,
  Map<String, int> alsoOn = const {},
  bool counts = true,
}) {
  final rows = items ?? [clientRow()];
  return {
    'items': [
      for (final row in rows)
        if (counts && !row.containsKey('phoneAlsoOn'))
          {...row, 'phoneAlsoOn': alsoOn[row['id']] ?? 0}
        else
          row,
    ],
    'page': page,
    'pageSize': 50,
    'total': total ?? rows.length,
  };
}

/// [count] rows, ids `user_{from}`…, each with its own address.
List<Map<String, dynamic>> clientRows(int count, {int from = 1}) => [
  for (var i = from; i < from + count; i++)
    clientRow(id: 'user_$i', name: 'Client $i', email: 'client$i@example.com'),
];

/// One `AdminBooking`: with its [salon] on a client's page, or with its
/// [client] on a salon's, never both.
Map<String, dynamic> bookingJson({
  String id = 'a1',
  String at = '2027-01-12T09:00:00.000Z',
  String status = 'confirmed',
  num? price = 15000,
  Map<String, dynamic>? dispute,
  Object? salon = kUsualSalon,
  Map<String, dynamic>? client,
}) => {
  'id': id,
  'appointmentDate': at,
  'status': status,
  'totalPrice': price,
  'dispute': dispute,
  if (client != null)
    'client': client
  else
    'salon': identical(salon, kUsualSalon) ? bookingSalonJson() : salon,
};

/// A booking's mark.
Map<String, dynamic> bookingDisputeJson({
  String id = 'd1',
  String status = 'open',
}) => {'id': id, 'status': status};

Map<String, dynamic> bookingSalonJson({
  String id = 'provider_9',
  String? name = 'Salon Belle Vue',
  String status = 'active',
  String? timezone,
}) => {'id': id, 'name': name, 'status': status, 'timezone': timezone};

/// [kind]: `account`, `manual`, or `gone`, which has neither id nor name.
Map<String, dynamic> bookingClientJson({
  String kind = 'account',
  String? id = 'user_1',
  String? name = 'Awa Koné',
}) => {
  'kind': kind,
  'id': kind == 'account' ? id : null,
  'name': kind == 'gone' ? null : name,
};

/// The bookings of a client's page: one to come and one past. [counts] null
/// leaves the key out, as a salon's page does.
Map<String, dynamic> bookingsJson({
  List<Map<String, dynamic>>? upcoming,
  int? upcomingTotal,
  List<Map<String, dynamic>>? past,
  int? pastTotal,
  Map<String, int>? counts = const {
    'completed': 3,
    'cancelled': 1,
    'noShow': 0,
  },
}) {
  final next = upcoming ?? [bookingJson()];
  final done =
      past ??
      [
        bookingJson(
          id: 'a0',
          at: '2026-10-05T14:30:00.000Z',
          status: 'completed',
        ),
      ];
  return {
    'upcoming': {'items': next, 'total': upcomingTotal ?? next.length},
    'past': {'items': done, 'total': pastTotal ?? done.length},
    'counts': ?counts,
  };
}

/// The bookings of a salon's page: their clients, and no counts.
Map<String, dynamic> salonBookingsJson({
  List<Map<String, dynamic>>? upcoming,
  int? upcomingTotal,
  List<Map<String, dynamic>>? past,
  int? pastTotal,
}) => bookingsJson(
  upcoming: upcoming ?? [bookingJson(client: bookingClientJson())],
  upcomingTotal: upcomingTotal,
  past:
      past ??
      [
        bookingJson(
          id: 'a0',
          at: '2026-10-05T14:30:00.000Z',
          status: 'completed',
          client: bookingClientJson(kind: 'manual', name: 'Mme Test'),
        ),
      ],
  pastTotal: pastTotal,
  counts: null,
);

Map<String, dynamic> suspensionJson({
  String at = '2026-12-01T10:00:00.000Z',
  String? reason = 'Rendez-vous non honorés',
  String? liftedAt,
}) => {'at': at, 'reason': reason, 'liftedAt': liftedAt};

/// One of `openDisputes`.
Map<String, dynamic> openDisputeJson({
  String id = 'd1',
  String appointmentId = 'a1',
  String at = '2027-01-12T09:00:00.000Z',
  Object? salon = kUsualSalon,
}) => {
  'id': id,
  'appointmentId': appointmentId,
  'appointmentDate': at,
  'salon': identical(salon, kUsualSalon) ? bookingSalonJson() : salon,
};

/// `GET /admin/users/{id}`. [old]: a server from before round 3, whose answer
/// has no `bookings`, no disputes and no suspension.
///
/// [phoneAlsoOn]: how many OTHER client accounts carry the row's number, 0
/// as the server sends it for a number nobody else has and for no number.
/// Null leaves the key out: a server from before the count (B22.1), as
/// [old] is too.
Map<String, dynamic> clientDetailJson({
  Map<String, dynamic>? row,
  Object? bookings = kUsualBookings,
  List<Map<String, dynamic>> openDisputes = const [],
  Map<String, dynamic>? suspension,
  int? phoneAlsoOn = 0,
  bool old = false,
}) => {
  ...(row ?? clientRow(old: old)),
  if (!old) ...{
    'phoneAlsoOn': ?phoneAlsoOn,
    'bookings': identical(bookings, kUsualBookings) ? bookingsJson() : bookings,
    'openDisputes': openDisputes,
    'lastSuspension': suspension,
  },
  'recentAppointments': <Object>[],
};

/// What a ban or a reactivation answers. [old]: without `lastSuspension`.
Map<String, dynamic> clientStatusJson({
  String id = 'user_1',
  String status = 'banned',
  Map<String, dynamic>? suspension,
  bool old = false,
}) => {
  ...clientRow(id: id, status: status, old: old),
  if (!old)
    'lastSuspension':
        suspension ??
        suspensionJson(
          liftedAt: status == 'active' ? '2026-12-02T10:00:00.000Z' : null,
        ),
};

/// `POST /admin/users/lookup`, 200.
Map<String, dynamic> clientLookupJson({
  String id = 'user_1',
  String email = kClientEmail,
  bool emailVerified = true,
  String status = 'active',
  String createdAt = '2026-11-12T09:00:00.000Z',
  bool reviewAccount = false,
}) => {
  'id': id,
  'email': email,
  'emailVerified': emailVerified,
  'status': status,
  'createdAt': createdAt,
  'reviewAccount': reviewAccount,
};

/// `GET /admin/disputes/{id}`.
Map<String, dynamic> disputeDetailJson({
  String id = 'd1',
  String appointmentId = 'a1',
  String status = 'open',
}) => {
  'dispute': {
    'id': id,
    'appointmentId': appointmentId,
    'reason': 'Acompte contesté',
    'status': status,
    'resolution': null,
    'createdAt': '2026-12-01T10:00:00.000Z',
  },
  'appointment': {
    'id': appointmentId,
    'status': 'confirmed',
    'appointmentDate': '2027-01-12T09:00:00.000Z',
    'totalPrice': 15000,
  },
  'depositScreenshotUrl': null,
};

/// A refusal: its code, and what sits beside it.
http.Response refusal(
  int status,
  String code, [
  Map<String, dynamic> more = const {},
]) => http.Response(
  jsonEncode({'error': code, ...more}),
  status,
  headers: const {'content-type': 'application/json; charset=utf-8'},
);

/// The status of each refusal of the client routes, as the server writes it
/// (`backend/lib/src/responses.dart`, `adminClientResponse`;
/// `backend/lib/src/admin/admin_guard.dart` for the gate's).
const kClientRefusalStatus = {
  'invalid_body': 400,
  'invalid_input': 400,
  'note_too_long': 400,
  'forbidden': 403,
  'demo_account_locked': 403,
  'wrong_password': 403,
  'not_found': 404,
  'confirmation_mismatch': 409,
  'email_unverified': 409,
  'future_bookings': 409,
  'open_dispute': 409,
  'locked_out': 429,
  'throttle_unavailable': 503,
};

/// [refusal] with the status the client routes give [code].
http.Response clientRefusal(
  String code, [
  Map<String, dynamic> more = const {},
]) => refusal(kClientRefusalStatus[code]!, code, more);
