# After « Reporter », the app's booking page loses its salon: what a write answers, and what the app keeps

| | |
|---|---|
| **Status** | **Approved by the owner on 2026-12-24 (« Approve as recommended », the three recommendations of §0) and built in [PR #1013](https://github.com/Zaslons/myweli/pull/1013). Not merged.** No server change, no deploy. It reaches people with the client app's next build. §12 says where the build differs from §4; §11 how it was checked. Nothing was seen on a phone. |
| **Owner** | the project owner: the answers of §0, the merge, and the client app's next build |
| **Last updated** | 2026-12-24 |
| **PRD ref / phase** | FR-APPT-004 (« Reporter ») · V1 |
| **BACKLOG item** | B12.17, found on 2026-12-23 by the review of [PR #1011](https://github.com/Zaslons/myweli/pull/1011) |
| **ROADMAP entry** | [2026-12-24-client-move-keeps-salon.md](../roadmap/entries/2026-12-24-client-move-keeps-salon.md) |
| **Skills checked** | myweli-dev-guardrails · myweli-backend-guardrails (read for the server side of §3, and for the contract's sentence) · myweli-web-guardrails (the generated types) · myweli-verification-guardrails |
| **Related** | [salon-state-and-refusals.md](salon-state-and-refusals.md) §5 (Decision C: the salon's facts ride the client's own bookings) · [appointment-detail-complete.md](appointment-detail-complete.md) (the page) · [deposit-proof-late-or-not-due.md](deposit-proof-late-or-not-due.md) §10 and §13 (the same shape for a deposit proof, and the limit it left, settled here) |
| **Read at** | the plan: `main` `ba1b973e` and PR #1011 at `d71a41ac`. The build: `main` `0234ba70`, which holds PR #1011 (`bd257a68`) |
| **Governs** | `mobile/lib/providers/appointment_provider.dart` (`_takeAnswer`, used by `rescheduleAppointment` and `submitDeposit`) · `mobile/lib/models/appointment.dart` (`completedFrom`) · `mobile/test/support/write_answer.dart` · `docs/api/openapi.yaml` (one sentence on three routes) |

**The marks.** **[O]** observed on 2026-12-24: by a test run, or in the code at the place named.
**[I]** inferred from what was observed. **[U]** unverified: §10 says who can check it. Nothing here
was seen on a phone. §2 describes the app **before** this work; its tests are green since the fix.

---

## 0. Questions for the owner, and the answers

**Answered on 2026-12-24: « Approve as recommended », for the three.** Their decision numbers come
with the next records PR.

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

   **Answer: the app.**

2. **The deposit proof follows the same rule, in the same PR.** PR #1011 takes only the proof from
   the server's answer to a sending. So a time the salon changed between the last read and the
   sending shows only at the next read (its §10). With the rule of §4.1 the time and the status come
   from that answer too. *Recommended: yes.* One rule for both writes. Two rules in one file for the
   same shape is how the third one gets written.

   **Answer: yes.**

3. **What is left alone.** A cancellation (the app already keeps its booking and changes the status
   only), the answer to a new booking (the list is read again on the next screen, §2.2), the
   website, the Pro app, and the server. *Recommended: leave them.* One sentence is added to the
   contract, so that it says what a write answers (§5).

   **Answer: leave them.**

---

## 1. Goal & scope

After a client moves a booking, its page and its card show the same salon as before, at the new
time, without being opened again.

**In scope:** the client app's store, for a move and for a deposit proof; the tests' doubles, which
must answer as the server does; one sentence in the contract.

**Out of scope:** any server change (unless question 1 is answered « the server »); the website; the
Pro app; the answer to a new booking; reading the booking again after a write (§3, third row).

## 2. What happened before this work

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

Each line is a test that failed on `main` `ba1b973e`, and on PR #1011's head `d71a41ac` **[O]**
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

- [x] The owner's answers to §0 written here. Their decision numbers come with the next records PR.
- [x] PR #1011 merged into `main` first (`bd257a68`, 2026-12-24); this branch rebased on it, then on `0234ba70`.
- [x] The six tests of §2.3 green, the controls still green; every new guard seen red on committed work (§11).
- [x] `flutter analyze` 0 · format clean · the mobile suite green · the web types regenerated and its checks green · the backend untouched (§11).
- [x] The contract's sentence (§5); a French roadmap entry in `docs/roadmap/entries/`; BACKLOG B12.17 and the limit in `deposit-proof-late-or-not-due.md` §10 updated; this spec's status and index row updated.
- [ ] Feature branch and PR ([#1013](https://github.com/Zaslons/myweli/pull/1013)); CI green; merged on the owner's word.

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
- **Known limit, new for a deposit proof [I]:** a write's answer that arrives after a newer read lays
  its time and its status over that read, until the next read. It needs three things together: the
  proof's answer is slow to come back, the salon acts on the booking meanwhile (accepts it, moves
  it), and the page is opened again before that answer arrives. For a move this was already so. For
  a proof it comes with answer 2: before, only the proof was taken. Reasoned from the code, not
  tried. One guard is possible and is not built, because the plan promised no extra request: read
  the booking again when another read or write settled it while the answer was out.
- **Known limit, unchanged [I]:** when the salon gave the booking to another specialist since the
  last read, the row « Spécialiste » goes after a write, until the next read (§4.1). A client's own
  move never changes the specialist: the server writes it only on the salon's move (`_moveTo`,
  `appointment_lifecycle_service.dart`) **[O]** in the code.
- **Found, and left [I]:** the server's word on a booking's time (PR #1011) is brought down by a
  write's answer, never dropped. A move the server accepts says the new time is ahead, so a word
  that still covered it would be wrong. No press reaches that case: while the word covers the time
  its page holds, the page withholds « Reporter » and « Envoyer l’acompte ». Reasoned from the code,
  not tried. The word is not dropped on an accepted proof on purpose: the server answers « sent » to
  a proof sent twice even after the booking's time (`deposit_service.dart`), so « accepted » does
  not always mean « ahead ».
- **[O] The sample service already answered as the server does.** `MockAppointmentService` answers a
  move and a proof with its stored booking, and adds the salon's facts on its reads only. So it is
  not changed. The tests that hid the defect used doubles of their own, which answered a whole
  booking.

## 11. How this was checked

- The server's answers: the real route handlers for a read, a move and a cancellation, run against
  the test store by a throwaway test; their fields printed and compared. Deleted after.
- The defect: eleven tests written before any fix (commit `d4bfdb93`; the hour's test was made to
  name both hours in the commit that adds this file). Six fail, five pass, on `main` `ba1b973e`. The same six fail and the same five pass on PR #1011's head `d71a41ac`, in a
  separate checkout that was then removed.
- The other routes and the other clients: read in the code at the places named in §2.
- Not done: no phone, no production read, no test booking, no deploy.

**The build (2026-12-24, on `main` `0234ba70`).**

- **The six tests of §2.3 are green**, with their two controls, on the fix **[O]**.
- **The mobile suite:** 7,798 passed, 152 skipped (the images, which are made on Linux), 0 failed;
  `flutter analyze` 0; format clean **[O]**. Run on the fix's commit, before the contract's
  sentence and before the rebase on `0234ba70`, which brought documents only.
- **The website:** the types generated again from the contract (three comment lines change, nothing
  else); typecheck 0; lint clean; 254 test files, 4,028 tests passed, 1 skipped **[O]**, on its own
  installed dependencies. `next build` and the browser tests were not run here; the PR's checks run
  them.
- **The server:** not changed. Its 22 test files that read the contract were run after the
  contract's sentence: 223 tests passed **[O]**. The rest of its suite was not run. The app's tests
  that read the server's source ran with the mobile suite.
- **Every new guard was seen red, on committed work, one break at a time: 58 breaks, 58 red**, each
  on a named test and none by a compile error **[O]**. The list is in the fix's commit message.
  - Each of the 20 facts, not kept from the booking held (20 breaks).
  - Each of the 20 facts, the held one winning over the answer's (20).
  - The specialist's name surviving a change of specialist; the held duration winning; the duration
    not kept; a stored field brought back from the booking held (the proof, then the note); the
    check that it is the same booking removed (6).
  - The store: the answer laid as it came in both places (the defect itself: the six tests, and
    four of the proof's); under the page alone; in the list alone; the page's booking completed from
    the list's, and the list's from the page's; the server's word not brought down; the proof's
    answer giving the proof only; the move not taking its answer (8).
  - The doubles: the helper answering a whole booking; its list missing a fact; the server's own
    list gaining a fact, and losing one (4).
- **The images:** no screen changes, and no image test sends a proof that succeeds or moves a
  booking **[O]** (`test/golden/` read). They are made on Linux by the PR's checks.
- **Not done:** nothing was seen on a phone. No production read, no test booking, no deploy. No
  independent review of this build was run.

## 12. Where the build differs from §4, and what it adds

1. **One function in the store takes a write's answer, for the move and for the proof**
   (`_takeAnswer`). §4.2 named the two methods; they now share the rule instead of each holding it.
2. **The server's word on a booking's time is brought down by a move's answer too**, not only by a
   proof's (§4.2 named the proof). It is the same line of the shared function. It never makes a time
   read « past » that did not before (§10).
3. **One of PR #1011's tests changed.** §4.2 said its tests stay green. One of them pinned the rule
   that answer 2 replaces: « only the proof is taken », told by another total in the answer. It now
   pins the new rule: the total is the answer's, and the salon's facts are kept. What it guarded is
   still guarded. Its other tests are unchanged and green.
4. **The double of PR #1011's page test answers through the shared helper.** It built its bare
   booking by hand, and left out the note, the specialist and the duration, which the stored row
   carries. Under the new rule those would be taken as empty, which no server answers.
5. **Three tests are added for the proof:** a time the salon changed since the last read shows at
   once, from the answer alone (one read, the page's opening); the list's booking and the page's are
   each completed from what that place held; the server's word comes down on a write's answer. The
   last one asks the store directly: the page withholds its buttons in that case (§10).
6. **The function refuses another booking** than the one held, by an assertion. It runs in tests and
   in debug builds, not in a store build.
7. **The contract's sentence is on the `200` answer** of the three routes. The website's generated
   types change by those three comments.
