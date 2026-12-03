import '../access/membership_service.dart';
import '../clients/clients_service.dart';
import '../providers_repository.dart';
import '../salon_time.dart';
import 'appointment_repository.dart';

typedef JournalResult = ({bool ok, String? error, Map<String, dynamic>? data});

/// The journal day view (module `journal` J1 — docs/design/journal-j1-grid.md
/// §2.1): ONE payload renders the whole grid — opening hours + breaks for the
/// weekday, the artist columns, and the day's appointments (all statuses)
/// enriched with `salonClientId` / `clientNoShowCount` / `arrivedAt`.
///
/// Ownership: the caller's account must manage [providerId] (threat T41 —
/// deny by default; a day of client names+phones is exactly what a cross-salon
/// attacker would want). OWN-SCOPE callers (Collaborateur — T40, R4a) get
/// their artist's column only, with off-day contact masking (§11.2). Day
/// boundaries are the SALON's timezone (multi-pays MP1 — salon_time.dart,
/// read from the provider document; Abidjan = UTC+0 keeps Wave-0 salons
/// bit-identical). The requested `date`'s y/m/d fields NAME a salon day.
class JournalService {
  JournalService(
    this._members,
    this._providers,
    this._appointments,
    this._clients, {
    DateTime Function()? clock,
  }) : _now = clock ?? DateTime.now;

  final MembershipService _members;
  final ProvidersRepository _providers;
  final AppointmentRepository _appointments;
  final ClientsService _clients;
  final DateTime Function() _now;

  Future<JournalResult> dayFor(
    String accountId,
    String providerId,
    DateTime date,
  ) async {
    final scope = await _members.journalScope(
      accountId,
      providerId,
      manage: false,
    );
    if (!scope.all && scope.ownArtistId == null) {
      return (ok: false, error: 'forbidden', data: null);
    }
    final provider = await _providers.byId(providerId);
    if (provider == null) {
      return (ok: false, error: 'not_found', data: null);
    }

    final tzName = provider['timezone'] as String?;
    final day = DateTime.utc(date.year, date.month, date.day);
    final availability =
        (provider['availability'] as Map?)?.cast<String, dynamic>() ?? {};

    // The day's appointments (every status — the web toggles cancelled
    // ghosts client-side), enriched for the grid + panel.
    final all = await _appointments.listForProvider(providerId);
    final todays =
        [
          for (final a in all)
            if (_sameSalonCalendarDay(
                  a['appointmentDate'] as String?,
                  day,
                  tzName,
                ) &&
                (scope.all || a['artistId'] == scope.ownArtistId))
              a,
        ]..sort(
          (a, b) => (a['appointmentDate'] as String).compareTo(
            b['appointmentDate'] as String,
          ),
        );
    var enriched = await _clients.enrichForProvider(providerId, todays);
    if (!scope.all) {
      // T39/T40: own-scope days other than TODAY carry no client contact.
      enriched = ClientsService.maskContactsOffDay(
        enriched,
        now: _now(),
        tzName: tzName,
      );
    }

    return (
      ok: true,
      error: null,
      data: {
        'date':
            '${day.year.toString().padLeft(4, '0')}-'
            '${day.month.toString().padLeft(2, '0')}-'
            '${day.day.toString().padLeft(2, '0')}',
        'hours': _hoursFor(availability, day, tzName),
        'artists': [
          for (final a
              in ((provider['artists'] as List?) ?? const [])
                  .cast<Map<String, dynamic>>())
            if (scope.all || a['id'] == scope.ownArtistId)
              {'id': a['id'], 'name': a['name'], 'imageUrl': a['imageUrl']},
        ],
        'appointments': enriched,
      },
    );
  }

