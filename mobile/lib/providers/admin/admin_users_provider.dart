import 'package:flutter/foundation.dart';

import '../../models/api_response.dart';
import '../../services/admin/admin_service.dart';

/// The « Clients » list's tabs, in the order the console shows them:
/// « Tous » · « Actifs » · « Bannis ». A tab is its [status], never its place
/// in the row — the rule the Salons list took when « Brouillons » moved its
/// tabs (B20.1 — docs/design/admin-salons-list-owner.md §5.2).
enum AdminUsersTab {
  all(null),
  active('active'),
  banned('banned');

  const AdminUsersTab(this.status);

  /// The server's `?status=`; null asks for every client.
  final String? status;
}

/// Consumer (user) management state: filterable/searchable list + ban / unban.
/// Design: docs/design/admin-console-ui.md §3.
class AdminUsersProvider extends ChangeNotifier {
  AdminUsersProvider({AdminService? service})
    : _service = service ?? adminService;

  final AdminService _service;

  /// The tabs, in the order the console shows them.
  static const tabs = AdminUsersTab.values;

  bool _isLoading = false;
  String? _error;
  List<Map<String, dynamic>> _items = [];
  AdminUsersTab _tab = AdminUsersTab.all;
  String _query = '';
  bool _acting = false;
  String? _actionError;

  bool get isLoading => _isLoading;
  String? get error => _error;
  List<Map<String, dynamic>> get items => _items;
  AdminUsersTab get tab => _tab;

  /// The search the list applies, trimmed as it is sent; `''` for none. The
  /// shared search field follows it (B20.1 —
  /// docs/design/admin-salons-list-owner.md §2.6, §5.2).
  String get query => _query;
  bool get acting => _acting;
  String? get actionError => _actionError;

  Future<void> load() async {
    _isLoading = true;
    _error = null;
    notifyListeners();
    final res = await _service.users(status: _tab.status, q: _query);
    if (res.success && res.data != null) {
      _items = (res.data!['items'] as List? ?? const [])
          .cast<Map<String, dynamic>>();
    } else {
      _error = res.error ?? 'Erreur lors du chargement';
    }
    _isLoading = false;
    notifyListeners();
  }

  void setTab(AdminUsersTab tab) {
    if (_tab == tab) return;
    _tab = tab;
    load();
  }

  void search(String q) {
    _query = q.trim();
    load();
  }

  Future<bool> ban(String id, String reason) =>
      _act(_service.banUser(id, reason), id);

  Future<bool> unban(String id) => _act(_service.unbanUser(id), id);

  Future<bool> _act(
    Future<ApiResponse<Map<String, dynamic>>> call,
    String id,
  ) async {
    _acting = true;
    _actionError = null;
    notifyListeners();
    try {
      final res = await call;
      if (res.success && res.data != null) {
        final updated = res.data!;
        final keep = _tab.status == null || updated['status'] == _tab.status;
        final next = <Map<String, dynamic>>[];
        for (final r in _items) {
          if (r['id'] != id) {
            next.add(r);
          } else if (keep) {
            next.add({...r, ...updated});
          }
        }
        _items = next;
        return true;
      }
      _actionError = res.error ?? 'Action impossible';
      return false;
    } finally {
      _acting = false;
      notifyListeners();
    }
  }
}
