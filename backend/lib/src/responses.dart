import 'dart:io';

import 'package:dart_frog/dart_frog.dart';

import 'auth/auth_repository.dart';
import 'auth/provider_auth_repository.dart';

/// Standard error envelope (docs/BACKEND.md §2): `{ error, message? }`.
Response jsonError(
  int statusCode,
  String error, [
  String? message,
  Map<String, String>? headers,
]) => Response.json(
  statusCode: statusCode,
  headers: headers ?? const {},
  body: {'error': error, if (message != null) 'message': message},
);

/// An answer that belongs to one account, or to one salon's team: a salon's
/// revenue, the number of a client who booked it. Never stored by a cache,
/// shared or not.
const Map<String, String> kPrivateNoStore = {
  'Cache-Control': 'private, no-store',
};

/// **Storage could not be reached** — the one upload failure that is ours, not
/// the caller's.
///
/// `UploadVerificationService` fails CLOSED on an unreachable bucket, which is
/// right, but the refusal then travelled as a **400** alongside
/// `invalid_input` and `upload_too_large` — so "your file is wrong, fix it and
/// resend" and "our storage blinked, send exactly that again" were the same
/// answer. A client cannot tell those apart, and the honest one is the only
/// one worth retrying.
///
/// `Retry-After` because a 503 conventionally invites a retry, and each
/// retried claim costs a fresh HEAD against a bucket that is already failing.
Response storageUnavailable() => jsonError(
  HttpStatus.serviceUnavailable,
  'storage_unavailable',
  null,
  const {'retry-after': '5'},
);

/// 405 for an unsupported verb.
Response methodNotAllowed() =>
    jsonError(HttpStatus.methodNotAllowed, 'method_not_allowed');

/// Maps a service result's machine code to the conventional status: ok → 200
/// with [body]; `not_found` → 404; `forbidden` → 403; `invalid_state` → 409;
/// `storage_unavailable` → **503**; `rate_limited` → **429**; anything else →
/// 400. Keeps the lifecycle route handlers thin.
///
/// **This is not the only mapping in the codebase.** `POST /appointments`,
/// `POST /appointments/{id}/deposit` and `POST /appointments/{id}/review` each
/// carry their own switch, so a code added here alone reaches two surfaces out
/// of five — the trap `routes/appointments/index.dart` already documents in a
/// comment about a 409 that shipped as a 400.
Response resultResponse({
  required bool ok,
  required String? error,
  required Object? body,
}) {
  if (ok) return Response.json(body: body);
  switch (error) {
    case 'not_found':
      return jsonError(HttpStatus.notFound, 'not_found');
    case 'forbidden':
      return jsonError(HttpStatus.forbidden, 'forbidden');
    case 'verification_required':
      return jsonError(HttpStatus.forbidden, 'verification_required');
    case 'invalid_state':
      return jsonError(HttpStatus.conflict, 'invalid_state');
    case 'storage_unavailable':
      return storageUnavailable();
    // Per-identity rate limits (docs/design/backend-identity-rate-limits.md).
    // Written BEFORE anything emits it — the whole point of the ordering,
    // because `storage_unavailable` had to be retrofitted across four places
    // after the fact and shipped as a 400 from two of them in the meantime.
    case 'rate_limited':
      return jsonError(HttpStatus.tooManyRequests, 'rate_limited');
    default:
      return jsonError(HttpStatus.badRequest, error ?? 'error');
  }
}

/// The admin's salon-validation answers (B0.18 —
/// docs/design/salon-go-live-approval.md §3.2–§3.4, §3.8): the queue, the
/// detail, validate, refuse, « Lever la suspension », and « Marquer payé ».
///
/// Its own mapping, not [resultResponse]'s, because that one answers every
/// unknown code 400 — and every refusal here that is not about the request
/// itself is a **409**: the salon's state is in the way (another decision
/// won, a suspension, the gate, an offer), never the admin's input. The
/// gate's 409 carries `missing`, as the owner's publish does.
///
/// - 404 `not_found`;
/// - 409 `validation_not_pending`, `validation_refused_final`,
///   `not_suspended`, `provider_suspended`, `incomplete` (+ `missing`),
///   `no_owner`, `invalid_state`; and « Marquer payé »'s `no_offer`,
///   `paid_until_changed` (docs/design/admin-salon-page-offer-payment.md
///   §3.1);
/// - 400 `note_required`, `note_too_long`, `invalid_input`, `invalid_body`,
///   and any code not listed (the input was refused).
Response salonValidationResponse(({bool ok, String? error, Object? data}) r) {
  if (r.ok) return Response.json(body: r.data);
  final error = r.error ?? 'invalid_input';
  switch (error) {
    case 'not_found':
      return jsonError(HttpStatus.notFound, 'not_found');
    case 'incomplete':
      final missing = r.data is Map ? (r.data! as Map)['missing'] : null;
      return Response.json(
        statusCode: HttpStatus.conflict,
        body: {'error': 'incomplete', 'missing': missing ?? const <String>[]},
      );
    case 'validation_not_pending':
    case 'validation_refused_final':
    case 'not_suspended':
    case 'provider_suspended':
    case 'no_owner':
    case 'invalid_state':
    case 'no_offer':
    case 'paid_until_changed':
      return jsonError(HttpStatus.conflict, error);
    default:
      return jsonError(HttpStatus.badRequest, error);
  }
}

