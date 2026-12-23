# A salon can reach the client who booked — the number on the booking

| | |
|---|---|
| **Module** | `journal` and `clients` ([MODULES.md](../MODULES.md)). Backend (`GET /appointments/{id}` for a salon, the contract); MyWeli Pro and its website (the booking page); MyWeli, client (« Confirmer »); the privacy policy |
| **Status** | **Approved 2026-12-03** (§11, decisions 317–321). Written the same day on the owner's « Yes, write the spec », read by an independent reviewer told to refute it, then redesigned (§15). Merged 2026-12-03 (#960, `8f43740c`). **PR A, the server and the website, is live** since 2026-12-03 (§16.6): #962 (`35eede80`), the policy read back on myweli.com, then the server (`myweli-api-00070-6ch`). Seen live: a walk-in's number on the Pro website. **Not seen yet: a client's own number on a real booking, and its line in the audit trail.** **PR B, the two apps, is merged** (§17; #965, `08841bcb`, 2026-12-03) and reaches people with the next builds. Left: that read, and a real call from a real phone |
| **Owner** | the project owner: the answers, each merge, the production deploy |
| **Last updated** | 2026-12-03 |
| **PRD ref / phase** | FR-PAY-005 (refunds are between the salon and the client: « Myweli surfaces the policy **and the contact** »), FR-PRO-BOOK-001, FR-PRO-BOOK-004 · V1 |
| **BACKLOG item** | B0.10, decision 297 ([consumer-store-packet.md](consumer-store-packet.md) §3.5, §12 Q1 (a)) |
| **ROADMAP entry** | [2026-12-03-client-phone-for-salon-spec.md](../roadmap/entries/2026-12-03-client-phone-for-salon-spec.md) |
| **Skills checked** | myweli-backend-guardrails, myweli-dev-guardrails · [SYSTEM.md](SYSTEM.md) §12, §13.2, §13.3 · [BACKEND.md](../BACKEND.md) §3, §7 |
| **Related** | [clients-c1.md](clients-c1.md) (the card, T49, the audit) · [mobile-a13-copy-and-breaks.md](mobile-a13-copy-and-breaks.md) §3 (the client's name on a booking) · [team-access-r4-role-shaped-app.md](team-access-r4-role-shaped-app.md) (the off-day mask) · [phone-leftovers.md](phone-leftovers.md) §8 (a guest card's number) · [consumer-privacy-truth.md](consumer-privacy-truth.md) |

OBSERVED = read in the code at `main` `3c3d36f5` (2026-12-03). INFERRED = reasoned from it. UNVERIFIED =
not checkable from the repository.

## 0. In one paragraph

MyWeli asks every client for a phone number and will not sign them in without one. It says why: « Le salon
l'utilise pour vous contacter au sujet de vos rendez-vous. » **No booking has ever carried it to a salon.** The
client card copies a number only when it is verified, which nothing can do while SMS is off. This spec makes
the sentence true, by decision 297:
- the salon sees the number its client gave, **on that client's bookings only**, marked as **not verified**;
- it is sent **one booking at a time**, when someone opens it, and each read is recorded. It is in no list;
- it is **read live from the client's account**, never copied: it follows the client's edits and disappears
  with the account;
- it stops being sent **30 days after the appointment** (§11 Q1);
- client cards keep their rule: a verified number, or one the salon typed (T49).

## 1. Goal & scope

**The salon's need.** The client is late, or absent, or the hairdresser is ill and the slot must move. The
client cancelled in time and is owed the deposit, which only the salon can send back (FR-PAY-005). A phone
call or a WhatsApp message is how this is done in Côte d'Ivoire.

**User stories:**
1. As a salon, I open a booking made in the app and call the client in one tap.
2. As a salon, I see that the number was not verified, so I check who I am speaking to before I say anything
   about the appointment.
3. As a Collaborateur, I can call **today's** client, and nobody else's.
4. As a client, I see which number the salon will use before I confirm, and I can correct it.
5. As a client, my number leaves the salons' screens when I change it, when I delete my account, and some time
   after the appointment.

**In scope:**
- **The server:** a salon may read one of its bookings, with the client's contact, its window, its mask, its
  audit line and its contract.
- **MyWeli Pro's booking page:** a « Téléphone » block, for app clients **and** for walk-ins; and the page's own
  loading, error and retry, which it lacks (§2, §3.5).
- **The Pro website's booking page:** the same block.
- **The client app's « Confirmer »:** the number, shown back (§11 Q3). The website already asks for it there.
- **The privacy policy** (§3.6, §11 Q4).

**Out of scope, and why:**
- **The client card.** It keeps a verified number or one the salon typed. Copying an unverified one there
  would let anyone claim a guest's card by typing its number (T49).
- **Verifying numbers.** It waits for SMS, which waits for the company's registration. When it comes, this
  field already says « verified » and the mark goes away by itself.
- **Messages from MyWeli.** Nothing here sends anything.
- **The number in lists, the journal, searches, exports, e-mails or push notifications.** None gains it.

## 2. What the code does today

`be/` is `backend/lib/src/`, `m/` is `mobile/lib/`.

