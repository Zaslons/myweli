/// What the admin console reads of a client account
/// (docs/design/admin-clients-page-erase.md §3.1–§3.8, §5.2): the rows of
/// « Clients », a client's page, the bookings of that page and of a salon's,
/// « Trouver par e-mail ».
///
/// **Read leniently, never invented.** An unknown key is ignored, an unknown
/// status is kept as sent (its pill reads « — »), a booking that cannot be
/// read is dropped without the page. What an older server does not send stays
/// unknown: a missing `bookings` is null, never two empty lists, because null
/// is what keeps « Effacer le compte » disabled against a server that would
/// erase without a check (§3.12).
library;

import 'package:equatable/equatable.dart';

import '../core/utils/salon_id.dart';

/// A client account's id: a `String` at run time, and a type of its own so
/// that a salon's id cannot be passed where a client's is expected.
extension type const ClientId(String value) implements String {}

/// A client's status, for what is decided on it. [unknown] is a status this
/// build does not know, and never « active ».
enum AdminClientStatus {
  active,
  banned,
  unknown;

  static AdminClientStatus ofRaw(String? raw) => switch (raw) {
    'active' => active,
    'banned' => banned,
    _ => unknown,
  };
}

/// A client: a row of the list, the head of its page, and what a ban or a
/// reactivation answers (`AdminClientRow`).
class AdminClient extends Equatable {
  const AdminClient({
    required this.id,
    required this.status,
    this.name,
    this.email,
    this.emailVerified = false,
    this.phoneNumber,
    this.phoneVerified = false,
    this.signInMethods = const [],
    this.knowsSignIn = true,
    this.reviewAccount = false,
    this.createdAt,
  });

  final ClientId id;
  final String? name;
  final String? email;
  final bool emailVerified;
  final String? phoneNumber;
  final bool phoneVerified;

  /// The proven ways in, as sent: `google`, `apple`, `email`, `phone`.
  final List<String> signInMethods;

  /// False when the server did not send [signInMethods] (an older one): the
  /// empty list then says nothing, neither do [emailVerified] and
  /// [phoneVerified], and no line may be drawn from them.
  final bool knowsSignIn;

  /// The stores' review account.
  final bool reviewAccount;

  /// As sent; empty when it was not. What `StatusChip.forStatus` takes.
  final String status;
  final DateTime? createdAt;

  AdminClientStatus get state => AdminClientStatus.ofRaw(status);
  bool get isBanned => state == AdminClientStatus.banned;

  /// Throws without an id: nothing can be opened, nor acted on.
  factory AdminClient.fromJson(Map<String, dynamic> json) {
    final methods = json['signInMethods'];
    return AdminClient(
      id: ClientId(_id(json['id'], 'a client')),
      name: _text(json['name']),
      email: _text(json['email']),
      emailVerified: json['emailVerified'] == true,
      phoneNumber: _text(json['phoneNumber']),
      phoneVerified: json['phoneVerified'] == true,
      signInMethods: List.unmodifiable([
        if (methods is List)
          for (final m in methods)
            if (m is String) m,
      ]),
      knowsSignIn: methods is List,
      reviewAccount: json['reviewAccount'] == true,
      status: _text(json['status']) ?? '',
      createdAt: _instant(json['createdAt']),
    );
  }

  @override
  List<Object?> get props => [
    id,
    name,
    email,
    emailVerified,
    phoneNumber,
    phoneVerified,
    signInMethods,
    knowsSignIn,
    reviewAccount,
    status,
    createdAt,
  ];
}

/// One page of `GET /admin/users`.
class AdminClientsPage extends Equatable {
  const AdminClientsPage({
    required this.items,
    required this.total,
    required this.page,
    required this.pageSize,
    this.phoneAlsoOn = const {},
  });

  final List<AdminClient> items;

