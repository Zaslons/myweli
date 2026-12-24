# A deposit proof the server should refuse: after the booking's time, or where no deposit is due

| | |
|---|---|
| **Status** | **Approved on 2026-12-23 (« Approve as recommended », §0) and built in the same PR, [PR #1011](https://github.com/Zaslons/myweli/pull/1011). Not merged; the server is not deployed.** §13 says where the build differs from §3, §14 how it was checked. |
| **Owner** | the project owner: the answers of §0, the merge, the production deploy |
| **Last updated** | 2026-12-23 |
| **PRD ref / phase** | FR-PAY-001 to FR-PAY-005 (the deposit, no custody) · V1 |
| **BACKLOG item** | B12.15, found on 2026-12-23 by the review of [PR #1008](https://github.com/Zaslons/myweli/pull/1008) |
| **ROADMAP entry** | [2026-12-23-deposit-proof-late-or-not-due.md](../roadmap/entries/2026-12-23-deposit-proof-late-or-not-due.md) |
| **Skills checked** | myweli-backend-guardrails · myweli-dev-guardrails · myweli-web-guardrails · myweli-verification-guardrails |
| **Related** | [consumer-deposit.md](consumer-deposit.md) (the deposit, no custody) · [appointment-detail-complete.md](appointment-detail-complete.md) §2.7 and §6 (decision 197: the two screens stop offering the proof at the booking's time, and the server holds no such rule) · [client-book-then-deposit.md](client-book-then-deposit.md) (decision 416: the window that takes the proof) · [booking-notices-true-sentences.md](booking-notices-true-sentences.md) §14 (where this was left open) |
| **Read at** | `main` `539c3558` |
| **Governs** | The words, for all three: `docs/design/fixtures/deposit-refusals.json`. Server: `backend/lib/src/deposit_service.dart` (`submit`) · `backend/routes/appointments/[id]/deposit.dart` · `docs/api/openapi.yaml` (`POST /appointments/{id}/deposit`). App: `mobile/lib/core/utils/deposit_refusal.dart` · `mobile/lib/widgets/booking/deposit_payment_sheet.dart` · `mobile/lib/providers/appointment_provider.dart` (`submitDeposit`) · `mobile/lib/services/api/api_appointment_service.dart` · `mobile/lib/services/mock/mock_appointment_service.dart` · `mobile/lib/screens/booking/booking_confirmation_screen.dart` · `mobile/lib/screens/appointments/appointment_detail_screen.dart`. Website: `web/lib/booking/deposit-refusal.ts` · `web/components/booking/DepositProof.tsx` · `web/lib/booking/deposit.ts` · `web/components/account/AppointmentDetailClient.tsx`. Shared: `docs/design/fixtures/deposit-refusals.json` (new) |

**The marks.** **[O]** observed on 2026-12-23 in the code at `539c3558`, at the place named. **[I]** inferred
from what was observed. **[U]** unverified: §10 says who can check it. Nothing here was seen on a
phone. §14 says what the tests saw, a browser's included.

**Size.** The backlog wrote « S ». The server's part is small. The two screens need more than a new
sentence (§3.3), so the whole is a medium piece of work.

---

## 0. Questions for the owner

**All five answered on 2026-12-23: « Approve as recommended ».** Each answer is the recommendation written
under its question. Their decision numbers are given by the next records PR, after those of the five
answers of [PR #1008](https://github.com/Zaslons/myweli/pull/1008), which wait for the same PR.

1. **The rule.** The server refuses a deposit proof once the booking's time has come, and on a booking
   that asks for no deposit. *Recommended: yes.* It is the rule the app and the website already follow
   when they decide whether to offer the proof (decision 197). Today only the two screens hold it; the
   server takes the proof anyway (§2). Exactly at the booking's time counts as past, as on both screens.
   No extra minutes after the time: one rule in the three places.

2. **What the client reads when a proof is refused for the time.** The window (app) and the block
   (website) stop offering the payment and the sending, and say:

   > « L’heure du rendez-vous est passée : il n’est plus possible d’envoyer un justificatif. Si vous
   > avez déjà payé l’acompte, voyez directement avec le salon : MyWeli ne détient aucun acompte. »

   *Recommended: these words.* The end of the second sentence is the sentence already approved for the
   booking's page (« Voyez directement avec le salon : MyWeli ne détient aucun acompte. »). « Si vous
   avez déjà payé » because MyWeli does not know whether money moved.

3. **The same for a booking that is no longer waiting.** This refusal exists today: the salon accepted
   or refused, or the booking was cancelled, while the window was open. The app then says « Cette
   action n’est plus possible. » and keeps « Payer avec Wave » and « Envoyer l’acompte » on screen, on
   a booking that may be cancelled **[O]**. The website says « L’envoi a échoué. Vérifiez l’image et
   réessayez. », which blames the image **[O]**. *Recommended: the same closed state, in the same PR,
   with:*

   > « Ce rendez-vous n’est plus en attente : il n’est plus possible d’envoyer un justificatif. Si vous
   > avez déjà payé l’acompte, voyez directement avec le salon : MyWeli ne détient aucun acompte. »

   « N’est plus en attente » is all the server knows at that moment: it does not say who answered.
   The booking is read again, and its page then says which.

   **Neither sentence says « votre justificatif n’a pas été envoyé ».** An earlier proof may already be
   recorded when the refusal comes (§3.1), so that would sometimes be false. The booking's page shows
   « Voir ma capture » when one is.

4. **A proof sent inside the booking request itself.** The contract still allows it. No screen of ours
   sends one since decision 416 **[O]**. On that road the server stores a proof even at a salon that
   asks for no deposit **[O]**. *Recommended: leave it out of this PR and write it in the backlog as
   its own step (retire the field).* Refusing there would refuse the whole booking, which is worse
   than the defect.

5. **Nothing already stored is changed.** A proof attached late stays where it is: it is the client's
   own evidence, and the salon or a dispute can still read it. No notice is rewritten: a notice does
   not record when its proof was sent. *Recommended: no correction of stored data.* How many such
   proofs exist is not known from the repo (§10).

---

## 1. Goal & scope

**Goal.** The server holds the rule its two screens already follow. A client whose proof is refused
for good reads the true reason and is no longer offered a payment that leads nowhere.

**In scope**

- `DepositService.submit`: two new refusals (§3.1).
- The route's answer and the contract (§3.2).
- The app's window and the website's block: one closed state, two sentences, and what the page under
  does once the window has closed (§3.3).
- The app's sample service, which must refuse the same cases.
- The lines of four older specs that this makes false (§3.4).

**Out of scope**

- The proof sent inside a booking request (question 4).
- What a salon or a client may do once a booking's time has passed. The server has no time rule for a
  salon's acceptance or refusal, nor for a client's cancellation **[O]**
  (`pro_appointment_service.dart:40-54`, `appointment_lifecycle_service.dart:223-240`). Not read: what
  each screen offers then.
- The texts of the notices (decision 421, live since 2026-12-23).
- What each screen says after a proof is sent (kept by [client-book-then-deposit.md](client-book-then-deposit.md)).
- Any stored data (question 5).

---

## 2. What happens today

| Who | What it checks before a proof | Place |
|---|---|---|
| The server | the booking exists, it is the caller's, it is `pending`, the image is the caller's and not too large. **Not the time. Not the deposit due.** **[O]** | `backend/lib/src/deposit_service.dart:56-71` |
| The app | a deposit is due, the booking is `pending`, no proof yet, and its time is ahead **by the phone's clock** **[O]** | `mobile/lib/core/utils/deposit_state.dart:47-68` |
| The website, on a booking's page | the same, and that the salon did not enter the booking itself **[O]** | `web/lib/account/appointments.ts:116-126` |
| The website, on the page shown right after a booking | only that a deposit is due **[O]** | `web/components/booking/BookingFlow.tsx:508-518` |

**How a late proof reaches the server.** A window or a tab left open past the booking's time; a phone
whose clock runs late; or a direct call. **[I]**

**How a proof reaches a booking with no deposit.** Only a direct call **[I]**. The app opens its window
after a booking only when the booking made asks for a deposit (`booking_confirmation_screen.dart:239-241`),
and from a booking's page only where the deposit row offers it (`appointment_detail_screen.dart:684`).
Neither screen draws that row without a deposit **[O]**.

**What follows when the server takes such a proof [O].** The route sends the client « Justificatif
envoyé » with « Le salon confirmera après vérification. » and tells the salon « Justificatif
d’acompte reçu » (`backend/routes/appointments/[id]/deposit.dart:47-61`). For a visit whose time has
passed, the booking's own page says the opposite a moment later: « Acompte — non confirmé ». With no
deposit due, the notice would read « … d’acompte de 0 FCFA » **[I]** (`booking_notifier.dart:198`).

**What each screen does with a refusal today [O].**

- The app: the code `invalid_state` gives « Cette action n’est plus possible. »
  (`api_appointment_service.dart:347-348`). The window does not change: the payment, the capture and
  « Envoyer l’acompte » stay (`deposit_payment_sheet.dart:206-232`). Only the words reach the window:
  the app keeps no code for a failed sending (`appointment_provider.dart:225-256`).
- The website: every refusal gives « L’envoi a échoué. Vérifiez l’image et réessayez. ». The code
  the server sent comes back (`deposit.ts:74-76`) and is not read (`DepositProof.tsx:55-66`).
- After the window, the app knows two endings: sent, or not sent
  (`booking_confirmation_screen.dart:345-349`, `appointment_detail_screen.dart:218`).

---

## 3. After

### 3.1 The server's rule

`submit` checks in this order. New lines in bold.

| # | Check | Answer |
|---|---|---|
| 1 | the booking does not exist | `404 not_found` |
| 2 | it is not the caller's | `403 forbidden` |
| 3 | it is not `pending`, or its date cannot be read | `409 invalid_state` |
| **4** | **it asks for no deposit** (`depositAmount` zero or less) | **`409 no_deposit_due`** |
| 5 | the image is not under the caller's own prefix | `400 invalid_input` |
| 6 | this same image is already recorded (a lost answer, sent again) | `200`, and nobody is told twice |
| **7** | **the booking's time has come** (the server's present is at or after `appointmentDate`) | **`409 appointment_passed`** |
| 8 | the size check, then the recording | as today |

- **Someone else's booking is refused first** (line 2), so the new answers tell a stranger nothing.
- **A lost answer stays above the time rule** (line 6 before line 7). A proof recorded before the time,
  whose answer never arrived, was sent. Answering « too late » to its second sending would be false.
- **Line 6 only helps when the same image comes back.** The app sends the same image again after a
  failure. The website uploads a new one at each sending (`DepositProof.tsx:50`), and so does the app
  after « Retirer ». In those cases, and when the salon answers between a lost answer and its second
  sending (line 3 sits above line 6, on purpose: `deposit_service.dart:88-90`), a refusal can arrive
  while an earlier proof is recorded. This is why the sentences of §0 claim nothing about it.
- **The clock is the server's.** Both values are instants, so there is no time-zone question. The
  service takes its clock as a parameter, as `BookingService` does
  (`backend/lib/src/appointments/booking_service.dart:80`), so a test chooses the instant.
- **A date that cannot be read** refuses with `invalid_state`. Production cannot hold one: the column
  is a date with time, never empty **[O]** (`migrations.dart:75`).
- **Two answers change for a direct call on a booking with no deposit**, because line 4 sits above
  lines 5 and 6: a malformed image name goes from `400` to `409`, and a second sending of a recorded
  image from `200` to `409`. No screen makes either call.
- **Nothing is stored on a refusal.** Lines 4 and 7 sit before the size check, which is where an image
  leaves the waiting area. A refused image stays there and is removed with the rest of that area, as
  for a refusal by status today **[O]** (`deposit_service.dart:105-114`; the storage rule itself: §10).
- **Nobody is notified on a refusal**: the route notifies only on success **[O]**.

### 3.2 The route and the contract

- `deposit.dart` answers `409` for the two new codes.
- `docs/api/openapi.yaml`, `POST /appointments/{id}/deposit`: the `409` lists the three codes, and the
  description states the two rules. No change of shape.
- `web/lib/api/schema.ts` is generated again from it.

### 3.3 What the client sees

**Where.** The app's window « Envoyer l’acompte » and the website's deposit block. Each opens in two
places: right after a booking, and on a booking's page.

**The closed state.** It appears when the server answers `appointment_passed` or `invalid_state`.

- **In the app's window:** the title « Envoyer l’acompte », « Fermer » at the top, the sentence of
  question 2 or 3 in the error style (read out by a screen reader), and a text button « Fermer »
  under it. **Nothing else**: no amount, no payment, no number, no capture, no « Envoyer l’acompte »,
  no « Plus tard », and none of the window's other lines (« Créneau réservé. Il reste l’acompte à
  régler au salon. » would be false on a cancelled booking).
- **On the website:** the same sentence in place of the whole block, with the focus moved to it, as
  the block already does after a sending (`DepositProof.tsx:72-82`).
- **No « Réessayer ».** Sending again can never succeed, and the design system keeps a retry for a
  failure that retrying can fix ([SYSTEM.md](SYSTEM.md) §12).
- **Every other failure keeps today's behaviour**: no network, an image too large, storage not
  answering. The window stays as it is and the client can send again.
- **`no_deposit_due` has no words of its own.** No screen reaches it (§2), so it falls to each
  screen's general sentence.

**What the build needs for it.**

- **The code must reach the window.** The app's provider carries the server's code for a failed
  sending, and clears the one left by an earlier action. The sample service answers with codes too.
- **A third ending for the app's window**: sent, not sent, or **closed for good**. Then the page under
  reads the booking again and says nothing more.
  - Right after a booking, a window closed without a proof is followed today by « Réservation
    envoyée. Envoyez l’acompte depuis votre rendez-vous. » (`booking_confirmation_screen.dart:48-49`)
    **[O]**. After the closed state that would be false. The client has just read why.
  - On a booking's page, nothing reads the booking again today when the window closes without a proof.
- **The window closed by hand while the capture is still leaving.** The app waits for the sending
  under the page (`booking_confirmation_screen.dart:345-349`). If it is then refused for good, no
  window is left to say so: the page says the sentence of question 2 or 3 itself, in place of
  « Envoyez l’acompte depuis votre rendez-vous. ».
- **On the website's booking page, the page keeps the sentence.** Reading the booking again takes the
  block off the page (`AppointmentDetailClient.tsx:95-96`, `:191`), and it comes back only where a
  proof can still be sent (`:462`). So the page holds the refusal and shows it where the block stood.
- **The server's word outlasts the device's clock.** After `appointment_passed`, the app and the
  website treat that booking's time as past until the app is closed or the page is left, whatever the
  device says. Its row then reads « Aucun justificatif envoyé », or « Acompte — non confirmé » with
  « Voir ma capture » when a proof is recorded, and offers no sending. Without this, a phone whose
  clock runs late would offer the button again after each refusal, at the cost of an upload each time.
- **No check by the phone's clock before sending.** The server is the only judge: a phone whose clock
  runs early would close a window that could still send.

**Cases.**

| Case | What happens |
|---|---|
| The time comes while the window is open | Nothing moves on screen. At « Envoyer l’acompte » the server refuses and the closed state shows. No timer is added. |
| The client paid one minute before the time and sends one minute after | The closed state. The proof is not stored, so the salon will not see it in MyWeli Pro. The second sentence says where to turn. This is the cost of the rule, and it is already the app's rule. |
| The phone's clock runs late | The button is still offered after the time. One tap gives the closed state, and the row offers nothing after it. |
| The phone's clock runs early | The button goes before the time, as today. Not changed. |
| The answer was lost and the app sends the same image again after the time | Answered as sent (line 6). |
| The answer was lost and a new image is sent after the time | The closed state. The booking's page shows « Voir ma capture » for the first one. |
| The salon answered while the window was open | The closed state, with the sentence of question 3. |
| The window was closed by hand, then the sending is refused for good | The page under says the sentence. |
| An older build of the app (TestFlight 978) | It does not know the new code: it shows its general sentence and keeps its window **[I]** (`api_errors.dart:91-94`). The client app has never been released on the App Store **[O]** (App Store Connect, read 2026-12-23). Google Play: not read here. |
| The website's page shown right after a booking, left open | Its own lines above the block (« … va confirmer votre rendez-vous. ») stay as they are. They were written when the booking was made; the block's sentence is the newer one. Left as is. |

**One table for the words.** `docs/design/fixtures/deposit-refusals.json` holds each code and its
sentence. The app's tests and the website's tests read it, so the two cannot drift. A server test
reads it too: every code in the table must be one `submit` answers.

**Accessibility.** The sentence is a live region in the app (`InlineFeedback`) and takes the focus on
the website. Targets of 48 px. At 200 % text the closed state is shorter than the window it replaces.

### 3.4 What older specs say, and must stop saying once this is built

- [appointment-detail-complete.md](appointment-detail-complete.md) §2.7 and §6: « The server does not
  refuse a proof on a past pending booking ». True today, false after the deploy.
- [client-book-then-deposit.md](client-book-then-deposit.md) §2 (« After the sheet »), §8 and §12.2:
  three endings of the window. There will be four.
- [consumer-deposit.md](consumer-deposit.md) §3: `pending` as the only rule of the route.
- [booking-notices-true-sentences.md](booking-notices-true-sentences.md) §14: the open point closes.
- `docs/BACKEND.md` §7, threat T16 (the deposit routes): the two rules join its mitigations.

---

## 4. Data model

None. No migration, so the guard that asks the next migration to repeat the correction of the notices
is not triggered by this work.

## 5. Security & privacy

- **Authorization is unchanged**, and comes first: `forbidden` before either new answer.
- **What the new codes reveal**: to the booking's own client, that its time has passed or that it asks
  for no deposit. Both are in the booking they can already read.
- **The server is the authority**: its own clock, and the `depositAmount` stored on the booking. No
  value of the request is used for either rule.
- Nothing new is stored or written to a log. No new route and no new trust boundary.

## 6. Performance

Two comparisons on a row the service has already read.

## 7. Tests and guards

**Server, the service, with a chosen clock**

- one minute before the time: taken. Exactly at the time: refused. One minute after: refused.
- deposit zero: refused.
- someone else's late booking: `forbidden`. A cancelled late booking: `invalid_state`.
- a lost answer, the same image sent again after the time: `200`, marked as a second sending.
- on each new refusal: storage untouched, the booking unchanged.

**Server, the route**: `409` and its code for each; neither the client nor the salon is notified.
**Contract test**: the three codes are listed.

**The app**

- words for `appointment_passed`; the provider carries the code, and clears an older one.
- the window's closed state on each of the two codes: the sentence, « Fermer », and nothing that pays
  or sends. The window unchanged on a network failure.
- after the closed state: the booking is read again, « Envoyez l’acompte depuis votre rendez-vous. »
  is not said, and the row offers no sending even with the phone's clock set before the time.
- closed by hand, then refused for good: the page says the sentence.
- the sample service refuses alike.
- a picture of the closed state at normal size and at 200 % text, made on Linux.

**The website**: the block's closed state on each of the two codes; the other refusals keep today's
words; on a booking's page the sentence is still there once the booking has been read again, and no
form comes back.

**Both**: the words come from the shared table.

**Each guard is seen red** by breaking what it protects, on committed work, and the list goes in the
commit message. The two that matter most, and the change that must turn each red:

| Guard | Turns red when |
|---|---|
| exactly at the time is refused | the comparison becomes « after » instead of « at or after » |
| a lost answer after the time is `200` | the time rule is moved above the check of a second sending |

**Three existing server tests date their bookings in June 2030 and give no clock [O]**
(`deposit_test.dart:62`, `deposit_claim_test.dart:226`, `storage_unavailable_status_test.dart:113`).
With the rule they would turn red on that day. They take a clock, or a date counted from the present.

## 8. Rollout

1. One PR: the server, the contract, the app, the website, the tests. Merged on the owner's word.
   The website deploys with the merge: its closed state for a booking no longer waiting is live at
   once. The two new codes are not sent until step 2.
2. A production deploy of the server, on the owner's word, then the environment's approval. No
   migration runs. From then on the rule holds for every client, older builds included.
3. The app's part ships with the next build of the client app.

**Going back.** The previous revision takes late proofs again. Nothing to undo in the data.

**What can be read after the deploy.** The image production serves, and that it holds the two codes.
The rule itself cannot be seen on production without a real booking whose time has passed, and none
will be made for it.

## 9. Definition of done

- [ ] The five answers of §0 are recorded.
- [ ] Server: the two refusals, in the order of §3.1; format and analysis clean; the suite green.
- [ ] Contract and generated types updated in the same PR.
- [ ] App: the closed state, the third ending, the words, the sample service; analysis clean; the
      suite green; the pictures looked at.
- [ ] Website: the closed state, the words, the sentence kept on the booking's page; lint, types and
      build clean; the tests green.
- [ ] The shared table is read by the three suites.
- [ ] Every new guard seen red; the list in the commit message.
- [ ] §3.4's five places edited.
- [ ] A roadmap entry for the build.

## 10. Unverified, and found on the way

- **[U]** Nothing was seen on a phone. The website's closed state was seen in a real browser by a
  test, against a test server (§14): not by a person, and not on the deployed site.
- **[U]** How many proofs in production were attached after their booking's time, or on a booking
  with no deposit: a count in the database, the owner's call.
- **[U]** The storage rule that empties the waiting area: it lives in the storage console. The code
  only says it exists (`deposit_service.dart:105-108`).
- **[I]** That no screen can reach `no_deposit_due`: read from the places of §2, not tried.
- **Found, shown by a test, then fixed in the build (§13, point 3):** after a proof was sent from a
  booking's page, the app's row kept « Acompte à envoyer ». A sending updated the list of bookings
  and not the booking that page reads. A test written before any change failed on it
  (`selectedAppointment.depositScreenshotUrl`: expected the proof, got nothing). The client app's
  TestFlight build 978 has the defect; the next build has the fix.
- **Found by the review of the build, then fixed (§13, point 3):** the server answers a proof with
  the stored row, without the salon's facts that a read of the booking adds
  (`routes/appointments/[id]/deposit.dart`, against `routes/appointments/[id]/index.dart`). The first
  build laid that answer over the booking the page reads. On the real server the page would have
  named « Salon », lost its address, « Appeler » and « Itinéraire », and taken a stopped salon for a
  live one. No test saw it: the doubles answered a whole booking. The two that test what a sending
  leaves on a page now answer as the server does (the booking page's and the provider's). The three
  others still answer a whole booking, in tests of other things. Read in the code and shown by
  tests; not seen on a phone.
- **Found, and left for the backlog (B12.17):** « Reporter » has the same shape, and is older than
  this work. The server answers a move with the stored row
  (`routes/appointments/[id]/reschedule.dart`), and the app lays it over the booking its page reads
  (`AppointmentProvider.rescheduleAppointment`). After a move the page should name « Salon », lose
  its address, « Appeler », « Itinéraire », its services' names and its cover, and show the hour on
  Abidjan's clock whatever the salon's. For a booking whose deposit is still to send, the deposit
  window should open with no number to pay to. « Voir le salon » and « Reporter » stay. Read in the
  code; not tried on a phone. The website reads the booking again after a move and is not concerned.
- **Known limit, with the same cause:** only the proof is taken from the server's answer to a
  sending (§13, point 3). If the salon moved the booking between the last read and the sending, the
  page keeps the time it held until the booking is read again. The first build took the whole answer
  and showed the new time, at the cost of the salon's facts. What settles B12.17 settles this.
- **Known limit:** the app's word on the time is kept with the time the app held, not with the time
  the server refused: the refusal does not carry it (§13, point 9). Three things together leave a
  booking « past » at a time the server never refused: the app held a later time than the server,
  the read behind the message failed, and the salon moved the booking again before any read
  succeeded. It lasts until the salon moves the booking later, or the app is closed. Closing it for
  good needs the server to send the booking's time with its refusal.
- **Known limit:** the sentence said under a page, after a window closed by hand, stays six seconds,
  the design system's time for an error ([SYSTEM.md](SYSTEM.md) §15). It is about thirty words. The
  page under it shows what is true for as long as it is open. It is said by a bar on the screen the
  client is on by then: under a window or a question open on that screen the bar is not seen, and it
  takes the place of a bar already showing there. That is how every message said after a wait works
  in the app (`AppSnackBar`).
- **Found, and left:** the proof inside a booking request (question 4); the server's lack of any time
  rule for a salon's acceptance or refusal and for a client's cancellation (§1).

## 11. Open questions

None. The five of §0 were answered on 2026-12-23.

## 12. How this was checked

Each claim was read in the code at `539c3558`. An independent reading of this text against the code
then found no blocker and ten points, each confirmed in the code and taken up above: the two sentences
no longer say that a proof was not sent; the code's road to the window, the third ending, the page
that keeps the sentence and the device's clock are written in §3.3; two changed answers and the
unreadable date in §3.1; two more specs in §3.4; one more test and two citations.

## 13. Where the build differs from §3

1. **The whole page takes the server's word on the time, not the deposit row alone.** §3.3 named the
   row. A booking's page asks one instant for everything it judges by the time, in the app and on the
   website. After `appointment_passed` that instant is never before the booking's time
   (`instantForBooking`), so the status chip, its sentence, « Reporter » and the calendar links follow
   the row. « Annuler le rendez-vous » stays: both pages offer it on any open booking, whatever the
   time, and that rule is not changed here. Its question asks the same instant: on a phone that runs
   late it would otherwise promise the deposit back « car vous annulez avant l'heure du rendez-vous »
   under a page that says the time has passed.
2. **The app's window waits for the sending itself.** `showDepositSheet` no longer takes `onAsked`.
   It keeps the sending it started and answers only once that sending has ended, with one of four
   endings (`DepositEnd`): sent · not sent · closed for good, the window said why · refused for good
   after the window was closed, the page says why. Before, only the page shown after a booking waited.
   The booking's page gets the wait too: a window closed by hand whose proof then arrives is now
   followed by « Acompte envoyé. En attente de confirmation du salon. », where nothing was said.
3. **A sending updates the booking its page reads, with the proof and nothing else.** The defect of
   §10, shown by a test first: the provider updated its list and not the selected booking. Only the
   proof is taken from the server's answer, on the page's booking and on the list's: that answer is
   the stored row, without the salon's facts (§10). The list's booking was replaced whole before this
   work, and lost them the same way. One limit follows, written in §10: a time the salon changed
   meanwhile shows at the next read.
4. **The provider reads the booking again after every refused sending**, not only a refusal for good,
   and says nothing while it does: the road a failed cancellation or a failed move already takes. A
   read that fails changes nothing. So the page does not have to ask.
5. **What the page says after a refusal the client did not read in the window** is the sentence of
   question 2 or 3 alone, in the error style. After a booking it takes the place of « Réservation
   envoyée. Envoyez l'acompte depuis votre rendez-vous. ». On a booking's page nothing was said
   before.
6. **On the website's booking page no form comes back after a refusal for good**, whatever the
   booking read again says. The page keeps the refusal with the booking's id until it is left. The
   app keeps no such memory for `invalid_state`: its page shows the booking as it was read again,
   and the server answers that code for a booking that is no longer waiting (and for one whose date
   cannot be read, which the database cannot hold: §3.1). One case differs:
   when the booking cannot be read again, the app's page keeps the booking it had, with its button.
   Each press then costs an upload and ends on the same sentence, until a read succeeds.
7. **`no_deposit_due` reads differently on the two screens**, as §3.3 allowed: the app's general
   sentence, and the website's « L'envoi a échoué. Vérifiez l'image et réessayez. », which names the
   image. Left as is: no screen reaches that code.
8. **Four pictures of the closed window, not two**: each of the two sentences at normal size and at
   200 % text, on a phone 360 wide and 780 tall.
9. **The app keeps the server's word on the time with the time it was refused for.** §3.3 kept it for
   the booking. A salon can move a booking that still waits for its answer; moved to a later time,
   that booking is ahead again, with its deposit to send and its move, and the server said nothing of
   the new time. The word holds for the time it was refused for and for any earlier one. The time
   kept is the one the app held when it was refused. That time can be out of date, and later than
   the one the server refused: each later read of the booking for its page that shows an earlier
   time brings the word down to it, and no read brings it up. The list's read does not bring it
   down: it leaves the open page's booking as it was, and the word brought down under that page
   would give its button back on the time just refused. One limit stays, written in §10.
   **The website does not do this.** It keeps its refusal
   with the booking's id, for the open page only. Should that page read the booking again at a later
   time (after a cancellation, or « Réessayer » after a read that failed), it still shows the booking
   past, under the sentence, until the page is opened again.
10. **The booking page's « Envoyer l'acompte » is busy while a sending for that booking is out**,
    and while another action of the page is, like « Reporter » and « Annuler le rendez-vous » beside
    it. A window closed by hand leaves its sending out; a second window could open over what the
    first one came to. The app counts the sendings out for each booking (`depositLeaving`). The
    page's general busy flag is not enough: whichever action ends first gives it back, and a page
    opened again over a capture still leaving offered its button. What the sending came to is said
    wherever the client is by then, the page left or not, and never to another account. It is said
    by a bar, with the limits of §10.
11. **On the website the sentence takes the focus once per refusal.** The page is rebuilt by each of
    its own reloads, after a move or a cancellation. The sentence stays, and does not take the
    focus a second time. Where the focus goes after those reloads is the page's older behaviour,
    which this work does not change.
