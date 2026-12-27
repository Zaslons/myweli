# « Détails » names the booked services

| | |
|---|---|
| **Module** | `journal` ([MODULES.md](../MODULES.md)). MyWeli Pro and its website. **No server change** |
| **Status** | **Approved 2026-12-27, « Approve as recommended »** (decisions 476–480 of [BACKLOG.md](../BACKLOG.md)). Built in one pull request, **not merged**: it comes after PR #1041, on the owner's word (§9) |
| **Owner** | the project owner: the answers, the merge |
| **Last updated** | 2026-12-27 |
| **PRD ref / phase** | FR-PRO-BOOK-001 · V1 |
| **BACKLOG item** | B12.21 · follow-ups B12.22, B12.23, B12.24 |
| **Skills checked** | myweli-dev-guardrails, myweli-verification-guardrails; at the build, myweli-web-guardrails too · [SYSTEM.md](SYSTEM.md) §4, §11.1, §13.3, §17 |
| **Related** | [salon-sees-booking-note.md](salon-sees-booking-note.md) (the same page, [PR #1041](https://github.com/Zaslons/myweli/pull/1041)) · [client-phone-for-salon.md](client-phone-for-salon.md) (the same page) · [pro-revenue-analytics.md](pro-revenue-analytics.md) §3.3, §8.1 (the names kept with a booking) |

OBSERVED = run on 2026-12-27, on PR #1041's branch (`52544379`). Nothing in it changes what §2 says of `main`
(`cb6187b8`). The temporary tests are not kept.

## 0. The defect, and five questions — answered 2026-12-27: « Approve as recommended »

A salon opens a booking in MyWeli Pro. The page says who comes, when, and for how much. **It never says for what.** The
Pro website does, with a fault of its own: **a service the salon deleted since is left out without a word**, so a
booking of two services shows one.

| # | Question | Recommended, and approved (decisions 476 to 480, in this order) |
|---|---|---|
| 1 | Where on « Détails »? | **Right under « Date et heure »**, before the note and the phone: who, when, what (§3.1) |
| 2 | The salon renamed the service since: which name? | **Today's name**, as on the website, in the client's app and in « Revenus » (§3.2) |
| 3 | The salon deleted the service since: what do we show? | **The name it had when it was booked.** « Prestation supprimée » only for a booking made before 26 November 2026, which kept no name (§3.2) |
| 4 | Repair the Pro website in the same pull request, with the same rule? | **Yes** (§3.4). Its page, its journal panel and its lists |
| 5 | « Ma journée », « Calendrier » and the list say « 1 prestation » or « 1 service ». Name the services there too? | **Yes, but next, on its own** (B12.22). It changes the layout of three screens |

## 1. Goal & scope

**User stories:**
1. As a salon, I read what was booked before I accept.
2. As a Collaborateur, I read what I will do for my next client.
3. As a salon, I still know what was booked after I cleaned up my list of services.

**In scope:** « Détails » in MyWeli Pro; the Pro website's booking page, journal panel and booking rows.

**Out of scope:**
- **The server.** It already sends what is needed (§2).
- **Each service's price and duration.** The booking keeps them; the website shows neither, and « Prix total » is there.
- **The day's cards, the calendar and the list in the app** (question 5).
- **The client's side** (§10).

## 2. What is true today

| Fact | How it was checked |
|---|---|
| « Détails » draws no service name and no count | OBSERVED: the page opened with a booking of two services; every text on it listed |
| Each booking made since 26 November 2026 keeps its services' names (`serviceLines`, live in production since that day). The three reads the salon's screens use send them: the list, the day, the one booking | OBSERVED on the in-memory server for the day and the one booking; read for the list, which sends the same rows |
| They stay after a rename and after a deletion | OBSERVED, same test |
| A Collaborateur gets them on their own bookings, on any day | OBSERVED, same test |
| **The app throws them away:** `Appointment` does not read the field | OBSERVED |
| **A Collaborateur may not read the salon's list of services** (`GET /providers/{id}/services` is refused). A page that loaded it would fail for them | OBSERVED |
| The app already holds the salon and its services in memory, for every role: they come with the salon's own read (`GET /me/provider`), at each start and each change of salon | OBSERVED for an owner; read for the other roles, who get the same answer |
| That copy is not read again when a service is renamed in the app | Read: `service_form_screen.dart` |
| A service can be deleted while bookings use it | Read: `deleteService` has no check |

**The Pro website today** (OBSERVED, one booking opened in each place):

| The booking's services | Booking page | Journal panel | Rows (« Aujourd'hui », « Rendez-vous ») |
|---|---|---|---|
| all exist, one was renamed | today's name | today's name | today's name |
| two, one deleted since | **the other one only** | the other one, and **a raw code** (`svc_17342_9`) | **the other one only** |
| one, deleted since | « — » | **a raw code** | **nothing** |

## 3. Design

### 3.1 The block, in the app

Between « Date et heure » and « Note du client », in the page's own style: the title « Prestations », then **one
service per line**, in the order they were booked.

```
Date et heure
mercredi 11 mars 2026 à 14:00

Prestations
Tresses africaines avec rajouts et
perles
Coupe

Note du client
Allergie à l'ammoniaque.
```

- **Above « Téléphone »**, whose read can still change its height: the names do not move under a finger.
- **There at once.** Opened from the day or a list, the row already carries the names. No request, so no new loading
  or error state.
- The title stays « Prestations » for one service, as on the website and in the client's app.
- A screen reader hears the title, then each service.

### 3.2 Which name (one rule, for the app and the website)

For each booked service, the first line that applies:

| | The service | What is shown |
|---|---|---|
| 1 | still exists, on sale or not, renamed or not | **today's name** |
| 2 | was deleted since | **the name kept with the booking**, alone |
| 3 | was deleted since, on a booking made before 26 November 2026 | **« Prestation supprimée »** |

- This is the rule « Revenus » already follows for one booking (pro-revenue-analytics.md §3.3, approved on
  2026-11-25), so the salon reads the same name on both screens.
- **Never a code, never a silent gap:** as many names as services booked.
- The same service booked twice is two lines.

**One case more.** The app starts and its read of the salon fails, or the salon it holds is not the booking's: it does not
know today's names. It shows the kept names. On a booking that kept none, it says « 2 prestations »: it cannot say that
they were deleted. The website follows the same rule, and does not meet the case: it shows no booking before it has read
the salon.

**After a service is saved or deleted in the app,** the app reads the salon again, as it already does after « Profil du
salon », and after any read already out, whose answer may be older than the change. Without it, « Détails » would show the
old name until the next start. It reads it even when they left the form before the answer came.

- **The known limit:** a rename made on another phone or on the website is seen at the app's next read of the salon (a
  start, a change of salon, a change in « Services »). Until then « Détails » says the older name, even on a booking made
  since. It is the same service under the name it had.
