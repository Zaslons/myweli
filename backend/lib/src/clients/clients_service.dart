import 'dart:math';

import '../access/capabilities.dart';
import '../access/membership_service.dart';
import '../appointments/appointment_repository.dart';
import '../auth/auth_repository.dart';
import '../auth/demo_client_seam.dart';
import '../auth/provider_auth_repository.dart';
import '../salon_time.dart';
import '../validators.dart';
import 'clients_repository.dart';
import 'provider_audit_log.dart';

typedef ClientsResult = ({bool ok, String? error, Map<String, dynamic>? data});

/// How long after the appointment its salon may still read the client's number
/// on the booking (decision 317 — docs/design/client-phone-for-salon.md §3.3):
/// long enough to send a deposit back, or to call someone who did not come.
/// `/politique-confidentialite` says it in days; `legal.test.tsx` reads this
/// constant.
const Duration kClientContactWindow = Duration(days: 30);

/// The salon client base (module `clients` C1 — docs/design/clients-c1.md).
///
/// Ownership: every entry point requires the `clients.view` capability
/// inside [providerId] via the membership layer (threat T45; deny by default).
/// The capability gate is named `clients.view` from day one — until the
/// `access` module ships memberships, "has the capability" == "owns the
/// salon", exactly like every other pro surface.
///
/// Reads of the base are AUDITED (T46/T39): `clients.list` and `clients.view`
/// rows in the provider audit log. So is each read of an app client's number
/// on a booking (`appointments.contact`, T89).
///
/// Stats are computed salon-scoped aggregates over appointments — a client's
/// bookings resolve by `userId`, plus (for guests) by `clientPhone` on
/// manual bookings (`userId == 'manual'`).
class ClientsService {
  ClientsService(
    this._providerAuth,
    this._members,
    this._users,
    this._clients,
    this._appointments,
    this._audit,
  );

  final ProviderAuthRepository _providerAuth;
  final MembershipService _members;
  final AuthRepository _users;
  final ClientsRepository _clients;
  final AppointmentRepository _appointments;
  final ProviderAuditLogRepository _audit;

  static const presetTags = ['VIP', 'Fidèle', 'À risque'];
  static const maxTags = 10;
  static const maxTagLength = 24;
  static const maxNoteLength = 500;

  final _random = Random();
  String _newId(String prefix) =>
      '${prefix}_${DateTime.now().microsecondsSinceEpoch}_'
      '${_random.nextInt(1 << 32)}';

  /// Tenant authz (module `access` R1): the caller must hold `clients.view`
  /// inside [providerId]. Null → forbidden.
  Future<Object?> _authorized(String accountId, String providerId) async {
    final allowed = await _members.can(accountId, providerId, Cap.clientsView);
    return allowed ? accountId : null;
  }

  // ---- List ----------------------------------------------------------------

  Future<ClientsResult> list(
    String accountId,
    String providerId, {
    String? query,
    String? tag,
    int page = 1,
    int pageSize = 20,
  }) async {
    if (await _authorized(accountId, providerId) == null) {
      return (ok: false, error: 'forbidden', data: null);
    }
    final effectivePage = max(1, page);
    final effectiveSize = pageSize.clamp(1, 50);
    final r = await _clients.list(
      providerId,
      query: query,
      tag: tag,
      page: effectivePage,
      pageSize: effectiveSize,
    );

    final stats = await _statsByClient(providerId, r.items);
    final items = [
      for (final c in r.items)
        {
          ..._shape(c),
          'visits': stats[c['id']]?.visits ?? 0,
          'noShows': stats[c['id']]?.noShows ?? 0,
        },
    ];

    await _audit.log(
      providerId: providerId,
      actorAccountId: accountId,
      action: 'clients.list',
      meta: {
        if (query != null && query.isNotEmpty) 'query': query,
        if (tag != null && tag.isNotEmpty) 'tag': tag,
        'page': effectivePage,
      },
    );

    return (
      ok: true,
      error: null,
      data: {
        'items': items,
        'page': effectivePage,
        'pageSize': effectiveSize,
        'total': r.total,
        if (effectivePage == 1)
          'availableTags': {
            ...presetTags,
            ...await _clients.tagsFor(providerId),
          }.toList(),
      },
    );
  }

