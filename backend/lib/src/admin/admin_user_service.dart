import '../appointments/appointment_repository.dart';
import '../auth/auth_repository.dart';
import '../auth/demo_client_seam.dart';
import '../privacy/user_erasure_service.dart';
import '../providers_repository.dart';
import '../push/device_token_repository.dart';
import 'admin_auth_repository.dart';
import 'admin_booking_views.dart';
import 'admin_kyc_service.dart' show AdminResult;
import 'audit_log_repository.dart';
import 'disputes_repository.dart';

/// The admin console's Clients (docs/design/admin-clients-page-erase.md §3):
/// the list, a client's page, « Trouver par e-mail », the ban and its lifting
/// (banned ⇒ login blocked, signed out everywhere and phones silenced), and
/// the erase of an account. Every change writes its audit line in its own
/// transaction; a read writes none and acts as nobody.
class AdminUserService {
  AdminUserService(
    this._auth,
    this._appointments,
    this._audit,
    this._erasure,
    this._devices, {
    required ProvidersRepository providers,
    required DisputesRepository disputes,
    required AdminAuthRepository adminAuth,
    required bool reviewSignInOpen,
    DateTime Function()? clock,
  }) : _providers = providers,
       _disputes = disputes,
       _adminAuth = adminAuth,
       _reviewSignInOpen = reviewSignInOpen,
       _clock = clock ?? DateTime.now;

  /// Why an account may be erased: a closed list, never free text, since the
  /// audit line outlives the person.
  static const eraseReasons = {'support_request', 'test_account'};

  /// The support case a `support_request` answers to.
  static final caseRefPattern = RegExp(r'^MWC-[A-Z0-9]{6}$');

  /// A ban's reason, in code points.
  static const maxReasonCodePoints = 500;

  /// In bytes of UTF-8, not characters (§6.3).
  static const maxPasswordBytes = kBcryptMaxBytes;

  /// The one value of the list's `phone`: only the accounts whose number is
  /// also on another client account.
  static const sharedPhone = 'shared';

  final AuthRepository _auth;
  final AppointmentRepository _appointments;
  final AuditLogRepository _audit;
  final UserErasureService _erasure;
  final DeviceTokenRepository _devices;
  final ProvidersRepository _providers;
  final DisputesRepository _disputes;
  final AdminAuthRepository _adminAuth;

  /// `DemoClientSeam.isActive`. Required: a forgotten wiring is a compile
  /// error, never a ban that locks the stores' reviewers out.
  final bool _reviewSignInOpen;
  final DateTime Function() _clock;

  static final _nul = String.fromCharCode(0);

  static AdminResult _refused(String error, [Object? data]) =>
      (ok: false, error: error, data: data);

  /// One page of the Clients list, newest first.
  ///
  /// Each row carries `phoneAlsoOn`, the count its page shows (decision 434),
  /// and [phone] `shared` keeps only the accounts whose number another client
  /// account holds, the accounts of one number together
  /// (docs/design/admin-clients-shared-number-in-list.md §3.1, §4; decisions
  /// 454, 456 and 457). Any other [phone] is refused, never read as « no
  /// filter »: the console would show every client under a tab that says
  /// otherwise. Still one read of the store, whatever the page holds.
  Future<AdminResult> list({
    String? status,
    String? q,
    String? phone,
    int page = 1,
    int pageSize = 20,
  }) async {
    final shared = phone == sharedPhone;
    if (!shared && phone != null && phone.isNotEmpty) {
      return _refused('invalid_input');
    }
    final r = await _auth.listUsers(
      status: status,
      q: q,
      sharedPhone: shared,
      page: page,
      pageSize: pageSize,
    );
    return (
      ok: true,
      error: null,
      data: {
        'items': [
          for (final u in r.items)
            {..._row(u), 'phoneAlsoOn': r.phoneAlsoOn[u.id] ?? 0},
        ],
        'page': page,
        'pageSize': pageSize,
        'total': r.total,
      },
    );
  }

