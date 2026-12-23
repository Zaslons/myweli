import 'dart:io';

import 'package:dart_frog/dart_frog.dart';
import 'package:myweli_backend/src/admin/admin_user_service.dart';
import 'package:myweli_backend/src/http/body_fields.dart';
import 'package:myweli_backend/src/responses.dart';

/// `POST /admin/users/lookup` `{email}`: the client account holding one EXACT
/// address, proven or not. The console's « Trouver par e-mail ». Read-only,
/// not audited.
///
/// **POST, the address in the body:** a `GET ?email=` would put it in the
/// host's request log, which keeps the URL.
///
/// 200 `{id, email, emailVerified, status, createdAt, reviewAccount}`: no
/// name, no phone, no booking. 400 `invalid_body` (not a JSON object, or
/// `email` absent or not a string) · `invalid_input` (trimmed, 3 to 254
/// characters, exactly one `@`). 404 `not_found`: never a prefix, never a
/// list.
///
/// Design: docs/design/admin-clients-page-erase.md §3.4.
Future<Response> onRequest(RequestContext context) async {
  if (context.request.method != HttpMethod.post) return methodNotAllowed();

  final Object? body;
  try {
    body = await context.request.json();
  } catch (_) {
    return jsonError(HttpStatus.badRequest, 'invalid_body');
  }
  if (body is! Map<String, dynamic>) {
    return jsonError(HttpStatus.badRequest, 'invalid_body');
  }
  final email = optionalString(body, 'email');
  if (email == null) return jsonError(HttpStatus.badRequest, 'invalid_body');

  return adminClientResponse(
    await context.read<AdminUserService>().lookup(email),
  );
}
