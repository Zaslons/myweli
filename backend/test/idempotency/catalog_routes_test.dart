import 'dart:convert';
import 'dart:io';

import 'package:dart_frog/dart_frog.dart';
import 'package:mocktail/mocktail.dart';
import 'package:myweli_backend/src/access/membership_repository.dart';
import 'package:myweli_backend/src/access/membership_service.dart';
import 'package:myweli_backend/src/auth/provider_auth_repository.dart';
import 'package:myweli_backend/src/auth/tokens.dart';
import 'package:myweli_backend/src/idempotency/idempotency_store.dart';
import 'package:myweli_backend/src/provider_catalog_service.dart';
import 'package:myweli_backend/src/providers_repository.dart';
import 'package:test/test.dart';

import '../../routes/providers/[id]/artists/index.dart' as artists;
import '../../routes/providers/[id]/services/index.dart' as services;

class _MockRequestContext extends Mock implements RequestContext {}

/// « Ajouter une prestation » and « Ajouter une fiche » created again on a
/// second try: the server had no way to know it was the same one
/// (docs/design/network-time-limits.md §2.2, decision 386).
void main() {
  final tokens = TokenService(secret: 'test-secret');
  late ProviderCatalogService catalog;
  late IdempotencyStore store;
  late String owner;
  late String manager;

  setUp(() async {
    final auth = InMemoryProviderAuthRepository(
      tokens: tokens,
      echoDevCode: true,
    );
    final memberships = InMemoryMembershipRepository();
    store = InMemoryIdempotencyStore();
    catalog = ProviderCatalogService(
      InMemoryProvidersRepository(),
      auth,
      MembershipService(memberships, auth),
    );
    Future<String> account(int n, String? salon) async {
      final r = await auth.register(
        email: 'idem$n@test.pro',
        authProvider: 'google',
        googleSub: 'idem-sub-$n',
        phoneNumber: '+22505000000${10 + n}',
        businessName: 'X$n',
        businessType: 'salon',
        providerId: salon,
      );
      return r.provider!.id;
    }

    owner = await account(1, 'provider1');
    await memberships.ensureOwner(
      providerId: 'provider1',
      accountId: owner,
      email: 'idem1@test.pro',
    );
    // A second account that may edit the SAME salon's catalogue.
    manager = await account(2, null);
    final invited = await memberships.invite(
      providerId: 'provider1',
      email: 'idem2@test.pro',
      role: 'manager',
      expiresAt: DateTime.now().add(const Duration(days: 1)),
    );
    await memberships.activate(invited!.id, manager);
  });

  for (final (name, route, body, list) in [
    (
      'services',
      services.onRequest,
      {'name': 'Tresses', 'price': 5000, 'durationMinutes': 60},
      () => catalog.listServices(owner, 'provider1'),
    ),
    (
      'artists',
      artists.onRequest,
      {'name': 'Fatou'},
      () => catalog.listArtists(owner, 'provider1'),
    ),
  ]) {
    group('POST /providers/{id}/$name', () {
      Future<Response> post(
        String account, {
        String? key,
        Map<String, Object?>? other,
      }) async {
        final context = _MockRequestContext();
        when(() => context.request).thenReturn(
          Request(
            'POST',
            Uri.parse('http://localhost/providers/provider1/$name'),
            headers: {
              'Authorization':
                  'Bearer ${tokens.issueAccessToken(subject: account, role: 'provider').token}',
              if (key != null) 'Idempotency-Key': key,
            },
            body: jsonEncode(other ?? body),
          ),
        );
        when(() => context.read<TokenService>()).thenReturn(tokens);
        when(() => context.read<ProviderCatalogService>()).thenReturn(catalog);
        when(() => context.read<IdempotencyStore>()).thenReturn(store);
        return route(context, 'provider1');
      }

      // The in-memory salon keeps its list from one test to the next: what
      // counts is what THIS one adds.
      late int before;
      Future<int> size() async => ((await list()).data! as List).length;
      Future<int> added() async => await size() - before;
      setUp(() async => before = await size());

      test('the same key twice: created once, the same answer again', () async {
        final first = await post(owner, key: 'key-00000001');
        final again = await post(owner, key: 'key-00000001');
        expect(first.statusCode, HttpStatus.created);
        expect(again.statusCode, HttpStatus.created);
        expect(again.headers['idempotent-replayed'], 'true');
        expect(first.headers['idempotent-replayed'], isNull);
        expect(await again.json(), await first.json());
        expect(await added(), 1);
      });

      test('another key, or none, is another one — as before', () async {
        await post(owner, key: 'key-00000001');
        await post(owner, key: 'key-00000002');
        await post(owner);
        await post(owner);
        expect(await added(), 4);
      });

      test('a key of one account never replays for another, on the same '
          'salon', () async {
        final mine = await post(owner, key: 'key-00000001');
        final theirs = await post(manager, key: 'key-00000001');
        expect(theirs.statusCode, HttpStatus.created);
        expect(theirs.headers['idempotent-replayed'], isNull);
        expect(
          (await theirs.json() as Map)['id'],
          isNot((await mine.json() as Map)['id']),
        );
        expect(await added(), 2);
      });

      test('a refusal frees the key: corrected, it goes through', () async {
        final refused = await post(
          owner,
          key: 'key-00000001',
          other: {...body, 'name': ''},
        );
        expect(refused.statusCode, HttpStatus.badRequest);
        final then = await post(owner, key: 'key-00000001');
        expect(then.statusCode, HttpStatus.created);
      });

      test(
        'the same key for something else is refused, nothing made',
        () async {
          await post(owner, key: 'key-00000001');
          final r = await post(
            owner,
            key: 'key-00000001',
            other: {...body, 'name': 'Autre'},
          );
          expect(r.statusCode, HttpStatus.unprocessableEntity);
          expect(await added(), 1);
        },
      );

      test('no session: refused before the key is read', () async {
        final context = _MockRequestContext();
        when(() => context.request).thenReturn(
          Request(
            'POST',
            Uri.parse('http://localhost/providers/provider1/$name'),
            headers: {'Idempotency-Key': 'key-00000001'},
            body: jsonEncode(body),
          ),
        );
        when(() => context.read<TokenService>()).thenReturn(tokens);
        final r = await route(context, 'provider1');
        expect(r.statusCode, HttpStatus.unauthorized);
      });
    });
  }
}
