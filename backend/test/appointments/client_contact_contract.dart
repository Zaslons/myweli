import 'dart:convert';

import 'package:myweli_backend/src/access/membership_repository.dart';
import 'package:myweli_backend/src/access/membership_service.dart';
import 'package:myweli_backend/src/appointments/appointment_repository.dart';
import 'package:myweli_backend/src/appointments/journal_service.dart';
import 'package:myweli_backend/src/auth/auth_repository.dart';
import 'package:myweli_backend/src/auth/provider_auth_repository.dart';
import 'package:myweli_backend/src/clients/clients_repository.dart';
import 'package:myweli_backend/src/clients/clients_service.dart';
import 'package:myweli_backend/src/clients/provider_audit_log.dart';
import 'package:myweli_backend/src/providers_repository.dart';
import 'package:test/test.dart';

/// Two salons, their teams and the clients who book them, on either store.
class ContactWorld {
  ContactWorld({
    required this.users,
    required this.providerAuth,
    required this.memberships,
    required this.providers,
    required this.appts,
    required this.cards,
    required this.audit,
    required this.setTimezone,
  }) {
    members = MembershipService(memberships, providerAuth);
    clients = ClientsService(providerAuth, members, users, cards, appts, audit);
    journal = JournalService(
      members,
      providers,
      appts,
      clients,
      clock: () => now,
    );
  }

  final AuthRepository users;
  final ProviderAuthRepository providerAuth;
  final MembershipRepository memberships;
  final ProvidersRepository providers;
  final AppointmentRepository appts;
  final ClientsRepository cards;
  final ProviderAuditLogRepository audit;

  /// Moves a salon to another market's clock. The product has no such act: a
  /// salon's zone comes from its area (T57), and these salons are in Abidjan.
  final Future<void> Function(String providerId, String tzName) setTimezone;
  late final MembershipService members;
  late final ClientsService clients;
  late final JournalService journal;

  /// The instant every read below is made at.
  DateTime now = DateTime.utc(2030, 6, 12, 10);

  final _run = DateTime.now().microsecondsSinceEpoch;
  var _seq = 0;

  /// An account with [phone] given by its owner, unproven — as every number is
  /// given while SMS is off.
  Future<AuthUser> client({String? phone, String name = 'Awa'}) async {
    final email = 'client${_seq++}-$_run@myweli.test';
    final code = (await users.requestEmailOtp(email)).devCode!;
    final made = (await users.verifyEmailOtp(email, code)).user!;
    return (await users.updateUser(made.id, name: name, phone: phone))!;
  }

  /// An account whose [phone] was proven by a code.
  Future<AuthUser> verifiedClient(String phone) async {
    final code = (await users.requestOtp(phone)).devCode!;
    return (await users.verifyOtp(phone, code)).user!;
  }

  Future<String> owner(String providerId) async {
    final n = _seq++;
    final r = await providerAuth.register(
      email: 'owner$n-$_run@myweli.test',
      authProvider: 'google',
      googleSub: 'owner-sub-$n-$_run',
      phoneNumber: '+22505000${(10000 + n).toString()}',
      businessName: 'Salon',
      businessType: 'salon',
      providerId: providerId,
    );
    return r.provider!.id;
  }

  /// An active member of [providerId]; [accountId] adds a second salon to an
  /// account that exists already.
  Future<({String accountId, String rowId})> member(
    String role, {
    String providerId = 'provider1',
    String? artistId,
    String? accountId,
  }) async {
    final email = 'member${_seq++}-$_run@myweli.test';
    var account = accountId;
    if (account == null) {
      final code = (await providerAuth.requestEmailOtp(email)).devCode;
      account = (await providerAuth.createMemberAccount(
        email: email,
        authProvider: 'email',
        emailCode: code,
      )).provider!.id;
    }
    final row = await memberships.invite(
      providerId: providerId,
      email: email,
      role: role,
      artistId: artistId,
      expiresAt: DateTime.now().add(const Duration(days: 7)),
    );
    await memberships.activate(row!.id, account);
    return (accountId: account, rowId: row.id);
  }

