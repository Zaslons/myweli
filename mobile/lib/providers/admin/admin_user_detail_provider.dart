import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/constants/failure_messages.dart';
import '../../core/utils/client_labels.dart';
import '../../models/admin_client.dart';
import '../../services/admin/admin_response.dart';
import '../../services/admin/admin_service.dart';
import 'admin_auth_provider.dart';
import 'admin_client_outcome.dart';
import 'admin_session_end.dart';

/// The action bar's actions, for the loader on the button pressed.
enum AdminClientAction { ban, unban, erase }

/// Why « Effacer le compte » is disabled: the first that applies, in this
/// order (docs/design/admin-clients-page-erase.md §2.10). Bookings to come
/// and open disputes are not among them: the page may be old, and the server
/// decides.
enum EraseBlock {
  /// No client is held: the page draws no bar.
  notLoaded,

  /// The stores' review account.
  reviewAccount,

  /// The server did not send `bookings`: it predates the checks, and would
  /// erase with no address, no dispute check and no password.
  olderServer,

  /// Nothing to type to confirm.
  noAddress,

  /// An erase of this client is out.
  erasing,

  /// A ban or a reactivation is out.
  acting,
}

/// How one read of the client ended.
enum _ReadEnd { shown, gone, failed, dropped }

/// A client's page: the account, its bookings, its open disputes, and the
/// ban, the reactivation and the erase
/// (docs/design/admin-clients-page-erase.md §2.4–§2.10, §5.2).
///
/// **Each action is one awaited call** that ends once everything about it is
/// known: a write with no answer is followed, inside the same call, by ONE
/// read of the page ([checking]), unless the page was left. No write is ever
/// sent again by itself.
///
/// **An answer belongs to the client it was asked for.** Three counters, one
/// job each: [_readSeq], only the latest read writes; [_actSeq], only the
/// latest action of the client held touches the page; [_epoch], nothing is
/// written from a session that ended, but [takeLateErase].
///
/// **The admin's password goes through [erase] and is held nowhere**: no
/// field, no outcome, no sentence.
///
/// **Emptied when the session ends.** Two things stay, and neither names
/// anybody: the ids whose erase is still out, and the last erase whose end
/// came too late to be said.
class AdminUserDetailProvider extends ChangeNotifier {
  AdminUserDetailProvider({AdminService? service, AdminAuthProvider? auth})
    : _service = service ?? adminService {
    _sessionEnd = AdminSessionEnd(auth, clear);
  }

  final AdminService _service;
  late final AdminSessionEnd _sessionEnd;

  // --- the client ------------------------------------------------------------

  ClientId? _id;
  AdminClientDetail? _detail;
  bool _reading = false;
  String? _error;
  String? _errorCode;
  String? _refreshError;

  /// Whose page this is. The store is app-wide and outlives the screen: a
  /// page draws [detail] only when this is its own id.
  ClientId? get id => _id;
  AdminClientDetail? get detail => _detail;

  /// A read is out with nothing to show: the page's skeleton.
  bool get isLoading => _reading && _detail == null;

  /// A read is out under a page that stays.
  bool get isRefreshing => _reading && _detail != null;

  /// The read's failure, with nothing to show.
  String? get error => _error;

  /// The code of [error]: `not_found` is a client that does not exist, where
  /// « Réessayer » cannot succeed.
  String? get errorCode => _errorCode;

  /// The failure of a read over a page that stayed.
  String? get refreshError => _refreshError;

  int _readSeq = 0;
  int _actSeq = 0;
  int _epoch = 0;
  bool _disposed = false;

  // --- the actions -----------------------------------------------------------

  AdminClientAction? _acting;
  bool _checking = false;
  final _erasesOut = <ClientId>{};
  AdminLateErase? _lateErase;

  /// The action out on THIS client, or null. An erase still out busies its
  /// client's bar again when the page is opened again.
  AdminClientAction? get acting =>
      _acting ?? (_erasesOut.contains(_id) ? AdminClientAction.erase : null);