  // ---- Card ----------------------------------------------------------------

  Future<ClientsResult> card(
    String accountId,
    String providerId,
    String clientId,
  ) async {
    if (await _authorized(accountId, providerId) == null) {
      return (ok: false, error: 'forbidden', data: null);
    }
    final client = await _clients.byId(providerId, clientId);
    if (client == null) return (ok: false, error: 'not_found', data: null);
    return (
      ok: true,
      error: null,
      data: await _readCard(accountId, providerId, client),
    );
  }

  /// The card as `GET` returns it — and, like every card read, audited
  /// (`clients.view`, T46): `PATCH` answers with it too.
  Future<Map<String, dynamic>> _readCard(
    String accountId,
    String providerId,
    Map<String, dynamic> client,
  ) async {
    final clientId = client['id'] as String;
    final visits = await _visitsOf(providerId, client);
    var completed = 0;
    var noShows = 0;
    var cancellations = 0;
    num spent = 0;
    Map<String, dynamic>? upcoming;
    final now = DateTime.now().toUtc();
    for (final a in visits) {
      switch (a['status']) {
        case 'completed':
          completed++;
          spent += (a['totalPrice'] as num?) ?? 0;
        case 'noShow':
          noShows++;
        case 'cancelled':
          cancellations++;
        case 'pending' || 'confirmed':
          final at = DateTime.tryParse(a['appointmentDate'] as String? ?? '');
          if (at != null && at.toUtc().isAfter(now)) {
            // visits are newest-first → keep the SOONEST future one.
            upcoming = a;
          }
      }
    }

    final notes = await _clients.notesFor(clientId);

    await _audit.log(
      providerId: providerId,
      actorAccountId: accountId,
      action: 'clients.view',
      targetId: clientId,
    );

    return {
      ..._shape(client),
      // Exactly the cards whose number [updateClient] takes: no account
      // (`client_linked`) AND a number (`client_anonymized`). The clients
      // offer « Modifier » only on `true`, and read an absent field — an
      // older server, whose PATCH refuses `{phone}` — as false
      // (docs/design/phone-leftovers.md §8/§11).
      'phoneEditable': client['userId'] == null && client['phone'] != null,
      'stats': {
        'visits': completed,
        'spentFcfa': spent,
        'noShows': noShows,
        'cancellations': cancellations,
      },
      if (upcoming != null) 'upcoming': upcoming,
      'notes': [for (final n in notes) await _shapeNote(n)],
    };
  }

  Future<ClientsResult> visits(
    String accountId,
    String providerId,
    String clientId, {
    int page = 1,
    int pageSize = 20,
  }) async {
    if (await _authorized(accountId, providerId) == null) {
      return (ok: false, error: 'forbidden', data: null);
    }
    final client = await _clients.byId(providerId, clientId);
    if (client == null) return (ok: false, error: 'not_found', data: null);

    final all = await _visitsOf(providerId, client);
    final effectivePage = max(1, page);
    final effectiveSize = pageSize.clamp(1, 50);
    final start = (effectivePage - 1) * effectiveSize;
    final items = start >= all.length
        ? <Map<String, dynamic>>[]
        : all.sublist(start, min(start + effectiveSize, all.length));
    return (
      ok: true,
      error: null,
      data: {
        'items': items,
        'page': effectivePage,
        'pageSize': effectiveSize,
        'total': all.length,
      },
    );
  }

  // ---- Manual add (docs/modules/clients.md §11.4: phone REQUIRED) ----------

