import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/utils/salon_id.dart';
import '../../models/admin_provider_account_lookup.dart';
import '../../models/admin_salon_validation.dart';
import '../../models/api_response.dart';
import '../../services/admin/admin_response.dart';
import '../../services/admin/admin_service.dart';
import 'admin_auth_provider.dart';
import 'admin_salon_validation_count_provider.dart';
import 'admin_session_end.dart';

/// The Salons list's tabs, in the order the console shows them: « Tous » ·
/// « Brouillons » · « Actifs » · « Suspendus » (B20.1 —
/// docs/design/admin-salons-list-owner.md §2.2).
///
/// A tab is its [status], never its place in the row: « Brouillons » came
/// second, and the code that asked for « Actifs » as « the tab at 1 » would
/// have asked for the drafts.
enum AdminSalonsTab {
  all(null),

  /// Every salon that is not online and not suspended: never published,
  /// waiting for validation, refused, or taken offline for non-payment.
  drafts('draft'),
  active('active'),
  suspended('suspended');

  const AdminSalonsTab(this.status);

  /// The server's `?status=`; null asks for every salon.
  final String? status;
}

/// The Salons list (B20.1 — docs/design/admin-salons-list-owner.md §2.5,
/// §5.2): four tabs, a search, [pageSize] rows a page with the server's
/// total, and suspend / lift / feature on a row.
///
/// **A row on screen always belongs to the query on screen.** A change of
/// tab, of search or of page removes the rows before it asks: they stayed
/// under the new tab until the answer came, and for ever when it failed.
///
/// **One read, two manners,** decided by what is shown when it starts:
///
/// - with no row held it is a *load*: [isLoading], and a failure is [error]
///   (« Chargement impossible »);
/// - with rows held it is *quiet*: the rows stay, no loading state, and a
///   failure is [refreshError] — the line above rows that are no longer
///   known to be current. So arriving on the list again, « Rafraîchir »,
///   « Réessayer » and the re-read after a row's action never blank the
///   list.
///
/// **Only the latest read writes** ([_seq], the queue's pattern): a tab or a
/// page asked for while a read was out makes that read's answer nobody's.
/// A row's action raises the number too, as it starts: the answer of a read
/// asked before it would write the row's old status back over the action's.
///
/// **Emptied when the session ends** (§6): the rows carry each owner's
/// address and phone, and this store outlives every screen.
class AdminProvidersProvider extends ChangeNotifier {
  AdminProvidersProvider({
    AdminService? service,
    this._validationCount,
    AdminAuthProvider? auth,
  }) : _service = service ?? adminService {
    _sessionEnd = AdminSessionEnd(auth, clear);
  }

  final AdminService _service;

  /// « Salons à valider » counts pending requests of salons that are NOT
  /// suspended (B0.18 §3.5): a suspension takes one out, a lift brings it
  /// back — so both re-read the sidebar's count.
  final AdminSalonValidationCountProvider? _validationCount;

  late final AdminSessionEnd _sessionEnd;

  /// Rows a page — what [AdminService.providers] asks the server for.
  static const pageSize = 50;

  /// The tabs, in the order the console shows them.
  static const tabs = AdminSalonsTab.values;

  /// A search that holds an « @ » is an e-mail address, and is never sent
  /// (§2.6): the search rides in the web address (`?q=`), and the web
  /// address of every call is in the host's request log. « Trouver par
  /// e-mail » sends it in a body instead. The screen says so under the
  /// field with this same test; [search] refuses it whatever the screen did.
  static bool holdsAddress(String query) => query.contains('@');

  bool _isLoading = false;
  String? _error;
  String? _refreshError;
  bool _refreshing = false;
  List<Map<String, dynamic>> _items = const [];
  AdminSalonsTab _tab = AdminSalonsTab.all;
  String _query = '';
  int _page = 1;
  int _total = 0;
  bool _acting = false;
  String? _actionError;
  bool _answered = false;

  /// A load is out and there is no row to show: the skeleton.
  bool get isLoading => _isLoading;

  /// An answer has come for the tab, the search and the page on screen:
  /// rows, none, or a failure. False before the first read, while a load is
  /// out, and once the store is emptied — a list nobody has read is not an
  /// empty list, and the screen draws the skeleton for it, never « Aucun
  /// salon » (SYSTEM.md §12.1: nothing asked yet is the loading shape).
  bool get hasAnswer => _answered;

  /// The load's failure, with no row to show. Never set beside rows: that
  /// is [refreshError].
  String? get error => _error;

  /// The failure of a read made under rows that stayed — « Rafraîchir », a
  /// quiet re-read. The failure's own sentence; the screen says « La liste
  /// n’a pas été mise à jour. » before it. Null as soon as another read
  /// starts, and whenever the rows are removed.
  String? get refreshError => _refreshError;

