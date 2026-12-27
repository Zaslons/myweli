# The day, the calendar and the list name the booked services

| | |
|---|---|
| **Module** | `journal` ([MODULES.md](../MODULES.md)). MyWeli Pro, the app only. **No server change, no website change** |
| **Status** | **Approved 2026-12-27, « Approve as recommended »** (decisions 481–484 of [BACKLOG.md](../BACKLOG.md)). Built in [PR #1044](https://github.com/Zaslons/myweli/pull/1044), **not merged**: it comes after PR #1042, on the owner's word (§9) |
| **Owner** | the project owner: the answers, the merge |
| **Last updated** | 2026-12-27 |
| **PRD ref / phase** | FR-PRO-BOOK-001 · V1 |
| **BACKLOG item** | B12.22 (decision 480) · follow-up B12.25 |
| **Skills checked** | myweli-dev-guardrails, myweli-verification-guardrails · [SYSTEM.md](SYSTEM.md) §11.1, §13.3, §13.4, §17 |
| **Related** | [pro-booking-names-services.md](pro-booking-names-services.md) (which name is shown; [PR #1042](https://github.com/Zaslons/myweli/pull/1042)) · [app-pro-client-name-legibility.md](app-pro-client-name-legibility.md) §4.3 (the card of « Ma journée ») · [salon-sees-booking-note.md](salon-sees-booking-note.md) §3.3 (its marks) |

OBSERVED = run on 2026-12-27, on PR #1042's branch (`f2be2ab8`): the three screens drawn at 360 dp, at 100 % and 200 %
text, with bookings of one, two and five services. « Proposed » is a prototype drawn the same way. It is not kept.

## 0. The defect, and four questions — answered 2026-12-27: « Approve as recommended »

« Ma journée » says « 1 prestation », « Calendrier » and the list say « 1 service ». None says which one. From « Ma
journée » a salon can accept a booking without opening it, so without knowing for what.

| # | Question | Recommended, and approved (decisions 481 to 484, in this order) |
|---|---|---|
| 1 | How many services does a card name? | **All of them**, one after the other with commas: « Coupe, Coloration, Soin du visage ». Five services take two lines at normal text size. Nothing is hidden, so the salon knows what it accepts (§3.1) |
| 2 | With large text, the cards of « Calendrier » and the list are broken today: words and prices are cut, a client's name disappears (§2). Move the status down, beside the price, so that everything fits? | **Yes.** There is no room for a service's name otherwise (§3.3) |
| 3 | « Calendrier » does not say **who** comes. Add the client there, with the same card as the list? | **Yes.** The round calendar icon goes away. Each card is 40 dp taller at normal text size (§3.3) |
| 4 | Sometimes the app can only show a number (§3.2). Which word, on the three screens? | **« prestation »**, the word of « Détails », of « Revenus » and of the website |

## 1. Goal & scope

**User stories:**
1. As a salon, I read on the day what was booked, before I accept.
2. As a Collaborateur, I read on my day what I do next, without opening each booking.
3. As a salon, I read who comes, and for what, in the calendar too.
4. As a person who reads large text, I read whole words, whole names and whole prices.

**In scope:** the booking's card on « Ma journée » (« Votre planning » for a Collaborateur), « Calendrier » and « Liste ».

**Out of scope:**
- **The website.** Its rows already name the services (decision 479).
- **The long press and the swipe of « Ma journée ».** They start from the card, which now says what was booked.
- **Prices and durations of each service.** The card has the total; « Détails » is one tap away.
- **« Services » as the name of the salon's menu** and of its form. Only the count of a booking changes its word.

## 2. What is true today (OBSERVED)

| | At 100 % | At 200 % |
|---|---|---|
| « Ma journée » | the client, « 2 prestations », the status | the same, whole |
| « Calendrier » | the time, « 2 services », the price, the status. **No client** | « 1 servic / e », « 2 servi / ces », **« 180 00 / 0 FCFA »** |
| « Liste » | the date, the client, « 2 services », the price, the status | the date on four lines; « Jean Kou… »; **the client's name gone** beside « · 1 absence » |

- **Why:** on « Calendrier » and « Liste » the status stands beside the text and takes its width. At 200 % on 360 dp it
  leaves about 100 dp on « Calendrier » and 155 on the list.
- **No test saw it:** the large-text test opens « Calendrier » on a day with no booking, and the list with no client who
  has an absence. A name cut after 8 letters is allowed by the general rule.
- The three screens already hold the names: the kept ones come with each booking, today's with the salon the session
  holds (PR #1042).
- A service's name has no maximum length, in the app or on the server, and neither has the number of services in a booking.

## 3. Design

### 3.1 The names

- **Where the count was, all of them, separated by commas,** in the order they were booked, as on the website's rows.
- **Never cut, no « … », no « + 2 ».** The line wraps.
- Which name: `bookedServiceNames`, the rule of decisions 477 and 478. No second rule.

| Tried at 360 dp | A card with 5 services, « Ma journée » | |
|---|---|---|
| **All, with commas** (proposed) | 116 dp at 100 %, 284 at 200 % | names the five |
| One per line, two then « et 3 autres » | 132 dp, 220 | hides three, and is taller at 100 % |
| With commas, two then « et 3 autres » | 100 dp, 220 | hides three to save one line at 100 % |

- Ten services would take 4 lines at 100 % and 9 at 200 % on « Ma journée ». It is rare: the sum of their durations must fit in a day.
- **Not « + 2 » in any case:** « Coupe + Rasage » is a real kind of name, and « Coupe + Rasage + 2 » says nothing clear.
- **The known limit:** a name that holds a comma (« Coupe, brushing ») reads as two. « Détails » gives each its own line.

### 3.2 When the app has no name

The same cases as on « Détails » (pro-booking-names-services.md §3.2):

| The case | The card says |
|---|---|
| the service was deleted since | the name kept with the booking |
| deleted since, on a booking made before 26 November 2026 | « Prestation supprimée » |
| the app could not read its salon, and the booking kept no name | « 2 prestations » |
| a booking with no service (the server refuses to make one) | no line |

### 3.3 The cards

**« Ma journée »:** the card stays as it is; the names take the place of the count.

```
10:00   Mariam Traoré
11:00   Tresses africaines avec
        rajouts et perles, Manucure
        [En attente] [1 absence]
```

**« Calendrier » and « Liste »: one card for both.** The only difference is its title: the time on « Calendrier », the
date and the time on the list.

```
mercredi 11 mars 2026 à 12:00
Mariam Traoré
Tresses africaines avec rajouts et
perles, Manucure
45 000 FCFA     [En attente] [1 absence]
```

- The status and the absences go beside the price, and under it when both do not fit. Nothing stands beside the text, so
  the date, the client and the names have the whole card.
- The absences become a chip, as on « Ma journée »: grey for one, red from two.
- The round icon of « Calendrier » goes away: it only repeated the status's colour.
- « Calendrier » shows nothing new to anyone: the list is the tab beside it, on the same page and the same read.

**The height of a card** (its margin not counted), with one short service and with five:

| | « Ma journée » | « Calendrier » | « Liste » |
|---|---|---|---|
| 100 %, today → proposed | 100 → 100, 116 | **84 → 124, 144** | 124 → 124, 144 |
| 200 %, today → proposed | 156 → 156, 284 | 228 → 204, 328 | 328–368 → 252, 376 |

### 3.4 Large text, and the narrow column of « Ma journée »

- Beside the time, the text has 236 dp at 100 % and **195 dp at 200 %**.
- **Three real words are wider than that at 200 %:** « Dermopigmentation » (219), « Hydradermabrasion » (217),
  « Photorajeunissement » (235). They would break inside the word.
- **The card already has the answer for a client's long name:** the time goes above, and the text takes the whole card
  (293 dp). The same measure now looks at the services' names too. No smaller text size.
- On « Calendrier » and « Liste », a line has 296 dp; the widest of the three takes 270.
- A longer word still, with no space, breaks inside the card and is not cut.

### 3.5 States

No new request, so no new loading, empty or error state. The names are in the rows that the three screens already read.
A service renamed or deleted in the app shows on the three as soon as the app has read its salon again (PR #1042 §3.2).

### 3.6 Screen readers

« Calendrier » and « Liste »: each card is one button, read in the drawn order: the time, the client, the services, the
price, the status, the absences. « Ma journée » reads as today, with the names in place of the count.

## 4. Who reads it

The people who read these screens today. Nothing new leaves the server, and the names are drawn as text.

**One effect to know:** on « Ma journée » the service now stands beside the client's name, and a phone on the counter can
be read by the next client. The website's « Aujourd'hui » already shows both. The client's **note** stays hidden there
(decision 471).

## 5. Contract, data

None changes. No migration.

## 6. Architecture

- **One function gives the names of a booking for the salon the session holds.** `BookingServices` (« Détails ») checks
  today that the salon is the booking's own. That check moves beside `bookedServiceNames`, and the four places use it.
  Names never come from `ProServiceProvider`: a Collaborateur is refused its read.
- **One widget, `ProBookingCard`** (`lib/widgets/pro/`), for « Calendrier » and « Liste », in place of their two private
  cards. In SYSTEM §11.1.
- « Ma journée » keeps its own card, whose shape and colours are its own.

## 7. Performance

No request. The names are read from memory, and only the cards on screen are measured.

## 8. Tests (each watched red on committed code)

| Test | The change that must turn it red |
|---|---|
| Each of the three screens names one, two and five services, in the order they were booked | put the count back; cut the list |
| Renamed, deleted, deleted with no kept name, nothing known: each screen follows the rule | read `salon.services` directly |
| The salon in memory is another one: its names are not used | drop the check |
| After a rename in the app, the three screens follow | read the salon once instead of watching it |
| No screen says « service » for a count | put « service » back |
| « Calendrier » names the client | remove the line |
| A Collaborateur's day names the services, and asks for no list of services | load `ProServiceProvider` |
| At 360 dp and 200 %, on the three screens: no break inside a word or a price, no name cut, no overflow; with « Photorajeunissement », « 180 000 FCFA » and « 1 absence » | put the status back beside the text; leave the services out of the measure |
| A card is one button, and says its lines in the drawn order | remove the card's own tap |

**Goldens**, made on Linux (`gh workflow run goldens.yml`) and each one looked at. **New:** the three screens with the
five bookings of §2, at 100 % and 200 % (six). **Seven existing pictures change** (OBSERVED, by drawing them with and
without the prototype): `pro_journal_day` and its 200 %, the four `pro_journal_note…`, `pro_appointment_list_w360`. No
other may move.

## 9. Rollout

1. The owner's answers.
2. **One pull request**, on PR #1042's branch, which holds the naming rule. It is **merged after it**, and PR #1042 comes
   after PR #1041, which waits until Apple has approved MyWeli 0.0.1. If both are merged by then, it starts from `main`.
3. CI only runs on a pull request aimed at `main`, so until then the app's whole suite runs on the Mac, in one piece.
4. It is merged only on the owner's word. Nothing to deploy: salons get it with the next MyWeli Pro build.

## 10. Found on the way, not changed here

- **(B12.25) A client's card lists their visits without saying what was done.** « Historique des visites » shows the date,
  the price and the status. Read in the code, not run.

## 11. Definition of done

- [x] §0 answered, recorded in [BACKLOG.md](../BACKLOG.md) (B12.22, decisions 481–484).
- [x] `analyze` 0, format clean, the whole suite green, in one piece (8,145 passed, 2026-12-27). CI has not run (§9, 3).
- [x] Each test of §8 watched red, on committed code (20 faults, all caught).
- [x] The six new pictures and the seven changed ones looked at; no other moved.
- [x] SYSTEM §11.1, this spec's status, one French entry in `docs/roadmap/entries/`, 🟡.
- [ ] Merged, on the owner's word, after PR #1042.
