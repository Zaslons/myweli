# MyWeli (client): book first, then pay the deposit — design spec

| | |
|---|---|
| **Status** | **Approved 2026-12-23** (« Yes, build it », decision 416) |
| **Owner** | Sadreddine |
| **Last updated** | 2026-12-23 |
| **PRD ref / phase** | FR-BOOK-007, FR-PAY-001…004 · V1 |
| **ROADMAP entry** | added with the build |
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

**After the sheet**, « Mes rendez-vous » opens, as today, and says:

- capture sent: « Acompte envoyé · en attente de confirmation du salon » (today's);
- later: « Réservation envoyée. Envoyez l'acompte depuis votre rendez-vous. »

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
- `deposit_payment_sheet.dart` loses its book mode: `showDepositPaymentSheet`,
  its booking fields and `onAsked` go.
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
  each lands on « Mes rendez-vous » with its sentence, and one booking.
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

- [ ] Owner's yes on §11.
- [ ] `analyze` 0, format clean, full suite green, goldens looked at.
- [ ] `consumer-deposit.md` §2, PRD FR-BOOK-007, the audit's §2.3 note,
      `app-store-forms-client.md` §6 (« Confirmer » offers « Payer l'acompte »)
      and this status say what is built.
- [ ] French roadmap entry, decision filed in BACKLOG, PR, CI green.

## 11. Question

**Q1.** Book first, then ask for the deposit, as the website does?
*Recommended: yes.* — ✅ **Answered (2026-12-23): « Yes, build it »**
(decision 416). The alternative kept the order and only adds a sentence and
« Appeler » when a booking is refused after payment. It was smaller, and left
case 2 of §1 as it was: money sent, no booking, nobody told.
