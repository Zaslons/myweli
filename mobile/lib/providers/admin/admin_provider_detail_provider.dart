import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/utils/salon_id.dart';
import '../../models/admin_salon_validation.dart';
import '../../models/api_response.dart';
import '../../services/admin/admin_service.dart';
import 'admin_auth_provider.dart';
import 'admin_salon_validation_count_provider.dart';
import 'admin_session_end.dart';

/// Where the read of a salon's owner stands, on the salon's page (B20.1 —
/// docs/design/admin-salons-list-owner.md §2.9). Its own state: the salon's
/// card and its bookings never wait for it, and its failure is the
/// « Propriétaire » card's alone.
enum AdminOwnerRead {
  /// No salon asked for yet.
  idle,

  /// Out, with nothing to show: the card's skeleton.
  loading,

  /// Answered: [AdminProviderDetailProvider.owner] is the salon's active
  /// owner, or null — « sans propriétaire ».
  loaded,

  /// It failed: « Propriétaire non chargé. » and « Réessayer »
  /// ([AdminProviderDetailProvider.retryOwner]).
  failed,

  /// The server has no such route (a local server from before B0.18): the
  /// card is not drawn.
  routeMissing,
}

/// Salon support view: the provider entity + its recent bookings, plus the
/// suspend / restore / feature actions. Design: docs/design/admin-console-ui.md §3.
///
/// **The owner is a second read** (B20.1 §2.9, §5.2), of
/// `GET /admin/salons/{id}/validation`, asked beside the salon's and keyed
/// to the same id: [ownerRead], [owner], [ownerError], [retryOwner].
///
/// **Emptied when the session ends** (§6): the owner's address and phone are
/// in it, and this store outlives the page.
class AdminProviderDetailProvider extends ChangeNotifier {
  AdminProviderDetailProvider({
    AdminService? service,
    this._validationCount,
    AdminAuthProvider? auth,
  }) : _service = service ?? adminService {
    _sessionEnd = AdminSessionEnd(auth, clear);
  }

  final AdminService _service;
  late final AdminSessionEnd _sessionEnd;

  /// Re-read after a suspension or a lift, which take a pending request out
  /// of « Salons à valider » and bring it back (B0.18 §3.5).
  final AdminSalonValidationCountProvider? _validationCount;

  bool _isLoading = false;
  String? _error;
  Map<String, dynamic>? _provider;
  List<Map<String, dynamic>> _appointments = [];
  bool _acting = false;
  String? _actionError;

  bool get isLoading => _isLoading;
  String? get error => _error;
  Map<String, dynamic>? get provider => _provider;
  List<Map<String, dynamic>> get appointments => _appointments;
  bool get acting => _acting;
  String? get actionError => _actionError;

  /// What the last successful « Lever la suspension » answered (B0.18 §4.4).
  RestoreOutcome? _lastRestore;
  RestoreOutcome? get lastRestore => _lastRestore;

  /// Whose entity this is. The provider is app-wide and outlives the screen,
  /// so without it the way to B showed A — A's name, A's status, and an
  /// action bar acting on B's id — until B answered, and for good when B's
  /// read failed (B9.8, docs/design/hygiene-batch9.md §14).
  SalonId? _id;
  SalonId? get id => _id;

  AdminOwnerRead _ownerRead = AdminOwnerRead.idle;
  ValidationOwner? _owner;
  String? _ownerError;

  /// Where the owner's read stands — the « Propriétaire » card's state.
  AdminOwnerRead get ownerRead => _ownerRead;

  /// The salon's active owner, once [ownerRead] is `loaded`. Null then means
  /// « sans propriétaire »; null in any other state means nothing.
  ValidationOwner? get owner => _owner;

  /// The owner read's failure, in the service's words, while [ownerRead] is
  /// `failed`.
  String? get ownerError => _ownerError;

  /// Bumped by every owner read and when the salon changes: only the latest
  /// one writes.
  int _ownerSeq = 0;

  /// Bumped when the store is emptied or disposed: an answer from the
  /// session before writes nothing.
  int _epoch = 0;