  /// A write got no answer and the page is being read again, inside the same
  /// call: the dialog says so meanwhile.
  bool get checking => _checking;

  /// An erase of [id] is out, whichever page is shown.
  bool isErasing(ClientId id) => _erasesOut.contains(id);

  /// Why « Effacer le compte » cannot be pressed; null when it can.
  EraseBlock? get eraseBlock {
    final detail = _detail;
    if (detail == null) return EraseBlock.notLoaded;
    if (detail.client.reviewAccount) return EraseBlock.reviewAccount;
    if (detail.bookings == null) return EraseBlock.olderServer;
    if ((detail.client.email?.trim() ?? '').isEmpty) {
      return EraseBlock.noAddress;
    }
    if (_erasesOut.contains(_id)) return EraseBlock.erasing;
    return _acting == null ? null : EraseBlock.acting;
  }

  /// The erase whose end came after its session's, once.
  AdminLateErase? takeLateErase() {
    final late = _lateErase;
    _lateErase = null;
    return late;
  }

  // --- reading ---------------------------------------------------------------

  /// Reads [id]'s page. Another client's empties the store at once; the same
  /// one's stays on screen while it is read again.
  Future<void> load(ClientId id) async {
    if (id != _id) {
      _id = id;
      _detail = null;
      _actSeq++;
      _acting = null;
      _checking = false;
    }
    await _read(id);
  }

  /// Reads the page shown again. True when its answer was shown.
  Future<bool> refresh() async {
    final id = _id;
    return id != null && (await _read(id)).end == _ReadEnd.shown;
  }

  Future<({_ReadEnd end, AdminClientDetail? detail})> _read(ClientId id) async {
    final seq = ++_readSeq;
    final epoch = _epoch;
    _reading = true;
    _error = null;
    _errorCode = null;
    _refreshError = null;
    _tell();
    final res = await _service.clientDetail(id);
    if (seq != _readSeq || epoch != _epoch) {
      return (end: _ReadEnd.dropped, detail: null);
    }
    _reading = false;
    final read = res.data;
    final _ReadEnd end;
    if (res.success && read != null) {
      _detail = read;
      end = _ReadEnd.shown;
    } else if (res.code == 'not_found') {
      _letGo();
      end = _ReadEnd.gone;
    } else {
      final message = res.error ?? kGenericErrorMessage;
      if (_detail == null) {
        _error = message;
        _errorCode = res.code;
      } else {
        _refreshError = message;
      }
      end = _ReadEnd.failed;
    }
    _tell();
    return (end: end, detail: end == _ReadEnd.shown ? read : null);
  }

  /// The account does not exist: nothing of it stays, and a read that left
  /// before cannot bring it back.
  void _letGo() {
    _readSeq++;
    _reading = false;
    _detail = null;
    _refreshError = null;
    _error = AdminService.clientSentenceFor('not_found');
    _errorCode = 'not_found';
  }

  /// Whether [appointmentId] has an open dispute, from one new read of the
  /// page. [AdminClientDetail.openDisputes] covers every booking of the
  /// client, so an absence there is certain even for a booking that is not
  /// among those shown.
  Future<DisputeLook> lookForDispute(
    String appointmentId, {
    required bool Function() isHere,
  }) async {
    final id = _id;
    if (id == null || !isHere()) return const DisputeLookUnknown();
    final detail = (await _read(id)).detail;
    if (detail == null) return const DisputeLookUnknown();
    for (final d in detail.openDisputes) {
      if (d.appointmentId == appointmentId) return DisputeLookOpen(d.id);
    }
    return detail.knowsOpenDisputes
        ? const DisputeLookNone()
        : const DisputeLookUnknown();
  }

  // --- « Bannir » and « Réactiver » --------------------------------------------

