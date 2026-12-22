import 'package:flutter/foundation.dart';

import '../core/access/pro_salon_scope.dart';
import '../core/constants/failure_messages.dart';
import '../core/di/dependency_injection.dart';
import '../core/utils/salon_id.dart';
import '../core/utils/submission_key.dart';
import '../models/service.dart';
import '../services/interfaces/pro_service_interface.dart';

class ProServiceProvider extends ChangeNotifier implements SalonScoped {
  final ProServiceInterface _proService = serviceLocator.proService;

  /// One Idempotency-Key per submission (docs/design/write-idempotency.md §4).
  final SubmissionKey _createKey = SubmissionKey();

  List<Service> _services = [];
  bool _isLoading = false;
  String? _error;
  SalonId? _currentProviderId;

  List<Service> get services => _services;
  bool get isLoading => _isLoading;
  String? get error => _error;

  /// The load's own failure: [error] is also every write's here, so a failed
  /// save would read as the list's load error (B9.8).
  String? get loadError => _loadError;
  String? _loadError;

  Future<void> loadServices(SalonId providerId) async {
    final scope = _scope;
    if (_currentProviderId == providerId &&
        _services.isNotEmpty &&
        !_isLoading) {
      return;
    }

    _isLoading = true;
    _error = null;
    _loadError = null;
    _currentProviderId = providerId;
    notifyListeners();

    try {
      final response = await _proService.getProviderServices(providerId);
      if (scope != _scope) return;
      if (response.success && response.data != null) {
        _services = response.data!;
        _error = null;
      } else {
        _error = response.error ?? 'Erreur lors du chargement des services';
        _loadError = _error;
        _services = [];
      }
    } catch (e) {
      if (scope != _scope) return;
      _error = kGenericErrorMessage;
      _loadError = _error;
      _services = [];
    } finally {
      if (scope == _scope) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  Future<bool> createService(
    SalonId providerId,
    Map<String, dynamic> serviceData,
  ) async {
    final scope = _scope;
    _isLoading = true;
    notifyListeners();

    try {
      final response = await _proService.createService(
        providerId,
        serviceData,
        idempotencyKey: _createKey.forForm({
          'providerId': providerId,
          'service': serviceData,
        }),
      );
      if (scope != _scope) return response.success;
      if (response.success && response.data != null) {
        _createKey.settle();
        _services.add(response.data!);
        _error = null;
        notifyListeners();
        return true;
      } else {
        _error = response.error ?? 'Erreur lors de la création';
        notifyListeners();
        return false;
      }
    } catch (e) {
      if (scope != _scope) return false;
      _error = kGenericErrorMessage;
      notifyListeners();
      return false;
    } finally {
      if (scope == _scope) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  Future<bool> updateService(
    String serviceId,
    Map<String, dynamic> serviceData,
  ) async {
    final scope = _scope;
    _isLoading = true;
    notifyListeners();

    try {
      final response = await _proService.updateService(serviceId, serviceData);
      if (scope != _scope) return response.success;
      if (response.success && response.data != null) {
        final index = _services.indexWhere((s) => s.id == serviceId);
        if (index != -1) {
          _services[index] = response.data!;
        }
        _error = null;
        notifyListeners();
        return true;
      } else {
        _error = response.error ?? 'Erreur lors de la mise à jour';
        notifyListeners();
        return false;
      }
    } catch (e) {
      if (scope != _scope) return false;
      _error = kGenericErrorMessage;
      notifyListeners();
      return false;
    } finally {
      if (scope == _scope) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  Future<bool> deleteService(String serviceId) async {
    final scope = _scope;
    _isLoading = true;
    notifyListeners();

    try {
      final response = await _proService.deleteService(serviceId);
      if (scope != _scope) return response.success;
      if (response.success) {
        _services.removeWhere((s) => s.id == serviceId);
        _error = null;
        notifyListeners();
        return true;
      } else {
        _error = response.error ?? 'Erreur lors de la suppression';
        notifyListeners();
        return false;
      }
    } catch (e) {
      if (scope != _scope) return false;
      _error = kGenericErrorMessage;
      notifyListeners();
      return false;
    } finally {
      if (scope == _scope) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  /// R6 multi-salons: drop the previous salon's data on a switch.
  /// Which salon this state belongs to — moved by [resetForSalonSwitch]
  /// only. A read or a write takes it before it awaits and writes nothing
  /// when it moved meanwhile: its answer is the previous salon's, or the
  /// previous account's (docs/design/pro-account-scope.md §2.2).
  int _scope = 0;

  @override
  void resetForSalonSwitch() {
    _scope++;
    _loadError = null;
    _services = [];
    _isLoading = false;
    _error = null;
    _currentProviderId = null;
    notifyListeners();
  }
}
