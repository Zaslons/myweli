import 'dart:convert';
import 'dart:io';

import 'package:dart_frog/dart_frog.dart';
import 'package:mocktail/mocktail.dart';
import 'package:myweli_backend/src/access/membership_repository.dart';
import 'package:myweli_backend/src/access/salon_owner_contacts.dart';
import 'package:myweli_backend/src/admin/admin_auth_repository.dart';
import 'package:myweli_backend/src/admin/admin_provider_service.dart';
import 'package:myweli_backend/src/admin/disputes_repository.dart';
import 'package:myweli_backend/src/appointments/appointment_repository.dart';
import 'package:myweli_backend/src/auth/auth_repository.dart';
import 'package:myweli_backend/src/auth/demo_seam.dart';
import 'package:myweli_backend/src/auth/provider_auth_repository.dart';
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

import '../routes/admin/_middleware.dart' as admin_mw;
import '../routes/admin/auth/login.dart' as login_route;
import 'contract/openapi_shape.dart';
import 'validation/validation_routes_harness.dart';
import 'validation/validation_world.dart';

class _MockRequestContext extends Mock implements RequestContext {}

class _MockMembers extends Mock implements MembershipRepository {}

class _MockAccounts extends Mock implements ProviderAuthRepository {}

class _MockAdminProviders extends Mock implements AdminProviderService {}