  /// « Bannir » [id]. [isHere]: whether its dialog is still there, asked
  /// before the page is read again.
  Future<ClientStatusOutcome> ban(
    ClientId id, {
    String? reason,
    required bool Function() isHere,
  }) => _changeStatus(
    id,
    AdminClientAction.ban,
    () => _service.banClient(id, reason: reason),
    wished: AdminClientStatus.banned,
    isHere: isHere,
  );

  /// « Réactiver » [id]. [isHere] as in [ban].
  Future<ClientStatusOutcome> unban(
    ClientId id, {
    required bool Function() isHere,
  }) => _changeStatus(
    id,
    AdminClientAction.unban,
    () => _service.unbanClient(id),
    wished: AdminClientStatus.active,
    isHere: isHere,
  );

  Future<ClientStatusOutcome> _changeStatus(
    ClientId id,
    AdminClientAction action,
    Future<AdminResponse<AdminClientStatusChange>> Function() call, {
    required AdminClientStatus wished,
    required bool Function() isHere,
  }) async {
    // One action at a time on the page: a second press sends nothing.
    if (id == _id && acting != null) return const StatusUnanswered();
    final epoch = _epoch;
    final turn = _begin(id, action);
    try {
      final res = await call();
      if (epoch != _epoch) return const StatusSessionEnded();

      final change = res.data;
      if (res.success && change != null) {
        if (turn == _actSeq) _take(id, change);
        return change.client.state == wished
            ? const StatusChanged()
            : const StatusNotSeen();
      }

      if (res.isUnanswered) {
        if (await _service.sessionIsOver()) return const StatusSessionEnded();
        if (turn != _actSeq || !isHere()) return const StatusUnanswered();
        final read = await _check(id);
        if (epoch != _epoch) return const StatusSessionEnded();
        return switch (read.end) {
          _ReadEnd.shown =>
            read.detail!.client.state == wished
                ? const StatusFoundChanged()
                : const StatusNotSeen(),
          _ReadEnd.gone => const StatusClientGone(),
          _ReadEnd.failed || _ReadEnd.dropped => const StatusUnanswered(),
        };
      }

      final code = res.code ?? '';
      if (code == 'not_found') {
        if (turn == _actSeq) _letGo();
        return const StatusClientGone();
      }
      if (code == 'unauthorized' && await _service.sessionIsOver()) {
        return const StatusSessionEnded();
      }
      return StatusRefused(code, res.error ?? kGenericErrorMessage);
    } finally {
      _end(id, turn);
    }
  }

  /// The answer of a ban or a reactivation enters the page, its bookings and
  /// its disputes kept. A read that left before would write the old status
  /// back over it, so it is asked again; so is an answer that does not say
  /// the suspension (an older server).
  void _take(ClientId id, AdminClientStatusChange change) {
    _detail = _detail?.withStatus(change);
    if (_reading || !change.knowsSuspension) unawaited(_read(id));
  }

  // --- « Effacer le compte » ---------------------------------------------------

