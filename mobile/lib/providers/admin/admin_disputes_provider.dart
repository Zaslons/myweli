import 'package:flutter/foundation.dart';

import '../../core/constants/failure_messages.dart';
import '../../services/admin/admin_service.dart';
import 'admin_client_outcome.dart';

/// Dispute case list state: filterable list + open-a-dispute (invoked from a
/// booking row in the support views). Design: docs/design/admin-console-ui.md §3.
class AdminDisputesProvider extends ChangeNotifier {
  AdminDisputesProvider({AdminService? service})
    : _service = service ?? adminService;

  final AdminService _service;

  static const _statuses = ['open', 'resolved', null]; // Ouverts/Résolus/Tous

  bool _isLoading = false;
  String? _error;
  List<Map<String, dynamic>> _items = [];
  int _filter = 0;
  final _opening = <String>{};
  bool _checking = false;
  bool _disposed = false;

  bool get isLoading => _isLoading;
  String? get error => _error;
  List<Map<String, dynamic>> get items => _items;
  int get filter => _filter;

  /// A dispute is being opened.
  bool get acting => _opening.isNotEmpty;

  /// An opening got no answer and the page is being read again, inside the
  /// same [open]: the dialog says so meanwhile.
  bool get checking => _checking;

  Future<void> load() async {
    _isLoading = true;
    _error = null;
    notifyListeners();
    final res = await _service.disputes(status: _statuses[_filter]);
    if (res.success && res.data != null) {
      _items = (res.data!['items'] as List? ?? const [])
          .cast<Map<String, dynamic>>();
    } else {
      _error = res.error ?? 'Erreur lors du chargement';
    }
    _isLoading = false;
    notifyListeners();
  }

  void setFilter(int i) {
    if (_filter == i) return;
    _filter = i;
    load();
  }

  /// « Ouvrir un litige » on a booking
  /// (docs/design/admin-clients-page-erase.md §2.12). The dialog awaits this
  /// one call; it ends once everything about it is known.
  ///
  /// With no answer, and while the dialog [isHere], [look] reads the page the
  /// booking is on again, once: the client's store or the salon's. Nothing is
  /// ever sent again by itself, and a second press for the same booking sends
  /// nothing.
  Future<DisputeOpenOutcome> open(
    String appointmentId,
    String reason, {
    required bool Function() isHere,
    required Future<DisputeLook> Function() look,
  }) async {
    if (!_opening.add(appointmentId)) return const DisputeUnanswered();
    _tell();
    final session = _service.sessionSerial;
    try {
      final res = await _service.openDispute(appointmentId, reason);
      if (session != _service.sessionSerial) return const DisputeSessionEnded();
      final id = res.data;
      if (res.success && id != null) return DisputeOpened(id);

      if (res.isUnanswered) {
        if (await _service.sessionIsOver()) return const DisputeSessionEnded();
        if (_disposed || !isHere()) return const DisputeUnanswered();
        _checking = true;
        _tell();
        final seen = await look();
        if (session != _service.sessionSerial) {
          return const DisputeSessionEnded();
        }
        return switch (seen) {
          DisputeLookOpen(:final id) => DisputeFoundOpen(id),
          DisputeLookNone() => const DisputeNotSeen(),
          DisputeLookUnknown() => const DisputeUnanswered(),
        };
      }

      final code = res.code;
      final open = res.details['disputeId'];
      if (code == 'dispute_already_open' && open is String) {
        return DisputeAlreadyOpen(open);
      }
      if (code == 'unauthorized' && await _service.sessionIsOver()) {
        return const DisputeSessionEnded();
      }
      return DisputeRefused(res.error ?? kGenericErrorMessage);
    } finally {
      _opening.remove(appointmentId);
      _checking = false;
      _tell();
    }
  }

  void _tell() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
