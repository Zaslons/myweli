# The salon reads the note on a booking

| | |
|---|---|
| **Module** | `journal` ([MODULES.md](../MODULES.md)). MyWeli Pro and its website; two sentences of the privacy policy. **No server change** |
| **Status** | **Approved 2026-12-27, « Approve as recommended »** (decisions 471–475 of [BACKLOG.md](../BACKLOG.md)). **Built the same day in one pull request, not merged:** it waits for Apple's answer on MyWeli 0.0.1, for the Android build cut from `main`, and for the owner's word (§9) |
| **Owner** | the project owner: the answers, the merge |
| **Last updated** | 2026-12-27 |
| **PRD ref / phase** | FR-BOOK-007, FR-PRO-BOOK-001 · V1 |
| **BACKLOG item** | B12.19 · follow-ups B12.20, B20.7, B22.3 |
| **Skills checked** | myweli-dev-guardrails, myweli-web-guardrails, myweli-backend-guardrails (read only), myweli-verification-guardrails · [SYSTEM.md](SYSTEM.md) §11.1, §13.2, §13.3, §16, §17 · [WEB-SYSTEM.md](WEB-SYSTEM.md) |
| **Related** | [client-phone-for-salon.md](client-phone-for-salon.md) (the block beside this one) · [web-pro-journal-panel-deposit.md](web-pro-journal-panel-deposit.md) (the panel) · [consumer-store-packet.md](consumer-store-packet.md) §4.5 (the stores' forms) |

OBSERVED = run or read on `main` `96f4e9a5` on 2026-12-27. UNVERIFIED = not checkable from here.

## 0. The defect, and five questions — answered 2026-12-27: « Approve as recommended »

When a client books, « Notes (optionnel) » is saved, and the client sees it again on their booking. **The salon is
sent the note, and none of its screens shows it.** On the website the field even asks for it by name: « Précisions
pour le salon (allergies, préférences…) ». A client can write an allergy that nobody at the salon reads.

| # | Question | Recommended, and approved (decisions 471 to 475, in this order) |
|---|---|---|
| 1 | Where does the note show? | **Whole on the booking's page (app and website) and in the website's journal panel; a small mark on the day's cards**, because « Ma journée » lets a salon accept a booking without opening it (§3.2, §3.3) |
| 2 | May a « Collaborateur » read it on their own bookings, on any day? | **Yes.** An allergy is prepared before the day. The client's name stays hidden on other days, as now (§4) |
| 3 | The salon's own note, typed on a booking it enters by hand, is never shown again either. Show it too? | **Yes, the same way, named « Note du salon »** (§3.1) |
| 4 | Change the privacy policy, which does not say that the salon reads the notes? | **Yes, two sentences** (§5). The client app opens that page, so **the merge waits for Apple's answer** |
| 5 | Leave the client's side as it is in this change? | **Yes** (§1). The app's hint must stay general: naming allergies there could change what we declare to the stores (§5) |

## 1. Goal & scope

**User stories:**
1. As a salon, I read what the client wrote before I accept the booking, and again on the day.
2. As a Collaborateur, I read the note of my next clients in time to prepare.
3. As a salon, I find again the note I typed when I took a booking at the counter.
4. As a client, I know that the salon reads what I write.

**In scope:** MyWeli Pro (the booking's page, « Ma journée »), the Pro website (the booking's page, the journal and its
panel), the privacy policy, and the tests that pin what the server already does.

**Out of scope:**
- **The server.** It already sends the note to the right people (§2).
- **The client's field, in the app and on the website.** The website stops at 500 characters; the app and the server
  have no limit. A follow-up (§10).
- **The note in notifications, e-mails, exports or the console.** None shows it, and none will (T58, decision 401).
- **Asking « Une allergie ? » as its own question.** That would collect health data on purpose, at both stores.

## 2. What is true today (all OBSERVED)

| Fact | How it was checked |
|---|---|
| The server sends the note to an owner on the three reads that these screens use: the list, the journal's day, the one booking | A temporary test on the in-memory server |
| It is also on the bookings of a client's card (`GET /providers/{id}/clients/{clientId}` and its `/visits`), for the roles that open client cards, never a Collaborateur. No screen draws it there, and none does after this change: the card's bookings open the booking's page | Read: `clients_service.dart`. Found by the review of the build |
| A Collaborateur gets it on their own bookings, every day, even when the name is hidden; a colleague's booking is refused | Same test; `maskContactsOffDay` removes the name and the numbers only |
| **MyWeli Pro draws it nowhere:** « Détails », « Ma journée », its long-press sheet, « Calendrier », the list | A temporary test that opened the five with a note and searched for its text |
| **The Pro website draws it nowhere:** the booking's page, the journal's panel, the rows. Its `ProAppointment` type has no `notes` | Same, on the website |
| The salon's own note (« Note (optionnel) » on a manual booking) is saved and never shown again, in the app or on the website | Same field, same screens |
| No push, notification, e-mail, export or revenue page carries the note | Read: `salon_notifier.dart`, `data_export.dart`, the payloads |
| Erasing a client's account sets the note to nothing on their bookings | Existing tests, both stores; the temporary test too |
| Erasure does not touch a note the salon typed. `/suppression-compte` already says so | `web/app/suppression-compte` |
| In « Ma journée », a swipe or a long press accepts a booking without opening it | `pro_journal_screen.dart` |
| [parity-audit-modules-2026-07.md](parity-audit-modules-2026-07.md) 2.10 says « salons see it in the journal ». **That is false** | Corrected in the same pull request |

## 3. Design

### 3.1 The words

| The booking was made by | The label |
|---|---|
| the client | **« Note du client »** |
| the salon (`userId` is `manual`) | **« Note du salon »** |

The text is shown as it was written, without the blanks around it. **No note, or only blanks: no block and no mark.**
No colour and no warning sign: MyWeli cannot know whether a note is an allergy or « je serai en retard ».

### 3.2 The whole note

**MyWeli Pro, « Détails »:** a block between « Date et heure » and « Téléphone », in the page's own style.

```
Date et heure
28 décembre 2026 à 10:00

Note du client
Allergie à l'ammoniaque.
Cheveux fragiles, merci de ne pas tirer.

Téléphone
+225 07 00 00 01 01
```

- It is above « Accepter ». Opened from the day or a list, it is there at once, because the row already carries it.
- It stays whatever happens to the booking. In the app « Accepter » closes the page, so it is there when the booking is
  opened again; the website reads the booking again on the same page.
- **The Pro website's booking page and its journal panel** (« Journée » and « Semaine »): the same block after
  « Date », the label above the text, because a long text cannot sit in the two-column rows.

**Long text.** The note is never cut there: it wraps, keeps its line breaks, and a word wider than the card breaks
inside. The page and the panel already scroll. At 200 % on a 360 dp phone, and at 320 px on the website, nothing is
clipped.

### 3.3 The mark on the day

In the app, a salon can accept from the day without opening the booking, so the day must say that there is something
to read. The mark goes exactly where the deposit is marked today, in the app and on the website.

- **« Ma journée »:** a small note icon beside the deposit's icon, read « Note du client » by a screen reader.
- **Its long-press sheet:** a first line with the label and up to three lines of the note; a tap opens the booking,
  where it is whole. In the sheet the client's line breaks become spaces: Flutter draws no « … » on a text cut at a
  line break, so a fourth line would have been missing without a sign. The sheet becomes scrollable, so its actions stay reachable at 200 %, on a phone held sideways too.
- **The website's « Journée »:** « · Note » beside the deposit's « · ₣ » on a block tall enough for it, and « note du
  client » in the block's spoken name in every case.
- **The day never shows the text itself:** a phone on the counter is seen by the next client.
- **Not marked:** the lists, « Calendrier », « Aujourd'hui », « Semaine », a client's card. They do not mark the deposit either, and
  nothing can be accepted there without opening the booking or its panel, where the note is whole.

### 3.4 States

No new request, so no new loading or error state: the note comes with the booking. The page keeps its own (loading,
failed with « Réessayer », « Rendez-vous introuvable »).

## 4. Who reads it

| Who | What |
|---|---|
| Propriétaire, Gérant, Réception | every booking of the salon |
| Collaborateur | **their own bookings, any day**; never a colleague's |
| Another salon, the public | never |
| MyWeli's console | not shown. One answer, a dispute's, still carries it, unseen (§10) |

- **Why any day for a Collaborateur.** The name and the number are hidden on other days so that staff cannot build a
  client list. A note serves the work itself, and some allergies need a test 48 hours before. The server sends it
  already. **Left over:** a client who writes their own name or number in the note shows it to that Collaborateur.
- **How long.** As long as the booking exists. The policy already says that data is kept while the account exists.
- **After the client deletes their account:** the note is gone. A « Note du salon » stays with the salon, as said on
  `/suppression-compte`.

## 5. A note can hold health details

**What we already say, and what is missing:**

| Text | Today | Change |
|---|---|---|
| Policy, « Vos rendez-vous » | lists « les notes que vous ajoutez à la réservation », then says the salon sees the name and the number. **It does not say the salon sees the notes, nor that a note may be about health** | **Yes**, below |
| `/suppression-compte` | bookings lose « vos notes » | none, true |
| Apple and Google, both apps | booking notes are declared, as « other user content »; health is declared « not collected » | none |

**Why health stays « not collected ».** Read on both stores' public pages on 2026-12-27: a general free text field is
« other user content », unless the app asks for a precise kind of data in it. The app's hint says « Ajoutez des
instructions ou demandes spéciales », which asks for none. The website's hint names allergies, but the stores' forms
are about the apps.

**The policy, new words in bold:**

> Le salon où vous réservez voit, sur ce rendez-vous, votre nom**, vos notes** et le numéro enregistré sur votre
> compte, pour vous contacter **et préparer votre venue**. […] **Une note peut parler de votre santé, par exemple
> d'une allergie : n'écrivez que ce que le salon doit savoir.**

The legal pages' shared date moves to the day of the merge.

**UNVERIFIED:** whether Ivorian data law asks for more when a note is about health. The repository holds no legal
advice on it ([legal-l1.md](legal-l1.md), OQ-7). It is a question for a lawyer, and it is true today without this change.

## 6. Contract, data, security

- **Contract:** `Appointment.notes` gains a description (who wrote it, who is sent it, what erasure does). No new field, path or code.
- **Data:** none. No migration.
- **Security:** nothing new leaves the server. The threat model gains one row: who is sent a note, and that it stays
  out of notifications, e-mails, exports and logs. On the website the note is drawn as text, never as HTML.

## 7. Architecture

- **App:** `Appointment` gains a getter for the trimmed note, or nothing; one widget, `BookingNote`
  (`lib/widgets/pro/`), catalogued in SYSTEM §11.1.
- **Website:** `notes` and `userId` in `ProAppointment`; one function for the label and the text; one component,
  `BookingNote`, used by the page and the panel.

## 8. Tests (each watched red on committed code)

| Test | The change that must turn it red |
|---|---|
| « Détails » shows the whole note and « Note du client »; « Note du salon » on a manual booking | remove the block; one label for both |
| Blank note: no block, no mark | drop the trim |
| The note is above « Accepter », and stays in every status | move it below; draw it only while the booking is pending |
| 500 characters with line breaks, and one very long word, at 200 % on 360 dp: nothing cut, nothing overflows | `maxLines: 3` |
| « Ma journée »: the mark, its spoken label, never the text; the sheet's line opens the booking and loses no line without a « … » | remove the mark; draw the text; keep the line breaks |
| A Collaborateur reads it on their own booking of another day, whose name is hidden, and on « Votre planning » | hide it with the name; hide the mark from them |
| Website: the page and the panel show it whole; « Journée » marks it; its text is never HTML | remove each |
| Website at 320 px and 200 % text; axe | `truncate` |
| Server, unchanged, pinned: the three reads carry the note to its salon; a Collaborateur only their own; nothing after erasure; no notification carries it | add it to the mask; put it in a push |
| The policy says the salon sees the notes | the old sentence |

**Goldens**, made on Linux and each one looked at: « Détails » with a client's note at 1× and 2×, with a salon's note;
« Ma journée » with the mark, and its long press, at 1× and 2×. **Seven new pictures; none of the 152 others changed.**

## 9. Rollout

1. The owner's answers.
2. **One pull request:** the app, the website, the policy, the tests, the documents.
3. **It is merged only on the owner's word, after Apple has answered about MyWeli 0.0.1** (the policy page is opened by
   that app) **and after the Android build is cut from `main`.**
