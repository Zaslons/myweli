/// A deposit proof the server refuses **for good**
/// (docs/design/deposit-proof-late-or-not-due.md §3.3).
///
/// The server holds the rule the page already follows (decision 197): no proof
/// once the booking's time has come, none where no deposit is due. A client
/// can still meet a refusal — a page left open past the time, a device whose
/// clock runs late, a salon that answered meanwhile — and from then on sending
/// again can never succeed. So the block stops offering the payment and the
/// sending, and says why and where to turn.
///
/// One table for the website and the app (`deposit_refusal.dart`), pinned in
/// `docs/design/fixtures/deposit-refusals.json`.

/// The server's code for « the booking's time has come ».
export const DEPOSIT_TIME_PASSED = 'appointment_passed';

/// Where to turn, in both sentences. Its last clauses are the sentence already
/// approved for the booking's page (`DEPOSIT_SEE_THE_SALON`); « Si vous avez
/// déjà payé » because MyWeli does not know whether money moved.
const SEE_THE_SALON_IF_PAID =
  'Si vous avez déjà payé l’acompte, voyez directement avec le salon\u00a0: MyWeli ne détient aucun acompte.';

/// The refusals no second sending can fix, and what the client reads.
///
/// **Neither sentence says the proof was not sent**: an earlier one may
/// already be recorded when the refusal comes, and the booking's page then
/// shows « Voir ma capture ». `no_deposit_due` is absent on purpose: no screen
/// reaches it, so it keeps the block's general sentence.
///
/// A `Map`, not an object: `refused['constructor']` is a function.
const REFUSED_FOR_GOOD: ReadonlyMap<string, string> = new Map([
  [
    DEPOSIT_TIME_PASSED,
    `L’heure du rendez-vous est passée\u00a0: il n’est plus possible d’envoyer un justificatif. ${SEE_THE_SALON_IF_PAID}`,
  ],
  [
    'invalid_state',
    `Ce rendez-vous n’est plus en attente\u00a0: il n’est plus possible d’envoyer un justificatif. ${SEE_THE_SALON_IF_PAID}`,
  ],
]);

/// The codes that close the block, for the test that reads the shared table.
export const DEPOSIT_REFUSED_FOR_GOOD_CODES: readonly string[] = [
  ...REFUSED_FOR_GOOD.keys(),
];

/// The sentence of a refusal for good, or null when [code] is not one: a
/// failure that sending again can fix (no network, an image the storage
/// refused), or a code with no words of its own.
export function depositRefusedForGood(code: string | null | undefined): string | null {
  return (code ? REFUSED_FOR_GOOD.get(code) : undefined) ?? null;
}

/// The instant a booking's page judges « ahead or past » with.
///
/// The device's own — unless the server said this booking's time has come, by
/// refusing a deposit proof for it: then never before that time, whatever the
/// device says. Without it, a device whose clock runs late would offer the
/// form again after each refusal, at the cost of an upload each time.
///
/// A date that cannot be read leaves the device's instant: the rule has
/// nothing to hold on to.
export function instantForBooking(
  appointmentDate: string,
  deviceNow: Date,
  serverSaidPassed: boolean,
): Date {
  if (!serverSaidPassed) return deviceNow;
  const at = Date.parse(appointmentDate);
  return Number.isNaN(at) || deviceNow.getTime() >= at ? deviceNow : new Date(at);
}
