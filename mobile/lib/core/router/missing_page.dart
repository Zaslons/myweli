import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

/// « Page introuvable » in the client app and in MyWeli Pro: one page, one path
/// in both routers (docs/design/salon-state-and-refusals.md §10.5, decision 316).
const kMissingPagePath = '/introuvable';

/// Both routers' `onException`: a path the app does not have.
///
/// **A page of ours, opened like any other.** go_router's own error page — its
/// `errorBuilder` included — is drawn alone in the stack: nothing beneath for
/// « Retour », and nothing pushed over it is ever on the screen, the sign-in and
/// a tapped notification among them.
///
/// Over where the person was, so « Retour » goes back there; nothing beneath
/// (the app opened on that path), it is the first page. Already there, it stays:
/// a second one would only be a second « Retour ».
void openMissingPage(
  BuildContext context,
  GoRouterState state,
  GoRouter router,
) {
  final pages = router.routerDelegate.currentConfiguration.matches;
  if (pages.isEmpty) {
    router.go(kMissingPagePath);
  } else if (pages.last.matchedLocation != kMissingPagePath) {
    unawaited(router.push<void>(kMissingPagePath));
  }
}
