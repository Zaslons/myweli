import 'package:dart_frog/dart_frog.dart';
import 'package:myweli_backend/src/admin/admin_provider_service.dart';
import 'package:myweli_backend/src/responses.dart';

/// `GET /admin/providers/{id}` — read-only support view: the provider + its
/// bookings, each with its client's id and name.
/// Design: docs/design/admin-clients-page-erase.md §3.8.
Future<Response> onRequest(RequestContext context, String id) async {
  if (context.request.method != HttpMethod.get) return methodNotAllowed();
  final r = await context.read<AdminProviderService>().detail(id);
  return resultResponse(ok: r.ok, error: r.error, body: r.data);
}