  /// Reads the salon and, beside it, its owner. Neither waits for the
  /// other: each tells its listeners when its own answer comes, and the
  /// future completes with the salon's, as it always did.
  Future<void> load(SalonId id) async {
    if (id != _id) {
      _id = id;
      _provider = null;
      _appointments = [];
      _dropOwner();
    }
    final epoch = _epoch;
    _isLoading = true;
    _error = null;
    unawaited(_readOwner(id));
    notifyListeners();
    final res = await _service.providerDetail(id);
    // Another entity was asked for while this read was out, or the session
    // ended: the answer is no longer anybody's.
    if (id != _id || epoch != _epoch) return;
    if (res.success && res.data != null) {
      final d = res.data!;
      _appointments = (d['recentAppointments'] as List? ?? const [])
          .cast<Map<String, dynamic>>();
      _provider = {...d}..remove('recentAppointments');
    } else {
      _error = res.error ?? 'Erreur lors du chargement';
    }
    _isLoading = false;
    notifyListeners();
  }

  /// « Réessayer » on the « Propriétaire » card: the owner's read alone. The
  /// salon and its bookings are not asked again.
  Future<void> retryOwner() {
    final id = _id;
    if (id == null) return Future.value();
    final read = _readOwner(id);
    notifyListeners();
    return read;
  }

  /// One read of [id]'s owner. With an answer already held for this salon
  /// (its page opened again) the read is quiet, as the salon's is: what is
  /// shown stays while it is out, and after a failure. The caller tells the
  /// listeners of the start — this runs up to its request before it
  /// returns — and the answer tells them itself.
  Future<void> _readOwner(SalonId id) async {
    final seq = ++_ownerSeq;
    final epoch = _epoch;
    final held = _ownerRead == AdminOwnerRead.loaded;
    if (!held) {
      _ownerRead = AdminOwnerRead.loading;
      _ownerError = null;
    }
    final res = await _service.salonValidationDetail(id);
    if (seq != _ownerSeq || id != _id || epoch != _epoch) return;
    final detail = res.data;
    if (res.success && detail != null) {
      _owner = detail.owner;
      _ownerError = null;
      _ownerRead = AdminOwnerRead.loaded;
    } else if (held) {
      return;
    } else if (res.routeMissing) {
      _ownerRead = AdminOwnerRead.routeMissing;
    } else {
      _ownerError = res.error ?? 'Erreur lors du chargement';
      _ownerRead = AdminOwnerRead.failed;
    }
    notifyListeners();
  }

  /// Another salon, or nobody's: the owner held is not this one's, and a
  /// read still out is dropped.
  void _dropOwner() {
    _ownerSeq++;
    _owner = null;
    _ownerError = null;
    _ownerRead = AdminOwnerRead.idle;
  }

  Future<bool> suspend(SalonId id, String reason) async {
    final ok = await _act(_service.suspendProvider(id, reason), _whole);
    if (ok) unawaited(_validationCount?.load());
    return ok;
  }

  /// « Lever la suspension ». Only the returned `status` enters the salon:
  /// the B0.18 answer is `{ status, reason }`, not a salon.
  Future<bool> restore(SalonId id) async {
    _lastRestore = null;
    final ok = await _act(_service.restoreProvider(id), (outcome) {
      _lastRestore = outcome;
      return {'status': outcome.status};
    });
    if (ok) unawaited(_validationCount?.load());
    return ok;
  }

  Future<bool> feature(SalonId id, bool featured) =>
      _act(_service.featureProvider(id, featured), _whole);

  Future<bool> markPaid(SalonId id, int months) =>
      _act(_service.markSubscriptionPaid(id, months), _whole);

  static Map<String, dynamic> _whole(Map<String, dynamic> updated) => updated;

  /// [patch] turns the answer into the fields the salon takes.
  Future<bool> _act<T extends Object>(
    Future<ApiResponse<T>> call,
    Map<String, dynamic> Function(T data) patch,
  ) async {
    final epoch = _epoch;
    _acting = true;
    _actionError = null;
    notifyListeners();
    try {
      final res = await call;
      // The session ended meanwhile: the answer is the last session's.
      if (epoch != _epoch) return false;
      if (res.success && res.data != null && _provider != null) {
        _provider = {..._provider!, ...patch(res.data as T)};
        return true;
      }
      _actionError = res.error ?? 'Action impossible';
      return false;
    } finally {
      if (epoch == _epoch) {
        _acting = false;
        notifyListeners();
      }
    }
  }

  /// The session ended (§6): nothing of it stays — the salon, its bookings,
  /// its owner's contact — and an answer still out is nobody's.
  void clear() {
    _epoch++;
    _id = null;
    _isLoading = false;
    _error = null;
    _provider = null;
    _appointments = [];
    _acting = false;
    _actionError = null;
    _lastRestore = null;
    _dropOwner();
    notifyListeners();
  }

  @override
  void dispose() {
    _epoch++; // an answer still out is nobody's
    _ownerSeq++;
    _sessionEnd.dispose();
    super.dispose();
  }
}