| Fact | Where |
|---|---|
| The app and the website require a number after any sign-in, with the sentence above | `m/screens/auth/login_screen.dart:541`, `web/components/auth/LoginOptions.tsx:159` |
| A booking by a client stores `clientPhone: null`. The field means « the number the **salon** typed » | `be/appointments/booking_service.dart:315`, `:418` |
| `clientPhone` is a **key**, not a display field. It finds the guest's card, counts absences, builds the card's history and the revenue pages' names. The Pro app reloads an open card on it | `be/clients/clients_service.dart:563`, `:624`, `:645`; `be/analytics/revenue_analytics_service.dart:205`; `m/providers/pro_clients_provider.dart:239` |
| A linked client's card copies the number only when it is verified, only when the card is **created**, and only if no guest card holds it | `be/clients/clients_service.dart:457-473` |
| The number is canonical E.164 when written (`PATCH /me`), with the country's length. Two accounts may give the same one | `backend/routes/me/index.dart:54`, `be/validators.dart:17`, `be/db/migrations.dart:518` |
| **`GET /appointments/{id}` is the client's own read.** A salon gets a 403 | `backend/routes/appointments/[id]/index.dart` |
| So both Pro booking pages read the salon's **whole** list and look for the booking in it. The list is not paginated | `m/screens/provider/appointments/pro_appointment_detail_screen.dart:60-95`, `web/lib/api/pro.ts:403`, `backend/routes/appointments/index.dart:125-132` |
| **The Pro app's booking page has no loading and no error state.** When the read fails, its list is emptied and the page draws an invented booking: « Client », « En attente », with « Accepter » and « Rejeter » | `m/providers/pro_appointment_provider.dart:94-103`, `m/screens/provider/appointments/pro_appointment_detail_screen.dart:90-103` |
| That page shows no number at all, not even a walk-in's. A Collaborateur is sent today's walk-in number (T40) and has nowhere to read it | same file, `:105-260` |
| The Pro website's page shows a walk-in's number as plain text, ungrouped, with no way to call | `web/components/pro/ProAppointmentDetailClient.tsx:316` |
| The client card has « Appeler » and « WhatsApp » on both surfaces, and each read of it is audited (`clients.view`) | `m/screens/provider/clients/client_detail_screen.dart:337-352`, `web/components/pro/ClientCardClient.tsx:280-296`, `be/clients/clients_service.dart:178-183` |
| The website's booking asks « Numéro pour que le salon vous contacte », prefilled, editable and **required**. The app's « Confirmer » shows no number and accepts a client who removed theirs (« Modifier le profil » takes an empty one) | `web/components/booking/BookingFlow.tsx:448`, `:612`; `m/screens/booking/booking_confirmation_screen.dart`; `m/screens/profile/edit_profile_screen.dart:44` |
| The policy says the salon's card holds the phone, which is not always true (B3's F2). It says nothing of the number on a booking, and lists only technical providers under « Qui d'autre les reçoit » | `web/app/politique-confidentialite/page.tsx:145`, `:164`, `:239-241` |

## 3. Design

### 3.1 One booking, read by its salon

`GET /appointments/{id}` answers a salon too, by the caller's role, as `GET /appointments` already does.

- **A client:** unchanged, to the byte.
- **A salon (`role=provider`):**
  - the booking is looked up, then the caller's scope **in that booking's salon**
    (`journalScope(manage: false)`). A booking opened from another salon's notification needs no selection;
  - not a member there, or a Collaborateur whose booking it is not: **403**, as today. An unknown id: 404, as
    today;
  - the answer is the row the list gives (`enrichForProvider`), plus `clientContact` (§3.2), masked off-day for
    a Collaborateur (§3.4);
  - `Cache-Control: private, no-store`.
- **An administrator:** 403, as today.

**Why not put the number in the list.** That was the first draft (§15). The list is the salon's whole history in
one answer: one request would give one employee every client's number, unrecorded. The client base, which holds
less, is served 50 at a time and audited. One booking at a time fits how the number is used, and it is the read
the two pages needed anyway.

### 3.2 `clientContact`

```json
"clientContact": { "phone": "+2250700000101", "verified": false }
```

- **Present** only when all of these hold:
  - the booking is an account's (`userId` is not `manual`);
  - that account still exists and has a number;
  - the appointment is ahead, or at most 30 days behind (§3.3);
  - the reader may see it (§3.4);
  - the salon is not suspended by MyWeli.
- **Absent** otherwise. Never `null`, never an empty string.
- **Read from `users` at each request.** Nothing is copied: no migration, no second place to erase.
- **Only in this answer.** Not in the list, the journal, the card, its visits, the revenue pages, nor in the
  answers to « Accepter », « Reprogrammer » and the others.

**Why not fill `clientPhone`:** it is a key (§2). An unverified number there would join a stranger's guest card,
its absences and its history, which is what T49 forbids. And today's website would show it with no mark.

**Why an object:** the number and its « verified » must never be separated. One key to add, one key to strip.

### 3.3 The window

- The number is sent from the booking until **30 days after the appointment's date**, included, whatever the
  booking's status. A cancelled booking is the one whose deposit must be sent back; an absent client is the one
  to call.
