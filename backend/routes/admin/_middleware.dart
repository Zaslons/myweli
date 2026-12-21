import 'dart:async';
import 'dart:io';

import 'package:dart_frog/dart_frog.dart';
import 'package:myweli_backend/src/auth/principal.dart';
import 'package:myweli_backend/src/responses.dart';

/// Trust boundary for `/admin/*` (docs/BACKEND.md §7 T17): every endpoint except
/// auth (login/refresh) requires an **admin** access token. Deny by default —
/// admins are global (they bypass tenant ownership), so this gate + the audit
/// log are the only things standing between the team and everyone's data.
///
/// **`Cache-Control: private, no-store` on every answer that passes back
/// through here** (docs/design/admin-salons-list-owner.md §3.4): each admin
/// handler's answer (the lists carry owners' addresses and phones), the
/// sign-in's and the refresh's (they carry tokens), and this gate's own 401
/// and 403. Not an answer built outside: a handler that throws (the
/// observability layer builds that 500, and the 400 `invalid_body`), the
/// query check's 400, the origin gate's 403, the sign-in limiter's 429, a
/// CORS preflight. None of those carries an account's data.
///
/// **The router's « no route here » passes through untouched.** dart_frog
/// mounts `/admin/providers` before `/admin/providers/<id>`, and the first
/// mount also matches the second's paths: its router answers the shared
/// [Router.routeNotFound], and the root router moves on to the next mount
/// only when it gets that very object back (an identity test). `copyWith`
/// builds a new answer, so stamping the header on it turned every admin route
/// under an `<id>` into a 404 (`test/admin_gate_routing_test.dart`). A path no
/// admin route matches therefore leaves with no `Cache-Control`.
Handler middleware(Handler handler) {
  return (context) async {
    final response = await _gate(handler, context);
    if (identical(response, Router.routeNotFound)) return response;
    return response.copyWith(headers: kPrivateNoStore);
  };
}

FutureOr<Response> _gate(Handler handler, RequestContext context) {
  final path = context.request.uri.path;
  if (path.startsWith('/admin/auth')) return handler(context);

  final principal = principalOf(context);
  if (principal == null) {
    return jsonError(HttpStatus.unauthorized, 'unauthorized');
  }
  if (principal.role != 'admin') {
    return jsonError(HttpStatus.forbidden, 'forbidden');
  }
  return handler(context);
}
