import 'dart:async';
import 'dart:convert';
import 'dart:io' show File;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/models/admin_client.dart';
import 'package:myweli/models/api_response.dart';
import 'package:myweli/models/salon_validation.dart';
import 'package:myweli/providers/admin/admin_auth_provider.dart';
import 'package:myweli/providers/admin/admin_provider_detail_provider.dart';
import 'package:myweli/providers/admin/admin_providers_provider.dart';
import 'package:myweli/providers/admin/admin_salon_validation_detail_provider.dart';
import 'package:myweli/providers/admin/admin_salon_validations_provider.dart';
import 'package:myweli/providers/admin/admin_user_detail_provider.dart';
import 'package:myweli/providers/admin/admin_users_provider.dart';
import 'package:myweli/services/admin/admin_service.dart';
import 'package:myweli/services/api/refreshing_http_client.dart';
import 'package:myweli/services/interfaces/session_store.dart';

import '../support/admin_clients_fixtures.dart';
import '../support/admin_salon_validation_fixtures.dart';
import '../support/admin_salons_fixtures.dart';
import '../support/dart_source.dart';

/// F3 in the admin console (docs/design/backend-session-end.md §3.7, §17): its
/// « Déconnexion » ends the session on the server, and a session that ended
/// without one sends the console back to its login. Before, every action on
/// every page answered « Session expirée ou hors ligne », and the only way out
/// was a sign-out of a session already gone.
final _session = jsonEncode({'token': 'a1', 'refreshToken': 'r1'});

