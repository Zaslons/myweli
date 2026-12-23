import '../analytics/revenue_aggregator.dart';

/// Stored appointments. Each appointment is a `Map` in the `Appointment`
/// DTO shape (see docs/api/openapi.yaml). In-memory now; a Postgres impl
/// satisfies the same interface in a follow-up.
abstract interface class AppointmentRepository {
  /// Persist a new appointment. Returns the stored record, or **null** when the
  /// slot is already taken at the database level (the partial unique index on
  /// `(provider_id, appointment_date)` for non-cancelled statuses) — atomic
  /// double-booking prevention. The in-memory impl never returns null (the
  /// app-level slot check guards it).
  Future<Map<String, dynamic>?> create(Map<String, dynamic> appointment);

  /// The caller's appointments, newest first, optionally filtered by status.
  ///
  /// When [matchPhone] is given, also returns provider-entered (manual) bookings
  /// whose `clientPhone` equals it — the auto-sync of FR-APPT-008. The caller
  /// passes the account's **OTP-verified** phone (never a client-supplied value).
  Future<List<Map<String, dynamic>>> listForUser(
    String userId, {
    String? status,
    String? matchPhone,
  });

  /// A provider's appointments, newest first, optionally filtered by status.
  /// With no [status] it returns every status — the slot engine relies on that
  /// to exclude already-booked times (it filters out cancelled itself).
  Future<List<Map<String, dynamic>>> listForProvider(
    String providerId, {
    String? status,
  });

  Future<Map<String, dynamic>?> byId(String id);

  /// Writes [changes] to the stored appointment and returns the updated
  /// record, or null if it doesn't exist.
  ///
  /// **Only the keys of [kAppointmentUpdatableKeys], with values Postgres can
  /// store** — anything else throws [ArgumentError] before any write, in both
  /// twins ([checkAppointmentChanges]). `currency`, `serviceLines` and
  /// `channel` are not among them: what a booking was sold as, for how much
  /// and where, is immutable. `endsAt` is written and never read back.
  ///
  /// Postgres also returns null when a reschedule lands on a slot a
  /// concurrent request just took (the exclusion constraint, 23P01). The
  /// in-memory impl never does: the service's own slot check runs first, and
  /// only a race between two requests reaches the constraint.
  ///
  /// docs/design/appointment-twin-update.md §5.1–§5.2, §5.5.
  Future<Map<String, dynamic>?> update(String id, Map<String, dynamic> changes);
  // ---- Privacy (L1 erasure) ------------------------------------------------

  /// Strip the person out of their bookings, and hand back the deposit
  /// screenshot keys that were cleared so the caller can erase the objects.
  ///
  /// The row survives: once the name, phone and notes are gone, a dangling
  /// opaque `user_id` is a business record, not an identity, and the salon
  /// needs its booking history to reconcile takings.
  ///
  /// [becomes]: the id the rows take, for the one account whose own comes back
  /// (the store-review account, T90): kept, they would be the next holder's.
  ///
  /// **Not expressible through [update]** — `clientName`, `clientPhone` and
  /// `notes` are not in its `sets` builder, so it cannot clear them.
  Future<List<String>> anonymizeUser(String userId, {String? becomes});

  /// Deletes EVERY appointment of [providerId] and returns the count.
  ///
  /// **Exists for exactly one caller: the demo-salon reset (T69).** Account
  /// erasure deliberately KEEPS appointments (business history ≠ identity —
  /// `provider_account_service.dart`), so any new caller of this method is
  /// almost certainly wrong; the reset service re-verifies the target is the
  /// demo salon before calling it.
  Future<int> wipeForProvider(String providerId);

  /// Admin analytics: a count of appointments per `status`
  /// (`pending`/`confirmed`/`completed`/`cancelled`/`noShow`).
  Future<Map<String, int>> countsByStatus();

  /// Admin analytics (North Star): completed appointments with
  /// `appointment_date >= from`, as `{providerId, appointmentDate}` — the
  /// caller buckets by week + resolves the provider's commune.
  Future<List<Map<String, dynamic>>> completedForAnalytics(DateTime from);

