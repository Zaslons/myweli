import 'dart:convert';

import 'package:myweli_backend/src/access/membership_repository.dart';
import 'package:myweli_backend/src/access/membership_service.dart';
import 'package:myweli_backend/src/access/salon_owner_contacts.dart';
import 'package:myweli_backend/src/admin/admin_provider_service.dart';
import 'package:myweli_backend/src/auth/provider_auth_repository.dart';
import 'package:myweli_backend/src/privacy/anonymized_identity.dart';
import 'package:myweli_backend/src/subscription/salon_subscription_repository.dart';
import 'package:myweli_backend/src/subscription/salon_subscription_service.dart';
import 'package:myweli_backend/src/validation/salon_validation_repository.dart';
import 'package:test/test.dart';

import 'admin_clients_world.dart';

/// A salon's page names its bookings' clients
/// (docs/design/admin-clients-page-erase.md §3.8, §8.1).
void main() {
  final now = DateTime.utc(2027, 3, 1, 10);
  late ClientsWorld w;

  /// Every store the bookings are read from counts into [calls].
  AdminProviderService service(
    List<String> calls, {
    ReadGauge? gauge,
    DateTime Function()? clock,
  }) {
    final accounts = InMemoryProviderAuthRepository(
      tokens: w.tokens,
      echoDevCode: true,
    );
    final members = InMemoryMembershipRepository();
    return AdminProviderService(
      CountedProviders(w.providers, calls, gauge),
      CountedAppointments(w.appointments, calls, gauge),
      w.audit,
      SalonSubscriptionService(
        InMemorySalonSubscriptionRepository(),
        MembershipService(members, accounts),
        members,
        w.providers,
        accounts,
      ),
      validations: InMemorySalonValidationRepository(
        providers: w.providers,
        members: members,
      ),
      members: members,
      owners: SalonOwnerContacts(members, accounts),
      users: CountedAuth(w.auth, calls, gauge),
      disputes: CountedDisputes(w.disputes, calls, gauge),
      clock: clock ?? () => now,
    );
  }

  setUp(() => w = ClientsWorld());

  Future<Map<String, dynamic>> page(String salon) async =>
      (await service([]).detail(salon)).data! as Map<String, dynamic>;

  test('two sections with their clients, and the legacy list named the same '
      'way', () async {
    final client = await w.google();
    DateTime day(int n) => now.add(Duration(days: n));
    await w.book(client, day(2), id: 'app');
    await w.book('manual', day(1), id: 'typed', clientName: 'Koffi');
    await w.book(deletedUserId, day(-1), id: 'tombstone');
    await w.book('user_erased', day(-2), id: 'gone', status: 'completed');
    await w.book(client, now, id: 'exactly');
    await w.book(client, day(3), id: 'elsewhere', salon: 'salon_2');
    w.disputes.plantForTest(id: 'd', appointmentId: 'gone');

    final p = await page('salon_1');
    final bookings = p['bookings'] as Map;
    expect(bookings.keys, unorderedEquals(['upcoming', 'past']));
    final upcoming = bookings['upcoming'] as Map;
    final past = bookings['past'] as Map;
    expect(upcoming['total'], 2);
    expect(past['total'], 3);

    const named = {'kind': 'account', 'name': 'Awa Test'};
    const nobody = {'kind': 'gone', 'id': null, 'name': null};
    expect(
      {
        for (final b in [
          ...upcoming['items'] as List,
          ...past['items'] as List,
        ])
          (b as Map)['id']: b['client'],
      },
      {
        'typed': {'kind': 'manual', 'id': null, 'name': 'Koffi'},
        'app': {...named, 'id': client},
        'exactly': {...named, 'id': client},
        'tombstone': nobody,
        'gone': nobody,
      },
    );
    final gone = (past['items'] as List).last as Map;
    expect(gone.keys.toSet(), {
      'id',
      'appointmentDate',
      'status',
      'totalPrice',
      'dispute',
      'client',
    });
    expect(gone['dispute'], {'id': 'd', 'status': 'open'});

    expect(
      [
        for (final r in p['recentAppointments'] as List)
          ((r as Map)['id'], r['clientName'], r.length),
      ],
      [
        ('app', 'Awa Test', 5),
        ('typed', 'Koffi', 5),
        ('exactly', 'Awa Test', 5),
        ('tombstone', null, 5),
        ('gone', null, 5),
      ],
    );
    expect(p['name'], 'Salon 1', reason: 'the rest of the salon is there');
    final text = jsonEncode([bookings, p['recentAppointments']]);
    for (final s in [...ClientsWorld.secrets, 'client@example.test']) {
      expect(text, isNot(contains(s)));
    }
  });

  test(
    'one instant for the whole page: a booking whose hour passes while it is '
    'read is in one section, and the totals agree',
    () async {
      await w.book(
        'manual',
        now.add(const Duration(milliseconds: 500)),
        id: 'soon',
      );
      var asked = 0;
      final ticking = service(
        [],
        clock: () => now.add(Duration(seconds: asked++)),
      );
      final p = (await ticking.detail('salon_1')).data! as Map;
      expect(p['bookings'], {
        'upcoming': {
          'items': [containsPair('id', 'soon')],
          'total': 1,
        },
        'past': {'items': isEmpty, 'total': 0},
      });
    },
  );

  test('25 of each: 20 shown, 25 counted; the same reads as with one, six '
      'beside the salon\'s own', () async {
    Future<void> fill(String salon, int n) async {
      for (var i = 1; i <= n; i++) {
        final client = await w.google(email: 'c$i-$salon@example.test');
        await w.book(client, now.add(Duration(days: i)), salon: salon);
        await w.book(client, now.subtract(Duration(days: i)), salon: salon);
      }
    }

    await fill('salon_1', 1);
    await fill('salon_2', 25);
    final calls = <String>[];
    final gauge = ReadGauge();
    final counted = service(calls, gauge: gauge);
    Future<List<String>> readsOf(String salon) async {
      calls.clear();
      expect((await counted.detail(salon)).ok, isTrue);
      return [...calls]..sort();
    }

    final few = await readsOf('salon_1');
    expect(await readsOf('salon_2'), few);
    expect(few, hasLength(7));
    expect(gauge.most, 2, reason: 'an instance has four connections');
    final full = await page('salon_2');
    // The 20 latest of 25 upcoming: five of them are in neither section.
    expect(
      {
        for (final r in full['recentAppointments'] as List)
          (r as Map)['clientName'],
      },
      {'Awa Test'},
    );
    for (final s in (full['bookings'] as Map).values) {
      expect((s as Map)['items'], hasLength(20));
      expect(s['total'], 25);
    }
  });

  test('an unknown salon: not_found, and no booking is read', () async {
    final calls = <String>[];
    expect((await service(calls).detail('nope')).error, 'not_found');
    expect(calls, ['byId']);
  });
}