void main() {
  late InMemorySessionStore store;
  late List<http.Request> asked;
  late Future<http.Response> Function(http.Request) server;
  late AdminService service;
  late AdminAuthProvider auth;

  http.Response json(Object body, [int status = 200]) =>
      http.Response(jsonEncode(body), status);

  setUp(() async {
    store = InMemorySessionStore();
    await store.save(_session);
    asked = [];
    server = (_) async => json({});
    service = AdminService(
      client: MockClient((req) {
        asked.add(req);
        return server(req);
      }),
      baseUrl: 'http://x',
      store: store,
    );
    auth = AdminAuthProvider(service: service);
    await auth.restore();
    expect(auth.isAuthenticated, isTrue, reason: 'the scenario');
  });
  tearDown(() => auth.dispose());

  group('« Déconnexion »', () {
    test(
      'the server ends the session while the browser still holds it',
      () async {
        String? storedWhenAsked;
        server = (_) async {
          storedWhenAsked = await store.read();
          return http.Response('', 204);
        };

        await auth.logout();

        final req = asked.single;
        expect('${req.method} ${req.url}', 'POST http://x/admin/auth/logout');
        expect(req.headers['content-type'], contains('application/json'));
        expect(jsonDecode(req.body), {'refreshToken': 'r1'});
        expect(storedWhenAsked, _session);
        expect(await store.read(), isNull);
        expect(auth.isAuthenticated, isFalse);
        expect(auth.sessionExpired, isFalse, reason: 'they asked for it');
      },
    );

    for (final (why, answer) in <(String, Future<http.Response> Function())>[
      ('a 500', () async => http.Response('', 500)),
      ('no answer', () async => throw http.ClientException('offline')),
    ]) {
      test('$why: signed out here all the same', () async {
        server = (_) => answer();
        await auth.logout();
        expect(await store.read(), isNull);
        expect(auth.isAuthenticated, isFalse);
      });
    }

    // `testWidgets` for its clock: nothing is drawn.
    testWidgets('says it is working, five seconds at most; a second press is '
        'the same sign-out', (tester) async {
      server = (_) => Completer<http.Response>().future;
      unawaited(auth.logout());
      expect(auth.isSigningOut, isTrue);
      unawaited(auth.logout());

      await tester.pump(kLogoutTimeout - const Duration(milliseconds: 1));
      expect(auth.isSigningOut, isTrue);
      expect(auth.isAuthenticated, isTrue);
      expect(asked, hasLength(1));
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump();

      expect(auth.isSigningOut, isFalse);
      expect(auth.isAuthenticated, isFalse);
    });
  });

  group('a session that ended without one → the login, and why', () {
    final refused = json({'error': 'refresh_invalid'}, 401);
    final expired = json({'error': 'unauthorized'}, 401);

    Future<void> ends() async {
      await pumpEventQueue();
      expect(auth.isAuthenticated, isFalse);
      expect(auth.sessionExpired, isTrue);
    }

    test('the server refuses to renew it (30 minutes unused, 12 hours, the '
        'admin disabled)', () async {
      server = (req) async =>
          req.url.path == '/admin/auth/refresh' ? refused : expired;

      final res = await service.overview();

      expect(res.error, 'Veuillez vous reconnecter.');
      await ends();
      expect(await store.read(), isNull);
    });

    test('the same from a typed call (the salon queue)', () async {
      server = (req) async =>
          req.url.path == '/admin/auth/refresh' ? refused : expired;

      final res = await service.salonValidationQueue(
        state: SalonValidationState.pending,
      );

      expect(res.error, 'Veuillez vous reconnecter.');
      await ends();
    });

    // Each verb goes its own way to the server.
    for (final (verb, write)
        in <(String, Future<ApiResponse<Object>> Function(AdminService))>[
          ('POST', (s) => s.approveKyc('acc_1')),
          (
            'PUT',
            (s) => s.setClientVersionFloor(
              appId: 'consumer',
              platform: 'ios',
              minimumBuild: 1,
              recommendedBuild: 2,
              updateUrl: null,
            ),
          ),
        ]) {
      test('the same from a write ($verb)', () async {
        server = (req) async =>
            req.url.path == '/admin/auth/refresh' ? refused : expired;

        final res = await write(service);

        expect(asked.first.method, verb, reason: 'the scenario');
        expect(res.error, 'Veuillez vous reconnecter.');
        await ends();
      });
    }

    test(
      'another tab signed out: the next action finds nothing stored',
      () async {
        await store.clear();

        final res = await service.overview();

        expect(asked, isEmpty);
        expect(res.code, 'unauthorized');
        expect(res.error, 'Veuillez vous reconnecter.');
        await ends();
      },
    );

    test('another tab signed out while a request was out', () async {
      server = (_) async {
        await store.clear();
        return expired;
      };
      await service.overview();
      await ends();
    });

    test('another tab signed out: seen on coming back to this one', () async {
      await store.clear();
      await auth.recheck();
      await ends();
      expect(asked, isEmpty);
    });

    test('the sentence stays through a wrong password, and goes with a '
        'sign-in', () async {
      await store.clear();
      await auth.recheck();

      server = (_) async => json({}, 401);
      expect(await auth.login('a@myweli.ci', 'non'), isFalse);
      expect(auth.sessionExpired, isTrue);
      server = (_) async => json({'accessToken': 'a2', 'refreshToken': 'r2'});
      expect(await auth.login('a@myweli.ci', 'oui'), isTrue);
      expect(auth.sessionExpired, isFalse);
      expect(auth.isAuthenticated, isTrue);
    });
  });

  group('what is no ending', () {
    Future<void> stays() async {
      await pumpEventQueue();
      expect(auth.isAuthenticated, isTrue);
      expect(auth.sessionExpired, isFalse);
      expect(await store.read(), _session);
    }

    test('nothing answers: « Pas de connexion »', () async {
      server = (_) async => throw http.ClientException('offline');
      final res = await service.overview();
      expect(res.code, 'network');
      expect(res.error, 'Pas de connexion. Réessayez.');
      await stays();
    });

    // It may have been recorded. Confirming again is safe, because the same
    // paid-until date goes with it — and nothing here says « Réessayez ».
    test('a payment with no answer says it may have been recorded', () async {
      server = (_) async => throw http.ClientException('offline');
      final res = await service.markSubscriptionPaid(
        SalonId('s1'),
        months: 3,
        expectedPaidUntil: null,
      );
      expect(res.success, isFalse);
      expect(res.code, 'network');
      expect(
        res.error,
        'Pas de connexion. Le paiement a peut-être été enregistré. Vous '
        'pouvez confirmer de nouveau : il ne sera pas compté deux fois.',
      );
      expect(res.error, isNot(contains('Réessayez')));
      await stays();
    });

    test('CONTROL: refused, it says what the server said', () async {
      server = (_) async => json({'error': 'not_found'}, 404);
      final res = await service.markSubscriptionPaid(
        SalonId('s1'),
        months: 3,
        expectedPaidUntil: null,
      );
      expect(res.error, 'Introuvable.');
    });

    test('the server is too busy to renew it', () async {
      server = (req) async =>
          json({}, req.url.path == '/admin/auth/refresh' ? 429 : 401);
      final res = await service.overview();
      expect(res.error, 'Une erreur est survenue.');
      await stays();
    });

    test('a request refused although the session was just renewed', () async {
      server = (req) async => req.url.path == '/admin/auth/refresh'
          ? json({'accessToken': 'a2', 'refreshToken': 'r2'})
          : json({'error': 'unauthorized'}, 401);
      await service.overview();
      await pumpEventQueue();
      expect(auth.isAuthenticated, isTrue);
      expect(auth.sessionExpired, isFalse);
      expect(await store.read(), contains('r2'));
    });

    test('coming back to a tab still signed in', () async {
      await auth.recheck();
      await stays();
    });

    test('a refusal heard while signing out is that same way out', () async {
      final hold = Completer<http.Response>();
      server = (req) => switch (req.url.path) {
        '/admin/auth/logout' => hold.future,
        '/admin/auth/refresh' => Future.value(json({}, 401)),
        _ => Future.value(json({}, 401)),
      };
      final out = auth.logout();
      await service.overview();
      await auth.recheck();
      await pumpEventQueue();
      expect(auth.sessionExpired, isFalse);

      hold.complete(http.Response('', 204));
      await out;
      expect(auth.isAuthenticated, isFalse);
      expect(auth.sessionExpired, isFalse);
    });

    test(
      'a page that loads while nobody is signed in (the first visit)',
      () async {
        final empty = AdminService(
          client: MockClient((_) async => json({})),
          baseUrl: 'http://x',
          store: InMemorySessionStore(),
        );
        final visitor = AdminAuthProvider(service: empty);
        await empty.overview();
        await visitor.restore();
        await empty.overview();
        await pumpEventQueue();
        expect(visitor.isAuthenticated, isFalse);
        expect(visitor.sessionExpired, isFalse);
        visitor.dispose();
      },
    );
  });

  // B20.1 — docs/design/admin-salons-list-owner.md §6 « The session's end »,
  // §8 « Console » item 9. The Salons list and a salon's page are app-wide
  // stores that hold owners' addresses and phones: when the session ends —
  // « Déconnexion », or the server's word — they hold nothing.
  group('the stores that hold owners’ contacts are emptied', () {
    final refused = json({'error': 'refresh_invalid'}, 401);
    final expired = json({'error': 'unauthorized'}, 401);
    final p1 = SalonId('provider_1');

    late AdminProvidersProvider list;
    late AdminProviderDetailProvider page;

    /// The console's routes, answering: a list of 120 salons with their
    /// owners, a salon, its owner.
    Future<http.Response> answering(http.Request req) async =>
        switch (req.url.path) {
          '/admin/providers' => json(
            providersPage(items: salonRows(50), total: 120),
          ),
          '/admin/providers/provider_1' => json({
            ...salonRow(owner: kNoOwnerKey),
            'bookings': salonBookingsJson(),
          }),
          '/admin/salons/provider_1/validation' => json(detailJson()),
          '/admin/auth/logout' => http.Response('', 204),
          _ => json(salonRow(status: 'suspended', owner: kNoOwnerKey)),
        };

    /// Both stores full, and far from their first state: a tab, a search,
    /// page 2, a failed refresh's line; a salon, its bookings, its owner.
    Future<void> fill() async {
      server = answering;
      list = AdminProvidersProvider(service: service, auth: auth);
      page = AdminProviderDetailProvider(service: service, auth: auth);
      addTearDown(list.dispose);
      addTearDown(page.dispose);
      list.setTab(AdminSalonsTab.active);
      expect(list.search('divine'), isTrue);
      await pumpEventQueue();
      list.nextPage();
      await pumpEventQueue();
      server = (req) async => req.url.path == '/admin/providers'
          ? throw http.ClientException('offline')
          : answering(req);
      await list.load();
      server = answering;
      await page.load(p1);
      await pumpEventQueue();

      expect(list.items, hasLength(50), reason: 'the scenario');
      expect(list.items.first['owner'], isNotNull);
      expect((list.page, list.total, list.query), (2, 120, 'divine'));
      expect(list.refreshError, isNotNull);
      expect(page.provider, isNotNull);
      expect(page.bookings, isNotNull);
      expect(page.owner!.email, 'awa@example.com');
      expect(page.offer, isNotNull);
      expect(page.validation, isNotNull);
    }

    void holdNothing() {
      expect(list.items, isEmpty);
      expect((list.page, list.total, list.query), (1, 0, ''));
      expect(list.tab, AdminSalonsTab.all);
      expect(list.error, isNull);
      expect(list.refreshError, isNull);
      expect(list.actionError, isNull);
      expect(list.lastRestore, isNull);
      expect(list.isLoading, isFalse);
      expect(list.hasAnswer, isFalse);
      expect(list.isRefreshing, isFalse);
      expect(list.acting, isFalse);
      expect((list.hasPrev, list.hasNext), (false, false));

      expect(page.id, isNull);
      expect(page.provider, isNull);
      expect(page.bookings, isNull);
      expect(page.owner, isNull);
      expect(page.viewRead, AdminSalonViewRead.idle);
      expect(page.viewError, isNull);
      expect(page.error, isNull);
      expect(page.actionError, isNull);
      expect(page.lastRestore, isNull);
      expect(page.isLoading, isFalse);
      expect(page.acting, isNull);
      expect((page.offer, page.validation), (null, null));
      expect((page.timezone, page.errorCode), (null, null));
      expect(page.offerInDoubt, isNull);
    }

    test('after « Déconnexion »', () async {
      await fill();
      var listTold = 0;
      var pageTold = 0;
      list.addListener(() => listTold++);
      page.addListener(() => pageTold++);

      await auth.logout();

      expect(auth.isAuthenticated, isFalse);
      holdNothing();
      expect((listTold, pageTold), (1, 1), reason: 'each screen is told once');
    });

    test('after the server ended the session', () async {
      await fill();
      server = (req) async =>
          req.url.path == '/admin/auth/refresh' ? refused : expired;

      await service.overview(); // any action of any page
      await pumpEventQueue();

      expect(auth.sessionExpired, isTrue);
      holdNothing();
    });

    test('after another tab signed out, seen on coming back', () async {
      await fill();
      await store.clear();
      await auth.recheck();
      expect(auth.sessionExpired, isTrue);
      holdNothing();
    });

    test('CONTROL: while the session lasts they keep what they hold — a '
        'wrong password elsewhere, a recheck, are no ending', () async {
      await fill();
      await auth.recheck();
      auth.notifyListeners();
      expect(list.items, hasLength(50));
      expect(page.owner, isNotNull);
    });

    test('CONTROL: nobody signed in (a screen pumped alone, its auth '
        'provider never restored) — its news empties nothing', () async {
      server = answering;
      final nobody = AdminAuthProvider(service: service);
      addTearDown(nobody.dispose);
      expect(nobody.isAuthenticated, isFalse, reason: 'the scenario');
      list = AdminProvidersProvider(service: service, auth: nobody);
      page = AdminProviderDetailProvider(service: service, auth: nobody);
      addTearDown(list.dispose);
      addTearDown(page.dispose);
      await list.load();
      await page.load(p1);
      await pumpEventQueue();

      nobody.notifyListeners();
      expect(list.items, hasLength(50));
      expect(page.owner, isNotNull);
    });

    test('a read still out when the session ends is nobody’s: the list, '
        'the salon, its owner', () async {
      await fill();
      final lists = Completer<http.Response>();
      final salons = Completer<http.Response>();
      final owners = Completer<http.Response>();
      server = (req) => switch (req.url.path) {
        '/admin/providers' => lists.future,
        '/admin/providers/provider_1' => salons.future,
        '/admin/salons/provider_1/validation' => owners.future,
        _ => answering(req),
      };
      asked.clear();
      final refreshed = list.refresh();
      unawaited(page.load(p1));
      await pumpEventQueue();
      expect(asked, hasLength(3), reason: 'the scenario: all three are out');

      await auth.logout();
      holdNothing();

      lists.complete(json(providersPage(items: salonRows(50), total: 120)));
      salons.complete(json(salonRow(owner: kNoOwnerKey)));
      owners.complete(json(detailJson()));
      expect(await refreshed, isFalse);
      await pumpEventQueue();
      holdNothing();
    });

    test('an action still out when the session ends writes nothing, and '
        'asks for nothing more', () async {
      await fill();
      final suspension = Completer<http.Response>();
      final lift = Completer<http.Response>();
      server = (req) => switch (req.url.path) {
        '/admin/providers/provider_1/suspend' => suspension.future,
        '/admin/providers/provider_1/restore' => lift.future,
        _ => answering(req),
      };
      final suspended = list.suspend(p1, 'abus');
      final lifted = page.restore(p1);
      await pumpEventQueue();
      expect(
        (list.acting, page.acting),
        (true, AdminSalonAction.restore),
        reason: 'the scenario',
      );

      await auth.logout();
      holdNothing();
      asked.clear();

      // Each would have succeeded.
      suspension.complete(
        json(salonRow(status: 'suspended', owner: kNoOwnerKey)),
      );
      lift.complete(json({'status': 'active', 'reason': null}));
      expect(await suspended, isFalse);
      expect(await lifted, isFalse);
      await pumpEventQueue();
      holdNothing();
      expect(asked, isEmpty, reason: 'no re-read for a session that is over');
    });

    test('the next session starts from nothing, and fills again', () async {
      await fill();
      await auth.logout();
      server = (req) async => req.url.path == '/admin/auth/login'
          ? json({'accessToken': 'a2', 'refreshToken': 'r2'})
          : answering(req);
      expect(await auth.login('admin@example.com', 'oui'), isTrue);
      holdNothing();

      await list.load();
      await page.load(p1);
      await pumpEventQueue();
      expect(list.items, hasLength(50));
      expect(page.owner, isNotNull);

      // And that session's end empties them again.
      await auth.logout();
      holdNothing();
    });

    test('a store disposed no longer hears the session', () async {
      server = answering;
      final gone = AdminProvidersProvider(service: service, auth: auth);
      final gonePage = AdminProviderDetailProvider(
        service: service,
        auth: auth,
      );
      gone.dispose();
      gonePage.dispose();
      // A store that still listened would be told to empty itself, and a
      // disposed notifier that notifies is an error — one the auth provider
      // reports rather than throws.
      final reported = <FlutterErrorDetails>[];
      final before = FlutterError.onError;
      FlutterError.onError = reported.add;
      addTearDown(() => FlutterError.onError = before);
      await auth.logout();
      expect(auth.isAuthenticated, isFalse);
      expect(reported, isEmpty);
    });

    // `MyweliAdminApp` runs on the real service, which no test can answer
    // for: the wiring is read in its source.
    test(
      'the console gives the stores that hold a contact its auth provider',
      () {
        final src = stripDartComments(
          File('lib/main_admin.dart').readAsStringSync(),
        );
        for (final ctor in [
          'AdminProvidersProvider(',
          'AdminProviderDetailProvider(',
          'AdminUsersProvider(',
          'AdminUserDetailProvider(',
        ]) {
          expect(ctor.allMatches(src), hasLength(1), reason: ctor);
          final start = src.indexOf(ctor);
          var depth = 0;
          var end = src.indexOf('(', start);
          do {
            if (src[end] == '(') depth++;
            if (src[end] == ')') depth--;
            end++;
          } while (depth > 0);
          expect(
            src.substring(start, end),
            contains('auth: ctx.read<AdminAuthProvider>()'),
            reason: ctor,
          );
        }
      },
    );
  });

  // Decision 356 (2026-12-22): « Salons à valider » and a request's page
  // hold the same contact, in stores that live as long, and are emptied the
  // same way (docs/design/admin-salons-list-owner.md §6). Their wiring in
  // `main_admin.dart` is read by test/infra/admin_session_end_guard_test.dart.
  group('« Salons à valider » and a request’s page are emptied too', () {
    final refused = json({'error': 'refresh_invalid'}, 401);
    final expired = json({'error': 'unauthorized'}, 401);
    const p1 = SalonId('provider_1');
    const queuePath = '/admin/salon-validations';
    const view = '/admin/salons/provider_1/validation';

    late AdminSalonValidationsProvider queue;
    late AdminSalonValidationDetailProvider page;

    /// The console's routes, answering: 120 requests with their owners'
    /// addresses, one request, and a decision the server refuses.
    Future<http.Response> answering(http.Request req) async =>
        switch (req.url.path) {
          queuePath => json(
            queuePage(
              items: [
                for (var i = 1; i <= 50; i++) queueItem(id: 'provider_$i'),
              ],
              total: 120,
            ),
          ),
          view => json(detailJson()),
          '$view/approve' => json({
            'error': 'incomplete',
            'missing': ['photos'],
          }, 409),
          '/admin/auth/logout' => http.Response('', 204),
          _ => json({}),
        };

    void make() {
      queue = AdminSalonValidationsProvider(service: service, auth: auth);
      page = AdminSalonValidationDetailProvider(
        service: service,
        queue: queue,
        auth: auth,
      );
      addTearDown(queue.dispose);
      addTearDown(page.dispose);
    }

    /// Both stores full, and far from their first state: another tab,
    /// page 2; a request, and the sentence of a decision the server refused.
    Future<void> fill() async {
      server = answering;
      make();
      queue.setTab(SalonValidationState.refused);
      await pumpEventQueue();
      queue.nextPage();
      await pumpEventQueue();
      await page.load(p1);
      expect(await page.approve(p1), isFalse, reason: 'the scenario');
      await pumpEventQueue();

      expect(queue.items, hasLength(50), reason: 'the scenario');
      expect(queue.items.first.ownerContact, 'awa@example.com');
      expect((queue.page, queue.total), (2, 120));
      expect(queue.tab, SalonValidationState.refused);
      expect(queue.hasAnswer, isTrue);
      expect(page.id, p1);
      expect(page.detail!.owner!.email, 'awa@example.com');
      expect(page.actionError, isNotNull);
      expect(page.actionCode, 'incomplete');
      expect(page.actionMissing, ['photos']);
    }

    void holdNothing() {
      expect(queue.items, isEmpty);
      expect((queue.page, queue.total), (1, 0));
      expect(queue.tab, SalonValidationState.pending);
      expect(queue.error, isNull);
      expect(queue.unavailable, isFalse);
      expect(queue.isLoading, isFalse);
      expect(queue.hasAnswer, isFalse, reason: 'nothing asked yet');
      expect((queue.hasPrev, queue.hasNext), (false, false));

      expect(page.id, isNull);
      expect(page.detail, isNull);
      expect(page.error, isNull);
      expect(page.errorCode, isNull);
      expect(page.unavailable, isFalse);
      expect(page.isLoading, isFalse);
      expect(page.acting, isFalse);
      expect(page.actionError, isNull);
      expect(page.actionCode, isNull);
      expect(page.actionMissing, isEmpty);
    }

    test('after « Déconnexion »', () async {
      await fill();
      var queueTold = 0;
      var pageTold = 0;
      queue.addListener(() => queueTold++);
      page.addListener(() => pageTold++);

      await auth.logout();

      expect(auth.isAuthenticated, isFalse);
      holdNothing();
      expect((queueTold, pageTold), (1, 1), reason: 'each screen is told once');
    });

    test('after the server ended the session', () async {
      await fill();
      server = (req) async =>
          req.url.path == '/admin/auth/refresh' ? refused : expired;

      await service.overview(); // any action of any page
      await pumpEventQueue();

      expect(auth.sessionExpired, isTrue);
      holdNothing();
    });

    test('after another tab signed out, seen on coming back', () async {
      await fill();
      await store.clear();
      await auth.recheck();
      expect(auth.sessionExpired, isTrue);
      holdNothing();
    });

    test('CONTROL: while the session lasts they keep what they hold', () async {
      await fill();
      await auth.recheck();
      auth.notifyListeners();
      expect(queue.items, hasLength(50));
      expect(queue.tab, SalonValidationState.refused);
      expect(page.detail, isNotNull);
      expect(page.actionError, isNotNull);
    });

    test('a failed read’s sentence goes too', () async {
      server = (req) async => switch (req.url.path) {
        queuePath || view => json({'error': 'internal_error'}, 500),
        _ => answering(req),
      };
      make();
      await queue.load();
      await page.load(p1);
      expect(queue.hasAnswer, isTrue, reason: 'a refusal is an answer');
      expect(queue.error, isNotNull, reason: 'the scenario');
      expect(page.error, isNotNull, reason: 'the scenario');
      expect(page.errorCode, 'internal_error', reason: 'the scenario');

      await auth.logout();
      holdNothing();
    });

    test('« not available yet » (a server older than the console) goes '
        'too', () async {
      server = (req) async => switch (req.url.path) {
        queuePath || view => http.Response('Route not found', 404),
        _ => answering(req),
      };
      make();
      await queue.load();
      await page.load(p1);
      expect(
        (queue.unavailable, page.unavailable),
        (true, true),
        reason: 'the scenario',
      );

      await auth.logout();
      holdNothing();
    });

    test('a read still out when the session ends is nobody’s: the queue, '
        'the request', () async {
      await fill();
      final queues = Completer<http.Response>();
      final views = Completer<http.Response>();
      server = (req) => switch (req.url.path) {
        queuePath => queues.future,
        view => views.future,
        _ => answering(req),
      };
      asked.clear();
      unawaited(queue.load());
      unawaited(page.load(p1));
      await pumpEventQueue();
      expect(asked, hasLength(2), reason: 'the scenario: both are out');
      expect((queue.isLoading, page.isLoading), (true, true));

      await auth.logout();
      holdNothing();

      queues.complete(json(queuePage(total: 120)));
      views.complete(json(detailJson()));
      await pumpEventQueue();
      holdNothing();
    });

    test('a decision still out when the session ends writes nothing, and '
        'asks for nothing more', () async {
      await fill();
      final decision = Completer<http.Response>();
      server = (req) =>
          req.url.path == '$view/approve' ? decision.future : answering(req);
      final decided = page.approve(p1);
      await pumpEventQueue();
      expect(page.acting, isTrue, reason: 'the scenario');

      await auth.logout();
      holdNothing();
      asked.clear();

      // It would have succeeded.
      decision.complete(
        json({
          'salonStatus': 'active',
          'validation': validationJson(state: 'approved', wentLive: true),
        }),
      );
      expect(await decided, isFalse);
      await pumpEventQueue();
      holdNothing();
      expect(asked, isEmpty, reason: 'no re-read for a session that is over');
      expect(auth.sessionExpired, isFalse, reason: 'it was a plain sign-out');
    });

    test('the next session starts from nothing, and fills again', () async {
      await fill();
      await auth.logout();
      server = (req) async => req.url.path == '/admin/auth/login'
          ? json({'accessToken': 'a2', 'refreshToken': 'r2'})
          : answering(req);
      expect(await auth.login('admin@example.com', 'oui'), isTrue);
      holdNothing();

      await queue.load();
      await page.load(p1);
      expect(queue.items, hasLength(50));
      expect(page.detail!.owner, isNotNull);

      // And that session's end empties them again.
      await auth.logout();
      holdNothing();
    });

    // A store is app-wide and is not disposed while the console runs; a
    // test's teardown does it. What is still out then is nobody's either.
    test('a store disposed with an answer still out: it writes nothing, '
        'asks nothing and tells nobody', () async {
      await fill();
      final queues = Completer<http.Response>();
      final decision = Completer<http.Response>();
      server = (req) => switch (req.url.path) {
        queuePath => queues.future,
        '$view/approve' => decision.future,
        _ => answering(req),
      };
      unawaited(queue.load());
      final decided = page.approve(p1);
      await pumpEventQueue();
      expect((queue.isLoading, page.acting), (true, true), reason: 'scenario');

      final lone = AdminSalonValidationsProvider(service: service);
      final gonePage = AdminSalonValidationDetailProvider(
        service: service,
        queue: lone,
      );
      addTearDown(lone.dispose);
      await gonePage.load(p1);
      final goneDecided = gonePage.approve(p1);
      await pumpEventQueue();
      final goneQueue = AdminSalonValidationsProvider(service: service);
      unawaited(goneQueue.load());
      await pumpEventQueue();

      final reported = <FlutterErrorDetails>[];
      final before = FlutterError.onError;
      FlutterError.onError = reported.add;
      addTearDown(() => FlutterError.onError = before);
      gonePage.dispose();
      goneQueue.dispose();
      asked.clear();

      // Each would have succeeded.
      queues.complete(json(queuePage(total: 120)));
      decision.complete(
        json({
          'salonStatus': 'active',
          'validation': validationJson(state: 'approved', wentLive: true),
        }),
      );
      expect(await goneDecided, isFalse);
      await pumpEventQueue();
      expect(reported, isEmpty, reason: 'a disposed notifier that notifies');
      // The live stores of the same session did take theirs: a control that
      // the answers were good ones.
      expect(await decided, isTrue);
      await pumpEventQueue();
      expect(
        asked.where((r) => r.url.path == view),
        hasLength(1),
        reason: 'the live page’s re-read, and none for the disposed one',
      );
    });

    test('a store disposed no longer hears the session', () async {
      server = answering;
      final gone = AdminSalonValidationsProvider(service: service, auth: auth);
      final gonePage = AdminSalonValidationDetailProvider(
        service: service,
        auth: auth,
      );
      gone.dispose();
      gonePage.dispose();
      // A store that still listened would be told to empty itself, and a
      // disposed notifier that notifies is an error — one the auth provider
      // reports rather than throws.
      final reported = <FlutterErrorDetails>[];
      final before = FlutterError.onError;
      FlutterError.onError = reported.add;
      addTearDown(() => FlutterError.onError = before);
      await auth.logout();
      expect(auth.isAuthenticated, isFalse);
      expect(reported, isEmpty);
    });
  });

  // docs/design/admin-clients-page-erase.md §5.2, §6.9: a client's address and
  // phone, in two stores that outlive their screens. An erase whose end comes
  // after the session's is in admin_client_store_test.dart.
  group('the stores that hold clients’ contacts are emptied', () {
    final id = ClientId('user_1');
    late AdminUsersProvider list;
    late AdminUserDetailProvider page;

    Future<http.Response> answering(http.Request req) async =>
        switch (req.url.path) {
          '/admin/users' => json(
            clientsPage(items: clientRows(50), total: 120),
          ),
          '/admin/auth/logout' => http.Response('', 204),
          _ => json(clientDetailJson(openDisputes: [openDisputeJson()])),
        };

    /// Both full, and far from their first state: a tab, a search, page 2, a
    /// failed refresh's line, an erase to say on the list; a client.
    Future<void> fill() async {
      server = answering;
      list = AdminUsersProvider(service: service, auth: auth);
      page = AdminUserDetailProvider(service: service, auth: auth);
      addTearDown(list.dispose);
      addTearDown(page.dispose);
      list.setTab(AdminUsersTab.active);
      expect(list.search('awa'), isTrue);
      await pumpEventQueue();
      list.nextPage();
      await pumpEventQueue();
      list.forget(ClientId('user_50'));
      server = (_) async => throw http.ClientException('offline');
      await list.load();
      server = answering;
      await page.load(id);

      expect(list.items, hasLength(49), reason: 'the scenario');
      expect((list.page, list.total, list.query), (2, 119, 'awa'));
      expect(list.refreshError, isNotNull);
      expect(page.detail!.client.email, kClientEmail);
    }

    void holdNothing() {
      expect(list.items, isEmpty);
      expect((list.page, list.total, list.query), (1, 0, ''));
      expect(list.tab, AdminUsersTab.all);
      expect((list.error, list.refreshError), (null, null));
      expect((list.isLoading, list.hasAnswer), (false, false));
      expect(list.isRefreshing, isFalse);

      expect((page.id, page.detail), (null, null));
      expect((page.error, page.errorCode), (null, null));
      expect(page.refreshError, isNull);
      expect((page.isLoading, page.isRefreshing), (false, false));
      expect((page.acting, page.checking), (null, false));
      expect(page.eraseBlock, EraseBlock.notLoaded);
    }

    test('after « Déconnexion », and no focus is owed to the list', () async {
      await fill();
      await auth.logout();
      holdNothing();
      expect(list.takeForgotten(), isFalse);
    });

    test('after another tab signed out, seen on coming back', () async {
      await fill();
      await store.clear();
      await auth.recheck();
      holdNothing();
    });

    test('a read still out when the session ends is nobody’s', () async {
      await fill();
      final lists = Completer<http.Response>();
      final pages = Completer<http.Response>();
      server = (req) => switch (req.url.path) {
        '/admin/users' => lists.future,
        '/admin/users/user_1' => pages.future,
        _ => answering(req),
      };
      asked.clear();
      final refreshed = list.refresh();
      final read = page.refresh();
      await pumpEventQueue();
      expect(asked, hasLength(2), reason: 'the scenario: both are out');

      await auth.logout();
      holdNothing();
      lists.complete(json(clientsPage(items: clientRows(50), total: 120)));
      pages.complete(json(clientDetailJson()));
      expect((await refreshed, await read), (false, false));
      await pumpEventQueue();
      holdNothing();
    });

    test('the next session starts from nothing, and fills again', () async {
      await fill();
      await auth.logout();
      server = (req) async => req.url.path == '/admin/auth/login'
          ? json({'accessToken': 'a2', 'refreshToken': 'r2'})
          : answering(req);
      expect(await auth.login('admin@example.com', 'oui'), isTrue);
      holdNothing();
      await list.load();
      await page.load(id);
      expect(list.items, hasLength(50));
      expect(page.detail, isNotNull);
    });

    test('a store disposed no longer hears the session', () async {
      final gone = AdminUsersProvider(service: service, auth: auth);
      final gonePage = AdminUserDetailProvider(service: service, auth: auth);
      gone.dispose();
      gonePage.dispose();
      final reported = <FlutterErrorDetails>[];
      final before = FlutterError.onError;
      FlutterError.onError = reported.add;
      addTearDown(() => FlutterError.onError = before);
      server = answering;
      await auth.logout();
      expect(reported, isEmpty);
    });
  });

  group('what is stored cannot be used', () {
    Future<AdminAuthProvider> opened(SessionStore broken) async {
      final p = AdminAuthProvider(
        service: AdminService(
          client: MockClient((_) async => json({})),
          baseUrl: 'http://x',
          store: broken,
        ),
      );
      addTearDown(p.dispose);
      await p.restore();
      return p;
    }

    test('no token in it: signed out, not offline for ever', () async {
      final empty = InMemorySessionStore();
      await empty.save('{"refreshToken":"r1"}');
      final p = await opened(empty);
      expect(p.isAuthenticated, isFalse);
      expect(p.restoring, isFalse);
    });

    test('it cannot be read: the login, not an endless wait', () async {
      final p = await opened(_Unreadable());
      expect(p.isAuthenticated, isFalse);
      expect(p.restoring, isFalse);
    });
  });
}

class _Unreadable extends InMemorySessionStore {
  @override
  Future<String?> read() async => throw StateError('storage');
}
