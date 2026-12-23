import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:myweli/core/constants/failure_messages.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/models/admin_client.dart';
import 'package:myweli/models/salon_subscription.dart' show SalonOfferStatus;
import 'package:myweli/models/salon_validation.dart';
import 'package:myweli/providers/admin/admin_client_outcome.dart';
import 'package:myweli/providers/admin/admin_provider_detail_provider.dart';
import 'package:myweli/providers/admin/admin_user_detail_provider.dart';
import 'package:myweli/services/admin/admin_service.dart';
import 'package:myweli/services/interfaces/session_store.dart';

import '../support/admin_clients_fixtures.dart';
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
                  'bookings': salonBookingsJson(upcoming: []),
                  'recentAppointments': <Object>[],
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
      expect(p.provider!.containsKey('bookings'), isFalse);
      expect(p.bookings!.past.items.single.client!.name, 'Mme Test');
      expect(p.bookings!.upcoming.items, isEmpty);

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

    final id = ClientId('u1');
    await p.load(id);
    expect(p.detail!.client.name, 'Awa');
    expect(p.detail!.bookings, isNull, reason: 'this server sends none');
    expect(
      await p.ban(id, reason: 'spam', isHere: () => true),
      isA<StatusChanged>(),
    );
    expect(p.detail!.client.isBanned, isTrue);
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
        'bookings': salonBookingsJson(),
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
      expect(p.viewRead, AdminSalonViewRead.idle);
      owner = () async => json(
        detailJson(owner: {'email': kRelayAddress, 'reviewAccount': true}),
      );
      await p.load(p1);
      await pumpEventQueue();
      expect(asked, unorderedEquals(['GET $salonPath', 'GET $ownerPath']));
      expect(p.viewRead, AdminSalonViewRead.loaded);
      expect(p.owner!.email, kRelayAddress);
      expect(p.owner!.phone, '+2250707070707');
      expect(p.owner!.reviewAccount, isTrue);
      expect(p.viewError, isNull);
    });

    test('neither read waits for the other', () async {
      final salonAnswer = Completer<http.Response>();
      final ownerAnswer = Completer<http.Response>();
      final salonJson = await salon();
      salon = () => salonAnswer.future;
      owner = () => ownerAnswer.future;

      unawaited(p.load(p1));
      expect(p.isLoading, isTrue);
      expect(p.viewRead, AdminSalonViewRead.loading);
      await pumpEventQueue();
      expect(asked, hasLength(2), reason: 'both are out at once');

      ownerAnswer.complete(json(detailJson()));
      await pumpEventQueue();
      expect(p.viewRead, AdminSalonViewRead.loaded);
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
      expect(p.viewRead, AdminSalonViewRead.loading);
      late.complete(json(detailJson(id: 'provider_9')));
      await pumpEventQueue();
      expect(p.viewRead, AdminSalonViewRead.loaded);
    });

    test('no active owner: loaded, and nobody', () async {
      owner = () async => json(detailJson(noOwner: true));
      await p.load(p1);
      await pumpEventQueue();
      expect(p.viewRead, AdminSalonViewRead.loaded);
      expect(p.owner, isNull);
    });

    test('a failed owner read never blanks the page; « Réessayer » asks '
        'for the owner ALONE', () async {
      owner = () async => throw http.ClientException('no connection');
      await p.load(p1);
      await pumpEventQueue();
      expect(p.viewRead, AdminSalonViewRead.failed);
      expect(p.viewError, kNoConnectionMessage);
      expect(p.owner, isNull);
      expect(p.provider!['name'], 'Beauté Divine');
      expect(p.error, isNull, reason: 'the page’s error is the salon’s read’s');
      expect(p.isLoading, isFalse);

      asked.clear();
      var told = 0;
      p.addListener(() => told++);
      final again = Completer<http.Response>();
      owner = () => again.future;
      final done = p.retryView();
      expect(p.viewRead, AdminSalonViewRead.loading);
      expect(p.viewError, isNull);
      expect(told, 1, reason: 'the card shows its skeleton');
      expect(p.isLoading, isFalse, reason: 'the page is not loading');
      again.complete(json(detailJson()));
      await done;
      expect(asked, ['GET $ownerPath']);
      expect(p.viewRead, AdminSalonViewRead.loaded);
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
        expect(p.viewRead, AdminSalonViewRead.loaded);
      },
    );

    test(
      'a server without the route: « route missing », not an error',
      () async {
        owner = () async => http.Response('Route not found', 404);
        await p.load(p1);
        await pumpEventQueue();
        expect(p.viewRead, AdminSalonViewRead.routeMissing);
        expect(p.viewError, isNull);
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
        expect(p.viewRead, AdminSalonViewRead.failed);
        expect(p.viewError, isNotNull);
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
      unawaited(p.retryView());
      await pumpEventQueue(); // A's request is out, and holds `a`
      owner = () => b.future;
      unawaited(p.load(SalonId('provider_9')));
      expect(p.owner, isNull, reason: 'A’s owner, on B’s page');
      expect(p.viewRead, AdminSalonViewRead.loading);

      a.complete(json(detailJson(owner: {'email': 'a@example.com'})));
      await pumpEventQueue();
      expect(p.owner, isNull, reason: 'A’s late answer, written under B');
      expect(p.viewRead, AdminSalonViewRead.loading);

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
      await p.retryView();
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
      expect(p.viewRead, AdminSalonViewRead.loaded, reason: 'no skeleton');
      expect(p.owner, same(held));
      again.complete(http.Response('{}', 503));
      await pumpEventQueue();
      expect(p.viewRead, AdminSalonViewRead.loaded);
      expect(p.owner, same(held));

      owner = () async => json(detailJson(owner: {'email': 'new@example.com'}));
      await p.load(p1);
      await pumpEventQueue();
      expect(p.owner!.email, 'new@example.com');
    });

    test('after a suspension and after a lift both reads are asked again, '
        'quietly; « Mettre en avant » asks nothing', () async {
      await p.load(p1);
      await pumpEventQueue();
      final again = ['GET $salonPath', 'GET $ownerPath'];

      for (final (act, call) in [
        ('suspend', () => p.suspend(p1, 'abus')),
        ('restore', () => p.restore(p1)),
      ]) {
        final salonAnswer = Completer<http.Response>();
        final viewAnswer = Completer<http.Response>();
        salon = () => salonAnswer.future;
        owner = () => viewAnswer.future;
        asked.clear();
        expect(await call(), isTrue);
        await pumpEventQueue();
        expect(asked.first, 'POST $salonPath/$act');
        expect(asked.skip(1), unorderedEquals(again), reason: act);
        expect(p.isLoading, isFalse, reason: 'quiet');
        expect(p.viewRead, AdminSalonViewRead.loaded, reason: 'quiet');
        expect(p.owner!.email, 'awa@example.com', reason: 'kept meanwhile');
        expect(p.provider!['status'], 'suspended', reason: 'the answer');

        salonAnswer.complete(
          json(salonRow(name: 'Relu ($act)', owner: kNoOwnerKey)),
        );
        viewAnswer.complete(json(detailJson(offer: paidOfferJson())));
        await pumpEventQueue();
        expect(p.provider!['name'], 'Relu ($act)');
        expect(p.offer!.status, SalonOfferStatus.paid);
      }

      asked.clear();
      expect(await p.feature(p1, true), isTrue);
      await pumpEventQueue();
      expect(asked, ['POST $salonPath/feature']);
    });

    test('a quiet read again that fails keeps the page, and says '
        'nothing', () async {
      await p.load(p1);
      await pumpEventQueue();
      salon = owner = () async => throw http.ClientException('offline');
      expect(await p.suspend(p1, 'abus'), isTrue);
      await pumpEventQueue();
      expect(p.provider!['status'], 'suspended');
      expect(p.owner, isNotNull);
      expect(p.error, isNull);
      expect(p.viewRead, AdminSalonViewRead.loaded);
      expect(p.viewBusy, isFalse);
    });

    test('a read of the salon that left before the suspension does not '
        'undo it', () async {
      await p.load(p1);
      await pumpEventQueue();
      final early = Completer<http.Response>();
      final late = Completer<http.Response>();
      salon = () => early.future;
      unawaited(p.load(p1));
      await pumpEventQueue();
      salon = () => late.future;
      await p.suspend(p1, 'abus');
      await pumpEventQueue();
      early.complete(json(salonRow(owner: kNoOwnerKey))); // active
      await pumpEventQueue();
      expect(p.provider!['status'], 'suspended');
      late.complete(json(salonRow(status: 'suspended', owner: kNoOwnerKey)));
      await pumpEventQueue();
      expect(p.isLoading, isFalse);
    });

    test('the second read is kept whole: the offer, the request, the zone; '
        'and dropped with the salon', () async {
      final view = detailJson();
      (view['salon'] as Map)['timezone'] = 'Africa/Libreville';
      owner = () async => json(view);
      await p.load(p1);
      await pumpEventQueue();
      expect(p.offer!.status, SalonOfferStatus.trial);
      expect(p.validation!.state, SalonValidationState.pending);
      expect(p.timezone, 'Africa/Libreville');

      owner = () => Completer<http.Response>().future;
      unawaited(p.load(SalonId('provider_9')));
      expect(p.offer, isNull);
      expect(p.validation, isNull);
      expect(p.timezone, isNull);
    });

    test('the salon’s failure keeps its code', () async {
      salon = () async => json({'error': 'internal_error'}, 500);
      await p.load(p1);
      expect(p.errorCode, 'internal_error');
      expect(p.provider, isNull);
      salon = () async => json(salonRow(owner: kNoOwnerKey));
      await p.load(p1);
      expect((p.error, p.errorCode), (null, null));
    });

    test('`not_found` on the salon’s own read lets go of the one '
        'held', () async {
      await p.load(p1);
      await pumpEventQueue();
      expect(p.provider, isNotNull);
      expect(p.bookings, isNotNull, reason: 'the scenario');

      salon = () async => json({'error': 'not_found'}, 404);
      await p.load(p1);
      await pumpEventQueue();
      expect(p.errorCode, 'not_found');
      expect(p.error, isNotNull);
      expect(p.provider, isNull);
      expect(p.bookings, isNull);
      expect((p.offer, p.owner, p.validation), (null, null, null));
    });

    test('another salon’s id lets go of the bookings at once', () async {
      await p.load(p1);
      expect(p.bookings, isNotNull, reason: 'the scenario');
      final answer = Completer<http.Response>();
      salon = () => answer.future;
      final other = p.load(SalonId('provider_9'));
      expect(p.bookings, isNull);
      answer.complete(json(salonRow(id: 'provider_9')));
      await other;
    });

    test('an action’s answer for another salon writes nothing, and does not '
        'busy that one’s bar', () async {
      final answer = Completer<http.Response>();
      final p = AdminProviderDetailProvider(
        service: svc(
          MockClient((req) async {
            if (req.method == 'POST') return answer.future;
            final id = req.url.pathSegments[2];
            return req.url.path.endsWith('/validation')
                ? json(detailJson(id: id))
                : json(salonRow(id: id, name: 'Salon $id', owner: null));
          }),
        ),
      );
      await p.load(p1);
      final suspended = p.suspend(p1, 'abus');
      expect(p.acting, AdminSalonAction.suspend);

      await p.load(SalonId('provider_9'));
      expect(p.acting, isNull, reason: 'B’s bar');
      answer.complete(json(salonRow(name: 'Salon A', status: 'suspended')));
      expect(await suspended, isTrue, reason: 'the server did it');
      await pumpEventQueue();
      expect(p.provider!['name'], 'Salon provider_9');
      expect(p.provider!['status'], 'active');
      expect(p.actionError, isNull);
      expect(p.acting, isNull);
    });

    test('each action names itself while it is out', () async {
      await p.load(p1);
      await pumpEventQueue();
      final seen = <AdminSalonAction?>{};
      p.addListener(() => seen.add(p.acting));
      await p.feature(p1, true);
      await p.suspend(p1, 'abus');
      await p.restore(p1);
      await p.markPaid(p1, months: 1);
      expect(seen, containsAll(AdminSalonAction.values));
      expect(p.acting, isNull);
    });

    test('« Réessayer » with no salon asks nothing', () async {
      await p.retryView();
      expect(asked, isEmpty);
      expect(p.viewRead, AdminSalonViewRead.idle);
    });
  });
}