  /// `confirmed` appointments with `from < appointment_date <= to` — the reminder
  /// scheduler's window. Full records (it needs recipient + params).
  Future<List<Map<String, dynamic>>> confirmedInWindow(
    DateTime from,
    DateTime to,
  );

  // ---- Revenue analytics (R2) ----------------------------------------------
  // docs/design/pro-revenue-analytics.md §8.3. One contract runs on both twins
  // (`appointment_repository_contract.dart`, decision 223).

  /// The bookings of [providerId] starting in `[fromUtc, toUtcExclusive)`,
  /// every status, as the narrow rows of [kRevenueRowKeys] — what the revenue
  /// fold reads, and nothing about the client. Ordered by start, then id.
  Future<List<Map<String, dynamic>>> revenueRows(
    String providerId,
    DateTime fromUtc,
    DateTime toUtcExclusive,
  );

  /// One page of the bookings behind a revenue figure: [status] in the range,
  /// under the filters, as the narrow rows of [kRevenueRowKeys] plus
  /// `clientPhone` (the batched client-name lookup needs it; never sent).
  ///
  /// - `upcoming` / `toClose` split the `confirmed` bookings by their END
  ///   (start + `durationMinutes`) against [asOf]: at or after, before.
  /// - [artistId] `'none'` is « no collaborateur » (null or an empty string).
  /// - [channel] is the filed channel: the recorded one, else `salon` for a
  ///   booking the salon entered, else `online`.
  /// - [serviceId] matches `serviceIds`, read whatever its storage form —
  ///   production stores it as a JSON string inside `jsonb`.
  /// - `upcoming` soonest first; the others newest first; ties by id.
  ///
  /// [total] counts every match, not the page.
  Future<({List<Map<String, dynamic>> items, int total})> revenueLedger(
    String providerId, {
    required DateTime fromUtc,
    required DateTime toUtcExclusive,
    required RevenueLedgerStatus status,
    required DateTime asOf,
    required int limit,
    required int offset,
    String? artistId,
    String? serviceId,
    String? channel,
  });

  /// Whether [providerId] has ever had a `completed` booking.
  Future<bool> hasCompleted(String providerId);

  // ---- The admin console's bookings ----------------------------------------
  // docs/design/admin-clients-page-erase.md §3.1, §5.1.

  /// The first [limit] bookings of one client or one salon in [slice], and no
  /// more read than that. `upcoming` is soonest first; `past` and `all` are
  /// latest first; ties by id, in byte order, the same way as the date.
  ///
  /// [now] splits `upcoming` from `past` ([AdminBookingSlice]): one instant per
  /// answer, given to [adminBookingTotals] too, or a booking whose hour passes
  /// between two reads would be in both sections or in neither.
  Future<List<AdminBookingRow>> adminBookings(
    AdminBookingScope scope, {
    required AdminBookingSlice slice,
    required DateTime now,
    int limit = kAdminBookingsShown,
  });

  /// Every booking of [scope] counted, never only the ones shown.
  Future<AdminBookingTotals> adminBookingTotals(
    AdminBookingScope scope, {
    required DateTime now,
  });
}

/// How many bookings each list of an admin page shows: the one place the
/// figure is written, applied by the store's own query.
const int kAdminBookingsShown = 20;

/// Which bookings of a client or a salon an admin list holds.
///
/// - [upcoming]: `pending` or `confirmed`, and strictly after now — the
///   bookings that make an erase refuse (`UserErasureService`).
/// - [past]: every other one, a cancelled booking of next week included.
/// - [all]: the list served before the two sections existed.
enum AdminBookingSlice { upcoming, past, all }

/// Whose bookings: exactly one of a client or a salon.
final class AdminBookingScope {
  const AdminBookingScope.client(String this.userId) : providerId = null;
  const AdminBookingScope.salon(String this.providerId) : userId = null;

  final String? userId;
  final String? providerId;
}

