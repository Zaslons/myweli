/// A deposit proof the server refuses **for good**
/// (docs/design/deposit-proof-late-or-not-due.md §3.3).
///
/// The server holds the rule the two screens already follow (decision 197): no
/// proof once the booking's time has come, none where no deposit is due. A
/// client can still meet a refusal — a window left open past the time, a
/// phone whose clock runs late, a salon that answered meanwhile — and from
/// then on sending again can never succeed. So the window stops offering the
/// payment and the sending, and says why and where to turn.
///
/// One table for the app and the website, pinned in
/// `docs/design/fixtures/deposit-refusals.json`.
library;

/// The server's code for « the booking's time has come ».
const String kDepositTimePassedCode = 'appointment_passed';

/// Where to turn, in both sentences. Its last clauses are the sentence
/// already approved for the booking's page (`kDepositSeeTheSalon`); « Si vous
/// avez déjà payé » because MyWeli does not know whether money moved.
const String _seeTheSalonIfPaid =
    'Si vous avez déjà payé l’acompte, voyez directement avec le '
    'salon\u00a0: MyWeli ne détient aucun acompte.';

/// The refusals no second sending can fix, and what the client reads.
///
/// **Neither sentence says the proof was not sent.** An earlier one may
/// already be recorded when the refusal comes: a lost answer whose second
/// sending carried a new image, or a salon that answered in between. The
/// booking's page shows « Voir ma capture » when one is.
///
/// `invalid_state` says only what the server knows at that moment — the
/// booking is no longer waiting — and not who answered: the booking is read
/// again, and its page says which. `no_deposit_due` is absent on purpose: no
/// screen reaches it, so it falls to the general sentence.
const Map<String, String> kDepositRefusedForGood = {
  kDepositTimePassedCode:
      'L’heure du rendez-vous est passée\u00a0: il n’est plus possible '
      'd’envoyer un justificatif. $_seeTheSalonIfPaid',
  'invalid_state':
      'Ce rendez-vous n’est plus en attente\u00a0: il n’est plus possible '
      'd’envoyer un justificatif. $_seeTheSalonIfPaid',
};

/// The sentence of a refusal for good, or null when [code] is not one: a
/// failure that sending again can fix (no network, an image too large,
/// storage not answering), or a code with no words of its own.
String? depositRefusedForGood(String? code) =>
    code == null ? null : kDepositRefusedForGood[code];

/// How one sending of a deposit proof ended
/// (`AppointmentProvider.submitDeposit`).
///
/// A value, not a flag read back from the provider afterwards: the page under
/// the window may wait for a sending the client walked away from, and the
/// provider's own `error` belongs to whatever ran last.
class DepositSending {
  /// The proof is with the salon.
  const DepositSending.sent() : sent = true, code = null;

  /// It is not: refused with [code], or nothing answered (null).
  const DepositSending.notSent({this.code}) : sent = false;

  final bool sent;

  /// The server's code for a refusal; null when the proof was sent, and when
  /// nothing answered.
  final String? code;

  /// The sentence, when the refusal is for good: the window closes on it.
  String? get closedFor => sent ? null : depositRefusedForGood(code);
}

/// How the deposit window ended, once nothing of it is still out
/// (`showDepositSheet`). Four endings where there were two: sent, or not.
class DepositEnd {
  /// The proof is with the salon.
  const DepositEnd.sent() : sent = true, saidWhy = false, refusal = null;

  /// « Plus tard », « Fermer », a failure she did not try again: the deposit
  /// is still to send, and can be.
  const DepositEnd.notSent() : sent = false, saidWhy = false, refusal = null;

  /// Refused for good, and the WINDOW said why: the page under says nothing
  /// more — above all not « Envoyez l’acompte depuis votre rendez-vous. ».
  const DepositEnd.closed() : sent = false, saidWhy = true, refusal = null;

  /// Refused for good after she had closed the window by hand, her capture
  /// still leaving: no window is left to say why, so the page under says
  /// [refusal].
  const DepositEnd.refused(String this.refusal) : sent = false, saidWhy = false;

  final bool sent;

  /// The window showed its closed state.
  final bool saidWhy;

  /// The sentence the page under must say itself, or null.
  final String? refusal;

  /// No second sending can succeed: said by the window, or still to say.
  bool get forGood => saidWhy || refusal != null;

  @override
  bool operator ==(Object other) =>
      other is DepositEnd &&
      other.sent == sent &&
      other.saidWhy == saidWhy &&
      other.refusal == refusal;

  @override
  int get hashCode => Object.hash(sent, saidWhy, refusal);

  @override
  String toString() => sent
      ? 'DepositEnd.sent'
      : saidWhy
      ? 'DepositEnd.closed'
      : refusal != null
      ? 'DepositEnd.refused($refusal)'
      : 'DepositEnd.notSent';
}

/// The instant a booking's page judges that booking by: the device's, unless
/// the SERVER said the booking's time has come — then never before that time.
///
/// **The server's word outlasts the device's clock.** A phone whose clock runs
/// late still reads « ahead » after `appointment_passed`: without this the
/// page would offer « Envoyer l’acompte » again after each refusal, at the
/// cost of an upload each time. Exactly at the time counts as past, so the
/// booking's own time is enough.
DateTime instantForBooking(
  DateTime bookingTime,
  DateTime deviceNow, {
  required bool serverSaidPassed,
}) => serverSaidPassed && deviceNow.isBefore(bookingTime)
    ? bookingTime
    : deviceNow;
