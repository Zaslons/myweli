import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:myweli/core/constants/failure_messages.dart';
import 'package:myweli/core/utils/salon_id.dart';
import 'package:myweli/models/admin_salon_owner.dart';
import 'package:myweli/providers/admin/admin_providers_provider.dart';
import 'package:myweli/providers/admin/admin_users_provider.dart';
import 'package:myweli/services/admin/admin_service.dart';
import 'package:myweli/services/interfaces/session_store.dart';

import '../support/admin_salons_fixtures.dart';

/// The Salons list's store (B20.1 —
/// docs/design/admin-salons-list-owner.md §2.5 « States of the list », §5.2,
/// §8 « Console » items 4 and 5): four tabs set by status, the pager, the
/// search that never sends an address, rows that leave with their query and
/// stay through a refresh, and a row's action that keeps the row's owner.
///
/// On a `MockClient`, as `admin_salon_validation_providers_test.dart` tests
/// the queue. The session's end is in `admin_session_end_test.dart`.
class _Server {
  final requests = <http.Request>[];

  /// `GET /admin/providers`, by its query.
  Future<http.Response> Function(Map<String, String> query) list = (_) async =>
      _json(providersPage());

  /// Every other route: a row's action.
  Future<http.Response> Function(http.Request request) action = (_) async =>
      _json({'error': 'not_found'}, 404);

  late final client = MockClient((r) {
    requests.add(r);
    return r.url.path == '/admin/providers'
        ? list(r.url.queryParameters)
        : action(r);
  });

  /// What each read of the list asked, in order.
  List<Map<String, String>> get lists => [
    for (final r in requests)
      if (r.url.path == '/admin/providers') r.url.queryParameters,
  ];

  /// A list whose salons are numbered: the page asked for out of [total]
  /// rows, 50 a page. [total] is read when the request comes.
  void paged(int Function() total) => list = (query) async {
    final page = int.parse(query['page']!);
    final first = (page - 1) * 50;
    final count = (total() - first).clamp(0, 50);
    return _json(
      providersPage(
        items: salonRows(count, from: first + 1),
        total: total(),
        page: page,
      ),
    );
  };
}

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

Future<http.Response> _noAnswer() async =>
    throw http.ClientException('no connection (scripted)');