4. The merge puts the website online: the policy is read back on `myweli.com`, and the owner opens a booking with a
   note in the Pro website.
5. Salons get it in the app with the next MyWeli Pro build. Older versions stay as they are.

## 10. Found on the way, not changed here

- **(B20.7) The console's dispute answer still carries the note**, the client's number and the proof's key, though decision 401
  took notes out of the admin answers. Nothing draws it. A server change, after Apple's answer.
- **(B22.3) The day phone numbers can be verified again, a client could read « Note du salon ».** The server sends a
  client the bookings typed by a salon with their verified number, with their note (OBSERVED on the in-memory
  server). No number is verified today, so nobody receives one. To repair before that day.
- **(B12.20) The client app's note has no 500-character limit**, nor does the server.
- **« Détails » in MyWeli Pro does not say which services were booked.** The website does.

## 11. Definition of done

- [x] §0 answered, recorded in [BACKLOG.md](../BACKLOG.md) (B12.19, decisions 471–475).
- [x] App: `analyze` 0. Website: lint, types, tests. The full suites of the three packages: CI, on the pull request.
- [x] Each test of §8 watched red: 42 breaks, one at a time, on the committed code (21 app, 16 website, 5 server).
- [x] Seven new pictures, each looked at; none of the 152 others moved.
- [x] An independent review of the build: nine points, one left to B20.7, the others corrected.
- [x] Contract, threat model (T94), SYSTEM §11.1, the false line of the parity audit.
- [x] One French entry in `docs/roadmap/entries/`, 🟡.
- [ ] Merged, on the owner's word, after Apple's answer (§9). **The legal pages' date is set again to that day**
  (`web/lib/legal.ts` and `infra/legal/registration-manifest.json`, together).
