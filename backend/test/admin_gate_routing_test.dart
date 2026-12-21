import 'dart:io';

import 'package:dart_frog/dart_frog.dart';
import 'package:http/http.dart' as http;
import 'package:myweli_backend/src/auth/tokens.dart';
import 'package:test/test.dart';

import '../routes/admin/_middleware.dart' as admin_mw;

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
/// socket, on a port the system picks.
void main() {
  final tokens = TokenService(secret: 'test-secret');
  final admin = tokens
      .issueAccessToken(subject: 'admin_1', role: 'admin')
      .token;
  late HttpServer server;
  late Uri base;

  /// One directory of `routes/admin/`: its routes behind the REAL gate.
  Handler dir(Router routes) => const Pipeline()
      .addMiddleware(admin_mw.middleware)
      .addHandler(routes.call);

  setUp(() async {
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
      );
    server = await serve(
      const Pipeline()
          .addMiddleware(provider<TokenService>((_) => tokens))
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
  }) async {
    final request = http.Request(method, base.resolve(path));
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
