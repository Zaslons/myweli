import 'dart:convert';
import 'dart:io';

import 'package:dart_frog/dart_frog.dart';
import 'package:http/http.dart' as http;
import 'package:myweli_backend/src/admin/admin_user_service.dart';
import 'package:myweli_backend/src/auth/tokens.dart';
import 'package:test/test.dart';

import '../routes/admin/_middleware.dart' as admin_mw;
import '../routes/admin/users/[id]/ban.dart' as ban_route;
import '../routes/admin/users/[id]/erase.dart' as erase_route;
import '../routes/admin/users/[id]/index.dart' as client_route;
import '../routes/admin/users/[id]/unban.dart' as unban_route;
import '../routes/admin/users/index.dart' as clients_route;
import '../routes/admin/users/lookup.dart' as lookup_route;
import 'admin/admin_clients_world.dart';

/// The admin gate behind a REAL router
/// (docs/design/admin-salons-list-owner.md §3.4).
///
/// Every other test of the gate calls `middleware(route)(context)` directly,
/// which is right for what the gate answers and blind to what the router does
/// with that answer. dart_frog builds one router per directory, each behind
/// the directory's middleware, and mounts them on a root router, a directory
/// before its `<id>` child. The first mount also matches the child's paths;
/// its router answers the shared `Router.routeNotFound`, and the root moves
/// on to the next mount only when it gets that very object back. The first
/// version of the `Cache-Control` change copied every answer to add the
/// header: the copy was no longer that object, and every admin route under an
/// `<id>` (a salon's page, suspend, restore, « Marquer payé », the KYC
/// decisions, the disputes, a client's page) answered 404 to a signed-in
/// admin, with all 3215 unit tests green.
///
/// So this test builds the tree as the generated server does and asks over a
/// socket, on a port the system picks. The tree is written by hand: it proves
/// the shape, not dart_frog's own output. The Clients' part holds the REAL
/// handlers, in the order `dart_frog build` 1.2.15 wrote them in on
/// 2026-12-22 (docs/design/admin-clients-page-erase.md §3.4, §8.3).
void main() {
  final tokens = TokenService(secret: 'test-secret');
  final admin = tokens
      .issueAccessToken(subject: 'admin_1', role: 'admin')
      .token;
  late HttpServer server;
  late Uri base;
  late ClientsWorld clients;

  /// One directory of `routes/admin/`: its routes behind the REAL gate.
  Handler dir(Router routes) => const Pipeline()
      .addMiddleware(admin_mw.middleware)
      .addHandler(routes.call);

  setUp(() async {
    clients = ClientsWorld();
    final users = clients.service();
    Response say(String what) => Response(body: what);
    final root = Router()
      // routes/admin/providers/index.dart
      ..mount(
        '/admin/providers',
        (RequestContext c) => dir(Router()..all('/', (_) => say('list')))(c),
      )
      // routes/admin/providers/[id]/{index,suspend}.dart
      ..mount(
        '/admin/providers/<id>',
        (RequestContext c, String id) => dir(
          Router()
            ..all('/suspend', (_) => say('suspend $id'))
            ..all('/', (_) => say('salon $id')),
        )(c),
      )
      // routes/admin/providers/[id]/subscription/paid.dart
      ..mount(
        '/admin/providers/<id>/subscription',
        (RequestContext c, String id) =>
            dir(Router()..all('/paid', (_) => say('paid $id')))(c),
      )
      // routes/admin/users/{lookup,index}.dart
      ..mount(
        '/admin/users',
        (RequestContext c) => dir(
          Router()
            ..all('/lookup', lookup_route.onRequest)
            ..all('/', clients_route.onRequest),
        )(c),
      )
      // routes/admin/users/[id]/{ban,erase,unban,index}.dart
      ..mount(
        '/admin/users/<id>',
        (RequestContext c, String id) => dir(
          Router()
            ..all('/ban', (RequestContext c) => ban_route.onRequest(c, id))
            ..all('/erase', (RequestContext c) => erase_route.onRequest(c, id))
            ..all('/unban', (RequestContext c) => unban_route.onRequest(c, id))
            ..all('/', (RequestContext c) => client_route.onRequest(c, id)),
        )(c),
      );
    server = await serve(
      const Pipeline()
          .addMiddleware(provider<TokenService>((_) => tokens))
          .addMiddleware(provider<AdminUserService>((_) => users))
          .addHandler(root.call),
      InternetAddress.loopbackIPv4,
      0,
    );
    base = Uri.parse('http://${server.address.host}:${server.port}');
  });

  tearDown(() => server.close(force: true));

  Future<http.Response> ask(
    String method,
    String path, {
    String? bearer,
    Object? body,
  }) async {
    final request = http.Request(method, base.resolve(path));
    if (body != null) request.body = jsonEncode(body);
    if (bearer != null) request.headers['authorization'] = 'Bearer $bearer';
    return http.Response.fromStream(await request.send());
  }

  test('the tree has the shape this test builds: a directory with a route '
      'file, and an [id] directory under it', () {
    for (final parent in ['providers', 'users', 'kyc', 'disputes']) {
      expect(
        File('routes/admin/$parent/index.dart').existsSync(),
        isTrue,
        reason: parent,
      );
      expect(
        Directory(
          'routes/admin/$parent',
        ).listSync().whereType<Directory>().any((d) => d.path.contains('[')),
        isTrue,
        reason: '$parent has a dynamic child',
      );
    }
  });

  test('a signed-in admin reaches the list AND every route under an <id>, '
      'each with the header', () async {
    for (final (method, path, body) in [
      ('GET', '/admin/providers', 'list'),
      ('GET', '/admin/providers/provider_1', 'salon provider_1'),
      ('POST', '/admin/providers/provider_1/suspend', 'suspend provider_1'),
      (
        'POST',
        '/admin/providers/provider_1/subscription/paid',
        'paid provider_1',
      ),
    ]) {
      final res = await ask(method, path, bearer: admin);
      expect(res.statusCode, HttpStatus.ok, reason: '$method $path');
      expect(res.body, body, reason: '$method $path');
      expect(
        res.headers['cache-control'],
        'private, no-store',
        reason: '$method $path',
      );
    }
  });

  test('without a token, and with a Pro\'s, a route under an <id> is still '
      'refused, with the header', () async {
    final anonymous = await ask('GET', '/admin/providers/provider_1');
    expect(anonymous.statusCode, HttpStatus.unauthorized);
    expect(anonymous.headers['cache-control'], 'private, no-store');

    final pro = tokens.issueAccessToken(subject: 'p1', role: 'provider').token;
    final refused = await ask(
      'POST',
      '/admin/providers/provider_1/suspend',
      bearer: pro,
    );
    expect(refused.statusCode, HttpStatus.forbidden);
    expect(refused.headers['cache-control'], 'private, no-store');
  });

  test('POST /admin/users/lookup is the lookup, not the page of a client '
      'whose id is « lookup »', () async {
    final id = await clients.google();
    const path = '/admin/users/lookup';
    final found = await ask(
      'POST',
      path,
      bearer: admin,
      body: {'email': 'client@example.test'},
    );
    expect(found.statusCode, HttpStatus.ok);
    expect((jsonDecode(found.body) as Map)['id'], id);
    expect(found.headers['cache-control'], 'private, no-store');
    // The page answers a GET: 404 there, 405 here.
    final page = await ask('GET', path, bearer: admin);
    expect(page.statusCode, HttpStatus.methodNotAllowed);
  });

  test('the list, a client\'s page, ban, unban and erase each reach their own '
      'handler, the erase\'s body included', () async {
    await clients.admin();
    final signed = tokens
        .issueAccessToken(subject: 'admin_0', role: 'admin')
        .token;
    final id = await clients.google();
    Future<Object?> json(String method, String path, [Object? body]) async =>
        jsonDecode((await ask(method, path, bearer: signed, body: body)).body);

    expect(((await json('GET', '/admin/users'))! as Map)['total'], 1);
    final page = (await json('GET', '/admin/users/$id'))! as Map;
    expect(page['id'], id);
    expect(page.containsKey('bookings'), isTrue);
    final banned = (await json('POST', '/admin/users/$id/ban'))! as Map;
    expect(banned['status'], 'banned');
    final back = (await json('POST', '/admin/users/$id/unban'))! as Map;
    expect(back['status'], 'active');
    final erased = await ask(
      'DELETE',
      '/admin/users/$id/erase',
      bearer: signed,
      body: {
        'confirmEmail': 'client@example.test',
        'reason': 'test_account',
        'password': ClientsWorld.password,
      },
    );
    expect(erased.statusCode, HttpStatus.noContent);
    expect(await clients.auth.userById(id), isNull);
  });

  test('a path no admin route matches: the router\'s own 404, which the '
      'gate does not stamp', () async {
    final res = await ask(
      'GET',
      '/admin/providers/provider_1/nope',
      bearer: admin,
    );
    expect(res.statusCode, HttpStatus.notFound);
    expect(res.body, 'Route not found');
    expect(res.headers.containsKey('cache-control'), isFalse);
  });
}
