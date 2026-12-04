/// What a store-review account reads when the server refuses it an action
/// (`demo_account_locked`): MyWeli Pro's, for what a weekly reset cannot undo,
/// account deletion included (docs/design/demo-account-deletion-lock.md); the
/// client's, for its address and its reviews
/// (docs/design/client-review-account.md). The SAME sentence as the app's
/// `demoAccountLockedMessage` (mobile/lib/core/utils/team_error_messages.dart),
/// which the store review notes quote word for word; tests/pro-team.test.ts
/// compares the two.
export const DEMO_ACCOUNT_LOCKED_MESSAGE =
  'Compte de démonstration — cette action est désactivée.';