- It follows the booking: moved to another day, the 30 days start from the new one.
- It is a duration from an instant, so no time zone enters into it.
- One constant, `kClientContactWindow`, beside the function that applies it.

**Two residuals, stated:**
- **A booking cancelled long ahead** keeps the number until its date plus 30 days. Salons take bookings up to a
  year ahead by default. Nothing stores when a booking was cancelled, so nothing can end the window sooner.
- **A salon can reopen a window** by moving forward an old booking it never closed. The client is told of the
  move, the read is recorded with the person's name, and the number shown is the account's current one.
  Refusing the move would be a new rule on the salon's calendar, for a case that leaves a trace.

### 3.4 Who sees it

| Role | `clientContact` |
|---|---|
| Propriétaire, Gérant, Réception | any booking of the salon, inside the window |
| Collaborateur | their own bookings, **today only**: `maskContactsOffDay` strips it with the name and `clientPhone` |
| A salon suspended by MyWeli | never. The booking itself still opens |
| Another salon, another client, the public | never |

No new capability. **Each answer that carries a contact writes one line to `provider_audit_log`**: action
`appointments.contact`, the person, the booking's id, never the number. It is the client card's rule (T46)
applied to the same data.

### 3.5 What people see

**MyWeli Pro, the booking page.** A « Téléphone » block under « Date et heure », in the page's own style (title,
then value):

```
Téléphone
+225 07 00 00 01 01
Donné par le client, non vérifié

[ Appeler ]  [ WhatsApp ]
```

| The number is | The line under it |
|---|---|
| an account's, unverified | « Donné par le client, non vérifié » |
| an account's, verified | « Numéro du compte client », the client card's words |
| a walk-in's, typed by the salon | none |

- **The number** is grouped and stays on one line (SYSTEM §13.3).
- **Two buttons**, the client app's own pair for calling a salon: secondary, with their icon, in a `Wrap` so
  they drop under each other at 200 %, 48 px high. « Appeler » is `callPhone`. « WhatsApp » opens the
  conversation and says « Impossible d'ouvrir l'application. » when nothing opens, which the client card's
  button does not do today; both use the same function afterwards.
- **No number: no block.**

**The page's own states**, which it lacks today (§2):

| State | What shows |
|---|---|
| Opened from a list or « Ma journée » | the booking at once, from the row already loaded; the block's line as a skeleton until the read answers |
| Opened cold (a notification, the client card, the revenue page) | the detail skeleton |
| The read fails, the booking is known | the booking stays; the block says « Numéro non chargé. » with « Réessayer » |
| The read fails, nothing is known | the page's error with « Réessayer » |
| Not this salon's, or gone | « Rendez-vous introuvable. », the website's sentence |
| After « Accepter » and the others | the row as today, the number kept |

The invented booking goes away, with its « Accepter » and « Rejeter ». The page no longer reads the whole list
to show one row.

**The Pro website, the booking page.** It reads the one booking too. The « Téléphone » row becomes the client
card's row: number grouped, « Appeler », « WhatsApp », and the same line under it. Its states exist already.

**The Pro website, the journal panel: unchanged.** A walk-in's number stays masked; an app client's is not
there. « Voir le rendez-vous » is right under it.

**The client app, « Confirmer ».** Above the notes, for someone signed in:

```
Le salon pourra vous joindre au
+225 07 00 00 01 01                                Modifier
```

- **« Modifier »** opens « Modifier le profil », and saving comes back here with the new number. It is read
  « Modifier le numéro », and is off while the booking is being sent.
- **The number has its own line**, so it never breaks inside a sentence.
- **Without a number** (removed in the profile): « Ajoutez votre numéro : le salon en a besoin pour vous
  joindre. » with « Ajouter ». « Confirmer » then answers with that line as its error instead of booking, as the
  website's required field does (decision of 2026-07-02). The button itself is never greyed out.
- **Signed out:** nothing. The line appears after the sign-in that « Confirmer » asks for.
- A typo is the likeliest wrong number and nothing else checks it. Showing it back is the only check until SMS.

**The phone step** keeps its sentence, true at last. « Non vérifié » on the client's profile stays.

### 3.6 The policy

Approved (decision 320), in `politique-confidentialite`. New words in bold:

1. **« Vos rendez-vous »** — date, salon, prestations, montants, et les notes que vous ajoutez à la réservation.
   **Le salon où vous réservez voit, sur ce rendez-vous, votre nom et le numéro enregistré sur votre compte,
   pour vous contacter. Le numéro n'apparaît plus sur le rendez-vous 30 jours après sa date, ni après la
   suppression de votre compte.**
2. **« Votre fiche chez le salon »** — nom, historique de visites, ainsi que les étiquettes et les notes que le
   salon rédige à votre sujet pour vous suivre d'une visite à l'autre. **Elle peut aussi contenir votre numéro,
   s'il était vérifié ou si le salon l'a saisi lui-même.** (« téléphone » quitte la liste.) This settles B3's F2.
3. **« Votre identité »** — Ces informations servent à créer et sécuriser votre compte**, et votre numéro à
   permettre aux salons où vous réservez de vous joindre**.
