import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/constants/failure_messages.dart';
import '../../core/utils/client_labels.dart';
import '../../models/admin_client.dart';
import '../../services/admin/admin_response.dart';
import '../../services/admin/admin_service.dart';
import 'admin_auth_provider.dart';
import 'admin_session_end.dart';

/// The « Clients » list's tabs, in the order the console shows them:
/// « Tous » · « Actifs » · « Bannis » · « Numéro partagé ». A tab is what it
/// asks the server, never its place in the row — the rule the Salons list
/// took when « Brouillons » moved its tabs (B20.1 —
/// docs/design/admin-salons-list-owner.md §5.2).
///
/// Its fields are positional: a source guard reads an enum up to its first
/// closing brace (`test/infra/admin_clients_guard_test.dart`).
enum AdminUsersTab {
  all(null, false),
  active('active', false),
  banned('banned', false),

  /// Every client account whose number another client account carries,
  /// active or banned (docs/design/admin-clients-shared-number-in-list.md
  /// §3.3, decision 456).
  sharedNumber(null, true);

  const AdminUsersTab(this.status, this.sharedPhone);

  /// The server's `?status=`; null asks for every status.
  final String? status;

  /// Whether the tab asks for the shared numbers only (`?phone=shared`).
  final bool sharedPhone;
}

/// The « Clients » list (docs/design/admin-clients-page-erase.md §2.2, §5.2):
/// four tabs, a search, [pageSize] rows a page with the server's total. It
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
/// **One answer is neither rows nor an ordinary failure**
/// (docs/design/admin-clients-shared-number-in-list.md §3.4): under
/// « Numéro partagé », a row that is not on a shared number. A server from
/// before that filter ignores it and answers every client, under a tab that
/// says otherwise. So every row of that tab must carry a count of at least 1
/// ([phoneAlsoOn]); if one does not, **nothing of the answer is shown and
/// nothing older stays**: no row, no total, page 1, and
/// [ClientLabels.sharedPhoneOlderServer] as the load's failure ([error]),
/// also when the read was a quiet one — a quiet read's failure keeps its
/// rows, and those rows would be the wrong list. An answer with no row
/// passes: a server that ignores the filter answers none only when no client
/// matches at all, and then no shared one does.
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
  Map<ClientId, int> _phoneAlsoOn = const {};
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

  /// How many OTHER client accounts carry the number of the row [id], as the
  /// page on screen was answered (`AdminClientsPage.phoneAlsoOn`). 0 when
  /// none does, when [id] is no row on screen, and from a server that does
  /// not count them. It leaves with its row.
  int phoneAlsoOn(ClientId id) => _phoneAlsoOn[id] ?? 0;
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
    _setRows(const [], const {});
    _read();
  }

  /// The rows and their counts change together: a count never outlives its
  /// row, nor describes another page's.
  void _setRows(List<AdminClient> items, Map<ClientId, int> phoneAlsoOn) {
    _items = items;
    _phoneAlsoOn = phoneAlsoOn;
  }

  /// One read of the page. True when ITS answer was shown.
  Future<bool> _read() async {
    final seq = ++_seq;
    final epoch = _epoch;
    final page = _page;
    // The tab the read leaves with: what is asked, and what its answer is
    // judged against.
    final tab = _tab;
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
      status: tab.status,
      sharedPhone: tab.sharedPhone,
      q: _query,
      page: page,
    );
    if (seq != _seq || epoch != _epoch) return false;
    _reading = false;
    final data = res.data;
    if (res.success && data != null) {
      // Not the list that was asked for (see the class): nothing of it is
      // shown, and nothing of the list before it stays under the sentence.
      if (tab.sharedPhone && data.items.any((c) => data.othersOn(c.id) < 1)) {
        _setRows(const [], const {});
        _total = 0;
        _page = 1;
        _error = ClientLabels.sharedPhoneOlderServer;
        _isLoading = false;
        _answered = true;
        notifyListeners();
        return false;
      }
      // A page past the last: clients left meanwhile. The last page that
      // holds rows is read instead, never « Aucun client » while the total
      // says otherwise; the rows of the page that is gone leave first.
      if (data.items.isEmpty && page > 1) {
        final total = data.total;
        final last = total > 0 ? (total - 1) ~/ pageSize + 1 : 1;
        if (last < page) {
          _page = last;
          if (total > 0) {
            _setRows(const [], const {});
            _total = total;
            return _read();
          }
        }
      }
      _setRows(data.items, data.phoneAlsoOn);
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
  /// which then takes the focus ([takeForgotten]) and reads itself again.
  /// False when the page had already been left: the focus is somebody
  /// else's, and nothing else reads the list. It is then read here **if a
  /// row it still holds is on a shared number**: the erased account may be
  /// one of those it counts, and the row would keep counting an account that
  /// is gone, under a tab it may no longer belong to
  /// (docs/design/admin-clients-shared-number-in-list.md §3.5). With no such
  /// row nothing is read, as before: no count on screen can have changed.
  void forget(ClientId id, {bool arriving = true}) {
    if (arriving) _forgotten = true;
    final kept = [
      for (final c in _items)
        if (c.id != id) c,
    ];
    if (kept.length < _items.length) {
      _setRows(List.unmodifiable(kept), {
        for (final MapEntry(key: row, value: others) in _phoneAlsoOn.entries)
          if (row != id) row: others,
      });
      if (_total > 0) _total--;
    }
    // A read that is out may still hold the account; a row that nothing else
    // will read again may still count it; and a page left without a row
    // while others exist is not « Aucun client ».
    if (_reading ||
        (!arriving && _phoneAlsoOn.isNotEmpty) ||
        (_answered && _items.isEmpty && _total > 0)) {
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
    _setRows(const [], const {});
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
