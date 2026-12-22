import 'dart:io';

import 'package:dart_frog/dart_frog.dart';
import 'package:myweli_backend/src/admin/admin_provider_service.dart';
import 'package:myweli_backend/src/auth/principal.dart';
import 'package:myweli_backend/src/http/body_fields.dart';
import 'package:myweli_backend/src/responses.dart';

/// `POST /admin/providers/{id}/subscription/paid`
/// `{months, reason?, expectedPaidUntil?}` — record that the salon paid
/// (docs/design/admin-salon-page-offer-payment.md §3.1). MyWeli holds no
/// money: this moves a date (T54: `paid_until` flips only through this
/// audited action), and republishes a billing-unpublished salon when the
/// publish gate passes.
///
/// `reason` is the admin's note, kept in the Journal. `expectedPaidUntil` is
/// the paid-until date the caller showed: absent, nothing is compared; null,
/// it showed « no payment yet ».
///
/// 200: the offer object. 400 `invalid_body` · `invalid_input` ·
/// `note_too_long`. 404 `not_found`: no such salon. 409, nothing written:
/// `no_offer`, `paid_until_changed`. Admin-only by the `/admin` middleware
/// (T17).
Future<Response> onRequest(RequestContext context, String id) async {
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
  final note = optionalString(body, 'reason');
  final expected = optionalString(body, 'expectedPaidUntil');
  final adminId = principalOf(context)!.userId; // /admin guard guarantees admin
  final r = await context.read<AdminProviderService>().markSubscriptionPaid(
    adminId,
    id,
    body['months'],
    note: note,
    // The reader answers null for an absent key and for a JSON null, and the
    // two ask for different things.
    expectedPaidUntil: body.containsKey('expectedPaidUntil')
        ? (value: expected)
        : null,
  );
  return salonValidationResponse(r);
}
