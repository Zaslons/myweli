import 'dart:convert';
import 'dart:io';

import 'package:dart_frog/dart_frog.dart';
import 'package:myweli_backend/src/admin/admin_user_service.dart';
import 'package:myweli_backend/src/auth/principal.dart';
import 'package:myweli_backend/src/http/body_fields.dart';
import 'package:myweli_backend/src/responses.dart';

/// `POST /admin/users/{id}/ban`: block sign-in, end every session, silence
/// the phones. Audited. Body: none, or `{reason?}`.
///
/// A body that is there and cannot be read is 400 `invalid_body`: swallowing
/// it banned the person without the reason the admin had typed.
///
/// 400 `note_too_long` (over 500 code points), `invalid_input` (U+0000) · 403 `demo_account_locked`
/// (the stores' review account while its sign-in is open) · 404 `not_found`.
/// Design: docs/design/admin-clients-page-erase.md §3.5.
Future<Response> onRequest(RequestContext context, String id) async {
  if (context.request.method != HttpMethod.post) return methodNotAllowed();

  final Object? body;
  try {
    final sent = await context.request.body();
    body = sent.trim().isEmpty ? const <String, dynamic>{} : jsonDecode(sent);
  } catch (_) {
    return jsonError(HttpStatus.badRequest, 'invalid_body');
  }
  if (body is! Map<String, dynamic>) {
    return jsonError(HttpStatus.badRequest, 'invalid_body');
  }
  final reason = optionalString(body, 'reason');

  final adminId = principalOf(context)!.userId; // /admin guard guarantees admin
  return adminClientResponse(
    await context.read<AdminUserService>().ban(adminId, id, reason),
  );
}
