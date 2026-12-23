import 'package:flutter/material.dart';

import 'account_lookup_dialog.dart';

/// Under the search field when it holds an « @ »
/// (docs/design/admin-salons-list-owner.md §2.6,
/// docs/design/admin-clients-page-erase.md §2.2): a list's search rides in the
/// web address, so an address is never sent there.
const kSearchHoldsAddress =
    'Pour chercher une adresse e-mail, utilisez « $kFindByEmail ».';

/// What « Rafraîchir » says once the list was read again — `BrandRefresh`'s
/// words.
const kListRefreshed = 'Liste mise à jour';

/// The empty state's title after a search that found nothing.
const kNoResultTitle = 'Aucun résultat';

/// A control that is disabled as a result of its own press keeps the focus
/// it had (SYSTEM.md §13.5).
///
/// A Material button that becomes disabled stops being focusable, and the
/// focus it held is dropped: « Suivant », pressed from the keyboard, is
/// disabled while its page loads — and the admin's next Tab started again
/// from the sidebar; the same for « Rafraîchir » while it waits for its
/// answer, and for « Suivant » on reaching the last page.
///
/// `NavigationMode.directional` is the framework's own switch for « a
/// disabled control can still hold the focus ». Set for [child] only: the
/// buttons that a list disables under the admin's hands. What it does
/// to them, in full:
///
/// - a disabled button that has the focus shows its focus ring, and Enter
///   or Space on it asks nothing — but still draws the press's ripple, as
///   if the press had been taken (the framework starts the splash without
///   looking at `enabled`);
/// - EVERY disabled button under it is a Tab stop, not only the one just
///   pressed: « Précédent » on page 1, « Suivant » on the last page, both
///   while a page loads, « Rafraîchir » while it waits. Each is still
///   announced as unavailable.
class DisabledKeepsFocus extends StatelessWidget {
  const DisabledKeepsFocus({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => MediaQuery(
    data: MediaQuery.of(
      context,
    ).copyWith(navigationMode: NavigationMode.directional),
    child: child,
  );
}