  Future<ClientsResult> addClient(
    String accountId,
    String providerId, {
    required String name,
    required String phone,
    String? note,
  }) async {
    if (await _authorized(accountId, providerId) == null) {
      return (ok: false, error: 'forbidden', data: null);
    }
    final existing = await _clients.byPhone(providerId, phone);
    if (existing != null) {
      return (
        ok: false,
        error: 'client_exists',
        data: {'clientId': existing['id']},
      );
    }
    final client = await _clients.create({
      'id': _newId('client'),
      'providerId': providerId,
      'userId': null,
      'displayName': name,
      'phone': phone,
      'tags': const <String>[],
      'lastVisitAt': null,
      'createdAt': DateTime.now().toUtc().toIso8601String(),
    });
    if (note != null && note.trim().isNotEmpty) {
      await _addNoteRow(client['id'] as String, accountId, note.trim());
    }
    return (ok: true, error: null, data: _shape(client));
  }

  // ---- Tags ------------------------------------------------------------------

  Future<ClientsResult> updateTags(
    String accountId,
    String providerId,
    String clientId,
    List<String> tags,
  ) async {
    if (await _authorized(accountId, providerId) == null) {
      return (ok: false, error: 'forbidden', data: null);
    }
    final cleaned = _cleanTags(tags);
    if (cleaned == null) return (ok: false, error: 'invalid_tags', data: null);
    final updated = await _clients.updateTags(providerId, clientId, cleaned);
    if (updated == null) return (ok: false, error: 'not_found', data: null);
    return (ok: true, error: null, data: _shape(updated));
  }

  /// Trimmed, de-duplicated; null when one is empty or too long, or when
  /// there are too many.
  static List<String>? _cleanTags(List<String> tags) {
    final cleaned = <String>[];
    for (final raw in tags) {
      final t = raw.trim();
      if (t.isEmpty || t.length > maxTagLength) return null;
      if (!cleaned.contains(t)) cleaned.add(t);
    }
    return cleaned.length > maxTags ? null : cleaned;
  }

  // ---- Edit the card: number and/or tags (PATCH) ---------------------------

  /// `PATCH …/clients/{clientId}` — [phone] and/or [tags]; the caller sends
  /// at least one. Everything is checked before anything is written, so a
  /// refusal changes nothing. Answers with the card, as `GET` does.
  ///
  /// The number (docs/design/phone-leftovers.md §8, decided 2026-10-15):
  /// - a card linked to an account keeps the account's number →
  ///   `client_linked` (whatever was sent — it is not even read);
  /// - not a valid number, empty included → `invalid_phone` (a guest card
  ///   exists only by its number — [addClient] requires one);
  /// - the card's own number → nothing to do;
  /// - another card of this salon has it → `client_exists` + its `clientId`
  ///   (the [addClient] shape; no merge), a race lost to it included;
  /// - else the history follows the number: the card and this salon's
  ///   manual bookings move together ([ClientsRepository.changeGuestPhone]),
  ///   audited `client.phone_changed` with ids only — never a number (PII).
  Future<ClientsResult> updateClient(
    String accountId,
    String providerId,
    String clientId, {
    String? phone,
    List<String>? tags,
  }) async {
    if (await _authorized(accountId, providerId) == null) {
      return (ok: false, error: 'forbidden', data: null);
    }
    final cleanedTags = tags == null ? null : _cleanTags(tags);
    if (tags != null && cleanedTags == null) {
      return (ok: false, error: 'invalid_tags', data: null);
    }
    final client = await _clients.byId(providerId, clientId);
    if (client == null) return (ok: false, error: 'not_found', data: null);

    if (phone != null) {
      if (client['userId'] != null) {
        return (ok: false, error: 'client_linked', data: null);
      }
      // Neither an account nor a number: an erased account's card (T48 —
      // `anonymizeUser` clears both). A guest card is created WITH a number
      // and keeps one, so this is the only such card. Attaching a number would
      // re-identify the erased person's tags and notes: refused.
      if (client['phone'] == null) {
        return (ok: false, error: 'client_anonymized', data: null);
      }
      final next = phone.trim();
      if (!isValidPhoneNumber(next)) {
        return (ok: false, error: 'invalid_phone', data: null);
      }
      if (next != client['phone']) {
        final change = await _clients.changeGuestPhone(
          providerId,
          clientId,
          next,
        );
        switch (change.outcome) {
          case GuestPhoneOutcome.notFound:
            return (ok: false, error: 'not_found', data: null);
          case GuestPhoneOutcome.linked:
            return (ok: false, error: 'client_linked', data: null);
          case GuestPhoneOutcome.taken:
            return (
              ok: false,
              error: 'client_exists',
              data: {'clientId': ?change.takenBy},
            );
          case GuestPhoneOutcome.changed:
            await _audit.log(
              providerId: providerId,
              actorAccountId: accountId,
              action: 'client.phone_changed',
              targetId: clientId,
            );
          case GuestPhoneOutcome.unchanged:
            break;
        }
      }
    }

    if (cleanedTags != null) {
      final updated = await _clients.updateTags(
        providerId,
        clientId,
        cleanedTags,
      );
      if (updated == null) return (ok: false, error: 'not_found', data: null);
    }

    final fresh = await _clients.byId(providerId, clientId);
    if (fresh == null) return (ok: false, error: 'not_found', data: null);
    return (
      ok: true,
      error: null,
      data: await _readCard(accountId, providerId, fresh),
    );
  }

