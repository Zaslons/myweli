import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:myweli/core/constants/failure_messages.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/models/admin_client.dart';
import 'package:myweli/models/admin_provider_account_lookup.dart';
import 'package:myweli/models/admin_salon_offer.dart';
import 'package:myweli/models/admin_salon_owner.dart';
import 'package:myweli/models/admin_salon_validation.dart';
import 'package:myweli/models/salon_subscription.dart' show SalonOfferStatus;
import 'package:myweli/services/admin/admin_response.dart';

import 'admin_clients_fixtures.dart';
import 'admin_console.dart';
import 'admin_salons_fixtures.dart';
import 'fonts.dart';

/// The harness of the console's tests, tested: a scripted server that
/// answered the wrong thing would make every test above it pass or fail for
/// a reason that is not the console's
/// (docs/design/admin-salons-list-owner.md §8, « Console » item 0).
void main() {
  setUpAll(loadRealFonts);

  Future<ConsoleProviders> on(FakeAdminServer server) async =>
      ConsoleProviders(server, await signedInStore());

  List<String> ids(Map<String, dynamic>? page) => [
    for (final r in (page!['items'] as List).cast<Map<String, dynamic>>())
      r['id'] as String,
  ];

  group('GET /admin/providers', () {
    test(
      'one answer per (status, q, page); the default for the rest',
      () async {
        final server = FakeAdminServer()
          ..providersFor[(status: 'draft', q: '', page: 1)] = jsonResponse(
            providersPage(items: [salonRow(id: 'draft_1')], total: 51),
          )
          ..providersFor[(status: 'draft', q: '', page: 2)] = jsonResponse(
            providersPage(
              items: [salonRow(id: 'draft_51')],
              total: 51,
              page: 2,
            ),
          )
          ..providersFor[(status: null, q: 'divine', page: 1)] = jsonResponse(
            providersPage(items: [salonRow(id: 'found')]),
          );
        final p = await on(server);

        expect(ids((await p.service.providers(status: 'draft')).data), [
          'draft_1',
        ]);
        expect(
          ids((await p.service.providers(status: 'draft', page: 2)).data),
          ['draft_51'],
        );
        expect(ids((await p.service.providers(q: 'divine')).data), ['found']);
        // No entry for this query: the default answer.
        expect(ids((await p.service.providers(status: 'active')).data), [
          'provider_9',
        ]);

        expect(server.providersQueries, [
          (status: 'draft', q: '', page: 1),
          (status: 'draft', q: '', page: 2),
          (status: null, q: 'divine', page: 1),
          (status: 'active', q: '', page: 1),
        ]);
      },
    );

    test('a responder is asked first; null falls through', () async {
      final server = FakeAdminServer()
        ..providersFor[(status: null, q: '', page: 1)] = jsonResponse(
          providersPage(items: [salonRow(id: 'from_the_map')]),
        )
        ..providersResponder = (query) => query.q == 'zz'
            ? jsonResponse(providersPage(items: [], total: 0))
            : null;
      final p = await on(server);

      expect(ids((await p.service.providers(q: 'zz')).data), isEmpty);
      expect(ids((await p.service.providers()).data), ['from_the_map']);
    });

    test('every request is recorded with its whole web address', () async {
      final server = FakeAdminServer();
      final p = await on(server);
      await p.service.providers(status: 'draft', q: 'beauté divine', page: 3);

      expect(server.uris.single.path, '/admin/providers');
      expect(server.uris.single.queryParameters, {
        'page': '3',
        'pageSize': '50',
        'status': 'draft',
        'q': 'beauté divine',
      });
      expect(FakeAdminServer.queryOf(server.uris.single), (
        status: 'draft',
        q: 'beauté divine',
        page: 3,
      ));
    });

    test(
      'the default row carries its owner; a server from before does not',
      () async {
        Future<AdminSalonOwner> owner(FakeAdminServer server) async {
          final p = await on(server);
          final page = (await p.service.providers()).data!;
          return AdminSalonOwner.ofRow(
            (page['items'] as List).single as Map<String, dynamic>,
          );
        }

        expect(
          (await owner(FakeAdminServer())).contact!.email,
          'awa@example.com',
        );
        expect(
          await owner(FakeAdminServer(oldBackend: true)),
          AdminSalonOwner.unknown,
        );
      },
    );

    test('the fixtures: no key, null, an owner', () {
      expect(salonRow(owner: kNoOwnerKey).containsKey('owner'), isFalse);
      expect(salonRow(owner: null), containsPair('owner', null));
      expect(salonRow()['owner'], ownerJson());
      expect(suspendedSalonRow().containsKey('owner'), isFalse);
      expect(suspendedSalonRow(owner: kUsualOwner)['owner'], ownerJson());
      expect(salonRows(50), hasLength(50));
      expect(salonRows(2, from: 51).map((r) => r['id']), [
        'provider_51',
        'provider_52',
      ]);
    });
  });

  group('POST /admin/provider-accounts/lookup', () {
    test('answers the account; the address is in the body alone', () async {
      final server = FakeAdminServer();
      final p = await on(server);
      final res = await p.service.findProviderAccount('awa@example.com');

      expect(res.data, AdminProviderAccountLookup.fromJson(lookupJson()));
      expect(server.to(kLookupPath).single.method, 'POST');
      expect(server.lookupBodies, [
        {'email': 'awa@example.com'},
      ]);
      expect(server.uris.where((u) => '$u'.contains('@')), isEmpty);
    });

    test('scripted: no account', () async {
      final server = FakeAdminServer()
        ..lookup = jsonResponse({'error': 'not_found'}, 404);
      final p = await on(server);
      final res = await p.service.findProviderAccount('nobody@example.com');
      expect(AdminLookupFailure.ofCode(res.code), AdminLookupFailure.notFound);
    });

    test('another verb is refused, as the route does', () async {
      final server = FakeAdminServer();
      final res = await server.client.get(Uri.parse('http://x$kLookupPath'));
      expect(res.statusCode, 405);
    });
  });

  group('no answer at all', () {
    test('offline: every call is « Pas de connexion »', () async {
      final server = FakeAdminServer()..offline = true;
      final p = await on(server);

      final list = await p.service.providers();
      expect(list.code, 'network');
      expect(list.error, kNoConnectionMessage);
      final lookup = await p.service.findProviderAccount('awa@example.com');
      expect(
        AdminLookupFailure.ofCode(lookup.code),
        AdminLookupFailure.noConnection,
      );
      // Asked, and recorded: the request left.
      expect(server.to('/admin/providers'), hasLength(1));
      expect(server.lookupBodies, hasLength(1));

      server.offline = false;
      expect((await p.service.providers()).success, isTrue);
    });

    test('one path cut, the others answer; and it comes back', () async {
      final server = FakeAdminServer()..unreachable.add(kLookupPath);
      final p = await on(server);

      expect((await p.service.providers()).success, isTrue);
      expect(
        (await p.service.findProviderAccount('awa@example.com')).code,
        'network',
      );

      server.unreachable.remove(kLookupPath);
      expect(
        (await p.service.findProviderAccount('awa@example.com')).success,
        isTrue,
      );
    });

    test('a connection lost while a request is out', () async {
      final server = FakeAdminServer();
      final p = await on(server);
      final gate = Completer<void>();
      server.hold('/admin/providers', gate.future);

      final pending = p.service.providers();
      await Future<void>.delayed(Duration.zero);
      server.offline = true;
      gate.complete();

      expect((await pending).code, 'network');
    });
  });

  group('a request still out', () {
    test('holdWhere holds the one request it accepts, once', () async {
      final server = FakeAdminServer();
      final p = await on(server);
      final gate = Completer<void>();
      server.holdWhere(
        (r) => FakeAdminServer.queryOf(r.url).page == 2,
        gate.future,
      );

      var second = false;
      final late = p.service.providers(page: 2).then((r) {
        second = true;
        return r;
      });
      expect((await p.service.providers()).success, isTrue);
      expect((await p.service.providers(page: 3)).success, isTrue);
      expect(second, isFalse, reason: 'page 2 is still out');

      gate.complete();
      expect((await late).success, isTrue);
      // Once: the next page 2 is not held.
      expect((await p.service.providers(page: 2)).success, isTrue);
    });
  });

  group('`respond` — any route, scripted', () {
    test('wins over the fields; null lets the request through', () async {
      final server = FakeAdminServer()
        ..respond = (r) => r.url.path == '/admin/users'
            ? jsonResponse({'error': 'internal_error'}, 500)
            : null;
      final p = await on(server);

      expect((await p.service.clients()).success, isFalse);
      expect((await p.service.providers()).success, isTrue);
    });
  });

  group('the salon page’s fixture, provider_9', () {
    test('has its validation view: the same salon, with its owner', () async {
      final server = FakeAdminServer();
      final p = await on(server);
      final res = await p.service.salonValidationDetail(SalonId('provider_9'));

      expect(res.success, isTrue);
      final detail = res.data!;
      expect(detail.salon.id, 'provider_9');
      expect(detail.salon.name, suspendedSalonRow()['name']);
      expect(detail.salon.isSuspended, isTrue);
      expect(detail.owner!.email, 'awa@example.com');
      expect(detail.owner!.phone, '+2250707070707');
      expect(detail.owner!.reviewAccount, isFalse);
    });

    test('its owner can be changed, or taken away', () {
      SalonValidationDetail read(Map<String, dynamic> json) =>
          SalonValidationDetail.fromJson(json);

      final review = read(
        salonPageValidationJson(
          owner: {'email': 'review@example.com', 'reviewAccount': true},
        ),
      ).owner!;
      expect(review.email, 'review@example.com');
      expect(review.reviewAccount, isTrue);
      expect(review.phone, '+2250707070707', reason: 'the rest is kept');

      expect(read(salonPageValidationJson(noOwner: true)).owner, isNull);
    });

    test('a server from before B0.18 has no such route', () async {
      final p = await on(FakeAdminServer(oldBackend: true));
      final res = await p.service.salonValidationDetail(SalonId('provider_9'));
      expect(res.routeMissing, isTrue);
    });
  });

  group('the client routes', () {
    final one = ClientId('user_1');

    test('each answers, and keeps the body it was sent', () async {
      final server = FakeAdminServer();
      final s = (await on(server)).service;

      expect((await s.clientDetail(one)).data!.client.email, kClientEmail);
      expect((await s.findClient(kClientEmail)).data!.id, 'user_1');
      expect(server.clientLookupBodies, [
        {'email': kClientEmail},
      ]);

      final banned = (await s.banClient(one, reason: 'spam')).data!;
      expect(banned.client.isBanned, isTrue);
      expect(banned.lastSuspension!.liftedAt, isNull);
      expect(server.banBodies, [
        {'reason': 'spam'},
      ]);
      final back = (await s.unbanClient(ClientId('user_7'))).data!;
      expect((back.client.id, back.client.status), ('user_7', 'active'));
      expect(back.lastSuspension!.liftedAt, isNotNull);

      final erased = await s.eraseClient(
        one,
        confirmEmail: kClientEmail,
        reason: EraseReason.testAccount,
        password: 'typed-by-a-test',
      );
      expect(erased.success, isTrue);
      expect(server.eraseBodies.single.keys, [
        'confirmEmail',
        'reason',
        'password',
      ]);

      expect((await s.openDispute('a1', 'Acompte')).data, 'd1');
      expect(server.disputeBodies, [
        {'appointmentId': 'a1', 'reason': 'Acompte'},
      ]);
      expect((await s.disputeDetail('d1')).success, isTrue);
    });

    test('a client nobody scripted does not exist', () async {
      final s = (await on(FakeAdminServer())).service;
      expect((await s.clientDetail(ClientId('user_9'))).code, 'not_found');
    });

    test('a verb a route does not take is a 405, never « not found »: that '
        'one says the client is gone', () async {
      final server = FakeAdminServer();
      for (final (method, path) in [
        ('POST', '/admin/users'),
        ('GET', kClientLookupPath),
        ('GET', '/admin/users/user_1/ban'),
        ('GET', '/admin/users/user_1/unban'),
        ('POST', '/admin/users/user_1/erase'),
        ('DELETE', '/admin/users/user_1'),
        ('PUT', '/admin/disputes'),
        ('POST', '/admin/disputes/d1'),
      ]) {
        final res = await http.Response.fromStream(
          await server.client.send(
            http.Request(method, Uri.parse('http://admin.test$path')),
          ),
        );
        expect(res.statusCode, 405, reason: '$method $path');
        expect(res.body, contains('method_not_allowed'));
      }
    });
  });

  group('« Clients » and « Journal »', () {
    test('their stores read the scripted answers', () async {
      final server = FakeAdminServer()
        ..users = jsonResponse(
          clientsPage(
            items: [
              clientRow(),
              clientRow(id: 'user_2', status: 'banned'),
            ],
          ),
        )
        ..audit = jsonResponse(auditPage(total: 51))
        ..auditFor[2] = jsonResponse(
          auditPage(items: [auditEntry(id: 'audit_51')], total: 51, page: 2),
        );
      final p = await on(server);

      await p.users.load();
      expect(p.users.items.map((c) => c.id), ['user_1', 'user_2']);

      await p.audit.load();
      expect(p.audit.total, 51);
      expect(p.audit.hasNext, isTrue);
      p.audit.nextPage();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(p.audit.items.single['id'], 'audit_51');
      expect(
        server.to('/admin/audit').map((r) => r.url.queryParameters['page']),
        ['1', '2'],
      );
    });

    testWidgets('« Clients » draws on its route; a row opens the client’s '
        'page', (t) async {
      final server = FakeAdminServer();
      await pumpConsole(t, server, location: '/admin/users');

      expect(find.text('Clients'), findsWidgets);
      expect(find.text('Awa Koné'), findsOneWidget);
      expect(server.to('/admin/users'), hasLength(1));

      await t.tap(find.text('Awa Koné'));
      await t.pumpAndSettle();
      expect(find.text('Bannir'), findsOneWidget);
      expect(server.to('/admin/users/user_1'), hasLength(1));
    });

    testWidgets('« Journal » draws on its route, with its pager', (t) async {
      final server = FakeAdminServer()
        ..audit = jsonResponse(auditPage(total: 51));
      final p = await pumpConsole(t, server, location: '/admin/audit');

      expect(find.text('Journal'), findsWidgets);
      expect(find.text('Salon suspendu'), findsOneWidget);
      expect(find.text('Page 1'), findsOneWidget);
      expect(p.audit.hasNext, isTrue);
    });
  });

  group('the clipboard', () {
    testWidgets('holds what was written, to the character', (t) async {
      final clipboard = mockClipboard(t);
      expect(clipboard.text, isNull);

      await Clipboard.setData(const ClipboardData(text: 'awa@example.com'));
      await Clipboard.setData(const ClipboardData(text: '+2250707070707'));

      expect(clipboard.text, '+2250707070707');
      expect(clipboard.writes, ['awa@example.com', '+2250707070707']);
      expect(
        (await Clipboard.getData(Clipboard.kTextPlain))!.text,
        clipboard.text,
      );
    });

    testWidgets('told to refuse: the write throws, nothing is written', (
      t,
    ) async {
      final clipboard = mockClipboard(t)..refuse = true;

      await expectLater(
        Clipboard.setData(const ClipboardData(text: 'awa@example.com')),
        throwsA(isA<PlatformException>()),
      );
      expect(clipboard.text, isNull);
      expect(clipboard.writes, isEmpty);

      clipboard.refuse = false;
      await Clipboard.setData(const ClipboardData(text: 'awa@example.com'));
      expect(clipboard.text, 'awa@example.com');
    });
  });

  // docs/design/admin-salon-page-offer-payment.md §8, « Console » item 0.
  group('a salon’s page', () {
    test('one answer per id; an id with none does not exist', () async {
      final server = FakeAdminServer()
        ..providerDetail['provider_1'] = jsonResponse(salonRow());
      final p = await on(server);
      expect(
        (await p.service.providerDetail(SalonId('provider_1'))).data!['name'],
        'Beauté Divine',
      );
      expect(
        (await p.service.providerDetail(SalonId('provider_9'))).data!['name'],
        'Salon Suspendu',
      );
      expect(
        (await p.service.providerDetail(SalonId('provider_404'))).code,
        'not_found',
      );
    });

    test('suspend, feature and a payment answer, and are scripted', () async {
      final server = FakeAdminServer();
      final p = await on(server);
      const id = SalonId('provider_1');
      Future<AdminResponse<AdminSalonOffer>> pay() => p.service
          .markSubscriptionPaid(id, months: 3, expectedPaidUntil: null);

      final suspended = (await p.service.suspendProvider(id, 'abus')).data!;
      expect((suspended['id'], suspended['status']), (id, 'suspended'));
      for (final on in [true, false]) {
        expect((await p.service.featureProvider(id, on)).data!['featured'], on);
      }
      expect((await pay()).data!.status, SalonOfferStatus.paid);
      expect(server.paidBodies, [
        {'months': 3, 'expectedPaidUntil': null},
      ]);

      final no = jsonResponse({'error': 'forbidden'}, 403);
      server
        ..suspend = no
        ..feature = no
        ..paid = no;
      expect((await p.service.suspendProvider(id, 'abus')).code, 'forbidden');
      expect((await p.service.featureProvider(id, true)).code, 'forbidden');
      expect((await pay()).code, 'forbidden');
    });
  });

  test('a body is read as JSON; none is an empty object', () {
    final sent = http.Request('POST', Uri.parse('http://x$kLookupPath'))
      ..body = jsonEncode({'email': 'awa@example.com'});
    expect(FakeAdminServer.bodyOf(sent), {'email': 'awa@example.com'});
    expect(
      FakeAdminServer.bodyOf(http.Request('GET', Uri.parse('http://x/a'))),
      isEmpty,
    );
  });
}