  /// « Effacer le compte » of [id]. [isHere] as in [ban].
  ///
  /// Nothing is sent while the client held has no `bookings`: the server
  /// there erases without a check. The page's button is disabled then; this
  /// holds when a read since the dialog opened is what showed it.
  Future<ClientEraseOutcome> erase(
    ClientId id, {
    required String confirmEmail,
    required EraseReason reason,
    String? caseRef,
    required String password,
    required bool Function() isHere,
  }) async {
    // One erase at a time for one account: a second press sends nothing.
    if (_erasesOut.contains(id)) return const EraseUnanswered();
    if (id == _id && _errorCode == 'not_found') return const EraseFoundGone();
    if (id != _id || _detail?.bookings == null) {
      return const EraseRefused(
        EraseField.dialog,
        'older_server',
        ClientLabels.eraseOlderServer,
      );
    }
    _erasesOut.add(id);
    final epoch = _epoch;
    final turn = _begin(id, AdminClientAction.erase);
    try {
      final res = await _service.eraseClient(
        id,
        confirmEmail: confirmEmail,
        reason: reason,
        caseRef: caseRef,
        password: password,
      );
      final gone = res.success || res.code == 'not_found';
      final result = gone
          ? AdminActionResult.done
          : res.isUnanswered
          ? AdminActionResult.unanswered
          : AdminActionResult.refused;
      if (epoch != _epoch) return _tooLate(id, result);

      if (gone) {
        // The page under the dialog lets go of the person while the console
        // leaves it.
        if (turn == _actSeq) _letGo();
        return res.success ? const EraseDone() : const EraseFoundGone();
      }

      if (res.isUnanswered) {
        if (await _service.sessionIsOver()) return _tooLate(id, result);
        if (turn != _actSeq || !isHere()) return const EraseUnanswered();
        final read = await _check(id);
        if (epoch != _epoch) return _tooLate(id, result);
        return switch (read.end) {
          _ReadEnd.shown => const EraseNotSeen(),
          _ReadEnd.gone => const EraseFoundGone(),
          _ReadEnd.failed || _ReadEnd.dropped => const EraseUnanswered(),
        };
      }

      final code = res.code ?? '';
      if (code == 'unauthorized' && await _service.sessionIsOver()) {
        return _tooLate(id, result);
      }
      return _refusedErase(code, res);
    } finally {
      _erasesOut.remove(id);
      _end(id, turn);
    }
  }

  static ClientEraseOutcome _refusedErase(
    String code,
    AdminResponse<void> res,
  ) {
    switch (code) {
      case 'future_bookings':
        final items = AdminBooking.listOf(res.details['bookings']);
        final total = res.details['total'];
        return EraseBlockedByBookings(
          items,
          total is num ? total.toInt() : items.length,
        );
      case 'open_dispute':
        return EraseBlockedByDisputes(
          AdminOpenDispute.listOf(res.details['disputes']),
        );
    }
    return EraseRefused(
      switch (code) {
        'confirmation_mismatch' => EraseField.email,
        'wrong_password' => EraseField.password,
        _ => EraseField.dialog,
      },
      code,
      res.error ?? kGenericErrorMessage,
    );
  }

  /// The session ended under the erase: its end is kept for the next sign-in
  /// ([takeLateErase]), since the page that would say it is gone.
  EraseSessionEnded _tooLate(ClientId id, AdminActionResult result) {
    _lateErase = (id: id, result: result);
    _tell();
    return const EraseSessionEnded();
  }

  // --- what the actions share --------------------------------------------------

  /// [id]'s action starts; null when another client is held, whose bar it
  /// does not busy.
  int? _begin(ClientId id, AdminClientAction action) {
    if (id != _id) return null;
    _acting = action;
    _tell();
    return ++_actSeq;
  }

  /// The one new read after a write with no answer.
  Future<({_ReadEnd end, AdminClientDetail? detail})> _check(
    ClientId id,
  ) async {
    _checking = true;
    return _read(id);
  }

  void _end(ClientId id, int? turn) {
    if (turn == _actSeq) {
      _acting = null;
      _checking = false;
      _tell();
    } else if (id == _id && !_disposed) {
      // The client was left and opened again while the action was out: what
      // is shown may be from before it.
      unawaited(_read(id));
    }
  }

  void _tell() {
    if (!_disposed) notifyListeners();
  }

  /// The session ended: nothing of it stays, and an answer still out is
  /// nobody's. The erases still out and [takeLateErase]'s stay: a session
  /// ends more than once (« Déconnexion », then a 401), and neither time may
  /// lose them.
  void clear() {
    _epoch++;
    _actSeq++;
    _id = null;
    _detail = null;
    _reading = false;
    _error = null;
    _errorCode = null;
    _refreshError = null;
    _acting = null;
    _checking = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _readSeq++; // an answer still out is nobody's
    _actSeq++;
    _epoch++;
    _sessionEnd.dispose();
    super.dispose();
  }
}
