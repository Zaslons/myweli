# The client app's booking store: when a read and a write's answer cross (B12.18)

| | |
|---|---|
| **Status** | **Draft, waiting for the owner's answers to §0.** The five defects are proved (§2). Nothing is fixed. |
| **Owner** | the project owner: the answers of §0, the merge, and the client app's next build |
| **Last updated** | 2026-12-24 |
| **PRD ref / phase** | FR-APPT-004 (« Reporter ») · FR-PAY-001 to FR-PAY-005 (the deposit, no custody) · V1 |
| **BACKLOG item** | B12.18, found on 2026-12-24 by the reviews of [PR #1013](https://github.com/Zaslons/myweli/pull/1013) |
| **ROADMAP entry** | written with the build |
| **Skills checked** | myweli-dev-guardrails · myweli-verification-guardrails · myweli-backend-guardrails only if §0 question 1 is answered « the server » |
| **Related** | [booking-write-answers.md](booking-write-answers.md) §10 and §13 (where the five were found) · [deposit-proof-late-or-not-due.md](deposit-proof-late-or-not-due.md) §3.3 (the server's word on a booking's time) · [network-time-limits.md](network-time-limits.md) §4.2 (the read behind a failed save) |
| **Read at** | `main` `b8f9f490`, which holds PR #1013 |
| **Governs** | `mobile/lib/providers/appointment_provider.dart` · `mobile/lib/models/appointment.dart` · `mobile/lib/screens/appointments/appointment_detail_screen.dart` (its three buttons' busy state) · `mobile/test/unit/booking_reads_and_answers_test.dart` |

**The marks.** **[O]** observed on 2026-12-24, by a test run or in the code at the place named.
**[I]** inferred. **[U]** unverified. Nothing here was seen on a phone.

---

## 0. Questions for the owner

1. **How the app ends on what the server holds (items 3 and 5).** Three ways; §3 has what each costs.
   - **A. The app reads the booking again after every write the server accepted** (a move, a deposit
     proof, a cancellation): behind the page, saying nothing, as it already does after a refused
     one and as the website does after each write. The answer still shows at once; the read that
     follows is served after everything that crossed, so the page ends on what the server holds.
     One more small request per such action. No server change, no deploy.
   - **B. The server stamps each stored booking**, and the app compares stamps. A new column, both
     stores, the contract, a production deploy with its review. It does not settle item 5.
   - **C. Only what the BACKLOG names for the app**: the page's buttons stay busy while a move is
     out. It stops two moves from one page. Items 3 (a move's late answer over a newer read) and 5
     stay as limits.

   *Recommended: A.* It settles items 3 and 5 with one rule the app already has for a failure, on
   any server, a rolled-back one included. B costs a migration and a deploy, and reaches people on
   the same day as A: only a new build compares stamps.

2. **The specialist's name kept with the booking (item 4).**
   - **Narrow:** the kept name stands in for the live one only in a write's answer that says the
     specialist changed, until the next read brings the live name.
   - **Wide:** the kept name shows wherever the live name is missing, on a read too. A specialist
     who left the salon would then stay named on the booking's page.

   *Recommended: narrow.* Wide changes what a read shows today, and the website would have to
   follow.

3. **Items 1 and 2, as §3 says.** No real alternative was found for either. *Recommended: yes.*

---

## 1. Goal & scope

Once every request has come back, the booking's page and its card show what the server holds; and a
booking the server just accepted to move is never read as passed.

**In scope:** the client app's store, its `Appointment` model (one field), the busy state of three
buttons on the booking's page, tests.

**Out of scope:** the server (unless question 1 is answered B); the website and the Pro app (the
website reads again after each write; the Pro app ignores a write's answer, booking-write-answers.md
§2.2); the answer to a new booking; two READS that come back out of order with no write between
them (not one of the five; unchanged).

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

**Item 2 was read in the code only; it is now seen, and it is wider than the BACKLOG says:** the
same late read undoes a cancellation and a move, and the list's read does it too **[O]**.

**How narrow each is [I].** Each of 2 and 3 needs two requests to cross: one served first and
answered last. Item 1 needs four steps in a row. Items 4 and 5 need the salon to act between the
client's last read and her write. None was seen on a phone, and none is known to have happened.

## 3. The remedies, and what each costs

| # | Recommended | Cost | Left after it |
|---|---|---|---|
| 1 | An accepted move forgets the word when the word covers the new time. The server accepts a client's move only to a time still ahead (`slot_service.dart`, the earliest start) **[O]**, so the word is wrong there | A few lines in the store | A word given while the move's answer was out is forgotten too. The cost is one more press, refused again, on a phone whose clock runs late |
| 2 | A read that a write's answer overtook is not laid. The page's read and the list's read are asked again (twice at most; the page keeps loading, with what it holds); the quiet read is dropped, another follows the answer (question 1, A) | The store. One more request, only when two requests crossed | Two reads out of order with no write between: unchanged |
| 3 | **Question 1.** With A: (a) the read that follows the answer brings the server's time; (b) the same, and the page keeps « Reporter », « Annuler le rendez-vous » and « Envoyer l’acompte » busy while any write about that booking is out, whatever else ended | The store, the page (one condition on three buttons). One more `GET /appointments/{id}` per accepted move, proof or cancellation | In (a) the page shows the time she asked for during one request, then the server's. If that read fails, it stays until the next read: as today, in that case only |
| 4 | **Question 2.** `Appointment` reads `artistNameKept`; a write's answer that says another specialist is completed with it | One field in the model, one line in `completedFrom` | With « narrow », nothing for a read |
| 5 | Settled by A: the read that follows the write brings the removal | None beyond A | With B or C it stays a limit. If the read fails, until the next one |

**What B (the server's stamp) would cost [I]**, from the code read: a migration (a column on
`appointments`); the stamp moved on every write of the table, which three places make today (the
shared update, the account erasure, a client's number change) **[O]**; both stores and their shared
tests; the contract and the website's generated types; a production deploy on the owner's word with
its review; and in the app the same model and store work as A, plus a rule for a server that sends
no stamp. Builds already installed gain nothing from either side.

**No new sentence, screen or state.** The only things a client can notice: the page may change once
more a moment after a write, when the salon changed something meanwhile; and the three buttons stay
busy a little longer in the rare case two requests are out.

## 4. Where (with A and « narrow »)

- `AppointmentProvider`: a count of write answers taken, which the three reads compare; the read
  behind an accepted write (`_readAgainQuietly`, already there for a refused one); the word
  forgotten in `rescheduleAppointment`; a per-booking count of writes out, read by the page.
- `Appointment`: `artistNameKept`, read and written as the contract names it; `completedFrom`.
- `appointment_detail_screen.dart`: the three buttons' busy condition. No layout change.
- No contract change, no server change, no new request shape.

## 5. Security, data, performance

No table, no route, no new data shown to anyone. One more read of a booking the caller owns, after
three rare actions. The server stays the authority: the app shows more of what it says, sooner.

## 6. Tests and guards

- The ten red tests go green; the three controls stay green.
- **Tests that pin today's behaviour and will change, said here so that it is not a surprise:**
  `deposit_refusals_test.dart`, « a proof that was sent is not read again » (it will be, quietly;
  the proof still shows from the answer, and stays if the read fails); the tests of
  `late_write_answer_test.dart` whose double answers a read with something the server could not
  hold after the write (their doubles are made coherent; what they guard at the moment the answer
  is taken stays guarded).
- New: the page keeps its three buttons busy while a write about its booking is out and another
  request has ended; an answer shows at once and stays when the read behind it fails; the bound on
  asking a read again.
- Every new guard is seen red on committed work, one break at a time, and the list goes in §9.

## 7. Rollout

Ships with the client app's next build. No flag, no deploy, no migration. To undo: revert the PR.

## 8. Definition of done

- [ ] The owner's answers to §0 written here.
- [ ] The ten tests green, the controls green; every new guard seen red on committed work.
- [ ] `flutter analyze` 0 · format clean · the mobile suite green.
- [ ] A French roadmap entry; BACKLOG B12.18 updated; this spec's status and its index row updated.
- [ ] Feature branch and PR; CI green; merged on the owner's word.

## 9. How this was checked

- The five defects: the tests of §2, written before any fix and committed red (`4b715619`).
- The server's side: read in the code at the places named. No server test was run, and nothing of
  the server changes.
- **Not done:** nothing was seen on a phone. No production read, no test booking, no deploy.
