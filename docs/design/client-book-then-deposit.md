# MyWeli (client): book first, then pay the deposit — design spec

| | |
|---|---|
| **Status** | **Built 2026-12-23** — approved the same day (« Yes, build it », decision 416). Where the build differs: §12 |
| **Owner** | Sadreddine |
| **Last updated** | 2026-12-23 |
| **PRD ref / phase** | FR-BOOK-007, FR-PAY-001…004 · V1 |
| **ROADMAP entry** | [2026-12-23-client-book-then-deposit.md](../roadmap/entries/2026-12-23-client-book-then-deposit.md) |
| **Skills checked** | myweli-dev-guardrails · myweli-verification-guardrails |

Changes the « At booking » flow of [consumer-deposit.md](consumer-deposit.md) §2.
Closes the note of [consumer-app-release-audit.md](consumer-app-release-audit.md) §2.3.

## 1. Goal & scope

**The defect.** At a salon that asks for a deposit, the client app shows « Payer
avec Wave » **before** the booking exists. The booking is only sent when the
client taps « J'ai payé l'acompte ».

1. **The time can be taken while they pay.** Reproduced on 2026-12-23 against
   `f29ab66e` with a service answering `slot_unavailable`: payment offered, 0
   bookings sent; after « J'ai payé l'acompte », the sheet says « Ce créneau
   n'est plus disponible. Choisissez un autre horaire. ». The money is with the
   salon, there is no booking, and nothing mentions the money.
2. **A client who pays and does not come back to MyWeli** (Wave stays in front,
   the phone closes the app) has paid for a booking nobody received. Read in the
   code, not reproduced.
3. **The sheet cannot scroll.** Measured the same day, real fonts: at 200 % text
   its button ends at 936 on a 360 × 780 screen; at 130 % the sheet already
   overflows on 360 × 640 (35 px) and 375 × 667 (8 px).

**The website does not have 1 and 2**: it books, then shows the deposit
(`BookingFlow.tsx`, phase `done`). A `pending` booking holds its time, proof or
not: the free times leave out every booking that is not cancelled
(`slot_service.dart:398`), and with a chosen specialist the database refuses an
overlap as well (`appointments_artist_no_overlap`).

**In scope:** the client app's « Confirmer » and its deposit sheet.
**Out of scope:** the server, the contract, the website, MyWeli Pro. No deploy.

**Checked and dropped: « a salon with no deposit account ».** The server refuses
a required deposit without an operator and a number
(`_validateDepositPolicy`), so a new booking cannot meet it. It is left to one
case: the salon turns deposits off and clears its number while a client still
owes one. The sheet then says to contact the salon, and the page under it has
« Appeler » and « WhatsApp ». The proof can still be sent. No change.

## 2. UX & flows

**« Confirmer », salon with a deposit**

- Price block unchanged: total, « Acompte (30%) », « Solde à régler au salon ».
- Under it, new: « L'acompte se règle juste après, directement au salon. »
- The button reads « Confirmer la réservation », as without a deposit. It
  replaces « Payer l'acompte · 6 000 FCFA ».

**Then**

| What happens | What the client sees |
|---|---|
| Booking accepted, deposit due | The deposit sheet opens over the page. First line: « Créneau réservé. Il reste l'acompte à régler au salon. » |
| Booking accepted, no deposit | As today |
| Time taken, salon stopped, no network… | As today: the sentence and its way out. **No payment was offered.** |
| The app is left while the booking is out | As today: it is said wherever the client is. The sheet does not open over another page |

**The sheet**, one mode instead of two: the one « Envoyer l'acompte » already
opens from the appointment.

- « Payer avec Wave » or « Copier », then the capture, then « Envoyer
  l'acompte ».
- **« Plus tard »**, only right after booking. Swiping the sheet away is the same.
- It scrolls; every control is reachable at 200 % text.
- **« Fermer »**, a cross in the title's row, always in view (§12.1).

**After the sheet**, « Mes rendez-vous » opens, as today, and says:

