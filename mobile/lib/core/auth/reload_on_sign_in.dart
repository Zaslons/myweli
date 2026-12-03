import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../utils/pop_own_route.dart';

/// A screen that reads one record of the account loads it again when someone
/// signs in while it is open (consumer-signin-push.md §2.3). Since A3 the
/// sign-in opens OVER the screen the person is on and returns to it — the
/// screen is not built again, as it was when the sign-in replaced it.
///
/// It reacts to [AuthProvider.signInSerial], which moves once per sign-in made
/// in the app — never for the session restored at launch, which the screen's
/// own `initState` already loads.
mixin ReloadOnSignIn<T extends StatefulWidget> on State<T> {
  AuthProvider? _signInSource;
  int _seenSignIn = 0;

  /// Someone signed in while this screen was open: load its record again.
  void reloadForSignIn();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Outside an account tree (a test that builds the screen alone) there
    // is no sign-in to hear, and nothing to reload.
    final auth = Provider.of<AuthProvider?>(context, listen: false);
    if (identical(auth, _signInSource)) return;
    _signInSource?.removeListener(_onAuthChanged);
    _signInSource = auth?..addListener(_onAuthChanged);
    _seenSignIn = auth?.signInSerial ?? 0;
  }

  void _onAuthChanged() {
    final auth = _signInSource;
    if (auth == null || auth.signInSerial == _seenSignIn) return;
    _seenSignIn = auth.signInSerial;
    if (mounted && auth.isAuthenticated) reloadForSignIn();
  }

  @override
  void dispose() {
    _signInSource?.removeListener(_onAuthChanged);
    _signInSource = null;
    super.dispose();
  }
}

/// A sheet that holds what ONE person wrote or paid goes when someone else
/// signs in over it. The server can end a session under a sheet, and the
/// sign-in opens over both: hers again, it is still there; another's, it goes
/// as they sign in (docs/design/consumer-account-scope.md §12.3).
///
/// They land on Accueil rather than on it (§13) — unless they signed in from a
/// page opened since, over this one: « Retour » would lead back here.
mixin CloseForSomeoneElse<T extends StatefulWidget> on ReloadOnSignIn<T> {
  int? _openedBy;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _openedBy ??= Provider.of<AuthProvider?>(context, listen: false)?.person;
  }

  @override
  void reloadForSignIn() {
    final openedBy = _openedBy;
    if (openedBy == null) return;
    if (context.read<AuthProvider>().someoneElseSince(openedBy)) {
      closeOwnSheet(context);
    }
  }
}