  /// By account id, how many OTHER client accounts carry the row's number
  /// (`AdminClientListRow.phoneAlsoOn`;
  /// docs/design/admin-clients-shared-number-in-list.md §3.1, §6). Only the
  /// rows it is at least 1 for: [othersOn] answers 0 for the others.
  ///
  /// **Beside the rows, never in [AdminClient]**, which is also what a ban
  /// answers, and that answer has no count: a client's page keeps its own
  /// ([AdminClientDetail.phoneAlsoOn]) across a ban because nothing of it
  /// comes from there.
  final Map<ClientId, int> phoneAlsoOn;

  /// How many other client accounts carry [id]'s number. 0 when none does,
  /// when [id] is no row of this page, and from a server that does not count
  /// them: nothing is said then.
  int othersOn(ClientId id) => phoneAlsoOn[id] ?? 0;

  /// The server's count for the query, whatever [items] holds.
  final int total;
  final int page;
  final int pageSize;

  /// Throws without its rows: an answer that is not a list of clients must
  /// never read as « Aucun client », nor may rows none of which can be read.
  /// One that cannot is dropped.
  factory AdminClientsPage.fromJson(Map<String, dynamic> json) {
    final rows = json['items'];
    if (rows is! List) throw const FormatException('a page has its rows');
    // Read with its row: a row this build cannot read is dropped before its
    // count is, so no count is left without a row.
    final alsoOn = <ClientId, int>{};
    final items = _readable(rows, (row) {
      final client = AdminClient.fromJson(row);
      final others = _others(row['phoneAlsoOn']);
      if (others > 0) alsoOn[client.id] = others;
      return client;
    });
    if (items.isEmpty && rows.isNotEmpty) {
      throw const FormatException('no row of the page can be read');
    }
    final page = _count(json['page']) ?? 1;
    final pageSize = _count(json['pageSize']) ?? 50;
    return AdminClientsPage(
      items: items,
      total: _count(json['total']) ?? (page - 1) * pageSize + rows.length,
      page: page,
      pageSize: pageSize,
      phoneAlsoOn: Map.unmodifiable(alsoOn),
    );
  }

  @override
  List<Object?> get props => [items, total, page, pageSize, phoneAlsoOn];
}

/// A client's page (`AdminClientDetail`).
class AdminClientDetail extends Equatable {
  const AdminClientDetail({
    required this.client,
    this.phoneAlsoOn = 0,
    this.bookings,
    this.openDisputes = const [],
    this.knowsOpenDisputes = true,
    this.lastSuspension,
  });

  final AdminClient client;

  /// How many OTHER client accounts carry exactly this client's number
  /// (docs/design/phone-number-one-account.md §3.4): a count, never the
  /// accounts. 0 when the account has no number, when no other carries it,
  /// and when the server did not say (one from before the count): nothing is
  /// drawn from a silence.
  final int phoneAlsoOn;

  /// Null when the server did not send them: an older one, which checks
  /// nothing before an erase.
  final AdminBookings? bookings;

  /// Over ALL the client's bookings, not only those shown, oldest first.
  final List<AdminOpenDispute> openDisputes;

  /// Whether a booking missing from [openDisputes] has no open dispute:
  /// false when the list was not sent, or when a line of it was not readable.
  final bool knowsOpenDisputes;

  /// The latest ban, with the reactivation that followed it, if any.
  final AdminSuspension? lastSuspension;

  factory AdminClientDetail.fromJson(Map<String, dynamic> json) {
    final disputes = json['openDisputes'];
    final open = _readable(disputes, AdminOpenDispute.fromJson);
    return AdminClientDetail(
      client: AdminClient.fromJson(json),
      phoneAlsoOn: _others(json['phoneAlsoOn']),
      bookings: AdminBookings.maybe(json['bookings']),
      openDisputes: open,
      knowsOpenDisputes: disputes is List && open.length == disputes.length,
      lastSuspension: AdminSuspension.maybe(json['lastSuspension']),
    );
  }

  /// This page after a ban or a reactivation, whose answer carries neither
  /// the bookings, nor the disputes, nor [phoneAlsoOn]: they stay.
  AdminClientDetail withStatus(AdminClientStatusChange change) =>
      AdminClientDetail(
        client: change.client,
        phoneAlsoOn: phoneAlsoOn,
        bookings: bookings,
        openDisputes: openDisputes,
        knowsOpenDisputes: knowsOpenDisputes,
        lastSuspension: change.lastSuspension,
      );