  // ---- Notes -----------------------------------------------------------------

  Future<ClientsResult> addNote(
    String accountId,
    String providerId,
    String clientId,
    String body,
  ) async {
    if (await _authorized(accountId, providerId) == null) {
      return (ok: false, error: 'forbidden', data: null);
    }
    final client = await _clients.byId(providerId, clientId);
    if (client == null) return (ok: false, error: 'not_found', data: null);
    final trimmed = body.trim();
    if (trimmed.isEmpty || trimmed.length > maxNoteLength) {
      return (ok: false, error: 'note_too_long', data: null);
    }
    final note = await _addNoteRow(clientId, accountId, trimmed);
    return (ok: true, error: null, data: await _shapeNote(note));
  }

  Future<ClientsResult> deleteNote(
    String accountId,
    String providerId,
    String clientId,
    String noteId,
  ) async {
    if (await _authorized(accountId, providerId) == null) {
      return (ok: false, error: 'forbidden', data: null);
    }
    final client = await _clients.byId(providerId, clientId);
    if (client == null) return (ok: false, error: 'not_found', data: null);
    final note = await _clients.noteById(clientId, noteId);
    if (note == null) return (ok: false, error: 'not_found', data: null);
    // Author or owner. Today every caller that reaches here manages the salon
    // (== owner); the author check becomes meaningful with `access` members.
    await _clients.deleteNote(clientId, noteId);
    return (ok: true, error: null, data: null);
  }

  // ---- Privacy (threat T48) --------------------------------------------------

  /// Deleted-account anonymization across every salon (called from
  /// `DELETE /me` right after the account deletion).
  Future<void> anonymizeUser(String userId) => _clients.anonymizeUser(userId);

  // ---- Derived upkeep (bookings build the base) -----------------------------

