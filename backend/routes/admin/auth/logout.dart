import 'dart:io';

import 'package:dart_frog/dart_frog.dart';
import 'package:myweli_backend/src/admin/admin_auth_repository.dart';
import 'package:myweli_backend/src/admin/audit_log_repository.dart';
import 'package:myweli_backend/src/http/body_fields.dart';
import 'package:myweli_backend/src/observability/refresh_log.dart';
import 'package:myweli_backend/src/responses.dart';

/// `POST /admin/auth/logout` — the admin console's sign-out: the presented
/// token's whole family is deleted. F3, docs/design/backend-session-end.md
/// §3.2.
///
/// Under `/admin/auth`, which the admin middleware exempts, **on purpose**:
/// the proof is the refresh token, as on `/admin/auth/refresh`. A family that
/// was found is written to the admin audit log (`admin.logout`, the admin's
/// id only); an unknown token writes nothing, so the log cannot be filled by
/// anyone who does not hold a token.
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

  final r = await context.read<AdminAuthRepository>().logout(token);
  logLogoutOutcome(context, RefreshPrincipal.admin, revoked: r.revoked);
  final adminId = r.ownerId;
  if (r.revoked && adminId != null) {
    await context.read<AuditLogRepository>().append((
      actorAdminId: adminId,
      action: 'admin.logout',
      targetType: 'admin',
      targetId: adminId,
      reason: null,
      metadata: const {},
    ));
  }
  return Response(statusCode: HttpStatus.noContent);
}
