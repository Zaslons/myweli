import '../../models/admin_client.dart';

/// What the client's page and the bookings' dispute dialog get back from one
/// awaited call (docs/design/admin-clients-page-erase.md §5.2, §2.7–§2.9,
/// §2.12), once its last request is over.
///
/// [closesDialog]: the dialog goes, and the page says the outcome. Otherwise
/// it stays, and says it inside.
///
/// [whenLeft]: the outcome in the three words of a bar on another page, when
/// the page was left while the request was out; null when nothing is to be
/// said there.
///
/// No outcome holds what was typed, the password least of all.
enum AdminActionResult { done, refused, unanswered }

// --- « Bannir » and « Réactiver » --------------------------------------------

sealed class ClientStatusOutcome {
  const ClientStatusOutcome({required this.closesDialog, this.whenLeft});

  final bool closesDialog;
  final AdminActionResult? whenLeft;
}

/// The server answered with the status asked for, whether or not it already
/// was the account's.
final class StatusChanged extends ClientStatusOutcome {
  const StatusChanged()
    : super(closesDialog: true, whenLeft: AdminActionResult.done);
}

/// No answer, and the page read again shows the status asked for.
final class StatusFoundChanged extends ClientStatusOutcome {
  const StatusFoundChanged()
    : super(closesDialog: true, whenLeft: AdminActionResult.done);
}

/// No answer, and the page read again shows the old status.
final class StatusNotSeen extends ClientStatusOutcome {
  const StatusNotSeen()
    : super(closesDialog: false, whenLeft: AdminActionResult.unanswered);
}

/// No answer, and the page was not read again.
final class StatusUnanswered extends ClientStatusOutcome {
  const StatusUnanswered()
    : super(closesDialog: false, whenLeft: AdminActionResult.unanswered);
}

/// Refused, or never handled. `note_too_long` belongs under the reason; any
/// other [message] is the dialog's.
final class StatusRefused extends ClientStatusOutcome {
  const StatusRefused(this.code, this.message)
    : super(closesDialog: false, whenLeft: AdminActionResult.refused);

  final String code;
  final String message;
}

/// The account no longer exists; the store let go of it.
final class StatusClientGone extends ClientStatusOutcome {
  const StatusClientGone()
    : super(closesDialog: true, whenLeft: AdminActionResult.refused);
}

/// The session ended meanwhile: the sign-in page says why.
final class StatusSessionEnded extends ClientStatusOutcome {
  const StatusSessionEnded() : super(closesDialog: true);
}

// --- « Effacer le compte » ---------------------------------------------------

sealed class ClientEraseOutcome {
  const ClientEraseOutcome({required this.closesDialog, this.whenLeft});

  final bool closesDialog;
  final AdminActionResult? whenLeft;
}

/// Erased by this call.
final class EraseDone extends ClientEraseOutcome {
  const EraseDone()
    : super(closesDialog: true, whenLeft: AdminActionResult.done);
}

/// The account is already gone: the server says so, or it did not answer and
/// the page read again finds nobody.
final class EraseFoundGone extends ClientEraseOutcome {
  const EraseFoundGone()
    : super(closesDialog: true, whenLeft: AdminActionResult.done);
}

/// Where a refusal is said. [caseRef] is the dialog's own check: the server
/// has no code for it.
enum EraseField { email, caseRef, password, dialog }

final class EraseRefused extends ClientEraseOutcome {
  const EraseRefused(this.field, this.code, this.message)
    : super(closesDialog: false, whenLeft: AdminActionResult.refused);

  final EraseField field;

  /// What decides the focus among the refusals of [EraseField.dialog].
  final String code;
  final String message;
}

/// Bookings to come: at most 20 [items], soonest first, out of [total]. Both
/// can be empty and 0: the last one's hour passed during the request.
final class EraseBlockedByBookings extends ClientEraseOutcome {
  const EraseBlockedByBookings(this.items, this.total)
    : super(closesDialog: false, whenLeft: AdminActionResult.refused);

  final List<AdminBooking> items;
  final int total;
}

/// Open disputes, oldest first.
final class EraseBlockedByDisputes extends ClientEraseOutcome {
  const EraseBlockedByDisputes(this.items)
    : super(closesDialog: false, whenLeft: AdminActionResult.refused);

  final List<AdminOpenDispute> items;
}

/// No answer, and the account is still there. The erase may be under way.
final class EraseNotSeen extends ClientEraseOutcome {
  const EraseNotSeen()
    : super(closesDialog: false, whenLeft: AdminActionResult.unanswered);
}

/// No answer, and the account was not read again.
final class EraseUnanswered extends ClientEraseOutcome {
  const EraseUnanswered()
    : super(closesDialog: false, whenLeft: AdminActionResult.unanswered);
}

/// The session ended meanwhile: the store keeps an [AdminLateErase] for the
/// next sign-in.
final class EraseSessionEnded extends ClientEraseOutcome {
  const EraseSessionEnded() : super(closesDialog: true);
}

/// An erase whose end came after its session's: an id, one of three words,
/// and no other data.
typedef AdminLateErase = ({ClientId id, AdminActionResult result});

// --- « Ouvrir un litige » ----------------------------------------------------

sealed class DisputeOpenOutcome {
  const DisputeOpenOutcome({required this.closesDialog, this.whenLeft});

  final bool closesDialog;
  final AdminActionResult? whenLeft;
}

final class DisputeOpened extends DisputeOpenOutcome {
  const DisputeOpened(this.id)
    : super(closesDialog: true, whenLeft: AdminActionResult.done);

  final String id;
}

/// Refused: the booking already has the open dispute [id]. What was typed was
/// saved nowhere, so the dialog stays.
final class DisputeAlreadyOpen extends DisputeOpenOutcome {
  const DisputeAlreadyOpen(this.id)
    : super(closesDialog: false, whenLeft: AdminActionResult.refused);

  final String id;
}

/// No answer, and the page read again shows the open dispute [id].
final class DisputeFoundOpen extends DisputeOpenOutcome {
  const DisputeFoundOpen(this.id)
    : super(closesDialog: true, whenLeft: AdminActionResult.done);

  final String id;
}

/// No answer, and the booking was read again without an open dispute.
final class DisputeNotSeen extends DisputeOpenOutcome {
  const DisputeNotSeen()
    : super(closesDialog: false, whenLeft: AdminActionResult.unanswered);
}

/// No answer, and nothing read since tells whether it is open.
final class DisputeUnanswered extends DisputeOpenOutcome {
  const DisputeUnanswered()
    : super(closesDialog: false, whenLeft: AdminActionResult.unanswered);
}

final class DisputeRefused extends DisputeOpenOutcome {
  const DisputeRefused(this.message)
    : super(closesDialog: false, whenLeft: AdminActionResult.refused);

  final String message;
}

final class DisputeSessionEnded extends DisputeOpenOutcome {
  const DisputeSessionEnded() : super(closesDialog: true);
}

/// What a page read again says of one booking's open dispute.
sealed class DisputeLook {
  const DisputeLook();
}

final class DisputeLookOpen extends DisputeLook {
  const DisputeLookOpen(this.id);

  final String id;
}

/// The booking was read, and has no open dispute.
final class DisputeLookNone extends DisputeLook {
  const DisputeLookNone();
}

/// It cannot be told: the page was not read, or does not show the booking.
/// Never « none ».
final class DisputeLookUnknown extends DisputeLook {
  const DisputeLookUnknown();
}
