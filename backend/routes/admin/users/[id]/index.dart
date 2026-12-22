import 'package:dart_frog/dart_frog.dart';
import 'package:myweli_backend/src/admin/admin_user_service.dart';
import 'package:myweli_backend/src/responses.dart';

/// `GET /admin/users/{id}`: a client's page. The account, its bookings, its
/// open disputes and its last suspension. Read-only, not audited.
/// Design: docs/design/admin-clients-page-erase.md §3.3.
Future<Response> onRequest(RequestContext context, String id) async {
  if (context.request.method != HttpMethod.get) return methodNotAllowed();
  return adminClientResponse(await context.read<AdminUserService>().detail(id));
}