  /// One booking, read by its salon — `GET /appointments/{id}` for a Pro
  /// (decision 297, docs/design/client-phone-for-salon.md §3.1).
  ///
  /// The scope is resolved in the **booking's** salon, from the member's row,
  /// never in one the request names: a booking opened from another salon's
  /// notification needs no selection, and another salon's is a 403.
  ///
  /// [salonId] only narrows: a caller who says which salon is open on their
  /// screen gets that salon's bookings. Without it a member of two salons was
  /// given, and recorded as having read, a number for a page that then said
  /// « Rendez-vous introuvable. » (the website sends its open salon on every
  /// request).
  ///
  /// The row is the one the list gives, plus `clientContact`. **This is the only
  /// answer that carries it** (T89): one booking at a time, each read recorded.
  /// A list would hand one member every client's number in one request.
  Future<JournalResult> booking(
    String accountId,
    String appointmentId, {
    String? salonId,
  }) async {
    final row = await _appointments.byId(appointmentId);
    if (row == null) return (ok: false, error: 'not_found', data: null);
    final providerId = row['providerId'] as String? ?? '';
    if (salonId != null && salonId.isNotEmpty && salonId != providerId) {
      return (ok: false, error: 'forbidden', data: null);
    }
    final scope = await _members.journalScope(
      accountId,
      providerId,
      manage: false,
    );
    final own =
        scope.ownArtistId != null && row['artistId'] == scope.ownArtistId;
    if (!scope.all && !own) {
      return (ok: false, error: 'forbidden', data: null);
    }

    final now = _now();
    final salon = await _providers.byId(providerId);
    // A salon MyWeli suspended keeps its bookings and is given no number.
    final mayReach = salon != null && salon['status'] != 'suspended';
    final contact = mayReach ? await _clients.contactOf(row, now: now) : null;
    var rows = [
      {
        ...(await _clients.enrichForProvider(providerId, [row])).single,
        'clientContact': ?contact,
      },
    ];
    if (!scope.all) {
      rows = ClientsService.maskContactsOffDay(
        rows,
        now: now,
        tzName: salon?['timezone'] as String?,
      );
    }
    final answer = rows.single;
    if (answer.containsKey('clientContact')) {
      await _clients.recordContactRead(accountId, row);
    }
    return (ok: true, error: null, data: answer);
  }

  /// `{open, close, breaks[]}` for the weekday, or null when the salon is
  /// closed (no available template slots, or the date is blocked) — the grid
  /// then renders a neutral axis (spec §2.1).
  Map<String, dynamic>? _hoursFor(
    Map<String, dynamic> availability,
    DateTime day,
    String? tzName,
  ) {
    final blocked = ((availability['blockedDates'] as List?) ?? const []).any(
      (d) => _sameSalonCalendarDay(d as String?, day, tzName),
    );
    if (blocked) return null;

    final weekday = '${day.weekday - 1}'; // Mon=1..Sun=7 → '0'..'6'
    final template =
        (((availability['weeklySchedule'] as Map?)?[weekday] as List?) ??
                const [])
            .cast<Map<String, dynamic>>();
    int? openMin;
    int? closeMin;
    for (final slot in template) {
      if (slot['isAvailable'] == false) continue;
      final s = DateTime.tryParse(slot['startTime'] as String? ?? '');
      final e = DateTime.tryParse(slot['endTime'] as String? ?? '');
      if (s == null) continue;
      final sMin = s.hour * 60 + s.minute;
      final eMin = e == null ? sMin + 30 : e.hour * 60 + e.minute;
      openMin = openMin == null || sMin < openMin ? sMin : openMin;
      closeMin = closeMin == null || eMin > closeMin ? eMin : closeMin;
    }
    if (openMin == null || closeMin == null) return null;

    final breaks =
        (((availability['breaks'] as Map?)?[weekday] as List?) ?? const [])
            .cast<Map<String, dynamic>>();
    return {
      'open': _hhmm(openMin),
      'close': _hhmm(closeMin),
      'breaks': [
        for (final b in breaks)
          (() {
            final s = DateTime.tryParse(b['startTime'] as String? ?? '');
            final e = DateTime.tryParse(b['endTime'] as String? ?? '');
            return {
              'start': s == null ? '00:00' : _hhmm(s.hour * 60 + s.minute),
              'end': e == null ? '00:00' : _hhmm(e.hour * 60 + e.minute),
            };
          })(),
      ],
    };
  }

  static String _hhmm(int minutes) =>
      '${(minutes ~/ 60).toString().padLeft(2, '0')}:'
      '${(minutes % 60).toString().padLeft(2, '0')}';

  /// Does the ISO instant fall on the salon calendar day named by [day]'s
  /// y/m/d fields (in the salon's timezone)?
  static bool _sameSalonCalendarDay(String? iso, DateTime day, String? tzName) {
    final t = iso == null ? null : DateTime.tryParse(iso);
    if (t == null) return false;
    final wall = salonWallClock(t, tzName);
    return wall.year == day.year &&
        wall.month == day.month &&
        wall.day == day.day;
  }
}