4. **« Qui d'autre les reçoit »** — **Les salons où vous réservez, pour ce que décrivent « Vos rendez-vous »,
   « Votre acompte » et « Votre fiche chez le salon ». Un salon peut vous appeler ou vous écrire, par exemple sur
   WhatsApp, avec sa propre application. À part eux, uniquement** des prestataires techniques…
5. The same section says « aucun numéro de téléphone ne part chez un opérateur de messagerie ». It is about
   MyWeli's own messages: « L'envoi est désactivé au niveau du serveur ; **nous ne transmettons** aucun numéro de
   téléphone **à** un opérateur de messagerie. »

6. On **`/suppression-compte`**, in what remains after a deletion: **« Ce qu'un salon a saisi lui-même** (un
   rendez-vous pris au comptoir, une fiche avec votre nom et votre numéro) n'est pas lié à votre compte et reste
   chez lui. Écrivez-nous pour le faire retirer. »

Both pages' date moves to the day of the merge (`LEGAL_UPDATED_AT`). The 30 days are pinned to the server's
constant by a test, as B2's 90 days are.

## 4. Contract (`docs/api/openapi.yaml`)

- `GET /appointments/{id}`: the two roles, the 403 and 404 of each, the header.
- `Appointment.clientContact`: an optional object, `required: [phone, verified]`, with §3.2's rules, and that
  this route alone sends it.
- No new path, parameter or error code.

## 5. Data model

None. No column, no index, no migration. `users` is read by primary key. `provider_audit_log` takes a new
`action` value in its existing column.

## 6. Architecture

- **The route** stays thin: it picks the client's read or the salon's by role.
- **A service method** does the salon's: scope, `enrichForProvider` for one row, the contact, the mask, the
  audit line. It takes its clock.
- **`maskContactsOffDay`** removes `clientContact` with the other two.
- **The website:** a `GET` on the existing `/api/pro/appointments/[id]` path, and the number's row extracted from
  the client card into one component used by both.
- **The app:** the booking page reads its booking through `ProServiceInterface`, with the mock doing the same
  (latency, failure, refusal); `Appointment.clientContact` is immutable, in `props` and `copyWith`, and parses
  to `null` when malformed; one widget, `BookingContact`, catalogued in SYSTEM §11.

## 7. Security

