import 'package:dart_frog/dart_frog.dart';
import 'package:myweli_backend/src/admin/admin_user_service.dart';
import 'package:myweli_backend/src/responses.dart';

/// `GET /admin/users?status=&q=&phone=` — consumer management list,
/// paginated. Design: docs/design/admin-clients-page-erase.md §3.2;
/// `phone=shared` and each row's `phoneAlsoOn`:
/// docs/design/admin-clients-shared-number-in-list.md §4.
Future<Response> onRequest(RequestContext context) async {
  if (context.request.method != HttpMethod.get) return methodNotAllowed();
  final p = context.request.uri.queryParameters;
  final page = (int.tryParse(p['page'] ?? '') ?? 1).clamp(1, 1 << 30);
  final pageSize = (int.tryParse(p['pageSize'] ?? '') ?? 20).clamp(1, 100);
  return adminClientResponse(
    await context.read<AdminUserService>().list(
      status: p['status'],
      q: p['q'],
      phone: p['phone'],
      page: page,
      pageSize: pageSize,
    ),
  );
}
