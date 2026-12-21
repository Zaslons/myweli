import 'package:myweli_backend/src/providers_repository.dart';
import 'package:test/test.dart';

import 'admin_list_order_contract.dart';

/// The in-memory run of [adminListOrderContract]; the Postgres run is in
/// `db/postgres_repositories_test.dart`.
/// docs/design/admin-salons-list-owner.md §3.3.
void main() {
  group('InMemoryProvidersRepository — the admin list\'s order, the twin '
      'contract', () {
    late InMemoryProvidersRepository store;
    setUp(() => store = InMemoryProvidersRepository([]));
    adminListOrderContract(providers: () => store, created: (_) {});

    test('the rating comes first, the highest on top; a salon with no '
        'rating reads 0', () async {
      final repo = InMemoryProvidersRepository([
        {'id': 'a', 'name': 'A', 'address': '', 'rating': 3.5},
        {'id': 'e', 'name': 'E', 'address': ''},
        {'id': 'c', 'name': 'C', 'address': '', 'rating': 4.9},
        {'id': 'B', 'name': 'B', 'address': '', 'rating': 3.5},
        {'id': 'b', 'name': 'b', 'address': '', 'rating': 3.5},
        {'id': 'd', 'name': 'D', 'address': '', 'rating': 0},
        {'id': 'g', 'name': 'G', 'address': '', 'rating': 0},
      ]);
      final r = await repo.listForAdmin(pageSize: 100);
      expect(
        [for (final row in r.items) row['id']],
        ['c', 'b', 'a', 'B', 'g', 'e', 'd'],
        reason:
            'byte order: « B » sorts before « a », so it comes last of '
            'the three once descending. « e » has no rating; it sits '
            'BETWEEN « g » and « d », both rated 0, only if it reads 0: '
            'lower and it goes last, higher and it goes before « g »',
      );
    });
  });
}
