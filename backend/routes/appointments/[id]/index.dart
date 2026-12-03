import 'dart:io';

import 'package:dart_frog/dart_frog.dart';
import 'package:myweli_backend/src/appointments/appointment_enrichment.dart';
import 'package:myweli_backend/src/appointments/appointment_repository.dart';
import 'package:myweli_backend/src/appointments/journal_service.dart';
import 'package:myweli_backend/src/auth/principal.dart';
import 'package:myweli_backend/src/providers_repository.dart';
import 'package:myweli_backend/src/responses.dart';

/// `GET /appointments/{id}` — one appointment, by the caller's role, as
/// `GET /appointments` is:
/// - the **client** who booked it. Ownership enforced: another user's
///   appointment is 403, not 404-leaked (docs/BACKEND.md §3.3);
/// - its **salon** (`role=provider`), with the number the client gave
///   (decision 297 — docs/design/client-phone-for-salon.md §3.1).
Future<Response> onRequest(RequestContext context, String id) async {
  final principal = principalOf(context);
  if (principal == null) {
    return jsonError(HttpStatus.unauthorized, 'unauthorized');
  }
  if (context.request.method != HttpMethod.get) return methodNotAllowed();
  if (principal.role == 'provider') {
    final r = await context.read<JournalService>().booking(
      principal.userId,
      id,
      salonId: context.request.uri.queryParameters['salonId'],
    );
    if (!r.ok) return resultResponse(ok: false, error: r.error, body: null);
    return Response.json(body: r.data, headers: kPrivateNoStore);
  }

  final appointment = await context.read<AppointmentRepository>().byId(id);
  if (appointment == null) {
    return jsonError(HttpStatus.notFound, 'not_found');
  }
  if (appointment['userId'] != principal.userId) {
    return jsonError(HttpStatus.forbidden, 'forbidden');
  }
  // The salon's facts ride the payload: this route owns the relationship, so
  // it is the one that may serve them for a salon the public read hides
  // (Decision C).
  final enriched = await withProviderFactsOne(
    context.read<ProvidersRepository>(),
    appointment,
  );
  return Response.json(body: enriched);
}