  @override
  List<Object?> get props => [
    client,
    phoneAlsoOn,
    bookings,
    openDisputes,
    knowsOpenDisputes,
    lastSuspension,
  ];
}

/// The bookings of a client's page, or of a salon's.
class AdminBookings extends Equatable {
  const AdminBookings({
    required this.upcoming,
    required this.past,
    this.counts,
  });

  final AdminBookingSection upcoming;
  final AdminBookingSection past;

  /// Over all the account's bookings; the salon's page has none.
  final AdminBookingCounts? counts;

  /// Null unless both sections were sent: a section that is missing is not an
  /// empty one.
  static AdminBookings? maybe(Object? json) {
    if (json is! Map) return null;
    final upcoming = AdminBookingSection.maybe(json['upcoming']);
    final past = AdminBookingSection.maybe(json['past']);
    if (upcoming == null || past == null) return null;
    return AdminBookings(
      upcoming: upcoming,
      past: past,
      counts: AdminBookingCounts.maybe(json['counts']),
    );
  }

  /// The booking [id] among those shown; null when it is not one of them,
  /// which says nothing about it: a section holds 20.
  AdminBooking? find(String id) {
    for (final b in [...upcoming.items, ...past.items]) {
      if (b.id == id) return b;
    }
    return null;
  }

  @override
  List<Object?> get props => [upcoming, past, counts];
}

/// At most 20 bookings, and how many there are.
class AdminBookingSection extends Equatable {
  const AdminBookingSection({required this.items, required this.total});

  final List<AdminBooking> items;

  /// The server's count: it stays when a booking of [items] was not readable.
  final int total;

  static AdminBookingSection? maybe(Object? json) {
    final items = json is Map ? json['items'] : null;
    if (items is! List) return null;
    return AdminBookingSection(
      items: AdminBooking.listOf(items),
      total: _count((json as Map)['total']) ?? items.length,
    );
  }

  @override
  List<Object?> get props => [items, total];
}

/// One booking, with its [salon] on a client's page and in a refused erase,
/// or its [client] on a salon's page.
class AdminBooking extends Equatable {
  const AdminBooking({
    required this.id,
    required this.at,
    required this.status,
    this.totalPrice,
    this.dispute,
    this.salon,
    this.client,
  });

  final String id;
  final DateTime at;

  /// As sent; empty when it was not.
  final String status;
  final num? totalPrice;
  final AdminBookingDispute? dispute;

  /// Null when the salon no longer exists.
  final AdminBookingSalon? salon;
  final AdminBookingClient? client;

  /// Throws without an id or a date.
  factory AdminBooking.fromJson(Map<String, dynamic> json) {
    final price = json['totalPrice'];
    return AdminBooking(
      id: _id(json['id'], 'a booking'),
      at: DateTime.parse(json['appointmentDate'] as String),
      status: _text(json['status']) ?? '',
      totalPrice: price is num ? price : null,
      dispute: AdminBookingDispute.maybe(json['dispute']),
      salon: AdminBookingSalon.maybe(json['salon']),
      client: AdminBookingClient.maybe(json['client']),
    );
  }

  /// The bookings of [json] that can be read; none when it is not a list.
  static List<AdminBooking> listOf(Object? json) =>
      _readable(json, AdminBooking.fromJson);

  @override
  List<Object?> get props => [
    id,
    at,
    status,
    totalPrice,
    dispute,
    salon,
    client,
  ];
}

/// The salon of a booking.
class AdminBookingSalon extends Equatable {
  const AdminBookingSalon({
    required this.id,
    this.name,
    this.status,
    this.timezone,
  });

  final SalonId id;
  final String? name;
  final String? status;

  /// IANA; null reads in the default zone.
  final String? timezone;

  static AdminBookingSalon? maybe(Object? json) {
    final id = json is Map ? _text(json['id']) : null;
    if (id == null) return null;
    return AdminBookingSalon(
      id: SalonId(id),
      name: _text((json as Map)['name']),
      status: _text(json['status']),
      timezone: _text(json['timezone']),
    );
  }