  /// Booking created → make sure the client row exists ("derived, not
  /// entered"). Platform users key by `userId`; manual bookings by
  /// `clientPhone` (no phone → no row, journal-only guest). Never throws into
  /// the booking flow.
  Future<void> recordBooking(Map<String, dynamic> appointment) async {
    try {
      final providerId = appointment['providerId'] as String?;
      if (providerId == null) return;
      final userId = appointment['userId'] as String?;
      if (userId != null && userId != 'manual') {
        if (await _clients.byUserId(providerId, userId) != null) return;
        final user = await _users.userById(userId);
        // A linked client's phone is stored only when VERIFIED (T49 bar), and
        // only if no guest row already holds it (that merge is C3's job —
        // colliding here would break the (provider, phone) uniqueness).
        final verifiedPhone = (user?.phoneVerified ?? false)
            ? user?.phoneNumber
            : null;
        final phoneFree =
            verifiedPhone == null ||
            await _clients.byPhone(providerId, verifiedPhone) == null;
        await _clients.create({
          'id': _newId('client'),
          'providerId': providerId,
          'userId': userId,
          // The card keeps the name of the first booking for good: the
          // store-review account's is its own, whatever its holder typed
          // (docs/design/client-review-account.md §5.3).
          'displayName': userId == kDemoClientId
              ? kDemoClientName
              : user?.name ?? 'Client',
          'phone': phoneFree ? verifiedPhone : null,
          'tags': const <String>[],
          'lastVisitAt': null,
          'createdAt': DateTime.now().toUtc().toIso8601String(),
        });
        return;
      }
      final phone = appointment['clientPhone'] as String?;
      if (phone == null || phone.isEmpty) return;
      if (await _clients.byPhone(providerId, phone) != null) return;
      await _clients.create({
        'id': _newId('client'),
        'providerId': providerId,
        'userId': null,
        'displayName': (appointment['clientName'] as String?) ?? 'Client',
        'phone': phone,
        'tags': const <String>[],
        'lastVisitAt': null,
        'createdAt': DateTime.now().toUtc().toIso8601String(),
      });
    } catch (_) {
      /* best-effort — never break booking */
    }
  }

  /// Completed visit → bump the client's `lastVisitAt` (list sort).
  Future<void> recordCompletion(Map<String, dynamic> appointment) async {
    try {
      final providerId = appointment['providerId'] as String?;
      final at = DateTime.tryParse(
        appointment['appointmentDate'] as String? ?? '',
      );
      if (providerId == null || at == null) return;
      final client = await _resolveClient(providerId, appointment);
      if (client == null) return;
      await _clients.touchLastVisit(providerId, client['id'] as String, at);
    } catch (_) {
      /* best-effort */
    }
  }

  /// Clients §11.2 / T39·T40 (team access R4a): an OWN-SCOPE journal
  /// exposes `clientPhone` only on SAME-DAY bookings — a Collaborateur can
  /// call today's client, not walk out with contact data for the future.
  /// « Today » is the SALON's calendar day (multi-pays MP1 — salon_time.dart).
  /// `salonClientId`/`clientNoShowCount` stay (ids and counters, not contact
  /// data); the client card itself sits behind audited `clients.view`.
  ///
  /// **`clientContact` masks with them** (decision 297): the number an app
  /// client gave is the same contact data as the one a salon typed.
  ///
  /// **A13: `clientDisplayName` masks with the phone.** Before A13 the pro app
  /// rendered the literal « Client » for every app-originated booking, so there
  /// was no name here to mask; now there is. A name is contact data of a
  /// different kind but the same purpose — an own-scope Collaborateur who can
  /// browse days they do not work would otherwise reconstruct the salon's
  /// client list one date at a time, which is T39's scraping risk reached
  /// through T40's door. The booking, its time and the counters still show, so
  /// the schedule stays legible.
  static List<Map<String, dynamic>> maskContactsOffDay(
    List<Map<String, dynamic>> appointments, {
    DateTime? now,
    String? tzName,
  }) {
    final ref = (now ?? DateTime.now()).toUtc();
    return [
      for (final a in appointments)
        () {
          final t = DateTime.tryParse(a['appointmentDate'] as String? ?? '');
          final sameDay = t != null && sameSalonDay(t, ref, tzName);
          if (sameDay) return a;
          return {...a}
            ..remove('clientPhone')
            ..remove('clientContact')
            ..remove('clientDisplayName');
        }(),
    ];
  }