/// The admin's Clients answers: the list, a client's page, the lookup, the ban
/// and its lifting, the erase (docs/design/admin-clients-page-erase.md
/// §3.2–§3.7). `future_bookings` and `open_dispute` carry what blocks, beside
/// `error`.
///
/// **No default.** A code with no status here is our own omission, so it
/// throws and answers 500: a wrong 400 would tell the admin that what they
/// typed is at fault. A wrong password is a 403, never a 401, on which the
/// console renews its session and sends the request again: one press would
/// spend two of the five tries.
Response adminClientResponse(({bool ok, String? error, Object? data}) r) {
  if (r.ok) {
    return r.data == null
        ? Response(statusCode: HttpStatus.noContent)
        : Response.json(body: r.data);
  }
  switch (r.error) {
    case 'invalid_input' || 'note_too_long':
      return jsonError(HttpStatus.badRequest, r.error!);
    case 'not_found':
      return jsonError(HttpStatus.notFound, 'not_found');
    case 'demo_account_locked' || 'wrong_password':
      return jsonError(HttpStatus.forbidden, r.error!);
    case 'confirmation_mismatch' || 'email_unverified':
      return jsonError(HttpStatus.conflict, r.error!);
    case 'future_bookings' || 'open_dispute':
      return Response.json(
        statusCode: HttpStatus.conflict,
        body: {'error': r.error, ...r.data! as Map<String, dynamic>},
      );
    case 'locked_out':
      return jsonError(HttpStatus.tooManyRequests, 'locked_out');
    case 'throttle_unavailable':
      return jsonError(
        HttpStatus.serviceUnavailable,
        'throttle_unavailable',
        null,
        const {'retry-after': '5'},
      );
    default:
      throw StateError('adminClientResponse: no status for "${r.error}"');
  }
}

/// Shapes a login outcome as the **AuthSession** contract
/// (`{ tokens: {...}, user }` — every login endpoint returns this exact
/// nesting; drift here broke the web BFF once). Failures:
/// `account_suspended` → 403, anything else (otp_*) → 400.
Response authSessionResponse(OtpVerifyResult result) {
  if (!result.ok) {
    final status = result.error == 'account_suspended'
        ? HttpStatus.forbidden
        : HttpStatus.badRequest;
    return jsonError(status, result.error!);
  }
  final tokens = result.tokens!;
  return Response.json(
    body: {
      'tokens': {
        'accessToken': tokens.accessToken,
        'refreshToken': tokens.refreshToken,
        'expiresAt': tokens.expiresAt.toIso8601String(),
      },
      'user': result.user!.toJson(),
    },
  );
}

/// Maps an ID-token verifier failure to the conventional response:
/// malformed → 400 `invalid_token`; unconfigured → 503; else 401
/// `token_rejected`.
Response verifierError(String error) => switch (error) {
  'invalid_token' => jsonError(HttpStatus.badRequest, 'invalid_token'),
  'verifier_not_configured' => jsonError(
    HttpStatus.serviceUnavailable,
    'auth_not_configured',
  ),
  _ => jsonError(HttpStatus.unauthorized, 'token_rejected'),
};

/// Shapes a provider login outcome as the (FLAT — historical) ProviderSession
/// contract every provider login endpoint returns. Failures:
/// `provider_not_found` → 404, anything else (otp_*) → 400.
/// Team/invitation results (module `access` R2b): the error-code → status
/// mapping for TeamService outcomes.
Response teamResponse(
  ({bool ok, String? error, Object? data}) result, {
  int successStatus = HttpStatus.ok,
}) {
  if (result.ok) {
    return Response.json(statusCode: successStatus, body: result.data ?? {});
  }
  return switch (result.error) {
    'forbidden' => jsonError(HttpStatus.forbidden, 'forbidden'),
    'owner_protected' => jsonError(HttpStatus.forbidden, 'owner_protected'),
    // T69: the demo review account may never email a third party.
    'demo_account_locked' => jsonError(
      HttpStatus.forbidden,
      'demo_account_locked',
    ),
    'not_found' => jsonError(HttpStatus.notFound, 'not_found'),
    'member_exists' => jsonError(HttpStatus.conflict, 'member_exists'),
    'offer_required' => jsonError(HttpStatus.conflict, 'offer_required'),
    'seat_limit' => jsonError(HttpStatus.conflict, 'seat_limit'),
    'invitation_expired' => jsonError(
      HttpStatus.conflict,
      'invitation_expired',
    ),
    'invalid_state' => jsonError(HttpStatus.conflict, 'invalid_state'),
    'member_revoked' => jsonError(HttpStatus.conflict, 'member_revoked'),
    'invite_rate_limited' => jsonError(
      HttpStatus.tooManyRequests,
      'invite_rate_limited',
    ),
    _ => jsonError(HttpStatus.badRequest, result.error ?? 'invalid_input'),
  };
}

Response providerSessionResponse(
  ProviderVerifyResult result, {
  int successStatus = HttpStatus.ok,
}) {
  if (!result.ok) {
    final status = switch (result.error) {
      'provider_not_found' => HttpStatus.notFound,
      'provider_exists' => HttpStatus.conflict,
      // The address's account is linked to another Google (or Apple)
      // identity, never relinked (docs/design/auth-store-twins.md §3).
      'social_link_taken' => HttpStatus.conflict,
      _ => HttpStatus.badRequest,
    };
    return jsonError(status, result.error!);
  }
  final tokens = result.tokens!;
  return Response.json(
    statusCode: successStatus,
    body: {
      'provider': result.provider!.toJson(),
      'accessToken': tokens.accessToken,
      'refreshToken': tokens.refreshToken,
      'expiresAt': tokens.expiresAt.toIso8601String(),
    },
  );
}