void main() {
  late _Server server;
  late AdminProvidersProvider p;

  final one = SalonId('provider_1');

  setUp(() async {
    final store = InMemorySessionStore();
    await store.save(jsonEncode({'token': 't', 'refreshToken': 'r'}));
    server = _Server();
    p = AdminProvidersProvider(
      service: AdminService(
        client: server.client,
        baseUrl: 'http://x',
        store: store,
      ),
    );
  });

  group('the tabs — set by status, never by position', () {
    test('« Tous » · « Brouillons » · « Actifs » · « Suspendus », each asking '
        'the server for its own status, 50 rows a page', () async {
      expect(AdminProvidersProvider.tabs, [
        AdminSalonsTab.all,
        AdminSalonsTab.drafts,
        AdminSalonsTab.active,
        AdminSalonsTab.suspended,
      ]);
      expect(p.tab, AdminSalonsTab.all);
      await p.load();
      for (final tab in AdminProvidersProvider.tabs.skip(1)) {
        p.setTab(tab);
        await pumpEventQueue();
        expect(p.tab, tab);
      }
      expect(server.lists, [
        {'page': '1', 'pageSize': '50'},
        {'page': '1', 'pageSize': '50', 'status': 'draft'},
        {'page': '1', 'pageSize': '50', 'status': 'active'},
        {'page': '1', 'pageSize': '50', 'status': 'suspended'},
      ]);
      expect(
        server.lists.first['pageSize'],
        '${AdminProvidersProvider.pageSize}',
        reason: 'the pager counts in the page size the service asks for',
      );
    });

    test('the tab already shown asks nothing', () async {
      await p.load();
      p.setTab(AdminSalonsTab.all);
      await pumpEventQueue();
      expect(server.lists, hasLength(1));
    });

    test('a tab starts at page 1 of a list nothing is known of: the rows '
        'leave BEFORE the answer, with the total', () async {
      server.paged(() => 120);
      await p.load();
      p.nextPage();
      await pumpEventQueue();
      expect((p.page, p.total, p.items.length), (2, 120, 50));

      final drafts = Completer<http.Response>();
      server.list = (_) => drafts.future;
      p.setTab(AdminSalonsTab.drafts);

      expect(p.items, isEmpty, reason: '« Tous »’s rows under « Brouillons »');
      expect(p.isLoading, isTrue);
      expect(p.error, isNull);
      expect((p.page, p.total), (1, 0));
      expect((p.hasPrev, p.hasNext), (false, false));

      drafts.complete(
        _json(
          providersPage(
            items: [salonRow(id: 'provider_7', status: 'draft')],
          ),
        ),
      );
      await pumpEventQueue();
      expect(p.items.single['id'], 'provider_7');
      expect(p.isLoading, isFalse);
      expect(server.lists.last, {
        'page': '1',
        'pageSize': '50',
        'status': 'draft',
      });
    });

    test('the tab changes and its read FAILS: no row of the tab before, the '
        'load’s error, and no « not refreshed » line', () async {
      await p.load();
      expect(p.items, hasLength(1));
      server.list = (_) => _noAnswer();
      p.setTab(AdminSalonsTab.suspended);
      await pumpEventQueue();
      expect(p.items, isEmpty);
      expect(p.error, kNoConnectionMessage);
      expect(p.refreshError, isNull);
      expect(p.isLoading, isFalse);
      expect(p.total, 0);
    });

    test('only the latest read writes: « Tous »’s late answer never lands '
        'under « Brouillons »', () async {
      final all = Completer<http.Response>();
      server.list = (query) => query['status'] == null
          ? all.future
          : Future.value(
              _json(
                providersPage(
                  items: [salonRow(id: 'provider_7', status: 'draft')],
                ),
              ),
            );
      unawaited(p.load());
      p.setTab(AdminSalonsTab.drafts);
      await pumpEventQueue();
      expect(p.items.single['id'], 'provider_7');

      all.complete(_json(providersPage(items: salonRows(3), total: 3)));
      await pumpEventQueue();
      expect(p.items.single['id'], 'provider_7');
      expect(p.total, 1);
      expect(p.isLoading, isFalse);
    });
  });

  group('`hasAnswer` — a list nobody has read is not an empty list', () {
    test('false before the first read and while a load is out; true with '
        'rows, with none, with an error; kept through a quiet re-read; '
        'false once emptied', () async {
      expect(p.hasAnswer, isFalse);
      final first = Completer<http.Response>();
      server.list = (_) => first.future;
      unawaited(p.load());
      expect(p.hasAnswer, isFalse);
      first.complete(_json(providersPage(items: [], total: 0)));
      await pumpEventQueue();
      expect(p.items, isEmpty);
      expect(p.hasAnswer, isTrue, reason: 'no salon IS an answer');

      server.list = (_) async => _json(providersPage());
      await p.load();
      expect(p.hasAnswer, isTrue);

      final quiet = Completer<http.Response>();
      server.list = (_) => quiet.future;
      unawaited(p.load());
      expect(p.hasAnswer, isTrue, reason: 'the rows on screen were answered');
      quiet.complete(_json(providersPage()));
      await pumpEventQueue();

      server.list = (_) => _noAnswer();
      p.setTab(AdminSalonsTab.drafts);
      expect(p.hasAnswer, isFalse, reason: 'another tab, not read yet');
      await pumpEventQueue();
      expect(p.error, kNoConnectionMessage);
      expect(p.hasAnswer, isTrue, reason: 'a failure is an answer too');

      p.clear();
      expect(p.hasAnswer, isFalse);
    });
  });

  group('the pager', () {
    test('the server’s total; « Suivant » and « Précédent » ask the right '
        'page; the rows leave while it loads and the total stays', () async {
      server.paged(() => 120);
      await p.load();
      expect((p.page, p.total, p.items.length), (1, 120, 50));
      expect((p.hasPrev, p.hasNext), (false, true));

      final two = Completer<http.Response>();
      final paged = server.list;
      server.list = (_) => two.future;
      p.nextPage();
      expect(p.page, 2);
      expect(p.items, isEmpty, reason: 'page 1’s rows under « Page 2 »');
      expect(p.isLoading, isTrue);
      expect(p.total, 120, reason: 'the count keeps the last total');

      await pumpEventQueue(); // page 2's request is out, and holds `two`
      expect(p.isLoading, isTrue);
      server.list = paged;
      two.complete(await paged({'page': '2'}));
      await pumpEventQueue();
      expect(p.items.first['id'], 'provider_51');
      expect((p.hasPrev, p.hasNext), (true, true));

      p.nextPage();
      await pumpEventQueue();
      expect((p.page, p.items.length), (3, 20));
      expect(p.hasNext, isFalse, reason: '3 × 50 ≥ 120');
      p.nextPage();
      await pumpEventQueue();
      expect(server.lists.map((q) => q['page']), ['1', '2', '3']);

      p.prevPage();
      await pumpEventQueue();
      p.prevPage();
      await pumpEventQueue();
      expect((p.page, p.hasPrev), (1, false));
      p.prevPage();
      await pumpEventQueue();
      expect(server.lists.map((q) => q['page']), ['1', '2', '3', '2', '1']);
    });

    test('a last page that is exactly full has no page after it', () async {
      server.paged(() => 100);
      await p.load();
      expect(p.hasNext, isTrue);
      p.nextPage();
      await pumpEventQueue();
      expect((p.page, p.items.length, p.hasNext), (2, 50, false));
    });

    test('a page’s read fails: no row of the page before, the load’s '
        'error, and the way back still there', () async {
      server.paged(() => 120);
      await p.load();
      server.list = (_) => _noAnswer();
      p.nextPage();
      await pumpEventQueue();
      expect(p.items, isEmpty);
      expect(p.error, kNoConnectionMessage);
      expect(p.refreshError, isNull);
      expect((p.page, p.total, p.hasPrev), (2, 120, true));
    });

    test('a page asked for while another was out: its answer alone '
        'lands', () async {
      server.paged(() => 120);
      await p.load();
      final paged = server.list;
      final two = Completer<http.Response>();
      server.list = (query) => query['page'] == '2' ? two.future : paged(query);
      p.nextPage();
      p.prevPage();
      await pumpEventQueue();
      expect((p.page, p.items.first['id']), (1, 'provider_1'));

      two.complete(await paged({'page': '2'}));
      await pumpEventQueue();
      expect((p.page, p.items.first['id']), (1, 'provider_1'));
    });

    test('a page past the last — salons left meanwhile — reads the last '
        'page that holds rows', () async {
      var total = 120;
      server.paged(() => total);
      await p.load();
      p.nextPage();
      await pumpEventQueue();
      p.nextPage();
      await pumpEventQueue();
      expect((p.page, p.items.length), (3, 20));

      total = 100; // twenty left: page 3 is past the last, page 2 is full
      await p.load();
      expect(server.lists.map((q) => q['page']), ['1', '2', '3', '3', '2']);
      expect((p.page, p.total, p.items.length), (2, 100, 50));
      expect(p.items.first['id'], 'provider_51');
      expect(p.hasNext, isFalse);
      expect(p.isLoading, isFalse);
    });

    test('the step back is a page change like any other: the rows of the '
        'page that is gone leave before the last page is asked, with the '
        'answer’s total — and when that read FAILS it is the load’s error '
        'on that page, never the old rows under a line', () async {
      var total = 120;
      server.paged(() => total);
      await p.load();
      p.nextPage();
      await pumpEventQueue();
      p.nextPage();
      await pumpEventQueue();
      expect((p.page, p.items.length), (3, 20));

      total = 100; // twenty left: page 3 is past the last, page 2 is full
      final paged = server.list;
      final two = Completer<http.Response>();
      server.list = (query) => query['page'] == '2' ? two.future : paged(query);
      var told = 0;
      p.addListener(() => told++);
      unawaited(p.load());
      await pumpEventQueue(); // page 3 answered empty; page 2 is out
      expect(server.lists.map((q) => q['page']), ['1', '2', '3', '3', '2']);
      expect(p.items, isEmpty, reason: 'page 3’s rows under « Page 2 »');
      expect(p.isLoading, isTrue, reason: 'a load: the skeleton');
      expect((p.page, p.total), (2, 100));
      expect(told, 1, reason: 'the screen is told the rows left');

      two.completeError(http.ClientException('no connection (scripted)'));
      await pumpEventQueue();
      expect(p.items, isEmpty);
      expect(p.error, kNoConnectionMessage);
      expect(p.refreshError, isNull);
      expect((p.page, p.total), (2, 100));
      expect(p.hasNext, isFalse, reason: 'no way on to the page that is gone');
      expect(p.hasPrev, isTrue);
      expect(p.isLoading, isFalse);
    });

    test('with no salon left at all, that is page 1, and nothing more is '
        'asked', () async {
      var total = 120;
      server.paged(() => total);
      await p.load();
      p.nextPage();
      await pumpEventQueue();

      total = 0;
      await p.load();
      expect(server.lists.map((q) => q['page']), ['1', '2', '2']);
      expect((p.page, p.total), (1, 0));
      expect(p.items, isEmpty);
      expect((p.hasPrev, p.hasNext), (false, false));
      expect(p.error, isNull);
    });
  });

  group('the search', () {
    test('applies the query trimmed, from page 1, the rows of the query '
        'before gone; `query` is what the list applies', () async {
      server.paged(() => 120);
      await p.load();
      p.nextPage();
      await pumpEventQueue();
      expect(p.query, '');

      final found = Completer<http.Response>();
      server.list = (_) => found.future;
      expect(p.search('  divine '), isTrue);
      expect(p.query, 'divine');
      expect(p.items, isEmpty);
      expect(p.isLoading, isTrue);
      expect((p.page, p.total), (1, 0));

      found.complete(_json(providersPage()));
      await pumpEventQueue();
      expect(server.lists.last, {'page': '1', 'pageSize': '50', 'q': 'divine'});
      expect(p.items, hasLength(1));
    });

    test('the search stays through a tab change; an empty one takes it '
        'off', () async {
      expect(p.search('divine'), isTrue);
      await pumpEventQueue();
      p.setTab(AdminSalonsTab.active);
      await pumpEventQueue();
      expect(server.lists.last, {
        'page': '1',
        'pageSize': '50',
        'status': 'active',
        'q': 'divine',
      });

      expect(p.search(''), isTrue);
      expect(p.query, '');
      expect(p.items, isEmpty, reason: 'the search’s rows, with no search');
      await pumpEventQueue();
      expect(server.lists.last, {
        'page': '1',
        'pageSize': '50',
        'status': 'active',
      });
    });

    test('the same search again reads the list again and keeps its '
        'rows', () async {
      expect(p.search('divine'), isTrue);
      await pumpEventQueue();
      final rows = p.items;
      final again = Completer<http.Response>();
      server.list = (_) => again.future;

      expect(p.search(' divine '), isTrue);
      expect(p.items, same(rows));
      expect(p.isLoading, isFalse);
      again.complete(_json(providersPage(items: salonRows(2))));
      await pumpEventQueue();
      expect(p.items, hasLength(2));
      expect(server.lists, hasLength(2));
    });

    test('a query that holds an « @ » is NEVER sent: refused, the list '
        'left as it is, no web address with an address in it', () async {
      await p.load();
      final rows = p.items;
      for (final typed in [
        'awa@example.com',
        '  awa@example.com ',
        'salon @ plateau',
        '@',
      ]) {
        expect(AdminProvidersProvider.holdsAddress(typed), isTrue);
        expect(p.search(typed), isFalse, reason: typed);
      }
      await pumpEventQueue();
      expect(server.requests, hasLength(1));
      expect(p.query, '');
      expect(p.items, same(rows));
      expect(p.isLoading, isFalse);

      // Over an applied search too: it stays the one applied.
      expect(p.search('divine'), isTrue);
      await pumpEventQueue();
      expect(p.search('awa@example.com'), isFalse);
      await pumpEventQueue();
      expect(p.query, 'divine');
      expect(server.requests, hasLength(2));
      expect([
        for (final r in server.requests)
          if ('${r.url}'.contains('@') || '${r.url}'.contains('%40')) r.url,
      ], isEmpty);
      expect(AdminProvidersProvider.holdsAddress('Beauté Divine'), isFalse);
    });
  });

  group('rows that stay — a quiet re-read, « Rafraîchir »', () {
    test('arriving again with rows held: they stay while the read is out, '
        'with no loading state, and nothing is said when it lands', () async {
      await p.load();
      final rows = p.items;
      var told = 0;
      p.addListener(() => told++);

      final answer = Completer<http.Response>();
      server.list = (_) => answer.future;
      final done = p.load();
      expect(p.items, same(rows));
      expect(p.isLoading, isFalse);
      expect(p.isRefreshing, isFalse);
      expect(told, 0, reason: 'nothing changed on screen');

      answer.complete(_json(providersPage(items: salonRows(2))));
      await done;
      expect(p.items, hasLength(2));
      expect(p.refreshError, isNull);
      expect(p.error, isNull);
      expect(told, 1);
    });

    test('a quiet re-read that fails: the rows stay, and the failure is '
        '`refreshError` — never the load’s `error`', () async {
      await p.load();
      final rows = p.items;
      server.list = (_) => _noAnswer();
      await p.load();
      expect(p.items, same(rows));
      expect(p.refreshError, kNoConnectionMessage);
      expect(p.error, isNull);
      expect(p.isLoading, isFalse);
    });

    test('the line goes when another read starts, comes back if that one '
        'fails too, and leaves with the rows', () async {
      await p.load();
      server.list = (_) => _noAnswer();
      await p.load();
      expect(p.refreshError, isNotNull);

      var told = 0;
      p.addListener(() => told++);
      final again = Completer<void>();
      server.list = (_) async {
        await again.future;
        return _noAnswer();
      };
      unawaited(p.load()); // « Réessayer »
      expect(p.refreshError, isNull);
      expect(told, 1, reason: 'the line left the screen');
      again.complete();
      await pumpEventQueue();
      expect(p.refreshError, kNoConnectionMessage);

      p.setTab(AdminSalonsTab.active);
      expect(p.refreshError, isNull);
      expect(p.items, isEmpty);
      await pumpEventQueue();
      expect(p.error, kNoConnectionMessage);
      expect(p.refreshError, isNull);
    });

    test('« Rafraîchir »: under way until the answer, the rows kept, and '
        'TRUE when the list was read again', () async {
      await p.load();
      final rows = p.items;
      final answer = Completer<http.Response>();
      server.list = (_) => answer.future;

      final done = p.refresh();
      expect(p.isRefreshing, isTrue);
      expect(p.items, same(rows));
      expect(p.isLoading, isFalse);
      expect(await p.refresh(), isFalse, reason: 'a second press');
      await pumpEventQueue();
      expect(server.lists, hasLength(2));
      expect(p.isRefreshing, isTrue);

      answer.complete(_json(providersPage(items: salonRows(2))));
      expect(await done, isTrue);
      expect(p.isRefreshing, isFalse);
      expect(p.items, hasLength(2));
      expect(p.refreshError, isNull);
    });

    test('« Rafraîchir » fails under rows: false, the rows stay, the '
        'line', () async {
      await p.load();
      final rows = p.items;
      server.list = (_) => _noAnswer();
      expect(await p.refresh(), isFalse);
      expect(p.isRefreshing, isFalse);
      expect(p.items, same(rows));
      expect(p.refreshError, kNoConnectionMessage);
      expect(p.error, isNull);
    });

    test('« Rafraîchir » with no row to keep is a load: the skeleton, then '
        'the rows, or the load’s error', () async {
      server.list = (_) => _noAnswer();
      await p.load();
      expect(p.items, isEmpty);
      expect(p.error, kNoConnectionMessage);

      expect(await p.refresh(), isFalse);
      expect(p.error, kNoConnectionMessage);
      expect(p.refreshError, isNull);

      final answer = Completer<http.Response>();
      server.list = (_) => answer.future;
      final done = p.refresh();
      expect(p.isLoading, isTrue);
      expect(p.error, isNull);
      answer.complete(_json(providersPage()));
      expect(await done, isTrue);
      expect(p.items, hasLength(1));
      expect(p.isLoading, isFalse);
    });

    test('« Rafraîchir » overtaken by a tab: false — nothing to announce — '
        'and its button comes back', () async {
      await p.load();
      final slow = Completer<http.Response>();
      server.list = (query) => query['status'] == null
          ? slow.future
          : Future.value(
              _json(
                providersPage(
                  items: [salonRow(id: 'provider_7', status: 'draft')],
                ),
              ),
            );
      final done = p.refresh();
      p.setTab(AdminSalonsTab.drafts);
      await pumpEventQueue();
      expect(p.items.single['id'], 'provider_7');

      slow.complete(_json(providersPage(items: salonRows(3))));
      expect(await done, isFalse);
      expect(p.isRefreshing, isFalse);
      expect(p.items.single['id'], 'provider_7');
    });
  });

  group('a row’s action — suspend, lift, feature', () {
    /// The action's answer: the salon alone, as the server sends it — no
    /// `owner`, which only the list carries.
    Map<String, dynamic> salon({
      String id = 'provider_1',
      String status = 'suspended',
      bool featured = false,
    }) => salonRow(
      id: id,
      status: status,
      featured: featured,
      owner: kNoOwnerKey,
    );

    test('the row takes the answer at once and KEEPS its owner; then the '
        'page is read again, quietly', () async {
      await p.load();
      final reread = Completer<http.Response>();
      server.list = (_) => reread.future;
      server.action = (_) async => _json(salon());

      expect(await p.suspend(one, 'abus'), isTrue);
      final row = p.items.single;
      expect(row['status'], 'suspended');
      expect(row['owner'], ownerJson());
      expect(AdminSalonOwner.ofRow(row), isA<AdminSalonOwnerContact>());
      expect(p.acting, isFalse);
      expect(p.isLoading, isFalse, reason: 'the rows stay through the re-read');

      await pumpEventQueue();
      expect(server.lists, hasLength(2));
      reread.complete(
        _json(
          providersPage(
            items: [salonRow(status: 'suspended', commune: 'Plateau')],
          ),
        ),
      );
      await pumpEventQueue();
      expect(p.items.single['commune'], 'Plateau');
      expect(p.refreshError, isNull);
    });

    test('that re-read fails: the row keeps the answer, and the line says '
        'the list was not read again', () async {
      await p.load();
      server.list = (_) => _noAnswer();
      server.action = (_) async => _json(salon(featured: true));
      expect(await p.feature(one, true), isTrue);
      await pumpEventQueue();
      expect(p.items.single['featured'], true);
      expect(p.items.single['owner'], ownerJson());
      expect(p.refreshError, kNoConnectionMessage);
      expect(p.error, isNull);
    });

    test('under « Actifs », a suspended salon leaves at once, with the '
        'total; the re-read asks the same tab', () async {
      server.list = (_) async =>
          _json(providersPage(items: salonRows(3), total: 3));
      p.setTab(AdminSalonsTab.active);
      await pumpEventQueue();
      final reread = Completer<http.Response>();
      server.list = (_) => reread.future;
      server.action = (_) async => _json(salon(id: 'provider_2'));

      expect(await p.suspend(SalonId('provider_2'), 'abus'), isTrue);
      expect(p.items.map((r) => r['id']), ['provider_1', 'provider_3']);
      expect(p.total, 2);

      await pumpEventQueue();
      expect(server.lists.last, {
        'page': '1',
        'pageSize': '50',
        'status': 'active',
      });
      reread.complete(_json(providersPage(items: salonRows(2), total: 2)));
      await pumpEventQueue();
    });

    test('under a tab, « Mettre en avant » keeps the row — its status is '
        'the row’s, whatever keys the answer has', () async {
      p.setTab(AdminSalonsTab.active);
      await pumpEventQueue();
      final reread = Completer<http.Response>();
      server.list = (_) => reread.future;
      server.action = (_) async =>
          _json({'id': 'provider_1', 'featured': true});

      expect(await p.feature(one, true), isTrue);
      expect(p.items.single['featured'], true);
      expect(p.items.single['status'], 'active');
      expect(p.total, 1);
      reread.complete(_json(providersPage()));
      await pumpEventQueue();
    });

    test('a page the action emptied is read again as a load, and steps '
        'back when it is past the last', () async {
      var total = 51;
      server.paged(() => total);
      p.setTab(AdminSalonsTab.active);
      await pumpEventQueue();
      p.nextPage();
      await pumpEventQueue();
      expect((p.page, p.items.single['id']), (2, 'provider_51'));
      server.action = (_) async {
        total = 50;
        return _json(salon(id: 'provider_51'));
      };

      expect(await p.suspend(SalonId('provider_51'), 'abus'), isTrue);
      expect(p.items, isEmpty);
      expect(
        p.isLoading,
        isTrue,
        reason: 'never « Aucun salon actif » while fifty remain',
      );
      await pumpEventQueue();
      expect((p.page, p.total, p.items.length), (1, 50, 50));
      expect((p.hasPrev, p.hasNext), (false, false));
      expect(p.isLoading, isFalse);
    });

    test('an action and a reload cross: the answer of a read asked BEFORE '
        'the action is nobody’s', () async {
      await p.load();
      final before = Completer<http.Response>();
      final acted = Completer<http.Response>();
      var reads = 0;
      server.list = (_) => ++reads == 1
          ? before.future
          : Future.value(
              _json(providersPage(items: [salonRow(status: 'suspended')])),
            );
      server.action = (_) => acted.future;

      unawaited(p.load()); // asked before the action
      await pumpEventQueue();
      final done = p.suspend(one, 'abus');
      await pumpEventQueue();
      expect(p.acting, isTrue);

      before.complete(
        _json(providersPage(items: [salonRow(commune: 'Avant')])),
      );
      await pumpEventQueue();
      expect(
        p.items.single['commune'],
        'Cocody',
        reason: 'the older answer wrote the row',
      );

      acted.complete(_json(salon()));
      expect(await done, isTrue);
      expect(p.items.single['status'], 'suspended');
      await pumpEventQueue();
      expect(p.items.single['status'], 'suspended');
      expect(reads, 2, reason: 'the page is read again after the action');
    });

    test('an action that fails: its error, the row as it was, and no '
        're-read', () async {
      await p.load();
      final rows = p.items;
      server.action = (_) async => _json({'error': 'forbidden'}, 403);
      expect(await p.suspend(one, 'abus'), isFalse);
      await pumpEventQueue();
      expect(p.actionError, 'Action non autorisée.');
      expect(p.items, same(rows));
      expect(p.acting, isFalse);
      expect(server.lists, hasLength(1));
    });

    test('an action that fails after dropping a read: that read is asked '
        'again', () async {
      await p.load();
      final before = Completer<http.Response>();
      var reads = 0;
      server.list = (_) => ++reads == 1
          ? before.future
          : Future.value(_json(providersPage(items: salonRows(2))));
      server.action = (_) async => _json({'error': 'forbidden'}, 403);

      unawaited(p.load());
      await pumpEventQueue();
      expect(await p.suspend(one, 'abus'), isFalse);
      await pumpEventQueue();
      expect(reads, 2);
      expect(p.items, hasLength(2));

      before.complete(_json(providersPage(items: salonRows(5))));
      await pumpEventQueue();
      expect(p.items, hasLength(2));
    });
  });

  group('AdminUsersProvider — what the shared search field follows', () {
    test('`query` is the search the list applies, trimmed as it is '
        'sent', () async {
      final asked = <Map<String, String>>[];
      final store = InMemorySessionStore();
      await store.save(jsonEncode({'token': 't', 'refreshToken': 'r'}));
      final users = AdminUsersProvider(
        service: AdminService(
          client: MockClient((r) async {
            asked.add(r.url.queryParameters);
            return _json(usersPage());
          }),
          baseUrl: 'http://x',
          store: store,
        ),
      );
      expect(users.query, '');
      users.search('  awa ');
      expect(users.query, 'awa');
      await pumpEventQueue();
      expect(asked.single['q'], 'awa');

      users.search('');
      expect(users.query, '');
      await pumpEventQueue();
      expect(asked.last.containsKey('q'), isFalse);
    });

    test('its tabs are set by status too', () async {
      expect(AdminUsersProvider.tabs.map((t) => t.status), [
        null,
        'active',
        'banned',
      ]);
    });
  });
}
