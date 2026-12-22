/// The store-review account of the CLIENT app (T90, decision 301).
///
/// **The credential is public by design**, as MyWeli Pro's is
/// (`demo_seam.dart`, T69). The room is not the same: a client account acts on
/// real salons, and there is no closed one to put it in. What bounds it is that
/// anyone can open a client account. This one has the same limits, under an
/// identifier that outlives its deletion, with exactly four capabilities
/// subtracted, each refused in its SERVICE with 403 `demo_account_locked`.
/// Two are its holder's:
///
/// - changing its e-mail address — `POST /me/email/otp/request` and
///   `POST /me/email/otp/verify` (`EmailChangeService.request`,
///   `EmailChangeService.verify`);
/// - publishing a review — `POST /appointments/{id}/review`
///   (`ReviewsService.submitForAppointment`);
///
/// and two are an admin's, over it
/// (docs/design/admin-clients-page-erase.md §3.5, §3.7):
///
/// - being banned **while its sign-in is open** — `POST /admin/users/{id}/ban`
///   (`AdminUserService.ban`). Closing the account for good is « unset the
///   code and deploy, then ban it », so the refusal follows the variable;
/// - being erased, whatever the variable says —
///   `DELETE /admin/users/{id}/erase` (`AdminUserService.erase`).
///
/// It CAN delete itself: `DemoClientService.signIn` makes it again, so nothing
/// is lost, and a store's reviewer can test the deletion to the end.
///
/// `test/demo/demo_locks_inventory_test.dart` reads the locks and every file
/// that distinguishes this account. Add one here, in BACKEND.md T90 and in the
/// store review notes together.
///
/// Design: docs/design/client-review-account.md.
library;

import 'demo_seam.dart' show kDemoCodeShape;
import 'smoke_seam.dart' show constantTimeEquals;

/// The address. `.test` is reserved by RFC 2606 §2: it can receive no mail and
/// be nobody's. A compile-time constant, so that no variable can widen it.
const String kDemoClientEmail = 'revue.client@myweli.test';

/// The account's identifier, **the same after a deletion**: the per-identity
/// limits count by it (`identity_limits.dart`), and a new one at each sign-in
/// would give ten bookings back for every « Supprimer mon compte ».
const String kDemoClientId = 'user_revue_client';

/// What a salon reads, on the booking and on its client card (decision 323).
const String kDemoClientName = 'Test MyWeli';

/// A number that rings at nobody's: 555-0100 to 555-0199 are reserved for
/// fiction in the North American plan (nanpa.com, read 2026-12-03). Since
/// decision 297 a salon can press « Appeler » on it.
const String kDemoClientPhone = '+12025550123';

/// True only for that one address (trimmed, case-insensitive, EXACT match).
bool isDemoClient(String email) =>
    email.trim().toLowerCase() == kDemoClientEmail;

/// The fixed code, and whether a request carries it.
///
/// `DEMO_CLIENT_CODE` unset, or not six digits → nobody signs in to this
/// address. Its own code, apart from Pro's (decision 327): each account can be
/// closed alone.
class DemoClientSeam {
  const DemoClientSeam(this.code);

  /// `DEMO_CLIENT_CODE`, or null when the seam is absent.
  final String? code;

  /// For the boot-time warning, as Pro's.
  bool get isActive => kDemoCodeShape.hasMatch(code?.trim() ?? '');

  bool allows({required String email, required String otp}) =>
      isActive &&
      isDemoClient(email) &&
      constantTimeEquals(code!.trim(), otp.trim());
}
