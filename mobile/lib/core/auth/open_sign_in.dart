import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

/// Why the sign-in opened. Its line is written on the screen, under
/// « Bienvenue », instead of a snackbar fired on the way in: a snackbar raised
/// before the push lands on the sign-in itself and is gone in three seconds;
/// a line stays and is read in order (consumer-signin-push.md §2.2).
enum SignInReason {
  none('Connectez-vous pour réserver en quelques secondes.'),
  heart('Connectez-vous pour ajouter ce salon à vos favoris.'),
  booking('Connectez-vous pour confirmer votre réservation.'),
  bookings('Connectez-vous pour retrouver vos rendez-vous.'),
  actu(
    'Connectez-vous pour suivre vos rendez-vous et les réponses des salons.',
  ),
  profile('Connectez-vous pour modifier votre profil.'),
  // A guest's « Signaler » (salon-team-and-reviews.md §2.6, decision 281).
  report('Connectez-vous pour signaler un avis.'),
  // `kSessionEndedMessage` (failure_messages.dart) — the same words.
  sessionEnded('Votre session a expiré. Reconnectez-vous.');

  const SignInReason(this.line);

  /// What the sign-in screen says under « Bienvenue ».
  final String line;

  /// The route's `reason` value. An unknown or missing one reads as [none].
  static SignInReason fromKey(String? key) => SignInReason.values.firstWhere(
    (r) => r.name == key,
    orElse: () => SignInReason.none,
  );
}

/// Where a sign-in with NOTHING beneath it goes on success
/// (consumer-signin-push.md §2.1, §6): an in-app path only — it starts with
/// « / » and not « // » — otherwise Accueil. No current path opens the
/// sign-in with nothing beneath; the check holds if one ever does.
String safeReturnTo(String? returnTo) {
  final r = returnTo?.trim() ?? '';
  if (r.startsWith('/') && !r.startsWith('//')) return r;
  return '/home';
}

/// The one open sign-in, and the answer its opener waits for
/// (consumer-signin-push.md §2.1).
///
/// - **One at a time.** [openSignIn] ignores a call while one is open.
/// - **It always answers.** `go_router` completes a pushed route's future
///   only when that route is popped; a later `go` that removes it would leave
///   an `await` on `push` hanging for good. So the sign-in screen answers
///   here itself — when it closes, and in its `dispose`, whatever removed it.
///   One that never reached the screen has no `dispose`: [openSignIn] answers
///   for it.
/// - **[isOpen] is a listenable**, so a notification tap waiting for the
///   sign-in is replayed only once it has closed, on top of where the person
///   lands — never on top of the sign-in, whose success closes the route on
///   top (§2.2).
class SignInGate {
  SignInGate._();

  static final ValueNotifier<bool> isOpen = ValueNotifier<bool>(false);
  static Completer<bool>? _answer;

  /// The sign-in screen's own ticket, taken as it is built: it answers ITS
  /// opener and no other. A screen closed with « Fermer » runs its `dispose`
  /// only after its exit animation (≈ 300–500 ms), and taps reach the screen
  /// beneath meanwhile — a second sign-in opened then would otherwise have
  /// been answered `false` by the first one's `dispose` (the independent
  /// review of A3). Null with no opener (a sign-in with nothing beneath).
  static SignInTicket? ticket() {
    final c = _answer;
    return c == null ? null : SignInTicket._(c);
  }

  /// Answers the CURRENT opener — for tests standing in for the screen.
  @visibleForTesting
  static void answer(bool signedIn) {
    final c = _answer;
    if (c == null || c.isCompleted) return;
    c.complete(signedIn);
  }

  /// Completes once no sign-in is open (at once when none is).
  static Future<void> whenClosed() {
    if (!isOpen.value) return Future<void>.value();
    final done = Completer<void>();
    void listener() {
      if (isOpen.value) return;
      isOpen.removeListener(listener);
      if (!done.isCompleted) done.complete();
    }

    isOpen.addListener(listener);
    return done.future;
  }

  @visibleForTesting
  static void reset() {
    answer(false);
    _answer = null;
    isOpen.value = false;
  }
}

/// One sign-in screen's answer to the opener it was opened for.
class SignInTicket {
  SignInTicket._(this._answer);

  final Completer<bool> _answer;

  /// Only the first answer counts; later ones (its `dispose`) do nothing.
  void answer(bool signedIn) {
    if (!_answer.isCompleted) _answer.complete(signedIn);
  }
}

/// Opens the sign-in **over** the screen the person is on, and answers
/// whether they signed in (consumer-signin-push.md §2.1). The caller
/// decides what comes next — carry on, or nothing; « Fermer » returns them
/// exactly where they were.
///
/// **`true` is « signed in », not « back here »**: opened over a page somebody
/// else left there, it ends on Accueil, and that page is gone by the time it
/// answers (consumer-account-scope.md §13). A caller that needs its page asks
/// `mounted` too; what needs none carries on, as a heart does.
///
/// It takes the [router] itself: the session-ended notice lives above the
/// Router, where `GoRouter.of(context)` finds nothing.
///
/// A second call while one is open is ignored and answers `false`.
///
/// **On go_router's error page it takes that page's place**, with nothing
/// beneath: « Fermer » and success lead to Accueil. After a `go` to a page that
/// does not exist, go_router draws its error page alone, and whatever is pushed
/// over it is never on the screen.
Future<bool> openSignIn(
  GoRouter router, {
  SignInReason reason = SignInReason.none,
}) async {
  if (SignInGate.isOpen.value) return false;
  final answer = Completer<bool>();
  SignInGate._answer = answer;
  SignInGate.isOpen.value = true;
  final location = Uri(
    path: '/login',
    queryParameters: {if (reason != SignInReason.none) 'reason': reason.name},
  ).toString();
  try {
    if (router.routerDelegate.currentConfiguration.isError) {
      router.go(location);
    } else {
      // Not awaited: the answer comes from the screen (see [SignInGate]).
      unawaited(
        router.push<Object?>(location).catchError((Object _) {
          if (!answer.isCompleted) answer.complete(false);
          return null;
        }),
      );
    }
    unawaited(_answerIfNeverShown(router, answer));
    return await answer.future;
  } finally {
    if (identical(SignInGate._answer, answer)) SignInGate._answer = null;
    SignInGate.isOpen.value = false;
  }
}

/// Answers « not signed in » for a sign-in that is not among the pages once a
/// frame has been drawn: it was never built, so nobody else will answer, and the
/// gate would stay shut until the app restarts. A `go` in the same instant takes
/// it out before it is drawn.
Future<void> _answerIfNeverShown(
  GoRouter router,
  Completer<bool> answer,
) async {
  await WidgetsBinding.instance.endOfFrame;
  if (answer.isCompleted) return;
  final pages = router.routerDelegate.currentConfiguration.matches;
  if (!pages.any((page) => page.matchedLocation == '/login')) {
    answer.complete(false);
  }
}
