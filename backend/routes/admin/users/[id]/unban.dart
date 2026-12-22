import 'package:dart_frog/dart_frog.dart';
import 'package:myweli_backend/src/admin/admin_user_service.dart';
import 'package:myweli_backend/src/auth/principal.dart';
import 'package:myweli_backend/src/responses.dart';

/// `POST /admin/users/{id}/unban`: the person can sign in again. Audited.
/// Reads no body. Already active: 200, and nothing is written.
/// Design: docs/design/admin-clients-page-erase.md §3.6.
Future<Response> onRequest(RequestContext context, String id) async {
  if (context.request.method != HttpMethod.post) return methodNotAllowed();
  final adminId = principalOf(context)!.userId; // /admin guard guarantees admin
  return adminClientResponse(
    await context.read<AdminUserService>().unban(adminId, id),
  );
}
