import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/auth/open_sign_in.dart';
import '../../core/constants/failure_messages.dart';
import '../../providers/auth_provider.dart';
import 'app_snack_bar.dart';

/// The screens that only exist for a signed-in account: on one of them, a
/// session that ended opens the sign-in OVER the screen, and success comes
/// back to it (consumer-signin-push.md §2.7, decision 213). Prefixes of the
/// consumer router's paths (`app_router.dart`).
///
/// **Not here: the screens that draw their own signed-out state** — Profil,
/// Modifier le profil, « Rendez-vous » and « Actu » (§2.5). There the notice
/// only says so, with « Se connecter ».
const List<String> kAccountOnlyRoutePrefixes = [
  '/appointment/',
  '/booking/confirm',
  '/profile/notifications',
  '/profile/data',
];

bool isAccountOnlyRoute(String location) =>
    kAccountOnlyRoutePrefixes.any(location.startsWith);

/// The way out of an account the person did not choose (§2.5, Q1 = a): the
/// session the server refused ends where the person is. On a screen that can
/// show itself signed out, a snackbar says it and offers « Se connecter »; on
/// an account screen, the sign-in opens over it and comes back to it
/// (consumer-signin-push.md §2.7, decision 213).
///
/// **For the same person.** The pages she had open are hers: when someone else
/// signs in, they go ([closeSomeoneElses]; consumer-account-scope.md §13,
/// decision 314).
///
/// One listener at the app's root (`MaterialApp.builder`, under its
/// `ScaffoldMessenger`), rather than one per screen. [router] is passed in:
/// the builder sits ABOVE the Router, where `GoRouter.of` finds nothing.
class SessionEndedNotice extends StatefulWidget {
  const SessionEndedNotice({
    super.key,
    required this.router,
    required this.child,
  });

  final GoRouter router;
  final Widget child;

  /// Called by the sign-in as it ends, the person signed in. If pages are still
  /// open from when the server ended the session of somebody ELSE, they go, and
  /// the sign-in with them: the person is on the page they opened since, or on
  /// Accueil. False: there is none, and the sign-in closes itself.
  static bool closeSomeoneElses(BuildContext context) =>
      context
          .findAncestorStateOfType<_SessionEndedNoticeState>()
          ?._closeSomeoneElses() ??
      false;

  @override
  State<SessionEndedNotice> createState() => _SessionEndedNoticeState();
}

class _SessionEndedNoticeState extends State<SessionEndedNotice> {
  AuthProvider? _auth;

  /// The last session the server ended: whose it was ([AuthProvider.person])
  /// and the pages then open, by their key in the router's stack — a page
  /// keeps its own. Accueil is nobody's.
  int? _endedFor;
  Set<Key> _openThen = const {};

  bool _closeSomeoneElses() {
    final endedFor = _endedFor;
    final auth = _auth;
    if (endedFor == null || auth == null) return false;
    if (!auth.someoneElseSince(endedFor)) return false;
    final router = widget.router;
    final pages = router.routerDelegate.currentConfiguration.matches;
    if (!pages.any((page) => _openThen.contains(page.pageKey))) return false;
    // Hers are the oldest, the bottom of the stack included: Accueil takes
    // their place, under the pages opened since. The last one is the sign-in.
    var left = router.configuration.findMatch(Uri(path: '/home'));
    for (final page
        in pages.take(pages.length - 1).whereType<ImperativeRouteMatch>()) {
      if (!_openThen.contains(page.pageKey)) left = left.push(page);
    }
    router.restore(left);
    return true;
  }

  /// « Votre session a expiré », while it is shown.
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _bar;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final auth = context.read<AuthProvider>();
    if (identical(auth, _auth)) return;
    _auth?.removeListener(_onAuth);
    _auth = auth..addListener(_onAuth);
  }

  @override
  void dispose() {
    _auth?.removeListener(_onAuth);
    super.dispose();
  }

  /// Where the person is: the stack's LAST route, opened with `go` or with
  /// `push`. The configuration's own address (`currentConfiguration.uri`)
  /// ignores every pushed route (go_router 17.5, `match.dart:530-533`) — and
  /// every account screen is pushed, so the notice used to believe the person
  /// was on Accueil (consumer-signin-push.md §2.7).
  String _here() {
    // go_router's error page is a match list with NO matches, where
    // `state` (`currentConfiguration.last`) throws.
    final config = widget.router.routerDelegate.currentConfiguration;
    if (config.matches.isEmpty) return config.uri.toString();
    return widget.router.state.uri.toString();
  }

  void _onAuth() {
    final auth = _auth;
    if (auth == null) return;
    // Someone signed in: the bar was about the session before. Left there, its
    // « Se connecter » opened the sign-in over whoever is in.
    if (auth.isAuthenticated) _bar?.close();
    if (!auth.consumeSessionEndedNotice()) return;
    final here = _here();
    // The sign-in is already the way back.
    if (here.startsWith('/login')) return;
    _endedFor = auth.person;
    _openThen = {
      for (final page
          in widget.router.routerDelegate.currentConfiguration.matches)
        if (page.matchedLocation != '/home') page.pageKey,
    };
    if (isAccountOnlyRoute(here)) {
      // Its reason line says « Votre session a expiré. Reconnectez-vous. ».
      unawaited(_signInOverAccountScreen());
      return;
    }
    final bar = AppSnackBar.showOn(
      ScaffoldMessenger.of(context),
      kSessionEndedMessage,
      action: SnackAction(
        label: 'Se connecter',
        onPressed: () =>
            openSignIn(widget.router, reason: SignInReason.sessionEnded),
        // The screen's own « Se connecter » is another way there.
        isOnlyRouteBack: false,
      ),
    );
    _bar = bar;
    // Gone, or replaced by another message: closing it would close that one.
    bar.closed.then((_) {
      if (identical(_bar, bar)) _bar = null;
    });
  }

  /// The sign-in opens over the account screen (decision 213, refining
  /// Q1 = a: the session ends where the person is, and comes back there).
  /// Signed in: the screen loads again by itself (`ReloadOnSignIn`) — someone
  /// else's sign-in closed it ([_closeSomeoneElses]). « Fermer »: back to the
  /// nearest screen that can show itself signed out, Accueil if there is none —
  /// from the confirmation, that is the hub.
  Future<void> _signInOverAccountScreen() async {
    final router = widget.router;
    final signedIn = await openSignIn(
      router,
      reason: SignInReason.sessionEnded,
    );
    if (signedIn) return;
    // A route without `onExit` leaves go_router's stack as it pops
    // (`delegate.dart` `_handlePopPageWithRouteMatch`), so the top read after
    // each pop is the new one. Bounded: a stack is a handful of screens.
    for (var i = 0; i < 8 && isAccountOnlyRoute(_here()); i++) {
      if (!router.canPop()) break;
      router.pop();
    }
    if (isAccountOnlyRoute(_here())) router.go('/home');
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