- **If they change salon while that read is out,** its answer is about the salon they left, and changes nothing. Before,
  it replaced the new salon's data, and the app said « Impossible de charger votre salon ».

### 3.3 Long names, large text

- **Nothing is cut.** A name wraps under itself; 4 dp part two services.
- **Checked on a preview at 360 dp**, at 100 % and 200 %: a name has 280 dp.
- **Three real words are wider than that at 200 %:** « Dermopigmentation » (292), « Hydradermabrasion » (289),
  « Photorajeunissement » (312). They would break inside the word. **When one word does not fit, the names take the next
  body size down** (`bodyMedium`), where all three fit (250 to 270). « Téléphone », on the same page, already does this.
- A longer word still, with no space, breaks inside the card and is not cut.
- **On the website,** names that do not fit beside their label drop under it, as « Téléphone » does. In the rows, the
  status and the price go under the names when both do not fit side by side (WEB-SYSTEM §9, rule 1).

### 3.4 The website

Same place as now, « Prestations » above « Total », names separated by commas. What changes is the rule of §3.2, in the
three places that name services: the booking's page, the journal's panel (« Journée » and « Semaine »), the rows of
« Aujourd'hui » and « Rendez-vous ».

### 3.5 States

| State | « Détails » |
|---|---|
| Loading with nothing known, failed, « Rendez-vous introuvable » | as today |
| Opened from a row, the read still out or failed | the names are there |
| After « Accepter », « Client arrivé », « Terminé » | the names stay |
| A booking with no service (the server refuses to make one) | no block; « — » on the website, as today |

## 4. Who reads it

The people who read the booking today: the whole team that sees the whole journal, and a Collaborateur on their own
bookings. The names were already sent to them. **Nothing new leaves the server.**

A service name is what the salon typed. It is drawn as text, never as HTML.

## 5. Contract, data

- **Contract:** none changes. `Appointment.serviceLines` is already in `openapi.yaml`.
- **Data:** none. No migration.

## 6. Architecture

