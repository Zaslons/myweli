import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/constants/failure_messages.dart';
import '../../models/admin_client.dart';
import '../../services/admin/admin_response.dart';
import '../../services/admin/admin_service.dart';
import 'admin_auth_provider.dart';
import 'admin_session_end.dart';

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

/// The « Clients » list (docs/design/admin-clients-page-erase.md §2.2, §5.2):
/// three tabs, a search, [pageSize] rows a page with the server's total. It
/// is read only: a client is acted on from its page.
///
/// Its reads are the Salons list's (`AdminProvidersProvider`, which says why):
///
/// - **a row on screen belongs to the query on screen**: a change of tab, of
///   search or of page removes the rows before it asks;
/// - **with no row held a read is a load**: [isLoading], and its failure is
///   [error]; **with rows held it is quiet**: they stay, and its failure is
///   [refreshError];
/// - **only the latest read writes** ([_seq]).
///
/// **Emptied when the session ends**: the rows hold clients' addresses and
/// phones, and this store outlives every screen.
class AdminUsersProvider extends ChangeNotifier {
  AdminUsersProvider({AdminService? service, AdminAuthProvider? auth})
    : _service = service ?? adminService {
    _sessionEnd = AdminSessionEnd(auth, clear);
  }

  final AdminService _service;
  late final AdminSessionEnd _sessionEnd;

  /// Rows a page — what [AdminService.clients] asks the server for.
  static const pageSize = 50;

  /// The tabs, in the order the console shows them.
  static const tabs = AdminUsersTab.values;

  /// A search that holds an « @ » is an e-mail address, and is never sent:
  /// the search rides in the web address, which the host's request log keeps.
  /// « Trouver par e-mail » sends it in a body instead. The screen says so
  /// under the field with this same test; [search] refuses it whatever the
  /// screen did.
  static bool holdsAddress(String query) => query.contains('@');

  bool _isLoading = false;
  String? _error;
  String? _refreshError;
  bool _refreshing = false;
  List<AdminClient> _items = const [];
  AdminUsersTab _tab = AdminUsersTab.all;
  String _query = '';
  int _page = 1;
  int _total = 0;
  bool _answered = false;
  bool _forgotten = false;
  bool _arrivedSearched = false;

  /// A load is out and there is no row to show: the skeleton.
  bool get isLoading => _isLoading;

  /// An answer has come for the tab, the search and the page on screen: rows,
  /// none, or a failure. False before the first read, while a load is out and
  /// once the store is emptied: the screen draws the skeleton for it, never
  /// « Aucun client » (SYSTEM.md §12.1).
  bool get hasAnswer => _answered;

  /// The load's failure, with no row to show.
  String? get error => _error;

  /// The failure of a read made under rows that stayed. Null as soon as
  /// another read starts, and whenever the rows are removed.
  String? get refreshError => _refreshError;

  /// « Rafraîchir » is under way: its button waits for the answer.
  bool get isRefreshing => _refreshing;

  List<AdminClient> get items => _items;
  AdminUsersTab get tab => _tab;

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

  /// Bumped by every read: an answer whose number is no longer this one is
  /// dropped.
  int _seq = 0;

  /// Bumped when the store is emptied or disposed: an answer from the session
  /// before writes nothing.
  int _epoch = 0;

  /// Whether the latest read is still out.
  bool _reading = false;

  /// Reads the page of the tab and the search: on arriving on the list, on
  /// coming back from a client's page, and for « Réessayer ». Quiet when rows
  /// are held (see the class).
  Future<void> load() => _read();

  /// « Rafraîchir ». True when the list was read again; false when the read
  /// failed, or was overtaken by a tab, a search or a page, which says
  /// nothing.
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

  void setTab(AdminUsersTab tab) {
    if (_tab == tab) return;
    _tab = tab;
    _newQuery();
  }

  /// Applies [q] as the search and reads page 1. False when it is refused
  /// and nothing changed: [q] holds an « @ » ([holdsAddress]). The search the
  /// list already applies is read again as [load] does, its rows kept.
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