/// A booking as the admin pages read it, its date in UTC. No notes, phone,
/// deposit or service on purpose: what is not read cannot be served.
/// `clientName` is the name kept with the booking, not the account's.
typedef AdminBookingRow = ({
  String id,
  String userId,
  String providerId,
  DateTime appointmentDate,
  String status,
  double? totalPrice,
  String? clientName,
});

/// `upcoming + past` is every booking of the scope.
typedef AdminBookingTotals = ({
  int upcoming,
  int past,
  int completed,
  int cancelled,
  int noShow,
});

/// The figures a ledger page can list (§7.2).
enum RevenueLedgerStatus { completed, upcoming, toClose, noShow, cancelled }

/// The keys of a revenue row (`revenueRows`, `revenueLedger`), on both twins.
const Set<String> kRevenueRowKeys = {
  'id',
  'status',
  'appointmentDate',
  'durationMinutes',
  'artistId',
  'artistNameKept',
  'totalPrice',
  'currency',
  'userId',
  'channel',
  'serviceIds',
  'serviceLines',
};

/// The keys [AppointmentRepository.update] writes: exactly the seven the
/// Postgres `SET` builder knows. Both twins read this set.
///
/// `artistNameKept` is the collaborateur's name kept with the booking (R1),
/// accepted only together with `artistId` ([checkAppointmentChanges]): a
/// reassignment writes both, so a booking's revenue is never filed under a
/// collaborateur it is no longer with.
///
/// Design: docs/design/appointment-twin-update.md §5.1 (decision 214);
/// docs/design/pro-revenue-analytics.md §8.1.
const Set<String> kAppointmentUpdatableKeys = {
  'status',
  'appointmentDate',
  'endsAt',
  'depositScreenshotUrl',
  'arrivedAt',
  'artistId',
  'artistNameKept',
};

/// Throws [ArgumentError] for a key outside [kAppointmentUpdatableKeys], or a
/// value the Postgres builder cannot store. Both twins call it before any
/// write, so a mistake is refused the same way in a test and in production,
/// instead of being kept by one twin and silently dropped by the other.
///
/// Design: docs/design/appointment-twin-update.md §5.2 (decision 214).
void checkAppointmentChanges(Map<String, dynamic> changes) {
  final unknown = changes.keys.toSet().difference(kAppointmentUpdatableKeys);
  if (unknown.isNotEmpty) {
    throw ArgumentError.value(
      unknown.toList()..sort(),
      'changes',
      'AppointmentRepository.update writes only $kAppointmentUpdatableKeys',
    );
  }
  bool isInstant(Object? v) => v is String && DateTime.tryParse(v) != null;
  void refuse(String key) => throw ArgumentError.value(
    changes[key],
    key,
    'not a value the appointments table can store',
  );
  if (changes.containsKey('status')) {
    final s = changes['status'];
    if (s is! String || s.isEmpty) refuse('status');
  }
  for (final key in const ['appointmentDate', 'endsAt']) {
    if (changes.containsKey(key) && !isInstant(changes[key])) refuse(key);
  }
  if (changes.containsKey('arrivedAt')) {
    final v = changes['arrivedAt'];
    if (v != null && !isInstant(v)) refuse('arrivedAt');
  }
  for (final key in const [
    'depositScreenshotUrl',
    'artistId',
    'artistNameKept',
  ]) {
    if (changes.containsKey(key)) {
      final v = changes[key];
      if (v != null && v is! String) refuse(key);
    }
  }
  // A name without the id it names would leave the booking with one
  // collaborateur and its revenue with another (pro-revenue-analytics.md §8.1).
  if (changes.containsKey('artistNameKept') &&
      !changes.containsKey('artistId')) {
    throw ArgumentError.value(
      changes['artistNameKept'],
      'artistNameKept',
      'written only together with artistId',
    );
  }
}