  /// The number the client who booked [appointment] gave on their account, for
  /// its salon to reach them (decision 297 — docs/design/client-phone-for-salon.md
  /// §3.2). Null when there is none to give: the salon entered the booking
  /// itself, the account is gone or has no number, or the appointment is more
  /// than [kClientContactWindow] old.
  ///
  /// **Read from the account each time, never copied.** It follows the client's
  /// edits and goes with the account, with nothing to erase. Above all it never
  /// becomes `clientPhone`, nor a card's `phone`: both are KEYS (a guest's card,
  /// its history, its absences), and an unverified number there would let
  /// anyone claim a guest by typing their number (T49).
  ///
  /// Whether the reader may have it — their role, the day, the salon's state —
  /// is the caller's (`JournalService.booking`).
  Future<Map<String, dynamic>?> contactOf(
    Map<String, dynamic> appointment, {
    required DateTime now,
  }) async {
    final userId = appointment['userId'] as String?;
    if (userId == null || userId == 'manual') return null;
    final at = DateTime.tryParse(
      appointment['appointmentDate'] as String? ?? '',
    );
    if (at == null || now.isAfter(at.add(kClientContactWindow))) return null;
    // Never a number its holder typed: it could be anybody's.
    if (userId == kDemoClientId) {
      return {'phone': kDemoClientPhone, 'verified': false};
    }
    final user = await _users.userById(userId);
    final phone = user?.phoneNumber;
    if (user == null || phone == null || phone.isEmpty) return null;
    return {'phone': phone, 'verified': user.phoneVerified};
  }

  /// One salon member read one client's number on a booking (T89): who, and
  /// which booking — never the number. Awaited before the answer leaves, like
  /// the card's `clients.view` (T46): a read that cannot be recorded is not
  /// given.
  Future<void> recordContactRead(
    String accountId,
    Map<String, dynamic> appointment,
  ) => _audit.log(
    providerId: appointment['providerId'] as String,
    actorAccountId: accountId,
    action: 'appointments.contact',
    targetId: appointment['id'] as String,
  );

  /// Provider appointment payload enrichment: `salonClientId` +
  /// `clientNoShowCount` (the accept-screen badge — clients-c1.md §5).
  Future<List<Map<String, dynamic>>> enrichForProvider(
    String providerId,
    List<Map<String, dynamic>> appointments,
  ) async {
    if (appointments.isEmpty) return appointments;
    final all = await _appointments.listForProvider(providerId);
    final noShowsByUser = <String, int>{};
    final noShowsByPhone = <String, int>{};
    for (final a in all) {
      if (a['status'] != 'noShow') continue;
      final uid = a['userId'] as String?;
      if (uid != null && uid != 'manual') {
        noShowsByUser[uid] = (noShowsByUser[uid] ?? 0) + 1;
      } else if (a['clientPhone'] is String) {
        final p = a['clientPhone'] as String;
        noShowsByPhone[p] = (noShowsByPhone[p] ?? 0) + 1;
      }
    }
    return [
      for (final a in appointments)
        {
          ...a,
          ...await _identityOf(providerId, a),
          'clientNoShowCount': switch (a['userId']) {
            final String uid when uid != 'manual' => noShowsByUser[uid] ?? 0,
            _ => noShowsByPhone[a['clientPhone']] ?? 0,
          },
        },
    ];
  }

