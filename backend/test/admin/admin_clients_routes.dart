import 'dart:async';
import 'dart:convert';

import 'package:dart_frog/dart_frog.dart';
import 'package:mocktail/mocktail.dart';
import 'package:myweli_backend/src/access/membership_repository.dart';
import 'package:myweli_backend/src/access/membership_service.dart';
import 'package:myweli_backend/src/access/salon_owner_contacts.dart';
import 'package:myweli_backend/src/admin/admin_provider_service.dart';
import 'package:myweli_backend/src/admin/admin_user_service.dart';
import 'package:myweli_backend/src/admin/dispute_service.dart';
import 'package:myweli_backend/src/auth/auth_repository.dart';
import 'package:myweli_backend/src/auth/provider_auth_repository.dart';
import 'package:myweli_backend/src/auth/tokens.dart';
import 'package:myweli_backend/src/deposit_service.dart';
import 'package:myweli_backend/src/privacy/user_erasure_service.dart';
import 'package:myweli_backend/src/storage/storage_service.dart';
import 'package:myweli_backend/src/subscription/salon_subscription_repository.dart';
import 'package:myweli_backend/src/subscription/salon_subscription_service.dart';
import 'package:myweli_backend/src/validation/salon_validation_repository.dart';
import 'package:test/test.dart';

import '../../routes/admin/_middleware.dart' as admin_mw;
import '../../routes/admin/disputes/index.dart' as disputes_route;
import '../../routes/admin/providers/[id]/index.dart' as salon_route;
import '../../routes/admin/users/[id]/ban.dart' as ban_route;
import '../../routes/admin/users/[id]/erase.dart' as erase_route;
import '../../routes/admin/users/[id]/index.dart' as page_route;
import '../../routes/admin/users/[id]/unban.dart' as unban_route;
import '../../routes/admin/users/index.dart' as list_route;
import '../../routes/admin/users/lookup.dart' as lookup_route;
import '../../routes/me/index.dart' as me_route;
import '../http/observed.dart';
import 'admin_clients_world.dart';

class _MockRequestContext extends Mock implements RequestContext {}

/// The admin's Clients routes over a [ClientsWorld]: the REAL handlers,
/// behind the REAL admin gate and the edge that answers what they throw. Not
/// a test file.
class ClientsRoutes {
  ClientsRoutes(this.w, {AdminUserService? users})
    : _users = users ?? w.service();

  final ClientsWorld w;
  final AdminUserService _users;

  late final String admin = token('admin_0', 'admin');
  late final _members = InMemoryMembershipRepository();
  late final _accounts = InMemoryProviderAuthRepository(
    tokens: w.tokens,
    echoDevCode: true,
  );
  late final _disputes = DisputeService(
    w.disputes,
    w.appointments,
    DepositService(
      w.appointments,
      MembershipService(_members, _accounts),
      FakeStorageService(),
    ),
    w.audit,
  );
  late final _salons = AdminProviderService(
    w.providers,
    w.appointments,
    w.audit,
    SalonSubscriptionService(
      InMemorySalonSubscriptionRepository(),
      MembershipService(_members, _accounts),
      _members,
      w.providers,
      _accounts,
    ),
    validations: InMemorySalonValidationRepository(
      providers: w.providers,
      members: _members,
    ),
    members: _members,
    owners: SalonOwnerContacts(_members, _accounts),
    users: w.auth,
    disputes: w.disputes,
  );

  String token(String subject, String role) =>
      w.tokens.issueAccessToken(subject: subject, role: role).token;

  /// [raw] is the body as sent; else [body] as JSON; else none. [bearer] null
  /// is no token at all.
  Future<Response> send(
    String method,
    String path,
    Handler route, {
    Object? body,
    String? raw,
    required String? bearer,
  }) {
    final c = _MockRequestContext();
    when(() => c.request).thenReturn(
      Request(
        method,
        Uri.parse('http://localhost$path'),
        headers: {
          'content-type': 'application/json',
          if (bearer != null) 'Authorization': 'Bearer $bearer',
        },
        body: raw ?? (body == null ? null : jsonEncode(body)),
      ),
    );
    when(() => c.read<TokenService>()).thenReturn(w.tokens);
    when(() => c.read<AuthRepository>()).thenReturn(w.auth);
    when(() => c.read<UserErasureService>()).thenReturn(w.erasure);
    when(() => c.read<AdminUserService>()).thenReturn(_users);
    when(() => c.read<DisputeService>()).thenReturn(_disputes);
    when(() => c.read<AdminProviderService>()).thenReturn(_salons);
    return observed(route, c);
  }

  Future<Response> _asked(
    String method,
    String path,
    Handler route,
    Object? body,
    String? raw, {
    String? bearer,
  }) => send(
    method,
    path,
    admin_mw.middleware(route),
    body: body,
    raw: raw,
    bearer: bearer ?? admin,
  );

  Future<Response> list({String query = '', String method = 'GET'}) =>
      _asked(method, '/admin/users?$query', list_route.onRequest, null, null);

  Future<Response> page(String id, {String method = 'GET'}) => _asked(
    method,
    '/admin/users/$id',
    (c) => page_route.onRequest(c, id),
    null,
    null,
  );

  Future<Response> lookup(
    Object? body, {
    String? raw,
    String method = 'POST',
  }) =>
      _asked(method, '/admin/users/lookup', lookup_route.onRequest, body, raw);

  Future<Response> ban(
    String id, {
    Object? body,
    String? raw,
    String method = 'POST',
  }) => _asked(
    method,
    '/admin/users/$id/ban',
    (c) => ban_route.onRequest(c, id),
    body,
    raw,
  );

  Future<Response> unban(String id, {String? raw, String method = 'POST'}) =>
      _asked(
        method,
        '/admin/users/$id/unban',
        (c) => unban_route.onRequest(c, id),
        null,
        raw,
      );

  Future<Response> erase(
    String id,
    Object? body, {
    String? raw,
    String method = 'DELETE',
    String? bearer,
  }) => _asked(
    method,
    '/admin/users/$id/erase',
    (c) => erase_route.onRequest(c, id),
    body,
    raw,
    bearer: bearer,
  );

  Future<Response> openDispute(Object? body, {String method = 'POST'}) =>
      _asked(method, '/admin/disputes', disputes_route.onRequest, body, null);

  Future<Response> salon(String id, {String method = 'GET'}) => _asked(
    method,
    '/admin/providers/$id',
    (c) => salon_route.onRequest(c, id),
    null,
    null,
  );

  /// `DELETE /me`, by the person themself: no admin gate.
  Future<Response> deleteMe(String id) =>
      send('DELETE', '/me', me_route.onRequest, bearer: token(id, 'user'));
}

/// The answer's status and body, `null` when it has none.
Future<(int, Object?)> answered(Future<Response> answer) async {
  final r = await answer;
  final text = await r.body();
  return (r.statusCode, text.isEmpty ? null : jsonDecode(text));
}

/// An [answered] of [status] with exactly [body], nothing more.
Matcher answers(int status, [Object? body]) => isA<(int, Object?)>()
    .having((a) => a.$1, 'status', status)
    .having((a) => a.$2, 'body', body);
