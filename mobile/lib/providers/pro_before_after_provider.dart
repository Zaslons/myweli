import 'package:flutter/foundation.dart';

import '../core/access/pro_salon_scope.dart';
import '../core/constants/failure_messages.dart';
import '../core/di/dependency_injection.dart';
import '../core/utils/salon_id.dart';
import '../models/before_after_pair.dart';
import '../services/interfaces/image_upload_service_interface.dart';
import '../services/interfaces/pro_service_interface.dart';

/// Manages a salon's before/after pairs (FR-DISC-006): load, add (two image
/// uploads via the pipeline) and remove, persisting through [ProServiceInterface].
/// Mirrors [ProGalleryProvider]. Design: docs/design/provider-before-after.md.
class ProBeforeAfterProvider extends ChangeNotifier implements SalonScoped {
  final ProServiceInterface _proService = serviceLocator.proService;
  final ImageUploadServiceInterface _uploadService =
      serviceLocator.imageUploadService;

  bool _isLoading = false;
  bool _loadFailed = false;
  bool _isUploading = false;
  double _uploadProgress = 0;
  String? _error;
  List<BeforeAfterPair> _pairs = const [];

  bool get isLoading => _isLoading;
  bool get loadFailed => _loadFailed;

  /// What these fields hold is the server's, not the defaults they start
  /// with: a read has answered since the last reset (B9.8). The screen
  /// waits for it — on the first frame it showed the defaults.
  bool get loaded => _loadedFor != null;

  /// The salon whose list this is, once read. **A save sends the WHOLE list**,
  /// so one made from another salon's — or from the empty one a switch leaves
  /// — would replace the list it names. « Annuler » stays
  /// 10 s on screen and a picker as long as it takes: the salon can change
  /// meanwhile (docs/design/pro-account-scope.md §13.4).
  SalonId? _loadedFor;
  bool get isUploading => _isUploading;
  double get uploadProgress => _uploadProgress;
  String? get error => _error;
  List<BeforeAfterPair> get pairs => _pairs;

  Future<void> load(SalonId providerId) async {
    final scope = _scope;
    _isLoading = true;
    _loadFailed = false;
    _error = null;
    notifyListeners();
    try {
      final res = await _proService.getBeforeAfters(providerId);
      if (scope != _scope) return;
      if (res.success && res.data != null) {
        _pairs = res.data!;
        _loadedFor = providerId;
      } else {
        _loadFailed = true;
        _error = res.error ?? kGenericErrorMessage;
      }
    } catch (e) {
      if (scope != _scope) return;
      _loadFailed = true;
      _error = kGenericErrorMessage;
    } finally {
      if (scope == _scope) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  /// Uploads the [beforeSource] + [afterSource] images, appends the pair, and
  /// persists. Returns false (with [error] set) on any failure.
  Future<bool> addPair(
    SalonId providerId, {
    required String beforeSource,
    required String afterSource,
    String? caption,
  }) async {
    if (_loadedFor != providerId) return false;
    final scope = _scope;
    _isUploading = true;
    _uploadProgress = 0;
    _error = null;
    notifyListeners();
    try {
      final before = await _uploadService.uploadImage(
        source: beforeSource,
        onProgress: (p) {
          if (scope != _scope) return;
          _uploadProgress = p * 0.5;
          notifyListeners();
        },
      );
      if (scope != _scope) return false;
      if (!before.success || before.data == null) {
        _error = before.error ?? 'Échec de l’envoi';
        return false;
      }
      final after = await _uploadService.uploadImage(
        source: afterSource,
        onProgress: (p) {
          if (scope != _scope) return;
          _uploadProgress = 0.5 + p * 0.5;
          notifyListeners();
        },
      );
      if (scope != _scope) return false;
      if (!after.success || after.data == null) {
        _error = after.error ?? 'Échec de l’envoi';
        return false;
      }
      final trimmed = caption?.trim();
      final next = [
        ..._pairs,
        BeforeAfterPair(
          before: before.data!,
          after: after.data!,
          caption: (trimmed == null || trimmed.isEmpty) ? null : trimmed,
        ),
      ];
      final saved = await _proService.updateBeforeAfters(providerId, next);
      if (scope != _scope) return saved.success;
      if (saved.success && saved.data != null) {
        _pairs = saved.data!;
        return true;
      }
      _error = saved.error ?? 'Échec de l’enregistrement';
      return false;
    } catch (e) {
      if (scope != _scope) return false;
      _error = kGenericErrorMessage;
      return false;
    } finally {
      if (scope == _scope) {
        _isUploading = false;
        notifyListeners();
      }
    }
  }

  /// A6/§15: put ONE pair back where it was — see [ProGalleryProvider]
  /// for why this re-inserts into the CURRENT list instead of restoring a
  /// pre-delete snapshot, and why it refuses a list that is not
  /// [providerId]'s.
  Future<bool> restorePairAt(
    SalonId providerId,
    int index,
    BeforeAfterPair pair,
  ) async {
    if (_loadedFor != providerId) return false;
    final scope = _scope;
    final next = [..._pairs];
    next.insert(index.clamp(0, next.length), pair);
    final saved = await _proService.updateBeforeAfters(providerId, next);
    if (scope != _scope) return saved.success;
    if (saved.success && saved.data != null) {
      _pairs = saved.data!;
      _error = null;
      notifyListeners();
      return true;
    }
    _error = saved.error ?? 'Restauration impossible';
    notifyListeners();
    return false;
  }

  Future<bool> removePair(SalonId providerId, int index) async {
    if (_loadedFor != providerId) return false;
    final scope = _scope;
    if (index < 0 || index >= _pairs.length) return false;
    final next = [..._pairs]..removeAt(index);
    final saved = await _proService.updateBeforeAfters(providerId, next);
    if (scope != _scope) return saved.success;
    if (saved.success && saved.data != null) {
      _pairs = saved.data!;
      _error = null;
      notifyListeners();
      return true;
    }
    _error = saved.error ?? 'Échec de la suppression';
    notifyListeners();
    return false;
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
    _loadedFor = null;
    _isLoading = false;
    _loadFailed = false;
    _isUploading = false;
    _uploadProgress = 0;
    _error = null;
    _pairs = const [];
    notifyListeners();
  }
}
