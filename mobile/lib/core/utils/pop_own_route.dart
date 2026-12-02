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
/// Gone, or no longer on top: nothing is closed, and false.
bool popOwnRoute<T extends Object?>(BuildContext context, [T? result]) {
  if (!(ModalRoute.isCurrentOf(context) ?? true)) return false;
  Navigator.of(context).pop(result);
  return true;
}