  /// « Voir ces comptes », on a client's page
  /// (docs/design/phone-number-one-account.md §3.4): [q] searched over every
  /// client, whatever the tab and the search the list held. « Tous », page 1,
  /// one read a call (the page keeps it to one call a press); the rows of
  /// the list as it was leave before it is asked.
  /// The list, once in front, gives the search field the focus
  /// ([takeArrivedSearched]).
  ///
  /// False when it is refused and nothing changed: [q] is empty, or holds an
  /// « @ » ([holdsAddress]) as [search] refuses it.
  bool searchAllClients(String q) {
    final query = q.trim();
    if (query.isEmpty || holdsAddress(query)) return false;
    _tab = AdminUsersTab.all;
    _query = query;
    _arrivedSearched = true;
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

  /// The rows are another page's, another tab's or another search's: they
  /// leave before the read is asked. The total stays, for the pager.
  void _newPage() {
    _items = const [];
    _read();
  }

  /// One read of the page. True when ITS answer was shown.
  Future<bool> _read() async {
    final seq = ++_seq;
    final epoch = _epoch;
    final page = _page;
    final quiet = _items.isNotEmpty;
    final hadLine = _refreshError != null;
    _reading = true;
    _refreshError = null;
    if (!quiet) {
      _isLoading = true;
      _error = null;
      _answered = false;
    }
    if (!quiet || hadLine) notifyListeners();
    final res = await _service.clients(
      status: _tab.status,
      q: _query,
      page: page,
    );
    if (seq != _seq || epoch != _epoch) return false;
    _reading = false;
    final data = res.data;
    if (res.success && data != null) {
      // A page past the last: clients left meanwhile. The last page that
      // holds rows is read instead, never « Aucun client » while the total
      // says otherwise; the rows of the page that is gone leave first.
      if (data.items.isEmpty && page > 1) {
        final total = data.total;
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
      _items = data.items;
      _total = data.total;
      _error = null;
      _isLoading = false;
      _answered = true;
      notifyListeners();
      return true;
    }
    final message = res.error ?? kGenericErrorMessage;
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

  /// « Trouver par e-mail »: the client account behind one exact address,
  /// sent in the request's BODY. **Kept nowhere**: the answer is handed to
  /// the dialog, and dies with it.
  Future<AdminResponse<AdminClientLookup>> findClient(String email) =>
      _service.findClient(email);

  /// [id]'s account no longer exists: its row leaves at once, and a read that
  /// left before cannot bring it back.
  ///
  /// [arriving]: the console goes from the erased client's page to the list,
  /// which then takes the focus ([takeForgotten]). False when the page had
  /// already been left: the focus is somebody else's.
  void forget(ClientId id, {bool arriving = true}) {
    if (arriving) _forgotten = true;
    final kept = [
      for (final c in _items)
        if (c.id != id) c,
    ];
    if (kept.length < _items.length) {
      _items = List.unmodifiable(kept);
      if (_total > 0) _total--;
    }
    // A read that is out may still hold the account; and a page left without
    // a row while others exist is not « Aucun client ».
    if (_reading || (_answered && _items.isEmpty && _total > 0)) {
      unawaited(_read());
    }
    notifyListeners();
  }

  /// Whether the list is reached from an erase, once.
  bool takeForgotten() {
    final forgotten = _forgotten;
    _forgotten = false;
    return forgotten;
  }

  /// Whether « Voir ces comptes » ([searchAllClients]) asked the search the
  /// list is about to show, and the list has not been in front since: its
  /// arrival then reads nothing more.
  bool get arrivesSearched => _arrivedSearched;

  /// Whether the list is reached by « Voir ces comptes »
  /// ([searchAllClients]), once.
  bool takeArrivedSearched() {
    final arrived = _arrivedSearched;
    _arrivedSearched = false;
    return arrived;
  }

  /// The session ended: nothing of it stays, and an answer still out is
  /// nobody's.
  void clear() {
    _epoch++;
    _isLoading = false;
    _reading = false;
    _error = null;
    _refreshError = null;
    _refreshing = false;
    _items = const [];
    _tab = AdminUsersTab.all;
    _query = '';
    _page = 1;
    _total = 0;
    _answered = false;
    _forgotten = false;
    _arrivedSearched = false;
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
