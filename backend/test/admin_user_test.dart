import 'dart:async';
import 'dart:convert';

import 'package:myweli_backend/src/admin/admin_user_service.dart';
import 'package:myweli_backend/src/auth/demo_client_seam.dart';
import 'package:myweli_backend/src/push/device_token_repository.dart';
import 'package:test/test.dart';

import 'admin/admin_clients_world.dart';

class _FailingDevices extends InMemoryDeviceTokenRepository {
  @override
  Future<int> deleteForUser(String userId) async => throw StateError('down');
}

/// The console's Clients: the list, the page, the lookup, the ban and its
/// lifting (docs/design/admin-clients-page-erase.md §3.2–§3.6, §8.1). The
/// erase is `admin/admin_user_erase_test.dart`.
void main() {
  final now = DateTime.utc(2027, 3, 1, 10);
  late ClientsWorld w;
  late AdminUserService svc;

  setUp(() {
    w = ClientsWorld();
    svc = w.service(clock: () => now);
  });

  Future<Map<String, dynamic>> page(String id) async {
    final r = await svc.detail(id);
    expect(r.ok, isTrue);
    return r.data! as Map<String, dynamic>;
  }

  List<Object?> ids(Object? items) => [
    for (final i in items! as List) (i as Map)['id'],
  ];

  Map<String, dynamic> section(Map<String, dynamic> page, String name) =>
      (page['bookings'] as Map)[name] as Map<String, dynamic>;

  group('a client\'s row', () {
    const keys = {
      'id',
      'name',
      'email',
      'emailVerified',
      'phoneNumber',
      'phoneVerified',
      'authProvider',
      'signInMethods',
      'reviewAccount',
      'status',
      'createdAt',
    };

    test('exactly its keys: the eleven and the count on the list, the '
        'page\'s own on the page, the eleven alone after a ban', () async {
      final id = await w.google();
      final list = (await svc.list()).data! as Map;
      expect(
        list.keys,
        unorderedEquals(['items', 'page', 'pageSize', 'total']),
      );
      final row = (list['items'] as List).single as Map;
      expect(row.keys.toSet(), {...keys, 'phoneAlsoOn'});
      final banned = (await svc.ban('admin_1', id, 'x')).data! as Map;
      expect(banned.keys.toSet(), {...keys, 'lastSuspension'});
      final lifted = (await svc.unban('admin_1', id)).data! as Map;
      expect(lifted.keys.toSet(), {...keys, 'lastSuspension'});
      expect((await page(id)).keys.toSet(), {
        ...keys,
        'phoneAlsoOn',
        'bookings',
        'openDisputes',
        'lastSuspension',
        'recentAppointments',
      });
      expect(row['createdAt'], endsWith('Z'));
      expect(row['reviewAccount'], isFalse);
      expect(row['name'], 'Awa Test');
    });

    test('the ways in, each alone, all in their order, and none', () async {
      Future<Object?> of(String id) async => (await page(id))['signInMethods'];

      expect(await of(await w.google(email: null)), ['google']);
      final apple = (await w.auth.loginWithSocial(
        provider: 'apple',
        sub: 'sub-SECRET-apple',
      )).user!.id;
      expect(await of(apple), ['apple']);
      expect(await of(await w.byEmail('seul@example.test')), ['email']);

      const phone = '+12025550101';
      final code = (await w.auth.requestOtp(phone)).devCode!;
      final byPhone = (await w.auth.verifyOtp(phone, code)).user!;
      expect(await of(byPhone.id), ['phone']);

      final all = await w.google(email: 'tout@example.test');
      await w.auth.loginWithSocial(
        provider: 'apple',
        sub: 'sub-SECRET-tout',
        email: 'tout@example.test',
        emailVerified: true,
      );
      (await w.auth.userById(all))!
        ..phoneNumber = '+12025550102'
        ..phoneVerified = true;
      expect(await of(all), ['google', 'apple', 'email', 'phone']);

      // On file, not proven: not ways in.
      byPhone
        ..phoneVerified = false
        ..email = 'nul@example.test';
      expect(await of(byPhone.id), isEmpty);
    });

    test(
      'the review account is known by its id, never by its address',
      () async {
        final review = await w.review();
        expect((await page(review))['reviewAccount'], isTrue);
        final other = await w.byEmail('client@example.test');
        (await w.auth.userById(other))!.email = kDemoClientEmail;
        expect((await page(other))['reviewAccount'], isFalse);
      },
    );

    test('the filters and the page asked reach the store', () async {
      final a = await w.byEmail('a@example.test');
      await w.byEmail('b@example.test');
      await svc.ban('admin_1', a, null);
      final r = (await svc.list(status: 'banned', pageSize: 5)).data! as Map;
      expect(ids(r['items']), [a]);
      expect(r['total'], 1);
      expect(r['pageSize'], 5);
      final q = (await svc.list(q: 'b@example')).data! as Map;
      expect(q['total'], 1);
    });
  });

  group('the page\'s bookings', () {
    test('sections, order, ties, and the two totals', () async {
      final id = await w.google();
      const s = Duration(seconds: 1);
      final tomorrow = now.add(const Duration(days: 1));
      await w.book(id, now.subtract(s), id: 'before');
      await w.book(id, now, id: 'exactly');
      await w.book(id, now.add(s), id: 'after');
      await w.book(id, tomorrow, id: 'tie_b', salon: 'salon_2');
      await w.book(id, tomorrow, id: 'tie_a', status: 'pending');
      for (final status in ['cancelled', 'completed', 'noShow']) {
        await w.book(id, tomorrow, id: status, status: status);
      }
      await w.book('somebody_else', tomorrow, id: 'theirs');

      final p = await page(id);
      expect(ids(section(p, 'upcoming')['items']), ['after', 'tie_a', 'tie_b']);
      expect(ids(section(p, 'past')['items']), [
        'noShow',
        'completed',
        'cancelled',
        'exactly',
        'before',
      ]);
      expect(section(p, 'upcoming')['total'], 3);
      expect(section(p, 'past')['total'], 5);
      final tie = (section(p, 'upcoming')['items'] as List).last as Map;
      expect((tie['salon'] as Map)['name'], 'Salon 2');
    });

    test('one instant for the whole page: a booking whose hour passes while it '
        'is read is in one section, and the totals agree', () async {
      final id = await w.google();
      await w.book(id, now.add(const Duration(milliseconds: 500)), id: 'soon');
      var asked = 0;
      final ticking = w.service(
        clock: () => now.add(Duration(seconds: asked++)),
      );
      final p = (await ticking.detail(id)).data! as Map<String, dynamic>;
      expect(ids(section(p, 'upcoming')['items']), ['soon']);
      expect(section(p, 'upcoming')['total'], 1);
      expect(section(p, 'past'), {'items': isEmpty, 'total': 0});
    });

    test('25 of each: 20 shown, 25 counted, and the three counts over all of '
        'them', () async {
      final id = await w.google();
      for (var i = 1; i <= 25; i++) {
        await w.book(id, now.add(Duration(days: i)));
        await w.book(
          id,
          now.subtract(Duration(days: i)),
          status: switch (i % 5) {
            0 => 'noShow',
            1 || 2 => 'cancelled',
            _ => 'completed',
          },
        );
      }
      final p = await page(id);
      for (final name in ['upcoming', 'past']) {
        expect(section(p, name)['items'], hasLength(20));
        expect(section(p, name)['total'], 25);
      }
      expect((p['bookings'] as Map)['counts'], {
        'completed': 10,
        'cancelled': 10,
        'noShow': 5,
      });
      expect(p['recentAppointments'], hasLength(20));
    });

    test('recentAppointments: five keys, latest first, the account\'s own '
        'name', () async {
      final id = await w.google();
      await w.book(id, now, id: 'old', clientName: 'Autre');
      await w.book(id, now.add(const Duration(days: 9)), id: 'new');
      final recent = (await page(id))['recentAppointments'] as List;
      expect(ids(recent), ['new', 'old']);
      for (final r in recent.cast<Map<String, dynamic>>()) {
        expect(r.keys.toSet(), {
          'id',
          'appointmentDate',
          'status',
          'totalPrice',
          'clientName',
        });
        expect(r['clientName'], 'Awa Test');
      }
      final nameless = await w.byEmail('sans-nom@example.test');
      await w.book(nameless, now, clientName: 'Autre');
      final other = (await page(nameless))['recentAppointments'] as List;
      expect((other.single as Map)['clientName'], isNull);
    });

    test('a salon that is gone is null', () async {
      final id = await w.google();
      await w.book(id, now, salon: 'salon_gone');
      final b = (section(await page(id), 'past')['items'] as List).single;
      expect((b as Map).containsKey('salon'), isTrue);
      expect(b['salon'], isNull);
    });

    test('open disputes over every booking, the 20 shown or not, oldest '
        'first; the mark on the bookings shown', () async {
      final id = await w.google();
      for (var i = 0; i < 20; i++) {
        await w.book(id, now.subtract(Duration(days: i)), id: 'shown_$i');
      }
      final hidden = await w.book(
        id,
        now.subtract(const Duration(days: 90)),
        id: 'hidden',
        salon: 'salon_2',
      );
      w.disputes
        ..plantForTest(
          id: 'late',
          appointmentId: 'shown_3',
          createdAt: DateTime.utc(2027, 2, 2),
        )
        ..plantForTest(
          id: 'early',
          appointmentId: hidden,
          createdAt: DateTime.utc(2027, 2),
        )
        ..plantForTest(
          id: 'done',
          appointmentId: 'shown_4',
          status: 'resolved',
        );
      final p = await page(id);
      expect(p['openDisputes'], [
        {
          'id': 'early',
          'appointmentId': 'hidden',
          'appointmentDate': '2026-12-01T10:00:00.000Z',
          'salon': {
            'id': 'salon_2',
            'name': 'Salon 2',
            'status': 'active',
            'timezone': 'Africa/Abidjan',
          },
        },
        containsPair('id', 'late'),
      ]);
      final shown = {
        for (final b in section(p, 'past')['items'] as List)
          (b as Map)['id']: b['dispute'],
      };
      expect(shown.keys, isNot(contains('hidden')));
      expect(shown['shown_3'], {'id': 'late', 'status': 'open'});
      expect(shown['shown_4'], {'id': 'done', 'status': 'resolved'});
      expect(shown['shown_5'], isNull);
    });

    test('nothing private: no note, phone, capture, place, photo or social '
        'identifier, on any answer', () async {
      final id = await w.google();
      final booked = await w.book(id, now.add(const Duration(days: 1)));
      w.disputes.plantForTest(id: 'd', appointmentId: booked);
      final text = jsonEncode([
        (await svc.list()).data,
        (await svc.detail(id)).data,
        (await svc.lookup('client@example.test')).data,
        (await svc.ban('admin_1', id, 'x')).data,
        (await svc.unban('admin_1', id)).data,
      ]);
      for (final s in ClientsWorld.secrets) {
        expect(text, isNot(contains(s)));
      }
      expect(text, isNot(contains('avatarUrl')));
      expect(text, contains(booked), reason: 'control: the booking is there');
    });

    test('an unknown client: not_found', () async {
      final r = await svc.detail('nope');
      expect((r.ok, r.error, r.data), (false, 'not_found', null));
    });

    test(
      'the same reads with 1 booking and with 20, and nine at most',
      () async {
        final calls = <String>[];
        final gauge = ReadGauge();
        final counted = w.service(clock: () => now, calls: calls, gauge: gauge);
        final one = await w.google(email: 'un@example.test');
        final many = await w.google(email: 'vingt@example.test');
        Future<void> fill(String id, int n) async {
          for (var i = 0; i < n; i++) {
            for (final at in [
              now.add(Duration(days: i + 1)),
              now.subtract(Duration(days: i + 1)),
            ]) {
              final b = await w.book(id, at, salon: 'salon_${i % 2 + 1}');
              w.disputes.plantForTest(id: 'd_$b', appointmentId: b);
            }
          }
        }

        await fill(one, 1);
        await fill(many, 20);
        Future<List<String>> readsOf(String id) async {
          calls.clear();
          expect((await counted.detail(id)).ok, isTrue);
          return [...calls]..sort();
        }

        final few = await readsOf(one);
        expect(await readsOf(many), few);
        expect(few, hasLength(9));
        expect(gauge.most, 2, reason: 'an instance has four connections');
        calls.clear();
        await counted.list(pageSize: 100);
        expect(calls, ['listUsers']);
      },
    );
  });

  // docs/design/admin-clients-shared-number-in-list.md §3.1, §4 (B22.5,
  // decisions 454, 456, 457). The stores' own rule is
  // `test/auth/user_list_contract.dart`, on both.
  group('the list: the count in each row, and `phone=shared`', () {
    const x = '+2250700000042';
    const y = '+2250700000043';

    Future<Map<String, dynamic>> listed({
      String? phone,
      String? status,
      String? q,
    }) async {
      final r = await svc.list(phone: phone, status: status, q: q);
      expect(r.ok, isTrue, reason: '${r.error}');
      return r.data! as Map<String, dynamic>;
    }

    Map<Object?, Object?> countsOf(Map<String, dynamic> list) => {
      for (final row in list['items'] as List)
        (row as Map)['id']: row['phoneAlsoOn'],
    };

    test('each row carries the count its page shows', () async {
      final none = await w.google(email: 'sans@example.test');
      final a = await w.google(email: 'a@example.test');
      final b = await w.google(email: 'b@example.test');
      final alone = await w.google(email: 'seul@example.test');
      final longer = await w.google(email: 'long@example.test');
      await w.auth.updateUser(a, phone: x);
      await w.auth.updateUser(b, phone: x);
      await w.auth.updateUser(alone, phone: y);
      await w.auth.updateUser(longer, phone: '${x}9');
      await svc.ban('admin_1', b, 'x');

      final counts = countsOf(await listed());
      expect(counts, {none: 0, a: 1, b: 1, alone: 0, longer: 0});
      for (final id in counts.keys) {
        expect(
          counts[id],
          (await page(id! as String))['phoneAlsoOn'],
          reason: 'the list and the page of $id',
        );
      }
    });

    test('`shared` keeps the accounts whose number another holds, the '
        'accounts of one number together, with the filter\'s total', () async {
      final ids = <String, String>{};
      for (final (name, number) in [
        ('h1', y),
        ('l1', x),
        ('seul', '+2250700000099'),
        ('h2', y),
        ('sans', null),
        ('l2', x),
      ]) {
        final id = await w.google(email: '$name@example.test', name: name);
        if (number != null) await w.auth.updateUser(id, phone: number);
        ids[name] = id;
      }
      final list = await listed(phone: 'shared');
      expect(list['total'], 4);
      expect(countsOf(list), {
        for (final name in ['l1', 'l2', 'h1', 'h2']) ids[name]: 1,
      });
      // By number: both holders of the lower one, then both of the higher.
      expect(
        [for (final row in list['items'] as List) (row as Map)['phoneNumber']],
        [x, x, y, y],
      );
    });

    test('`shared` with a status and with a search: an active account whose '
        'number is on a banned one is among the active', () async {
      final a = await w.google(email: 'a@example.test', name: 'Awa');
      final b = await w.google(email: 'b@example.test', name: 'Bintou');
      await w.auth.updateUser(a, phone: x);
      await w.auth.updateUser(b, phone: x);
      await svc.ban('admin_1', b, 'x');
      expect(countsOf(await listed(phone: 'shared', status: 'active')), {a: 1});
      expect(countsOf(await listed(phone: 'shared', status: 'banned')), {b: 1});
      expect(countsOf(await listed(phone: 'shared', q: 'bint')), {b: 1});
      expect((await listed(phone: 'shared', q: 'personne'))['total'], 0);
    });

    test('no `phone`, or an empty one: every client. Any other value: '
        'invalid_input, and nothing is read', () async {
      final a = await w.google(email: 'a@example.test');
      final b = await w.google(email: 'b@example.test');
      await w.auth.updateUser(a, phone: x);
      expect(countsOf(await listed()), {a: 0, b: 0});
      expect(countsOf(await listed(phone: '')), {a: 0, b: 0});
      expect(AdminUserService.sharedPhone, 'shared');

      final calls = <String>[];
      final counted = w.service(clock: () => now, calls: calls);
      for (final wrong in [
        'all',
        'Shared',
        ' shared',
        'shared ',
        'true',
        '1',
      ]) {
        final r = await counted.list(phone: wrong);
        expect(
          (r.ok, r.error, r.data),
          (false, 'invalid_input', null),
          reason: '« $wrong »',
        );
      }
      expect(calls, isEmpty, reason: 'a refused filter reads nothing');
    });

    test('one read of the store for a page, with or without the filter, '
        'whatever the page holds', () async {
      for (var i = 0; i < 6; i++) {
        final id = await w.google(email: 'c$i@example.test');
        await w.auth.updateUser(id, phone: i.isEven ? x : y);
      }
      final calls = <String>[];
      final counted = w.service(clock: () => now, calls: calls);
      expect((await counted.list(pageSize: 100)).ok, isTrue);
      expect(calls, ['listUsers']);
      calls.clear();
      final shared = await counted.list(phone: 'shared', pageSize: 100);
      expect((shared.data! as Map)['total'], 6, reason: 'the premise');
      expect(calls, ['listUsers']);
    });
  });

  // Decision 434, docs/design/phone-number-one-account.md §3.4.
  group('« ce numéro figure aussi sur … »: the count on the page', () {
    const x = '+2250700000042';
    Future<Object?> alsoOn(String id) async =>
        ((await svc.detail(id)).data! as Map)['phoneAlsoOn'];

    test('no number: 0. A number nobody else holds: 0', () async {
      final id = await w.google();
      expect(await alsoOn(id), 0);
      await w.auth.updateUser(id, phone: x);
      expect(await alsoOn(id), 0);
    });

    test('the OTHER accounts holding exactly this number, typed or proven; '
        'never this one, never a longer number', () async {
      final a = await w.google(email: 'a@example.test');
      final b = await w.google(email: 'b@example.test');
      final c = await w.google(email: 'c@example.test');
      await w.auth.updateUser(a, phone: x);
      await w.auth.updateUser(b, phone: x);
      await w.auth.updateUser(c, phone: '${x}9');
      expect((await alsoOn(a), await alsoOn(b), await alsoOn(c)), (1, 1, 0));

      // An account that PROVED the number counts like one that typed it.
      final proven = (await w.auth.verifyOtp(
        x,
        (await w.auth.requestOtp(x)).devCode!,
      )).user!.id;
      expect((await alsoOn(a), await alsoOn(proven)), (2, 2));

      await w.auth.updateUser(b, phone: '');
      expect((await alsoOn(a), await alsoOn(b)), (1, 0));
    });

    test('a count, never the accounts: no other account\'s id, name or '
        'address is in the answer', () async {
      final a = await w.google(email: 'a@example.test', name: 'Awa');
      final b = await w.google(email: 'other@example.test', name: 'Bintou K.');
      await w.auth.updateUser(a, phone: x);
      await w.auth.updateUser(b, phone: x);
      final text = jsonEncode((await svc.detail(a)).data);
      expect(text, contains('"phoneAlsoOn":1'));
      for (final secret in [b, 'other@example.test', 'Bintou']) {
        expect(text, isNot(contains(secret)));
      }
    });

    test('not in the answer of a ban, nor of its lifting: a ban changes no '
        'number, and that answer makes no read for one', () async {
      final a = await w.google(email: 'a@example.test');
      final b = await w.google(email: 'b@example.test');
      await w.auth.updateUser(a, phone: x);
      await w.auth.updateUser(b, phone: x);
      final calls = <String>[];
      final counted = w.service(clock: () => now, calls: calls);
      final banned = (await counted.ban('admin_1', a, 'x')).data! as Map;
      expect(banned.containsKey('phoneAlsoOn'), isFalse);
      final lifted = (await counted.unban('admin_1', a)).data! as Map;
      expect(lifted.containsKey('phoneAlsoOn'), isFalse);
      expect(calls, isNotEmpty, reason: 'the premise: the calls are counted');
      expect(calls, isNot(contains('othersWithPhone')));
      expect(calls, isNot(contains('listUsers')));
    });

    test('one read more for an account that holds a number, ten in all, and '
        'still two at a time', () async {
      final calls = <String>[];
      final gauge = ReadGauge();
      final counted = w.service(clock: () => now, calls: calls, gauge: gauge);
      final without = await w.google(email: 'sans@example.test');
      final withOne = await w.google(email: 'avec@example.test');
      await w.auth.updateUser(withOne, phone: x);
      Future<List<String>> readsOf(String id) async {
        calls.clear();
        expect((await counted.detail(id)).ok, isTrue);
        return [...calls]..sort();
      }

      final few = await readsOf(without);
      expect(few, hasLength(9));
      expect(few, isNot(contains('othersWithPhone')));
      final more = await readsOf(withOne);
      expect(more, [...few, 'othersWithPhone']..sort());
      expect(gauge.most, 2, reason: 'an instance has four connections');
    });
  });

  group('the suspension on the page', () {
    test('none; a ban with its reason; lifted; banned again', () async {
      final id = await w.google();
      expect((await page(id))['lastSuspension'], isNull);

      await svc.ban('admin_1', id, 'abus');
      final held = (await page(id))['lastSuspension'] as Map;
      expect(held.keys, unorderedEquals(['at', 'reason', 'liftedAt']));
      expect(held['at'], endsWith('Z'));
      expect(held['reason'], 'abus');
      expect(held['liftedAt'], isNull);

      await svc.unban('admin_1', id);
      expect(
        ((await page(id))['lastSuspension'] as Map)['liftedAt'],
        endsWith('Z'),
      );

      await svc.ban('admin_1', id, null);
      final again = (await page(id))['lastSuspension'] as Map;
      expect(again['reason'], isNull);
      expect(again['liftedAt'], isNull);
    });
  });

  group('« Trouver par e-mail »', () {
    test('the account at exactly this address: six keys', () async {
      final id = await w.google();
      final r = await svc.lookup('  Client@Example.TEST ');
      expect(r.ok, isTrue);
      final found = r.data! as Map;
      expect(found.keys.toSet(), {
        'id',
        'email',
        'emailVerified',
        'status',
        'createdAt',
        'reviewAccount',
      });
      expect(found['id'], id);
      expect(found['email'], 'client@example.test');
      expect(found['emailVerified'], isTrue);
      expect(found['reviewAccount'], isFalse);
      expect(await w.lines(), isEmpty);
    });

    test('an address never proven is found, and says so', () async {
      await w.google(proven: false);
      final r = (await svc.lookup('client@example.test')).data! as Map;
      expect(r['emailVerified'], isFalse);
    });

    test('part of an address is nobody\'s', () async {
      await w.google();
      expect((await svc.lookup('client@example')).error, 'not_found');
    });

    test('the address is not printed: found, nobody\'s, or refused', () async {
      await w.google();
      final printed = <String>[];
      final answers = await runZoned(
        () async => [
          for (final a in ['client@example.test', 'autre@example.test', 'a@b@'])
            (await svc.lookup(a)).error,
        ],
        zoneSpecification: ZoneSpecification(
          print: (_, _, _, line) => printed.add(line),
        ),
      );
      expect(answers, [null, 'not_found', 'invalid_input']);
      expect(printed, isEmpty);
    });

    test('not an address: invalid_input, and nothing is read', () async {
      final calls = <String>[];
      final counted = w.service(calls: calls);
      final long = '${'a' * 242}@example.test'; // 255
      for (final bad in [
        '',
        ' a@ ',
        'client',
        'a@b@c',
        long,
        'a@b${String.fromCharCode(0)}c',
      ]) {
        expect((await counted.lookup(bad)).error, 'invalid_input', reason: bad);
      }
      expect(calls, isEmpty);
      expect((await counted.lookup(long.substring(1))).error, 'not_found');
      expect((await counted.lookup('a@b')).error, 'not_found');
    });
  });

  group('ban and unban', () {
    test('ban blocks login; unban restores it; both answer the row and its '
        'suspension', () async {
      const email = 'client@example.test';
      final id = await w.byEmail(email);
      final r = (await svc.ban('admin_1', id, '  abus ')).data! as Map;
      expect(r['status'], 'banned');
      expect(r['signInMethods'], ['email']);
      expect((r['lastSuspension'] as Map)['reason'], 'abus');
      expect((r['lastSuspension'] as Map)['liftedAt'], isNull);

      Future<String?> signIn() async => (await w.auth.verifyEmailOtp(
        email,
        (await w.auth.requestEmailOtp(email)).devCode!,
      )).error;
      expect(await signIn(), 'account_suspended');

      final back = (await svc.unban('admin_1', id)).data! as Map;
      expect(back['status'], 'active');
      expect((back['lastSuspension'] as Map)['liftedAt'], isNotNull);
      expect(await signIn(), isNull);

      final [lift, ban] = await w.lines();
      for (final l in [lift, ban]) {
        expect(l['actorAdminId'], 'admin_1');
        expect(l['targetType'], 'user');
        expect(l['targetId'], id);
      }
      expect(ban['action'], 'user.ban');
      expect(ban['reason'], 'abus');
      expect(ban['metadata'], {'sessionsEnded': 1, 'devicesRemoved': 0});
      expect(lift['action'], 'user.unban');
      expect(lift['reason'], isNull);
      expect(lift['metadata'], {'sessionsEnded': 0});
    });

    test('a blank reason is none; 500 code points pass, 501 do not, and an '
        'emoji is one', () async {
      final id = await w.google();
      await svc.ban('admin_1', id, '   ');
      expect((await w.lines()).first['reason'], isNull);
      await svc.unban('admin_1', id);

      final longest = String.fromCharCode(0x1F600) * 500;
      final r = await svc.ban('admin_1', id, '${longest}x');
      expect((r.ok, r.error), (false, 'note_too_long'));
      expect((await w.auth.userById(id))!.status, 'active');
      expect((await svc.ban('admin_1', id, ' $longest ')).ok, isTrue);
      expect((await w.lines()).first['reason'], longest);
    });

    test('a reason too long, on nobody: note_too_long, and no store is '
        'asked', () async {
      final calls = <String>[];
      final r = await w.service(calls: calls).ban('admin_1', 'nope', 'x' * 501);
      expect(r.error, 'note_too_long');
      expect(calls, isEmpty);
    });

    test('a reason holding U+0000, which Postgres refuses: invalid_input, the '
        'devices still there', () async {
      final id = await w.google();
      await w.devices.upsert(
        token: 'phone',
        userId: id,
        role: 'user',
        platform: 'ios',
      );
      final r = await svc.ban('admin_1', id, 'a${String.fromCharCode(0)}b');
      expect((r.ok, r.error), (false, 'invalid_input'));
      expect(await w.devices.tokensForUser(id), ['phone']);
      expect((await w.auth.userById(id))!.status, 'active');
      expect((await svc.ban('admin_1', id, 'deux\nlignes')).ok, isTrue);
    });

    test('banned again: one line, the first reason, and what came back since '
        'swept', () async {
      final id = await w.google();
      await svc.ban('admin_1', id, 'premier');
      await w.devices.upsert(
        token: 'late',
        userId: id,
        role: 'user',
        platform: 'ios',
      );
      final r = await svc.ban('admin_1', id, 'second');
      expect(r.ok, isTrue);
      expect(((r.data! as Map)['lastSuspension'] as Map)['reason'], 'premier');
      expect(await w.lines(), hasLength(1));
      expect(await w.devices.tokensForUser(id), isEmpty);
    });

    test('already active: ok, no line', () async {
      final id = await w.google();
      final r = await svc.unban('admin_1', id);
      expect((r.data! as Map)['status'], 'active');
      expect(await w.lines(), isEmpty);
    });

    test('an unknown client: not_found for both, no device touched, no '
        'line', () async {
      await w.devices.upsert(
        token: 'left',
        userId: 'nope',
        role: 'user',
        platform: 'ios',
      );
      expect((await svc.ban('admin_1', 'nope', null)).error, 'not_found');
      expect((await svc.unban('admin_1', 'nope')).error, 'not_found');
      expect(await w.devices.tokensForUser('nope'), ['left']);
      expect(await w.lines(), isEmpty);
    });

    test('the devices cannot be removed: banned all the same, null in the '
        'line, one log line with the error\'s type', () async {
      final id = await w.google();
      final failing = w.service(devices: _FailingDevices());
      final printed = <String>[];
      final r = await runZoned(
        () => failing.ban('admin_1', id, 'abus'),
        zoneSpecification: ZoneSpecification(
          print: (_, _, _, line) => printed.add(line),
        ),
      );
      expect((r.data! as Map)['status'], 'banned');
      expect((await w.lines()).single['metadata'], {
        'sessionsEnded': 1,
        'devicesRemoved': null,
      });
      expect(printed, ['ban_devices_delete_failed type=StateError']);
    });

    test('the line cannot be written: the ban did not happen', () async {
      final id = await w.google();
      w.audit.refuses = true;
      await expectLater(svc.ban('admin_1', id, 'x'), throwsStateError);
      expect((await w.auth.userById(id))!.status, 'active');
    });

    group('the stores\' review account', () {
      test('while its sign-in is open: refused, nothing changed', () async {
        final id = await w.review();
        await w.devices.upsert(
          token: 'reviewer',
          userId: id,
          role: 'user',
          platform: 'ios',
        );
        final open = w.service(reviewSignInOpen: true);
        final r = await open.ban('admin_1', id, 'x');
        expect((r.ok, r.error), (false, 'demo_account_locked'));
        expect((await w.auth.userById(id))!.status, 'active');
        expect(await w.devices.tokensForUser(id), ['reviewer']);
        expect(await w.lines(), isEmpty);

        final other = await w.google();
        expect((await open.ban('admin_1', other, null)).ok, isTrue);
      });

      test('once it is closed: allowed, which is how the account ends; put '
          'back in both cases', () async {
        final id = await w.review();
        for (final open in [false, true]) {
          expect((await svc.ban('admin_1', id, null)).ok, isTrue);
          expect((await w.auth.userById(id))!.status, 'banned');
          final r = await w
              .service(reviewSignInOpen: open)
              .unban('admin_1', id);
          expect((r.data! as Map)['status'], 'active');
        }
      });
    });
  });
}