/// The in-memory twin. It behaves as Postgres does where a caller can see it:
/// [update] writes the same keys and refuses the same values, and every read
/// returns a fresh deep copy in the shape Postgres returns (no `endsAt`), so
/// editing what a read handed out never changes what is stored.
///
/// Design: docs/design/appointment-twin-update.md §5 (decisions 214–217).
class InMemoryAppointmentRepository implements AppointmentRepository {
  final List<Map<String, dynamic>> _all = [];

  /// A deep copy: maps and lists all the way down, so nothing nested is
  /// shared between the store and a caller.
  static Object? _deep(Object? v) => switch (v) {
    final Map<dynamic, dynamic> m => <String, dynamic>{
      for (final e in m.entries) e.key as String: _deep(e.value),
    },
    final List<dynamic> l => [for (final e in l) _deep(e)],
    _ => v,
  };

  /// What a read hands out: a deep copy, without `endsAt` — the one stored
  /// key Postgres's `_toDto` never returns.
  static Map<String, dynamic> _out(Map<String, dynamic> stored) =>
      (_deep(stored)! as Map<String, dynamic>)..remove('endsAt');

  @override
  Future<int> wipeForProvider(String providerId) async {
    final before = _all.length;
    _all.removeWhere((a) => a['providerId'] == providerId);
    return before - _all.length;
  }

  @override
  Future<Map<String, int>> countsByStatus() async {
    final counts = <String, int>{};
    for (final a in _all) {
      final s = a['status'] as String;
      counts[s] = (counts[s] ?? 0) + 1;
    }
    return counts;
  }

  @override
  Future<List<Map<String, dynamic>>> completedForAnalytics(
    DateTime from,
  ) async {
    return [
      for (final a in _all)
        if (a['status'] == 'completed' &&
            !DateTime.parse(
              a['appointmentDate'] as String,
            ).toUtc().isBefore(from))
          {
            'providerId': a['providerId'],
            'appointmentDate': a['appointmentDate'],
          },
    ];
  }

  @override
  Future<List<Map<String, dynamic>>> confirmedInWindow(
    DateTime from,
    DateTime to,
  ) async {
    return [
      for (final a in _all)
        if (a['status'] == 'confirmed')
          if (_within(a['appointmentDate'] as String?, from, to)) _out(a),
    ];
  }

  static bool _within(String? iso, DateTime from, DateTime to) {
    final at = iso == null ? null : DateTime.tryParse(iso)?.toUtc();
    return at != null && at.isAfter(from) && !at.isAfter(to);
  }

  /// A narrow revenue row of a stored booking: [kRevenueRowKeys], deep
  /// copies, as Postgres hands them out.
  static Map<String, dynamic> _revenueRow(
    Map<String, dynamic> stored, {
    bool withPhone = false,
  }) {
    final out = <String, dynamic>{
      for (final k in kRevenueRowKeys) k: _deep(stored[k]),
    };
    out['totalPrice'] = (stored['totalPrice'] as num).toDouble();
    if (withPhone) out['clientPhone'] = stored['clientPhone'];
    return out;
  }

  static DateTime _startOf(Map<String, dynamic> a) =>
      DateTime.parse(a['appointmentDate'] as String).toUtc();

  Iterable<Map<String, dynamic>> _inRange(
    String providerId,
    DateTime fromUtc,
    DateTime toUtcExclusive,
  ) => _all.where((a) {
    if (a['providerId'] != providerId) return false;
    final start = _startOf(a);
    return !start.isBefore(fromUtc) && start.isBefore(toUtcExclusive);
  });

  @override
  Future<List<Map<String, dynamic>>> revenueRows(
    String providerId,
    DateTime fromUtc,
    DateTime toUtcExclusive,
  ) async {
    final rows = _inRange(providerId, fromUtc, toUtcExclusive).toList()
      ..sort(_byStartThenId);
    return [for (final a in rows) _revenueRow(a)];
  }

  static int _byStartThenId(Map<String, dynamic> a, Map<String, dynamic> b) {
    final byStart = _startOf(a).compareTo(_startOf(b));
    return byStart != 0
        ? byStart
        : (a['id'] as String).compareTo(b['id'] as String);
  }

