import '../../core/utils/salon_id.dart';
import '../../models/admin_salon_offer.dart';

/// What `AdminProviderDetailProvider.markPaid` answers, once its last request
/// is over (docs/design/admin-salon-page-offer-payment.md §2.7 steps 6–10).
/// The dialog awaits one call and switches on this.
///
/// [closesDialog] says whether the dialog goes: a bar then says the outcome.
/// Otherwise it stays, and says it inside.
sealed class AdminPaymentOutcome {
  const AdminPaymentOutcome({
    required this.closesDialog,
    required this.whenLeft,
  });

  final bool closesDialog;

  /// The outcome in the three words of a bar on another page, when the
  /// salon's page was left while the payment was out.
  final AdminPaymentResult whenLeft;
}

/// The least a payment's end can be told in.
enum AdminPaymentResult { recorded, refused, unanswered }

/// Where the salon stands after a payment, for the bar (§2.9).
enum AdminPaidSalon {
  /// It was online.
  online,

  /// It was unpublished for non-payment, and the answer says it no longer is.
  backOnline,

  /// It is not online: the « Offre » card says why.
  offline,
}

/// Step 6: recorded. [offer] is the server's answer, its `paidUntil` never
/// null.
final class PaymentRecorded extends AdminPaymentOutcome {
  const PaymentRecorded(this.offer, this.salon)
    : super(closesDialog: true, whenLeft: AdminPaymentResult.recorded);

  final AdminSalonOffer offer;
  final AdminPaidSalon salon;
}

/// Step 10: a refusal the admin can answer in the dialog. `note_too_long`
/// belongs under the note; any other [message] is the dialog's.
///
/// [whenLeft] is `unanswered` when an earlier payment is in doubt: that one
/// may have been recorded, which « non enregistré » would deny.
final class PaymentRefused extends AdminPaymentOutcome {
  const PaymentRefused(
    this.code,
    this.message, {
    super.whenLeft = AdminPaymentResult.refused,
  }) : super(closesDialog: false);

  final String code;
  final String message;
}

/// Step 7, no payment in doubt: nothing was recorded, and the store's offer
/// has the new dates.
final class PaymentDateChanged extends AdminPaymentOutcome {
  const PaymentDateChanged()
    : super(closesDialog: false, whenLeft: AdminPaymentResult.refused);
}

/// Step 7, the new date could not be read: the store's offer still has the
/// old one. With an earlier payment [inDoubt], that one is what changed the
/// date, and « Rien n’a été enregistré » is not said.
final class PaymentDateUnread extends AdminPaymentOutcome {
  const PaymentDateUnread({required this.inDoubt})
    : super(
        closesDialog: false,
        whenLeft: inDoubt
            ? AdminPaymentResult.unanswered
            : AdminPaymentResult.refused,
      );

  final bool inDoubt;
}

/// Step 8's first case, and step 7 with a payment in doubt: the date read
/// again is another one, so a payment was recorded, whoever's it was.
final class PaymentFoundRecorded extends AdminPaymentOutcome {
  const PaymentFoundRecorded(this.paidUntil)
    : super(closesDialog: true, whenLeft: AdminPaymentResult.unanswered);

  final DateTime paidUntil;
}

/// Step 8's second case: no answer, and the date read again is the same.
final class PaymentNotSeen extends AdminPaymentOutcome {
  const PaymentNotSeen()
    : super(closesDialog: false, whenLeft: AdminPaymentResult.unanswered);
}

/// Step 8's last case: no answer, and the date could not be read again.
final class PaymentUnanswered extends AdminPaymentOutcome {
  const PaymentUnanswered()
    : super(closesDialog: false, whenLeft: AdminPaymentResult.unanswered);
}

/// The offer cannot be paid from here (§2.8), for [block]: as read again by
/// this call, or as the store held it — nothing was sent then. [inDoubt]: a
/// payment may have been recorded, and the bar says that instead.
final class PaymentNotPayable extends AdminPaymentOutcome {
  const PaymentNotPayable(this.block, {required this.inDoubt})
    : super(
        closesDialog: true,
        whenLeft: inDoubt
            ? AdminPaymentResult.unanswered
            : AdminPaymentResult.refused,
      );

  final AdminPaymentBlock block;
  final bool inDoubt;
}

/// Step 9: the salon has no offer after all.
final class PaymentNoOffer extends AdminPaymentOutcome {
  const PaymentNoOffer()
    : super(closesDialog: true, whenLeft: AdminPaymentResult.refused);
}

/// Step 9: the salon no longer exists; the store let go of it.
final class PaymentSalonGone extends AdminPaymentOutcome {
  const PaymentSalonGone()
    : super(closesDialog: true, whenLeft: AdminPaymentResult.refused);
}

/// The session ended while the payment was out. Nothing is said now: the
/// store keeps an [AdminLatePayment] for the salon's page.
final class PaymentSessionEnded extends AdminPaymentOutcome {
  const PaymentSessionEnded(AdminPaymentResult result)
    : super(closesDialog: true, whenLeft: result);
}

/// Why a salon's paid-until date is in doubt.
enum OfferDoubtCause {
  /// A payment got no answer: it may have been recorded.
  lostPayment,

  /// A payment was refused because the date had changed, and the new date
  /// could not be read. That payment was not recorded.
  unreadDate,
}

/// The paid-until date shown may no longer be the server's (§2.3 « A date in
/// doubt », §2.10 « The doubt's line »).
class OfferDoubt {
  const OfferDoubt(this.paidUntil, this.cause, {this.readSame = false});

  /// The date the payment carried, as the server wrote it; null for « no
  /// payment yet ».
  final String? paidUntil;
  final OfferDoubtCause cause;

  /// A read since answered with the same date: the line's second wording.
  /// Always false for [OfferDoubtCause.unreadDate], whose payment did get an
  /// answer.
  final bool readSame;
}

/// A payment whose end came after the session's (§2.7): the salon's id and
/// how it ended, and no other data.
typedef AdminLatePayment = ({SalonId id, AdminPaymentResult result});