  Future<void> booking(
    String id, {
    required String userId,
    DateTime? at,
    String status = 'confirmed',
    String providerId = 'provider1',
    String? artistId,
    String? clientName,
    String? clientPhone,
    String? notes,
    DateTime? createdAt,
  }) async {
    final row = {
      'id': id,
      'userId': userId,
      'providerId': providerId,
      'serviceIds': ['service1'],
      'artistId': artistId,
      'appointmentDate': (at ?? now).toUtc().toIso8601String(),
      'durationMinutes': 30,
      'status': status,
      'totalPrice': 15000,
      'depositAmount': 0,
      'balanceDue': 15000,
      'cancellationWindowHours': 24,
      'currency': 'XOF',
      'clientName': clientName,
      'clientPhone': clientPhone,
      'notes': notes,
      'depositScreenshotUrl': null,
      'createdAt': (createdAt ?? DateTime.utc(2030)).toIso8601String(),
    };
    expect(await appts.create(row), isNotNull, reason: 'the scenario: $id');
    await clients.recordBooking(row);
  }

  /// What the salon reads, or fails the test.
  Future<Map<String, dynamic>> read(String accountId, String id) async {
    final r = await journal.booking(accountId, id);
    expect(r.error, isNull, reason: 'booking $id');
    return r.data!;
  }

  Future<String?> refusal(String accountId, String id) async {
    final r = await journal.booking(accountId, id);
    expect(r.data, isNull, reason: 'a refusal carries nothing');
    return r.error;
  }

  Future<List<Map<String, dynamic>>> contactReads(String providerId) async => [
    for (final e in await audit.entriesFor(providerId))
      if (e['action'] == 'appointments.contact') e,
  ];
}

