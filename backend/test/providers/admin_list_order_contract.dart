import 'package:myweli_backend/src/providers_repository.dart';
import 'package:test/test.dart';

/// The admin Salons list's order, run against both twins — the in-memory one
/// in `admin_list_order_test.dart`, the Postgres one in
/// `db/postgres_repositories_test.dart`
/// (docs/design/admin-salons-list-owner.md §3.3, §8 backend test 7).
///
/// Most salons are drafts with the same rating. Among equals the id decides,
/// in byte order, descending: without it a pager could show one salon on two
/// pages, or on none. The in-memory twin used to keep insertion order
/// (docs/design/twin-fidelity-survey.md row A-P4).
///
/// The salons are scoped by a `q` only they match: on Postgres the
/// `providers` table is not emptied between tests. [created] receives each
/// id, for the caller's cleanup.
void adminListOrderContract({
  required ProvidersRepository Function() providers,
  required void Function(String id) created,
}) {
  test('equal ratings come back by id, descending — two pages share no '
      'salon and skip none', () async {
    final repo = providers();
    final token = 'ordre${DateTime.now().microsecondsSinceEpoch}';
    final ids = <String>[];
    for (var i = 0; i < 5; i++) {
      final salon = await repo.createSalon(
        name: 'Salon $token $i',
        category: 'salon',
        phoneNumber: '+2250700000050',
      );
      final id = salon['id'] as String;
      created(id);
      ids.add(id);
    }
    expect(ids.toSet(), hasLength(5), reason: 'control: five salons');
    final expected = [...ids]..sort((a, b) => b.compareTo(a));
    expect(
      expected,
      isNot(ids),
      reason: 'control: not the order they were created in',
    );

    final seen = <String>[];
    for (var page = 1; page <= 3; page++) {
      final r = await repo.listForAdmin(q: token, page: page, pageSize: 2);
      expect(r.total, 5);
      seen.addAll([for (final row in r.items) row['id'] as String]);
    }
    expect(seen, expected);

    final all = await repo.listForAdmin(q: token, pageSize: 100);
    expect([for (final row in all.items) row['id']], expected);
  });
}
