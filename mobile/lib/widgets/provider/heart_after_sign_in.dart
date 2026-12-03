import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/auth/open_sign_in.dart';
import '../../core/constants/failure_messages.dart';
import '../../core/utils/salon_id.dart';
import '../../providers/auth_provider.dart';
import '../../providers/favorites_provider.dart';
import '../common/app_snack_bar.dart';

/// A heart tapped on the salon page, a card or a row: a guest signs in first
/// ([heartAfterSignIn]); someone signed in adds the salon or takes it out, and
/// is told, wherever she is by then. Not the next person: the messenger is the
/// whole app's, and outlives her (docs/design/consumer-account-scope.md §12.2).
Future<void> tapHeart(
  BuildContext context, {
  required AuthProvider auth,
  required FavoritesProvider favorites,
  required SalonId salonId,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final userId = auth.user?.id;
  if (userId == null) {
    // Sign in over this screen, then add it (§2.8, decision 205).
    return heartAfterSignIn(
      router: GoRouter.of(context),
      messenger: messenger,
      auth: auth,
      favorites: favorites,
      salonId: salonId,
    );
  }
  final asked = auth.account;
  final wasFavorite = favorites.isFavorite(salonId);
  // The toggle can fail. Announcing success either way is a lie, and
  // « Annuler » on a failed toggle would PERFORM the action instead of undoing
  // it.
  final ok = await favorites.toggleFavorite(userId, salonId);
  if (auth.someoneElseSince(asked)) return;
  AppSnackBar.outcomeOn(
    messenger,
    ok: ok,
    success: wasFavorite ? 'Retiré des favoris' : 'Ajouté aux favoris',
    error: favorites.error ?? kGenericErrorMessage,
    action: ok ? _undo(auth, asked, favorites, userId, salonId) : null,
  );
}

/// « Annuler », for as long as the account that tapped is signed in: the
/// server takes a heart for whoever is signed in THEN.
SnackAction? _undo(
  AuthProvider auth,
  int asked,
  FavoritesProvider favorites,
  String userId,
  SalonId salonId,
) => auth.account != asked
    ? null
    : SnackAction(
        label: 'Annuler',
        onPressed: () => favorites.toggleFavorite(userId, salonId),
        // §15 as amended by A6: the heart itself is a one-tap undo, so this
        // keeps the kind's 3s instead of occluding the screen for 10.
        isOnlyRouteBack: false,
      );

/// A heart tapped by a guest (consumer-signin-push.md §2.8, decision 205):
/// the sign-in opens over the screen the person is on; once they are back,
/// signed in, the salon is added — unless it already is a favourite, which a
/// toggle would have removed.
///
/// Everything it needs is captured BEFORE the sign-in opens, by the caller:
/// the tap's own `userId` and `isFavorite` were the guest's (`''` and
/// `false`), and a card may be rebuilt or unmounted while its list reloads
/// for the new account (§2.3). The account is read only AFTER the sign-in.
Future<void> heartAfterSignIn({
  required GoRouter router,
  required ScaffoldMessengerState messenger,
  required AuthProvider auth,
  required FavoritesProvider favorites,
  required SalonId salonId,
}) async {
  final signedIn = await openSignIn(router, reason: SignInReason.heart);
  final userId = auth.user?.id;
  if (!signedIn || userId == null) return;
  final asked = auth.account;
  final outcome = await favorites.addIfMissing(userId, salonId);
  if (auth.someoneElseSince(asked)) return;
  switch (outcome) {
    case FavoriteAddOutcome.added:
      AppSnackBar.showOn(
        messenger,
        'Ajouté aux favoris',
        kind: SnackKind.success,
        action: _undo(auth, asked, favorites, userId, salonId),
      );
    case FavoriteAddOutcome.alreadyThere:
      AppSnackBar.showOn(messenger, 'Déjà dans vos favoris');
    case FavoriteAddOutcome.failed:
      AppSnackBar.showOn(
        messenger,
        favorites.error ?? kGenericErrorMessage,
        kind: SnackKind.error,
      );
  }
}
