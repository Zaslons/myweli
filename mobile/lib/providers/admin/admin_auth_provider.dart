import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../services/admin/admin_service.dart';

/// Admin session state for the console (login / logout / restore / a session
/// that ended). Drives the router redirect. Design:
/// docs/design/admin-console-ui.md, docs/design/backend-session-end.md §17.
class AdminAuthProvider extends ChangeNotifier {
  AdminAuthProvider({AdminService? service})
    : _service = service ?? adminService {
    _ends = _service.sessionEnded.listen((_) => _onSessionEnded());
  }

  final AdminService _service;
  late final StreamSubscription<void> _ends;

  bool _isAuthenticated = false;
  bool _isLoading = false;
  bool _restoring = true;
  bool _sessionExpired = false;
  String? _error;

  bool get isAuthenticated => _isAuthenticated;
  bool get isLoading => _isLoading;
  bool get restoring => _restoring;
  String? get error => _error;

  /// The session ended without « Déconnexion »: the login says so, until
  /// somebody signs in.
  bool get sessionExpired => _sessionExpired;

  /// « Déconnexion » is under way — a few seconds on a bad network, since the
  /// server ends the session first. Its button says so.
  bool get isSigningOut => _signingOut;
  bool _signingOut = false;

  /// On startup: is there a stored admin session? One that cannot be read is
  /// none — the console waited for ever on an answer that had thrown.
  Future<void> restore() async {
    try {
      _isAuthenticated = await _service.hasSession();
    } catch (_) {
      _isAuthenticated = false;
    }
    _restoring = false;
    notifyListeners();
  }

  /// Is the session still there? Asked when the admin comes back to this tab:
  /// another one may have signed out, and what this one shows — identity
  /// documents among it — would stay until the next click.
  Future<void> recheck() async {
    if (!_isAuthenticated || _signingOut) return;
    if (!await _service.hasSession()) _onSessionEnded();
  }

  Future<bool> login(String email, String password) async {
    _isLoading = true;
    _error = null;
    notifyListeners();
    try {
      final res = await _service.login(email.trim(), password);
      if (res.success) {
        _isAuthenticated = true;
        _sessionExpired = false;
        return true;
      }
      _error = res.error ?? 'Identifiants invalides';
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> logout() async {
    if (_signingOut) return; // a second press is the same sign-out
    _signingOut = true;
    notifyListeners();
    try {
      await _service.logout();
      _isAuthenticated = false;
    } finally {
      _signingOut = false;
      notifyListeners();
    }
  }

  /// Nobody signed in, or signing out: that is the way out already.
  void _onSessionEnded() {
    if (!_isAuthenticated || _signingOut) return;
    _isAuthenticated = false;
    _sessionExpired = true;
    notifyListeners();
  }

  @override
  void dispose() {
    _ends.cancel();
    super.dispose();
  }
}