  /// « Rafraîchir » is under way: its button waits for the answer.
  bool get isRefreshing => _refreshing;

  List<Map<String, dynamic>> get items => _items;
  AdminSalonsTab get tab => _tab;

  /// The search the list applies, trimmed as it is sent; `''` for none. The
  /// search field follows it.
  String get query => _query;
  int get page => _page;

  /// The server's count for the tab and the search. It keeps its last value
  /// while another page loads, and is 0 until a new tab or a new search has
  /// answered.
  int get total => _total;
  bool get hasPrev => _page > 1;
  bool get hasNext => _page * pageSize < _total;
  bool get acting => _acting;
  String? get actionError => _actionError;

  /// What the last successful « Lever la suspension » answered — the
  /// snackbar's words (`ValidationLabels.restoreMessage`): live, or offline
  /// with its reason (B0.18 §4.4).
  RestoreOutcome? _lastRestore;
  RestoreOutcome? get lastRestore => _lastRestore;

  /// Bumped by every read, by every row's action as it starts, and when the
  /// store is emptied: an answer whose number is no longer this one is
  /// dropped.
  int _seq = 0;

  /// Reads whose answer has not come yet, dropped ones included: what an
  /// action finds out when it starts.
  int _out = 0;

  /// Bumped when the store is emptied or disposed: an action's answer from
  /// the session before writes nothing.
  int _epoch = 0;

  /// Reads the page of the tab and the search: on arriving on the list,
  /// after a salon's page changed a salon, and for « Réessayer ». Quiet when
  /// rows are held (see the class).
  Future<void> load() => _read();

  /// « Rafraîchir ». True when the list was read again — the screen then
  /// says « Liste mise à jour » — and false when the read failed (see
  /// [refreshError], or [error] with no row held) or was overtaken by a tab,
  /// a search, a page or an action, which says nothing.
  Future<bool> refresh() async {
    if (_refreshing) return false;
    final epoch = _epoch;
    _refreshing = true;
    notifyListeners();
    try {
      return await _read();
    } finally {
      if (epoch == _epoch) {
        _refreshing = false;
        notifyListeners();
      }
    }
  }

  void setTab(AdminSalonsTab tab) {
    if (_tab == tab) return;
    _tab = tab;
    _newQuery();
  }

  /// Applies [q] as the search and reads page 1. False when it is refused
  /// and nothing changed: [q] holds an « @ » ([holdsAddress]). The search
  /// the list already applies is read again as [load] does, its rows kept.
  bool search(String q) {
    final query = q.trim();
    if (holdsAddress(query)) return false;
    if (query == _query) {
      load();
      return true;
    }
    _query = query;
    _newQuery();
    return true;
  }

  void nextPage() {
    if (!hasNext) return;
    _page++;
    _newPage();
  }

  void prevPage() {
    if (!hasPrev) return;
    _page--;
    _newPage();
  }

  /// Another tab or another search: page 1 of a list nothing is known of.
  void _newQuery() {
    _page = 1;
    _total = 0;
    _newPage();
  }

  /// The rows are another page's, another tab's or another search's now:
  /// they leave before the read is asked. The total stays — the pager keeps
  /// its count while a page loads.
  void _newPage() {
    _items = const [];
    _read();
  }

  /// One read of the page. True when ITS answer was shown; false when it
  /// failed, or was dropped for a newer read or an action.
  Future<bool> _read() async {
    final seq = ++_seq;
    final page = _page;
    final quiet = _items.isNotEmpty;
    final hadLine = _refreshError != null;
    _refreshError = null;
    if (!quiet) {
      _isLoading = true;
      _error = null;
      _answered = false;
    }
    if (!quiet || hadLine) notifyListeners();
    _out++;
    final res = await _service.providers(
      status: _tab.status,
      q: _query,
      page: page,
    );
    _out--;
    if (seq != _seq) return false;
    final data = res.data;
    if (res.success && data != null) {
      final rows = [
        for (final row in data['items'] as List? ?? const [])
          if (row is Map) row.cast<String, dynamic>(),
      ];
      final total =
          (data['total'] as num?)?.toInt() ??
          (page - 1) * pageSize + rows.length;
      // A page past the last: salons were removed or left the tab meanwhile,
      // and the store keeps its page across visits. The last page that holds
      // rows is read instead, as the queue does — never « Aucun salon »
      // while the total says otherwise. With no salon left at all, that is
      // page 1, and this answer already says what it holds.
      //
      // A page change like any other: the rows of the page that is gone
      // leave before the last page is asked (a re-read kept them, and under
      // « Page 2 » they were page 3's — for ever when that read failed), and
      // the total is this answer's, so « Suivant » does not lead back to the
      // page that is gone.
      if (rows.isEmpty && page > 1) {
        final last = total > 0 ? (total - 1) ~/ pageSize + 1 : 1;
        if (last < page) {
          _page = last;
          if (total > 0) {
            _items = const [];
            _total = total;
            return _read();
          }
        }
      }
      _items = rows;
      _total = total;
      _error = null;
      _isLoading = false;
      _answered = true;
      notifyListeners();
      return true;
    }
    final message = res.error ?? 'Erreur lors du chargement';
    if (quiet) {
      _refreshError = message;
    } else {
      _error = message;
    }
    _isLoading = false;
    _answered = true;
    notifyListeners();
    return false;
  }

