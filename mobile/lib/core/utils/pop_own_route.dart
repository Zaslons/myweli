import 'package:flutter/widgets.dart';

/// Closes the page or the sheet [context] is in — **after an `await`**, with
/// [context] still mounted.
///
/// `Navigator.pop` closes whatever is on TOP. Once the server answered, that
/// may be another page: the person left by « Retour », closed the sheet by
/// hand, or opened a notification over it. `mounted` does not tell: a page and
/// a sheet stay mounted while they slide out, so the pop closed the page
/// UNDER — the last one included (docs/design/pro-account-scope.md §13.3).
///
/// Gone, or no longer on top: nothing to close.
void popOwnRoute<T extends Object?>(BuildContext context, [T? result]) {
  if (ModalRoute.isCurrentOf(context) ?? true) {
    Navigator.of(context).pop(result);
  }
}

/// Closes the SHEET [context] is in, **wherever it is by now**: on top, as
/// [popOwnRoute]; under a page opened since, it is taken out from below, so
/// that she does not come back to it. Already closed by hand: nothing.
///
/// A sheet only: a page is the router's, which does not take one out from
/// under another.
void closeOwnSheet<T extends Object?>(BuildContext context, [T? result]) {
  final route = ModalRoute.of(context);
  if (route == null || !route.isActive) return;
  final navigator = Navigator.of(context);
  route.isCurrent
      ? navigator.pop(result)
      : navigator.removeRoute(route, result);
}