- **App.** `Appointment` reads `serviceLines` (the service and its kept name). One pure function gives the names of a
  booking from the booking and the salon's services. One widget, `BookingServices` (`lib/widgets/pro/`), catalogued in
  SYSTEM §11.1. Today's names come from the salon the session holds (`ProAuthProvider.activeSalon`), and only when it is
  the booking's own salon; never from `ProServiceProvider`, whose read a Collaborateur is refused.
- **Website.** `serviceLines` in `ProAppointment`; one function, used by the three places.
- **One list of cases for both:** `docs/design/fixtures/booked-service-names.json`, read by the app's tests and the
  website's, so the two cannot drift.
- **The mock salon** keeps the names with its bookings, as the server does: delete a service there, and « Détails » still
  names it. (The plan was to add a booking with a deleted service. It would have moved the pictures of three other screens.)
- `Appointment` is shared with the client app: no client screen reads the new field.

## 7. Performance

No request on the page. One after a service is saved or deleted: the app's usual read of its salon (`GET /me/provider`).

## 8. Tests (each watched red on committed code)

| Test | The change that must turn it red |
|---|---|
| The shared cases (exists, renamed, off sale, deleted, deleted before 26 November, twice the same, nothing known), app and website | the kept name first; a deleted service left out; the code shown |
| « Détails » names both services, in order, one per line, under « Date et heure » and above the note | remove the block; join them on one line; move it |
| They show from the row while the read is out, and after it failed | draw them only once read |
| They stay after each action of the page | lose the field in `copyWith` |
| A Collaborateur sees them, and the page asks for no list of services | load `ProServiceProvider` |
| The salon in memory is another one: its names are not used | drop the check |
| After a rename or a deletion, « Détails » follows in the same session, even when an older read of the salon was out, or when they left the form before the answer | remove the second read; join the read already out; read again only if the form is still there |
| A read of the salon they left changes nothing in the new one, a refusal included | drop the check on the salon |
| The three long words at 200 % on 360 dp: no break inside a word, nothing cut, no overflow | keep `bodyLarge`; `maxLines: 1` |
| Website: page, panel, rows; as many names as services | each of today's three faults, put back |
| Website at 320 px and 200 % text | `truncate` |

**Goldens**, made on Linux (`gh workflow run goldens.yml`) and each one looked at: « Détails » with two services, one
long and one deleted since, at 100 % and 200 %; one of the three long words at 200 %. **Eight existing pictures of this
page will also change**, because they gain the block: five of « Téléphone », three of the note. No other may move.

## 9. Rollout

1. The owner's answers.
2. **One pull request:** the app, the website, the tests, the documents. It is built on PR #1041's branch, which edits
   the same page, and is **merged after it**. PR #1041 waits for Apple's approval of MyWeli 0.0.1.
3. No page that the client app opens is touched, and the server is not deployed.
4. It is merged only on the owner's word. The merge puts the website's part online: the owner opens a booking there.
5. Salons get it in the app with the next MyWeli Pro build.

## 10. Found on the way, not changed here

- **(B12.22) « Ma journée », « Calendrier » and the list only count:** « 1 prestation » on one, « 1 service » on the
  others. From « Ma journée » a salon can accept without opening the booking, so without knowing for what.
- **(B12.23) A client loses a deleted service too.** The server leaves it out of the names it sends the client
  (`serviceNames`; the contract says so). If it was the only one, the client's page has no « Prestations » at all. A
  server change, after Apple's approval of 0.0.1. « Avis » has the same fault, on the server too: a review written after the service
  was deleted does not name it.
- **(B12.24) The same late answer, in another place.** After a refusal, the app checks that the person is still a member
  (`checkMembershipAlive`). If they change salon during that check, its answer replaces the new salon's data. Older than
  this change, which does not make it more likely.

## 11. Definition of done

- [x] §0 answered, recorded in [BACKLOG.md](../BACKLOG.md) (B12.21, decisions 476–480).
- [x] App: `analyze` 0. Website: lint, types, contract. The full suites of both, run on the Mac on 2026-12-27. CI runs once
      the pull request points at `main`: it does not for one built on another branch.
- [x] Each test of §8 watched red, on committed code: 28 faults in the app, 25 on the website (6 of them in a browser).
- [x] The three new pictures and the eight changed ones looked at; no other moved.
- [x] SYSTEM §11.1, this spec's status, one French entry in `docs/roadmap/entries/`, 🟡.
- [ ] Merged, on the owner's word, after PR #1041.