  /// A client's page. Ten reads at most, whatever the number of bookings
  /// (§7) — nine, and one more for an account that holds a number — and one
  /// instant for all of them: a booking whose hour passes in between is in
  /// one section, not in both or neither.
  Future<AdminResult> detail(String id) async {
    final user = await _auth.userById(id);
    if (user == null) return _refused('not_found');
    final now = _clock().toUtc();
    final scope = AdminBookingScope.client(id);
    // Two reads at a time: an instance has four connections, and one opening of
    // this page must not take them all from the clients who are booking.
    final (upcoming, past) = await (
      _appointments.adminBookings(
        scope,
        slice: AdminBookingSlice.upcoming,
        now: now,
      ),
      _appointments.adminBookings(
        scope,
        slice: AdminBookingSlice.past,
        now: now,
      ),
    ).wait;
    final (all, totals) = await (
      _appointments.adminBookings(
        scope,
        slice: AdminBookingSlice.all,
        now: now,
      ),
      _appointments.adminBookingTotals(scope, now: now),
    ).wait;
    final (open, suspension) = await (
      _disputes.openForUser(id),
      _audit.lastSuspension(id),
    ).wait;
    final (marks, salons) = await (
      _marksOf([...upcoming, ...past]),
      _salonsOf({
        for (final b in [...upcoming, ...past]) b.providerId,
        for (final d in open) d.providerId,
      }),
    ).wait;
    // Decision 434 (docs/design/phone-number-one-account.md §3.4): a number
    // is a contact detail a person types, so two accounts may hold the same
    // one (decision 430), and the page says so instead of leaving it to be
    // noticed. A count of the OTHER accounts, never who they are: the Clients
    // search by that number lists them. On its own, after the pairs above:
    // never three reads at once.
    final number = user.phoneNumber;
    final phoneAlsoOn = number == null
        ? 0
        : await _auth.othersWithPhone(number, except: id);
    return (
      ok: true,
      error: null,
      data: {
        ..._row(user),
        'phoneAlsoOn': phoneAlsoOn,
        'bookings': {
          'upcoming': adminBookingSection(
            _bookings(upcoming, salons, marks),
            totals.upcoming,
          ),
          'past': adminBookingSection(
            _bookings(past, salons, marks),
            totals.past,
          ),
          'counts': {
            'completed': totals.completed,
            'cancelled': totals.cancelled,
            'noShow': totals.noShow,
          },
        },
        'openDisputes': [
          for (final d in open) adminOpenDispute(d, salons[d.providerId]),
        ],
        'lastSuspension': _suspension(suspension),
        'recentAppointments': [
          for (final b in all) adminRecentAppointment(b, user.name),
        ],
      },
    );
  }

  /// « Trouver par e-mail »: the account holding exactly this address,
  /// whatever its case, proven or not. Neither audited nor logged, like every
  /// read of the console.
  Future<AdminResult> lookup(String email) async {
    final address = _address(email);
    if (address == null) return _refused('invalid_input');
    final user = await _auth.userByEmail(address);
    if (user == null) return _refused('not_found');
    return (
      ok: true,
      error: null,
      data: {
        'id': user.id,
        'email': user.email,
        'emailVerified': user.emailVerified,
        'status': user.status,
        'createdAt': adminDate(user.createdAt),
        'reviewAccount': user.id == kDemoClientId,
      },
    );
  }

  /// F3 (docs/design/backend-session-end.md §3.3, decision 310): the ban ends
  /// every session of the person and removes their devices, so a banned
  /// person's phone stops receiving pushes. Already banned: both are swept
  /// again, and the first line and its reason stay.
  ///
  /// **The devices first**, best effort: the audit line carries their number
  /// and is written in the status change's own transaction. If that then
  /// fails, the person is not banned and their app registers its device again
  /// (docs/design/admin-clients-page-erase.md §3.5).
  Future<AdminResult> ban(String adminId, String id, String? reason) async {
    final typed = reason?.trim() ?? '';
    if (typed.runes.length > maxReasonCodePoints) {
      return _refused('note_too_long');
    }
    // Postgres refuses U+0000 in a text: the line would fail and undo the ban,
    // the devices already gone.
    if (typed.contains(_nul)) return _refused('invalid_input');
    if (await _auth.userById(id) == null) return _refused('not_found');
    // Only while its sign-in is open: closing the account for good is « unset
    // the code, then ban it » (BACKEND.md T90).
    if (id == kDemoClientId && _reviewSignInOpen) {
      return (ok: false, error: 'demo_account_locked', data: null);
    }
    int? devices;
    try {
      devices = await _devices.deleteForUser(id);
    } catch (e) {
      // The type only: a database message can quote SQL. Banning again
      // removes the devices.
      // ignore: avoid_print — structured, as the prunes' failure lines.
      print('ban_devices_delete_failed type=${e.runtimeType}');
    }
    return _changed(
      await _auth.setStatus(
        id,
        'banned',
        audit: (sessionsEnded) => (
          actorAdminId: adminId,
          action: 'user.ban',
          targetType: 'user',
          targetId: id,
          reason: typed.isEmpty ? null : typed,
          // Counts only: never a token, a hash or a device id.
          metadata: {'sessionsEnded': sessionsEnded, 'devicesRemoved': devices},
        ),
      ),
    );
  }

