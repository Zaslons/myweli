import 'dart:io';

import 'package:dart_frog/dart_frog.dart';
import 'package:myweli_backend/src/auth/auth_repository.dart';
import 'package:myweli_backend/src/auth/principal.dart';
import 'package:myweli_backend/src/http/body_fields.dart';
import 'package:myweli_backend/src/privacy/user_erasure_service.dart';
import 'package:myweli_backend/src/responses.dart';
import 'package:myweli_backend/src/storage/storage_service.dart';
import 'package:myweli_backend/src/upload_verification_service.dart';
import 'package:myweli_backend/src/validators.dart';

/// `/me` — the signed-in user's own account. Protected: the principal comes
/// from the access token, so a caller can only ever read/mutate themselves
/// (docs/BACKEND.md §3.3). GET reads the profile; PATCH updates profile fields;
/// DELETE erases it — future pending/confirmed bookings → 409
/// `future_bookings` (settle the agenda first, exactly as `/me/provider`
/// does). See `UserErasureService` for what erasure means, and
/// docs/design/account-deletion-erasure.md for why each table gets the verb
/// it gets.
Future<Response> onRequest(RequestContext context) async {
  final principal = principalOf(context);
  if (principal == null) {
    return jsonError(HttpStatus.unauthorized, 'unauthorized');
  }

  final repo = context.read<AuthRepository>();

  switch (context.request.method) {
    case HttpMethod.get:
      final user = await repo.userById(principal.userId);
      if (user == null) {
        return jsonError(HttpStatus.notFound, 'not_found');
      }
      return Response.json(body: user.toJson());

    case HttpMethod.patch:
      final Map<String, dynamic> body;
      try {
        body = await context.request.json() as Map<String, dynamic>;
      } catch (_) {
        return jsonError(HttpStatus.badRequest, 'invalid_body');
      }
      // Every field read by type FIRST: the avatar promotion below moves an
      // object out of `pending/`, and a wrong-typed `name` read after it used
      // to fail the request (a 500, then) with the move already made
      // (docs/design/phone-leftovers.md §3).
      final name = optionalString(body, 'name');
      final email = optionalString(body, 'email');
      // Contact phone (auth overhaul: phone is a contact attribute, not the
      // identity — unverified until proven via SMS later). '' clears it.
      final phone = optionalString(body, 'phone');
      var avatarUrl = optionalString(body, 'avatarUrl');
      if (phone != null && phone.isNotEmpty && !isValidPhoneNumber(phone)) {
        return jsonError(HttpStatus.badRequest, 'invalid_phone');
      }
      // **The address changes only proven** (B16.3,
      // docs/design/account-email-change.md §3.2, decision 261). This route
      // used to store it as typed, unproven, and every sign-in found an
      // account by it: the address's real owner, signing in later, landed in
      // the typer's account. The app sends `email` on every save — its own,
      // or '' without one — so the address as stored is accepted and changes
      // nothing; a different one, '' included, is refused BEFORE anything is
      // written, the avatar's promotion included. A change goes through
      // `/me/email/otp/request` and `/me/email/otp/verify`.
      if (email != null) {
        final current = await repo.userById(principal.userId);
        if (current == null) {
          return jsonError(HttpStatus.notFound, 'not_found');
        }
        final stored = (current.email ?? '').trim().toLowerCase();
        if (email.trim().toLowerCase() != stored) {
          return jsonError(HttpStatus.conflict, 'email_change_requires_code');
        }
      }
      // **The avatar was stored exactly as sent — no origin check, no
      // promotion.** Two consequences: any string at all became someone's
      // avatar and was served back from our own domain, and a genuine upload
      // stayed under `pending/` until production's daily expiry deleted it,
      // leaving a url in Postgres pointing at nothing.
      //
      // Unchanged avatars re-send the promoted url the client was given, so
      // the user's CURRENT avatar is the one non-pending value allowed through.
      //
      // A null base means dev/Fake storage: no delivery origin exists to
      // validate against, and rejecting here would break the local loop. Same
      // posture as the gallery, which also skips promotion under a Fake.
      // The stored avatar before this write, so the one it replaces can be
      // erased after it (B2, decision 292,
      // docs/design/consumer-privacy-truth.md §3.2). Read only when the
      // request names an avatar: a save without one changes none.
      final avatarBefore = avatarUrl == null
          ? null
          : (await repo.userById(principal.userId))?.avatarUrl;
      final verifier = context.read<UploadVerificationService>();
      final base = verifier.publicBaseUrl;
      if (avatarUrl != null && avatarUrl.isNotEmpty && base != null) {
        final v = await verifier.promoteNewUrls(
          [avatarUrl],
          publicBaseUrl: base,
          alreadyStored: {if (avatarBefore != null) avatarBefore},
          bucket: StorageBucket.public,
        );
        if (!v.ok) {
          return jsonError(HttpStatus.badRequest, v.error ?? 'invalid_input');
        }
        avatarUrl = v.urls.first;
      }
      final updated = await repo.updateUser(
        principal.userId,
        name: name,
        avatarUrl: avatarUrl,
        phone: phone,
      );
      if (updated == null) {
        return jsonError(HttpStatus.notFound, 'not_found');
      }
      // After the write, on the STORED values: a re-sent current url, or the
      // `pending/` url of a photo already promoted, stores the same url and
      // erases nothing. Best effort — never fails the request.
      if (avatarUrl != null) {
        await context.read<UserErasureService>().eraseReplacedAvatar(
          userId: principal.userId,
          before: avatarBefore,
          after: updated.avatarUrl,
        );
      }
      return Response.json(body: updated.toJson());

    case HttpMethod.delete:
      // **Consumers only, and the gate is not cosmetic.** `device_tokens` and
      // `notifications` hold PROVIDER rows too — `user_id` is whatever the
      // token's `sub` is, with a `role` column beside it — so a cascade keyed on
      // `user_id` alone would reach across the consumer/pro boundary if a pro
      // token ever arrived here. Pros delete through `/me/provider`, which
      // settles their agenda and unpublishes their salons first.
      if (principal.role != 'user') {
        return jsonError(HttpStatus.forbidden, 'forbidden');
      }
      // The whole cascade lives in the service (L1, threat T59) — including the
      // T48 client-base anonymisation this route used to run itself, which sat
      // AFTER the identity delete and could therefore be orphaned by a throw.
      final res = await context.read<UserErasureService>().eraseUser(
        principal.userId,
      );
      if (!res.ok) {
        // Same mapping as `/me/provider` (`_delete` in
        // `me/provider/index.dart`):
        // an unsettled agenda is a CONFLICT the caller can resolve, not a
        // missing resource. Anything else here is a vanished user.
        return res.error == 'future_bookings'
            ? jsonError(HttpStatus.conflict, 'future_bookings')
            : jsonError(HttpStatus.notFound, res.error ?? 'not_found');
      }
      return Response(statusCode: HttpStatus.noContent);

    default:
      return methodNotAllowed();
  }
}