**T89, new: a client's number on a salon's booking** (`GET /appointments/{id}`, a salon's read).

| Threat | Answer |
|---|---|
| **I** — staff build a directory of app clients | One booking per request, each recorded with the person (`appointments.contact`). No list, search or export carries it. The window. A Collaborateur sees today's only. Nothing is stored by a cache |
| **E** — a salon opens another salon's booking, a Collaborateur a colleague's | The scope is resolved in the **booking's** salon, from the member's row, never from the request. 403, as today |
| **S** — a client types somebody else's number, and the salon calls a stranger about an appointment | The line says it is not verified. « Confirmer » shows it back to the person who typed it. Booking needs a proven e-mail, Google or Apple account, and is limited per account |
| **S** — an unverified number claims a guest's card, its history or its auto-sync | It never enters `clientPhone` nor `salon_clients`. T49 and FR-APPT-008 keep their verified bar, pinned by tests |
| **I** — the number outlives the person's wish | Read live: an edit shows at the next read, a deletion removes it. Nothing to anonymise |
| **I** — a false or suspended salon collects numbers | A salon is public only after MyWeli validates it (T82), and sees only the clients who booked it. A suspended one is sent none |
| **T** — a hostile value in `tel:` or `wa.me` | Canonical E.164 at the write; `wa.me` takes digits only |
| **I** — logs | The number is in no MyWeli URL, log line or audit row |

**Residuals, stated:**
- **A salon can keep a number it has read,** by typing it into a guest card. That card has no window, and the
  client's deletion does not reach it: it has no link to the account, as for any walk-in a salon enters. Neither
  public page says so today; §3.6's sixth change does. The audit shows who read what.
- The two of §3.3.

T39 and T40 gain a line each: the off-day mask covers `clientContact`; the number's reads are audited.

## 8. Edge cases

| Case | What happens |
|---|---|
| The client has no number | No field, no block |
| The client changes their number after booking | The salon sees the new one the next time it opens the booking |
| The client deletes their account | No number. The name becomes « Client », as today |
| The client is banned | Unchanged: the salon may still have to call about a booking |
| Two accounts gave the same number | Each booking shows its own account's. Nothing is joined |
| The salon re-enters an app client by hand with that number | A guest card, as today. Nothing links it until the number is verified |
| The number is verified later | `verified: true`, and the line becomes « Numéro du compte client ». The card follows its own rule (§2) |
| The appointment is 31 days old | No field, no block. The booking, its name and its amounts stay |
| A booking entered by the salon | `clientPhone`, as today, now visible and callable on the page |
| An older Pro app or an open browser tab | Keeps reading the list: nothing changes |
| A new Pro app before the server's deploy | Cannot happen in the order of §12; its read would be refused and the page would say so |
| A weak network | The booking shows from the row already there; the number has its own retry |
| A tablet with no dialler, or no WhatsApp | « Impossible d'ouvrir l'application. » |
| 200 % text on a 360 dp phone | The number on one line; the buttons under each other, 48 px high |

## 9. Performance

- **One row instead of the whole list** crosses the network when a booking opens, on both surfaces. On 3G that is
  the difference that matters.
- **The server** still reads the salon's bookings once to count the client's absences, as every salon read does
  today, plus one `users` read and one audit insert. No new query per booking anywhere.

## 10. Tests (each watched red on the committed code)

**Server (the Postgres twin too where it reads or writes):**

| Test | The mutation that must turn it red |
|---|---|
| A salon reads its app client's number, `verified: false`; `true` once verified | drop the field; always `false` |
| **Each booking carries its own client's number:** five clients, two of them with the same number | read the first client's |
| `clientPhone` stays `null`, `salon_clients.phone` stays empty, the guest card with the same number keeps its history and its absences | fill `clientPhone` |
| The window: a day ahead, the day itself, 30 days after included, 30 days and a second | `<` for `<=`; no window |
| Cancelled, refused and absent bookings keep it inside the window | filter on the status |
| A booking moved: the window follows the new date | read `createdAt` |
| A Collaborateur: their booking of today has it; tomorrow's and yesterday's have no name, no `clientPhone`, no contact; a colleague's is 403 | leave it out of the mask; skip the scope |
| Another salon's member, a revoked member, an administrator: 403. An unknown id: 404. No token: 401 | resolve the scope in the caller's salon |
| Another client: 403. The client's own read: its body unchanged, no contact, no audit line | enrich the client's read |
| A suspended salon: the booking without the contact | drop the status check |
| A deleted account, an account with no number, a walk-in: the key is **absent** | send `null` |
| **The other answers never carry it:** the list, the journal, the card's « upcoming » and visits, the revenue ledger, the manual booking, accept, refuse, arrived, done, absent, moved, the administrator's pages | add it in `enrichForProvider` |
| One audit line per answer with a contact, with the person and the booking, without the number; none when there is no contact | drop it; log always; log the number |
| `Cache-Control: private, no-store` on the salon's answer | drop it |
| The contract: both roles' answers match `openapi.yaml` | a field outside the schema |

**MyWeli Pro:** every row of §3.5's two tables; opened from the list, « Ma journée », the client card, the revenue
page and a notification, each with a read that fails and a retry that works; no invented booking; « Appeler » and
« WhatsApp » open the stored number; a refused launch says so; a Collaborateur's day; 360 dp at 200 %; what a
screen reader hears; a golden of each state, looked at.

**The client app:** the line with a number, without one (« Confirmer » does not book), signed out, after a sign-in
made from the page, after « Modifier », while sending; the notes kept; 360 dp at 200 %.

**The website:** the booking page reads one booking; the three numbers and their lines; 403, 404 and a failure;
the client card unchanged; the panel unchanged; the two pages' sentences pinned whole, the 30 days against the
server's constant; `type-overflow` at 320 px.

## 11. Questions for the owner (each with a recommendation)

**Answered 2026-12-03: « Approve as recommended »**, decisions 317 (Q1: (a), 30 days after the appointment), 318
(Q2: yes, walk-ins included), 319 (Q3: yes), 320 (Q4: as written) and 321 (Q5: one PR, then the deploy, then
the apps).

1. **How long does the salon see the number?**
   - **(a)** From the booking until 30 days after the appointment, bookings already made included.
   - **(b)** Until the end of the appointment's day.
   - **(c)** For as long as the booking exists.

   *Recommended: (a).* Enough to send a deposit back or call someone who did not come. (b) loses both. (c)
   keeps every client's number for good.
2. **« Appeler » and « WhatsApp » on the booking, in MyWeli Pro and on its website, walk-ins included?**
   *Recommended: yes.* They are the client card's buttons. Today a Collaborateur cannot call their own client
   of the day, because they have no access to the card.
3. **The client app's « Confirmer » shows the number back, with « Modifier », and asks for one when it is
   missing?** *Recommended: yes.* Nothing verifies a number before SMS, so showing it back is the only protection
   against a typo. The website's booking already does both.
4. **The words:** « Donné par le client, non vérifié », the lines on « Confirmer » (§3.5), and the six changes of
   the two public pages (§3.6)? *Recommended: as written.*
5. **The order: the server and the website in one PR, then the server's deploy, then the apps?**
   *Recommended: yes.* Merging that PR puts the policy online. The server can send a number only from an image
   built from that same commit or later, so **no number can leave before the policy says so**. Nothing shows in
   the apps before their next builds.

## 12. Rollout

1. This spec, the answers, its merge.
2. **PR A, the server and the website together:** the read, the contract and its generated types, the Pro
   website's page, the policy. Its merge deploys `myweli.com`, with no Apple or Google review in progress, as for
   the last policy change. The Pro website reads a booking through the new route, and the API refuses that until
   its deploy. **So between the merge and the deploy the page falls back to the list**, as today, on a 403. The
   fallback leaves with PR B (§17.2).
3. **Read the policy on `myweli.com`,** then **the server's deploy**, on the owner's word and their approval, the
   same day. No migration. Rolling back is the previous revision, and the fallback covers it.
4. **The read:** on the Pro website, with the owner, a booking made in the app shows the number and its line; the
   audit has its row; the same booking read by its client does not carry the field. *Half done on 2026-12-03
   (§16.6): it needs a booking made by a client, at a live salon.*
5. **PR B, the two apps**, with their next builds (§17). **From then on the server does not go back before
   `myweli-api-00070-6ch`:** an older one refuses this read to every salon, and the new app and website would say
   « introuvable » for every booking.
6. **B3 continues:**
   - the notes say why the number is asked. It is true on the Pro website from the deploy, and in MyWeli Pro from
     its next release. *Better: send the client app to review once that Pro build is out;*
   - **the notes give reviewers a number that reaches no real person** ([consumer-store-packet.md](consumer-store-packet.md)
     §8), since a salon will now see it;
   - the labels already declare the number (App Functionality). Whether Google's « shared » applies to a number
     given for the salon to call is decided in B3's Play PR.

## 13. Not verified

| Item | How |
|---|---|
| How many production bookings would show a number at the deploy | a read-only count, on the owner's word, if they want it before |
| That `wa.me` opens the right conversation for a 10-digit Ivorian number | the next device pass (the client card's button has the same question) |

## 14. Definition of done

- [x] The answers recorded as decisions 317–321; this spec → Approved (2026-12-03).
- [x] PR A: §10's tests green and each watched red; the full backend suite with Postgres; the website's; the
      contract; T89, T39 and T40 in BACKEND.md §7; the policy read back on `myweli.com` (2026-12-03).
- [x] The deploy (2026-12-03, `myweli-api-00070-6ch`).
- [ ] The read of §12 step 4: the walk-in half is done, the client's half is not.
- [ ] PR B: the two apps' tests, the goldens looked at, SYSTEM §11's row; a real call from a real phone with the
      next Pro build.
- [x] [consumer-store-packet.md](consumer-store-packet.md) §2's phone row, §3.5 and F2 updated (2026-12-03). What the
      notes say of MyWeli Pro waits for PR B.

## 15. Independent review (2026-12-03)

One reviewer, told to refute the first draft, read every cited path. One blocker, nine should-fix, six nits. Each
was checked in the code again, then taken in:

- **Blocker: « no network: the call works » was false.** The booking page reloads the salon's whole list, empties
  it on a failure and draws an invented booking. → The page's states are in scope (§3.5), and the booking shows
  from the row already there.
- **The number was in the list.** One unpaginated, unaudited answer held the name and number of every app client
  in the window, while the draft said no list carried it. → The design changed: one booking per read, audited,
  not cached (§3.1). It also removes the page's whole-list read.
- **The order did not guarantee « never before the policy ».** Any later deploy of `main` would have sent the
  numbers. → One PR carries both (§11 Q5).
- **The policy's recipients section contradicted the new sentence,** « ne s'y affiche plus » was wider than the
  truth, and no page said that a number typed by a salon outlives the account. → §3.6, points 1, 2, 4, 5 and 6.
- **The window can be reopened, and a far cancellation keeps it long.** → Stated (§3.3). Not closed: each leaves a
  trace.
- **The app could still book without a number.** → « Confirmer » asks for it (§3.5).
- **Failures that passed every test:** the wrong client's number, the other answers to a salon, four rows with no
  mutation. → §10.
- **A suspended salon kept reading numbers.** → Not sent (§3.2).
- **« Confirmer » was underspecified:** the number broke inside its sentence at 200 %, « Modifier » had no spoken
  label and stayed on while sending. → §3.5.
- **Nits:** the verified number's caption, the panel's unmarked number (it no longer has one), « no URL », « no
  salon ever », and a reason that applied to the website but not to the app. → Corrected.

**Tried and not refuted:** no path gives the field to a client; replays, the dashboard, salon pushes and e-mails,
both exports, Sentry and erasure do not carry it; installed apps ignore an unknown object; not filling
`clientPhone` is right; « any status » is right for refunds and absences.

## 16. PR A as built (2026-12-03) — the server and the website

On the owner's « Merge, then build ». Branch `feat/client-phone-for-salon`, from `main` `8f43740c`.

### 16.1 Where it is

| Part | Where |
|---|---|
| The read by its salon: scope, row, contact, mask, trail, in that order | `JournalService.booking` (`backend/lib/src/appointments/journal_service.dart`) |
| The contact and its window, and the line in the trail | `ClientsService.contactOf`, `kClientContactWindow`, `recordContactRead` (`backend/lib/src/clients/clients_service.dart`) |
| The route, by role; `Cache-Control` | `backend/routes/appointments/[id]/index.dart`. The header was the revenue pages' own: it is `kPrivateNoStore` in `responses.dart` now, and they use it |
| The website's read and its fallback | `getProAppointment` (`web/lib/api/pro.ts`), `web/app/api/pro/appointments/[id]/route.ts` |
| The number with its two actions, one component for the card and the booking | `web/components/pro/ClientPhoneRow.tsx`; what to show: `bookingPhone` (`web/lib/pro/clients.ts`) |
| The six sentences and the date (2026-12-03, moved again if the merge is later) | the two public pages, `web/lib/legal.ts`, `infra/legal/registration-manifest.json` |

### 16.2 What differs from §3, and why

- **The number can break, when nothing else is left.** §3.5 says it stays on one line. At doubled text on a 320 px
  phone it takes 261 px and its card holds 238: it ran out of the card. It now breaks there, once, between two
  pairs; at 360 px and everywhere else it is on one line. The two actions do the same, one under the other.
  The client card draws the same row, so it changes there too, at doubled text only.
- **The salon open on the screen narrows the read.** §3.1 reads no `salonId`, and a member of two salons is answered
  for both. But this page's clock, services and role are the open salon's, so it says « introuvable » for the
  other's booking, as before: a number was sent, and recorded as read, for a page that did not show it. An optional
  `salonId`, which the website already sends, now makes that a 403. It never grants anything. A notification still
  switches salon first.
- **The website's own answer carries `private, no-store`** too. The spec only asked it of the server.
- **« Écrivez-nous »** on `/suppression-compte` is a link to « Aide & Support ». The words are the approved ones.

### 16.3 Checked

- **Server:** 16 rules run on both stores, the in-memory one and a real Postgres (on a database of its own), then
  the route. Thirteen of a salon's other answers are called, and none carries the number. For the rest (the
  dashboard, the administrator's pages, an answer written later) a test reads the source: which files name the
  field, which one asks for it, and which files read any account's number at all. The whole suite passes.
- **35 server mutations, all red but two.** Those change nothing: no account is called « manual », and an
  administrator is a member of no salon, so the scope refuses them without the role check.
- **Website:** 25 unit mutations, all red. Six layout mutations in a real browser, all red, with a control that
  stays green.
- **Looked at,** at 320, 360, 375, 768 and 1280 px, with normal text, Android's doubled text and a 200 % browser font.

### 16.4 Independent review of the code (2026-12-03)

One reviewer, told to refute the change, with the spec, the code and both stores at hand. No blocker, and no path
that gives a number to the wrong person. Two should-fix and three nits, all taken:

- **Nothing tested that a Collaborateur's « today » is the salon's own day** on this read. Both test salons are in
  Abidjan, so passing no time zone left every test green. → A salon moved to Libreville, at 23:30 UTC, on both stores.
- **Four documents had become false** (clients-c1, web-m7-2, web-m7, the purge's list of audit actions) and the store
  packet will at the deploy. → Corrected, or dated.
- **A number recorded for a page that said « introuvable ».** → The optional `salonId` (§16.2).
- **The contract said « false for every account while SMS is off ».** A number proven before stays proven. → Reworded.
- **« The thirteen other answers » read as all of them.** → §16.3 says which, and the source test covers more.

### 16.5 Found, not fixed here

`/pro/clients/[id]` is 375 px wide on a 320 px phone at Android's doubled text, for its figures' tiles
(WEB-SYSTEM §15 row 38). It was 383 before this PR, for its number.

### 16.6 The merge, the deploy and the read (2026-12-03)

| When (UTC) | What | Read |
|---|---|---|
| 16:29 | #962 merged on the owner's « Yes, merge 962 » (`35eede80`) | 12 of 12 checks; the merged tree is the tested head's; no attribution line. One CI job had failed (« Mobile — APK size »: the runner's download of the Android NDK was cut) and passed when run again |
| 16:32 | myweli.com serves it | both public pages read: the eight new sentences and dates there, the five old ones gone (the same script, before the merge, said the opposite). `GET /api/pro/appointments/x` without a session: 401, `private, no-store` |
| 17:08 | the server deployed, on « Yes, deploy it » then « Yes, approve it » (run 47152634088, `image_tag=35eede8`) | `myweli-api-00070-6ch`, 100 %, the digest of that tag; nine outside requests answer as before; no error line. The rollback is `00069-klf` |
| 17:37 | one booking opened on the Pro website, with the owner signed in to the demo salon | below |

**Seen live, on a walk-in's booking:**
- the API answers the salon 200 where it answered 403. The page read that one booking and no list, so the fallback
  of §12 was not used;
- the answer is the list's row, field for field, with no `clientContact`, and `private, no-store`. An unknown id is
  a 404;
- the page shows the number grouped, « Appeler » and « WhatsApp » on the same digits, and no line under it;
- the audit trail has no `appointments.contact` row. It must have none: nothing of a client's was given. (Read-only,
  with a refused write as the control, and `clients.view`'s 27 rows to show that it is the live table.)

**Not seen: a client's own number, its line, and its audit row.** The demo salon is a draft, so no client can book it,
and its 16 bookings are the salon's own. Until someone opens a client's booking, that half rests on the tests (§16.3).
The check is the same two reads: the page, then one `appointments.contact` row with the booking's id and an empty `meta`.

## 17. PR B as built (2026-12-03) — the two apps

On the owner's « Merge, then the apps ». Branch `feat/apps-client-phone`, from `main` `bca64078`.

### 17.1 Where it is

| Part | Where |
|---|---|
| The contact, tolerant: anything malformed is no contact, and the booking opens | `ClientContact` (`mobile/lib/models/appointment.dart`) |
| The one read, for the open salon, and its mock | `ProServiceInterface.getAppointment` |
| The state of ONE booking, made by its page and gone with it: no store of the app keeps a client's number | `mobile/lib/providers/pro_booking_provider.dart` |
| MyWeli Pro's booking page and its states (§3.5) | `pro_appointment_detail_screen.dart` |
| « Téléphone » | `BookingContact` (SYSTEM §11.1) |
| « Appeler » and « WhatsApp » for a person's number, shared with the client card, whose « WhatsApp » now says when nothing opens | `callPhone`, `chatOnWhatsApp` (`external_link.dart`) |
| « Confirmer », in the client app | `BookingPhoneLine`, `booking_confirmation_screen.dart` |

### 17.2 What differs from §3.5, and what came with it

- **A refusal hides the booking even when its row was known.** §3.5 keeps a known row on a failure. A 403 or a 404 is not
  one: the booking is no longer this person's to read (a Collaborateur whose booking went to a colleague).
- **A notification about another salon whose change of salon fails** says why, in the picker's words, with « Réessayer ».
  It read the open salon's list before, and drew the invented booking.
- **Three things the whole-list read was hiding:**
  - opening a booking from « En attente » replaced that tab's list with every booking. It no longer touches it;
  - the page's own buttons announce a change by the booking's salon. Opened from a notification, the list is not there
    any more to name it, so the page passes the booking it shows. « Client arrivé » passes its salon too;
  - the page no longer reads again after « Client arrivé »: it hears its own change, with the number kept.
- **The website drops its fallback** (§12 step 2): a 403 is « introuvable », and the list is not asked.
- **« Payer l'acompte »** refuses without a number too, before the payment opens. §3.5 named « Confirmer » only. *Since decision 416 (2026-12-23) there is one button, « Confirmer la réservation », at every salon: [client-book-then-deposit.md](client-book-then-deposit.md).*
- **« Confirmer » reads the account again** (`GET /me`), when it opens and when it is pressed with no number. The phone keeps
  what its last sign-in or edit answered, so it showed a number the website had since changed, or asked for one it had. A
  read that fails leaves what the phone has. If she leaves during the second read, nothing is booked and she is told
  « Votre réservation n’a pas été envoyée. »
- **The list under the page learns what the page read.** The whole-list read did that by the way. The booking takes its row's
  place, joins the list when it was made since (a notification), or leaves it; « introuvable » removes its row. The client's
  number is left out: it stays in no store of the app. A booking the salon creates now joins the same way, in the server's
  order, the latest first: it used to turn the whole list over until the next load.
- **A number outside +225** is shown as it is stored, not grouped: the rule of every number in the apps.

### 17.3 Checked

- **The number on one line** at 360dp up to 200 % text, on both pages, and broken between two pairs at 320dp and 200 %.
  Both pages are in the size gate, at every width and scale it measures.
- **Each row of §3.5's two tables,** opened from the list, from « Ma journée », cold, and from a notification about another
  salon, each with a read that fails and a retry that works.
- **103 behaviours removed one at a time, each caught by a test** (the booking, its store, the page, the list, the account,
  « Confirmer »), from committed code, in a copy of the branch. Four passed unseen at first: three got a test, one was a
  line that did nothing and is gone.
- **Eleven pictures,** looked at: the booking with a client's number, at 200 %, a walk-in's, loading, not loaded, gone;
  « Confirmer » with a number, at 200 %, without, and pressed without. One changed: « Rendez-vous », now latest first.
- **The suites:** the app's 5,767 tests, the website's 3,860, and the 274 browser tests of the Pro pages.
- **Two independent reviews before the PR** (§17.5).
- **Not checked:** a real phone. The call, WhatsApp on a real number, VoiceOver and TalkBack are the next device pass's.

### 17.4 Found, not fixed here

On this page a refused « Accepter », « Rejeter », « Terminé » or « Absent » says nothing: the button comes back and the booking
stays as it was. It did before this PR. « Ma journée » and the website both say it.

### 17.5 What the two reviews found, all fixed

The first read PR B, the second read the first one's fixes.

| Found by the first | Now |
|---|---|
| The page **crashed** when the list's row had no deposit capture and the read brought one; a page that changed booking could keep the first one's capture | One state per booking and per capture |
| « Confirmer » showed the number this phone remembered, not the account's | It reads the account again. An edit made here meanwhile wins over that read |
| The « Rendez-vous » list no longer learned what the page read | It does (§17.2) |
| « En attente » kept a booking just accepted or refused, until the next load | The row leaves the tab its new status is not in. The change also goes by one rule, wherever it was made |
| « Client arrivé » pressed while the number was on its way: the older answer brought the button back | A change heard during the read is laid over its answer |
| « Réessayer », on another salon's booking, could be pressed again while the app changed salon | The page shows its skeleton |
| « Ajouter », in the error, was spoken alone | « Ajouter votre numéro », with the focus on a refused press |

| Found by the second | Now |
|---|---|
| A read answered while « Accepter » was out never reached the list: a booking its client had cancelled stayed « En attente » | Only the list's own load holds a read back. A booking with no row joins with its change |
| With two reads of the account out, the first answer won, even when it was the older | The read asked last wins, and an edit answered here wins over both |
| On « Confirmer », leaving while the account was read again dropped the press without a word; a page opened over it would have had the payment over it | The press ends there, and she is told |
| The mock gave a salon's bookings oldest first, the server gives them latest first | The same order |
