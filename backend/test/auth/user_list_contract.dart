import 'package:myweli_backend/src/auth/auth_repository.dart';
import 'package:test/test.dart';

/// Gives the accounts [ids] the same creation time [at]. Each twin does it
/// its own way: the in-memory twin through a test seam, Postgres by SQL.
typedef PlantCreatedAt =
    Future<void> Function(AuthRepository repo, List<String> ids, DateTime at);

/// The admin console's user list (`listUsers`, `GET /admin/users`), run
/// against BOTH twins: in memory (`user_list_test.dart`) and Postgres
/// (`db/postgres_repositories_test.dart`). Not a test file itself.
///
/// docs/design/auth-store-twins.md §5.3 (B16.4, decision 286). Newest first,
/// a tie broken by the id in byte order, both descending; `q` matches name,
/// phone or e-mail each on its own, case ignored; `%`, `_` and `\` and
/// accents taken as typed.
///
/// docs/design/admin-clients-shared-number-in-list.md §3.1, §5 (B22.5,
/// decisions 454, 456 and 457). Each row of a page comes with how many OTHER
/// accounts hold exactly its number, by `othersWithPhone`'s rule; and
/// `sharedPhone` keeps only the accounts whose number another holds, the
/// accounts of one number together.
///
/// Each case starts from an empty store (Postgres: the file's `setUp`
/// truncates `users`), so every total is exact.
void userListContract({
  required AuthRepository Function() repo,
  required PlantCreatedAt plantCreatedAt,
}) {
  final run = DateTime.now().microsecondsSinceEpoch;
  var n = 0;
  String phone() =>
      '+22507${((run ~/ 1000 + n++) % 100000000).toString().padLeft(8, '0')}';

  Future<AuthUser> user(AuthRepository r, String name) async {
    final p = phone();
    final v = await r.verifyOtp(p, (await r.requestOtp(p)).devCode!);
    expect(v.ok, isTrue, reason: 'the premise: ${v.error}');
    final named = await r.updateUser(v.user!.id, name: name);
    // Distinct creation times, so the order is the rule's and not a tie's.
    await Future<void>.delayed(const Duration(milliseconds: 5));
    return named!;
  }

  Future<List<String>> namesOf(
    AuthRepository r, {
    String? q,
    int page = 1,
    int pageSize = 20,
  }) async => [
    for (final u in (await r.listUsers(
      q: q,
      page: page,
      pageSize: pageSize,
    )).items)
      u.name!,
  ];

  test('[order] newest first', () async {
    final r = repo();
    for (final name in ['Awa', 'Bintou', 'Chloé']) {
      await user(r, name);
    }
    expect(await namesOf(r), [
      'Chloé',
      'Bintou',
      'Awa',
    ], reason: '[order] the list must be newest first');
  });

  test('[tie] accounts created at the same instant come by id, descending, '
      'in byte order', () async {
    final r = repo();
    final made = [
      for (final name in ['T1', 'T2', 'T3']) await user(r, name),
    ];
    await plantCreatedAt(r, [
      for (final u in made) u.id,
    ], DateTime.utc(2026, 1, 1));
    final byIdDesc = [...made]..sort((a, b) => b.id.compareTo(a.id));
    expect(
      [for (final u in byIdDesc) u.id],
      isNot([for (final u in made) u.id]),
      reason:
          'the premise: insertion order must differ from the expected '
          'order, or the case cannot fail',
    );
    expect(await namesOf(r), [
      for (final u in byIdDesc) u.name,
    ], reason: '[tie] a tie must be broken by the id, descending');
  });

  test('[page 2] the second page of two holds the oldest', () async {
    final r = repo();
    for (final name in ['Awa', 'Bintou', 'Chloé']) {
      await user(r, name);
    }
    final page = await r.listUsers(page: 2, pageSize: 2);
    expect([for (final u in page.items) u.name], ['Awa'], reason: '[page 2]');
    expect(page.total, 3);
  });

  test('[each field on its own] a query across two fields finds nothing; '
      'each field alone finds its account', () async {
    final r = repo();
    final awa = await user(r, 'Awa');
    expect(
      await namesOf(r, q: 'Awa ${awa.phoneNumber!.substring(0, 6)}'),
      isEmpty,
      reason: '[each field on its own] name and phone matched as one string',
    );
    expect(await namesOf(r, q: 'awa'), ['Awa'], reason: 'the name alone');
    expect(await namesOf(r, q: awa.phoneNumber!.substring(4)), [
      'Awa',
    ], reason: 'the phone alone');
  });

  test('[wildcards] %, _ and \\ are taken as typed', () async {
    final r = repo();
    for (final name in ['Awa 100%', 'Bintou_K', r'Chloé\D', 'Djeneba']) {
      await user(r, name);
    }
    expect(await namesOf(r, q: '%'), [
      'Awa 100%',
    ], reason: '[wildcards] « % » matched as a wildcard');
    expect(await namesOf(r, q: '_'), [
      'Bintou_K',
    ], reason: '[wildcards] « _ » matched as a wildcard');
    expect(await namesOf(r, q: r'\'), [
      r'Chloé\D',
    ], reason: r'[wildcards] « \ » read as an escape');
  });

  test(
    '[case] case is ignored, accented letters included (a control)',
    () async {
      final r = repo();
      await user(r, 'Élodie');
      expect(await namesOf(r, q: 'élodie'), ['Élodie']);
      expect(await namesOf(r, q: 'ÉLODIE'), ['Élodie']);
    },
  );

  test('[accents as typed] « elodie » does not find « Élodie » '
      '(a control: not folded)', () async {
    final r = repo();
    await user(r, 'Élodie');
    expect(await namesOf(r, q: 'elodie'), isEmpty);
  });

  // ── The count of each row, and `sharedPhone` (B22.5) ─────────────────────

  /// An account made by an e-mail code: it holds no number.
  Future<AuthUser> noNumber(AuthRepository r, String name) async {
    final email = 'list${n++}-$run@example.test';
    final code = (await r.requestEmailOtp(email)).devCode!;
    final v = await r.verifyEmailOtp(email, code);
    expect(v.ok, isTrue, reason: 'the premise: ${v.error}');
    final named = await r.updateUser(v.user!.id, name: name);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    return named!;
  }

  /// An account that TYPED [number], as `PATCH /me` does: nothing proves it,
  /// so several accounts can hold the same one.
  Future<AuthUser> typer(AuthRepository r, String name, String number) async {
    final u = await r.updateUser((await noNumber(r, name)).id, phone: number);
    expect(u?.phoneNumber, number, reason: 'the premise: the number is stored');
    return u!;
  }

  /// A new account that holds [number] as PROVEN, named [name].
  Future<AuthUser> prover(AuthRepository r, String name, String number) async {
    final v = await r.verifyOtp(number, (await r.requestOtp(number)).devCode!);
    expect(v.ok, isTrue, reason: 'the premise: ${v.error}');
    expect(v.user!.phoneVerified, isTrue, reason: 'the premise');
    return (await r.updateUser(v.user!.id, name: name))!;
  }

  /// The page's counts by name. A page gives a count for each of its rows,
  /// and for no other account.
  Future<Map<String, int>> counts(
    AuthRepository r, {
    String? status,
    String? q,
    bool sharedPhone = false,
    int page = 1,
    int pageSize = 100,
  }) async {
    final p = await r.listUsers(
      status: status,
      q: q,
      sharedPhone: sharedPhone,
      page: page,
      pageSize: pageSize,
    );
    expect(p.phoneAlsoOn.keys.toSet(), {
      for (final u in p.items) u.id,
    }, reason: '[count] a count for each row of the page, and no other');
    return {for (final u in p.items) u.name!: p.phoneAlsoOn[u.id]!};
  }

  /// The names `sharedPhone` lists, in its order, and its total.
  Future<(List<String>, int)> shared(
    AuthRepository r, {
    String? status,
    String? q,
    int page = 1,
    int pageSize = 100,
  }) async {
    final p = await r.listUsers(
      status: status,
      q: q,
      sharedPhone: true,
      page: page,
      pageSize: pageSize,
    );
    return ([for (final u in p.items) u.name!], p.total);
  }

  /// [shared] lists exactly [names], in that order, with [total].
  Future<void> expectShared(
    AuthRepository r,
    List<String> names,
    int total, {
    String? status,
    String? q,
    int page = 1,
    int pageSize = 100,
    required String reason,
  }) async {
    final (listed, counted) = await shared(
      r,
      status: status,
      q: q,
      page: page,
      pageSize: pageSize,
    );
    expect(listed, names, reason: reason);
    expect(counted, total, reason: '$reason (the total)');
  }

  test('[count] each row: how many OTHER accounts hold exactly its number, '
      'typed or proven, banned or not; none for no number', () async {
    final r = repo();
    final x = phone();
    await noNumber(r, 'Sans numéro');
    await typer(r, 'X1', x);
    final banned = await typer(r, 'X2 bannie', x);
    await r.setStatus(banned.id, 'banned');
    await typer(r, 'Seul', phone());
    // A number that only begins like another is not the same number.
    await typer(r, 'Plus long', '${x}1');
    expect(await counts(r), {
      'Sans numéro': 0,
      'X1': 1,
      'X2 bannie': 1,
      'Seul': 0,
      'Plus long': 0,
    }, reason: '[count]');

    // An account that PROVED the number counts like one that typed it.
    await prover(r, 'X3 prouvé', x);
    final after = await counts(r);
    expect(
      (after['X1'], after['X2 bannie'], after['X3 prouvé'], after['Seul']),
      (2, 2, 2, 0),
      reason: '[count] a proven holder',
    );
  });

  test('[count, one rule] for every row, its count is `othersWithPhone` of '
      'its number and id', () async {
    final r = repo();
    final x = phone();
    await noNumber(r, 'Sans numéro');
    await typer(r, 'X1', x);
    await typer(r, 'X2', x);
    await typer(r, 'X3', x);
    await typer(r, 'Seul', phone());
    final p = await r.listUsers(pageSize: 100);
    expect(p.items, hasLength(5), reason: 'the premise');
    for (final u in p.items) {
      final number = u.phoneNumber;
      expect(
        p.phoneAlsoOn[u.id],
        number == null ? 0 : await r.othersWithPhone(number, except: u.id),
        reason: '[count, one rule] ${u.name}',
      );
    }
    expect(p.phoneAlsoOn.values.toSet(), {0, 2}, reason: 'not all zeros');
  });

  test('[count, not narrowed] under a status or a search a row still counts '
      'every other account, listed or not', () async {
    final r = repo();
    final x = phone();
    await typer(r, 'Active', x);
    final banned = await typer(r, 'Bannie', x);
    await r.setStatus(banned.id, 'banned');
    expect(await counts(r, status: 'active'), {'Active': 1});
    expect(await counts(r, status: 'banned'), {'Bannie': 1});
    expect(await counts(r, q: 'activ'), {'Active': 1});
  });

  test('[count, page] a page carries the counts of its own rows', () async {
    final r = repo();
    final x = phone();
    await typer(r, 'A', x);
    await typer(r, 'B', x);
    await typer(r, 'C', phone());
    // Newest first: page 1 is C and B, page 2 is A.
    expect(await counts(r, pageSize: 2), {'C': 0, 'B': 1});
    expect(await counts(r, page: 2, pageSize: 2), {'A': 1});
  });

  test('[shared] only the accounts whose number another account holds; an '
      'account with no number never, even when several have none', () async {
    final r = repo();
    final x = phone();
    await noNumber(r, 'Sans 1');
    await noNumber(r, 'Sans 2');
    await typer(r, 'X1', x);
    await typer(r, 'Seul', phone());
    await typer(r, 'X2', x);
    await typer(r, 'Plus long', '${x}1');
    final (names, total) = await shared(r);
    expect(names.toSet(), {'X1', 'X2'}, reason: '[shared]');
    expect(total, 2, reason: '[shared] the total is the filter\'s');
    expect(await counts(r, sharedPhone: true), {'X1': 1, 'X2': 1});
  });

  test('[shared, order] the accounts of one number together: by number in '
      'byte order, then newest first', () async {
    final r = repo();
    final [low, high] = [phone(), phone()]..sort();
    await typer(r, 'H1', high);
    await typer(r, 'L1', low);
    await typer(r, 'H2', high);
    await typer(r, 'L2', low);
    expect(await namesOf(r), [
      'L2',
      'H2',
      'L1',
      'H1',
    ], reason: 'the premise: without the filter, newest first, numbers mixed');
    expect((await shared(r)).$1, [
      'L2',
      'L1',
      'H2',
      'H1',
    ], reason: '[shared, order]');
  });

  test('[order, time] newest first is by the creation time, not by the id: '
      'an account made first and dated later comes first, with the filter '
      'and without', () async {
    final r = repo();
    final x = phone();
    final first = await typer(r, 'Faite en premier', x);
    final second = await typer(r, 'Faite en second', x);
    // An id holds the instant it was made at, so everywhere else in this
    // file the id alone gives the order the creation time gives, and a list
    // sorted by the id only would pass. Not here.
    expect(
      second.id.compareTo(first.id),
      greaterThan(0),
      reason: 'the premise: by the id alone, the second comes first',
    );
    expect(await namesOf(r), [
      'Faite en second',
      'Faite en premier',
    ], reason: 'the premise: before the date is moved');
    await plantCreatedAt(r, [first.id], DateTime.utc(2100));
    const expected = ['Faite en premier', 'Faite en second'];
    expect(await namesOf(r), expected, reason: '[order, time]');
    expect((await shared(r)).$1, expected, reason: '[shared, order, time]');
  });

  test('[shared, order, bytes] numbers come in byte order, not in the '
      'database\'s own', () async {
    final r = repo();
    // A number stored with a space (nothing at the store refuses one; the
    // route's check does). In byte order the space comes before a digit;
    // under en_US.utf8 a space is ignored at the first level, so « +225 08… »
    // sorts AFTER « +22507… ». The twin's compareTo is byte order. On a
    // cluster whose default is already byte order (CI's, C.UTF-8) the two
    // agree and this case cannot fail there on Postgres: it discriminates
    // where the default is not, as docker-compose.yml's database is, and as
    // production's may be. `db/postgres_repositories_test.dart` has the same
    // question asked of the database alone, which says « skipped » where it
    // cannot tell.
    final tail = phone().substring(6);
    final (spaced, plain) = ('+225 08$tail', '+22507$tail');
    await typer(r, 'P1', plain);
    await typer(r, 'S1', spaced);
    await typer(r, 'P2', plain);
    await typer(r, 'S2', spaced);
    expect((await shared(r)).$1, [
      'S2',
      'S1',
      'P2',
      'P1',
    ], reason: '[shared, order, bytes]');
  });

  test('[shared, tie] one number, one instant: by id, descending', () async {
    final r = repo();
    final x = phone();
    final made = [
      for (final name in ['T1', 'T2', 'T3']) await typer(r, name, x),
    ];
    await plantCreatedAt(r, [
      for (final u in made) u.id,
    ], DateTime.utc(2026, 1, 1));
    final byIdDesc = [...made]..sort((a, b) => b.id.compareTo(a.id));
    expect(
      [for (final u in byIdDesc) u.id],
      isNot([for (final u in made) u.id]),
      reason:
          'the premise: insertion order must differ from the expected '
          'order, or the case cannot fail',
    );
    expect((await shared(r)).$1, [
      for (final u in byIdDesc) u.name,
    ], reason: '[shared, tie]');
  });

  test('[shared + status] an active account whose number is on a banned one '
      'is listed among the active, the banned one among the banned', () async {
    final r = repo();
    final x = phone();
    await typer(r, 'Active', x);
    final banned = await typer(r, 'Bannie', x);
    await r.setStatus(banned.id, 'banned');
    await typer(r, 'Seule', phone());
    const reason = '[shared + status]';
    await expectShared(r, ['Active'], 1, status: 'active', reason: reason);
    await expectShared(r, ['Bannie'], 1, status: 'banned', reason: reason);
  });

  test('[shared + q] the search narrows inside the shared accounts', () async {
    final r = repo();
    final x = phone();
    await typer(r, 'Awa', x);
    await typer(r, 'Bintou', x);
    // Named like one of them, and shares nothing.
    await typer(r, 'Awa seule', phone());
    await expectShared(r, ['Awa'], 1, q: 'awa', reason: '[shared + q]');
    expect((await shared(r, q: x.substring(4))).$1.toSet(), {'Awa', 'Bintou'});
  });

  test('[shared, page 2] the pages of the filter, with its total', () async {
    final r = repo();
    final x = phone();
    for (final name in ['A', 'B', 'C']) {
      await typer(r, name, x);
    }
    await typer(r, 'Seul', phone());
    const reason = '[shared, page 2]';
    await expectShared(r, ['C', 'B'], 3, pageSize: 2, reason: reason);
    await expectShared(r, ['A'], 3, page: 2, pageSize: 2, reason: reason);
  });

  test('[shared, none] no number is shared: no row, and a total of 0; a '
      'number one of two accounts left is shared no more', () async {
    final r = repo();
    final x = phone();
    await noNumber(r, 'Sans numéro');
    await typer(r, 'A', x);
    await typer(r, 'B', phone());
    await expectShared(r, [], 0, reason: '[shared, none]');

    final c = await typer(r, 'C', x);
    expect((await shared(r)).$2, 2, reason: 'the premise: A and C share');
    await r.updateUser(c.id, phone: '');
    await expectShared(r, [], 0, reason: '[shared] a number left');
    expect((await counts(r))['A'], 0);
  });
}