/// The number of the client who booked, on the booking its salon opens
/// (decision 297 — docs/design/client-phone-for-salon.md §3, §10). Run on both
/// stores: the number is a read of `users`, its trace a write to
/// `provider_audit_log`.
void clientContactContract(Future<ContactWorld> Function() make) {
  late ContactWorld w;
  late String owner;

  const numberA = '+2250700000101';
  const numberB = '+2250700000202';

  Map<String, dynamic> unproven(String phone) => {
    'phone': phone,
    'verified': false,
  };

  setUp(() async {
    w = await make();
    owner = await w.owner('provider1');
  });

  test(
    'a salon reads its client’s number, and whether it was proven',
    () async {
      final given = await w.client(phone: numberA);
      final proven = await w.verifiedClient(numberB);
      await w.booking('given', userId: given.id);
      await w.booking(
        'proven',
        userId: proven.id,
        at: w.now.add(const Duration(hours: 1)),
      );

      expect(
        (await w.read(owner, 'given'))['clientContact'],
        unproven(numberA),
      );
      expect((await w.read(owner, 'proven'))['clientContact'], {
        'phone': numberB,
        'verified': true,
      });
    },
  );

  test(
    'each booking carries ITS client’s number, two alike included',
    () async {
      final numbers = {
        'b0': '+2250700000110',
        'b1': '+2250700000111',
        'b2': '+2250700000112',
        'b3': '+2250700000112', // the same one, given by another account
        'b4': '+2250700000114',
      };
      var hour = 0;
      for (final e in numbers.entries) {
        final c = await w.client(phone: e.value, name: 'Client ${e.key}');
        await w.booking(
          e.key,
          userId: c.id,
          at: w.now.add(Duration(hours: hour++)),
        );
      }
      for (final e in numbers.entries) {
        final row = await w.read(owner, e.key);
        expect(row['clientContact'], unproven(e.value), reason: e.key);
        expect(row['clientDisplayName'], 'Client ${e.key}', reason: e.key);
      }
    },
  );

  // T49: `clientPhone` and a card's `phone` are keys. An unproven number in
  // either would hand a guest's history to whoever typed their number.
  test('an unproven number claims no guest: not their card, not their history, '
      'not their absences', () async {
    await w.booking(
      'guest',
      userId: 'manual',
      clientName: 'Koffi',
      clientPhone: numberA,
      status: 'noShow',
      at: w.now.subtract(const Duration(days: 3)),
    );
    final someone = await w.client(phone: numberA);
    await w.booking('theirs', userId: someone.id);

    final row = await w.read(owner, 'theirs');
    expect(row['clientContact'], unproven(numberA), reason: 'the scenario');
    expect(row['clientPhone'], isNull);
    expect(row['clientNoShowCount'], 0, reason: 'the guest’s absence');

    final guest = (await w.cards.byPhone('provider1', numberA))!;
    expect(guest['displayName'], 'Koffi');
    expect(guest['userId'], isNull);
    expect(row['salonClientId'], isNot(guest['id']));
    final card = (await w.cards.byUserId('provider1', someone.id))!;
    expect(card['phone'], isNull, reason: 'their own card holds no number');
    expect((await w.appts.byId('theirs'))!['clientPhone'], isNull);
    final visits = await w.clients.visits(
      owner,
      'provider1',
      guest['id'] as String,
    );
    expect(
      [for (final v in visits.data!['items'] as List) (v as Map)['id']],
      ['guest'],
    );
  });

  test('the window: from the booking to 30 days after the appointment, '
      'included', () async {
    final c = await w.client(phone: numberA);
    final at = w.now;
    await w.booking('b', userId: c.id, at: at);
    const day = Duration(days: 1);
    for (final (instant, sent) in [
      (at.subtract(day * 300), true),
      (at.subtract(day), true),
      (at, true),
      (at.add(day * 30), true),
      (at.add(day * 30 + const Duration(seconds: 1)), false),
      (at.add(day * 31), false),
    ]) {
      w.now = instant;
      final row = await w.read(owner, 'b');
      expect(row.containsKey('clientContact'), sent, reason: '$instant');
      expect(row['clientDisplayName'], 'Awa', reason: 'the booking stays');
    }
  });

  test('whatever the booking’s status: a cancelled one is the deposit to send '
      'back, an absent client the one to call', () async {
    final c = await w.client(phone: numberA);
    var i = 0;
    for (final status in [
      'pending',
      'confirmed',
      'cancelled',
      'completed',
      'noShow',
    ]) {
      await w.booking(
        status,
        userId: c.id,
        status: status,
        at: w.now.subtract(Duration(days: 1, hours: i++)),
      );
      expect(
        (await w.read(owner, status))['clientContact'],
        unproven(numberA),
        reason: status,
      );
    }
  });

  test('the window follows the appointment, not when it was booked', () async {
    final c = await w.client(phone: numberA);
    await w.booking(
      'old',
      userId: c.id,
      at: w.now.subtract(const Duration(days: 40)),
      createdAt: w.now.subtract(const Duration(days: 1)),
    );
    expect(
      (await w.read(owner, 'old')).containsKey('clientContact'),
      isFalse,
      reason: 'booked yesterday, for 40 days ago',
    );

    await w.appts.update('old', {
      'appointmentDate': w.now.add(const Duration(days: 1)).toIso8601String(),
    });
    expect((await w.read(owner, 'old'))['clientContact'], unproven(numberA));
  });

  test('the whole-journal roles read any booking of the salon', () async {
    final c = await w.client(phone: numberA);
    await w.booking(
      'b',
      userId: c.id,
      artistId: 'artist2',
      at: w.now.add(const Duration(days: 5)),
    );
    for (final role in ['manager', 'reception']) {
      final m = await w.member(role);
      expect(
        (await w.read(m.accountId, 'b'))['clientContact'],
        unproven(numberA),
        reason: role,
      );
    }
  });

  test('a Collaborateur: today’s own client only (T40)', () async {
    final c = await w.client(phone: numberA);
    final staff = (await w.member('staff', artistId: 'artist1')).accountId;
    Future<void> own(String id, DateTime at) =>
        w.booking(id, userId: c.id, artistId: 'artist1', at: at);
    // 23:30 and 00:30 around the salon's day (Abidjan = UTC).
    await own('today-late', DateTime.utc(2030, 6, 12, 23, 30));
    await own('tomorrow', DateTime.utc(2030, 6, 13, 0, 30));
    await own('yesterday', DateTime.utc(2030, 6, 11, 23, 30));
    await w.booking(
      'colleague',
      userId: c.id,
      artistId: 'artist2',
      at: DateTime.utc(2030, 6, 12, 14),
    );
    await w.booking('nobody', userId: c.id, at: DateTime.utc(2030, 6, 12, 16));

    final today = await w.read(staff, 'today-late');
    expect(today['clientContact'], unproven(numberA));
    expect(today['clientDisplayName'], 'Awa');
    for (final id in ['tomorrow', 'yesterday']) {
      final row = await w.read(staff, id);
      expect(row['id'], id, reason: 'the booking itself opens');
      for (final key in ['clientContact', 'clientPhone', 'clientDisplayName']) {
        expect(row.containsKey(key), isFalse, reason: '$id: $key');
      }
    }
    expect(await w.refusal(staff, 'colleague'), 'forbidden');
    expect(await w.refusal(staff, 'nobody'), 'forbidden');
    expect(
      await w.contactReads('provider1'),
      hasLength(1),
      reason: 'only what was given is recorded',
    );
  });

  // docs/design/salon-sees-booking-note.md §4: MyWeli Pro and its website show
  // what these two reads send. A Collaborateur prepares before the day, so the
  // off-day mask leaves the note where it takes the name.
  test('the note a client wrote: read by its salon, and by a Collaborateur on '
      'their own bookings, any day, until the client is erased', () async {
    const note = 'Allergie à l’ammoniaque';
    final c = await w.client(phone: numberA);
    final staff = (await w.member('staff', artistId: 'artist1')).accountId;
    final tomorrow = w.now.add(const Duration(days: 1));
    await w.booking(
      'own',
      userId: c.id,
      artistId: 'artist1',
      at: tomorrow,
      notes: note,
    );
    await w.booking(
      'colleague',
      userId: c.id,
      artistId: 'artist2',
      at: tomorrow.add(const Duration(hours: 1)),
      notes: 'For the colleague',
    );
    Future<List<Object?>> day(String account) async {
      final r = await w.journal.dayFor(account, 'provider1', tomorrow);
      expect(r.error, isNull);
      return [
        for (final a
            in (r.data!['appointments'] as List).cast<Map<String, dynamic>>())
          a['notes'],
      ];
    }

    expect((await w.read(owner, 'own'))['notes'], note);
    expect(await day(owner), [note, 'For the colleague']);

    final row = await w.read(staff, 'own');
    expect(row['notes'], note);
    expect(row.containsKey('clientDisplayName'), isFalse, reason: 'masked');
    expect(await day(staff), [note], reason: 'and no colleague’s');
    expect(await w.refusal(staff, 'colleague'), 'forbidden');

    await w.appts.anonymizeUser(c.id);
    expect((await w.read(owner, 'own'))['notes'], isNull);
    expect(await day(staff), [null]);
  });

  // Libreville is UTC+1: at 23:30 UTC its day has turned and Abidjan's has not.
  test('« today » is the SALON’s day, on its own clock', () async {
    final c = await w.client(phone: numberA);
    final staff = (await w.member('staff', artistId: 'artist1')).accountId;
    Future<void> own(String id, DateTime at) =>
        w.booking(id, userId: c.id, artistId: 'artist1', at: at);
    await own('the-day-before', DateTime.utc(2030, 6, 12, 16));
    await own('the-day', DateTime.utc(2030, 6, 13, 16));
    w.now = DateTime.utc(2030, 6, 12, 23, 30);
    Future<Set<String>> reachable() async => {
      for (final id in ['the-day-before', 'the-day'])
        if ((await w.read(staff, id)).containsKey('clientContact')) id,
    };
    expect(await reachable(), {'the-day-before'}, reason: 'Abidjan: the 12th');
    await w.setTimezone('provider1', 'Africa/Libreville');
    try {
      expect(await reachable(), {'the-day'}, reason: 'Libreville: the 13th');
    } finally {
      await w.setTimezone('provider1', 'Africa/Abidjan');
    }
  });

  test('a Collaborateur linked to no artist reads nothing', () async {
    final c = await w.client(phone: numberA);
    final staff = (await w.member('staff')).accountId;
    await w.booking('nobody', userId: c.id);
    expect(await w.refusal(staff, 'nobody'), 'forbidden');
  });

  test(
    'another salon’s team, a revoked member: 403; an unknown id: 404',
    () async {
      final c = await w.client(phone: numberA);
      await w.booking('b', userId: c.id);
      expect(await w.refusal(await w.owner('provider2'), 'b'), 'forbidden');

      final m = await w.member('manager');
      expect(
        (await w.read(m.accountId, 'b'))['id'],
        'b',
        reason: 'the scenario',
      );
      await w.memberships.revoke(m.rowId);
      expect(await w.refusal(m.accountId, 'b'), 'forbidden');

      expect(await w.refusal(owner, 'nope'), 'not_found');
      expect(
        await w.contactReads('provider1'),
        hasLength(1),
        reason: 'a refusal reads no number',
      );
    },
  );

  // A booking opened from another salon's notification. The caller's own
  // salon, or their first membership, must not decide.
  test('the scope is the BOOKING’s salon: one account, two salons, two '
      'roles', () async {
    final c = await w.client(phone: numberA);
    // Owner of provider1; a Collaborateur (artist9) at provider2.
    await w.member(
      'staff',
      providerId: 'provider2',
      artistId: 'artist9',
      accountId: owner,
    );
    await w.booking(
      'mine-there',
      userId: c.id,
      providerId: 'provider2',
      artistId: 'artist9',
    );
    await w.booking(
      'theirs-there',
      userId: c.id,
      providerId: 'provider2',
      artistId: 'artist8',
      at: w.now.add(const Duration(hours: 2)),
    );
    expect(
      (await w.read(owner, 'mine-there'))['clientContact'],
      unproven(numberA),
    );
    expect(await w.refusal(owner, 'theirs-there'), 'forbidden');
    // The salon open on the screen narrows, and is never what grants.
    for (final (open, error) in [
      ('provider1', 'forbidden'),
      ('provider2', null),
      ('', null),
    ]) {
      final r = await w.journal.booking(owner, 'mine-there', salonId: open);
      expect(r.error, error, reason: 'open: « $open »');
    }
    final outsider = await w.owner('provider1');
    expect(
      (await w.journal.booking(
        outsider,
        'mine-there',
        salonId: 'provider2',
      )).error,
      'forbidden',
    );
    expect(await w.contactReads('provider2'), hasLength(3));
    expect(await w.contactReads('provider1'), isEmpty);
  });

  test(
    'a salon MyWeli suspended opens its booking, without the number',
    () async {
      final c = await w.client(phone: numberA);
      await w.booking('b', userId: c.id);
      await w.providers.setStatus('provider1', 'suspended');
      try {
        final row = await w.read(owner, 'b');
        expect(row['clientDisplayName'], 'Awa');
        expect(row.containsKey('clientContact'), isFalse);
        expect(await w.contactReads('provider1'), isEmpty);
      } finally {
        await w.providers.setStatus('provider1', 'active');
      }
      expect((await w.read(owner, 'b'))['clientContact'], unproven(numberA));
    },
  );

  test(
    'read live: the number follows the client, and goes with them',
    () async {
      final c = await w.client(phone: numberA);
      await w.booking('b', userId: c.id);
      expect((await w.read(owner, 'b'))['clientContact'], unproven(numberA));

      await w.users.updateUser(c.id, phone: numberB);
      expect((await w.read(owner, 'b'))['clientContact'], unproven(numberB));

      await w.users.updateUser(c.id, phone: '');
      expect((await w.read(owner, 'b')).containsKey('clientContact'), isFalse);

      await w.users.updateUser(c.id, phone: numberA);
      await w.users.deleteUser(c.id);
      expect((await w.read(owner, 'b')).containsKey('clientContact'), isFalse);
    },
  );

  test('nothing to give is an ABSENT key: no number, a walk-in', () async {
    final silent = await w.client();
    await w.booking('silent', userId: silent.id);
    await w.booking(
      'walk-in',
      userId: 'manual',
      clientName: 'Koffi',
      clientPhone: numberA,
      at: w.now.add(const Duration(hours: 1)),
    );
    expect(
      (await w.read(owner, 'silent')).containsKey('clientContact'),
      isFalse,
    );
    final walkIn = await w.read(owner, 'walk-in');
    expect(walkIn.containsKey('clientContact'), isFalse);
    expect(walkIn['clientPhone'], numberA, reason: 'the salon’s own, as today');
    expect(await w.contactReads('provider1'), isEmpty);
  });

  test('each number given is recorded: who, which booking, never the '
      'number', () async {
    final c = await w.client(phone: numberA);
    final manager = (await w.member('manager')).accountId;
    await w.booking('b1', userId: c.id);
    await w.booking(
      'b2',
      userId: c.id,
      at: w.now.add(const Duration(hours: 1)),
    );
    await w.read(owner, 'b1');
    await w.read(manager, 'b2');
    await w.read(manager, 'b2');

    final reads = await w.contactReads('provider1');
    expect(
      {for (final e in reads) '${e['actorAccountId']} ${e['targetId']}'},
      {'$owner b1', '$manager b2'},
    );
    expect(reads, hasLength(3), reason: 'one line per answer');
    final trail = jsonEncode(await w.audit.entriesFor('provider1'));
    expect(trail, isNot(contains(numberA.substring(4))));
  });
}