  Future<bool> suspend(SalonId id, String reason) async {
    final ok = await _act(_service.suspendProvider(id, reason), id, _whole);
    if (ok) unawaited(_validationCount?.load());
    return ok;
  }

  /// « Lever la suspension » (B0.18 §4.4). Only the returned `status` enters
  /// the row: the B0.18 answer is `{ status, reason }`, and a `reason` key
  /// spread into a salon row is a field no salon has.
  Future<bool> restore(SalonId id) async {
    _lastRestore = null;
    final ok = await _act(_service.restoreProvider(id), id, (outcome) {
      _lastRestore = outcome;
      return {'status': outcome.status};
    });
    if (ok) unawaited(_validationCount?.load());
    return ok;
  }

  Future<bool> feature(SalonId id, bool featured) =>
      _act(_service.featureProvider(id, featured), id, _whole);

  /// « Trouver par e-mail » (§2.8): the Pro account behind one exact
  /// address, sent in the request's BODY. **Kept nowhere**: the answer is
  /// handed to the dialog, whose state it is and with which it dies — this
  /// store only holds the service the dialog asks through.
  Future<AdminResponse<AdminProviderAccountLookup>> findAccount(String email) =>
      _service.findProviderAccount(email);

  static Map<String, dynamic> _whole(Map<String, dynamic> updated) => updated;

  /// A row's action. [patch] turns the answer into the fields the row takes.
  ///
  /// The row takes the answer at once; then the page is read again (§2.5),
  /// so a salon that left the tab is gone from it, the total is right, and
  /// a page the action emptied gets the rows that moved up, or steps back.
  ///
  /// The action raises [_seq] as it starts. When it then FAILS, a read it
  /// dropped that way is asked again: its answer was thrown away for an
  /// action that changed nothing.
  Future<bool> _act<T extends Object>(
    Future<ApiResponse<T>> call,
    String id,
    Map<String, dynamic> Function(T data) patch,
  ) async {
    final epoch = _epoch;
    final crossed = _out > 0;
    final seq = ++_seq;
    _acting = true;
    _actionError = null;
    notifyListeners();
    var reread = false;
    try {
      final res = await call;
      // The session ended meanwhile: the answer is the last session's.
      if (epoch != _epoch) return false;
      if (res.success && res.data != null) {
        _patch(id, patch(res.data as T));
        reread = true;
        return true;
      }
      _actionError = res.error ?? 'Action impossible';
      reread = crossed && seq == _seq;
      return false;
    } finally {
      if (epoch == _epoch) {
        _acting = false;
        notifyListeners();
        if (reread) unawaited(_read());
      }
    }
  }

  /// The row [id] takes [answer], laid OVER what it held: the answer is the
  /// salon alone, and the row keeps what only the list carries — its
  /// `owner` (§5.2). A row whose status is no longer the tab's leaves it at
  /// once, with the total.
  void _patch(String id, Map<String, dynamic> answer) {
    final status = _tab.status;
    final next = <Map<String, dynamic>>[];
    for (final row in _items) {
      if (row['id'] != id) {
        next.add(row);
        continue;
      }
      final merged = {...row, ...answer};
      if (status == null || merged['status'] == status) {
        next.add(merged);
      } else if (_total > 0) {
        _total--;
      }
    }
    _items = next;
  }

  /// The session ended (§6): nothing of it stays — the rows and their
  /// owners' contacts, the search, the tab, the page — and an answer still
  /// out is nobody's.
  void clear() {
    _seq++;
    _epoch++;
    _isLoading = false;
    _error = null;
    _refreshError = null;
    _refreshing = false;
    _items = const [];
    _tab = AdminSalonsTab.all;
    _query = '';
    _page = 1;
    _total = 0;
    _acting = false;
    _actionError = null;
    _lastRestore = null;
    _answered = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _seq++; // an answer still out is nobody's
    _epoch++;
    _sessionEnd.dispose();
    super.dispose();
  }
}
