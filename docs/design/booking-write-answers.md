# After « Reporter », the app's booking page loses its salon: what a write answers, and what the app keeps

| | |
|---|---|
| **Status** | **Draft, waiting for the owner's answers (§0). Nothing is built.** The defect is proved by tests that fail today (§2.3). The build also waits for [PR #1011](https://github.com/Zaslons/myweli/pull/1011), which changes the same file and is not merged. |
| **Owner** | the project owner: the answers of §0, the merge, and the client app's next build |
| **Last updated** | 2026-12-24 |
| **PRD ref / phase** | FR-APPT-004 (« Reporter ») · V1 |
| **BACKLOG item** | B12.17, found on 2026-12-23 by the review of [PR #1011](https://github.com/Zaslons/myweli/pull/1011). Its line is in that PR, not yet on `main`. |
| **ROADMAP entry** | written with the build (§9) |
| **Skills checked** | myweli-dev-guardrails · myweli-backend-guardrails (read for the server side of §3) · myweli-verification-guardrails |
| **Related** | [salon-state-and-refusals.md](salon-state-and-refusals.md) §5 (Decision C: the salon's facts ride the client's own bookings) · [appointment-detail-complete.md](appointment-detail-complete.md) (the page) · `deposit-proof-late-or-not-due.md` §10 and §13 (in PR #1011: the same shape for a deposit proof, and the limit it left) |
| **Read at** | `main` `ba1b973e`; PR #1011 at `d71a41ac` |
| **Governs (once built)** | `mobile/lib/providers/appointment_provider.dart` (`rescheduleAppointment`, `submitDeposit`) · `mobile/lib/models/appointment.dart` · `mobile/test/support/write_answer.dart` · `docs/api/openapi.yaml` (one sentence on three routes) |

**The marks.** **[O]** observed on 2026-12-24: by a test run, or in the code at the place named.
**[I]** inferred from what was observed. **[U]** unverified: §10 says who can check it. Nothing here
was seen on a phone.

---

## 0. Questions for the owner

1. **Where the fix goes.** Two sides can fix it (§3 has what each costs).
   - **The app** keeps the salon's facts it already holds and takes from the answer what the answer
     says. No server change, no production deploy. It reaches people with the client app's next
     build.
   - **The server** adds the salon's facts to what it answers a client's move, cancellation and
     deposit proof. It needs a production deploy, and repairs every installed build on that day.

   *Recommended: the app.* The server does what its contract says: every one of these fields is
   marked « Consumer-read enrichment » there. The website and the Pro app already treat a write's
   answer correctly (§2.2); the client app's store is the one that does not. Fixed in the app, the
   page is right whatever server it talks to, a rolled-back one included. And nothing changes on a
   server that serves a live salon. The server's side stays possible later; the app's fix does not
   get in its way (§4.1).

2. **The deposit proof follows the same rule, in the same PR.** PR #1011 takes only the proof from
   the server's answer to a sending. So a time the salon changed between the last read and the
   sending shows only at the next read (its §10). With the rule of §4.1 the time and the status come
   from that answer too. *Recommended: yes.* One rule for both writes. Two rules in one file for the
   same shape is how the third one gets written.

3. **What is left alone.** A cancellation (the app already keeps its booking and changes the status
   only), the answer to a new booking (the list is read again on the next screen, §2.2), the
   website, the Pro app, and the server. *Recommended: leave them.* One sentence is added to the
   contract, so that it says what a write answers (§5).

---

## 1. Goal & scope

After a client moves a booking, its page and its card show the same salon as before, at the new
time, without being opened again.

**In scope:** the client app's store, for a move and for a deposit proof; the tests' doubles, which
must answer as the server does; one sentence in the contract.

**Out of scope:** any server change (unless question 1 is answered « the server »); the website; the
Pro app; the answer to a new booking; reading the booking again after a write (§3, third row).

## 2. What happens today

### 2.1 What the server answers

Only the two read routes add the salon's facts (`withProviderFacts`,
`backend/lib/src/appointments/appointment_enrichment.dart`). Every write answers the stored row.

| Route | Answers | Place |
|---|---|---|
| `GET /appointments`, `GET /appointments/{id}` (client) | the row **and** the salon's facts | `routes/appointments/index.dart`, `[id]/index.dart` **[O]** |
| `POST /appointments/{id}/reschedule` | the stored row | `[id]/reschedule.dart:100` **[O]** |
| `POST /appointments/{id}/cancel` | the stored row | `[id]/cancel.dart:45` **[O]** |
| `POST /appointments/{id}/deposit` | the stored row | `[id]/deposit.dart:62` **[O]** |
| `POST /appointments` (a new booking) | the stored row | `index.dart:214` **[O]** |
| `accept`, `reject`, `arrive`, `complete`, `no-show` (the salon's) | the stored row, without the client's facts a salon's read adds | `[id]/*.dart` **[O]** |

Run on the real route handlers, with the test store, by a probe that was then deleted: a read
answers 30 fields, a move or a cancellation 9. The 21 others are the enrichment's **[O]**. One of
the 21 is the duration, which a booking made by a client also stores; so 20 are lost, not 21.
The production store answers the same shape: an update returns the row of the `appointments` table
alone, with no join on the salon (`UPDATE … RETURNING *`,
`backend/lib/src/db/postgres_appointment_repository.dart`) **[O]** in the code. Production itself
was not read.

### 2.2 What each client does with a write's answer

| Client | Move | Cancellation | Deposit proof | New booking |
|---|---|---|---|---|
| **Client app** | **lays the answer over the booking in the list and under the page** (`appointment_provider.dart:379-386`) **[O]** | ignores the answer; changes the status of the booking it holds **[O]** | on `main`: lays it over the list's booking. In PR #1011: takes only the proof **[O]** | adds the answer to the list; the next screen, « Mes rendez-vous », reads the list again (`/bookings` is built anew, `my_bookings_screen.dart:63`) **[O]** |
| **Website** | reads the booking again (`AppointmentDetailClient.tsx:174`) **[O]** | reads again (`:188`) **[O]** | reads again (PR #1011) **[O]** | goes to another page |
| **Pro app** | ignores the answer's body (each of its calls answers yes or no, `pro_service_interface.dart`) and changes the booking it holds; the journal then reads the day again quietly **[O]** | (the salon's own actions: the same) | | |

So one place is wrong: the client app's move. It has been since 2026-08-04 (#309), when the page
began to read the salon's facts from the booking instead of fetching the salon **[I]**, from the
history of the two files.

### 2.3 What the client sees after « Reporter »

Each line is a test that fails on `main` `ba1b973e`, and on PR #1011's head `d71a41ac` **[O]**
(`mobile/test/unit/reschedule_answer_test.dart`, `mobile/test/widget/appointment_detail_after_move_test.dart`;
the second one presses « Reporter », picks a time and confirms, on the real page).

- The page names « Salon ». The address, « Itinéraire », « Appeler », « WhatsApp », the section
  « Prestations » and the row « Spécialiste » are gone.
- The new hour is on Abidjan's clock. For a salon in Lagos, moved to 17:30, the page says
  « 16:30 – 19:30 ».
- A second « Reporter » offers 365 days. The salon's own window was 30.
- For a deposit still to send, « Envoyer l’acompte » opens with no number to pay to, under « Ce
  salon n’a pas encore configuré de compte pour l’acompte. Contactez-le directement. ». That
  sentence is false, and the two buttons it sends the client to are gone from the page.
- The booking's card in « Mes rendez-vous » holds the same bare booking (20 facts lost, as under
  the page).

The page stays so until it is opened again, and the card until the list is read again **[I]**,
from the two places that read (`loadAppointmentById`, `loadAppointments`). « Voir le salon » and
« Reporter » stay on the page **[O]**: a booking with no salon status reads as a live salon's.

Two controls pass: the page before any move, and the same move answered with a whole booking. So
the tests fail on the answer's shape and on nothing else **[O]**.

## 3. The two sides, and what each costs

| | **The app keeps what it holds** *(recommended)* | **The server answers a whole booking** |
|---|---|---|
| Files | the store, the model, tests | three route files (the client's side of move, cancel, proof), the contract, server tests; in the app, the doubles |
| Contract | one sentence (§5) | the three answers are described as a read's; the website's types are generated again |
| Production deploy | none | one, on the owner's word, with its review |
| When people get it | the client app's next build. Builds already installed keep the defect | the day of the deploy, every installed build |
| On a server rolled back | no effect | the defect comes back |
| The salon's facts after a write | as old as the last read, as they were before the write | as new as the write |
| The limit left by PR #1011 | settled (question 2) | settled only if the app takes the whole answer to a proof again, which gives back PR #1011's first defect on a server without the change |
| Server work per write | none | one more read of the salon |
| Website | unchanged | unchanged; it could later stop reading again |

**A third way, set aside:** the app reads the booking again after a move, as the website does. It
costs one more request on each move, and the page still needs something right to show while that
request is out, or when it fails. That something is the first column. It can be added on top later.

**Both sides at once** is possible and not needed now: the first column is right alone.

## 4. After (the recommended side)

### 4.1 The rule

> A write's answer is taken for what it says. A fact of the salon it does not say stays as the app
> holds it.

- **From the answer:** everything the stored row carries: the time, the status, the proof, the
  specialist's id, the prices, the duration when it has one.
- **Kept from the booking held:** each of the 20 facts of §2.1 that the answer leaves empty.
- **One exception:** the specialist's name is kept only while the specialist's id is the same. If
  the salon gave the booking to someone else meanwhile, the row « Spécialiste » goes until the next
  read. No name is better than the wrong one.
- **Each place keeps its own.** The page's booking and the list's booking are each completed from
  what that place held.
- **A whole answer wins.** If a server one day answers the facts too, the app shows them: a fact
  the answer says is never replaced by an older one.

### 4.2 Where

- `Appointment`: one function that completes a write's answer from the booking held. Pure, tested
  alone.
- `AppointmentProvider.rescheduleAppointment`: uses it for the list and for the page.
- `AppointmentProvider.submitDeposit` (question 2): uses it in place of « only the proof ». PR
  #1011's rule on the server's word about a booking's time (`_serverShows`) is applied to the
  booking the page then holds; its tests stay green.
- Nothing else. No screen changes: the page already shows whatever its booking carries.

### 4.3 States and edges

- **Nothing held for that booking** (neither in the list nor under a page): nothing to complete,
  nothing shown; as today.
- **The account changed while the move was out:** the answer is dropped, as today.
- **The move failed or nobody answered:** unchanged. The booking is read again behind the message.
- **No new sentence, no new screen, no new state.** Loading, error and success are the page's own.

## 5. Contract

No shape changes. `docs/api/openapi.yaml`: on `POST /appointments/{id}/reschedule`, `/cancel` and
`/deposit`, one sentence: the answer is the stored booking, **without** the consumer-read
enrichment; a client that shows the salon keeps what it read. The website's generated types are
regenerated in the same PR (CI compares them).

## 6. Data model, security, performance

None of the three changes. No table, no route, no new data shown to anyone, no extra request.

## 7. Tests and guards

Each with the change that turns it red.

| Guard | Red when |
|---|---|
| The six tests of §2.3 (already written, red today) | a move's answer erases a fact the app held: on the page, in the list, in the second « Reporter », in the deposit window |
| The model's function, alone | a fact of the 20 is not kept; a fact the answer says is replaced by the held one; the specialist's name survives a change of specialist |
| The double answers as the server does (`write_answer.dart`, already written) | the server's enrichment gains or loses a field and the double's list does not follow (it reads `appointment_enrichment.dart`) |
| The proof's answer (question 2), on PR #1011's two tests whose double already answers a bare row | a sending erases a fact, or does not show a time the salon changed meanwhile |
| The existing doubles that answer a move with a whole booking, in tests of other things | left as they are, and listed in the PR |

Each new guard is seen red on committed work, and the commit says which.

## 8. Rollout

Ships with the client app's next build. No flag, no deploy, no migration, nothing to undo on a
server. To undo: revert the PR.

## 9. Definition of done

- [ ] The owner's answers to §0 written here, with their decision numbers when the records PR gives them.
- [ ] PR #1011 merged into `main` first; this branch rebased on it.
- [ ] The six tests of §2.3 green, the controls still green; every new guard seen red on committed work.
- [ ] `flutter analyze` 0 · format clean · the mobile suite green · the web types regenerated and its checks green · the backend untouched.
- [ ] The contract's sentence (§5); a French roadmap entry in `docs/roadmap/entries/`; BACKLOG B12.17 and the limit in `deposit-proof-late-or-not-due.md` §10 updated; this spec's status and index row updated.
- [ ] Feature branch and PR; CI green; merged on the owner's word.

## 10. Unverified, and found on the way

- **[U]** Nothing was seen on a phone. The owner, or anyone with the client app and a booking to
  move, can see it in a minute: move a booking, and read its page without leaving it.
- **[U]** Which builds are on people's phones. The BACKLOG says the client app has no store build
  yet, and PR #1011's spec names TestFlight build 978. App Store Connect is not readable from here.
- **[I]** That every client build since 2026-08-04 has the defect: from the history of the two
  files, not from running an old build.
- **Found, and left:** the answer to a new booking is the stored row too, and the app adds it to its
  list as it comes. No defect was found there: the next screen reads the list again. If that read
  fails, the list shows its error, not the bare booking **[O]** in the code, not tried.
- **Known limit, unchanged by this:** the salon's facts on a page are as old as its last read. A
  salon that changes its deposit number while a client has the page open is seen at the next read,
  before and after this work.

## 11. How this was checked

- The server's answers: the real route handlers for a read, a move and a cancellation, run against
  the test store by a throwaway test; their fields printed and compared. Deleted after.
- The defect: eleven tests written before any fix (commit `d4bfdb93`; the hour's test was made to
  name both hours in the commit that adds this file). Six fail, five pass, on `main` `ba1b973e`. The same six fail and the same five pass on PR #1011's head `d71a41ac`, in a
  separate checkout that was then removed.
- The other routes and the other clients: read in the code at the places named in §2.
- Not done: no phone, no production read, no test booking, no deploy.