  /// Lifting a ban deletes the sessions once more — anything minted in a race
  /// with the ban goes — and the person signs in again. Devices come back on
  /// their own when the app registers at the next sign-in.
  Future<AdminResult> unban(String adminId, String id) async => _changed(
    await _auth.setStatus(
      id,
      'active',
      audit: (sessionsEnded) => (
        actorAdminId: adminId,
        action: 'user.unban',
        targetType: 'user',
        targetId: id,
        reason: null,
        metadata: {'sessionsEnded': sessionsEnded},
      ),
    ),
  );

  Future<AdminResult> _changed(StatusChange? change) async {
    if (change == null) return _refused('not_found');
    final suspension = await _audit.lastSuspension(change.user.id);
    return (
      ok: true,
      error: null,
      data: {..._row(change.user), 'lastSuspension': _suspension(suspension)},
    );
  }

  /// Erase a client account on an admin's authority. Irreversible.
  ///
  /// **Delegates to the same [UserErasureService] as `DELETE /me`**: a second
  /// implementation would be a second chance to leave tables behind. It
  /// exists because an erasure request arrives by e-mail, from someone who
  /// may no longer be able to sign in.
  ///
  /// The checks run in the order of docs/design/admin-clients-page-erase.md
  /// §3.7, and **the password is last**: a refusal the admin can do nothing
  /// about must not cost one of the five tries. The identity's deletion and
  /// its line are one transaction; the line carries the id, a closed reason
  /// and the case number, never who the person was.
  ///
  /// `future_bookings` and `open_dispute` come with what blocks, in `data`:
  /// `{bookings, total}` and `{disputes}`. An upcoming booking is not the
  /// admin's to cancel: the client can, and the salon can refuse one it has
  /// not confirmed.
  Future<AdminResult> erase(
    String adminId,
    String id, {
    required String confirmEmail,
    required String reason,
    required String password,
    String? caseRef,
  }) async {
    final confirmed = _address(confirmEmail);
    final caseFits = reason == 'support_request'
        ? caseRef != null && caseRefPattern.hasMatch(caseRef)
        : caseRef == null;
    if (confirmed == null ||
        !eraseReasons.contains(reason) ||
        !caseFits ||
        password.isEmpty ||
        !passwordFitsBcrypt(password)) {
      return _refused('invalid_input');
    }
    final user = await _auth.userById(id);
    if (user == null) return _refused('not_found');
    // Whatever the seam says, unlike the ban: closing it needs no erase, and
    // the account still deletes itself from the app.
    if (id == kDemoClientId) {
      return (ok: false, error: 'demo_account_locked', data: null);
    }
    if (user.email?.trim().toLowerCase() != confirmed.toLowerCase()) {
      return _refused('confirmation_mismatch');
    }
    if (reason == 'support_request' && !user.emailVerified) {
      return _refused('email_unverified');
    }
    final blocking = await _upcoming(id);
    if (blocking.total > 0) return _refused('future_bookings', blocking.data);
    // Over every booking of theirs, not only the ones a page shows.
    final open = await _disputes.openForUser(id);
    if (open.isNotEmpty) {
      final salons = await _salonsOf({for (final d in open) d.providerId});
      return _refused('open_dispute', {
        'disputes': [
          for (final d in open) adminOpenDispute(d, salons[d.providerId]),
        ],
      });
    }
    final check = await _adminAuth.verifyPassword(
      adminId: adminId,
      password: password,
    );
    if (!check.ok) return _refused(check.error!);

    Future<({bool ok, String? error})> cascade() => _erasure.eraseUser(
      id,
      audit: (
        actorAdminId: adminId,
        action: 'user.erase',
        targetType: 'user',
        targetId: id,
        reason: reason,
        metadata: {'caseRef': ?caseRef},
      ),
    );
    var erased = await cascade();
    Object? blocks;
    if (erased.error == 'future_bookings') {
      // A booking made since the check above, seen by the cascade's own before
      // its first step: the same answer. If its hour passes before the list is
      // read, nothing blocks any more, and the cascade is asked once again.
      final since = await _upcoming(id);
      if (since.total == 0) erased = await cascade();
      blocks = since.data;
    }
    if (erased.ok) return (ok: true, error: null, data: null);
    return _refused(
      erased.error!,
      erased.error == 'future_bookings' ? blocks : null,
    );
  }

