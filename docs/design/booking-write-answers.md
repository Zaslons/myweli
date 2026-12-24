# After « Reporter », the app's booking page loses its salon: what a write answers, and what the app keeps

| | |
|---|---|
| **Status** | **Approved by the owner on 2026-12-24 (« Approve as recommended », the three recommendations of §0) and built in [PR #1013](https://github.com/Zaslons/myweli/pull/1013). Merged on 2026-12-24 at 12:53 UTC (`b8f9f490`), on the owner's « Merge 1013 ».** No server source changes (a test file is added to the server), no deploy. It reaches people with the client app's next build. §12 says where the build differs from §4; §13 what three independent reviews of the build found, and what was corrected; §11 how it was checked. Nothing was seen on a phone. |
| **Owner** | the project owner: the answers of §0, the merge, and the client app's next build |
| **Last updated** | 2026-12-24 |
| **PRD ref / phase** | FR-APPT-004 (« Reporter ») · V1 |
| **BACKLOG item** | B12.17, found on 2026-12-23 by the review of [PR #1011](https://github.com/Zaslons/myweli/pull/1011) |
| **ROADMAP entry** | [2026-12-24-client-move-keeps-salon.md](../roadmap/entries/2026-12-24-client-move-keeps-salon.md) |
| **Skills checked** | myweli-dev-guardrails · myweli-backend-guardrails (read for the server side of §3, and for the contract's sentence) · myweli-web-guardrails (the generated types) · myweli-verification-guardrails |
| **Related** | [salon-state-and-refusals.md](salon-state-and-refusals.md) §5 (Decision C: the salon's facts ride the client's own bookings) · [appointment-detail-complete.md](appointment-detail-complete.md) (the page) · [deposit-proof-late-or-not-due.md](deposit-proof-late-or-not-due.md) §10 and §13 (the same shape for a deposit proof, and the limit it left, settled here) |
| **Read at** | the plan: `main` `ba1b973e` and PR #1011 at `d71a41ac`. The build: `main` `0234ba70`, which holds PR #1011 (`bd257a68`) |
| **Governs** | `mobile/lib/providers/appointment_provider.dart` (`_takeAnswer`, used by `rescheduleAppointment` and `submitDeposit`) · `mobile/lib/models/appointment.dart` (`completedFrom`) · `mobile/test/support/write_answer.dart` · `docs/design/fixtures/appointment-read-facts.json` (the list of facts, shared with the server's test) · `backend/test/appointments/write_answers_test.dart` · `docs/api/openapi.yaml` (one paragraph on three routes) |

**The marks.** **[O]** observed on 2026-12-24: by a test run, or in the code at the place named.
**[I]** inferred from what was observed. **[U]** unverified: §10 says who can check it. Nothing here
was seen on a phone. §2 describes the app **before** this work; its tests are green since the fix.

---

## 0. Questions for the owner, and the answers

**Answered on 2026-12-24: « Approve as recommended », for the three.** Their decision numbers are not given yet. They come after those of the answers of PR #1008 and of PR #1011, which are queued first ([deposit-proof-late-or-not-due.md](deposit-proof-late-or-not-due.md) §0) and are not numbered either; and 423 to 429 are held by an open pull request ([#1014](https://github.com/Zaslons/myweli/pull/1014)).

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
- **A fact the answer says wins.** If a server one day answers the facts too, the app shows them: a
  fact the answer says is never replaced by an older one. *(The approved text began « A whole answer
  wins ». That was said too strongly, §13: the app cannot tell « not said » from « none », so a fact
  the salon removed since the last read stays as held until the next read, whatever a write
  answers.)*
- **An answer that comes after something else gives only what its write changed.** *(Added after
  the first review, §13: not in the plan the owner approved.)* A place that still holds the booking
  it held when the write left takes the answer as above. A place whose booking was replaced
  meanwhile (read again, moved, cancelled) takes only what this write changed: the proof for a
  proof, the time for a move. §10 has what this does not do.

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
`/deposit`, one paragraph: the answer is the stored booking; none of the fields the `Appointment`
schema marks « Consumer-read enrichment » is answered; the duration is the stored one, not filled
in; what the booking stores is answered, the services' lines and the specialist's name kept with
the booking included; a client that shows the salon keeps what it read. The website's generated
types are regenerated in the same PR (CI compares them). *(Reworded after the first review, §13: the
first sentence listed some of the facts and left the others out, and named the services' and the
specialist's names as missing, which the stored booking carries under two other fields.)*

## 6. Data model, security, performance

None of the three changes. No table, no route, no new data shown to anyone, no extra request.

## 7. Tests and guards

Each with the change that turns it red.

| Guard | Red when |
|---|---|
| The six tests of §2.3 (already written, red today) | a move's answer erases a fact the app held: on the page, in the list, in the second « Reporter », in the deposit window |
| The model's function, alone | a fact of the 20 is not kept; a fact the answer says is replaced by the held one; the specialist's name survives a change of specialist |
| The list of facts, on the server (`backend/test/appointments/write_answers_test.dart`), three ways: the real routes called on the test store; the keys the enrichment's source writes; the production store's row, in its source | a client's read gains or loses a field; the move, the cancellation or the proof answers one of the facts, on a path walked there (a proof, the same proof sent again, a booking waiting, a booking accepted); the production store's file writes one's name; the contract's `Appointment` marks another set of fields. **Its head says what none of the three sees**: a fact added under a condition its seeded salon does not meet and written another way than `'name':`; a path of a write not walked; a fact the production store's row would carry without its name written in that file (a stored map spread into the row, a key built from a column's name); the production database itself |
| The double answers as the server does (`write_answer.dart`, `reschedule_answer_test.dart`) | the app's list and the shared one (`docs/design/fixtures/appointment-read-facts.json`) differ. *(Until the first review, a pattern over one source file of the server: §13.)* |
| A write's answer that comes after something else (`late_write_answer_test.dart`) | a proof's or a move's answer takes more than what its write changed over a newer move, cancellation or read, in the list or under the page: the status, the time, the specialist, the services, the prices, the duration, the note, the cancellation window, and for a move the proof (the place is compared whole with what it held, and the answer is another row in each of those: §13.3); or an answer nothing came before is no longer taken whole |
| An answer that says every fact, or the salon's name alone (`appointment_write_answer_test.dart`) | the first is not shown as it came; or naming the salon takes another fact away |
| The proof's answer (question 2), on PR #1011's two tests whose double already answers a bare row | a sending erases a fact, or does not show a time the salon changed meanwhile |
| The doubles of other tests that answer a move or a proof | left as they are. Read on 2026-12-24 **[O]**: none answers the salon's facts. `appointment_provider_test`, `account_scope_stores_test`, `client_screens_late_answers_test`, `book_then_deposit_test` and `deposit_payment_sheet_test` answer a booking of their own or a sample booking, and the sample bookings carry no fact of the salon; the image test of the closed deposit window only refuses |

Each new guard is seen red on committed work. §11 lists the breaks; the commits point to it.

## 8. Rollout

Ships with the client app's next build. No flag, no deploy, no migration, nothing to undo on a
server. To undo: revert the PR.

## 9. Definition of done

- [x] The owner's answers to §0 written here. Their decision numbers are still owed (§0 says why).
- [x] PR #1011 merged into `main` first (`bd257a68`, 2026-12-24); this branch rebased on it, then on `0234ba70`.
- [x] The six tests of §2.3 green, the controls still green; every new guard seen red on committed work (§11).
- [x] `flutter analyze` 0 · format clean · the mobile suite green · the web types regenerated and its checks green · no server source changed, its new test file and the files that read the contract green (§11).
- [x] The contract's paragraph (§5); a French roadmap entry in `docs/roadmap/entries/`; BACKLOG B12.17 and the limit in `deposit-proof-late-or-not-due.md` §10 updated; this spec's status and index row updated.
- [x] Feature branch and PR ([#1013](https://github.com/Zaslons/myweli/pull/1013)); the ten required checks green; merged on the owner's word (« Merge 1013 », 2026-12-24 at 12:53 UTC, `b8f9f490`). The iOS build is not a required check and did not run: §11, « The merge ».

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
  before and after this work. The same holds for a fact the salon **removed**, and it would hold
  even if a server one day answered the facts on a write: the app keeps a fact the answer leaves
  empty, because the booking it parsed no longer says which fields the answer carried (§4.1, §13).
  Should the server's side of §3 be built one day, the app's rule has to change with it.
- **Found by the first review, and corrected (§13):** the first build took a write's answer whole
  whenever it came. A proof's answer that was slow put the booking back where it was before
  something newer: a move or a cancellation its client made meanwhile, or a read. This limit was
  written here as needing the salon to act and the page to be opened again; it needed neither. An
  answer that comes after something else now gives only what its write changed (§4.1).
- **Known limit, unchanged: the app cannot tell which of an answer and a read is the newer.** The
  stored booking carries no stamp for that. Three things follow.
  - **What a write changed is taken even over a newer read [O].** A move leaves; the salon moves
    the booking to another day and accepts it; the page is read again and shows that day; the
    move's answer comes, and the page shows the time the client asked for, still accepted, until
    the next read. Found by the second review; seen again by a throwaway test, deleted after. On
    `main`'s code the same test shows the same time, the status back to « en attente », and no
    salon's name **[O]**: a move's answer is laid whole there whenever it comes.
  - **Two moves, the first one's answer the slow one [O].** When that answer comes, the first
    move's time shows, in the list and under the page, until the next read, while the server holds
    the second's. It needs another request to end while the first move is out (in the test, a
    read of the page): the page withholds « Reporter » while any request is out, and the end of
    any of them gives it back (`isLoading` is one flag for every request). Seen by a throwaway test on this branch and on `main`'s code
    (`0234ba70`), deleted after.
  - **A place replaced by an OLDER read while a write was out takes one thing from the answer**,
    and shows the rest at its next read **[O]** (a test holds it,
    `late_write_answer_test.dart`). For a proof this is what `main` always did (PR #1011: « only the
    proof »). A stamp on the stored booking would settle the three; that is the server's side, and
    outside this plan. BACKLOG B12.18.
- **Found by the second review, and left [I]:** a READ that comes late can undo a write's answer. A
  proof is out; a move fails and the booking is read again behind its message; the proof's answer
  is taken; the read, served before the proof was recorded, comes back and shows no proof, and
  « Envoyer l’acompte » is offered again. The same when the page is opened again while the proof
  leaves. Read in the code by the review, which found it unchanged from `main`; not run by me. Not
  caused by this work. BACKLOG B12.18.
- **Known limit, new for a deposit proof and unchanged for a move [I]:** when the salon gave the
  booking to another specialist since the last read, the row « Spécialiste » goes after a write,
  until the next read (§4.1). Before this work a proof's answer left that row alone, with the name
  it had. A client's own move never changes the specialist: the server writes it only on the
  salon's move (`_moveTo`, `appointment_lifecycle_service.dart`) **[O]** in the code. The stored
  booking carries the name kept with it (`artistNameKept`), which the app does not read; reading it
  would show the new name at once. Not built. BACKLOG B12.18.
- **Found, and left:** the server's word on a booking's time (PR #1011) is brought down by a
  write's answer, never dropped. A move the server accepts says the new time is ahead, so a word
  that still covers it is wrong. **It was written here that no press reaches that case. The first
  review found one, and it is on `main` too [O]** (a throwaway test, on this branch and on `main`'s
  code, deleted after): the app held tomorrow when a proof was refused, and the read behind the
  refusal failed, so the word is kept on tomorrow; a later read brings the day after, which the
  word does not cover, and the page offers « Reporter »; the client moves the booking to this
  evening and the server accepts; the store then says the server called this evening passed, so the
  page withholds « Reporter » and « Envoyer l’acompte » until the app is closed, the account
  changes or the booking shows a later time (a read, or a move made elsewhere). On this branch the
  word has come down to this evening with the move's answer, so any later time is out of it; on
  `main` it stays on tomorrow, and the booking has to go past tomorrow **[O]** (the third review's
  throwaway test, on both). The repair is small (an accepted move forgets a
  word that covers its new time) and belongs to PR #1011's rule, not to this plan: BACKLOG B12.18.
  The word is not dropped on an accepted proof on purpose: the server answers « sent » to a proof
  sent twice even after the booking's time (`deposit_service.dart`), so « accepted » does not
  always mean « ahead ».
- **[O] The sample service already answered as the server does.** `MockAppointmentService` answers a
  move and a proof with its stored booking, and adds the salon's facts on its reads only. So it is
  not changed. The tests that hid the defect used doubles of their own, which answered a whole
  booking.

## 11. How this was checked

- The server's answers: the real route handlers for a read, a move and a cancellation, run against
  the test store by a throwaway test; their fields printed and compared. Deleted after.
- The defect: eleven tests written before any fix (the PR's first commit; the hour's test was made
  to name both hours in the commit that adds this file). Six fail, five pass, on `main` `ba1b973e`.
  The same six fail and the same five pass on PR #1011's head `d71a41ac`, in a separate checkout
  that was then removed.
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
- **Not done:** nothing was seen on a phone. No production read, no test booking, no deploy.

**The corrected build (2026-12-24, after the reviews of §13).** The numbers above are the first
build's. These are the corrected build's, on the two code commits that follow it.

- **The answers that come after something else:** thirteen tests
  (`mobile/test/unit/late_write_answer_test.dart`). Run on the first build's code, ten fail and
  three pass **[O]**: the two controls, and the one that holds what is remembered when the list
  has several bookings, which the first build's « whole » satisfies too.
- **Every guard was seen red on those two commits, one break at a time: 115 breaks, 115 red**,
  each on a named test and none by a compile error **[O]**. The battery was run twice on the code
  as it then stood: 94 breaks before the third review (one redone: its text occurred twice in the
  file, so it had not applied), and all 115 after it. In an earlier run, before the second
  review, one break left every test green (« what the list held is its first booking »: the tests
  only ever held one booking in the list; a test with three was added, and the break is red on
  it) and one did not compile (written again, red).
  - The store's rule (21): an answer taken whole again whenever it comes (the regression: ten
    tests); an answer never taken whole; the two cases the wrong way round; the answer laid as it
    came (the first defect: fifteen tests); the list judged by what the page held, and the page by
    what the list held; the page taking the list's booking; a place that held nothing when the
    write left taken for unchanged; a proof's answer that comes after something else giving
    nothing, or also its status, or also its time; a move's giving nothing, or also its status;
    what is held looked at when the answer comes instead of when the write leaves (the proof, the
    move); what the list held being its first booking, or its last, or never remembered; what the
    page held never remembered; the server's word not brought down; the move not taking its
    answer.
  - A late answer giving one field more than its write changed (17): for a proof, the
    specialist, the services, the total, the deposit, the balance, the cancellation window, the
    duration, the note; for a move, the same eight and the proof. Before the third review these
    left every test green (§13.3).
  - The model (7): an answer that names the salon shown as it came whatever else it leaves out
    (the rule withdrawn, §13); the specialist's name surviving a change of specialist; the held
    duration winning; the duration not kept; a stored field brought back from the booking held
    (the proof, then the note); the check that it is the same booking removed.
  - Each of the 20 facts, not kept, then the held one winning (40).
  - The lists (6): the helper answering a whole booking; the app's list missing a fact; the app
    naming another stored field; the shared list losing a fact, counting the duration as one,
    naming no stored field. The last three are red on the server's test and on the app's.
  - The server (18): a read gaining a fact written with a double-quoted key, or under a condition
    the seeded salon does not meet, or under such a condition on a line that holds an address
    (`//` inside a string), or outside the map; a read losing one; a read no longer filling the
    duration in; the move answering a fact, always or for an accepted booking only; the
    cancellation answering one; the proof answering one, and the same proof sent again; the
    caller's list, then the read of one booking, no longer adding the facts; the production
    store's row naming a fact, single-quoted then double-quoted; and the reading of the source
    itself, broken three ways (cut at `//` inside a string, line comments kept, block comments
    kept).
  - The contract (6): a fact no longer marked; a stored field marked as one; the duration no
    longer called backfilled; and each of the three routes' paragraphs changed in one of its
    claims.
- **The mobile suite:** 7,812 passed, 152 skipped (the images, which are made on Linux), 0 failed;
  `flutter analyze` 0; format clean **[O]**. Run before the third review's corrections, which
  changed assertions in one test file, comments in two others and one comment in the model. After
  them: `flutter analyze` 0 and format clean on the whole app, and the seven test
  files around the change run again, 133 tests passed **[O]**. The PR's checks run the whole suite.
- **The website:** the types generated again from the contract, with no difference from the committed
  file; typecheck 0; lint clean; 254 test files, 4,028 tests passed, 1 skipped **[O]**, on its own
  installed dependencies. Run before the third review's corrections, which change no file of the
  website and not the contract; its one test that reads the app's code was run again after them
  **[O]**. `next build` and the browser tests were not run here; the PR's checks run them.
- **The server:** no source changes. Format clean and `dart analyze` 0 on the whole of it. 33 of its 250
  test files were run, 415 tests passed **[O]**: the 23 that read the contract (the new file among
  them), every file of `test/appointments/`, and the two deposit files. The rest was not run here;
  the PR's checks run it. The app's tests that read the server's source ran with the mobile suite.
  The new file gained one test after that run (the control of its reading): format and analysis
  clean again on the whole of it, and that file's ten tests passed **[O]**.
- **Limits seen, not only reasoned** (§10), by throwaway tests deleted after, each on this branch
  and on `main`'s code `0234ba70` **[O]**: the server's word after an accepted move; two moves; a
  move's late answer over a newer read.
- **Three independent reviews** (§13). The third read the corrections made after the second. What
  was corrected after the third (§13.3: assertions, comments, the reading of the source in the
  server's test, sentences in these documents) was checked by the battery above and was **not**
  read again by a second reader.
- **Not done:** nothing was seen on a phone. No production read, no test booking, no deploy. The
  production database was not read: the production store's row was read in its source.

**The merge (2026-12-24).**

- **Merged at 12:53 UTC as `b8f9f490`**, one squashed commit, on the owner's « Merge 1013 ». The
  tree of `main` after it is the tree of the head that was checked, `ef24294e` **[O]**. No message
  carries an attribution line.
- **The PR's checks on `ef24294e`:** twelve of thirteen green, the ten required ones among them
  **[O]**. The thirteenth, the iOS build, did not run: at each of its two attempts GitHub found no
  macOS machine, and no step began **[O]** (the run's annotation).
- **`main`'s checks on `b8f9f490`:** the ten jobs of CI green, and the production checks green
  **[O]**. The iOS build did not run there either, for the same reason, at its one attempt **[O]**.
  So the iOS build has not been run on this change.
- **Not a deploy.** The merge started the backend's workflow, which built and checked an image and
  deployed nothing: staging is absent (`infra/gcp/staging.state`), and production is deployed only
  on the owner's word **[O]** (the run's own notice). No server source changed.
- **Still true:** nothing was seen on a phone. The fix reaches people with the client app's next
  build.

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
7. **The contract's paragraph is on the `200` answer** of the three routes. The website's generated
   types change by those three comments.
8. **An answer that comes after something else gives only what its write changed** (§4.1, §13).
   This is the one rule of the build that the approved plan did not hold. It was added because
   answer 2, built as approved, undid a newer move or cancellation when a proof's answer was slow.
9. **One list of the facts is shared with the server's tests**, and the server gains a test file
   (§7). §1 said « no server change »: no server source changes, and nothing is deployed.

## 13. What three independent reviews found, and what was corrected

Each review was run on 2026-12-24 by a reader with a checkout of its own, told to refute the build
and to try it with throwaway tests. Each finding was checked in the code before anything changed.

### 13.1 The first review, of the first build (§11, « The build »)

One regression of that build, and seven things said too strongly.

1. **A regression of the first build: a proof's answer that came late undid what was newer.** Answer
   2 replaced « only the proof » by the whole stored booking. A whole booking is the booking as it
   was when the server wrote it. With a proof's answer still out, the client moved the booking, and
   the page went back to the old time when that answer came; she cancelled it, and it went back to
   « en attente », on its page and in the list. `main` did not do that. Reproduced by a throwaway
   test. **Corrected:** a write remembers what the list and the page held when it left; a place
   whose booking was replaced meanwhile takes only what the write changed (§4.1).
2. **The guard on the list of facts saw one way of writing a key, in one file**, under three
   comments that said it kept the app's list equal to the server's. **Corrected:** one shared list
   (`docs/design/fixtures/appointment-read-facts.json`), held to the server by a test that calls the
   real routes, and to the app's doubles by the app's test (§7).
3. **« A whole answer wins » was false for a fact the salon had removed**: built as « said, or else
   held », it keeps the held fact where a whole answer has none. Reproduced by a throwaway test.
   **The sentence is corrected, not the code** (§4.1, §10). A rule was first built for it (« an
   answer that names the salon is shown as it came ») and then withdrawn: 13.2, point 3.
4. **§10 said that no press reaches a wrong word on a booking's time. One does**, and it is on
   `main` too. The sentence is corrected, with the case. The behaviour is left: it is PR #1011's
   rule, outside this plan (BACKLOG B12.18).
5. **The contract's sentence was inexact.** It listed some of the facts, and named the services' and
   the specialist's names as missing, which the stored booking carries under `serviceLines` and
   `artistNameKept`. **Corrected** (§5), and the server's test holds the contract's marks to the
   shared list.
6. **§10 called the limit on the row « Spécialiste » unchanged. It is new for a proof.** Corrected
   there.
7. **Documents.** The PR's description was a placeholder and listed no double; §11 cited a commit
   that a rebase had replaced; `deposit-proof-late-or-not-due.md` said « the one limit » where §10
   has several; the roadmap entry repeated the wrong conditions of point 1. Corrected.
8. **The check that a write's answer is for the same booking cannot be reached** from the API or the
   sample service, and in a debug build it would leave the page loading. Left as it is: §12,
   point 6.

It also confirmed, by reading or by running: none of the 21 fields is missing from the function; no
stored field is brought back from the booking held; the account's and the sending's guards hold;
the website, the Pro app and the sample service are not concerned; six tests fail and five pass on
`main`; two of the 58 breaks, run again, were red; the seven points of §12 match the change.

### 13.2 The second review, of the corrections

No regression against `main` in a flow the app reaches. Three of the corrections said more than
they did, and one was a poor trade.

1. **The server's test missed a fact added under a condition** its seeded salon does not meet, which
   the pattern it replaced did see; it walked one path of each write; and it runs on the test store,
   not on the production store's row. **Corrected:** the pattern is kept beside the routes, more
   paths are walked (the same proof sent again, a booking the salon accepted), the production
   store's row is read in its source, and the test's head says what none of the three sees (§7).
2. **A late move still sets its time over a newer read**, as on `main`, and the test said to cover
   it gave the read the same time as the move. The stored booking carries no stamp that tells
   which of an answer and a read is the newer, so the app cannot do better alone. **The limit is
   written** (§10), the comments and the commit no longer say « does not undo », and the test now
   reads an older time.
3. **« An answer that names the salon is shown as it came » was a poor trade.** A server that one
   day added the salon's name and only some of its facts to a write would have had every other
   fact removed from the page: the defect this work fixes. **Withdrawn:** the model's code is the
   first build's again (« said, or else held »), which takes no fact away but the specialist's
   name when the specialist changed (§4.1). What it cannot do
   is written in §4.1 and §10. A test holds that naming the salon takes nothing away.
4. **A place replaced by an older read while a write was out takes one thing from the answer**, and
   shows the rest at its next read. Deliberate, and what `main` did for a proof. Written in §10.
5. **A read that comes late can undo a write's answer** (a proof just recorded shows as not sent,
   and « Envoyer l’acompte » is offered again). On `main` already, by the review's reading of the
   code; not caused or changed by this work. BACKLOG B12.18.
6. **The server's test asked the clock twice for one slot**: a run across midnight UTC could fail.
   Corrected: each slot is computed once.
7. **Comments, a commit message and three assertions said more than the code.** Corrected; the two
   commits were written again before they were pushed.

It also confirmed: every write into the list and under the page was read, and none puts an old
booking back, so « still holds the very booking » does mean nothing was assigned since; an account
change drops the answer; what a client's move and a proof change on the server is the one field the
app takes for each; today's server and the sample service never name the salon on a write; sixteen
breaks of its own were red.

### 13.3 The third review, of the corrections made after the second

No regression against `main` found, and no guard that cannot fire. Eight findings, all low: two
gaps in guards, and sentences that said more than the code or the tests.

1. **The tests of a late answer told only the status and the time apart.** A late answer that
   also gave back an old specialist, an old price or an old note left them green (the review
   tried it: eight fields for a proof, nine for a move). **Corrected:** in those tests a late
   answer is now another row in every field its write does not change, and each place it must not
   replace is compared whole with what it held, the one field apart. The seventeen breaks are in
   §11.
2. **The check on the production store's row reads names written in one file.** A stored map
   spread into the row, or a key built from a column's name, would carry a fact past it. No such
   thing exists today. **Written** at the head of the server's test and in §7, as something none
   of its three ways sees.
3. **The reading of the server's source cut a line at `//` even inside a string**, so a key
   written after an address on the same line was not seen. **Corrected:** the reading knows a
   quoted string, a test of its own holds that, and its head says what it still does not know (a
   string over several lines; `/*` inside a string) and that it can call a key what is not one.
4. **§10 gave `main`'s way out of the « server's word » case for this branch's.** Corrected there,
   with both.
5. **« Never takes a fact away » left out the specialist's name**, which goes when the specialist
   changed. Corrected in the model's comment and in 13.2.
6. **Whether a move's late answer over a newer read was seen on `main` was told two ways.** It is
   now seen there by a throwaway test of the review's and one of mine, and §10 and §11 say so.
7. **A commit said two tests were added to the model's file; one was**, and one renamed.
   Corrected in the commit, written again before it was pushed.
8. **Smaller ones:** the head of the model's test named the wrong test as the one that goes red;
   BACKLOG B12.18 said « all in the booking store » where one item is the model's and one remedy
   the server's; « no regression against `main` » had lost « in a flow the app reaches » in two
   places; §7 said the commit lists the breaks, which §11 does; §10 and the BACKLOG named
   differently what gives « Reporter » back while a move is out. Corrected.

It also confirmed, by running or reading: the counts of §11 and §12; that nothing of the
withdrawn rule is left and that the model's code is the first build's, comments apart; that every
assignment to the list and to the page's booking makes a new object, so « still holds the very
booking » means nothing was assigned since; that a client's move writes the time and its end on
the server and nothing else, and a proof the proof alone; that the same proof sent again is
really walked by the server's test (it fails with that branch removed); that nothing in the
server's test depends on the day it runs; that the contract's tests read the `200` answer of each
of the three routes.

What was corrected after it was checked by the breaks of §11, and was not read again by a second
reader.