- capture sent: « Acompte envoyé · en attente de confirmation du salon » (today's);
- later: « Réservation envoyée. Envoyez l'acompte depuis votre rendez-vous. »
- *added 2026-12-23 ([deposit-proof-late-or-not-due.md](deposit-proof-late-or-not-due.md) §3.3):* her capture refused for
  good, because the booking's time has come or the booking is no longer waiting:
  the sheet itself says why, and « Mes rendez-vous » opens under no message. If
  she had closed the sheet while her capture was leaving, the bar says that
  refusal's sentence instead.

The appointment already shows « Acompte à envoyer » and its button until the
appointment's time.

**Removed:** « Payer l'acompte · X », « J'ai payé l'acompte », « Joindre une
capture du paiement (optionnel) ».

**What changes for the salon.** The request arrives first, the capture after,
as for a booking made on the website today. A request can arrive with no
capture: already possible today, since the capture was optional. The salon still
confirms only when it has the money.

## 3. API & contract

None. `POST /appointments` already accepts a booking without a capture, and
`POST /appointments/{id}/deposit` attaches it. The app stops sending
`depositScreenshotUrl` when booking; the server keeps the field.

The answer to `POST /appointments` carries `depositAmount`, `balanceDue` and
`currency`, and **not** the salon's number. The sheet takes the amounts from the
answer (the server decides them) and the number from the salon already loaded,
as the website does.

## 4. Data model

None.

## 5. Architecture

- `AppointmentProvider.bookAppointment` returns the booking made (null when
  refused), not a bool: the screen needs its id and amounts.
- `deposit_payment_sheet.dart` loses its book mode: `showDepositPaymentSheet`
  and its booking fields go. One way in, `showDepositSheet`. `onAsked` stays
  (§12.2).
- `_handleConfirm` has one way to book. The rules of
  [consumer-account-scope.md](consumer-account-scope.md) §12.3–§12.4 hold: the
  button stays busy until the page goes, nothing of one person reaches the next,
  and the sheet opens only over its own page, for the person who booked.
- The push offer comes after the sheet, never over it.

## 6. Security

No new surface. MyWeli still holds nothing. Amounts come from the server.

## 7. Performance

Nothing added: one request to book, one to attach, as « plus tard » does today.

## 8. Tests

- **Order:** no payment control on screen before a booking exists.
- **Refused:** the sheet never opens, one request sent, the sentence and its way
  out are there.
- **Amounts** are the server's, when they differ from the page's; a deposit of 0
  opens no sheet.
- **After the sheet:** capture sent, « Plus tard », swiped away: three endings,
  each lands on « Mes rendez-vous » with its sentence, and one booking. *Since
  2026-12-23 there is a fourth,* refused for good: no sentence when the sheet
  said why, the refusal's sentence when it could not
  ([deposit-proof-late-or-not-due.md](deposit-proof-late-or-not-due.md) §7).
- **Account:** signed out, someone else signed in, page left while the booking
  is out.
- **Layout:** the sheet at 360 × 640, 375 × 667 and 360 × 780, at 100, 130 and
  200 % text, with and without an error. It has no such test today.
- **Goldens:** « Confirmer » with a deposit, the sheet right after booking, both
  at 100 and 200 %.
- Each new guard is seen red on the committed fix before the PR.

## 9. Rollout

The client app has never been released: nobody has the old flow. It ships in its
first iPhone test build.

## 10. Definition of done

- [x] Owner's yes on §11.
- [x] `analyze` 0, format clean, full suite green, goldens looked at.
- [x] `consumer-deposit.md` §2, PRD FR-BOOK-007, the audit's §2.3 note,
      `app-store-forms-client.md` §6 (« Confirmer » offers « Payer l'acompte »)
      and this status say what is built.
- [x] French roadmap entry, decision filed in BACKLOG, PR, CI green.

## 11. Question

**Q1.** Book first, then ask for the deposit, as the website does?
*Recommended: yes.* — ✅ **Answered (2026-12-23): « Yes, build it »**
(decision 416). The alternative kept the order and only added a sentence and
« Appeler » when a booking is refused after payment. It was smaller, and left
case 2 of §1 as it was: money sent, no booking, nobody told.

## 12. Where the build differs from §2 and §5

1. **« Fermer », in both cases.** §2 gave the sheet one way out, « Plus tard »,
   and only right after booking. Once the sheet scrolls, a drag on it scrolls
   it instead of closing it; at 200 % text it is as tall as the screen, so there
   is nothing outside it to touch; and an iPhone has no back button. Opened from
   the appointment, it would have had no way out at all. A cross sits in the
   title's row, above the part that scrolls: the pattern of the commune and
   salon pickers. It does what « Plus tard » does.
2. **`onAsked` stays.** §5 removed it with the book mode. The page still needs
   it: closed by hand while her capture is leaving, the sheet answers nothing,
   and the page would say « Envoyez l'acompte depuis votre rendez-vous » of a
   capture that then arrives. The page waits for the sending it was handed, and
   says what it came to (consumer-account-scope.md §12.4). *Changed 2026-12-23
   ([deposit-proof-late-or-not-due.md](deposit-proof-late-or-not-due.md) §13, point 2):* the wait
   moved into `showDepositSheet`, which no longer takes `onAsked`. It answers
   once the sending has ended, with one of four endings, and the booking's page
   gets the same wait.
3. **No sheet when the page knows no account to pay to.** A booking can come
   back with a deposit the page never showed: the salon began asking for one
   after the page loaded. The server refuses a deposit without an account, so
   the appointment has one; the page does not, and the sheet would say « Ce
   salon n'a pas encore configuré de compte ». She is told « Réservation
   envoyée. Envoyez l'acompte depuis votre rendez-vous. » instead.
4. **No sheet either** when she is signed out by the time the booking is made
   (a capture could not be sent), when someone else is signed in, or when the
   page is no longer in front. Same sentence, said wherever she is.
5. **The mock's « booking confirmation » message** is sent only for a booking
   without a deposit. Its template says « Acompte reçu », which is no longer
   true at that moment. Mock only: the app has no real messaging service.
6. **`depositScreenshotUrl` stays a parameter** of `bookAppointment` in the
   provider and the service. The page no longer passes it (§3); a test holds
   that the booking leaves with none.
7. **What the sheet says is brought into view.** A sheet that scrolls can say
   something above or below what is on screen: « Numéro copié » is written
   above « Copier », and a capture that could not be uploaded under its row.
   Both are scrolled to (`RevealWhenShown`). Found by a mutation that survived
   on the first run.
8. **Left as it was, for the owner to decide:** the sheet has two filled
   buttons, « Payer avec Wave » and « Envoyer l'acompte ». SYSTEM.md asks for
   one primary action, and the website draws Wave outlined. Not changed here:
   it was not in the approved plan.