  /// The upcoming bookings, as an erase's refusal carries them.
  Future<({int total, Map<String, dynamic> data})> _upcoming(String id) async {
    final now = _clock().toUtc();
    final scope = AdminBookingScope.client(id);
    final rows = await _appointments.adminBookings(
      scope,
      slice: AdminBookingSlice.upcoming,
      now: now,
    );
    if (rows.isEmpty) {
      return (total: 0, data: {'bookings': const <Object>[], 'total': 0});
    }
    final totals = await _appointments.adminBookingTotals(scope, now: now);
    final (marks, salons) = await (
      _marksOf(rows),
      _salonsOf({for (final b in rows) b.providerId}),
    ).wait;
    return (
      total: rows.length,
      data: {
        'bookings': _bookings(rows, salons, marks),
        'total': totals.upcoming,
      },
    );
  }

  List<Map<String, dynamic>> _bookings(
    List<AdminBookingRow> rows,
    Map<String, Map<String, dynamic>?> salons,
    Map<String, DisputeMark> marks,
  ) => [
    for (final b in rows)
      adminBookingForClient(
        b,
        salon: salons[b.providerId],
        dispute: marks[b.id],
      ),
  ];

  Future<Map<String, DisputeMark>> _marksOf(List<AdminBookingRow> rows) async =>
      disputeByAppointment(
        await _disputes.forAppointments([for (final b in rows) b.id]),
      );

  Future<Map<String, Map<String, dynamic>?>> _salonsOf(Set<String> ids) async =>
      {
        for (final p in await _providers.byIds(ids.toList()))
          p['id'] as String: adminBookingSalon(p),
      };

  /// `AdminClientRow`, key by key and never from [AuthUser.toJson], which the
  /// client's own app reads: no photo, no Google or Apple identifier.
  static Map<String, dynamic> _row(AuthUser u) => {
    'id': u.id,
    'name': u.name,
    'email': u.email,
    'emailVerified': u.emailVerified,
    'phoneNumber': u.phoneNumber,
    'phoneVerified': u.phoneVerified,
    'authProvider': u.authProvider,
    'signInMethods': [
      if (u.googleLinked) 'google',
      if (u.appleLinked) 'apple',
      if (u.email != null && u.emailVerified) 'email',
      if (u.phoneNumber != null && u.phoneVerified) 'phone',
    ],
    'reviewAccount': u.id == kDemoClientId,
    'status': u.status,
    'createdAt': adminDate(u.createdAt),
  };

  static Map<String, dynamic>? _suspension(SuspensionRecord? s) => s == null
      ? null
      : {
          'at': adminDate(s.at),
          'reason': s.reason,
          'liftedAt': s.liftedAt == null ? null : adminDate(s.liftedAt!),
        };

  /// [raw] trimmed, or null when it cannot be an address: 3 to 254
  /// characters, exactly one « @ », no control character (Postgres refuses
  /// U+0000 in a text, which would answer 500).
  static String? _address(String raw) {
    final address = raw.trim();
    final fits =
        address.length >= 3 &&
        address.length <= 254 &&
        '@'.allMatches(address).length == 1 &&
        !address.codeUnits.any((c) => c < 0x20 || c == 0x7f);
    return fits ? address : null;
  }
}
