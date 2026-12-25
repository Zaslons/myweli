import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:myweli/core/constants/failure_messages.dart';
import 'package:myweli/models/admin_client.dart';
import 'package:myweli/providers/admin/admin_users_provider.dart';
import 'package:myweli/services/admin/admin_service.dart';
import 'package:myweli/services/interfaces/session_store.dart';

import '../support/admin_clients_fixtures.dart';

/// The Clients list's store
/// (docs/design/admin-clients-page-erase.md §2.2, §5.2, §8.5 item 3): the
/// Salons list's reads, and the row of an erased client that leaves. The
/// session's end is in `admin_session_end_test.dart`.
http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: const {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  late List<http.Request> asked;
  late Future<http.Response> Function(Map<String, String> query) list;
  late AdminUsersProvider p;

  List<Map<String, String>> queries() => [
    for (final r in asked)
      if (r.url.path == '/admin/users') r.url.queryParameters,
  ];

  /// Numbered clients: the page asked for out of [total] rows, 50 a page.
  void paged(int Function() total) => list = (query) async {
    final page = int.parse(query['page']!);
    final first = (page - 1) * 50;
    return _json(
      clientsPage(
        items: clientRows((total() - first).clamp(0, 50), from: first + 1),
        total: total(),
        page: page,
      ),
    );
  };

  setUp(() async {
    final store = InMemorySessionStore();
    await store.save(jsonEncode({'token': 't', 'refreshToken': 'r'}));
    asked = [];
    list = (_) async => _json(clientsPage());
    p = AdminUsersProvider(
      service: AdminService(
        client: MockClient((r) {
          asked.add(r);
          return r.url.path == '/admin/users'
              ? list(r.url.queryParameters)
              : Future.value(_json(clientLookupJson()));
        }),
        baseUrl: 'http://x',
        store: store,
      ),
    );
  });

  test('nothing has been asked: a skeleton, never « no client »', () async {
    expect((p.hasAnswer, p.isLoading, p.items.length), (false, false, 0));
    final gate = Completer<http.Response>();
    list = (_) => gate.future;
    final loaded = p.load();
    expect((p.hasAnswer, p.isLoading), (false, true));
    gate.complete(_json(clientsPage(items: [])));
    await loaded;
    expect((p.hasAnswer, p.isLoading, p.total), (true, false, 0));
  });

  test('the tabs are set by status, each at page 1 with its rows '
      'gone', () async {
    expect(AdminUsersProvider.tabs.map((t) => t.status), [
      null,
      'active',
      'banned',
    ]);
    paged(() => 120);
    await p.load();
    p.nextPage();
    await pumpEventQueue();
    expect((p.page, p.items.first.id), (2, 'user_51'));

    p.setTab(AdminUsersTab.banned);
    expect((p.page, p.items.length, p.total, p.isLoading), (1, 0, 0, true));
    await pumpEventQueue();
    expect(queries().last, {'page': '1', 'pageSize': '50', 'status': 'banned'});

    final before = asked.length;
    p.setTab(AdminUsersTab.banned);
    await pumpEventQueue();
    expect(asked, hasLength(before));
  });

  test('`query` is the search the list applies, trimmed as it is '
      'sent', () async {
    expect(p.search('  awa '), isTrue);
    expect(p.query, 'awa');
    await pumpEventQueue();
    expect(queries().single['q'], 'awa');

    p.search('');
    await pumpEventQueue();
    expect(p.query, '');
    expect(queries().last.containsKey('q'), isFalse);
  });

  test('a search with an « @ » is refused, and nothing changes', () async {
    p.search('awa');
    await pumpEventQueue();
    final before = asked.length;
    expect(p.search(kClientEmail), isFalse);
    await pumpEventQueue();
    expect(asked, hasLength(before));
    expect((p.query, p.items.length), ('awa', 1));
  });

  group('« Voir ces comptes »', () {
    const number = '+2250700000001';

    test('ONE read, of every status, at page 1, whatever tab, search and '
        'page the list held; its rows leave before the answer', () async {
      paged(() => 120);
      p.setTab(AdminUsersTab.banned);
      p.search('awa');
      await pumpEventQueue();
      p.nextPage();
      await pumpEventQueue();
      expect(
        (p.tab, p.query, p.page, p.items.length),
        (AdminUsersTab.banned, 'awa', 2, 50),
        reason: 'the scenario',
      );

      final before = asked.length;
      expect(p.searchAllClients(' $number '), isTrue);
      expect(
        (p.tab, p.query, p.page, p.items.length, p.total),
        (AdminUsersTab.all, number, 1, 0, 0),
      );
      expect((p.isLoading, p.hasAnswer), (true, false));
      await pumpEventQueue();
      expect(asked, hasLength(before + 1));
      expect(queries().last, {'page': '1', 'pageSize': '50', 'q': number});
      // As a host's log holds it: the plus sign is not a space.
      expect(asked.last.url.query, contains('q=%2B2250700000001'));
      expect((p.hasAnswer, p.items.length), (true, 50));
    });

    test('the same number over « Tous » already searched on it: read again, '
        'once, from no row', () async {
      p.search(number);
      await pumpEventQueue();
      final before = asked.length;
      expect(p.searchAllClients(number), isTrue);
      expect((p.items.length, p.isLoading), (0, true));
      await pumpEventQueue();
      expect(asked, hasLength(before + 1));
    });

    test('nothing to search, or an « @ »: refused, nothing changes, and the '
        'list is told nothing', () async {
      p.setTab(AdminUsersTab.banned);
      p.search('awa');
      await pumpEventQueue();
      final before = asked.length;
      for (final refused in ['', '   ', kClientEmail]) {
        expect(p.searchAllClients(refused), isFalse, reason: '«$refused»');
      }
      await pumpEventQueue();
      expect(asked, hasLength(before));
      expect(
        (p.tab, p.query, p.items.length),
        (AdminUsersTab.banned, 'awa', 1),
      );
      expect(p.takeArrivedSearched(), isFalse);
    });

    test('the list is told once; a plain search tells it nothing', () async {
      p.search('awa');
      expect((p.arrivesSearched, p.takeArrivedSearched()), (false, false));
      p.searchAllClients(number);
      // Asked without being taken: the arriving list reads nothing more, and
      // is still owed the focus.
      expect((p.arrivesSearched, p.arrivesSearched), (true, true));
      expect(p.takeArrivedSearched(), isTrue);
      expect((p.arrivesSearched, p.takeArrivedSearched()), (false, false));
    });

    test('the session ends before the list is in front: nothing is owed', () {
      p.searchAllClients(number);
      p.clear();
      expect(p.takeArrivedSearched(), isFalse);
      expect((p.tab, p.query), (AdminUsersTab.all, ''));
    });
  });

  group('an answer that comes too late writes nothing', () {
    for (final (what, move) in <(String, void Function())>[
      ('another tab', () => p.setTab(AdminUsersTab.active)),
      ('another search', () => p.search('awa')),
      ('another page', () => p.nextPage()),
      ('the same page read again', () => unawaited(p.load())),
    ]) {
      test(what, () async {
        paged(() => 120);
        await p.load();
        final late = Completer<http.Response>();
        list = (_) => late.future;
        unawaited(p.load());
        await pumpEventQueue();

        list = (_) async => _json(
          clientsPage(items: [clientRow(id: 'user_right')], total: 120),
        );
        move();
        await pumpEventQueue();
        expect(p.items.single.id, 'user_right');

        late.complete(_json(clientsPage(items: [clientRow(id: 'user_late')])));
        await pumpEventQueue();
        expect(p.items.single.id, 'user_right');
        expect(p.total, 120);
      });
    }
  });

  test('a read that fails over rows keeps them, and says so apart', () async {
    await p.load();
    list = (_) async => throw http.ClientException('offline (scripted)');
    expect(await p.refresh(), isFalse);
    expect(p.items, hasLength(1));
    expect((p.error, p.refreshError), (null, kNoConnectionMessage));
    expect(p.isRefreshing, isFalse);

    list = (_) async => _json(clientsPage());
    expect(await p.refresh(), isTrue);
    expect(p.refreshError, isNull);
  });

  test('a first read that fails is the page’s error', () async {
    list = (_) async => refusal(500, 'internal_error');
    await p.load();
    expect((p.error, p.refreshError), (kGenericErrorMessage, null));
    expect((p.hasAnswer, p.isLoading), (true, false));
  });

  test('a page past the last reads the last one', () async {
    var total = 101;
    paged(() => total);
    await p.load();
    p.nextPage();
    await pumpEventQueue();
    p.nextPage();
    await pumpEventQueue();
    expect((p.page, p.items.length), (3, 1));

    total = 100;
    await p.load();
    expect((p.page, p.total, p.items.first.id), (2, 100, 'user_51'));
    expect((p.hasPrev, p.hasNext), (true, false));
  });

  group('an erased client’s row', () {
    final gone = ClientId('user_1');

    test('leaves at once, with one less in the count; the list is told once '
        'that it is reached from an erase', () async {
      list = (_) async => _json(clientsPage(items: clientRows(3), total: 51));
      await p.load();
      expect(p.takeForgotten(), isFalse);
      p.forget(gone);
      expect(p.items.map((c) => c.id), ['user_2', 'user_3']);
      expect(p.total, 50);
      expect(asked, hasLength(1), reason: 'nothing to read again');
      expect(p.takeForgotten(), isTrue);
      expect(p.takeForgotten(), isFalse);
    });

    test('when the page was already left, the list is not told', () async {
      await p.load();
      p.forget(gone, arriving: false);
      expect(p.items, isEmpty);
      expect(p.takeForgotten(), isFalse);
    });

    test('a read that left before the erase cannot bring it back', () async {
      list = (_) async => _json(clientsPage(items: clientRows(3)));
      await p.load();
      final before = Completer<http.Response>();
      list = (_) => before.future;
      unawaited(p.load());
      await pumpEventQueue();

      list = (_) async => _json(clientsPage(items: clientRows(2, from: 2)));
      p.forget(gone);
      await pumpEventQueue();
      before.complete(_json(clientsPage(items: clientRows(3))));
      await pumpEventQueue();
      expect(p.items.map((c) => c.id), ['user_2', 'user_3']);
      expect(p.total, 2);
    });

    test('the last row of a page: the page is read again, never « no '
        'client »', () async {
      paged(() => 51);
      await p.load();
      p.nextPage();
      await pumpEventQueue();
      expect(p.items.single.id, 'user_51');
      paged(() => 50);
      p.forget(ClientId('user_51'));
      expect(p.isLoading, isTrue);
      await pumpEventQueue();
      expect((p.page, p.items.length, p.total), (1, 50, 50));
    });
  });

  test('« Trouver par e-mail » is handed over, and kept nowhere', () async {
    var told = 0;
    p.addListener(() => told++);
    final res = await p.findClient(kClientEmail);
    expect(res.data!.id, 'user_1');
    expect((told, p.items.length, p.query), (0, 0, ''));
  });
}
