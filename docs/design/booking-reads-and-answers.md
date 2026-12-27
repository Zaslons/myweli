# The client app's booking store: when a read and a write's answer cross (B12.18)

| | |
|---|---|
| **Status** | **Approved on 2026-12-24 and built in [PR #1018](https://github.com/Zaslons/myweli/pull/1018). Merged on 2026-12-25 at 07:50 UTC (`96b4d757`), on the owner's « Merge 1018 ».** The owner answered §0: « A: app reads again », « Narrow », « Yes, both » (decisions 450 to 452). No server code changes, no deploy. It reaches people with the client app's next build. Nothing was seen on a phone. |
| **Owner** | the project owner: the client app's next build |
| **Last updated** | 2026-12-25 (the merge, and the decision numbers) |
| **PRD ref / phase** | FR-APPT-004 (« Reporter ») · FR-PAY-001 to FR-PAY-005 (the deposit, no custody) · V1 |
| **BACKLOG item** | B12.18, found on 2026-12-24 by the reviews of [PR #1013](https://github.com/Zaslons/myweli/pull/1013) |
| **ROADMAP entry** | [2026-12-24-client-booking-reads-and-answers.md](../roadmap/entries/2026-12-24-client-booking-reads-and-answers.md) |
| **Skills checked** | myweli-dev-guardrails · myweli-verification-guardrails (the backend one was not needed: nothing under `backend/` changes) |
| **Related** | [booking-write-answers.md](booking-write-answers.md) §10 and §13 (where the five were found) · [deposit-proof-late-or-not-due.md](deposit-proof-late-or-not-due.md) §3.3 (the server's word on a booking's time) · [network-time-limits.md](network-time-limits.md) §4.2 (the read behind a failed save) |
| **Read at** | `main` `b8f9f490`, which holds PR #1013 |
| **Governs** | `mobile/lib/providers/appointment_provider.dart` · `mobile/lib/models/appointment.dart` · `mobile/lib/screens/appointments/appointment_detail_screen.dart` (its three buttons' busy state) · `mobile/test/unit/booking_reads_and_answers_test.dart` · `mobile/test/unit/booking_reads_two_bookings_test.dart` |

**The marks.** **[O]** observed on 2026-12-24, by a test run or in the code at the place named.
**[I]** inferred. **[U]** unverified. Nothing here was seen on a phone.

---

## 0. The owner's answers (2026-12-24)

**Answers 1 to 3 are decisions 450 to 452**, in this order ([BACKLOG.md](../BACKLOG.md) §2). The
numbers were given on 2026-12-25, with the records of the merge.

1. **How the app ends on what the server holds (items 3 and 5): « A: app reads again ».**
   - **A (chosen). The app reads the booking again after every write the server accepted** (a move, a
     deposit proof, a cancellation): behind the page, saying nothing, as it already did after a
     refused one and as the website does after each write. The answer still shows at once; the read
     that follows is served after everything that crossed, so the page ends on what the server
     holds. One more small request per such action. No server change, no deploy.
   - B (not chosen). The server stamps each stored booking, and the app compares stamps. A new
     column, both stores, the contract, a production deploy with its review. It does not settle
     item 5.
   - C (not chosen). Only the page's buttons stay busy while a move is out. Items 3 and 5 would
     have stayed as limits.

2. **The specialist's name kept with the booking (item 4): « Narrow ».** The kept name stands in
   for the live one only in a write's answer that says the specialist changed, until the next read
   brings the live name. Not chosen, « wide »: the kept name wherever the live name is missing, on
   a read too.

3. **Items 1 and 2, as §3 says: « Yes, both ».**

---

## 1. Goal & scope

Once every request has come back, the booking's page and its card show what the server holds; and a
booking the server just accepted to move is never read as passed.

**In scope:** the client app's store, its `Appointment` model (one field), the busy state of three
buttons on the booking's page, tests.

**Out of scope:** the server; the website and the Pro app (the website reads again after each
write; the Pro app ignores a write's answer, booking-write-answers.md §2.2); the answer to a new
booking; a write the server refused or that nobody answered (the app already read again behind
it); two READS that come back out of order with no write between them (not one of the five;
unchanged).

## 2. What was seen

`mobile/test/unit/booking_reads_and_answers_test.dart`, commit `4b715619`, run on `main`
`b8f9f490`: **ten tests fail, each on its named line, and three controls pass [O]**. Its double is
one small server: it holds a booking as JSON, records each write, answers a write with the stored
row (the list of `docs/design/fixtures/appointment-read-facts.json` removed) and a read with the
row and the facts. Each request is served at the line the test says and answered when the test
says.

| # | What the client sees | Why, in the code | Tests |
|---|---|---|---|
| 1 | A booking she just moved, and the server accepted, reads as passed: « Reporter » and « Envoyer l’acompte » are withheld until the app is closed. Needs a proof refused on an out-of-date time, a failed read behind it, a later read of a later time, then her move to an earlier one | The word « its time has come » is kept with the time the app held (`_timePassedByServer`). A move's answer brings it DOWN to the new time (`_serverShows`), never drops it | 1 red |
| 2 | A proof just recorded shows as not sent and « Envoyer l’acompte » is offered again; a booking just cancelled is « en attente » again with « Annuler le rendez-vous »; a booking just moved is back at its old time. Until the next read | A read served BEFORE the write was recorded and answered AFTER its answer is laid as it comes. `loadAppointmentById` and `loadAppointments` check nothing; the quiet read checks `_bookingTurn`, which moves when a write leaves, not when it is answered | 5 red: the page opened again (proof, cancellation, move), the quiet read behind a failed move, the list |
| 3 | (a) Her move's answer comes after a read that showed the salon's newer time: the page and the card show the time she asked for; the server holds the salon's. (b) Two moves, the first answered last: the first one's time shows; the server holds the second's | The stored booking carries no stamp: no `updated_at`, no revision **[O]** (`postgres_appointment_repository.dart`). A write's answer gives what it changed whenever it comes (`_takeAnswer`). And `isLoading` is one flag for every request: the end of any other request gives « Reporter » back while a move is out | 2 red |
| 4 | The salon gave the booking to someone else since the last read: after a write the row « Spécialiste » is gone | The answer carries `artistNameKept`, written with the specialist's id (`_moveTo`). `Appointment` does not read it, and `completedFrom` drops the old name | 1 red |
| 5 | The salon removed its WhatsApp number: after her move « WhatsApp » is still on the page | A write answers no fact of the salon, and the app keeps each fact the answer does not say | 1 red |

**Item 2 was read in the code only; it is now seen, and it is wider than the BACKLOG said:** the
same late read undoes a cancellation and a move, and the list's read does it too **[O]**.

**How narrow each is [I].** Each of 2 and 3 needs two requests to cross: one served first and
answered last. Item 1 needs four steps in a row. Items 4 and 5 need the salon to act between the
client's last read and her write. None was seen on a phone, and none is known to have happened.

## 3. What was built

Five rules, all in the app.

1. **The read behind an accepted write** (items 3 and 5). After a move, a deposit proof or a
   cancellation the server accepted, the store reads the booking again behind its page, saying
   nothing (`_accepted`, then `_readAgainQuietly`, which a refused write already used). The answer
   shows at once and stays if that read fails. Asked once the answer is taken, the read is served
   after the write was recorded: it brings the time the salon gave the booking while a move was
   out and the second of two moves, and it no longer brings a fact the salon removed.
2. **A read that crossed an accepted write is laid with that write's own change put back on it**
   (item 2). The store keeps, by booking, what each accepted write changed (`_answersTakenFor`): a
   move its time, a proof its proof, a cancellation its status. A read notes how many there are
   when it leaves. When it comes back and the count has moved for a booking, the read and the
   write's answer crossed, and nothing says which of the two is the newer. For that booking:
   - *the read is laid as it always was, with the change of each write accepted since it left put
     back on it, in order* (`_withAnswersSince`). If the read was the older of the two, her write
     is not undone. If it was the newer, it holds that change already, and everything else it
     brings shows at once. The page's read and the list's do the same; the list's other bookings
     are laid as they came;
   - *then the booking is read again*, behind the page, by a request asked once that read is back
     and once the read behind the write is back (`_readAgainAfter`). It brings what neither could
     say: a change someone else made to the same thing after her write, which her own change had
     just covered (§10, limit 3).

   Nothing depends on what the store held, nothing is asked in a loop, and no failure is made
   here. It is what `_takeAnswer` already did since PR #1013 when the two come the other way
   round, the read first and the answer after it: the read, with the write's own change on it.

   Three rules sit beside it, on the reads asked behind the page (« quiet reads »):
   - *a quiet read is dropped when a write about its booking, or a newer quiet read of it, left
     since* (`_turns`, kept by booking): a quiet read follows whatever left, and is the one to lay;
   - *a quiet read stays off the booking's page when that page was asked for since it left*
     (`_pageAsks`): the page's own read is the one to lay there. It still lays the booking's card,
     which a page's read never does;
   - *a quiet read is laid in a place where no read was laid since it left* (`_listLaid`,
     `_pageLaid`): what is there was already there when it left, and it is newer than that.
     *Where a read was laid since, nothing says which of the two was served last.* The quiet
     read that follows an ACCEPTED write, which `main` does not ask, is then left out of that
     place: it never makes a place older than it would have been without it. The quiet read
     behind a write that FAILED, which `main` asks too, is then laid as `main` laid it: only when
     nothing else has left since (`_storeTurn`, the one turn the whole store had on `main`: a
     read of any page, any write, the read behind a failed write).
3. **An accepted move forgets the server's word** « this booking's time has come » when the word
   covers the new time (item 1). The server accepts a client's move only to a time still ahead
   (`slot_service.dart`, the earliest start) **[O]**, so the word is wrong there. A word on an
   earlier time than the new one is kept: the server did say that time had come.

   The word is kept with the time the app HELD at the refusal, which can be later than the one
   the server refused; a read that shows an earlier time brings it down to that time. *It
   follows a read as the server answered it*: a read of the page that crossed her accepted move
   is laid with her move's time put back on it (rule 2), and the word is brought down from the
   read as it came, as on `main`.
4. **A write is out for its booking until it is back** (item 3 b). `writeLeaving(id)` is true from
   the press to the answer for a move, a cancellation and a proof. The booking's page keeps
   « Reporter », « Annuler le rendez-vous » and « Envoyer l’acompte » busy on it, whatever other
   request ended.
5. **The specialist's name kept with the booking** (item 4, narrow). `Appointment` reads
   `artistNameKept`. `completedFrom` uses it for one thing: a write's answer that says another
   specialist than the booking held. No screen reads it: a read shows the live name, as before, and
   no row where there is none.

**No new sentence, screen or state.** What a client can notice: the page may change once more a
moment after a write, when the salon changed something meanwhile; and the three buttons stay busy
a little longer in the rare case two requests are out.

### 3.1 Where the build differs from the approved plan

The plan said « the page's read and the list's read are asked again, twice at most ». **The build
asks neither again.** It lays the read with her own change put back on it, and reads that one
booking again. What the plan asked for is kept: an older read no longer undoes a write's answer.

One sentence of the plan was too strong: « the read that follows is served after everything that
crossed ». It is served after the WRITE. A read asked before it can still be served after it, and
come back first or last. Rule 2 and the third quiet-read rule are what deal with that.

Rule 2 changed four times, each time because an independent review refuted the build before it
(§9).

- **First build: reads asked again; one count and one turn for the whole store.** Two regressions
  against `main`, neither visible to a test with one booking. A proof accepted for one booking
  made the page of ANOTHER throw away a read that had come back whole, and say « Chargement
  impossible » when the second ask failed. And the read behind an accepted proof dropped the read
  behind a failed cancellation of another booking, which stayed « en attente » while the server
  held it cancelled. One hole too: the page's second ask dropped the read already out behind the
  write.
- **Second build: counts and turns by booking; a page that held its booking asked nothing more; a
  page that held nothing waited for the read behind the write; the list was asked again, three
  asks at most.** The third review showed that throwing a read away is itself the defect: that
  read may be the NEWER of the two, and the next ask may fail.
  - A page that held nothing threw away two whole reads and ended on « Chargement impossible ».
  - A list thrown away whole took with it the salon's news about another booking, and ended on
    nothing when the next ask reached nobody.
  - The list's third answer, laid whatever had crossed it, gave a cancelled booking back as
    « en attente ». No failure was needed: three writes accepted while one list read was out.
  - A page that held its booking threw away the read that carried a confirmation of the salon's.
  - The read behind a write, answered after a list asked for since it left, put that list's card
    back.
- **Third build: what the store held of the written booking stayed in place of the read, and the
  booking was read again.** The fourth review showed that what is held is not always the write's
  answer on a whole booking. Eight fixed orders ended wrong on that build and right on `main`,
  three of them with no failure and nobody else acting.
  - What is held may be an OLDER read, laid a moment before because nothing held the booking when
    the answer came. A newer read was then passed over, and « Envoyer l’acompte » was offered
    again over a proof just recorded.
  - What is held may be a booking just made, which carries none of the salon's facts. The read
    that had them was passed over, and the page named no salon until the next read.
  - The salon had moved the booking; she cancelled, and read the list: the card ended cancelled
    at the old time.
  - The read asked after was given up when she opened the booking, and a page's read never lays
    the card.
  - The read behind a cancellation nobody answered was kept off the card because the list had
    been asked for since. Recorded late, the cancellation showed nowhere on the card.
- **Fourth build, the one in this PR:** rule 2 as §3 says it. It is what `main` lays, with her
  accepted writes put back on a read that crossed them, and one read asked after. Two things
  more were found while checking it, before any review, each by playing an order on this store
  and on `main`'s; both are the third quiet-read rule of §3.
  - The read behind an accepted write, laid over a list asked for BEFORE the answer and laid
    after it, gave the salon back a number it had just removed, for the time one request takes.
    That read is now laid only where no read was laid since it left.
  - The read behind a cancellation nobody answered was laid on the card whatever had left since.
    She read the list, which said « confirmé », then opened the booking; that read came back
    last and put « en attente » back, where `main` had dropped it. Over a place laid since, it
    is now laid as `main` laid it.

  And one thing was found by the fifth review, on the fourth build (`14281fdd`).
  - The server's word was brought down from a crossed read AS LAID, with her move's later time
    put back on it. The read that carried the time the server had refused no longer brought the
    word down to it. The salon then moved the booking under the time the word was kept on, still
    ahead, and the page read it as passed: « Reporter » and « Envoyer l’acompte » withheld, where
    `main` offered them. The word now follows the read as the server answered it (rule 3).

*A side effect, on a defect `main` has too:* each booking has its own turn, so the read behind an
accepted move now puts the booking's card right even when another booking was opened before it
came back.

### 3.2 What B (the server's stamp) would have cost [I]

From the code read: a migration (a column on `appointments`); the stamp moved on every write of
the table, which three places make today (the shared update, the account erasure, a client's
number change) **[O]**; both stores and their shared tests; the contract and the website's
generated types; a production deploy on the owner's word with its review; and in the app the same
model and store work as A, plus a rule for a server that sends no stamp.

## 4. Where

- `AppointmentProvider`: `_accepted`; `_answersTakenFor`, `_taken` and `_withAnswersSince`; the
  two reads, `loadAppointmentById` and `loadAppointments`; `_readAgainAfter`; `_turns`,
  `_storeTurn`, `_pageAsks`, `_listLaid`, `_pageLaid` and `_quietReads`; the word forgotten in
  `rescheduleAppointment`; `_changesLeaving` and `writeLeaving`.
- `Appointment`: `artistNameKept`, read and written as the contract names it; `completedFrom`.
- `appointment_detail_screen.dart`: the three buttons' busy condition. No layout change.
- No contract change, no server change, no new request shape.

## 5. Security, data, performance

No table, no route, no new data shown to anyone. One more `GET /appointments/{id}` of a booking
the caller owns after each accepted move, proof or cancellation; one more of the same only when
a read and a write's answer crossed, for the booking written. Never a loop. The server stays the
authority: the app shows more of what it says, sooner.

## 6. Tests and guards

**The proofs, then the guards.** Every double answers as the server does: a write answers the stored
row without the read facts (`rowAsAWriteAnswers`, `asAWriteAnswers`), a read answers a new booking
with them, a cancellation answers no body.

| File | Tests | What they hold |
|---|---|---|
| `mobile/test/unit/booking_reads_and_answers_test.dart` | 68 | The ten of §2, red on `main` and green now (groups 1 to 5). Then, by rule: the read behind an accepted write (3) · a quiet read that comes back while a NEWER write about its booking is still out is not laid (4, one a control) · a page's read that crossed an accepted write (13, one with two writes crossed by one read) · the list's (7) · a read behind the page is not dropped for a read of the page (4) · a read asked behind the page and what was laid since it left (9, one a control) · the server's word after a move (4) · a write is out for its booking until it is back (5) · nothing is read again, and nothing laid, for a read of the last sign-in (3) · a request nobody answers, said as the app's own service says it: an answer with the code « network », where the other tests throw (3) · controls, with nothing crossing (3) |
| `mobile/test/unit/booking_reads_two_bookings_test.dart` | 15 | Two bookings: what one booking's requests must not do to another's. The first three failed on the first build; a list that crossed a write about ONE booking lays the others as they came, and the booking read again is the one written. Six for the read behind a failed write over a place laid since: what moves the store's one turn (another booking opened, a write about another booking, the read behind its failed write), what does not (the read behind its accepted write), the control, and the same on the page. One list that crossed writes about BOTH bookings reads each again. The server's word is brought down by the read behind a refusal while another booking's page is shown |
| `mobile/test/widget/appointment_detail_after_move_test.dart` | 4 new | On the page: the three buttons busy while a move is out, whatever else ended · « Fatou » on the row « Spécialiste » after a move whose answer names another specialist · « WhatsApp » gone once the read behind the move is back, and its control |
| `mobile/test/unit/appointment_write_answer_test.dart` · `mobile/test/widget/appointment_detail_artist_test.dart` | 6 · 1 new | The kept name: read, written, part of a booking's identity, used only where an answer says another specialist. Narrow: a READ that carries only a kept name shows no row |

**Tests that existed and changed, and why.** After this PR a write the server accepted is followed
by a read. Seven test files pinned what a write's answer gives with a double that answered that
read incoherently (a booking still « confirmé » after its cancellation), or coherently enough to
repaint the page before the test looked. In each, the read behind the write now reaches nobody, or
answers what the server then holds; the header of each says which, and why. What each protected is
still protected: the breaks of PR #1013's rules were run again on this branch and on `main` (§9).

## 7. Rollout

Ships with the client app's next build. No flag, no deploy, no migration. Builds already installed
keep the five until then. To undo: revert the PR.

## 8. Definition of done

- [x] The owner's answers to §0 written here.
- [x] The ten tests green, the controls green; every new guard seen red on committed work (§9).
- [x] `flutter analyze` 0 · format clean · the mobile suite green.
- [x] A French roadmap entry; BACKLOG B12.18 updated; this spec's status and its index row updated.
- [x] Feature branch and PR ([#1018](https://github.com/Zaslons/myweli/pull/1018)); thirteen checks of thirteen green on the head that was
  merged; merged on the owner's word (« Merge 1018 », 2026-12-25 at 07:50 UTC, `96b4d757`): §9,
  « The merge ».

## 9. How this was checked

**Marks as at the top.** Everything below was run on 2026-12-24, on this Mac, on committed work.
The store was built four times (§3.1); what is said of an earlier build is marked as such.

1. **The five, seen before any fix [O].** `4b715619` on `main` `b8f9f490`: ten tests red, each on
   its named line; three controls green.
2. **Every rule broken on purpose [O].** Each break applied alone to the committed code, in a copy
   of the branch, by a script that refuses a tree that is not clean and a break that does not
   apply.
   - *Earlier builds.* 58 breaks on `e641a0d4`, the first build: all applied, 55 red. The three
     that were not were one rule, the turn moved when a write leaves, which the second review had
     found (below). On `3c3b700f`, those 58 and 17 more: 75 applied, 75 red. On `add81def`, the
     third build: 80 applied, 80 red.
   - *The fourth build, before the fifth review.* On `57d1f932`: 98 breaks over the eleven
     booking test files (396 tests). The list held 99 names; two of them were one and the same
     edit, counted once here. One did not compile on this build, so its red was no result:
     rewritten, it is red. Of the other 97, 95 were red. The two that were not (the server's
     word brought down from a crossed read as it came; a quiet read of the last sign-in laid
     under the next) each got a test in `5600155a`.
   - *The fifth review's own breaks.* It ran 81 on `c38eef91`: ten green. Four were rules no
     test held: each has a test in `206c3df8`, and each break is red on that commit (one test
     each). One was the server's word, which `14281fdd` then turned round (§3.1): the break of
     the rule as it now stands is red. Two were red already on tests added after its commit.
     One is on a line `57d1f932` rewrote, and the same break of the line as it stands is red
     (five tests). One is held by a test file outside the eleven, and one changes nothing a
     client can see **[these two by the reviewer]**.
   - *The build in this PR.* On `4cc78ead`, the last commit that changes a file under
     `mobile/`: **104 different breaks** over the eleven files (404 tests), the 98 brought to
     this code and six more from the fifth review. **104 applied, 104 red**, each on at least one
     named test; 32 are held by exactly one test.
3. **What the fix put out of reach of older guards [O].** Six breaks of PR #1013's rules (an answer
   laid as it came; taken whole whenever it comes; only what the write changed ever taken; the
   server's word not brought down; a quiet read laid whatever left since; a cancellation not shown
   from its answer), each run on `main` `b8f9f490` (21 test files that touch a write, 767 tests)
   and on `4cc78ead` (23 files, 854 tests), compared by test name. For five of the six, **no test
   red on `main` is green on the branch**; the branch turns more tests red for three of them
   (19 for 15, 13 for 11, 6 for 5) and as many for two (10, 1). For the sixth, a quiet read laid
   whatever left since, the branch turns eight tests red where `main` turned four, and one of
   `main`'s four stays green: « the page read again is not undone by the first press’s late
   read ». Two rules hold that test now, and either is enough: a read of the page asked since
   (`_pageAsks`), and a read laid there since with something else gone since (`_storeTurn`).
   With both taken away from the read behind a failed write, that test is red, with three
   others (one of the 104).
4. **This store against `main`'s, order by order [O].** Three of the reviewers each left a small
   scripted world: one server, each request served and answered at the step the script says, and a
   verbatim copy of `main`'s store beside the one under review. The same order of requests is
   played on both, and what each shows is compared with what the server holds. All of it on
   `4cc78ead`.
   - *The third reviewer's fifteen fixed orders*, among them the ones that refuted the second
     build: twelve end right here, nine on `main`. **None ends wrong here and right on `main`.**
     Three end right here and wrong on `main`; three end wrong on both (§10, limits 4 to 6).
   - *The fourth reviewer's fourteen*, among them the eight that refuted the third build:
     thirteen end right here, eleven on `main`. **None ends wrong here and right on `main`.** Two
     end right here and wrong on `main`; one ends wrong on both (§10, limit 7).
   - *The fifth reviewer's eighteen*, written against `c38eef91`. The seven it found ending
     wrong there and right on `main` now end as on `main`: six were the read behind a failed
     write laid over a newer list, which `57d1f932` had already fixed, and one the server's
     word, fixed in `14281fdd`. **One ends worse here than on `main`**: limit 3 with the read
     asked after failing (§10). One is the export (§10, limit 3). Three stop with requests
     still out, two of them to show limit 3 on the way. One ends right here and wrong on
     `main`. Five end wrong on both alike: its control, and the four orders of §10's limit 9.
   - *The order that found the second thing of the fourth build* (§3.1): wrong here and right on
     `main` on `a16cbc5b`, right on both since `57d1f932`. It is a test now.
   - *Random orders, the fourth reviewer's world*, which compares the two stores at the end and
     at every step, in twelve modes (nothing but her own taps; a booking just made; a request
     nobody answers; the salon acting in between; the account changing; all of them). 24,000
     orders in each mode, 288,000 in all. **In no mode does an order end wrong here in a way
     `main`'s does not.** The reverse holds for 23,589 orders. Nothing stayed stuck: no request
     left out, no loading flag left on, no write left counted out. On the way, 217 orders show
     a time or a proof wrong at a step where `main` shows it right: a script put each in a
     class, every one is §10's limit 3, and all 217 end right.
   - *Random orders, the third reviewer's world*, its own twelve modes, which compare where
     each store ends: 10,000 in each mode, 120,000 in all. None ends wrong here in a way
     `main`'s does not; the reverse holds for 8,128.
   - *Random orders, the fifth reviewer's world*, which adds a write nobody answered that is
     recorded late, the server's clock and its word, the data export, three bookings, and two
     modes where two writes about one booking are out together. Eleven modes, 12,000 orders in
     each, 132,000 in all. On `c38eef91` the reviewer's nine modes had sixteen orders ending
     wrong here in a way `main`'s did not, over the same 12,000 seeds. On `4cc78ead`: **none in
     ten modes, and one in the eleventh**, where two writes are out together (§10, limit 3).
     The reverse holds for 12,423 orders. Nothing stayed stuck. The export's file was built
     wrong here and right on `main` in 4 orders, all in the mode with everything at once. On
     the way, 420 orders show something wrong at a step where `main` shows it right, each given
     a cause by the reviewer's tool, all of them limit 3 (§10 has the counts).
5. **The suites [O].** On `4cc78ead` merged with `main` `60b07e2e`, in a clean copy of the branch:
   `flutter analyze --fatal-infos --fatal-warnings` finds no issue; `dart format` changes none of
   1,000 files; **the whole mobile suite: 7,914 passed, 152 skipped (the goldens), none failed.**
   The eleven booking test files alone: 404 tests. The commits after `4cc78ead` change documents
   only, and the PR's own checks run on what is pushed.
6. **Independent reads, each told to refute.**
   - *The store, on the first build.* Two regressions against `main`, both from counters shared by
     every booking, and one hole: a page's second ask dropped a good read (§3.1). It also ran
     150,000 random orders of requests over two bookings on that build, with no stale end on a
     single booking **[O, by the reviewer]**.
   - *The guards, on the first build.* The three breaks of PR #1013's rules still turned every
     older test red. It found three older tests that had lost the break only they caught (the turn
     moved when a write leaves), four tests that passed with a write's answer not taken, three new
     tests that said more than they checked, two things built with no test, one double that
     answered what no server holds, and three comments that claimed too much. All fixed in
     `3c3b700f`, tests only.
   - *The second build.* Five regressions against `main`, all from throwing a read away (§3.1):
     two need a request nobody answers, two need the salon to act inside the window, and one, the
     list's third answer, needs neither. It found nothing stuck in 523,000 random orders, and no
     wrong end in 130,000 orders with no failure and nobody else acting **[O, by the reviewer]**.
   - *The third build.* Eight fixed orders that ended wrong there and right on `main` (§3.1),
     three of them with no failure and nobody else acting; and one that ends wrong on both
     (§10, limit 7). It also found three rules no test held, three doubles that answered what no
     server would, and five comments that claimed more than the code did. The fourth build
     answers it: those eight are in the fourteen above, and the tests and comments were redone
     with the rule.
   - *The fourth build, on `c38eef91`.* With no failure and nobody else acting it found
     nothing: every order of thirteen small scenarios, and 12,000 random orders in each of its
     modes **[O, by the reviewer]**. With a failure or the salon it found seven fixed orders
     ending wrong there and right on `main`, in two families: the read behind a failed write
     laid over a newer list, which `57d1f932` had fixed meanwhile, and the server's word,
     fixed in `14281fdd`. It also found what §10 now says of limit 3 (the read asked after
     failing, the data export, her own writes the app never saw accepted, two writes out
     together) and three things both stores have (§10, limit 9); ten breaks green, dealt with
     as item 2 says; six comments that claimed more than the code did, corrected.
     **Not acted on:** it named tests whose title says more than they check (« nothing is
     busy while it is out » checks it behind the cancellation only; group 2 looks after the
     read asked after is back), and doubles that answer what no server would (a server that
     refuses a proof as passed and then accepts one at the same time; two cancellations of one
     booking both accepted). They are left as they are, and each rule they touch is held by
     another test, as the 104 breaks show.
   - **No independent read of the last three commits** (`14281fdd`, `206c3df8`, `4cc78ead`: one
     line of the store, comments, and tests). They were checked by the breaks, the fixed orders
     and the random orders above, all run by the author.
7. **Not checked.** Nothing was seen on a phone or in a simulator. No production read, no deploy, no
   test booking. The goldens are authored on Linux and skip on this Mac (152 skipped); the PR's
   checks run them, and no golden test performs an accepted write **[O, by reading]**. The
   website's test that reads `mobile/lib` for links to the site was not run here (its packages are
   not installed in this checkout); this change adds no link **[O, by a search of the diff]**.

**The merge (2026-12-25).** The marks **[O]** of this block are observations of 2026-12-25.

- **Merged at 07:50 UTC as `96b4d757`**, one squashed commit, on the owner's « Merge 1018 ». The
  tree of `main` after it is the tree of the head that was checked, `bdc56cf3` **[O]**. No message
  carries an attribution line **[O]**. The merge was asked for with that head named, so a head
  that had moved would have been refused.
- **`main` moved four times under the PR**, and was merged into the branch each time **[O]**:
  `60b07e2e` (#1014, #1015, #1017), `e5e8a0df` (#1019, a server change), `cec7b237` (#1021) and
  `1fc38142` (#1020). The third met one conflict, in `docs/BACKLOG.md`: #1021 had rewritten a
  sentence of the B12.17 line, and this branch the B12.18 line under it; both stand. None of the
  last three changed a file under `mobile/`. The whole mobile suite was run on this Mac on the
  first of the four only (item 5); on each of the other three, the 27 mobile test files that read
  the server's code, the contract or the documents (588 tests) passed here. The whole suite
  passed in the PR's checks on the last two; the run on `1fa14cd2` was cancelled when the next
  head was pushed.
- **The PR's checks on `bdc56cf3`:** thirteen of thirteen green, the ten required ones and the iOS
  build among them **[O]**. The iOS build had been cancelled after fifteen minutes, with no step
  begun, at five earlier attempts on four heads (`26cb8ff9` twice, `bfc88adf`, `1fa14cd2`,
  `296e81b5`) **[O]**; that GitHub found no macOS machine is how it reads **[I]**. It then passed
  twice, ten steps each: at its one re-run on `296e81b5` and at its first attempt on `bdc56cf3`
  **[O]**.
- **`main`'s checks on `96b4d757`:** the ten jobs of CI green, and the iOS build green at its first
  attempt, ten steps **[O]**. The production checks say nothing of this change, which deploys
  nothing; their last run, at 06:00 UTC on `1fc38142`, was green **[O]**.
- **Not a deploy.** The merge started CI and the iOS build, and no workflow of the server: no file
  under `backend/` changed **[O]** (the runs listed on the commit).
- **Still true:** nothing was seen on a phone or in a simulator; the last three code and test
  commits had no independent read (item 6). The fix reaches people with the client app's next
  build.

## 10. Known limits

1. **The read behind a write can fail.** Then the answer stays as it showed, and what only a read
   brings waits for the next read, as before this PR: a time the salon changed while a move was
   out, a fact the salon removed, the live name of a new specialist.
2. **For a moment, the answer.** Between a write's answer and the read behind it, the page shows
   the answer: a late move's time over the salon's newer one, for the time one request takes.
3. **Her own change covers a later change to the same thing, until the read asked after is
   answered.** A read that crossed her accepted write is laid with her change put back on it
   (§3, rule 2). When the SAME thing was written again after her write was recorded, by a write
   the app does not count as accepted, and that read was served after it, the page or the card
   shows her change over the later one until the read asked after it is answered. On `main`
   that read showed the later one at once. The other way round, that read being the older of
   the two, is item 2 itself, and needed nobody else.
   - *Who can write it.* The salon, which moves the booking again inside the window. Or she
     herself, by a write the app never saw accepted: one nobody answered and that is recorded
     late, one whose answer was lost, or one she sent under the sign-in before.
   - *If the read asked after reaches nobody, it ends so.* Her change stays on the page and on
     the card until the next read. `main` ends that order with the page right and the card
     wrong. It takes the salon inside the window and a failed read. Found by the fifth review.
   - *The data export.* Its screen builds the file as soon as the list's read is back
     (`data_export_screen.dart`), without waiting for the read asked after. In that window the
     file holds her time where the server holds the salon's later one. The other way round, the
     list served before her write was recorded, `main`'s file holds the time before her move
     and this one holds her move. Found by the fifth review.
   - *Two writes about one booking out together.* The booking's page cannot send two (§3,
     rule 4); the store's own interface can. Their changes are put back in the order their
     answers were taken, which may not be the order the server recorded them, until the read
     asked after is answered. And one order ENDS wrong here and right on `main`: a
     cancellation and a proof out together; nobody answers the cancellation, which is recorded
     late; the proof is accepted, and the read behind it reaches nobody. The read behind the
     failed cancellation is dropped for the newer read behind the proof, which never comes: the
     card stays « en attente » with its proof until the next read. `main`, which asks no read
     behind an accepted proof, lays the first one. Found in the fifth reviewer's random orders,
     once in 12,000 orders of that mode.

   Seen in random orders **[O]** (§9). In the fourth reviewer's world, 217 orders of 288,000
   show it at a step, every one of them with the salon or with a write sent before a sign-out,
   and all end right. In the fifth reviewer's world, which adds a write recorded late, the
   server's clock and two writes out together, 420 orders of 132,000 show it at a step: the
   salon (201 places), a write nobody answered and recorded late (93), a write of the sign-in
   before (6), and two writes out together (223, in the two modes that send them, which the
   page cannot).
4. **A page's read that fails empties the page and says so, as on `main`**, even when the booking
   it held was right and a write about it was just accepted. Found by the first review; left as it
   is: a page that was asked to load and could not says so.
5. **Two READS that come back out of order, with no write whose answer reached the app between
   them**, are laid in the order they come back, as on `main`. Not one of the five. Where it
   shows: a proof the server recorded but nobody answered, shown by the read behind the failure,
   then undone by an older read of the page. As far as the app knows nothing was accepted, so
   nothing counts it.
6. **`isLoading` is one flag for every request, and `error` one message, as on `main`.** The three
   buttons of the booking's page no longer depend on `isLoading` alone; nothing else changed. A
   list read that ends still clears the message a failed page read left.

   Limits 4 to 6 are the three of the third reviewer's fifteen fixed orders that end wrong on
   both stores (§9).
7. **A move the server recorded and nobody answered can still read as passed, as on `main`.**
   Rule 3 forgets the server's word when a move's ANSWER says the new time. With no answer, the
   app does not know the move was accepted: the read behind the failure shows the new time, and
   a word kept on a later time is brought down to it. It needs the four steps of item 1 and a
   lost answer. Found by the fourth review, which also checked that the same order with the
   answer received ends right here and wrong on `main`. A follow-up, not built: the owner
   approved item 1 for an accepted move's answer.
8. **The kept name is narrow** (§0, answer 2): a booking whose specialist left the salon shows no
   row « Spécialiste » on a read, as before.
9. **Three things the fifth review found on both stores, not built** (BACKLOG B12.18, its
   follow-ups). None is one of the five.
   - *The word can be recorded on a newer time.* The server refuses a proof because the
     booking's time has come; before the refusal is back the salon moves the booking ahead and
     the page reads it. The word is recorded with the time held when the refusal comes back,
     the new one: « Reporter » and « Envoyer l’acompte » are withheld on a booking still ahead,
     until the app is closed, the account changes or the booking shows a later time.
   - *A booking just made, and a list read that crosses its answer.* Served after the booking
     was recorded and back before the answer to « Confirmer »: the booking shows twice in the
     list. Served before and back after: it is gone from the list. Until the next read of the
     list.
   - *A page's read that fails while the list's first read is out* (limit 6): the list's end
     clears the message, and the page stays on its loading state with no « Réessayer ».

   Four of the fifth reviewer's eighteen fixed orders are these (§9).
10. **What the store keeps for the app's life.** One small function per accepted write
    (`_answersTakenFor`) and a few counters by booking; a sign-out does not clear them. Nothing
    of them is shown, and a read of another sign-in is dropped before any of them is used.
11. **Decision numbers.** The three answers of §0 are decisions 450 to 452, given on 2026-12-25
    with the records of the merge. Nothing is owed here any more.
