import 'admin_auth_provider.dart';

/// Tells a store that the admin's session ended, so it empties itself
/// (B20.1 — docs/design/admin-salons-list-owner.md §6 « The session's end »).
///
/// The console's stores are app-wide and outlive the screens: without this,
/// what the last admin read — every owner's address and phone on the Salons
/// list — stayed in memory behind the sign-in, and was the first frame of
/// the next session.
///
/// **Both ways out are one signal.** « Déconnexion »
/// ([AdminAuthProvider.logout]) and a session the server ended, or another
/// tab signed out ([AdminAuthProvider.recheck]), each turn
/// [AdminAuthProvider.isAuthenticated] false and notify: [onEnd] is called
/// on that change, once — the way `AdminSalonValidationCountProvider` clears
/// its badge.
///
/// Without an [AdminAuthProvider] (a test, a screen pumped alone) nothing is
/// heard and [onEnd] is never called.
class AdminSessionEnd {
  AdminSessionEnd(this._auth, this._onEnd)
    : _signedIn = _auth?.isAuthenticated ?? false {
    _auth?.addListener(_check);
  }

  final AdminAuthProvider? _auth;
  final void Function() _onEnd;
  bool _signedIn;

  void _check() {
    final signedIn = _auth?.isAuthenticated ?? false;
    if (signedIn == _signedIn) return;
    _signedIn = signedIn;
    if (!signedIn) _onEnd();
  }

  /// The owning store is disposed: it no longer listens.
  void dispose() => _auth?.removeListener(_check);
}
