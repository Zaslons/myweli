import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/auth/open_sign_in.dart';
import '../../providers/auth_provider.dart';
import '../../providers/provider_provider.dart';
import '../common/app_snack_bar.dart';
import '../common/confirm_dialog.dart';

/// « Signaler » on a review (FR-REV-005), the salon page's and the reviews
/// screen's (docs/design/salon-team-and-reviews.md §2.6, decision 281).
///
/// - **A guest** gets the sign-in over the screen, with its line (« Connectez-
///   vous pour signaler un avis. »). Signed in, they are back where they were
///   and the report dialog opens for THIS review. Closed without signing in:
///   back where they were, nothing reported, nothing said. Before A5 a guest
///   got a snackbar and no way to sign in from there.
/// - **Signed in:** the dialog (the reason is optional), then the report.
///
/// It reads the client app's `AuthProvider`, which MyWeli Pro does not
/// register: the owner's « Aperçu » passes no `onReport`, so it never runs
/// there (§5; held by `salon_preview_test.dart`).
Future<void> reportReviewFlow(
  BuildContext context, {
  required String reviewId,
}) async {
  final auth = Provider.of<AuthProvider>(context, listen: false);
  final reviews = Provider.of<ProviderProvider>(context, listen: false);
  if (!auth.isAuthenticated) {
    final signedIn = await openSignIn(
      GoRouter.of(context),
      reason: SignInReason.report,
    );
    // The screen may have gone while the sign-in was up.
    if (!signedIn || !auth.isAuthenticated || !context.mounted) return;
  }
  // The reason is optional, so `null` (cancel) is the only stop signal — and
  // the dialog owns its controller.
  final reason = await showInputDialog(
    context,
    title: 'Signaler cet avis ?',
    confirmLabel: 'Signaler',
    field: const ConfirmField(
      hint: 'Raison (optionnel)',
      isRequired: false,
      maxLength: 500,
    ),
  );
  if (reason == null || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  final asked = auth.account;
  final ok = await reviews.reportReview(reviewId, reason: reason);
  // Said wherever she is by then, and to nobody else
  // (docs/design/consumer-account-scope.md §12.2).
  if (auth.someoneElseSince(asked)) return;
  AppSnackBar.outcomeOn(
    messenger,
    ok: ok,
    success: 'Merci. Notre équipe va examiner cet avis.',
    error: 'Le signalement a échoué. Réessayez.',
  );
}