  /// The salon's view of who this booking is for (A13, §21 row 41).
  ///
  /// **`clientDisplayName` comes from `salon_clients`, deliberately, and not
  /// from a `users` join.** `booking_service.dart` writes `clientName: null`
  /// for every app-originated booking — that field means "the name the SALON
  /// typed", and `appointment_card.dart` gates its « Réservé par votre salon » badge
  /// on it — so the pro app fell back to the literal « Client » for every
  /// booking made through the consumer app. This is a second field, not a
  /// reinterpretation of the first.
  ///
  /// `salon_clients.display_name` is already the real name: `recordBooking`
  /// writes `user?.name ?? 'Client'` at booking time. And it is **already
  /// anonymised by erasure** — `UserErasureService` sets it to
  /// `anonymousClientLabel`, which is the same « Client » literal the app was
  /// showing anyway.
  ///
  /// **Three mechanisms, and the test found the third.** The `users` row is
  /// hard-deleted; this column is anonymised; and `anonymizeUser` also **nulls
  /// `salon_clients.user_id`**, so after erasure the booking cannot resolve to
  /// the client row at all — which is the one that actually fires, as
  /// `clients_test.dart` asserts by checking the field is ABSENT rather than
  /// anonymised. A `users` join would have had only the first.
  Future<Map<String, dynamic>> _identityOf(
    String providerId,
    Map<String, dynamic> appointment,
  ) async {
    final client = await _resolveClient(providerId, appointment);
    if (client == null) return const {};
    return {
      'salonClientId': client['id'],
      if (client['displayName'] is String)
        'clientDisplayName': client['displayName'],
    };
  }

  Future<Map<String, dynamic>?> _resolveClient(
    String providerId,
    Map<String, dynamic> appointment,
  ) async {
    final userId = appointment['userId'] as String?;
    if (userId != null && userId != 'manual') {
      return _clients.byUserId(providerId, userId);
    }
    final phone = appointment['clientPhone'] as String?;
    if (phone == null || phone.isEmpty) return null;
    return _clients.byPhone(providerId, phone);
  }

  // ---- Internals -------------------------------------------------------------

  /// A client's appointments at THIS salon (never cross-salon — T45), newest
  /// first: by `userId` for linked clients, plus by guest phone.
  Future<List<Map<String, dynamic>>> _visitsOf(
    String providerId,
    Map<String, dynamic> client,
  ) async {
    final all = await _appointments.listForProvider(providerId);
    final userId = client['userId'] as String?;
    final phone = client['phone'] as String?;
    return [
      for (final a in all)
        if ((userId != null && a['userId'] == userId) ||
            (phone != null &&
                a['userId'] == 'manual' &&
                a['clientPhone'] == phone))
          a,
    ];
  }

  Future<Map<String, ({int visits, int noShows})>> _statsByClient(
    String providerId,
    List<Map<String, dynamic>> clients,
  ) async {
    if (clients.isEmpty) return {};
    final all = await _appointments.listForProvider(providerId);
    final result = <String, ({int visits, int noShows})>{};
    for (final c in clients) {
      final userId = c['userId'] as String?;
      final phone = c['phone'] as String?;
      var visits = 0;
      var noShows = 0;
      for (final a in all) {
        final mine =
            (userId != null && a['userId'] == userId) ||
            (phone != null &&
                a['userId'] == 'manual' &&
                a['clientPhone'] == phone);
        if (!mine) continue;
        if (a['status'] == 'completed') visits++;
        if (a['status'] == 'noShow') noShows++;
      }
      result[c['id'] as String] = (visits: visits, noShows: noShows);
    }
    return result;
  }

  Future<Map<String, dynamic>> _addNoteRow(
    String clientId,
    String authorAccountId,
    String body,
  ) => _clients.addNote({
    'id': _newId('note'),
    'clientId': clientId,
    'authorAccountId': authorAccountId,
    'body': body,
    'createdAt': DateTime.now().toUtc().toIso8601String(),
  });

  Future<Map<String, dynamic>> _shapeNote(Map<String, dynamic> note) async {
    final author = await _providerAuth.accountById(
      note['authorAccountId'] as String,
    );
    return {
      'id': note['id'],
      'authorName': author?.name ?? author?.businessName ?? 'Équipe',
      'body': note['body'],
      'createdAt': note['createdAt'],
    };
  }

  /// Public DTO shape — internal linkage stays internal.
  Map<String, dynamic> _shape(Map<String, dynamic> client) => {
    'id': client['id'],
    'displayName': client['displayName'],
    'phone': client['phone'],
    'tags': client['tags'],
    'lastVisitAt': client['lastVisitAt'],
    'linked': client['userId'] != null,
    'createdAt': client['createdAt'],
  };
}
