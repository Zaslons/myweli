import 'dart:io';

import 'package:dart_frog/dart_frog.dart';
import 'package:myweli_backend/src/auth/auth_repository.dart';
import 'package:myweli_backend/src/http/body_fields.dart';
import 'package:myweli_backend/src/observability/refresh_log.dart';
import 'package:myweli_backend/src/responses.dart';

/// `POST /auth/logout` — ends the session of the presented refresh token: its
/// whole family is deleted, the live token and its ancestors; the person's
/// other devices stay signed in. F3, docs/design/backend-session-end.md §3.2.
///
/// - **No oracle:** 204 whether a family was found or not. Possession of a
///   token of the family is the proof; no access token is asked for, since it
///   may have expired by the time someone signs out.
/// - **Outside the per-IP limit** (§3.6, `isIpLimitedPath`): a guess has to be
///   a 256-bit token and the answer is 204 either way, while a logout refused
///   429 would silently revoke nothing.
/// - One `auth_logout` line, never the token.
Future<Response> onRequest(RequestContext context) async {
  if (context.request.method != HttpMethod.post) return methodNotAllowed();

  final Map<String, dynamic> body;
  try {
    body = await context.request.json() as Map<String, dynamic>;
  } catch (_) {
    return jsonError(HttpStatus.badRequest, 'invalid_body');
  }
  // A non-text value throws `BodyFieldTypeError`, which the request
  // middleware answers 400 `invalid_body`, as on the refresh routes.
  final token = optionalString(body, 'refreshToken')?.trim() ?? '';
  if (token.isEmpty) return jsonError(HttpStatus.badRequest, 'invalid_body');

  final r = await context.read<AuthRepository>().logout(token);
  logLogoutOutcome(context, RefreshPrincipal.consumer, revoked: r.revoked);
  return Response(statusCode: HttpStatus.noContent);
}