  @override
  Future<({List<Map<String, dynamic>> items, int total})> revenueLedger(
    String providerId, {
    required DateTime fromUtc,
    required DateTime toUtcExclusive,
    required RevenueLedgerStatus status,
    required DateTime asOf,
    required int limit,
    required int offset,
    String? artistId,
    String? serviceId,
    String? channel,
  }) async {
    bool statusMatches(Map<String, dynamic> a) {
      final s = a['status'];
      switch (status) {
        case RevenueLedgerStatus.completed:
          return s == 'completed';
        case RevenueLedgerStatus.noShow:
          return s == 'noShow';
        case RevenueLedgerStatus.cancelled:
          return s == 'cancelled';
        case RevenueLedgerStatus.upcoming:
        case RevenueLedgerStatus.toClose:
          if (s != 'confirmed') return false;
          final minutes = (a['durationMinutes'] as num?)?.toInt() ?? 0;
          final ended = _startOf(
            a,
          ).add(Duration(minutes: minutes)).isBefore(asOf);
          return status == RevenueLedgerStatus.toClose ? ended : !ended;
      }
    }

    final matches = _inRange(providerId, fromUtc, toUtcExclusive).where((a) {
      if (!statusMatches(a)) return false;
      if (artistId != null) {
        final key = revenueArtistKeyOf(a);
        if (artistId == 'none' ? key != null : key != artistId) return false;
      }
      if (channel != null && revenueChannelOf(a) != channel) return false;
      if (serviceId != null) {
        final ids = a['serviceIds'];
        if (ids is! List || !ids.contains(serviceId)) return false;
      }
      return true;
    }).toList();
    if (status == RevenueLedgerStatus.upcoming) {
      matches.sort(_byStartThenId);
    } else {
      matches.sort((a, b) {
        final byStart = _startOf(b).compareTo(_startOf(a));
        return byStart != 0
            ? byStart
            : (a['id'] as String).compareTo(b['id'] as String);
      });
    }
    return (
      items: [
        for (final a in matches.skip(offset).take(limit))
          _revenueRow(a, withPhone: true),
      ],
      total: matches.length,
    );
  }

  @override
  Future<bool> hasCompleted(String providerId) async => _all.any(
    (a) => a['providerId'] == providerId && a['status'] == 'completed',
  );

  Iterable<Map<String, dynamic>> _inScope(AdminBookingScope scope) =>
      switch (scope.userId) {
        final String id => _all.where((a) => a['userId'] == id),
        null => _all.where((a) => a['providerId'] == scope.providerId),
      };

  static bool _isUpcoming(Map<String, dynamic> a, DateTime now) =>
      (a['status'] == 'pending' || a['status'] == 'confirmed') &&
      _startOf(a).isAfter(now);

  @override
  Future<List<AdminBookingRow>> adminBookings(
    AdminBookingScope scope, {
    required AdminBookingSlice slice,
    required DateTime now,
    int limit = kAdminBookingsShown,
  }) async {
    final rows = _inScope(scope)
        .where(
          (a) => switch (slice) {
            AdminBookingSlice.upcoming => _isUpcoming(a, now),
            AdminBookingSlice.past => !_isUpcoming(a, now),
            AdminBookingSlice.all => true,
          },
        )
        .toList();
    if (slice == AdminBookingSlice.upcoming) {
      rows.sort(_byStartThenId);
    } else {
      rows.sort((a, b) => _byStartThenId(b, a));
    }
    return [
      for (final a in rows.take(limit))
        (
          id: a['id'] as String,
          userId: a['userId'] as String,
          providerId: a['providerId'] as String,
          appointmentDate: _startOf(a),
          status: a['status'] as String,
          totalPrice: (a['totalPrice'] as num?)?.toDouble(),
          clientName: a['clientName'] as String?,
        ),
    ];
  }