  @override
  List<Object?> get props => [id, name, status, timezone];
}

/// Who a salon's booking is for.
enum AdminBookingClientKind {
  /// An account that exists.
  account,

  /// The salon entered the booking itself.
  manual,

  /// The account was erased.
  gone,

  /// A kind this build does not know.
  unknown,
}

class AdminBookingClient extends Equatable {
  const AdminBookingClient({required this.kind, this.id, this.name});

  final AdminBookingClientKind kind;

  /// The account; null unless [kind] is `account`.
  final ClientId? id;
  final String? name;

  static AdminBookingClient? maybe(Object? json) {
    if (json is! Map) return null;
    final kind = switch (json['kind']) {
      'account' => AdminBookingClientKind.account,
      'manual' => AdminBookingClientKind.manual,
      'gone' => AdminBookingClientKind.gone,
      _ => AdminBookingClientKind.unknown,
    };
    final id = _text(json['id']);
    return AdminBookingClient(
      kind: kind,
      id: id != null && kind == AdminBookingClientKind.account
          ? ClientId(id)
          : null,
      name: _text(json['name']),
    );
  }

  @override
  List<Object?> get props => [kind, id, name];
}

/// The dispute a booking is marked with.
class AdminBookingDispute extends Equatable {
  const AdminBookingDispute({required this.id, required this.status});

  final String id;
  final String status;

  bool get isOpen => status == 'open';
  bool get isResolved => status == 'resolved';

  static AdminBookingDispute? maybe(Object? json) {
    final id = json is Map ? _text(json['id']) : null;
    if (id == null) return null;
    return AdminBookingDispute(
      id: id,
      status: _text((json as Map)['status']) ?? '',
    );
  }

  @override
  List<Object?> get props => [id, status];
}

/// The counts of a client's page, over all the account's bookings.
class AdminBookingCounts extends Equatable {
  const AdminBookingCounts({
    required this.completed,
    required this.cancelled,
    required this.noShow,
  });

  final int completed;
  final int cancelled;
  final int noShow;

  /// Null unless the three were sent: a missing count is not zero.
  static AdminBookingCounts? maybe(Object? json) {
    if (json is! Map) return null;
    final completed = _count(json['completed']);
    final cancelled = _count(json['cancelled']);
    final noShow = _count(json['noShow']);
    if (completed == null || cancelled == null || noShow == null) return null;
    return AdminBookingCounts(
      completed: completed,
      cancelled: cancelled,
      noShow: noShow,
    );
  }

  @override
  List<Object?> get props => [completed, cancelled, noShow];
}

/// A ban as the audit log holds it.
class AdminSuspension extends Equatable {
  const AdminSuspension({this.at, this.reason, this.liftedAt});

  final DateTime? at;

  /// The free text typed at the time; null when none was.
  final String? reason;

  /// Null while the ban lasts.
  final DateTime? liftedAt;

  static AdminSuspension? maybe(Object? json) => json is! Map
      ? null
      : AdminSuspension(
          at: _instant(json['at']),
          reason: _text(json['reason']),
          liftedAt: _instant(json['liftedAt']),
        );

  @override
  List<Object?> get props => [at, reason, liftedAt];
}

/// An open dispute on one of a client's bookings.
class AdminOpenDispute extends Equatable {
  const AdminOpenDispute({
    required this.id,
    required this.appointmentId,
    this.appointmentDate,
    this.salon,
  });

  final String id;
  final String appointmentId;
  final DateTime? appointmentDate;
  final AdminBookingSalon? salon;

  /// Throws without the dispute's id or its booking's.
  factory AdminOpenDispute.fromJson(Map<String, dynamic> json) =>
      AdminOpenDispute(
        id: _id(json['id'], 'a dispute'),
        appointmentId: _id(json['appointmentId'], 'a dispute’s booking'),
        appointmentDate: _instant(json['appointmentDate']),
        salon: AdminBookingSalon.maybe(json['salon']),
      );

  /// The disputes of [json] that can be read; none when it is not a list.
  static List<AdminOpenDispute> listOf(Object? json) =>
      _readable(json, AdminOpenDispute.fromJson);

