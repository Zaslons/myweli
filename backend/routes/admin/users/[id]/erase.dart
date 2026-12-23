import 'dart:io';

import 'package:dart_frog/dart_frog.dart';
import 'package:myweli_backend/src/admin/admin_user_service.dart';
import 'package:myweli_backend/src/auth/principal.dart';
import 'package:myweli_backend/src/http/body_fields.dart';
import 'package:myweli_backend/src/responses.dart';

/// `DELETE /admin/users/{id}/erase` — erase a consumer account. Audited,
/// irreversible. Body: `{confirmEmail, reason, caseRef?, password}`.
///
/// Runs the same cascade as `DELETE /me` (`UserErasureService`, threat T59).
/// Exists because an erasure request arrives by e-mail, from someone who may no
/// longer be able to sign in — the privacy policy promises erasure to them too.
///
/// **DELETE on a sub-path, not on `/admin/users/{id}`.** That path already
/// serves the read-only support view, and putting an irreversible action on the
/// same URL a support agent loads to *look* at someone is how a mis-typed verb
/// becomes an incident. The verb is still DELETE, because that is what it does.
///
/// 204, or the first refusal in this order: 400 `invalid_body`,
/// `invalid_input` · 404 `not_found` · 403 `demo_account_locked` · 409
/// `confirmation_mismatch`, `email_unverified`, `future_bookings` (with
/// `bookings` and `total`), `open_dispute` (with `disputes`) · the admin's
/// password: 403 `wrong_password`, 429 `locked_out`, 503
/// `throttle_unavailable`. Nobody at MyWeli can cancel the bookings that
/// block: only the client can, and the salon can refuse one it has not
/// confirmed yet. No `Idempotency-Key`: a repeat after a success answers 404.
///
/// Design: docs/design/admin-clients-page-erase.md §3.7.
Future<Response> onRequest(RequestContext context, String id) async {
  if (context.request.method != HttpMethod.delete) return methodNotAllowed();

  final Object? body;
  try {
    body = await context.request.json();
  } catch (_) {
    return jsonError(HttpStatus.badRequest, 'invalid_body');
  }
  if (body is! Map<String, dynamic>) {
    return jsonError(HttpStatus.badRequest, 'invalid_body');
  }

  final adminId = principalOf(context)!.userId; // /admin guard guarantees admin
  return adminClientResponse(
    await context.read<AdminUserService>().erase(
      adminId,
      id,
      // Absent: empty, which the service refuses as `invalid_input`.
      confirmEmail: optionalString(body, 'confirmEmail') ?? '',
      reason: optionalString(body, 'reason') ?? '',
      caseRef: optionalString(body, 'caseRef'),
      password: optionalString(body, 'password') ?? '',
    ),
  );
}