/// The admin's Salons list shows each salon's owner
/// (docs/design/admin-salons-list-owner.md §3, §8 backend tests 2–6).
///
/// Driven through the REAL route behind the REAL admin gate
/// (`routes/admin/_middleware.dart`), over the in-memory world. Every address
/// is `example.com` or the stores' review identity: no real person's.
void main() {
  late ValidationWorld w;
  late ValidationRoutes routes;

  setUp(() {
    w = ValidationWorld();
    routes = ValidationRoutes(w);
  });

  Future<List<Map<String, dynamic>>> items(Response res) async =>
      ((await bodyOf(res))['items'] as List).cast<Map<String, dynamic>>();

  group('GET /admin/providers — each salon with its owner', () {
    test('a row is the salon document plus `owner`; a salon with no owner '
        'reads null, key present', () async {
      final a = await w.salon(name: 'Salon A', email: 'a@example.com');
      final alone = await w.providers.createSalon(
        name: 'Salon Seul',
        category: 'salon',
        phoneNumber: '+2250700000011',
      );
      final rows = await items(await routes.salons());
      final byId = {for (final r in rows) r['id'] as String: r};

      final rowA = byId[a.id]!;
      expect(rowA['owner'], {
        'accountId': a.ownerId,
        'email': 'a@example.com',
        'phone': startsWith('+22505'),
        'reviewAccount': false,
      });
      expect(
        {...rowA}..remove('owner'),
        jsonDecode(jsonEncode(await w.providers.byId(a.id))),
        reason: 'the salon document, unchanged',
      );

      final rowAlone = byId[alone['id']]!;
      expect(rowAlone.containsKey('owner'), isTrue);
      expect(rowAlone['owner'], isNull);
    });

    test('a phone-registered owner whose account holds an address: the '
        'address here, the phone on the queue (§3.2)', () async {
      final s = await w.salon(phoneOwner: true, email: 'tel@example.com');
      final asked = await w.provisioning.publish(s.id);
      expect(asked.accepted, isTrue, reason: '${asked.error}');

      final row = (await items(await routes.salons())).single;
      expect((row['owner'] as Map)['email'], 'tel@example.com');

      final queued = (await items(
        await routes.queue(query: 'state=pending'),
      )).single;
      expect(queued['ownerContact'], startsWith('+225'));
    });

    test('the stores\' review account is flagged', () async {
      await w.salon(email: kDemoProviderEmail);
      final row = (await items(await routes.salons())).single;
      expect((row['owner'] as Map)['reviewAccount'], isTrue);
    });

    test('`status=draft` keeps the drafts; `q` matches the salon\'s name, '
        'never its owner\'s address', () async {
      final live = await w.salon(name: 'Salon Ouvert', email: 'o@example.com');
      await w.validateLive(live.id);
      final draft = await w.salon(name: 'Salon Fermé', email: 'f@example.com');

      expect(
        (await items(
          await routes.salons(query: 'status=draft'),
        )).map((r) => r['id']),
        [draft.id],
      );
      expect(
        (await items(
          await routes.salons(query: 'status=active'),
        )).map((r) => r['id']),
        [live.id],
      );
      expect(
        (await items(
          await routes.salons(query: 'q=ouvert'),
        )).map((r) => r['id']),
        [live.id],
      );
      expect(
        await items(await routes.salons(query: 'q=o%40example.com')),
        isEmpty,
        reason: 'an address is found by the lookup, not by this search',
      );
    });

    test('equal ratings: by id, descending — two pages share no salon and '
        'skip none', () async {
      final ids = <String>[];
      for (var i = 0; i < 5; i++) {
        ids.add((await w.salon(email: 'p$i@example.com')).id);
      }
      final sorted = [...ids]..sort((x, y) => y.compareTo(x));
      final seen = <String>[];
      for (var page = 1; page <= 3; page++) {
        final body = await bodyOf(
          await routes.salons(query: 'page=$page&pageSize=2'),
        );
        expect(body['total'], 5);
        seen.addAll([
          for (final r in body['items'] as List) (r as Map)['id'] as String,
        ]);
      }
      expect(seen, sorted);
    });
  });

  group('the owner never reaches the public salon', () {
    test('after the list is read, the stored salon and the public answer '
        'hold no `owner`', () async {
      final s = await w.salon(email: 'secret@example.com');
      await w.validateLive(s.id);

      final row = (await items(await routes.salons())).single;
      expect(
        (row['owner'] as Map)['email'],
        'secret@example.com',
        reason: 'control: the list did carry the address',
      );

      expect((await w.providers.byId(s.id))!.containsKey('owner'), isFalse);
      final public = await routes.publicSalon(s.id);
      expect(public.statusCode, HttpStatus.ok);
      final text = await public.body();
      expect(
        (jsonDecode(text) as Map).containsKey('owner'),
        isFalse,
        reason:
            'the in-memory store hands out its stored maps, and this route '
            'spreads that map into its answer',
      );
      expect(text, isNot(contains('secret@example.com')));
    });
  });

  group('who may read it, and how', () {
    test('401 without a token; 403 for a Pro and for a client; 405', () async {
      final s = await w.salon(email: 'x@example.com');
      final anonymous = await routes.salons(anonymous: true);
      expect(anonymous.statusCode, HttpStatus.unauthorized);
      expect(await bodyOf(anonymous), {'error': 'unauthorized'});

      for (final role in ['provider', 'user']) {
        final res = await routes.salons(bearer: routes.token(s.ownerId, role));
        expect(res.statusCode, HttpStatus.forbidden, reason: role);
        expect(await bodyOf(res), {'error': 'forbidden'}, reason: role);
      }

      expect(
        (await routes.salons(method: 'POST')).statusCode,
        HttpStatus.methodNotAllowed,
      );
    });

    test('`page` and `pageSize` are clamped', () async {
      await w.salon(email: 'x@example.com');
      Future<(Object?, Object?)> asked(String query) async {
        final body = await bodyOf(await routes.salons(query: query));
        return (body['page'], body['pageSize']);
      }

      expect(await asked(''), (1, 20));
      expect(await asked('page=0&pageSize=0'), (1, 1));
      expect(await asked('page=-3&pageSize=1000'), (1, 100));
      expect(await asked('page=abc&pageSize=abc'), (1, 20));
    });
  });

  group('Cache-Control: private, no-store (§3.4)', () {
    const noStore = 'private, no-store';

    test('on the list: its 200, the gate\'s 401 and its 403', () async {
      final s = await w.salon(email: 'x@example.com');
      final ok = await routes.salons();
      expect(ok.statusCode, HttpStatus.ok);
      expect(ok.headers['Cache-Control'], noStore);
      expect(
        ok.headers['content-type'],
        contains('application/json'),
        reason: 'the header is added, the others are kept',
      );
      expect(
        (await routes.salons(anonymous: true)).headers['Cache-Control'],
        noStore,
      );
      expect(
        (await routes.salons(
          bearer: routes.token(s.ownerId, 'provider'),
        )).headers['Cache-Control'],
        noStore,
      );
    });

    test('on the other admin routes: the queue, a request\'s page, a 404, '
        'a 405', () async {
      final s = await w.salon(email: 'x@example.com');
      for (final res in [
        await routes.queue(query: 'state=pending'),
        await routes.detail(s.id),
        await routes.detail('nope'),
        await routes.queue(method: 'DELETE'),
      ]) {
        expect(
          res.headers['Cache-Control'],
          noStore,
          reason: '${res.statusCode}',
        );
      }
    });

    test('on the sign-in\'s answers, which carry tokens', () async {
      final repo = InMemoryAdminAuthRepository(tokens: w.tokens);
      await repo.ensureSeedAdmin(
        email: 'admin@example.com',
        password: 'pw1234567',
      );
      Future<Response> signIn(String password) {
        final c = _MockRequestContext();
        when(() => c.request).thenReturn(
          Request.post(
            Uri.parse('http://localhost/admin/auth/login'),
            body: jsonEncode({
              'email': 'admin@example.com',
              'password': password,
            }),
          ),
        );
        when(() => c.read<AdminAuthRepository>()).thenReturn(repo);
        return Future.value(admin_mw.middleware(login_route.onRequest)(c));
      }

      final ok = await signIn('pw1234567');
      expect(ok.statusCode, HttpStatus.ok);
      expect((await bodyOf(ok))['accessToken'], isNotNull);
      expect(ok.headers['Cache-Control'], noStore);

      final refused = await signIn('wrong');
      expect(refused.statusCode, HttpStatus.unauthorized);
      expect(refused.headers['Cache-Control'], noStore);
    });
  });

  group('a list that throws', () {
    test('answers the error envelope alone: no row, no address', () async {
      final broken = _MockAdminProviders();
      when(
        () => broken.list(
          status: any(named: 'status'),
          q: any(named: 'q'),
          page: any(named: 'page'),
          pageSize: any(named: 'pageSize'),
        ),
      ).thenThrow(StateError('row of owner@example.com'));

      final res = await routes.salonsObserved(broken);
      expect(res.statusCode, HttpStatus.internalServerError);
      final text = await res.body();
      expect(jsonDecode(text), {'error': 'internal_error'});
      expect(text, isNot(contains('example.com')));
    });
  });

  group('round trips (no N+1)', () {
    late _MockMembers members;
    late _MockAccounts accounts;
    late AdminProviderService service;

    setUp(() {
      members = _MockMembers();
      accounts = _MockAccounts();
      when(() => members.activeOwnersOf(any())).thenAnswer(
        (i) => w.members.activeOwnersOf(
          i.positionalArguments.single as Iterable<String>,
        ),
      );
      when(() => accounts.accountsByIds(any())).thenAnswer(
        (i) => w.auth.accountsByIds(
          i.positionalArguments.single as Iterable<String>,
        ),
      );
      service = AdminProviderService(
        w.providers,
        InMemoryAppointmentRepository(),
        w.audit,
        w.subscriptions,
        validations: w.validations,
        // The service's own membership reads are counted too: a per-row
        // read made outside the reader must not pass unseen.
        members: members,
        owners: SalonOwnerContacts(members, accounts),
        users: InMemoryAuthRepository(tokens: w.tokens, echoDevCode: true),
        disputes: InMemoryDisputesRepository(),
      );
    });

    Future<int> rowsOf({required int pageSize, String? q}) async {
      clearInteractions(members);
      clearInteractions(accounts);
      final r = await service.list(pageSize: pageSize, q: q);
      return ((r.data! as Map)['items'] as List).length;
    }

    test('one read of the owners and one of the accounts, for a page of 1 '
        'and for a page of 100; none for an empty page', () async {
      for (var i = 0; i < 100; i++) {
        await w.salon(email: 'n$i@example.com');
      }

      void onceEachAndNothingElse() {
        verify(() => members.activeOwnersOf(any())).called(1);
        verify(() => accounts.accountsByIds(any())).called(1);
        verifyNoMoreInteractions(members);
        verifyNoMoreInteractions(accounts);
      }

      expect(await rowsOf(pageSize: 1), 1);
      onceEachAndNothingElse();

      expect(await rowsOf(pageSize: 100), 100);
      onceEachAndNothingElse();

      expect(await rowsOf(pageSize: 100, q: 'aucun salon de ce nom'), 0);
      verifyZeroInteractions(members);
      verifyZeroInteractions(accounts);
    });
  });

  group('the contract (docs/api/openapi.yaml)', () {
    final shape = OpenApiShape();

    test('the 200 matches the document: every row, with an owner and '
        'without', () async {
      await w.salon(email: 'a@example.com');
      await w.salon(phoneOwner: true, email: 'b@example.com');
      await w.salon(email: kDemoProviderEmail);
      await w.providers.createSalon(
        name: 'Salon Seul',
        category: 'salon',
        phoneNumber: '+2250700000011',
      );

      final body = await bodyOf(await routes.salons());
      expect(
        shape.checkResponse('/admin/providers', 'get', 200, body),
        isEmpty,
      );
      final rows = (body['items'] as List).cast<Map<String, dynamic>>();
      expect(rows, hasLength(4));
      expect(rows.where((r) => r['owner'] == null), hasLength(1));
      expect(rows.every((r) => r.containsKey('owner')), isTrue);
    });

    test('…and the check is not blind to `owner`: an undeclared key, a '
        'missing one, a wrong type and a missing `owner` are each '
        'refused', () async {
      // The item is an open object (the salon document as stored), so only
      // its declared keys are checked. `owner` is one of them, closed. A
      // first draft typed the item as `Provider`, which the checker treats
      // as opaque: any owner passed.
      await w.salon(email: 'a@example.com');
      final body = await bodyOf(await routes.salons());
      final row = (body['items'] as List).single as Map<String, dynamic>;
      final owner = row['owner'] as Map<String, dynamic>;

      Map<String, dynamic> forged(Map<String, dynamic> item) => {
        ...body,
        'items': [item],
      };
      for (final (what, item) in [
        (
          'an undeclared key',
          {
            ...row,
            'owner': {...owner, 'name': 'Awa'},
          },
        ),
        (
          'no reviewAccount',
          {
            ...row,
            'owner': {...owner}..remove('reviewAccount'),
          },
        ),
        ('an address in place of the object', {...row, 'owner': 'a@b.test'}),
        ('no owner key', {...row}..remove('owner')),
        ('a status outside the enum', {...row, 'status': 'archived'}),
      ]) {
        expect(
          shape.checkResponse('/admin/providers', 'get', 200, forged(item)),
          isNotEmpty,
          reason: what,
        );
      }
    });

    test('the document says what the list does', () {
      final op = shape.operation('/admin/providers', 'get');
      final status = (op['parameters'] as YamlList).firstWhere(
        (p) => (p as YamlMap)['name'] == 'status',
      );
      expect(((status as YamlMap)['schema'] as YamlMap)['enum'], [
        'draft',
        'active',
        'suspended',
      ]);
      final description = op['description'] as String;
      expect(description, contains('name or its\nstreet address'));
      expect(description, contains('both descending'));
      expect(description, contains('private, no-store'));
    });
  });

  group('the queue and the request\'s page read the same owner (§3.2)', () {
    test('the request\'s page: `reviewAccount`, and an account phone of '
        '\'\' reads null', () async {
      final plain = await w.salon(email: 'a@example.com');
      final review = await w.salon(email: kDemoProviderEmail);

      final a = (await bodyOf(await routes.detail(plain.id)))['owner'] as Map;
      expect(a['reviewAccount'], isFalse);
      expect(a['email'], 'a@example.com');
      expect(a['phone'], startsWith('+22505'));
      expect(a['contact'], 'a@example.com');

      final r = (await bodyOf(await routes.detail(review.id)))['owner'] as Map;
      expect(r['reviewAccount'], isTrue);

      // An owner whose account holds no phone (a bare account).
      final bare = await w.auth.createMemberAccount(
        email: 'nu@example.com',
        authProvider: 'google',
        googleSub: 'sub-bare-detail',
      );
      final salon = await w.providers.createSalon(
        name: 'Salon Nu',
        category: 'salon',
        phoneNumber: '+2250700000012',
      );
      await w.members.ensureOwner(
        providerId: salon['id'] as String,
        accountId: bare.provider!.id,
        email: 'nu@example.com',
      );
      final b =
          (await bodyOf(await routes.detail(salon['id'] as String)))['owner']
              as Map;
      expect(b.containsKey('phone'), isTrue);
      expect(b['phone'], isNull, reason: "'' is no number");
    });

    test('the one edge: an account phone of \'\' and a row with no address '
        'give the row\'s stored contact, not a blank', () async {
      final bare = await w.auth.createMemberAccount(
        email: 'bord@example.com',
        authProvider: 'google',
        googleSub: 'sub-bare-queue',
      );
      final salon = await w.providers.createSalon(
        name: 'Salon Bord',
        category: 'salon',
        phoneNumber: '+2250700000013',
      );
      final id = salon['id'] as String;
      await w.members.ensureOwner(
        providerId: id,
        accountId: bare.provider!.id,
        email: '+2250700000099',
      );
      await w.providers.updateProfile(id, completeProfile);
      final asked = await w.provisioning.publish(id);
      expect(asked.accepted, isTrue, reason: '${asked.error} ${asked.data}');

      final queued = (await items(
        await routes.queue(query: 'state=pending'),
      )).single;
      expect(queued['ownerContact'], '+2250700000099');

      final owner = (await bodyOf(await routes.detail(id)))['owner'] as Map;
      expect(owner['contact'], '+2250700000099');
      expect(owner['phone'], isNull);
      expect(owner['email'], 'bord@example.com');
    });
  });
}