  @override
  List<Object?> get props => [id, appointmentId, appointmentDate, salon];
}

/// What a ban or a reactivation answers.
class AdminClientStatusChange extends Equatable {
  const AdminClientStatusChange({
    required this.client,
    this.lastSuspension,
    this.knowsSuspension = true,
  });

  final AdminClient client;
  final AdminSuspension? lastSuspension;

  /// False when the answer has no `lastSuspension` key (an older server).
  final bool knowsSuspension;

  factory AdminClientStatusChange.fromJson(Map<String, dynamic> json) =>
      AdminClientStatusChange(
        client: AdminClient.fromJson(json),
        lastSuspension: AdminSuspension.maybe(json['lastSuspension']),
        knowsSuspension: json.containsKey('lastSuspension'),
      );

  @override
  List<Object?> get props => [client, lastSuspension, knowsSuspension];
}

/// « Trouver par e-mail » for a client: the account behind ONE exact address
/// (§3.4). No name, no phone, no booking: the server sends none.
class AdminClientLookup extends Equatable {
  const AdminClientLookup({
    required this.id,
    required this.email,
    required this.emailVerified,
    required this.reviewAccount,
    required this.status,
    required this.createdAt,
  });

  final ClientId id;

  /// The address stored on the account, whose case can differ from the one
  /// typed.
  final String email;
  final bool emailVerified;
  final bool reviewAccount;
  final String status;
  final DateTime createdAt;

  /// Strict where the contract is: without an id, an address or a date it
  /// throws, never half an account on screen.
  factory AdminClientLookup.fromJson(Map<String, dynamic> json) =>
      AdminClientLookup(
        id: ClientId(_id(json['id'], 'an account')),
        email: json['email'] as String,
        emailVerified: json['emailVerified'] == true,
        reviewAccount: json['reviewAccount'] == true,
        status: _text(json['status']) ?? '',
        createdAt: DateTime.parse(json['createdAt'] as String),
      );

  @override
  List<Object?> get props => [
    id,
    email,
    emailVerified,
    reviewAccount,
    status,
    createdAt,
  ];
}

/// Why a client lookup gave no account, read from the answer's code and never
/// from its sentence: the dialog has its own.
enum AdminClientLookupFailure {
  /// No client account at that address.
  notFound,

  /// The server refuses the address: a fault of the field.
  invalidInput,

  /// Nothing answered.
  noConnection,

  /// The server has no such route: it takes « lookup » for a client's id and
  /// refuses the `POST` (§3.12).
  olderServer,

  /// Anything else.
  other;

  static AdminClientLookupFailure ofCode(String? code) => switch (code) {
    'not_found' => notFound,
    'invalid_input' => invalidInput,
    'network' => noConnection,
    'method_not_allowed' => olderServer,
    _ => other,
  };
}

/// Why an account is erased: the server's closed list.
enum EraseReason {
  supportRequest('support_request'),
  testAccount('test_account');

  const EraseReason(this.code);

  final String code;
}

String? _text(Object? raw) => raw is String ? raw : null;

int? _count(Object? raw) => raw is num ? raw.toInt() : null;

/// A number of other accounts: a whole number above zero, or 0. Anything
/// else says nothing: a fraction is not rounded into a count, and a number
/// too large to be one does not take the page down.
int _others(Object? raw) => raw is int && raw.isFinite && raw > 0 ? raw : 0;

DateTime? _instant(Object? raw) =>
    raw is String ? DateTime.tryParse(raw) : null;

String _id(Object? raw, String what) => raw is String && raw.isNotEmpty
    ? raw
    : throw FormatException('$what has an id');

/// Each line of [raw] that [read] takes; the others are left out.
List<T> _readable<T>(Object? raw, T Function(Map<String, dynamic>) read) {
  final items = <T>[];
  if (raw is List) {
    for (final line in raw) {
      try {
        items.add(read((line as Map).cast<String, dynamic>()));
      } catch (_) {
        // One line this build cannot read does not take the page with it.
      }
    }
  }
  return List.unmodifiable(items);
}