  @override
  Future<AdminBookingTotals> adminBookingTotals(
    AdminBookingScope scope, {
    required DateTime now,
  }) async {
    final rows = _inScope(scope).toList();
    int withStatus(String s) => rows.where((a) => a['status'] == s).length;
    final upcoming = rows.where((a) => _isUpcoming(a, now)).length;
    return (
      upcoming: upcoming,
      past: rows.length - upcoming,
      completed: withStatus('completed'),
      cancelled: withStatus('cancelled'),
      noShow: withStatus('noShow'),
    );
  }

  @override
  Future<Map<String, dynamic>?> create(Map<String, dynamic> appointment) async {
    // A copy of the caller's map, not the map itself: editing it afterwards
    // must not change what is stored, as on Postgres.
    final stored = _deep(appointment)! as Map<String, dynamic>;
    _all.add(stored);
    return _out(stored);
  }

  @override
  Future<List<Map<String, dynamic>>> listForUser(
    String userId, {
    String? status,
    String? matchPhone,
  }) async {
    final list =
        _all
            .where(
              (a) =>
                  a['userId'] == userId ||
                  (matchPhone != null &&
                      matchPhone.isNotEmpty &&
                      a['clientPhone'] == matchPhone),
            )
            .where((a) => status == null || a['status'] == status)
            .map(_out)
            .toList()
          ..sort(
            (a, b) => (b['appointmentDate'] as String).compareTo(
              a['appointmentDate'] as String,
            ),
          );
    return list;
  }

  @override
  Future<List<Map<String, dynamic>>> listForProvider(
    String providerId, {
    String? status,
  }) async {
    return _all
        .where((a) => a['providerId'] == providerId)
        .where((a) => status == null || a['status'] == status)
        .map(_out)
        .toList()
      ..sort(
        (a, b) => (b['appointmentDate'] as String).compareTo(
          a['appointmentDate'] as String,
        ),
      );
  }

  @override
  Future<Map<String, dynamic>?> byId(String id) async {
    for (final a in _all) {
      if (a['id'] == id) return _out(a);
    }
    return null;
  }

  @override
  Future<Map<String, dynamic>?> update(
    String id,
    Map<String, dynamic> changes,
  ) async {
    // The same keys and values as Postgres, refused before any write
    // (`currency` included: the stamp is immutable). The guest-phone change
    // has its own [moveGuestPhone], so nothing writes `clientPhone` here.
    checkAppointmentChanges(changes);
    for (final a in _all) {
      if (a['id'] == id) {
        a.addAll(_deep(changes)! as Map<String, dynamic>);
        return _out(a);
      }
    }
    return null;
  }

  /// The in-memory twin of `PostgresClientsRepository.changeGuestPhone`'s
  /// UPDATE (`postgres_clients_repository.dart`): the salon's own manual
  /// bookings carrying [from] move to [to] — `provider_id = @pid AND
  /// user_id = 'manual' AND client_phone = @old`, and nothing else. Returns
  /// how many moved.
  ///
  /// Synchronous on purpose: the caller's checks and every write happen with
  /// nothing yielding in between, the twin of the row lock. Not on the
  /// interface: the Postgres move must share the client card's transaction,
  /// which a method here could not.
  ///
  /// Design: docs/design/appointment-twin-update.md §5.3 (decision 215).
  int moveGuestPhone({
    required String providerId,
    required String from,
    required String to,
  }) {
    var moved = 0;
    for (final a in _all) {
      if (a['providerId'] == providerId &&
          a['userId'] == 'manual' &&
          a['clientPhone'] == from) {
        a['clientPhone'] = to;
        moved++;
      }
    }
    return moved;
  }

  @override
  Future<List<String>> anonymizeUser(String userId, {String? becomes}) async {
    final keys = <String>[];
    for (final a in _all) {
      if (a['userId'] != userId) continue;
      final key = a['depositScreenshotUrl'];
      if (key is String && key.isNotEmpty) keys.add(key);
      a['clientName'] = null;
      a['clientPhone'] = null;
      a['notes'] = null;
      a['depositScreenshotUrl'] = null;
      a['userId'] = becomes ?? userId;
    }
    return keys;
  }
}
