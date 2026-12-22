import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:myweli/core/constants/failure_messages.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/providers/admin/admin_provider_detail_provider.dart';
import 'package:myweli/providers/admin/admin_user_detail_provider.dart';
import 'package:myweli/services/admin/admin_service.dart';
import 'package:myweli/services/interfaces/session_store.dart';

import '../support/admin_salon_validation_fixtures.dart';
import '../support/admin_salons_fixtures.dart';

void main() {
  late InMemorySessionStore store;

  setUp(() async {
    store = InMemorySessionStore();
    await store.save(jsonEncode({'token': 't', 'refreshToken': 'r'}));
  });

  AdminService svc(MockClient c) =>
      AdminService(client: c, baseUrl: 'http://x', store: store);

  test(
    'provider detail splits entity + bookings; suspend updates status',
    () async {
      final p = AdminProviderDetailProvider(
        service: svc(
          MockClient((req) async {
            if (req.method == 'GET' && req.url.path == '/admin/providers/p1') {
              return http.Response(
                jsonEncode({
                  'id': 'p1',
                  'name': 'Beauté Divine',
                  'status': 'active',
                  'featured': true,
                  'recentAppointments': [
                    {'id': 'a1', 'status': 'completed', 'totalPrice': 15000},
                  ],
                }),
                200,
              );
            }
            return http.Response(
              jsonEncode({'id': 'p1', 'status': 'suspended'}),
              200,
            );
          }),
        ),
      );

      await p.load(SalonId('p1'));
      expect(p.provider?['name'], 'Beauté Divine');
      expect(p.provider!.containsKey('recentAppointments'), isFalse);
      expect(p.appointments, hasLength(1));

      expect(await p.suspend(SalonId('p1'), 'abus'), isTrue);
      expect(p.provider?['status'], 'suspended');
      // The featured flag from the original load is preserved across the merge.
      expect(p.provider?['featured'], true);
    },
  );

  test('user detail loads; ban updates status', () async {
    final p = AdminUserDetailProvider(
      service: svc(
        MockClient((req) async {
          if (req.method == 'GET' && req.url.path == '/admin/users/u1') {
            return http.Response(
              jsonEncode({
                'id': 'u1',
                'name': 'Awa',
                'status': 'active',
                'recentAppointments': [],
              }),
              200,
            );
          }
          return http.Response(
            jsonEncode({'id': 'u1', 'status': 'banned'}),
            200,
          );
        }),
      ),
    );

    await p.load('u1');
    expect(p.user?['name'], 'Awa');
    expect(p.appointments, isEmpty);
    expect(await p.ban('u1', 'spam'), isTrue);
    expect(p.user?['status'], 'banned');
  });

  test('detail load surfaces an error', () async {
    final p = AdminProviderDetailProvider(
      service: svc(
        MockClient(
          (req) async => http.Response(jsonEncode({'error': 'not_found'}), 404),
        ),
      ),
    );
    await p.load(SalonId('nope'));
    expect(p.provider, isNull);
    expect(p.error, isNotNull);
  });

  // docs/design/hygiene-batch9.md §14 (B9.8): the provider is app-wide and
  // outlives the screen. The way to salon B showed salon A — its name, its
  // status, and « Suspendre » acting on B's id — until B answered; when B's
  // read failed, A stayed, with no error at all.
  test('the way to B drops A; a late answer for A is nobody\'s', () async {
    final a = Completer<http.Response>();
    final b = Completer<http.Response>();
    var firstA = true;
    final p = AdminProviderDetailProvider(
      service: svc(
        MockClient((req) {
          if (req.url.path == '/admin/providers/a') {
            if (firstA) {
              firstA = false;
              return Future.value(
                http.Response(jsonEncode({'id': 'a', 'name': 'Salon A'}), 200),
              );
            }
            return a.future;
          }
          return b.future;
        }),
      ),
    );

    await p.load(SalonId('a'));
    expect(p.provider?['name'], 'Salon A');

    unawaited(p.load(SalonId('a')));
    unawaited(p.load(SalonId('b')));
    expect(p.id, 'b');
    expect(p.provider, isNull, reason: 'A, on B\'s screen');

    a.complete(http.Response(jsonEncode({'id': 'a', 'name': 'Salon A'}), 200));
    await pumpEventQueue();
    expect(p.provider, isNull, reason: 'A\'s late answer, written under B');

    b.complete(http.Response('{}', 503));
    await pumpEventQueue();
    expect(p.provider, isNull);
    expect(p.error, isNotNull, reason: 'a failed B is an error, not A');
  });

  // B20.1 — docs/design/admin-salons-list-owner.md §2.9, §5.2: the salon
  // page's « Propriétaire » card is a second read, of the validation view,
  // beside the salon's and keyed to the same id. Its states are its own: a
  // failed owner read never blanks the page.
  group('the salon’s owner — a read of its own', () {
    http.Response json(Object body, [int status = 200]) =>
        http.Response(jsonEncode(body), status);

    final p1 = SalonId('provider_1');
    const salonPath = '/admin/providers/provider_1';
    const ownerPath = '/admin/salons/provider_1/validation';

    late List<String> asked;
    late Future<http.Response> Function() salon;
    late Future<http.Response> Function() owner;
    late AdminProviderDetailProvider p;

    setUp(() {
      asked = [];
      salon = () async => json({
        ...salonRow(owner: kNoOwnerKey),
        'recentAppointments': <Object>[],
      });
      owner = () async => json(detailJson());
      p = AdminProviderDetailProvider(
        service: svc(
          MockClient((req) {
            asked.add('${req.method} ${req.url.path}');
            if (req.url.path.endsWith('/validation')) return owner();
            if (req.method == 'GET') return salon();
            return Future.value(json(salonRow(status: 'suspended')));
          }),
        ),
      );
    });

    test('asked beside the salon’s, from the validation view; the owner’s '
        'address, phone and review flag', () async {
      expect(p.ownerRead, AdminOwnerRead.idle);
      owner = () async => json(
        detailJson(owner: {'email': kRelayAddress, 'reviewAccount': true}),
      );
      await p.load(p1);
      await pumpEventQueue();
      expect(asked, unorderedEquals(['GET $salonPath', 'GET $ownerPath']));
      expect(p.ownerRead, AdminOwnerRead.loaded);
      expect(p.owner!.email, kRelayAddress);
      expect(p.owner!.phone, '+2250707070707');
      expect(p.owner!.reviewAccount, isTrue);
      expect(p.ownerError, isNull);
    });

    test('neither read waits for the other', () async {
      final salonAnswer = Completer<http.Response>();
      final ownerAnswer = Completer<http.Response>();
      final salonJson = await salon();
      salon = () => salonAnswer.future;
      owner = () => ownerAnswer.future;

      unawaited(p.load(p1));
      expect(p.isLoading, isTrue);
      expect(p.ownerRead, AdminOwnerRead.loading);
      await pumpEventQueue();
      expect(asked, hasLength(2), reason: 'both are out at once');

      ownerAnswer.complete(json(detailJson()));
      await pumpEventQueue();
      expect(p.ownerRead, AdminOwnerRead.loaded);
      expect(p.owner!.email, 'awa@example.com');
      expect(p.isLoading, isTrue, reason: 'the salon has not answered');
      expect(p.provider, isNull);

      salonAnswer.complete(salonJson);
      await pumpEventQueue();
      expect(p.provider!['name'], 'Beauté Divine');

      // And the other way round: `load` completes with the salon's answer.
      final p9 = SalonId('provider_9');
      final late = Completer<http.Response>();
      salon = () async => salonJson;
      owner = () => late.future;
      await p.load(p9);
      expect(p.provider, isNotNull);
      expect(p.isLoading, isFalse);
      expect(p.ownerRead, AdminOwnerRead.loading);
      late.complete(json(detailJson(id: 'provider_9')));
      await pumpEventQueue();
      expect(p.ownerRead, AdminOwnerRead.loaded);
    });

    test('no active owner: loaded, and nobody', () async {
      owner = () async => json(detailJson(noOwner: true));
      await p.load(p1);
      await pumpEventQueue();
      expect(p.ownerRead, AdminOwnerRead.loaded);
      expect(p.owner, isNull);
    });

    test('a failed owner read never blanks the page; « Réessayer » asks '
        'for the owner ALONE', () async {
      owner = () async => throw http.ClientException('no connection');
      await p.load(p1);
      await pumpEventQueue();
      expect(p.ownerRead, AdminOwnerRead.failed);
      expect(p.ownerError, kNoConnectionMessage);
      expect(p.owner, isNull);
      expect(p.provider!['name'], 'Beauté Divine');
      expect(p.error, isNull, reason: 'the page’s error is the salon’s read’s');
      expect(p.isLoading, isFalse);

      asked.clear();
      var told = 0;
      p.addListener(() => told++);
      final again = Completer<http.Response>();
      owner = () => again.future;
      final done = p.retryOwner();
      expect(p.ownerRead, AdminOwnerRead.loading);
      expect(p.ownerError, isNull);
      expect(told, 1, reason: 'the card shows its skeleton');
      expect(p.isLoading, isFalse, reason: 'the page is not loading');
      again.complete(json(detailJson()));
      await done;
      expect(asked, ['GET $ownerPath']);
      expect(p.ownerRead, AdminOwnerRead.loaded);
      expect(p.owner!.email, 'awa@example.com');
      expect(told, 2);
    });

    test(
      'a failed SALON read leaves the owner’s read its own answer',
      () async {
        salon = () async => http.Response('{}', 503);
        await p.load(p1);
        await pumpEventQueue();
        expect(p.error, isNotNull);
        expect(p.provider, isNull);
        expect(p.ownerRead, AdminOwnerRead.loaded);
      },
    );

    test(
      'a server without the route: « route missing », not an error',
      () async {
        owner = () async => http.Response('Route not found', 404);
        await p.load(p1);
        await pumpEventQueue();
        expect(p.ownerRead, AdminOwnerRead.routeMissing);
        expect(p.ownerError, isNull);
        expect(p.owner, isNull);
        expect(p.provider, isNotNull);
      },
    );

    test(
      'a salon that does not exist is a failure, not a missing route',
      () async {
        owner = () async => json({'error': 'not_found'}, 404);
        await p.load(p1);
        await pumpEventQueue();
        expect(p.ownerRead, AdminOwnerRead.failed);
        expect(p.ownerError, isNotNull);
      },
    );

    test('the way to B drops A’s owner; A’s late answer is nobody’s', () async {
      await p.load(p1);
      await pumpEventQueue();
      expect(p.owner!.email, 'awa@example.com');

      // A again, its owner read held; then B.
      final a = Completer<http.Response>();
      final b = Completer<http.Response>();
      owner = () => a.future;
      unawaited(p.retryOwner());
      await pumpEventQueue(); // A's request is out, and holds `a`
      owner = () => b.future;
      unawaited(p.load(SalonId('provider_9')));
      expect(p.owner, isNull, reason: 'A’s owner, on B’s page');
      expect(p.ownerRead, AdminOwnerRead.loading);

      a.complete(json(detailJson(owner: {'email': 'a@example.com'})));
      await pumpEventQueue();
      expect(p.owner, isNull, reason: 'A’s late answer, written under B');
      expect(p.ownerRead, AdminOwnerRead.loading);

      b.complete(
        json(detailJson(id: 'provider_9', owner: {'email': 'b@example.com'})),
      );
      await pumpEventQueue();
      expect(p.owner!.email, 'b@example.com');
    });

    test('two reads of the same salon: the latest alone writes', () async {
      final first = Completer<http.Response>();
      owner = () => first.future;
      unawaited(p.load(p1));
      await pumpEventQueue(); // the first request is out, and holds `first`
      owner = () async => json(detailJson(owner: {'email': 'new@example.com'}));
      await p.retryOwner();
      expect(p.owner!.email, 'new@example.com');

      first.complete(json(detailJson(owner: {'email': 'old@example.com'})));
      await pumpEventQueue();
      expect(p.owner!.email, 'new@example.com');
    });

    test('the same salon opened again: its owner stays while it is read '
        'again, and after a failure', () async {
      await p.load(p1);
      await pumpEventQueue();
      final held = p.owner;
      expect(held, isNotNull);

      final again = Completer<http.Response>();
      owner = () => again.future;
      unawaited(p.load(p1));
      expect(p.ownerRead, AdminOwnerRead.loaded, reason: 'no skeleton');
      expect(p.owner, same(held));
      again.complete(http.Response('{}', 503));
      await pumpEventQueue();
      expect(p.ownerRead, AdminOwnerRead.loaded);
      expect(p.owner, same(held));

      owner = () async => json(detailJson(owner: {'email': 'new@example.com'}));
      await p.load(p1);
      await pumpEventQueue();
      expect(p.owner!.email, 'new@example.com');
    });

    test('an action on the salon asks for no owner again, and keeps '
        'it', () async {
      await p.load(p1);
      await pumpEventQueue();
      asked.clear();
      expect(await p.suspend(p1, 'abus'), isTrue);
      await pumpEventQueue();
      expect(asked, ['POST $salonPath/suspend']);
      expect(p.owner!.email, 'awa@example.com');
      expect(p.provider!['status'], 'suspended');
    });

    test('« Réessayer » with no salon asks nothing', () async {
      await p.retryOwner();
      expect(asked, isEmpty);
      expect(p.ownerRead, AdminOwnerRead.idle);
    });
  });
}
