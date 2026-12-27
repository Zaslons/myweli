import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:myweli/core/constants/failure_messages.dart';
import 'package:myweli/core/utils/client_labels.dart';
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

  test('the tabs are set by what they ask, each at page 1 with its rows '
      'gone', () async {
    expect(
      [for (final t in AdminUsersProvider.tabs) (t.status, t.sharedPhone)],
      [(null, false), ('active', false), ('banned', false), (null, true)],
    );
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

  test('« Numéro partagé » asks `phone=shared` and no status; the others '
      'never send `phone`; the search is kept', () async {
    list = (_) async => _json(clientsPage(alsoOn: {'user_1': 1}));
    p.search('awa');
    await pumpEventQueue();
    for (final (tab, asks) in <(AdminUsersTab, Map<String, String>)>[
      (AdminUsersTab.sharedNumber, {'phone': 'shared'}),
      (AdminUsersTab.active, {'status': 'active'}),
      (AdminUsersTab.sharedNumber, {'phone': 'shared'}),
      (AdminUsersTab.banned, {'status': 'banned'}),
      (AdminUsersTab.all, {}),
    ]) {
      p.setTab(tab);
      await pumpEventQueue();
      expect(queries().last, {
        'page': '1',
        'pageSize': '50',
        'q': 'awa',
        ...asks,
      }, reason: tab.name);
      expect(p.query, 'awa', reason: tab.name);
    }
    // Its pages too.
    list = (query) async {
      final page = int.parse(query['page']!);
      final rows = clientRows(50, from: (page - 1) * 50 + 1);
      return _json(
        clientsPage(
          items: rows,
          total: 120,
          page: page,
          alsoOn: {for (final row in rows) row['id'] as String: 1},
        ),
      );
    };
    p.setTab(AdminUsersTab.sharedNumber);
    await pumpEventQueue();
    p.nextPage();
    await pumpEventQueue();
    expect(queries().last, {
      'page': '2',
      'pageSize': '50',
      'q': 'awa',
      'phone': 'shared',
    });
    expect((p.page, p.items.length, p.total, p.error), (2, 50, 120, null));
  });

  group('how many other accounts carry a row’s number', () {
    final one = ClientId('user_1');
    final two = ClientId('user_2');

    test('as the page on screen was answered, under each of the four tabs; '
        '0 for a row nobody else shares, and for no row', () async {
      list = (_) async => _json(
        clientsPage(items: clientRows(2), alsoOn: {'user_1': 1, 'user_2': 2}),
      );
      for (final tab in AdminUsersProvider.tabs) {
        p.setTab(tab);
        await pumpEventQueue();
        await p.load();
        expect(p.tab, tab);
        expect(
          (p.phoneAlsoOn(one), p.phoneAlsoOn(two)),
          (1, 2),
          reason: tab.name,
        );
        expect(p.phoneAlsoOn(ClientId('user_99')), 0, reason: tab.name);
      }
      list = (_) async =>
          _json(clientsPage(items: clientRows(2), alsoOn: {'user_2': 2}));
      p.setTab(AdminUsersTab.all);
      await pumpEventQueue();
      expect((p.phoneAlsoOn(one), p.phoneAlsoOn(two)), (0, 2));
    });

    test('a server that sends none: rows, no count, and no failure under '
        'the three tabs of before', () async {
      list = (_) async =>
          _json(clientsPage(items: clientRows(2), counts: false));
      for (final tab in [
        AdminUsersTab.all,
        AdminUsersTab.active,
        AdminUsersTab.banned,
      ]) {
        p.setTab(tab);
        await p.load();
        expect(
          (p.items.length, p.error, p.refreshError),
          (2, null, null),
          reason: tab.name,
        );
        expect(p.phoneAlsoOn(one), 0, reason: tab.name);
      }
    });

    test('a count leaves with its rows: another tab, another search, '
        'another page, and the session’s end', () async {
      for (final (what, leave) in <(String, void Function())>[
        ('another tab', () => p.setTab(AdminUsersTab.active)),
        ('another search', () => p.search('awa')),
        ('another page', () => p.nextPage()),
        ('the session ends', () => p.clear()),
      ]) {
        list = (_) async => _json(
          clientsPage(items: clientRows(2), total: 120, alsoOn: {'user_2': 2}),
        );
        p.setTab(AdminUsersTab.all);
        p.search('');
        await p.load();
        expect(p.phoneAlsoOn(two), 2, reason: 'the scenario, $what');
        final gate = Completer<http.Response>();
        list = (_) => gate.future;
        leave();
        expect((p.items.length, p.phoneAlsoOn(two)), (0, 0), reason: what);
        gate.complete(_json(clientsPage(items: clientRows(2), total: 120)));
        await pumpEventQueue();
        expect(p.phoneAlsoOn(two), 0, reason: 'the new answer has none, $what');
      }
    });

    test('a quiet read brings the counts of its own answer', () async {
      list = (_) async =>
          _json(clientsPage(items: clientRows(2), alsoOn: {'user_2': 2}));
      await p.load();
      list = (_) async =>
          _json(clientsPage(items: clientRows(2), alsoOn: {'user_1': 1}));
      await p.load();
      expect((p.phoneAlsoOn(one), p.phoneAlsoOn(two)), (1, 0));
    });

    test('an erased client’s row leaves with its count. The console is '
        'arriving on the list, which reads itself: the store asks nothing, '
        'and the others keep theirs until then', () async {
      list = (_) async => _json(
        clientsPage(items: clientRows(3), alsoOn: {'user_1': 2, 'user_2': 2}),
      );
      await p.load();
      p.forget(one);
      await pumpEventQueue();
      expect((p.phoneAlsoOn(one), p.phoneAlsoOn(two)), (0, 2));
      expect(asked, hasLength(1), reason: 'the list’s own read is to come');
    });

    group('an erase that ends after its page was left: nothing else reads '
        'the list', () {
      for (final tab in [AdminUsersTab.all, AdminUsersTab.sharedNumber]) {
        test('a row still held is on a shared number, under ${tab.name}: the '
            'store reads again, quietly, and the counts are the new '
            'answer’s', () async {
          list = (_) async => _json(
            clientsPage(
              items: clientRows(2),
              alsoOn: {'user_1': 1, 'user_2': 1},
            ),
          );
          p.setTab(tab);
          await pumpEventQueue();
          await p.load();
          expect(p.phoneAlsoOn(two), 1, reason: 'the scenario');
          final reads = asked.length;
          // What the server says once user_1 is gone: user_2 is on no other
          // account, so « Numéro partagé » no longer lists it.
          list = (_) async => _json(
            tab.sharedPhone
                ? clientsPage(items: [], total: 0)
                : clientsPage(items: clientRows(1, from: 2)),
          );
          p.forget(one, arriving: false);
          expect(
            p.isLoading,
            isFalse,
            reason: 'quiet: the row stays meanwhile',
          );
          expect(p.items.map((c) => c.id), ['user_2']);
          await pumpEventQueue();
          expect(asked, hasLength(reads + 1), reason: 'read again, once');
          expect(p.phoneAlsoOn(two), 0);
          expect((
            p.items.length,
            p.total,
            p.error,
            p.refreshError,
          ), tab.sharedPhone ? (0, 0, null, null) : (1, 1, null, null));
          expect(p.takeForgotten(), isFalse, reason: 'the list is not told');
        });
      }

      test('the erased account is no row of the page held, and a row held is '
          'on a shared number: read again all the same', () async {
        list = (_) async =>
            _json(clientsPage(items: clientRows(2), alsoOn: {'user_1': 1}));
        await p.load();
        p.forget(ClientId('user_99'), arriving: false);
        await pumpEventQueue();
        expect(asked, hasLength(2));
        expect(p.items, hasLength(2));
      });

      for (final (what, alsoOn) in <(String, Map<String, int>)>[
        ('no row held is on a shared number', {}),
        ('the erased row was the only one that is', {'user_1': 1}),
      ]) {
        test('$what: no count on screen can have changed, and nothing is '
            'read, as before', () async {
          list = (_) async =>
              _json(clientsPage(items: clientRows(3), alsoOn: alsoOn));
          await p.load();
          p.forget(one, arriving: false);
          await pumpEventQueue();
          expect(asked, hasLength(1));
          expect(p.items.map((c) => c.id), ['user_2', 'user_3']);
          expect(p.phoneAlsoOn(one), 0);
        });
      }
    });
  });

  group('« Numéro partagé » on a server that does not narrow the list', () {
    final shared = {'user_1': 1, 'user_2': 1, 'user_3': 2};

    /// What the tab is answered, per case: [right] is the right server's.
    Map<String, dynamic> right({int total = 3}) =>
        clientsPage(items: clientRows(3), total: total, alsoOn: shared);

    final wrong = <(String, Map<String, dynamic>)>[
      (
        'no row carries a count (a server from before it)',
        clientsPage(items: clientRows(3), total: 11, counts: false),
      ),
      ('every row carries 0', clientsPage(items: clientRows(3), total: 11)),
      (
        'one row of three carries 0',
        clientsPage(
          items: clientRows(3),
          total: 11,
          alsoOn: {'user_1': 1, 'user_3': 2},
        ),
      ),
      (
        'one row’s count is not a count',
        clientsPage(
          items: [
            ...clientRows(2),
            {...clientRow(id: 'user_3'), 'phoneAlsoOn': '2'},
          ],
          total: 11,
          alsoOn: shared,
        ),
      ),
    ];

    void expectRefused(String reason) {
      expect((p.items.length, p.total, p.page), (0, 0, 1), reason: reason);
      expect(
        (p.error, p.refreshError),
        (ClientLabels.sharedPhoneOlderServer, null),
        reason: reason,
      );
      expect((p.hasAnswer, p.isLoading), (true, false), reason: reason);
      expect((p.hasPrev, p.hasNext), (false, false), reason: reason);
      expect(p.phoneAlsoOn(ClientId('user_1')), 0, reason: reason);
    }

    for (final (what, answer) in wrong) {
      test('on a first read — $what: no row, no total, the sentence as the '
          'load’s failure', () async {
        list = (_) async => _json(answer);
        p.setTab(AdminUsersTab.sharedNumber);
        await pumpEventQueue();
        expectRefused(what);
      });

      test('on a quiet read — $what: the rows that were there leave, and '
          '« Rafraîchir » says it failed', () async {
        list = (_) async => _json(right());
        p.setTab(AdminUsersTab.sharedNumber);
        await pumpEventQueue();
        expect((p.items.length, p.total, p.error), (3, 3, null));

        list = (_) async => _json(answer);
        expect(await p.refresh(), isFalse);
        expectRefused(what);
        expect(p.isRefreshing, isFalse);
      });
    }

    test('the right server: its rows, its total and its counts; nothing is '
        'said', () async {
      list = (_) async => _json(right());
      p.setTab(AdminUsersTab.sharedNumber);
      await pumpEventQueue();
      expect(
        (p.items.length, p.total, p.error, p.refreshError),
        (3, 3, null, null),
      );
      expect(p.phoneAlsoOn(ClientId('user_3')), 2);
      expect(await p.refresh(), isTrue);
    });

    test('no row at all passes, on a first read and on a quiet one: no '
        'shared number, or a search that finds none, is not a '
        'failure', () async {
      list = (_) async => _json(clientsPage(items: [], counts: false));
      p.setTab(AdminUsersTab.sharedNumber);
      await pumpEventQueue();
      expect((p.items.length, p.total, p.error), (0, 0, null));
      expect(p.hasAnswer, isTrue);

      // Quiet: over the right rows, which then leave for the empty list.
      list = (_) async => _json(right());
      await p.load();
      expect(p.items, hasLength(3), reason: 'the scenario');
      list = (_) async =>
          _json(clientsPage(items: [], total: 0, counts: false));
      expect(await p.refresh(), isTrue);
      expect(
        (p.items.length, p.total, p.error, p.refreshError),
        (0, 0, null, null),
      );
    });

    test('from its second page: back to page 1, with nothing to page '
        'through', () async {
      list = (query) async {
        final page = int.parse(query['page']!);
        final rows = clientRows(50, from: (page - 1) * 50 + 1);
        return _json(
          clientsPage(
            items: rows,
            total: 120,
            page: page,
            alsoOn: {for (final row in rows) row['id'] as String: 1},
          ),
        );
      };
      p.setTab(AdminUsersTab.sharedNumber);
      await pumpEventQueue();
      p.nextPage();
      await pumpEventQueue();
      expect((p.page, p.items.length), (2, 50), reason: 'the scenario');

      list = (_) async => _json(wrong.first.$2);
      await p.load();
      expectRefused('from page 2');
    });

    test('« Réessayer » asks again, from a load; the right answer is then '
        'shown', () async {
      list = (_) async => _json(wrong.first.$2);
      p.setTab(AdminUsersTab.sharedNumber);
      await pumpEventQueue();
      expectRefused('the scenario');

      final before = asked.length;
      final gate = Completer<http.Response>();
      list = (_) => gate.future;
      final retried = p.load();
      expect((p.isLoading, p.error, p.hasAnswer), (true, null, false));
      gate.complete(_json(right()));
      await retried;
      expect(asked, hasLength(before + 1));
      expect(queries().last, {
        'page': '1',
        'pageSize': '50',
        'phone': 'shared',
      });
      expect((p.items.length, p.total, p.error), (3, 3, null));
    });

    test('leaving the tab takes the sentence away', () async {
      list = (_) async => _json(wrong.first.$2);
      p.setTab(AdminUsersTab.sharedNumber);
      await pumpEventQueue();
      expectRefused('the scenario');
      p.setTab(AdminUsersTab.all);
      await pumpEventQueue();
      expect((p.items.length, p.total, p.error), (3, 11, null));
    });

    test('an answer that arrives after its tab was left writes nothing: '
        'neither its rows under the other tab, nor the sentence', () async {
      // What holds this is the store's rule that only the latest read
      // writes. The store also judges an answer against the tab it left
      // with; with that rule in place no answer reaches the check under
      // another tab, so no test can tell the two apart, and this one does
      // not claim to.
      // « Tous » is out, with rows that carry no count; the fourth tab is
      // chosen and answered rightly; then « Tous »'s answer arrives.
      final late = Completer<http.Response>();
      list = (_) => late.future;
      unawaited(p.load());
      await pumpEventQueue();
      list = (_) async => _json(right());
      p.setTab(AdminUsersTab.sharedNumber);
      await pumpEventQueue();
      late.complete(_json(clientsPage(items: clientRows(2), counts: false)));
      await pumpEventQueue();
      expect((p.items.length, p.total, p.error), (3, 3, null));

      // The other way: the fourth tab is out and would be refused; « Tous »
      // is chosen and answered; then the fourth tab's answer arrives.
      final refused = Completer<http.Response>();
      list = (_) => refused.future;
      unawaited(p.load());
      await pumpEventQueue();
      list = (_) async =>
          _json(clientsPage(items: clientRows(2), counts: false));
      p.setTab(AdminUsersTab.all);
      await pumpEventQueue();
      refused.complete(_json(wrong.first.$2));
      await pumpEventQueue();
      expect(
        (p.tab, p.items.length, p.total, p.error),
        (AdminUsersTab.all, 2, 2, null),
      );
    });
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
      await pumpEventQueue();
      expect(asked, hasLength(1), reason: 'no row held: nothing to read');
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
