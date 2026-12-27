# Admin console, round 3 — the Clients list and a client's page say who the person is, and a client account can be erased safely

| | |
|---|---|
| **Module** | Admin console (Flutter Web, `mobile/lib/main_admin.dart`) and its API (`backend/routes/admin/`) |
| **Surfaces** | « Clients » (`/admin/users`) and « Trouver par e-mail » · a client's page (`/admin/users/:id`) with « Bannir », « Réactiver » and « Effacer le compte » · the bookings card and the dispute dialog of the salon's page (`/admin/providers/:id`) · « Journal » (the link of a client's line, the words of an erase) · `POST /admin/users/lookup` (new), `DELETE /admin/users/{id}/erase` and the other `/admin/users` routes, `POST /admin/disputes` · the written procedure « Effacer un compte client sur demande au support » |
| **Status** | **Approved 2026-12-22.** The owner signed off the UX, every sentence of §2.16, the procedure of §10 with its replies, and the 20 questions of §11 with « Approve as recommended » (decisions 396–415), after the eight scope choices (decisions 388–395). It was read against the code by three reviewers before the sign-off: 32 findings, no blocker, folded in. **The backend half is live since 2026-12-23** (PR #1004, revision `myweli-api-00076-qx4`); §14 says where it differs from the text below. **The text of the published pages (question 411) is live on myweli.com since 2026-12-23** (PR #1005), its three sentences approved by the owner that day (§15). **The console half is built, in its pull request** (branch `feat/admin-clients-console`); §16 says where it differs from the text below. It is not merged before the owner's counts-only reads of the backend (§9 step 4); then its deploy on the owner's yes. |
| **Owner** | the project owner: the sign-off, each merge, the backend deploy, the console deploy, and every erase |
| **Last updated** | 2026-12-23 |
| **PRD ref / phase** | §11.4 (FR-WEB-AD-*) · V1 |
| **BACKLOG item** | Batch 20, B20.3 · decisions 388–395 (the scope, answered 2026-12-22) and 396–415 (§11, answered 2026-12-22) · decision 422 (one sentence added after the build, S111, answered 2026-12-23) |
| **ROADMAP entry** | [2026-12-22-admin-clients-page-erase-spec.md](../roadmap/entries/2026-12-22-admin-clients-page-erase-spec.md) |
| **Earlier specs** | round 1, the Salons list: [admin-salons-list-owner.md](admin-salons-list-owner.md) · round 2, the salon's page: [admin-salon-page-offer-payment.md](admin-salon-page-offer-payment.md) · the Pro account's erase and its procedure: [admin-pro-account-erase.md](admin-pro-account-erase.md) |
| **Rules it follows** | [BACKEND.md](../BACKEND.md) §3.6, §3.7, §4, §5, §7 (T16, T17, T59, T90) · [SYSTEM.md](SYSTEM.md) · [admin-console.md](admin-console.md) · [admin-console-ui.md](admin-console-ui.md) · [DEPLOYMENT.md](../DEPLOYMENT.md) §10.1, §10.2 · [account-deletion-erasure.md](account-deletion-erasure.md) · [client-review-account.md](client-review-account.md). myweli-dev-guardrails and myweli-backend-guardrails are invoked before each PR is built. |

This is the second of the four rounds the owner ordered (decision 378): the salon's page, **Clients**,
the dashboard, « Abonnements ».

Every statement about today's code below was read on `main` at `920efb0b`, 2026-12-22. **UNVERIFIED**
marks what was not read or tried. Nothing here says what production holds: no production value was read
for this spec. Lines are cited so the build can re-read them; they will have moved by then. In a run of
citations, only the file's name, or only the line, is repeated.

## 1. Goal & scope

### 1.1 What exists today

The console has a « Clients » list and a page per client. They were built before rounds 1 and 2 and
have none of what those rounds settled: no address, no pages, no guard on a late answer, no way to
erase. Every line below was read in the code.

| # | Fact | Evidence |
|---|---|---|
| 1 | **The list stops at 50 rows.** The service asks for 50 a page and takes a page number; the store never passes one, and the screen draws no total and no pager. The 51st client can only be found by a search | `mobile/lib/services/admin/admin_service.dart:312-321`; `mobile/lib/providers/admin/admin_users_provider.dart:52-65`; `mobile/lib/screens/admin/admin_users_screen.dart:98-140` |
| 2 | **No address, no sign-up date.** The columns are « Nom », « Téléphone », « Statut » and « Action ». Sign-in is by e-mail, Google or Apple at launch, so most rows have a dash where the only contact is | `admin_users_screen.dart:109-114`, `:125` |
| 3 | **A late answer replaces a newer one.** The list's `load()` has no sequence: the answer for « Bannis » can land under « Tous ». The old rows stay under a new tab until the answer comes | `admin_users_provider.dart:52-65`, `:67-76` |
| 4 | **An action on client A can be written over client B.** The page's store ties a read to its id, but an action's answer is merged into whichever client is held when it arrives | `mobile/lib/providers/admin/admin_user_detail_provider.dart:47`, `:65-80` |
| 5 | **« Derniers rendez-vous » shows the 20 furthest in the future.** The rows come newest date first, with no limit in SQL, and the first 20 are taken. A client with 20 upcoming bookings shows no past one | `backend/lib/src/db/postgres_appointment_repository.dart:118`; `backend/lib/src/admin/admin_user_service.dart:52-61`; same for a salon, `backend/lib/src/admin/admin_provider_service.dart:114-123` |
| 6 | **The « who » column says nothing on the client's page, and too little on the salon's.** It draws the booking's `clientName`: a booking made in the app stores none, so it reads « — »; only a booking the salon entered itself has one. The client's page therefore never says at which salon | `backend/lib/src/appointments/booking_service.dart:314`, `:405`; `mobile/lib/screens/admin/widgets/admin_detail_widgets.dart:190-195` |
| 7 | **A booking has no hour, and its day is not the salon's.** The date is `formatDateShort` of the raw instant | `admin_detail_widgets.dart:174-176` |
| 8 | **The answer carries more than the page draws**: the bookings are sent whole, notes and the deposit proof's key included, and the account's photo address | `admin_user_service.dart:52-61`; `backend/lib/src/auth/auth_repository.dart:242-253` |
| 9 | **An erase route exists, and nothing in the console calls it.** It takes an optional free reason, ignores a malformed body, and checks nothing but upcoming bookings: no typed address, no password, no dispute check. Its comment says the admin can settle the refusal « by cancelling »; no route lets an admin cancel, and the cancel route is the client's own | `backend/routes/admin/users/[id]/erase.dart:24-43`; `backend/lib/src/privacy/user_erasure_service.dart:127-135`; `backend/routes/appointments/[id]/cancel.dart:12-23` |
| 10 | **The erase and its Journal line are two writes.** A failure between them leaves an erased account with no record that it was erased | `admin_user_service.dart:84-101` |
| 11 | **An erase during a dispute destroys the proof.** The cascade clears the deposit capture's key and deletes the file; nothing looks at the booking's disputes | `user_erasure_service.dart:160-168`, `:175-191` |
| 12 | **One booking can hold two open disputes.** Opening one checks that the booking exists, nothing more | `backend/lib/src/admin/dispute_service.dart:24-52` |
| 13 | **The stores' review account can be banned.** The ban has no exception for it; a banned one locks the stores' reviewers out | `admin_user_service.dart:107-162`; the account: `backend/lib/src/auth/demo_client_seam.dart:29-36` |
| 14 | **An address typed in the search travels in the web address**, which the host's request log keeps for 30 days | `admin_service.dart:312-321`; `web/app/politique-confidentialite/page.tsx:86-99` |
| 15 | **« Réactiver » asks nothing**, on the list and on the page, and the ban's dialog closes before the answer: a failure loses the reason typed | `admin_users_screen.dart:52`, `:157`; `mobile/lib/screens/admin/admin_user_detail_screen.dart:54-59`; `mobile/lib/screens/admin/widgets/reason_dialog.dart:14-27` |
| 16 | **Some words say nothing.** « Échec », « Action impossible », and one empty sentence for every tab and every search | `admin_users_screen.dart:66`, `:107-108`; `admin_users_provider.dart:106` |
| 17 | **Both stores outlive the session.** They are the two client stores on the guard's « not yet » list | `mobile/test/infra/admin_session_end_guard_test.dart:66-76` |

### 1.2 The goal

The owner can answer a person who writes to MyWeli without leaving the console: find the account by
its exact address, see who it is, what it has booked, whether it was banned and why, whether a
dispute is open, and then ban, reactivate or erase it. An erase cannot reach the wrong account, cannot
destroy the proof of an open dispute, and always leaves one line in the Journal.

What the owner decided on 2026-12-22, before this text was written:

| # | Answer | What it means here |
|---|---|---|
| 388 | **« Everything now »** | the list, the page, the lookup, the bookings card and the erase in one round |
| 389 | **« Exact-address box »** | « Trouver par e-mail » for clients, the address in the request's body; the search field refuses « @ » |
| 390 | **« Fix both pages »** | the bookings card is fixed on the client's page and on the salon's |
| 391 | **« Suspension, disputes, counts »** | the page says when and why the client was banned, which bookings carry a dispute, and three plain counts. Never a score |
| 392 | **« Request or our test account »** | an erase has two possible reasons and no free text. Abuse is answered with « Bannir » |
| 393 | **« Yes, password again »** | the admin's password is asked for each erase |
| 394 | **« Console waits; app filed »** | the console refuses an erase while a dispute is open; the person's own deletion in the app and on the site is unchanged, and filed |
| 395 | **« Show them, no new power »** | upcoming bookings are shown and block the erase; nobody at MyWeli can cancel them. A banned person is reactivated first, so that they can |

**One thing goes further than these answers, and is said here so that it is approved knowingly.** Decision
391 asks for the dispute marks on a client's page. The same marks and links are also drawn on the salon's
page, which decision 390 only gives the client's name, the order and the hour. The reason: it is one card
and one server answer for both pages, « Ouvrir un litige » is already on both, and a salon's page that
offers it without showing the open dispute would lead to a refusal nobody can foresee. Question 409 asks
for it.

### 1.3 In scope

- **Backend, one PR, deployed first:** the client rows and the client's page built key by key; bookings
  in two sections, limited in SQL, with their salon or their client; the last suspension, the open
  disputes, the counts; the lookup; the ban, the reactivation and the erase each written with their
  Journal line in one transaction; the erase's checks; the refusal of a second open dispute; the
  contract (§3).
- **Console, one PR, after the backend's read-back:** the list; « Trouver par e-mail »; the client's
  page; « Bannir », « Réactiver » and « Effacer » with their dialogs; the bookings card on both pages;
  the dispute dialog on both pages; the Journal's link and its erase line.
- **The client erase procedure** (§10), copied beside the Pro one of `docs/DEPLOYMENT.md` by the backend PR
  once approved (§11, question 413).
- **Documents:** the OpenAPI file, BACKEND.md's threat rows, the console's own specs.
- **A small text PR on two published pages** (§11, question 411), live before the console's deploy (§9).

### 1.4 Out of scope

| Left out | Why |
|---|---|
| Cancelling a client's booking from the console | decision 395: no new power. Only the client can cancel; the salon can refuse a booking it has not confirmed yet (`backend/lib/src/appointments/pro_appointment_service.dart:48-54`), and nothing more |
| The app's and the site's own deletion while a dispute is open (`DELETE /me`) | decision 394: unchanged here, and filed as its own BACKLOG item, B20.4, by the PR that carries this spec (§11, question 412; its words are in §13) |
| The Pro account's erase button | B0.25. The dialog is built so that it can be used there, and is not wired to it (§11, question 403) |
| Internal notes on a client | free text about a person, with no retention rule yet |
| Last activity, app build | not stored for a client; it would be new collection |
| The client's reviews on the page | « Avis » is where a review is moderated; no request needed it |
| Guests and walk-ins, people with no account | there is no account to open, ban or erase. A salon's own client file belongs to the salon |
| CSV export | decision 343: later |
| « Écrire » | decision 354: no mail app takes the link on the owner's Mac |
| A second factor | decision 352: its own round. The password asked again covers the erase alone |
| Pagers for « KYC », « Avis » and « Litiges » | each list gets its own in its own round |
| Marketing use of the addresses | decision 353 set it for owners: account matters only. Question 400 extends it to clients |
| A link from a dispute's « Client » row to the client | the dispute's page is not changed this round. Its row draws the booking's stored name, « — » for a booking made in the app (`mobile/lib/screens/admin/admin_dispute_detail_screen.dart:127`); the account's id is already in the answer, so a round on « Litiges » can add both the name and the link |

MyWeli holds no money. Nothing in this round pays, refunds, or changes a deposit. What follows this round is
question 415.

### 1.5 Fit with the architecture

No new pattern and no new dependency. Backend: route, service, repository, both stores (Postgres and
in memory). Console: one app-wide store per page, the one `AdminService`, `FormDialog` for what the
admin types, cards and tables of rounds 1 and 2. The list copies the Salons list; the page, its
outcomes and its late answers copy the salon's page and its payment dialog.

---

## 2. UX & flows

Terms, one word each: a **client** is a consumer account. To **ban** is « Bannir », to **reactivate**
« Réactiver », to **erase** « Effacer ». A **walk-in** is a booking the salon entered itself. The **case
number** is « numéro de dossier », `MWC-` and six characters. The **review account** is the one the
stores' reviewers sign in with. The console says « banni » everywhere; « suspendu » is a salon's word.

Sentences are quoted with their id in §2.16, which is the only list to approve.

### 2.1 Entry points, and the way back

| From | To | How |
|---|---|---|
| The menu, « Clients » (`mobile/lib/screens/admin/widgets/admin_scaffold.dart:54`) | the list | as today |
| A row of the list | the client's page | opened over the list |
| « Trouver par e-mail », then « Ouvrir la fiche » | the client's page | the dialog closes first, then the page opens over the list |
| A booking's client, on a salon's page | the client's page | `openPageOrGoBack` |
| « Journal », a line about a client | the client's page | `openPageOrGoBack` (§2.13) |
| The address typed by hand, or a reload | the client's page | nothing underneath; « Retour » goes to the list (`admin_scaffold.dart:132-142`, `:160-165`) |

`openPageOrGoBack` (`mobile/lib/core/router/admin_router.dart:131-135`) opens a page over the present
one, or goes back when the page asked for is right underneath. So going back and forth between one
client and one salon never piles up. Client A → salon → client B does stack three pages: only the page
right underneath is compared (`:154-162`). When the page it opened is left, the caller reads its own
data again: a dispute opened there, or a client banned there, is right on the way back.

All client pages share one store. So a page back in front whose id is not the store's shows its skeleton
and reads its own client; it never draws another client's data, not even for one frame. The same holds for
a page still underneath while another client is read above it.

« Retour » (S105) closes the page. The list underneath keeps its tab, its search and its page, and reads
itself again without a word, as the Salons list does (`admin_providers_screen.dart:186-191`).

### 2.2 The list

Built on the Salons list, box for box, with the differences below.

**Head.** The title « Clients » (S1). To its right the search field (hint S3, heard name S4), then
« Rafraîchir » (S88). Under it one line that wraps: the tabs « Tous · Actifs · Bannis » (S2) at the
start and « Trouver par e-mail » (S20) at the end, under the tabs when both do not fit.

**Columns** (S6), newest account first:

| Column | What it draws |
|---|---|
| « Client » | the name, or « Client sans nom » (S7) in the muted style |
| « E-mail et téléphone » | the address, breaking only at its seams (`Formatters.breakableEmail`), or « Pas d’e-mail » (S8); under it the phone, grouped, on one line, or « Pas de téléphone » (S9); under a phone nobody proved, « Numéro non vérifié » (S10); the marks « Relais Apple » and « Compte de revue » (S11). One copy button: the address's, else the phone's, else none |
| « Inscrit le » | « 12 nov. 2026 », in Abidjan's day |
| « Statut » | the pill « Actif » or « Banni » (S104) |

*(Since B22.6, 2026-12-25: a fourth tab, « Numéro partagé », which lists the client accounts whose
number another client account carries; and in « E-mail et téléphone », under such a number, « Aussi
sur 1 autre compte » / « Aussi sur n autres comptes » in the grey of « Numéro non vérifié », after it
and before the marks. Words, not a control.
[admin-clients-shared-number-in-list.md](admin-clients-shared-number-in-list.md) §3.2, §3.3, §15.)*

There is **no action column**. « Bannir » and « Réactiver » live on the page only, where the reason,
the upcoming bookings and the disputes are in view (§11, question 396).

**A row** opens the client's page wherever it is pressed, except on its copy button, which copies and
says so (S12) and stays on the list.

**Tabs.** Another tab empties the rows at once, shows the loading shape, goes to page 1, keeps the
applied search, and puts that search back in the field: what was typed and not sent is dropped.

**Search.** Enter sends the name or phone typed; the list goes to page 1. The clear button
(« Effacer la recherche », S88) empties the field, keeps the focus in it, and reads the list again.
Text that holds « @ » is not sent: no request leaves, the list stays as it is, the field keeps the text
and the focus, and S5 under it names the other box. The sentence leaves when the « @ » is edited away;
it never appears while typing.

**Under the rows**, the count « 3 clients » (S89), « Page 2 », « Précédent » and « Suivant » (S88), 50
a page. The line shows from the first answer on whenever there is something to count or a page to
leave, and stays mounted while a page loads, its two buttons disabled. When the page asked for no longer
exists, because the last client on it was erased, the list reads the last page that does and shows that.

**« Rafraîchir »** reads the same tab, search and page. It is disabled until its answer comes and keeps
the focus meanwhile. A success says « Liste mise à jour » (S18). A failure keeps the rows and draws S90
above them, with the cause and « Réessayer ».

**Blocks.** While every string a column must keep whole fits it, the rows are a table. When one does
not, all rows become blocks: the label « Client », the name and the pill on the first line, then the
contact and « Inscrit le ». This is measured with `TextFit` on the page's own rows, never on a width.

### 2.3 « Trouver par e-mail »

A `FormDialog` opened from the list. It keeps nothing once closed. The address goes in the body of
`POST /admin/users/lookup`, so it is in no web address and no request log.

1. Title S19, the field « Adresse e-mail », its help line, « Rechercher » and « Fermer » (S21). The
   focus is in the field, which is empty: an address refused in the search field is **not** copied
   into it.
2. « Rechercher », or Enter. An empty field or a text that is not an address gets its sentence under the
   field (S92), and no request leaves. The rule is checked on submit, then on each edit once shown.
3. While it searches, « Rechercher » shows its loader and nothing closes the dialog.
4. The answer shows inside the dialog, which never closes by itself.

| Outcome | In the dialog | Focus |
|---|---|---|
| Found | the address as stored with its marks (S11); its state (S28); the pill « Actif » or « Banni »; « Compte créé le {date} » and « Ouvrir la fiche » (S22). No name and no phone: the server sends none | the result block, brought into view |
| None (404) | « Aucun compte client à cette adresse. » (S23), as information, not as an error | the field |
| The server refuses the address (400 `invalid_input`) | the second sentence of S92, under the field | the field |
| A server without the lookup (405 `method_not_allowed`) | S24 | the field |
| No connection, or no answer in 15 seconds | « Pas de connexion. Réessayez. » (S84) | the field |
| Anything else | « Une erreur est survenue. Réessayez. » (S84) | the field |
| The session ended | the dialog goes with the page (§2.14) | the sign-in page |

**An edit removes the result**: what the dialog says never belongs to another address than the one in
the field. An answer that arrives for an address since changed is dropped. A second search over a
result removes it first.

**A search is a read, not a save.** The console's network layer decides from the path which requests
may have saved something, and today it names only the Pro lookup
(`mobile/lib/core/net/network_limits.dart:72-85`). The client lookup joins that list. Without it, a
lookup with no answer would wait 30 seconds and be told as a save that may have been recorded.

« Ouvrir la fiche » closes the dialog, then opens the page over the list. « Fermer » and Escape close
it, and the focus returns to « Trouver par e-mail ».

### 2.4 The client's page, block by block

The title is « Client » (S93), with « Retour ». Two columns: the client's card, and the open disputes
under it, on the left; the bookings on the right. They become one column, left blocks first, when the
left column cannot hold the address at its seams or the phone on one line. The bar stays at the bottom.

**1. The client's card.** The name, or « Client sans nom » (S7), and the pill « Actif » or « Banni ».
Then the rows (S25):

| Row | What it draws |
|---|---|
| « E-mail » | the address and « Copier l’e-mail »; under it « Adresse vérifiée » or « Adresse non vérifiée » (S28). A relay address has its mark and what it means (S29); the review account its mark and what it means (S30). With no address: « Pas d’e-mail » (S8) and nothing under it |
| « Téléphone » | the number grouped, and « Copier le numéro »; « Numéro non vérifié » (S10) under one nobody proved. With none: « Pas de téléphone » (S9). **Since B22.2 (2026-12-25):** under those, when other client accounts carry the same number, « Ce numéro figure aussi sur … » and the link « Voir ces comptes »; its sentences, its states and its way to the list are in [phone-number-one-account.md](phone-number-one-account.md) §3.4 and §15 |
| « Inscrit le » | « 12 nov. 2026 ». These words here and on the list, « Compte créé le » in the lookup (§11, question 399) |
| « Connexion » | the ways in, in this order, only those that work for this account: « Google · Apple · Code par e-mail · Numéro vérifié » (S26); with none, « Aucun moyen de connexion vérifié » (S27) |

« Numéro vérifié » says that the number was proven, not that a code by SMS can be asked for: that
sign-in is off at launch. The status is the pill beside the name and has no row of its own.

A client banned, or once banned, has one more block at the foot of this card: the suspension (§2.6).

**2. « Litiges en cours : {N} »** (S48), drawn only when there is one. One line for each open dispute,
oldest first: the booking's day and hour, the salon's name as plain text, and « Voir le litige » (S50), a
text button of 48 dp heard as S47. The salon has no link here: the page has one control for each line. The
block covers every booking of the client, so a dispute on a booking outside the 20 shown is still here.

**3. The bookings card** (§2.5), with the three counts at its head (§2.6).

**4. The bar.** « Effacer le compte » (S64), a text button in the error colour (`AppButton` gains that
form, §2.17), then « Bannir » or
« Réactiver » (S51, S56). « Effacer le compte » is first and quiet, so the button under the hand is the
one that can be undone. When a button is disabled for a reason, the reason is a line above the buttons
(`AdminBarNote`), with its icon (§2.10). While an action is out, both are disabled and the loader is on
the one pressed.

### 2.5 The bookings card, on both pages

One card for the client's page and the salon's, « Rendez-vous » (S39), in two sections:

- **« À venir ({N}) »**: pending or confirmed, later than now, soonest first. These are exactly the
  bookings that block an erase.
- **« Passés ou annulés ({N}) »**: everything else, latest first. A cancelled booking is here even when
  its date has not come, and so is a confirmed one whose hour has passed and that nobody closed.

{N} is the total. Each section shows 20 at most; past 20 a line under it says « Les 20 premiers sur
{N}. » or « Les 20 derniers sur {N}. » (S41). There is no « see more »: the console answers a question
about a client, it is not the salon's book. An empty section says so (S40).

On the client's page a line under the title says what is counted (S43): the bookings made with this
account. One a salon entered for the same person is not linked to the account and is not here.

**A row:**

| Part | What it draws |
|---|---|
| Date | « 12 nov. 2026 à 09:00 », in the salon's time zone, on one line |
| Status | the pill « En attente », « Confirmé », « Terminé », « Annulé » or « Absent » (S104); « — » for one this build does not know |
| Price | « 15 000 FCFA », on one line; « — » without a price |
| Who, client's page | the salon's name, a link to its page; « Salon » (S105) for one with no name; « Salon introuvable » (S101), no link, for one that is gone |
| Who, salon's page | the client's name, a link to the client's page, or « Client sans nom » (S7) with the same link; for a walk-in the name the salon typed, no link, or « Client sans compte » (S44) when it typed none; « Compte effacé » (S44), no link, when the account is gone |
| Dispute | « Litige ouvert » or « Litige résolu » (S46), a pill that opens the dispute (heard as its own words, then S47); and « Ouvrir un litige » (S49), an icon button heard as S110, which names its booking, unless one is already open |

A resolved dispute leaves both: the pill leads to the old one, the button opens a new one. The dispute
buttons are 48 dp; today's slot is 40 (`admin_detail_widgets.dart:273`).

A row is one line while its date and price each fit; otherwise two lines, date and status, then price
and who, the dispute at the end. Names wrap and are never cut.

**A server older than this round** sends no `bookings`. The card then draws its title and S42 in place
of the two sections, on both pages. It does not fall back on the old list: that list is the one this
round corrects.

### 2.6 The suspension and the counts

**The suspension**, at the foot of the client's card, says when and why, never who: there is one admin,
and the Journal has the rest.

| The account | What is written |
|---|---|
| never banned | nothing |
| banned, its line in the Journal found | « Banni le {date}. » (S31), then « Motif : {motif} » or « Aucun motif écrit. » (S32) |
| banned, no line found | « Date et motif non disponibles. » (S33) |
| banned, with bookings to come | the lines above, then S35: this person cannot cancel them while banned; reactivate so that they can |
| active again | « Banni le {date}, réactivé le {date}. » (S34), then the reason |
| the status and the log disagree, after a change made directly in the database | banned, but the last ban found was lifted: S33. Active, but the last ban found was never lifted: S31 and the reason; the pill says « Actif » |

The reason is shown whole, as typed, and wraps.

**The counts**, at the head of the bookings card on the client's page only: « Terminés : {N} ·
Annulés : {N} · Absences : {N} » (S45), over all the bookings of the account. Under them: « Annulés par
le client ou par le salon. », because the server does not record who cancelled. « Absences » counts the
bookings whose pill reads « Absent ».

They are three numbers and nothing else: no rate, no colour, no threshold, no sort, and no salon ever
sees them. The published policy says « aucun profilage, aucun score »
(`web/app/politique-confidentialite/page.tsx:64-67`), and this page must keep it true.

### 2.7 « Bannir », click by click

1. « Bannir » on the page's bar. A dialog opens, « Bannir {nom} ? » (S51), or « Bannir ce client ? »
   for one with no name. It is a `FormDialog` in its destructive form.
2. It says the consequence (S52). What it says is true within 15 minutes: an access already given to
   the person's phone lives that long (`backend/lib/src/admin/admin_user_service.dart:127-129`).
3. It says what happens to the bookings to come (S53): how many, or that there are none. When the
   server did not say (an older one), it says S94, with no number.
4. The reason, optional, three lines, focused. Under it the warning of S54, always there, and the
   counter « 0 / 500 » (S54). The reason is shown to MyWeli only, and it outlives the account
   (§11, question 398).
5. « Bannir », or « Annuler », or Escape. Over 500 characters: S55 under the field, the focus in it,
   nothing sent. The button is never disabled for that.
6. While it is sent, the button pressed shows the loader, the field is disabled, and nothing closes the
   dialog.

| What came back | What the admin sees | The dialog | Focus |
|---|---|---|---|
| Banned, or already banned | the bar « Client banni » (S58); the page shows « Banni » and the suspension | closes | « Réactiver » |
| No answer (§2.14 says what counts as one) | the page is read again once, and the dialog says « Pas de réponse : vérification en cours… » (S103). Then one of the next three | stays while it reads | unchanged |
| … and the page now says banned | the bar « Pas de réponse, mais le client est bien banni. » (S59) | closes | « Réactiver » |
| … and the page still shows the old state | « Pas de réponse, et le changement n’apparaît pas sur la fiche. Vous pouvez confirmer de nouveau : c’est sans risque. » (S59), in the dialog, the reason kept | stays | « Bannir » in the dialog |
| … and the page could not be read | « Pas de réponse. C’est peut-être enregistré : vérifiez avant de réessayer. » (S60), the reason kept | stays | « Bannir » in the dialog |
| Refused: the reason is too long | S55 under the field | stays | the field |
| Refused: the review account | S61, in the dialog | stays | « Bannir » in the dialog |
| Another refusal the console knows, or a request no route handled (§2.14) | the matching sentence of S84, the reason kept | stays | « Bannir » in the dialog |
| The client no longer exists | the bar « Ce client n’existe plus. » (S37); the page becomes « Client introuvable » (S36) | closes | « Voir les clients » |
| The session ended | nothing on this page; the sign-in page says why | goes with the page | the sign-in page |

A second ban changes nothing: the server keeps the first reason and writes no second line. So trying
again after a doubt is safe.

The console never says that « nothing changed ». It knows only what the page shows when it is read again: a
slow first request may still land after that, and a ban that failed may already have removed the person's
devices (§3.5). Round 2 refused the same words for a payment, for the same reason
([its §2.7](admin-salon-page-offer-payment.md), step 8).

**The page was left.** The dialog cannot be closed while the request is out, but the browser's own « back »
can take the page away. The end is then said by a bar on whatever page is in front, the list included, and
**it names the client** (S95): another client's page may be the one in front, and « Client banni » alone
would read as being about that one. S58 is only said on the client's own page. With no answer, nothing is
read again: the store may already hold another client, and the bar sends the admin to the page.

### 2.8 « Réactiver », click by click

1. « Réactiver » on the bar. A dialog opens, « Réactiver {nom} ? » (S56), or « Réactiver ce client ? ».
   It has no field. The focus is on « Annuler », as in every confirmation; `FormDialog` does not do that
   today and gains it (§2.17). Today reactivating is one click with no question (§11, question 397).
2. It repeats the suspension (S31 and S32, or S33), so the decision is taken with the reason in view.
3. It says the consequence (S57): the person can sign in and book again, and must sign in again, since
   the ban ended every session.
4. It says what happens to the bookings to come (S106): how many, and that the person can cancel them
   again, or that there are none. This is where decision 395 leads: the admin reactivates so that the
   person can cancel. When the server did not say (an older one), there is no such line.
5. « Réactiver » sends it.

The outcomes are those of §2.7, a page that was left included (S95), with their own words: « Client
réactivé » (S58), « Pas de réponse, mais le client est bien réactivé. » (S59). An account already active answers like a success, and nothing is
written. The focus then goes to « Bannir ».

« Réactiver » stays available for the review account: one banned before this round must be healed.

### 2.9 « Effacer », click by click

« Effacer le compte » (S64) opens « Effacer le compte de {nom} ? » (S65). The name is joined with
`Formatters.de`, which writes « d’Awa » before a vowel; with no name it reads « Effacer ce compte ? ».
The dialog is a destructive `FormDialog`, 420 dp wide, and scrolls.

**What it holds, top to bottom.** Its four fields are all required, and the label of each says so.

1. **What goes and what stays** (S66). It is final. Deleting the files is attempted, not guaranteed: if
   the storage is down at that moment the account is still erased, and a file with no name on it may
   remain. The public page already says so (`web/app/suppression-compte/page.tsx:134-139`).
2. **For a banned client** (S67): nothing is kept that would stop a new account. To keep someone out, do
   not erase: leave the ban (§11, question 402).
3. **« Motif (obligatoire) »** (S68), two choices, none made in advance: « Demande vérifiée du client »
   and « Compte de test de MyWeli ». There is no third one and no free text. The focus starts on the
   first, and starting there does not choose it.
4. **« Numéro de dossier (obligatoire) »** (S69), only once the first choice is made. It takes `MWC-` and six capital
   letters or digits. What is typed or pasted is trimmed and put in capitals. Choosing the other reason
   removes the field and what it held. The prefix is question 404's. A test account of ours still needs the
   address and the password (§11, question 405).
5. **« Adresse e-mail du compte (obligatoire) »** (S70). Never filled in, and the address is not repeated in the
   dialog: it is on the page behind and in the person's case. Pasting is allowed. Capitals and spaces
   around it do not count.
6. **« Votre mot de passe admin (obligatoire) »** (S71), hidden, with no button to show it.
7. « Annuler » and **« Effacer définitivement »** (S74).

**On submit,** every field is checked, each fault goes under its own field, and the focus goes to the
first: a reason (« Choisissez un motif. »), a well-formed case number, an address, a password. Nothing
is sent while one is missing. The address is compared with the page's own before anything leaves; when
it differs, S70's « Ce n’est pas l’adresse de ce compte. » shows at once and no password try is spent.
The server compares it again.

**While it is out,** the loader is on « Effacer définitivement », the fields are disabled, and nothing
closes the dialog.

**Every answer:**

| What came back | What the admin sees | The dialog | Focus |
|---|---|---|---|
| **Erased** (204) | the console goes to the list, which reads itself again; the bar « Compte effacé » (S81) | closes | « Rafraîchir », on the list |
| **The account is already gone** (404) | the list, and the bar « Ce compte n’existe plus : il est effacé. » (S82) | closes | « Rafraîchir », on the list |
| **Not this account's address** (409 `confirmation_mismatch`) | « Ce n’est pas l’adresse de ce compte. » (S70), under the address. The account's address changed since the page was read | stays | the address |
| **An address nobody proved** (409 `email_unverified`), with a client's request (§11, question 407) | S78, in the dialog | stays | the reasons |
| **Bookings to come** (409 `future_bookings`) | S75 with the number, then the list: day and hour, status, salon, soonest first, 20 at most (S41); each salon is a link. For a banned client, S35 takes the place of S75's « Le client peut les annuler. » A salon pressed closes the dialog, then opens the salon | stays | the blocked block |
| **An open dispute** (409 `open_dispute`) | S77, then the disputes: day and hour, the salon's name as plain text, and « Voir le litige » (S50, heard S47) for each, which closes the dialog first | stays | the blocked block |
| **The review account** (403 `demo_account_locked`) | S61, in the dialog | stays | « Effacer définitivement » |
| **Wrong password** (403 `wrong_password`) | S71's third sentence, under the password | stays | the password |
| **Too many tries** (429 `locked_out`) | S72, in the dialog | stays | the password |
| **The count of tries cannot be read** (503 `throttle_unavailable`) | S73, in the dialog. No try is allowed that cannot be counted | stays | the password |
| **A malformed request** (400) | « Données invalides. » (S84), in the dialog. The console checks the same rules but one, so this means the two do not agree. The one: a password over 72 characters, which the server refuses here (§6.3) | stays | the first field |
| **No route handled the request**: the session had to be renewed first, and nothing answered the renewal (§2.14) | « Pas de connexion. Réessayez. » (S84) | stays | the password |
| **The same, but the renewal was answered without a new session** (`session_unavailable`, a code the console makes itself) | « Une erreur est survenue. Réessayez. » (S84); the client is not read again | stays | the password |
| **Any other server error** (a 5xx with neither `throttle_unavailable` nor `session_unavailable`) | read as « no answer », below: a part of the account may already be stripped, and the dialog must not say that nothing happened | stays | as below |
| **No answer** (§2.14) | the client is read again once, with S103 meanwhile. **Gone:** S82 on the list. **Still there:** S79. **Not read:** S80 | closes, or stays | the list, or the password |
| **The session ended** | nothing on this page; see « Told later » | goes with the page | the sign-in page |

**The password is emptied after every answer that leaves the dialog open**, so each new try is typed
again. The reason, the case number and the address stay. It is in no store, no log and no sentence.

**Five wrong passwords in a row block the console's sign-in for 15 minutes**, for the owner too: it is
the same count as the sign-in's, on purpose, and S71 says it. The session already open goes on. The
password is the server's last check, so none of the refusals above it spends a try.

**A second confirmation is safe.** The erase finishes what the first one left. If the first ended
meanwhile, the second finds the account gone and says S82. There is one Journal line.

**Blocked by bookings.** The dialog has no button to cancel them, because MyWeli has none. It says who
can: the client, from « Mes rendez-vous ». The salon can only refuse one it has not confirmed yet; for a
confirmed one it has « Terminé » and « Non présenté », which would record something false
(`backend/lib/src/appointments/pro_appointment_service.dart:48-63`, `:112-119`). For a banned client the way
is to close the dialog, press « Réactiver », and let the person cancel.

**Told later.** Two cases, and no name, address or case number is kept for either:

- **the page was left by the browser's « back » during the request.** The bar says the end on the page
  in front, which may be another client's. It gives no name, so its words say which page they are about:
  « L’effacement demandé depuis la fiche que vous avez quittée… » (S96: done, refused, or no answer). S81
  is never said there, not even on the list. An account found already gone is said as done. With no answer
  nothing is read again: the bar sends the admin to « Trouver par e-mail ». While that erase is out,
  coming back to the same client shows « Effacer le compte » disabled with S102.
  *(Since B22.6, 2026-12-25: when the erase is done and the list still holds a row whose number is
  on another client account, the list is read again once, quietly, so that no row keeps counting
  the erased account. With no such row nothing is read, as before.
  [admin-clients-shared-number-in-list.md](admin-clients-shared-number-in-list.md) §15.1, point 11.)*;
- **the session ended during the request.** The end is kept as an id and one of three words, and said
  once, at the next sign-in, on whichever page of the console opens (S83). It cannot wait for the
  client's page, as a late payment waits for its salon's: that page may no longer exist.

### 2.10 When « Effacer le compte » is disabled, and why

One reason at a time, the first that applies, in the line above the buttons:

| State | The line | « Bannir » |
|---|---|---|
| The client is not loaded | no bar at all | no bar |
| The review account | S61 | disabled too, in every case; « Réactiver » stays available. The server refuses its ban only while the account's code is set, and the ban that closes the account for good is made from the terminal (§3.5, §6.1, §11 question 408) |
| **The server sent no `bookings`** | S62 | enabled |
| No address on the account | S63: there is nothing to type to confirm | enabled |
| An erase of this client is out | S102 when the dialog is no longer there | disabled |
| A ban or a reactivation is out | none, the loader says it | disabled |

**It stays enabled when bookings to come or an open dispute are already on the page.** The page may be
old, and the server decides. Both are in view before the click.

**Why the third row matters.** The erase route that is live today ignores the fields it does not know.
A new console that called it would erase with no address, no dispute check and no password. The missing
`bookings` is how the console knows which server it talks to. A server rolled back between the page's
read and the click is not caught (§12).

### 2.11 The salon's page

Only its bookings card changes: two sections with their totals and in the right order; the hour, in the
salon's time; the client's name, with a link; « Client sans compte » and « Compte effacé »; the dispute
pill; no second dispute while one is open. The counts and S43 are not drawn there: they are about an
account, not about a salon. The pills and the links to the disputes go further than decision 390 (§1.2, §11
question 409). Its other cards, its bar and its payment dialog do not change, nor does the
measure that makes it one column.

A client's name reaches this page, never a phone or an address: those are one press away, on the
client's page.

### 2.12 Opening a dispute, on both pages

« Ouvrir un litige » opens a `FormDialog` with the title and field of today (S49). A line names the
booking: its day and hour, and the salon or the client (S100). The reason is required, its label says so,
and it is focused; empty, S97 shows under it.

| What came back | What the admin sees |
|---|---|
| Opened | the dialog closes, the bar « Litige ouvert » (S49), and the page reads itself again: the pill is on the row. The focus goes to that pill |
| **One is already open** (409 `dispute_already_open`; §11, question 409) | S50 in the dialog, with « Voir le litige », which closes the dialog and opens it. The reason stays in the field until then: it was not saved anywhere |
| The booking no longer exists | « Introuvable. » (S84) in the dialog |
| No answer | S103 while the page is read again. Three ends. **An open dispute is found on the booking:** the dialog closes, the bar is S98's first sentence. **The booking was read and has none:** S98's second, the dialog stays. **It cannot be told:** S60, the dialog stays; the page was not read, or, on a salon's page, the booking is no longer among the rows sent back |
| Another refusal the console knows, or a request no route handled (§2.14) | the matching sentence of S84; the dialog stays with the reason |
| The page was left during the request | a bar on the page in front, which names the booking (S107): opened, not opened (every refusal, an already open one included), or no answer. Nothing is read again |
| The session ended | the dialog goes with the page |

**What tells an open dispute.** On a client's page, `openDisputes`: it covers every booking of the client,
so an absence there is certain even when the booking is not among the 20 shown. On a salon's page there is
only the row's own `dispute` (§3.8), and a section holds 20 rows: a booking that left them says nothing, and
the console does not turn that silence into « none ».

A second try after a doubt cannot make a second dispute: the server refuses it and names the first.

### 2.13 The Journal

- **A line about a client has a link**, an icon button in the « Cible » cell, « Ouvrir la fiche du
  client » (S87), heard with the date and time of its line, since every link would otherwise have one name. Lines about a salon, a booking or a Pro account get none in this round (§11, question
  406).
- **« Compte client effacé » has no link**: there is no page to open. An older line about someone erased
  since still has one, and it leads to « Client introuvable » (S36).
- **The line of an erase says why** (S86), after the action's own words (S85): « Compte client effacé · Demande vérifiée, dossier MWC-4T7K2Q »
  or « Compte client effacé · Compte de test ». Its « Motif » cell reads « — »: the reason is a code of
  the server's, already said in words. An erase line from before this round reads as today.
- The « Cible » still shows the raw type and id. Dates stay in the admin's own time, as decided for this
  page (`mobile/lib/screens/admin/admin_audit_screen.dart:117-119`).

### 2.14 States

| Screen | Loading | Empty | Error | Not found | Session ended |
|---|---|---|---|---|---|
| **List** | the skeleton rows, also before anything was asked: a list nobody has read is never « Aucun client » | « Tous »: S14. « Actifs »: S15. « Bannis »: S16. A search, on any tab: S17 with « Effacer la recherche ». An empty page after an erase: the last page that exists | with no rows: « Chargement impossible », the cause, « Réessayer » (S90). With rows: they stay, and S90's line above them | not applicable | the store is emptied and the sign-in page says « Votre session a expiré. Reconnectez-vous. » (S84). After signing in the console comes back to this page |
| **Lookup** | the loader on « Rechercher » | S23 | §2.3 | S23 | the dialog goes with the page, and nothing typed is kept |
| **Client's page** | the page's skeleton, no bar | none: a client that exists has a card | with nothing drawn: « Chargement impossible », the cause, « Réessayer ». Over a drawn page: it stays, with S91 above it, the cause, and « Réessayer » | S36, with « Voir les clients » and no « Réessayer », which could not succeed. It replaces a page already drawn when any answer says the client is gone | as the list |
| **Bookings card** | the page's skeleton | S40, one for each section | an older server: S42 | the salon or client gone: S101, S44 | with the page |
| **Dialogs** | the loader on the button pressed | not applicable | §2.7 to §2.9, §2.12 | S37 or S82 | with the page; an erase is told later (S83) |

**An answer that never came.**

| Request | After | What follows |
|---|---|---|
| a list, a page, a lookup | 15 seconds | « Pas de connexion. Réessayez. »; nothing was at stake |
| a ban, a reactivation, a dispute, an erase | 30 seconds, a connection that drops, a server error (5xx) whose code the console does not know, or an answer it cannot read | one read of the page, 15 seconds at most, then one of three sentences; no read when the page was left. **Never a second write by itself** |

A write whose connection drops may still have reached the server, so it is treated as « no answer », not as
« no connection »: the payment's own rule (`mobile/lib/services/admin/admin_service.dart:29-46`, `:238-280`),
which tells doubt by exclusion: whatever is not a refusal the route is known to write. On these four writes
two failures are not doubt, because **no route handled the request**. Both start the same way: the access had
expired, the gate answered 401 and did nothing, and the console tried to renew the session before asking
again (`mobile/lib/services/api/refreshing_http_client.dart:77-103`).

- Nothing answered the renewal: « Pas de connexion. Réessayez. » (S84).
- Something answered it without a new session, or another tab renewed it meanwhile: the console makes the
  answer `500 session_unavailable` itself (`:97-101`, `:251-264`): « Une erreur est survenue. Réessayez. »
  (S84).

In both the page is not read again, and what was typed stays, the password apart.

**An answer that came late.**

| Case | What happens |
|---|---|
| The list answers for a tab, a search or a page since left | dropped; the newer request decides |
| The page answers for client A while client B is shown | dropped |
| The address changes to another client under the same screen | the page empties at once, reads the new one, and closes nothing: a dialog can only be open over its own client |
| A ban, a reactivation or a dispute of A ends while B is shown | B does not change; the bar says A's end and names A (S95, §2.7), or the booking (S107, §2.12) |
| An erase of A ends while B is shown | B does not change and stays on screen; the bar says that it is about the page that was left (S96, §2.9) |
| Anything ends after the session did | dropped; only an erase leaves a word for the next sign-in. A ban's end is on the client's page after signing in |

**Edge cases.**

- **Two tabs, or a page left open.** Nothing is pushed to an open page. A client banned in one tab is
  « Actif » in the other until it reads again; pressing « Bannir » there answers as a success.
- **The client deletes their own account while the page is open.** The next action answers « Ce client
  n’existe plus. », or for an erase S82.
- **The client books while the erase dialog is open.** The server refuses and lists it. One made between
  the check and the last step is not caught (§12).
- **An unknown status** from a newer server: the pill reads « — ».

### 2.15 Narrow window, 200 % text, keyboard, screen reader

**Narrow window and 200 % text.** The two sizes to hold are 840 dp with text at 200 %, and 1280 dp at
100 %; a dialog must also hold in 360 dp at 200 %.

- The list becomes blocks, and the page one column, on a measure of its own strings.
- An address breaks at its seams only. A phone, a price and a booking's date with its hour never break.
  No word is cut, and nothing ends in « … ».
- « Trouver par e-mail » goes under the tabs, and the tabs scroll sideways. The bar's buttons take a
  second line, and take the width of their words: no fixed box around a label.
- A dialog scrolls as a whole. A sentence that appears under the fold is brought into view.
- In the erase and the dispute dialogs a field's label is a line of text above the field, which wraps, and
  the field is named with the same words (`AppTextField.semanticsLabel`). A label inside the field stays on
  one line and is cut when it is too long, as « Adresse e-mail du compte (obligatoire) » is at 200 %.

**Keyboard.** Every action can be done without a mouse, and each focus is visible.

| Where | Order of Tab |
|---|---|
| List | the menu, the search field, its clear button, « Rafraîchir », the tabs, « Trouver par e-mail », then for each row the row and its copy button, then « Précédent », « Suivant » |
| Client's page | « Retour », the copy buttons, the open disputes, then each booking: who, the dispute pill, « Ouvrir un litige »; then « Effacer le compte », « Bannir » or « Réactiver » |
| Erase dialog | the reasons (arrows between them), the case number, the address, the password, the links of a refusal, « Annuler », « Effacer définitivement » |

Enter on a row opens it. Enter in a one-line field of a dialog submits that dialog; in the ban's and the
dispute's reason it makes a new line. Escape is « Annuler », except while a request is out.

**Focus after each action.**

| After | Focus |
|---|---|
| « Annuler » or Escape in any dialog | the button that opened it |
| « Retour » to the list, to a salon's page or to a client's page | the row or the link that opened the page |
| « Retour » after a link pressed in a dialog, which closed first (« Voir le litige », a salon in a refused erase) | the button that had opened the dialog: « Effacer le compte », or the booking's « Ouvrir un litige ». When that one is gone, because the page now shows the open dispute, the booking's dispute pill |
| a tab, « Suivant », « Rafraîchir » | stays on it, also while it is disabled |
| « Réessayer » above the list's rows that stayed | « Rafraîchir » |
| « Réessayer » above a client's page that stayed (S91) | the client's card, on a node of its own that is not a Tab stop, as `AdminReadCard` does; the page has no « Rafraîchir » |
| « Réessayer » in place of a page | the page's first control, once it is drawn |
| « Effacer la recherche » under « Aucun résultat » | the search field |
| a ban | « Réactiver »; a reactivation, « Bannir » |
| an erase | « Rafraîchir » on the list: the row that opened the page is gone |
| a client found gone | « Voir les clients » |

**What a screen reader hears.**

- Each page's title is a first-level heading; « Rendez-vous », its two sections, « Litiges en cours » and
  « Motif (obligatoire) » are second-level.
- A client of the list is a button named by the name, the sign-up date and the status (S108). The contact is
  its own sentence (S13), which starts with the name, so that the copy button after it has an owner.
- A booking is one sentence (S99): the date and hour, the status, the price when there is one, who, and
  the dispute. The controls after it are named by the salon or the client, by S47, and by S110: no two
  bookings' controls have the same name.
- The three counts are read as one line, with the sentence under them.
- An answer inside a dialog, S103 included, is a live region: heard when it appears, the focus where it
  was. A bar is heard as every bar of the console.
- The list's refresh line, the line above a client's page that stayed (S91), « Aucun résultat » and the
  lookup's result are live regions. The result is one sentence (S109), and « Ouvrir la fiche » is a button
  after it.
- Each field is named by its label. The counter says « 12 caractères sur 500 ». The password is
  announced as hidden.
- « Banni », « Litige ouvert » and « Numéro non vérifié » are words; no state is a colour alone.
- A disabled button is announced as unavailable, and the line that says why comes before it.

### 2.16 The sentences to approve

Curly apostrophes, and plain spaces before « : ; ? ! » and inside « », as in every string of the console
today. Counts use the app's own plural, where zero is singular. {nom} is the client's name, or « Client
sans nom ».

Status: **approved N** is a sentence the owner approved in decision N; **existing** is one the console or
the app already says and no decision names; **new** was approved with the others on 2026-12-22, by decision 414 (§11). S38 and S76 are not used:
their cases show S36 and S35, and the other numbers were kept.

Not in the table, because this round neither writes nor changes them: the words of the client's app, of the
website and of MyWeli Pro quoted in this document, and the sentences of today's console named under
« Leaving these pages ». The six e-mail replies are a list of their own, in §10.3 (question 413).

| Id | Where it shows | Sentence | Status |
|---|---|---|---|
| S1 | list's title, menu | « Clients » | existing |
| S2 | list, tabs | « Tous » · « Actifs » · « Bannis » | existing |
| S3 | list, search field, hint | « Nom ou téléphone… » | existing |
| S4 | list, search field, heard | « Rechercher un client » | approved 355 |
| S5 | list, under the search field, an « @ » typed | « Pour chercher une adresse e-mail, utilisez « Trouver par e-mail ». » | approved 347 |
| S6 | list, columns | « Client » · « E-mail et téléphone » · « Inscrit le » · « Statut » | « E-mail et téléphone » new; the rest existing |
| S7 | everywhere a client has no name | « Client sans nom » | new |
| S8 | list, page: no address | « Pas d’e-mail » | approved 347 |
| S9 | list, page: no phone | « Pas de téléphone » | new |
| S10 | list, page: a number nobody proved | « Numéro non vérifié » | new |
| S11 | list, page, lookup: marks | « Relais Apple » · « Compte de revue » | approved 345 |
| S12 | copy buttons, and their bars | « Copier l’e-mail » · « Copier le numéro » · « E-mail copié » · « Numéro copié » · « La copie a échoué. Réessayez. » | approved 347 |
| S13 | list, a row's contact, heard | « Client : {nom}. E-mail : {adresse}. Téléphone : {numéro}. » A missing part is « Pas d’e-mail. » or « Pas de téléphone. »; the marks and S10 follow, each with its full stop | new |
| S14 | list, « Tous », empty | « Aucun client » / « Aucun client n’est encore inscrit. » | title existing; sentence new |
| S15 | list, « Actifs », empty | « Aucun client actif » | new |
| S16 | list, « Bannis », empty | « Aucun client banni » | new |
| S17 | list, a search with no result | « Aucun résultat » / « Aucun client ne correspond à « {recherche} ». » | title approved 347; sentence new, on that decision's model |
| S18 | bar, after « Rafraîchir » | « Liste mise à jour » | approved 350 |
| S19 | lookup, title | « Trouver un client par e-mail » | new |
| S20 | list, the lookup's button | « Trouver par e-mail » | approved 347 |
| S21 | lookup, field, help, buttons | « Adresse e-mail » · « L’adresse exacte du compte, en entier. » · « Rechercher » · « Fermer » | approved 347 |
| S22 | lookup, result | « Compte créé le {date} » · « Ouvrir la fiche » | first approved 347; second existing in the Pro app, new here |
| S23 | lookup, none | « Aucun compte client à cette adresse. » | new |
| S24 | lookup, server too old | « Le serveur ne gère pas encore cette recherche. » | new |
| S25 | page, the card's rows | « E-mail » · « Téléphone » · « Inscrit le » · « Connexion » | « Connexion » new; « E-mail » approved 347; the rest existing |
| S26 | page, ways to sign in | « Google » · « Apple » · « Code par e-mail » · « Numéro vérifié » | new |
| S27 | page, no way to sign in | « Aucun moyen de connexion vérifié » | new |
| S28 | page, lookup: the address's state | « Adresse vérifiée » · « Adresse non vérifiée » | new |
| S29 | page, under a relay address | « Adresse masquée par Apple. Un message n’arrive que s’il part d’une adresse MyWeli. » | approved 347 |
| S30 | page, under the review account's address | « Compte de démonstration des stores. Cette adresse ne reçoit aucun e-mail. » | approved 347 |
| S31 | page and « Réactiver »: banned | « Banni le {date}. » | new |
| S32 | page and « Réactiver »: the reason | « Motif : {motif} » · « Aucun motif écrit. » | new |
| S33 | page and « Réactiver »: nothing found | « Date et motif non disponibles. » | new |
| S34 | page, active again | « Banni le {date}, réactivé le {date}. » | new |
| S35 | page, and the refused erase of a banned client with bookings to come | « Ce client ne peut pas annuler ses rendez-vous à venir tant qu’il est banni. Réactivez le compte pour qu’il puisse le faire. » | new |
| S36 | page, not found; also from an old Journal line | « Client introuvable » / « Aucun client ne correspond à ce lien. » / « Voir les clients » | title existing in the Pro app, new here; the rest new, on the model of decision 363 |
| S37 | bar, the client went while the page was open | « Ce client n’existe plus. » | new, on the model of decision 363 |
| S39 | bookings card, titles | « Rendez-vous » · « À venir ({N}) » · « Passés ou annulés ({N}) » | new |
| S40 | bookings card, an empty section | « Aucun rendez-vous à venir. » · « Aucun rendez-vous passé. » | new |
| S41 | bookings card and refused erase, more than 20 | « Les {n} premiers sur {N}. » · « Les {n} derniers sur {N}. » | new |
| S42 | bookings card, server too old | « Le serveur ne donne pas encore cette liste. » | new |
| S43 | bookings card, client's page | « Rendez-vous pris avec ce compte. Ceux qu’un salon a saisis lui-même n’y figurent pas. » | new |
| S44 | bookings card, salon's page | « Client sans compte » · « Compte effacé » | new |
| S45 | client's page, the counts | « Terminés : {N} · Annulés : {N} · Absences : {N} » / « Annulés par le client ou par le salon. » | new |
| S46 | bookings card, the dispute's pill | « Litige ouvert » · « Litige résolu » | existing as Journal words and bars; new as pills |
| S47 | the dispute's link, heard; on a pill, after the pill's own words | « Voir le litige du rendez-vous du {date} à {heure} » | new |
| S48 | client's page, the open disputes | « Litiges en cours : {N} » | new |
| S49 | dispute: button and title, field, confirm, bar | « Ouvrir un litige » · « Motif du litige (obligatoire) » · « Ouvrir » · « Litige ouvert » | existing; « (obligatoire) » new |
| S50 | dispute, one is already open; its second sentence is also the link of each line in « Litiges en cours » and in an erase refused by a dispute | « Un litige est déjà ouvert pour ce rendez-vous. » / « Voir le litige » | new |
| S51 | ban, title and button | « Bannir {nom} ? » · no name: « Bannir ce client ? » / « Bannir » | first new; the rest existing |
| S52 | ban, consequence | « Le client est déconnecté de tous ses appareils et ne peut plus se connecter ni réserver. » | new |
| S53 | ban, bookings to come | several: « Il a {N} rendez-vous à venir : ils restent dans l’agenda des salons, et il ne pourra plus les annuler. » · one: « Il a 1 rendez-vous à venir, qui reste dans l’agenda du salon et qu’il ne pourra plus annuler. » · none: « Aucun rendez-vous à venir. » | new |
| S54 | ban, the reason and its rule | « Motif (facultatif) » / « Gardé dans le Journal, sans durée fixée, même si le compte est effacé. N’y écrivez ni nom, ni adresse, ni numéro. » / the counter « {n} / 500 », heard « {n} caractères sur 500 » | new; the counter existing |
| S55 | ban, under a reason too long | « Le motif dépasse 500 caractères. » | new |
| S56 | reactivate, title and button | « Réactiver {nom} ? » · no name: « Réactiver ce client ? » / « Réactiver » | titles new; button existing |
| S57 | reactivate, consequence | « Le client peut de nouveau se connecter et réserver. Il devra se reconnecter. » | new |
| S58 | bars, on the client's own page | « Client banni » · « Client réactivé » | existing |
| S59 | ban and reactivation, no answer, the page read again | « Pas de réponse, mais le client est bien banni. » · « Pas de réponse, mais le client est bien réactivé. » · « Pas de réponse, et le changement n’apparaît pas sur la fiche. Vous pouvez confirmer de nouveau : c’est sans risque. » | new |
| S60 | no answer, the page not read: ban, reactivation, dispute | « Pas de réponse. C’est peut-être enregistré : vérifiez avant de réessayer. » | approved 385 |
| S61 | page's bar, and a refused ban or erase: the review account | « Compte de revue des stores : il ne peut être ni banni ni effacé ici. » | new |
| S62 | page's bar, server too old | « Le serveur ne gère pas encore l’effacement depuis cette page. » | new |
| S63 | page's bar, no address | « Pas d’adresse e-mail sur ce compte : l’effacement ne peut pas être confirmé ici. » | new |
| S64 | page's bar, button | « Effacer le compte » | new |
| S65 | erase, title | « Effacer le compte de {nom} ? » (« d’{nom} » before a vowel) · no name: « Effacer ce compte ? » | new |
| S66 | erase, consequence | « L’effacement est définitif. Le profil, les connexions, les favoris et les captures d’acompte sont supprimés. Les rendez-vous et les avis restent, sans son nom. » | new |
| S67 | erase, a banned client | « Ce client est banni. Rien n’est gardé pour l’empêcher de créer un nouveau compte. » | new |
| S68 | erase, the reason | « Motif (obligatoire) » · « Demande vérifiée du client » · « Compte de test de MyWeli » / under it: « Choisissez un motif. » | the label and « Choisissez un motif. » existing (the refusal dialog); the two reasons new |
| S69 | erase, the case number | « Numéro de dossier (obligatoire) » · hint « MWC-XXXXXX » / under it: « Numéro attendu : MWC- suivi de 6 lettres ou chiffres. » | new |
| S70 | erase, the address | « Adresse e-mail du compte (obligatoire) » / under it: « Saisissez l’adresse du compte, en entier. » · « Ce n’est pas l’adresse de ce compte. » | new |
| S71 | erase, the password | « Votre mot de passe admin (obligatoire) » / under it: « Indiquez votre mot de passe. » · « Mot de passe incorrect. Après 5 erreurs, la connexion à la console est bloquée 15 minutes. » | « Indiquez votre mot de passe. » existing (sign-in); the rest new |
| S72 | erase, too many tries | « Trop de tentatives. Réessayez plus tard. » | existing (sign-in) |
| S73 | erase, the count of tries unreadable | « Service momentanément indisponible. Réessayez dans un instant. » | existing (sign-in) |
| S74 | erase, confirm button | « Effacer définitivement » | new |
| S75 | erase refused, bookings to come | several: « Effacement refusé : {N} rendez-vous à venir. Le client peut les annuler. Le salon peut seulement refuser ceux qu’il n’a pas encore confirmés. » · one: « Effacement refusé : 1 rendez-vous à venir. Le client peut l’annuler. Le salon peut seulement le refuser s’il ne l’a pas encore confirmé. » For a banned client, S35 stands in place of « Le client peut les annuler. » or « Le client peut l’annuler. » | new |
| S77 | erase refused, open dispute | one: « Effacement refusé : un litige est en cours. Résolvez-le d’abord : l’effacement supprime la preuve d’acompte. » · several: « Effacement refusé : {N} litiges sont en cours. Résolvez-les d’abord : l’effacement supprime la preuve d’acompte. » | new |
| S78 | erase refused, address nobody proved | « L’adresse de ce compte n’est pas vérifiée : elle ne prouve pas qui demande. Effacement refusé pour ce motif. » | new |
| S79 | erase, no answer, the account still there | « Pas de réponse, et le compte existe encore. L’effacement est peut-être en cours : attendez une minute, puis confirmez de nouveau. C’est sans risque. » | new |
| S80 | erase, no answer, the page not read | « Pas de réponse. Le compte est peut-être effacé. Vous pouvez confirmer de nouveau : c’est sans risque. » | new |
| S81 | bar, on the list, when the erase dialog closes on a success | « Compte effacé » | new, no full stop, like the bars beside it |
| S82 | bar, on the list: already gone | « Ce compte n’existe plus : il est effacé. » | new |
| S83 | bar, next sign-in: an erase whose session ended | « Un effacement envoyé juste avant la fin de la session précédente a abouti. » · « Un effacement envoyé juste avant la fin de la session précédente n’a pas abouti. » · « Un effacement envoyé juste avant la fin de la session précédente est resté sans réponse : cherchez le compte pour vérifier. » | new, on the model of decision 363 |
| S84 | failures and buttons, everywhere | « Pas de connexion. Réessayez. » · « Une erreur est survenue. Réessayez. » · « Action non autorisée. » · « Données invalides. » · « Introuvable. » · « Votre session a expiré. Reconnectez-vous. » (sign-in page) · « Réessayer » · « Annuler » | existing |
| S85 | Journal, actions | « Compte client effacé » · « Client banni » · « Client réactivé » | existing |
| S86 | Journal, after « Compte client effacé » | « · Demande vérifiée, dossier {MWC-…} » · « · Compte de test » | new |
| S87 | Journal, a client's line, the link's name | shown: « Ouvrir la fiche du client » · heard: « Ouvrir la fiche du client, ligne du {date} à {heure} » | new |
| S88 | list, tools and pager | « Rafraîchir » · « Effacer la recherche » · « Précédent » · « Suivant » · « Page {n} » | approved 347 |
| S89 | list, the count | « 1 client » · « {N} clients » | new, on the model of decision 347 |
| S90 | list and page, a failed read | « Chargement impossible » (existing) · above rows that stay: « La liste n’a pas été mise à jour. » (347), then the cause | approved 347 / existing |
| S91 | client's page, above a page that stays | « La fiche n’a pas été mise à jour. », then the cause | new |
| S92 | lookup, under the field | « Saisissez une adresse e-mail. » · « Saisissez une adresse e-mail valide. » | approved 347 |
| S93 | client's page, title; list, label of a block | « Client » | existing |
| S94 | ban, bookings to come not known | « Ses rendez-vous à venir restent dans l’agenda des salons, et il ne pourra plus les annuler. » | new |
| S95 | bar, page left: ban or reactivation | « {nom} : client banni. » · « {nom} : client réactivé. » · refused: « {nom} : l’état du compte n’a pas été modifié. Rouvrez sa fiche. » · no answer: « Pas de réponse pour {nom} : c’est peut-être enregistré. Vérifiez sur sa fiche. » | new, on the model of decision 363 |
| S96 | bar, page left: erase | « L’effacement demandé depuis la fiche que vous avez quittée a abouti. » · « L’effacement demandé depuis la fiche que vous avez quittée n’a pas abouti : rouvrez cette fiche. » · « L’effacement demandé depuis la fiche que vous avez quittée est resté sans réponse : cherchez le compte pour vérifier. » | new, on the model of decision 363 |
| S97 | dispute, reason empty | « Saisissez le motif du litige. » | new |
| S98 | dispute, no answer, the page read again | « Pas de réponse, mais le litige est bien ouvert. » · « Pas de réponse, et le litige n’apparaît pas. Vous pouvez confirmer de nouveau : il ne sera pas ouvert deux fois. » | new |
| S99 | bookings card, a row, heard | « Rendez-vous du {date} à {heure}. {statut}. {prix}. {salon ou client}. {litige}. » The parts that are missing are not said | new |
| S100 | dispute, the booking named | « Rendez-vous du {date} à {heure} · {salon ou client} » | new |
| S101 | bookings card, client's page, salon gone | « Salon introuvable » | approved 347 |
| S102 | page's bar, an erase still out | « Un effacement de ce compte est en cours. » | new |
| S103 | any dialog, no answer, while the page is read again | « Pas de réponse : vérification en cours… » | new |
| S104 | list, page, lookup, bookings card: the pills | « Actif » · « Banni » / « En attente » · « Confirmé » · « Terminé » · « Annulé » · « Absent » | existing |
| S105 | page, the way back; bookings card, a salon with no name | « Retour » · « Salon » | existing |
| S106 | reactivate, bookings to come | several: « Il a {N} rendez-vous à venir : il pourra de nouveau les annuler. » · one: « Il a 1 rendez-vous à venir : il pourra de nouveau l’annuler. » · none: « Aucun rendez-vous à venir. » · not known (an older server): no line | new |
| S107 | bar, page left: dispute | « Litige ouvert pour le rendez-vous du {date} à {heure}. » · « Le litige du rendez-vous du {date} à {heure} n’a pas été ouvert : revenez au rendez-vous pour réessayer. » · « Pas de réponse pour le litige du rendez-vous du {date} à {heure} : il est peut-être ouvert. Vérifiez avant de réessayer. » | new, on the model of decision 363 |
| S108 | list, a row, heard | « {nom}. Inscrit le {date}. {statut}. » | new |
| S109 | lookup, the result, heard | « {adresse}. {marques}. {état de l’adresse}. {statut}. Compte créé le {date}. » An account with no mark says none | new |
| S110 | bookings card, the button that opens a dispute, heard | « Ouvrir un litige pour le rendez-vous du {date} à {heure} » | new |
| S111 | erase refused for bookings to come, and none is left when the server lists them (§14: the last one’s hour passed during the request); the same for a banned client | « Effacement refusé : un rendez-vous était encore à venir à l’instant. Confirmez de nouveau. » | new, added after the sign-off: decision 422 (2026-12-23) |

**The kind of each bar.** It sets the colour, the icon and the time on screen, 3 seconds or 6
(`mobile/lib/widgets/common/app_snack_bar.dart:17-20`), on round 2's model:

| Kind | Bars |
|---|---|
| success | S12's « E-mail copié » and « Numéro copié » · S18 · S49's « Litige ouvert » · S58 · S81 · S95's first two · S96's first · S107's first |
| info | S59's first two · S82 · S83's first · S98's first |
| error | S12's « La copie a échoué. Réessayez. » · S37 · S83's last two · S95's last two · S96's last two · S107's last two |

S59's third sentence, S60 and S98's second are never bars: they are said inside their dialog.

**Leaving these pages:** « Motif (interne) », « Aucun client ne correspond à ce filtre. », « Derniers
rendez-vous », « Motif du litige » without its « (obligatoire) », « Échec », « Action impossible », and « — » in place of a missing contact.

**Not changed:** the client's own app says « suspendu » to a banned person. The console says « banni ».

### 2.17 Reuse, and what is new

**Reused as they are:** `AdminScaffold`, `AdminSearchField`, `AdminSegmentedControl`,
`AdminStackedTable`, `AdminPager`, `AdminCopyButton`, `AdminEmailText`, `AdminOwnerPhoneRow`,
`AdminOwnerMark`, `AdminDetailCard`, `AdminActionBar`, `AdminBarNote`, `AdminNoteFooter`, `StatusChip`,
`AppTextField`, `EmptyState`, `AppAsyncView`, `InlineFeedback`, `RevealWhenShown`,
`AppSnackBar`, `TextFit`, and from the core `openPageOrGoBack`, `goBackToPage`, `toSalonTime`,
`Formatters`, `Validators.email`.

**Changed:**

- `AdminBookingsCard`: typed bookings, two sections, a « who » that is a link, the dispute's pill, 48 dp.
  It is one card for both pages; the map-based one goes.
- `AdminProfileCard`: a row's value may be a widget, for the address with its button and its state.
  Today a row is two strings and only the footer is free (`admin_detail_widgets.dart:64-128`).
- `_DisabledKeepsFocus` (`admin_providers_screen.dart:643-655`) leaves the Salons list and is shared.
- `network_limits.dart`: the client lookup is a read (§2.3).
- `FormDialog`, and `showFormDialog` with it: an optional `autofocusCancel`, false by default, which gives
  « Annuler » the focus when the dialog opens. Today it does not, on purpose, because a form focuses its
  first field (`mobile/lib/widgets/common/form_dialog.dart:32-35`, `:188-195`); « Réactiver » has no field.
  `ConfirmDialog` does focus « Annuler », but it closes on confirm, before the answer
  (`mobile/lib/widgets/common/confirm_dialog.dart:172-178`).
- `AppButton`: an optional `isDestructive`, false by default, which draws the text type in
  `AppColors.error`, with its loader and its ordinary disabled colour. Today that type takes no colour
  (`mobile/lib/widgets/common/app_button.dart:83-104`). The two options change no pixel for a caller that
  passes neither.
- « Journal »: the link, and the erase line's words.

**New:**

- the client's contact cell. The owner's says « Propriétaire : » to a screen reader
  (`mobile/lib/screens/admin/widgets/admin_owner_contact.dart:195-212`), so it cannot be used as it is;
- the client lookup dialog, beside the Pro one;
- one dialog for « Bannir » and « Réactiver »;
- the erase dialog. Its reasons, the case number's prefix and its sentences are given to it, so that a
  Pro account's erase can use it later: reusable by construction, not wired to Pro;
- the dispute dialog, a `FormDialog`, which stays open on a failure.

`SYSTEM.md` §11 and §15 gain the two options and the new shared widgets, in the console PR.

`showReasonDialog` closes on its confirm button, before the answer. It is no longer used
for a client, nor to open a dispute. Resolving a dispute, and the other pages, keep it.

---

## 3. API & contract

« The gate » is
`backend/routes/admin/_middleware.dart`. Every path below sits under `/admin`, so the gate answers
first: no token, or an expired one → 401 `unauthorized`; a client's or a salon member's token → 403
`forbidden` (`backend/routes/admin/_middleware.dart:38-50`). Every answer that passes back through the
gate carries `Cache-Control: private, no-store` (`:30-36`). One does not: the 400 `invalid_body` that
the observability layer builds when a handler throws on a field of the wrong type (`:13-20`). It holds
a code and no data.

Errors use the standard envelope `{error}` (`backend/lib/src/responses.dart:9-18`). Where a refusal
also says what blocks, the extra keys sit beside `error`.

### 3.1 The shared objects

**`AdminClientRow`** is built key by key by a new function on the admin side. `AuthUser.toJson()` is
not touched: it is also the answer of the public sign-in
(`backend/lib/src/auth/auth_repository.dart:242-253`), so a key added there would reach the apps.

| Key | Type | Source |
|---|---|---|
| `id` | string | `users.id` |
| `name` | string or null | `users.name` |
| `email` | string or null | `users.email` |
| `emailVerified` | boolean | `users.email_verified` |
| `phoneNumber` | string or null | `users.phone_number` |
| `phoneVerified` | boolean | `users.phone_verified` |
| `authProvider` | string or null | `users.auth_provider`; kept because the console in production may read it |
| `signInMethods` | array of `google`, `apple`, `email`, `phone`, always in that order, possibly empty | `google` and `apple`: the account's sub column is set. `email`: an address is on file and proven. `phone`: a number is on file and proven |
| `reviewAccount` | boolean | `id == kDemoClientId` (`backend/lib/src/auth/demo_client_seam.dart:36`), never a comparison of the address |
| `status` | `active` or `banned` | `users.status` |
| `createdAt` | date-time, UTC | `users.created_at` |

`avatarUrl` leaves the admin answers: no admin page draws it. The Google and Apple subs never leave
the store. `phone` in `signInMethods` means « this number is proven », not « sign-in by SMS is open »:
SMS sign-in is closed at launch.

**`AdminBookingSalon`** is `{id, name, status, timezone}`, read with `ProvidersRepository.byIds`
(`backend/lib/src/providers_repository.dart:38`). It is null when the salon no longer exists. The
existing `withProviderFacts` is not used: it also brings the salon's phone and Mobile Money number.

**`AdminBookingClient`** is `{kind, id, name}`:

| `kind` | When | `id` | `name` |
|---|---|---|---|
| `account` | the booking's `user_id` is an account that exists | the account's id | the account's name, or null |
| `manual` | the salon entered the booking itself (`user_id = 'manual'`) | null | the name the salon typed, or null |
| `gone` | the account no longer exists, or the booking carries the tombstone `__deleted__` (`backend/lib/src/privacy/anonymized_identity.dart:44`) | null | null |

**`AdminBookingDispute`** is `{id, status}`, with `status` `open` or `resolved`; null when the booking
has no dispute. When a booking has several: the open one (the oldest, if old data holds two open ones),
else the one created last.

**`AdminBooking`** is `id`, `appointmentDate` (date-time, UTC), `status` (`pending`, `confirmed`,
`completed`, `cancelled`, `noShow`), `totalPrice` (number or null) and `dispute`. On the client's page
it also carries `salon`; on the salon's page it also carries `client`. It never carries the notes, a
phone number, the deposit capture's key, the deposit's coordinates or the services. Today's answer
carries 27 keys, these included (`backend/lib/src/db/postgres_appointment_repository.dart:230-261`).

**`AdminBookingSection`** is `{items, total}`: at most 20 bookings, limited in SQL, and the number of
bookings the section really holds.

- **upcoming**: `status` is `pending` or `confirmed`, and `appointment_date > now`. This is exactly
  the predicate that makes an erase refuse
  (`backend/lib/src/privacy/user_erasure_service.dart:127-135`). Order: date ascending, then id
  ascending in byte order.
- **past**: every other booking. A cancelled booking dated next week is here, and so is a confirmed
  one from last month that nobody closed. Order: date descending, then id descending in byte order.

One `now` is read per answer and passed to every query, so `upcoming.total + past.total` is always the
number of bookings, and a booking whose hour passes during the request is in one section only.

**`AdminSuspension`** is `{at, reason, liftedAt}`: two UTC date-times and the free text typed at the
time. It is the latest `user.ban` line of the audit log for this client, with the first `user.unban`
line that follows it, if any. Null when no `user.ban` line exists. The answer does not say who did it:
the log holds an opaque admin id, there is one admin, and « Journal » already shows it.

**`AdminOpenDispute`** is `{id, appointmentId, appointmentDate, salon}`.

### 3.2 `GET /admin/users`

The query, the clamps and the order do not change (`backend/routes/admin/users/index.dart:8-18`):
`status`, `q`, `page`, `pageSize` (20 by default, 100 at most); newest account first, a tie broken by
the id, descending, in byte order (`backend/lib/src/db/postgres_auth_repository.dart:809`).

The items become `AdminClientRow`. The envelope stays `{items, page, pageSize, total}`.

*(Since B22.5, 2026-12-25: the items are `AdminClientListRow`, an `AdminClientRow` and
`phoneAlsoOn`; the query also takes `phone=shared`, under which the accounts come by number, then
in the order above; any other `phone` is `400 invalid_input`.
[admin-clients-shared-number-in-list.md](admin-clients-shared-number-in-list.md) §4.)*

**The server still matches the e-mail in `q`.** The refusal of « @ » (S5) is made by the new console,
as in round 1: the console in production today still sends addresses there, and must keep working
between the two deploys.

### 3.3 `GET /admin/users/{id}`

200 is an `AdminClientRow` with four more keys:

| Key | Type | Meaning |
|---|---|---|
| `bookings` | `{upcoming, past, counts}` | two `AdminBookingSection`, items with `salon`; `counts` is `{completed, cancelled, noShow}` over all the account's bookings |
| `openDisputes` | array of `AdminOpenDispute` | over **all** the client's bookings, oldest first: a disputed booking may be outside the 20 shown |
| `lastSuspension` | `AdminSuspension` or null | §3.1 |
| `recentAppointments` | array of at most 20 | **legacy**, for the console in production. Same order as today (date descending), reduced to the five keys that console draws: `id`, `appointmentDate`, `status`, `totalPrice`, `clientName`. `clientName` is the account's name, as in §3.8, and null when the account has none; today it is the booking's own, which an app booking leaves empty. A later backend PR removes it, once the new console is live |

404 `not_found` for an unknown id. 405 for another verb.

The bookings are those made **with the account**. A booking a salon typed itself has the user id
`manual` and is never here, even when the person is the same (S43). « Cancelled » does not say by
whom: no column holds it (S45 says so on the page, §12 lists it).

The notes, the photo's address and the capture's key leave this answer (§6.7, §11 question 401).

### 3.4 `POST /admin/users/lookup` (new)

Body: `{email}`. The address travels in the body, never in the web address, because the host's request
log keeps every requested address.

| Order | Check | Answer |
|---|---|---|
| 1 | the verb is `POST` | 405 `method_not_allowed` |
| 2 | the body is a JSON object and `email` a string | 400 `invalid_body` |
| 3 | trimmed, `email` has 3 to 254 characters and exactly one « @ » (the rule of `backend/lib/src/admin/admin_provider_account_service.dart:69-75`) | 400 `invalid_input` |
| 4 | an account holds this address, whatever the case | 404 `not_found` |
| 5 | | 200 |

200 is `{id, email, emailVerified, status, createdAt, reviewAccount}`: no name, no phone, no booking.
The match is exact, never a prefix. An address on file but not proven is found too, and
`emailVerified: false` says so.

The call is neither audited nor logged, like every read of the console (decision 352, §11 question
400). The path is static and lives beside `[id]`: a routing test proves that `/admin/users/lookup`
reaches this handler and not the client's page with the id « lookup », in the manner of
`backend/test/admin_gate_routing_test.dart:86-102`.

### 3.5 `POST /admin/users/{id}/ban`

Body: optional, `{reason?}`.

| Order | Check | Answer |
|---|---|---|
| 1 | the verb is `POST` | 405 `method_not_allowed` |
| 2 | no body, an empty body, or a JSON object whose `reason`, if present, is a string or null | 400 `invalid_body`. Today a malformed body is swallowed and the ban goes through without its reason (`backend/routes/admin/users/[id]/ban.dart:10-14`) |
| 3 | `reason`, trimmed, is at most 500 code points; blank counts as absent | 400 `note_too_long` |
| 4 | the account exists | 404 `not_found` |
| 5 | not the stores' review account while its sign-in is open | 403 `demo_account_locked` |

Then:

1. The client's devices are removed first, best effort. A failure gives `devicesRemoved: null` and the
   log line that exists today, `ban_devices_delete_failed`, which carries the error's type only
   (`backend/lib/src/admin/admin_user_service.dart:136-145`).
2. **One transaction:** the status becomes `banned`, every session of the client is deleted, and the
   audit line `user.ban` is written with the reason and `{sessionsEnded, devicesRemoved}`.

**Why the devices go first.** Today they are removed after the commit, and the audit line is a third,
separate write (`:124-160`): a crash between the two leaves a ban with no line. With the line inside
the transaction, the count of devices must be known before it. If the transaction then fails, the
client is not banned and has lost notifications until the app registers its device again; the admin
sees a failure and repeats the action.

**Already banned** → 200 with the present state. Devices and sessions are swept again, which is
harmless and useful; **no second audit line is written and the first reason is kept**, so a repeat
after a lost answer never rewrites the history.

**The review account.** Check 5 applies only while `DEMO_CLIENT_CODE` is set and well formed
(`DemoClientSeam.isActive`, `backend/lib/src/auth/demo_client_seam.dart:62`). A ban then would lock the
stores' reviewers out of the client app. Once the variable is unset the ban is allowed, because the
written way to close this account is « unset the code and deploy, then ban the account »
(`docs/BACKEND.md:601`, T90; `docs/design/client-review-account.md:253-255`). An unconditional refusal
would make the second step impossible.

200 is an `AdminClientRow` with `lastSuspension`.

### 3.6 `POST /admin/users/{id}/unban`

No body is read. 405, then 404 `not_found`, then **one transaction**: the status becomes `active`, any
session a sign-in racing the ban had left is deleted, and the audit line `user.unban` is written with
`{sessionsEnded}`. The person signs in again.

Already active → 200, nothing deleted, no line. Allowed on the review account: that is how one banned
before this round is put back.

200 is an `AdminClientRow` with `lastSuspension`, whose `liftedAt` is now set.

### 3.7 `DELETE /admin/users/{id}/erase`

Body, required: `{confirmEmail, reason, caseRef?, password}`. `reason` is `support_request` or
`test_account`, a closed list. `caseRef` matches `^MWC-[A-Z0-9]{6}$`. An unknown key is ignored.

Today the route reads an optional `reason` and checks nothing but the future bookings
(`backend/routes/admin/users/[id]/erase.dart:21-44`).

| Order | Check | Answer |
|---|---|---|
| 1 | the verb is `DELETE` | 405 `method_not_allowed` |
| 2 | a JSON object; each of the four fields, when present, is a string | 400 `invalid_body` |
| 3 | `confirmEmail`: 3 to 254 characters, one « @ ». `reason` in the list. `caseRef` present and well formed with `support_request`, **absent** with `test_account`. `password`: 1 to 72 characters | 400 `invalid_input`; nothing has been read |
| 4 | the account exists | 404 `not_found` |
| 5 | not the stores' review account | 403 `demo_account_locked` |
| 6 | the address on file equals `confirmEmail`, both trimmed and lower-cased. An account with no address fails here too | 409 `confirmation_mismatch` |
| 7 | with `support_request`, the address on file is proven (§11, question 407) | 409 `email_unverified` |
| 8 | no upcoming booking | 409 `future_bookings` with `bookings` (at most 20 `AdminBooking` with `salon`, soonest first) and `total` |
| 9 | no **open** dispute on any booking of the client | 409 `open_dispute` with `disputes` (every `AdminOpenDispute`, oldest first) |
| 10 | the admin's password | 403 `wrong_password`; 429 `locked_out`; 503 `throttle_unavailable` with `retry-after: 5` |
| 11 | the erasure | 204, no body |

**Why the password is last.** A refusal the admin can do nothing about must not cost one of the five
tries. Checks 4 to 9 reveal nothing new: the same admin reads all of it on the client's page.

**Why 403 and never 401 for a wrong password.** On a 401 the console renews its session and **sends
the request again** (`mobile/lib/services/admin/admin_service.dart:87-95`, through
`RefreshingHttpClient`). A 401 here would count one wrong password twice, and would then look like an
ended session. `POST /admin/auth/password` answers 401 today
(`backend/routes/admin/auth/password.dart:73-89`); this route does not copy it. A 401 on this route
therefore has one meaning: the gate refused, nothing was read.

**The password check** uses the sign-in's own counter, on purpose (decision 393): five failures lock
the sign-in **and** this check for 15 minutes (`backend/lib/src/auth/login_throttle.dart:25-26`,
`:32`). A success clears the counter. When the counter's store does not answer, the check refuses.
An admin disabled since their token was issued reads `wrong_password`, and it counts. An admin id that
names nobody reads `wrong_password` too, and nothing is counted (§5.1). This route's `not_found` means the
client, and only that.

**The review account is refused whatever the seam says** (check 5), unlike a ban: nothing in its
closing needs an erase, and the app's own « Supprimer mon compte » keeps working on it.

**One outcome for the last step.** The identity's deletion and the audit line `user.erase` are one
transaction (§5.1). What this guarantees and what it does not:

- An identity deleted by the console always has its line, and a line always means that the identity is
  gone. Today the line is a separate write made after the cascade
  (`backend/lib/src/admin/admin_user_service.dart:84-101`).
- The whole cascade is **not** one transaction: it calls the file store and Apple. A failure before the
  last step leaves an account that is alive but has already lost its devices, favourites, notifications
  and the identity on its bookings. Confirming again finishes the work: every step can be repeated,
  except the photo files, whose keys are cleared as they are read
  (`backend/lib/src/privacy/user_erasure_service.dart:186-189`).
- Therefore no message about an erase ever says « nothing was changed » after a 5xx or a lost answer (S79,
  S80). `throttle_unavailable` is a 503 and not such a case: it is check 10, before the erasure starts.

**Two confirmations at once** give one 204, one 404 and one line in the log: the second transaction
waits for the first one's lock and then finds no account.

**No `Idempotency-Key`.** A repeat after a success answers 404, which after an unanswered try means
« done » (S82). `docs/BACKEND.md` §3.7 gains that sentence.

**`DELETE /me` keeps every answer it has.** It passes no audit entry. An open dispute does not stop it
(filed for later, decision 394). Only its last step becomes one transaction, run again after a deadlock
(§5.1).

**A race, named:** a booking or a dispute created between checks 8–9 and the last step is not seen by
them. The cascade checks the bookings a second time at its start, so the window for a booking runs from
there. A refusal by that second check is answered as check 8, lists included.

The route's comment that a future booking is one « the admin can resolve »
(`backend/routes/admin/users/[id]/erase.dart:39-40`) is corrected: nobody at MyWeli can cancel a
client's booking. Only the client can; the salon can refuse one it has not confirmed yet
(`backend/lib/src/appointments/pro_appointment_service.dart:48-54`).

### 3.8 `GET /admin/providers/{id}`

The answer gains `bookings: {upcoming, past}`, items with `client` and without `salon`; no `counts`.
The clients' names come from one batched read.

`recentAppointments` stays, as a legacy key, reduced to the five keys of §3.3, with `clientName` filled
from the same source. Today it is the first 20 of the whole list
(`backend/lib/src/admin/admin_provider_service.dart:114-123`), and an app booking stores no name
(`backend/lib/src/appointments/booking_service.dart:314`), so the card shows dashes. The console in
production stops showing them as soon as the backend is deployed.

The rest of the salon's answer does not change.

`docs/DEPLOYMENT.md:1246-1247` says this answer must never be printed unfiltered because it carries
« 20 bookings with clients' names and phone numbers ». The backend PR corrects the sentence: phone
numbers no longer; names still, in `bookings` and in `recentAppointments`. The rule « never
unfiltered » stays.

### 3.9 `POST /admin/disputes`

The body does not change: `{appointmentId, reason}`. The answers 400 `invalid_input` and 404
`not_found` do not change. In one transaction: lock the booking's row, look for an open dispute on it,
insert the dispute, write the audit line `dispute.open`.

**New: 409 `dispute_already_open` with `disputeId`** when an open dispute exists. It is refused rather
than answered with the existing dispute, because that would drop in silence the reason just typed. A
resolved dispute does not block a new one (§11, question 409).

### 3.10 The audit lines

| Action | Target | `reason` | `metadata` | Written |
|---|---|---|---|---|
| `user.ban` | `user`, the id | the free text, or null | `{sessionsEnded, devicesRemoved}`; `devicesRemoved` null when that step failed | in the ban's transaction, only when the status changes |
| `user.unban` | `user`, the id | null | `{sessionsEnded}` | in the reactivation's transaction, only when the status changes |
| `user.erase` | `user`, the id | `support_request` or `test_account` | `{caseRef}`, or `{}` for a test account | in the identity's delete transaction |
| `dispute.open` | `appointment`, the booking's id | the dispute's reason | `{disputeId}` | in the dispute's transaction |

No new action code, so `kAuditActions` needs no new label
(`mobile/lib/screens/admin/widgets/audit_actions.dart:27-29`). Lines written before this round keep
their shape: an old `user.erase` line may hold free text or nothing in `reason`, and « Journal » shows
such a line as it does today, without S86.

### 3.11 `docs/api/openapi.yaml`

Changed operations:

- **`/admin/users`** (`:5109-5137`): items become `AdminClientRow` in place of `User`.
- **`/admin/users/{id}`** (`:5139-5151`): 200 gets the schema `AdminClientDetail`; the summary no longer
  says « recent bookings » only; `recentAppointments` is marked `deprecated`.
- **`/admin/users/{id}/erase`** (`:5153-5185`): the request body `AdminClientEraseRequest`, required;
  `400` (`invalid_body`, `invalid_input`); `403` with the three meanings `forbidden`,
  `demo_account_locked`, `wrong_password`; `409` with the schema `AdminClientEraseConflict` and its four
  codes; `429` `locked_out`; `503` `throttle_unavailable` with `retry-after`. The sentence « Cancel those
  first » becomes « only the client can cancel them; the salon can refuse one it has not confirmed ». The description says what is one
  transaction and what is not.
- **`/admin/users/{id}/ban`** (`:5306-5326`): `reason` gains `maxLength: 500` and `nullable`; `400`
  (`invalid_body`, `note_too_long`); `403` names `demo_account_locked`; 200 gets the schema
  `AdminClientStatus`; the description says that a repeat writes nothing.
- **`/admin/users/{id}/unban`** (`:5328-5340`): 200 gets the schema `AdminClientStatus`.
- **`/admin/providers/{id}`** (`:4792-4804`): 200 is described as the salon's document with `bookings`
  (`AdminSalonBookings`) and the deprecated `recentAppointments`.
- **`/admin/disputes`**, `post` (`:5367-5386`): `409` with `AdminDisputeConflict`.

New operation: **`/admin/users/lookup`**, `post`, on the model of `/admin/provider-accounts/lookup`
(`:5259-5304`), with 200, 400, 401, 403, 404.

New schemas: `AdminClientRow`, `AdminClientDetail`, `AdminClientStatus`, `AdminClientLookupRequest`,
`AdminClientLookup`, `AdminClientEraseRequest`, `AdminClientEraseConflict`, `AdminBooking`,
`AdminBookingSection`, `AdminBookingSalon`, `AdminBookingClient`, `AdminBookingDispute`,
`AdminClientBookings`, `AdminSalonBookings`, `AdminSuspension`, `AdminOpenDispute`,
`AdminRecentAppointment`, `AdminDisputeConflict`. Every property the server always sends is `required`,
with `nullable` where null is an answer. The test's checker refuses a key the schema does not declare
(`backend/test/contract/openapi_shape.dart:11-16`), which is what keeps the notes and the phone numbers
out.

Then `npm run gen:api` in `web/`: `web/lib/api/schema.ts` changes, no page does.

### 3.12 Console newer or older than the server

The backend is deployed first (§9). « Console newer than the server » therefore happens only after a
backend rollback, or against a local server.

| What | New console × old server | Old console × new server |
|---|---|---|
| The list | `signInMethods` and `reviewAccount` are absent: no mark is drawn, nothing is invented | the new keys are ignored; `avatarUrl` was not drawn |
| The client's page | `bookings` absent: S42 in the card; no counts, no suspension line | draws `recentAppointments` as before |
| « Trouver par e-mail » | the old server takes « lookup » for a client's id, and that page's route answers 405 `method_not_allowed` to a `POST` (`backend/routes/admin/users/[id]/index.dart:7-11`): S24 | never called |
| Ban, reactivate | works by the old rules; the ban's dialog says S94, with no number; `lastSuspension` is absent from the answer, the page is read again | works. The refusal on the review account reads « Une erreur est survenue. »: that console has no word for `demo_account_locked` (`mobile/lib/services/admin/admin_service.dart:648-697`) |
| Erase | **« Effacer » is disabled (S62) unless the page's answer carried `bookings`** | that console has no erase button |
| A second open dispute | created, as today | 409, read as « Une erreur est survenue. » |
| The salon's page | `bookings` absent: S42 in the card | draws `recentAppointments`, now with the names |

**Why « Effacer » must be disabled against an old server:** the old route ignores the fields it does
not know. It would erase with no typed address, no dispute check and no password. `bookings` is the
mark because the same backend PR adds both.

A window remains: the page is read, the server is rolled back, then the button is pressed. §9 gives
the rule that keeps it closed in practice, and §12 names it.

## 4. Data model

**No table, no column, no index, no migration.**

| What is needed | Read from | Index used |
|---|---|---|
| the row, `signInMethods` | `users` (`google_sub`, `apple_sub`, `email_verified`, `phone_verified`, `status`, `created_at`) | primary key |
| the exact address | `users`, on `lower(email)` | `users_email_lower_key` (`backend/lib/src/db/migrations.dart:526-527`), unique |
| a client's bookings and counts | `appointments`, on `user_id` | `appointments_user_idx` (`:87`) |
| a salon's bookings | `appointments`, on `provider_id` | the salon and date index (`:88-89`) |
| disputes of the bookings shown | `disputes`, on `appointment_id` | `disputes_appointment_idx` (`:381`) |
| a client's open disputes | `disputes` joined to `appointments` on the client | `appointments_user_idx`, then `disputes_appointment_idx` |
| the suspension | `audit_log` (`:309-318`), on `target_type`, `target_id`, `action` | none: see below |
| the password | `admins.password_hash` | primary key |

**The audit log has no index on the target** (its two are on the date and on the actor, `:319-320`).
Reading the suspension is a scan of the table, once per opening of a client's page. The table grows by
one line per admin action, so it is small. An index on `(target_type, target_id, created_at)` is added
when the read passes 50 ms or the table 100 000 lines, whichever comes first. Adding it today would be
a migration for a need nobody has measured. **The table's present size was not read for this spec.**

**Why no column for the suspension.** `users` holds a status and nothing else. The date, the reason and
the lifting are already in the audit log for every ban made through the console, and a copy in `users`
would be a second truth. Consequence: an account banned directly in the database has a status and no
line, and the page says « Date et motif non disponibles. » (S33).

**Why no unique index for « one open dispute per booking ».** A partial unique index would be the
stronger guard, but creating it fails if production already holds a booking with two open disputes,
which today's server allows (`backend/lib/src/admin/dispute_service.dart:24-52`) and which was not
read. The lock on the booking's row gives the same rule for every dispute opened from now on.

**What an erase leaves**, so that nobody looks for it later:

| Table | After the erase |
|---|---|
| `users`, `client` sessions, codes | gone |
| devices, notifications and their preferences, favourites, kept answers, reports filed | gone |
| `appointments` | the rows stay under the old opaque id, without name, phone, notes or capture key. For the review account only, the id becomes the tombstone |
| `reviews` | the rows stay, without their author |
| a salon's client card | stays, unlinked and without identity |
| `disputes` | the rows stay whole: reason, resolution, dates |
| `audit_log` | every line stays, the ban's free text included |

## 5. Architecture & patterns

No new pattern on either side. The backend keeps routes → services → repositories, with two stores
behind each interface. The console keeps one `ChangeNotifier` per page, sealed outcomes for a write
whose answer can be lost, and typed models.

### 5.1 Backend

**`AuthRepository`** (`backend/lib/src/auth/auth_repository.dart`; both stores):

- `AuthUser` gains `googleLinked` and `appleLinked`, in memory only, **not** in `toJson`. The Postgres
  store fills them from the two sub columns in `_userFrom`
  (`backend/lib/src/db/postgres_auth_repository.dart:717-728`), which reads whole rows. The in-memory
  store fills them at the two places where it links a sub: a new account made with a social key
  (`auth_repository.dart:604`, through `_addUser`, `:988-994`), and an existing account that receives one
  (`:620`). Its test helper that rebuilds an `AuthUser` (`:664-691`) must carry them over.
- `userByEmail(String email)`: exact, case-insensitive; null when nobody holds it.
- `usersByIds(List<String> ids)`: one read, `WHERE id = ANY(@ids)`; an empty list asks nothing.
- `setStatus(id, status, {AuditEntry Function(int sessionsEnded)? audit})`. The entry is a function
  because the count exists only inside the transaction. It is called, and its line inserted, **only
  when the previous status differs from the new one**. The transaction, its lock and its repeated
  session delete stay as they are (`postgres_auth_repository.dart:741-769`). `retriedTransaction` runs
  the whole function again after a deadlock (`backend/lib/src/db/transaction_retry.dart:18`); the
  insert is inside it, so a run that was rolled back leaves no line.
- **One change of rule:** a repeated ban must sweep again. Today's condition already deletes the
  sessions when the status is or was `banned`, so the sweep needs no new code; only the line is
  conditional.
- `deleteUser(id, {AuditEntry? audit})`. In Postgres, one `runTx` inside `retriedTransaction`: read the row
  `FOR UPDATE`, delete the two kinds of codes, delete the user, insert the audit line. No row → false,
  no line. Today these are a read and three separate statements
  (`backend/lib/src/db/postgres_auth_repository.dart:632-652`), which hold no lock between them.
  **The retry is part of the change, not a precaution.** A code sign-in locks the code's row, then the
  account (`:182-196`, `:214-221`); this locks the account, then the codes. Postgres aborts one of the two,
  and without the retry an erase, the person's own `DELETE /me` included, could answer 500 after the cascade
  has stripped the account. The whole function runs again, the read of the row and the audit insert
  included: it sees an address changed meanwhile, and a run that was rolled back leaves no line. It also covers a
  session renewed at that moment, whose new row needs the account while the erase waits on its old one
  (the deadlock `setStatus` avoids, `:747-750`).

The insert is `PostgresAuditLogRepository.insert(tx, entry)`, which exists for this purpose
(`backend/lib/src/db/postgres_audit_log_repository.dart:25-42`) and is used the same way by a payment
(`backend/lib/src/db/postgres_salon_subscription_repository.dart:111-132`).

**The in-memory store must write to the same log.** `InMemoryAuthRepository` takes an optional
`InMemoryAuditLogRepository`; `dependencies.dart` passes the shared one, as it does for subscriptions
(`backend/lib/src/dependencies.dart:838-844`). The line is written with `appendNow`, with no `await`
between it and the change, and **before** the change, so that a failing log leaves the data as it was.
A call that carries an audit entry while no log was given throws: a test that forgot the wiring must
fail, not lose the line. `InMemoryDisputesRepository` takes the same log and the bookings' store.

**`AppointmentRepository`** (`backend/lib/src/appointments/appointment_repository.dart`; both stores)
gains two reads, scoped by exactly one of a client or a salon:

- `adminBookings(scope, {required AdminBookingSlice slice, required DateTime now, int limit = 20})`
  with `slice` `upcoming`, `past` or `all`. `all` is the legacy list: date descending, the order of
  `recentAppointments` today.
- `adminBookingTotals(scope, {required DateTime now})`: one grouped read that gives the two totals and
  the three counts.

The existing `countsByStatus()` (`:78`) covers the whole platform and is left alone; the new name
avoids a confusion between the two. `COLLATE "C"` in Postgres and `compareTo` in Dart give the same
order of ids. Both reads return a small typed row, never the 27-key map.

**`DisputesRepository`** (both stores):

- `openIfNone({appointmentId, openedBy, reason, AuditEntry Function(String disputeId) audit})` →
  `opened(row)`, `alreadyOpen(id)` or `appointmentMissing`. In Postgres: one transaction,
  `SELECT … FROM appointments WHERE id = @a FOR NO KEY UPDATE`, look for an open dispute, insert, audit.
  The lock makes two simultaneous requests queue. The third outcome is the booking purged in between.
  It replaces `create`, which has no other caller in `lib/` once the service uses it.
- `forAppointments(List<String> ids)`: the disputes of the bookings shown, one read.
- `openForUser(String userId)`: the open disputes with their booking's date and salon id, oldest first.

**`AuditLogRepository`** gains one read on both stores, `lastSuspension(String userId)`: the latest
`user.ban` line and the first `user.unban` after it. The interface keeps having no update and no delete.

**`AdminAuthRepository`** gains `verifyPassword({required String adminId, required String password})` →
`{ok, error}` with `wrong_password`, `locked_out` or `throttle_unavailable`, on both stores. It follows
`changePassword` step by step (`backend/lib/src/admin/admin_auth_repository.dart:215-245`,
`backend/lib/src/db/postgres_admin_auth_repository.dart:127-189`): the lock is read first, a failure is
counted, a failure to count refuses. It differs in three ways: it changes nothing, it ends no session,
and it checks that the admin is active on both stores (the in-memory `changePassword` does not).
Two cases have the same answer as a wrong password, on both stores. **An unknown admin id** answers
`wrong_password` and counts nothing: the count is kept under the admin's address, and there is none.
**A disabled admin** answers `wrong_password`, and the try is counted, whatever was typed. Neither ever
answers `not_found`, which `changePassword` does for the first
(`backend/lib/src/admin/admin_auth_repository.dart:220-221`): on the erase that word means the client, and
the console would say that the account is gone.

**`UserErasureService.eraseUser(id, {AuditEntry? audit})`** passes the entry to `deleteUser` and does
nothing else with it. Its order of steps, and its own check of future bookings, stay.

**`AdminUserService`** (`backend/lib/src/admin/admin_user_service.dart`) owns the rules of §3.2 to §3.7.
It gains the providers, disputes and admin-auth repositories, and one boolean that says whether the
review account's sign-in is open, injected from `DemoClientSeam.isActive`. `AdminProviderService` gains
the auth and disputes repositories. One new file, `backend/lib/src/admin/admin_booking_views.dart`,
builds `AdminBooking`, the sections, the dispute mark and the legacy five keys, so that the two pages
and the erase's 409 cannot differ. `DisputeService.open` calls `openIfNone`.

**Routes.** New: `backend/routes/admin/users/lookup.dart`. Changed: `users/index.dart`, `[id]/index.dart`,
`[id]/ban.dart`, `[id]/unban.dart`, `[id]/erase.dart`, `disputes/index.dart`. The generic
`resultResponse` turns a code it does not know into a 400 (`backend/lib/src/responses.dart:60-86`), so
the client routes get their own mapper, `adminClientResponse`, which also carries the blocking lists;
the disputes route maps its one 409 itself. The mapper has no default: a code it does not know is a
500 in tests and in production, never a wrong 400.

**The review account's locks.** `backend/lib/src/auth/demo_client_seam.dart` says in its header « exactly
two capabilities subtracted », and `backend/test/demo/demo_locks_inventory_test.dart:81-95`, `:140-176`
reads that header, the lock sites and their number. This round adds two refusals, both on the admin's
side: being banned while the sign-in is open, and being erased by an admin. In the same PR: the header
(the count and the two routes with their service methods), `clientLocks` in the test, its list of files
that recognise the account, T90 (§6), and `docs/design/client-review-account.md` §6 and its closing
procedure. The stores' review notes describe what a **reviewer** can do; neither refusal changes that,
so they stay as they are.

**Documents in the backend PR:** `docs/api/openapi.yaml`, `docs/BACKEND.md` §3.7 and §7,
`docs/DEPLOYMENT.md` (`:1246-1247`, and the client procedure of §10 once approved),
`docs/design/client-review-account.md`,
`docs/design/account-deletion-erasure.md` (the admin path's guards, and the last step as one
transaction), `docs/design/admin-console.md` (one open dispute per booking).

### 5.2 Console

**Models**, new `mobile/lib/models/admin_client.dart`: `AdminClient`, `AdminClientDetail`,
`AdminBooking`, `AdminBookingSection`, `AdminBookingSalon`, `AdminBookingClient`, `AdminBookingDispute`,
`AdminBookingCounts`, `AdminSuspension`, `AdminOpenDispute`, `AdminClientLookup`, `ClientId` and the enum
`EraseReason`. They read leniently, as round 2's do: an unknown key is ignored, an unknown status draws
« — », an unreadable booking is dropped without taking the page with it. A missing `bookings` stays
null; it never becomes two empty sections, because null is what draws S42 and disables « Effacer ».

**`AdminService`** (`mobile/lib/services/admin/admin_service.dart`): `clients`, `clientDetail`,
`findClient`, `banClient`, `unbanClient`, `eraseClient`, and a typed `openDispute`. They replace `users`,
`userDetail`, `banUser` and `unbanUser` (`:312-330`), which put the raw id in the path. What each needs:

- `ClientId` is a type of its own, like `SalonId`, and goes through one path-segment encoder (`:463`), so
  a salon's id cannot be passed where a client's is expected.
- The three writes and `openDispute` follow `markSubscriptionPaid` (`:238-280`): a local flag, set just
  before the request leaves and unset when an answer arrives, decides « no answer ». The code alone cannot, because
  a request that got nothing back while the session ended comes out as a 401 (`:87-95`).
- Doubt is told by exclusion, as for a payment (`:29-46`): each write has its own list of known refusals
  (§3.5, §3.6, §3.7, §3.9), and every other failure, a 5xx or an unreadable answer included, is « no
  answer ». For the erase, `locked_out` and `throttle_unavailable` are on the list.
- **What no route handled is not doubt.** Two rules, for the four writes. (1) No answer while the flag is
  **not set at the end** reads « Pas de connexion. Réessayez. » (S84), and nothing is read again. « Never
  set » would be the wrong test: in the case that matters, the first attempt did leave and the gate's 401
  unset the flag, then the renewal of the session got no answer
  (`mobile/lib/services/api/refreshing_http_client.dart:83-102`). An attempt sent after a renewal sets the
  flag again. (2) `session_unavailable` is on the list of known codes of each write: the console makes that
  500 itself (`:97-101`), after a 401 and with nothing sent since. It reads « Une erreur est survenue.
  Réessayez. » (S84), and nothing is read again.
- `eraseClient` needs a `DELETE` with a body, which the service does not have today; one private helper is
  added.
- `AdminResponse` (`mobile/lib/services/admin/admin_response.dart:14-42`) gains an optional `details` map:
  the raw body of a refusal, from which `bookings`, `total`, `disputes` and `disputeId` are read.
- Refusals are worded by a new `clientSentenceFor(code)`. The shared one would say « La note dépasse 500
  caractères. » for a ban's reason (`mobile/lib/services/admin/admin_service.dart:683`), and has no word for the new codes.
- **A 401 is never read as a wrong password.** Only 403 with `wrong_password` is.

**The time limits.** `mobile/lib/core/net/network_limits.dart:72-78` lists the requests that read without
being a `GET`, and its only lookup is `/provider-accounts/lookup`. `/admin/users/lookup` joins it.
Without that, a search with no answer would wait 30 seconds and then say « C’est peut-être
enregistré », which is false for a search. The erase keeps the 30 seconds of a save.

**Stores.** Both are app-wide, made in `mobile/lib/main_admin.dart:122` and `:129`, and both now receive
`auth:`. Both move from `notYet` to `emptied` in
`mobile/test/infra/admin_session_end_guard_test.dart:56-76`.

| Store | Holds | Never holds |
|---|---|---|
| `AdminUsersProvider`, rebuilt on `AdminProvidersProvider` | the tab, the query, the page, the rows, the total, `hasAnswer`, `error`, `refreshError` | a row action |
| `AdminUserDetailProvider`, rebuilt on `AdminProviderDetailProvider` | the id shown, its detail, `errorCode`, `acting` (`ban`, `unban`, `erase` or null), the ids whose erase is in flight, `lateErase` (`{id, result}`) | the password, the typed address, the case number |

Three counters, each with one job, as in the stores they copy
(`mobile/lib/providers/admin/admin_providers_provider.dart:155-163`,
`admin_provider_detail_provider.dart:240-301`):

- `_seq` (list) and `_readSeq` (page): a later read makes an earlier answer nothing.
- `_actSeq`: a later action, or a change of client, makes an earlier action's answer unable to touch the
  page. Today an answer for client A can be written over client B
  (`mobile/lib/providers/admin/admin_user_detail_provider.dart:8-81`).
- `_epoch`: the session. An answer from a past session writes nothing, except `lateErase`.

Every action takes the id it is for. The list, on a page past the end, asks for the last page. The list's
search field that holds « @ » sends no request at all (`holdsAddress`, S5). `eraseBlock` answers why
« Effacer » is disabled, as an enum, in the order of §2.10: detail not loaded, review account, server too old,
no address on file, erase in flight, another action in flight. Upcoming bookings do **not** disable it: the
page may be stale, and the server decides.

After any write with no answer, the page's detail is read again **once**, unless the page was left: the store
may then hold another client, so nothing is read and the outcome is « unanswered ». No write is ever sent
again by itself.

`AdminDisputesProvider.open` returns a typed outcome in place of a boolean.

**Outcomes**, new `mobile/lib/providers/admin/admin_client_outcome.dart`, sealed, on the model of
`admin_payment_outcome.dart`. Each says whether it closes its dialog and how to word it when the page was
left.

| Type | Outcomes |
|---|---|
| `ClientStatusOutcome` | `StatusChanged` · `StatusFoundChanged` (no answer, the new read shows it) · `StatusNotSeen` (no answer, the new read shows the old state: S59's third sentence) · `StatusUnanswered` (no answer, no new read) · `StatusRefused(code, message)` · `StatusClientGone` · `StatusSessionEnded` |
| `ClientEraseOutcome` | `EraseDone` · `EraseFoundGone` (404, or no answer and then 404) · `EraseRefused(field, message)` with the field `email`, `caseRef`, `password` or `dialog` · `EraseBlockedByBookings(items, total)` · `EraseBlockedByDisputes(items)` · `EraseNotSeen` (no answer, the account is still there) · `EraseUnanswered` · `EraseSessionEnded` |
| `DisputeOpenOutcome` | `DisputeOpened(id)` · `DisputeAlreadyOpen(id)` · `DisputeFoundOpen(id)` (no answer, the new read shows an open one: S98) · `DisputeNotSeen` (no answer, the booking was read again and has no open dispute: S98's second sentence) · `DisputeRefused(message)` · `DisputeUnanswered` (no answer, and either no new read, or on a salon's page a booking no longer among the rows sent back: S60; §2.12) · `DisputeSessionEnded` |

No outcome has a field that could hold the password, and none overrides `toString` with its content.

**The password** lives in the dialog's text controller and in one argument of one call. It is emptied
after every answer that keeps the dialog open, and when the dialog closes. The field offers no « show »
button, gives no autofill hint, and is not kept in any restored state.

**Widgets reused:** `AdminStackedTable`, `AdminPager`, `AdminSearchField`, `AdminCopyButton`,
`AdminEmailText`, `AdminOwnerPhoneRow`, `AdminOwnerMark`, `AdminDetailCard`,
`AdminActionBar`, `AdminBarNote`, `AdminNoteFooter`, `StatusChip`, `EmptyState`, `RevealWhenShown`,
`InlineFeedback`, `TextFit`, and `AppTextField` with `obscureText`.

**New or changed:**

- the client's contact cell, with its own spoken sentence (S13), since round 1's cell says
  « Propriétaire »;
- `AdminBookingsCard` (`mobile/lib/screens/admin/widgets/admin_detail_widgets.dart:132-274`), rewritten for
  typed bookings: two sections, and one « who » cell that holds a salon link or a client link. The version
  that reads raw maps has no caller left and is deleted;
- `AdminProfileCard` (same file, `:64-128`): a row's value may be a widget (§2.17);
- `DisabledKeepsFocus`, today private to the Salons list (`mobile/lib/screens/admin/admin_providers_screen.dart:643`),
  moved to a file both lists use;
- `FormDialog` with `autofocusCancel`, passed by the reactivation alone, and `AppButton` with `isDestructive`,
  passed by « Effacer le compte » (§2.17). Both are false by default, and every other caller, in the three
  apps, draws the same pixels;
- the client lookup dialog, `ClientStatusDialog` and the dispute dialog;
- `AccountEraseDialog`. Its shell (typed address, reason, case number, password, list of what blocks)
  takes its reasons, its prefix and its texts as arguments, so that B0.25 can reuse it for a Pro account.
  It is reusable by construction and is **not** wired to a Pro account in this round.

Every dialog that takes input is a `FormDialog`: it stays open on a failure. `showReasonDialog` closes as
soon as it is confirmed and is no longer used for a client, nor to open a dispute.

**Navigation.** `/admin/users/:id` keeps its address (`mobile/lib/core/router/admin_router.dart:80-84`).
The screen gains `didUpdateWidget`, because the router can put another id under the same screen. Client
to salon, salon to client, booking to dispute and « Journal » to client all use `openPageOrGoBack`
(`:131-135`); on the way back the page reads again. A client's page draws the store's detail only when its id
is the page's own, as today (`mobile/lib/screens/admin/admin_user_detail_screen.dart:105`), and its skeleton
otherwise (§2.1). After an erase: `goBackToPage('/admin/users')` if the
list is underneath, else `context.go('/admin/users')`; the list reads again and the bar (S81) is shown
there. The erased client's page is never left on screen.

**Dates.** A booking uses `toSalonTime(date, tz: salon.timezone)`
(`mobile/lib/core/utils/salon_time.dart:67`), date and hour; on the salon's page, that salon's zone; when
the salon is gone, the default zone. The sign-up and suspension dates use `toSalonTime` with no zone.
`.toLocal()` is never used: the owner may be in another country.

**Source guards that apply** and must stay green or be moved on purpose: the design-system pin (no
`AlertDialog`, `SimpleDialog` or bare `showDialog` outside the components), the session-end guard, the
route-literals test, the audit-labels scan, and a new pin of this round: nothing under
`mobile/lib/screens/admin` or `mobile/lib/providers/admin` calls the raw `_get`-shaped client methods that
this round removes, and no store under `mobile/lib/providers/admin` declares a field whose name contains
`password`, `AdminAuthProvider` apart.

## 6. Security & privacy

### 6.1 The threat model (`docs/BACKEND.md` §7), changed in the backend PR

**T17, admin surface** (`docs/BACKEND.md:524`). Four additions: a ban, a reactivation, an erase and the
opening of a dispute are each **one write with their audit line**; the client support views give ids,
names, contacts, dates, statuses and totals, **never** the notes, a booking's phone number, the capture's
key, the deposit's coordinates or the avatar; the salon's support view now names the client of each
booking, by id and name only; `POST /admin/users/lookup` joins the reads that are not audited.

**T16, deposit capture** (`:525`). One addition: an erase asked by an admin is refused while a dispute is
open on any booking of the client, because the erase destroys the capture. The client's own deletion is
not refused (decision 394; question 412). A resolved dispute's capture goes with the erase.

**T59, erasure of a client account** (`:559`). Three sentences are replaced. The audit line is no longer
written « after the cascade » but in the transaction that deletes the identity. Its reason is no longer
the admin's free text but one of two codes; free text remains in lines written before. « The admin can
resolve it » disappears: nobody at MyWeli can cancel a booking.

**T90, the review account** (`:601`). « Two capabilities subtracted » gains two more, both on the admin's
side: it cannot be banned while its code is set, and it cannot be erased by an admin. The closing order,
« unset the code and deploy, then ban », still works, and is why the ban's refusal follows the variable. The
console keeps « Bannir » disabled on this account in every case (S61), so the closing ban is made from the
terminal, with the `adm` command of `docs/DEPLOYMENT.md` §10.2 step 2.

**T91, new row** (the highest today is T90):

> **Client lookup and guarded erase** (`POST /admin/users/lookup` · `DELETE /admin/users/{id}/erase`
> `{confirmEmail, reason, caseRef?, password}`; decisions 388–394) — **S/T/E/I/D.** A forged request gets
> someone's account erased; a stolen admin session erases accounts; a wrong page erases the wrong person;
> an erase during a dispute destroys the proof; the password check becomes a way to guess the password, or
> to lock the admin out; the lookup reveals who has an account. — **The person is proven out of band** by
> the written procedure: a one-time code sent only to the address on file, answered from it. The server
> does not see that proof; it refuses a support request on an address nobody proved
> (`email_unverified`). **A stolen access token is not enough:** the admin's password is asked each time,
> under the sign-in's own counter and key, so it gives no extra guesses; five failures lock both for 15
> minutes; a counter that does not answer refuses. **The wrong person:** the full address is typed, never
> prefilled, and compared with the one on file. **The proof:** refused while a dispute is open. The
> password is checked last, and answers 403, never 401. The identity and its audit line are deleted and
> written in one transaction; the line holds an opaque id, a closed code and a case number. The lookup
> takes one exact address, in the body, and answers no name and no phone. — **Residual:** someone who
> holds both a live session and the password can do everything here (no second factor, decision 352);
> anyone holding a live admin token can lock the admin out for 15 minutes, as at the sign-in; the cascade
> as a whole is not one transaction (T59); a booking or a dispute created in the seconds of an erase is
> not seen.

### 6.2 Who can do what

Authorization does not change: the admin role, at the gate, for every path. There is one admin and one
role, so there is no finer right to check. Ownership does not apply: this surface is the one that crosses
tenants on purpose (T17). An admin's token lives 15 minutes; a disabled admin's token works until it ends,
but not for an erase, since the password check refuses a disabled admin.

**What a ban does and when.** The status, the sessions and the line are written together. An access token
already issued to the client keeps working until it expires, up to 15 minutes
(`backend/lib/src/admin/admin_user_service.dart:127-129`). S52 is true within that delay (§12).

### 6.3 The password

- It is compared on the server with bcrypt, and is never stored, logged, audited, echoed or put in an
  error.
- Its limit is 72 characters, as on the password change (`backend/routes/admin/auth/password.dart:46-50`):
  bcrypt reads no further than 72 bytes. The sign-in route has no such limit. An admin whose first
  password, set by the environment, were longer could sign in and would be refused here with
  `invalid_input`. The way out is to change the password in the console, which enforces the limit.
- One press of « Effacer définitivement » is one request and at most one counted failure. A test holds
  this from end to end, because a 401 would break it in silence.
- Failures here and at the sign-in add up. After four failures at the sign-in, one here locks both. S71
  says so on the field.

### 6.4 What the audit log keeps, and for how long

`audit_log` is only ever added to (`backend/lib/src/admin/audit_log_repository.dart:11-14`) and has no
retention for its lines. The salon purge alone clears old free text, and only on a salon's lines (T84). So:

- **A ban's reason stays, with no fixed duration, and survives the erasure of the person.** It is free
  text about someone. This round limits it to 500 characters, makes it optional, and warns under the field
  to write no name, address or number (S54). It does not clean the old lines. §12 lists this.
- **An erase's line** holds the old opaque id, a closed code and the case number. Nothing in the product
  links them to a person. **Outside it, two things do:** the case number is in the subject of every message,
  so the support mailbox's thread carries it beside the person's address, and the owner's case record holds it
  beside the account id. As long as either is kept, the number leads back to the person, and through the id to
  the bookings and the dispute left under it. How long they are kept is not decided (§12).
- **A dispute's lines and row** stay, with their free-text reason.

`/suppression-compte` says that the captures are deleted (`web/app/suppression-compte/page.tsx:134`) and
does not say that a dispute's record stays. This round does not edit that page: question 411 asks for the
sentence, in its own small web PR, live before the console's deploy (§9 step 6).

### 6.5 What an erase does to a resolved dispute

The capture's key is cleared on the booking and its file is deleted, best effort: **the proof is gone.** The
dispute's row and its two « Journal » lines stay. The booking stays under the old opaque id, without name,
phone or notes. Someone who opens the dispute afterwards reads its reason and its resolution, and finds no
capture and no client. That is the intended state.

### 6.6 What reaches the logs

- The host's request log keeps each requested address for 30 days, as the privacy policy says
  (`web/app/politique-confidentialite/page.tsx:93-99`). The lookup and the erase put nothing personal in
  the address: an opaque id at most.
- **The list's search still does**: a name or a number typed there is in `?q=`. The new console no longer
  sends an address there. Names and numbers stay accepted for this round (§11 question 410).
- The server's own logs hold no address, no name, no reason, no case number and no password. The only line
  this round can write is the existing `ban_devices_delete_failed type=…`.
- An error in the password check must not carry its argument: the unhandled-error log writes the error's
  type only (`docs/BACKEND.md` §3.6).

### 6.7 What leaves the answers

| Answer | Leaves | Comes in |
|---|---|---|
| list of clients | `avatarUrl` | `signInMethods`, `reviewAccount` |
| client's page | `avatarUrl`; on each booking, the notes, the phone, the capture's key, the deposit's coordinates, the services | the salon's name, the counts, the open disputes, the suspension with its reason |
| salon's page | on each booking, the same | the client's id and name |

The salon's page gives more than before in one respect: it names the client of an app booking, where it
showed a dash. That is the owner's decision 390. It names; it does not give a contact.

### 6.8 The three counts

« Terminés », « Annulés », « Absences » are three numbers on one page. There is no rate, no colour, no
threshold, no sort, no alert, and no salon ever receives them. The policy promises « aucun profilage, aucun
score, aucune décision automatisée » (`web/app/politique-confidentialite/page.tsx:64-67`), and this keeps to
it: a person reads the numbers and decides.

### 6.9 In the browser

Clients' contacts are now in two stores of the console. Both are emptied at the session's end, including
when it ends by itself; today they are not. `lateErase`, the only thing that survives a session, holds an
id and a result. The contacts are for account matters only: no marketing (decision 353 for owners; question
400 for clients).

## 7. Performance

Budget: a read answers in less than 200 ms at the 95th percentile (`docs/BACKEND.md` §4).

| Request | Queries today | Queries after | Bound |
|---|---|---|---|
| `GET /admin/users` | 2 | 2 | 100 rows |
| `GET /admin/users/{id}` | 2; the second reads **every** booking of the client and keeps 20 in Dart | 9 at most | 20 rows for each of the three lists |
| `POST /admin/users/lookup` | — | 1 | 1 row, by a unique index |
| `GET /admin/providers/{id}` | its own, and every booking of the salon | its own, and 6 at most | 20 rows for each list |
| `POST …/ban`, `…/unban` | 1 transaction, then the devices, then the audit line, each separate | the devices, 1 transaction (the line inside it), 1 for the suspension | — |
| `POST /admin/disputes` | 3 | 1 transaction of 4 statements | — |

The nine of the client's page: the account; the upcoming 20; the past 20; the legacy 20; the totals and
counts; the disputes of the bookings shown; the open disputes; the salons of all of them, by ids; the
suspension. None depends on the number of rows shown: there is **no query per booking**. The ones that do
not need another's answer run together (`Future.wait`). A test counts the queries, or the calls to a
counting store, with 1 booking and with 20, and asserts the same number.

The gain is on large accounts: a salon with thousands of bookings has them all read today, on every
opening of its page, to show 20.

**The totals** are one read over the bookings of one client or one salon, through the index. It touches as
many index entries as there are bookings; no row of them is sent.

**The suspension** scans `audit_log` (§4), once per page opened, never on the list.

**The erase.** One bcrypt comparison, the cost of one sign-in (not measured). Then the cascade: each call to the file store is bounded at 5 seconds
(`backend/lib/src/privacy/user_erasure_service.dart:22`), so an account with many files and a sick store can
pass the 30 seconds the console waits (`mobile/lib/core/net/network_limits.dart:24`). S79 says that the
erase may still be running, and a second confirmation is harmless. This breaks no rule of `docs/BACKEND.md`
§4.1 that `DELETE /me` does not already live with: it is the same cascade.

**Console.** Opening a client's page is one request. The dialogs make none when they open. A write is one
request; a write with no answer adds one read. No polling, nothing read per row.

**Not measured:** no timing was taken in production for this spec. The number of clients, of bookings and of
audit lines was not read either.

## 8. Testing plan

Full suites are never run at the same time as one another. Goldens are authored on Linux
(`goldens.yml`), never on a Mac. Test data uses `client@example.test` and numbers reserved for fiction.

### 8.1 Backend, unit

`AdminUserService` (`backend/test/admin_user_test.dart`, with the erase's service tests of today rewritten:
free text is no longer accepted):

- `signInMethods`: each method alone, all four in their fixed order, none; an address on file but not
  proven does not count; a number not proven does not count.
- The list and the page never carry `avatarUrl`, `googleSub`, `appleSub`, `google_sub`, `apple_sub`.
- Sections: a booking one second before `now` is past; one exactly at `now` is **past**; one second after
  is upcoming; a cancelled booking dated tomorrow is past; a `noShow` and a `completed` dated tomorrow are
  past; two bookings at the same instant are ordered by id; 25 upcoming give 20 items and `total` 25; the
  sum of the totals is the number of bookings.
- The counts cover all bookings, not the 20.
- The dispute mark: none; open; resolved; one resolved and one open → the open one; two open → the oldest;
  two resolved → the last created.
- `openDisputes` holds a dispute whose booking is outside the 20; it is ordered oldest first.
- `salon` null when the salon is gone; `client` for each of the three kinds, the tombstone included.
- `recentAppointments` has exactly five keys and today's order; `clientName` is the account's name on both pages,
  null when it has none, and the typed name for a walk-in on the salon's.
- The suspension: no line; a ban; a ban lifted; two bans, the second open → the second, `liftedAt` null; a
  ban with no reason; another client's lines never leak in; a salon's line with the same id is ignored
  (`target_type`).

**Ban and reactivate:** the reason trimmed; blank → null; 500 code points kept, 501 refused; an emoji counts
for one code point. Already banned → no second line, first reason kept, sessions and devices swept.
Already active → nothing. A device store that throws → banned all the same, `devicesRemoved` null. The review
account: refused while the code is set; **allowed when it is unset**; reactivated in both cases.

**The erase:** each of the eleven rows of §3.7 alone, asserting its answer, that the account, its devices and
its favourites are untouched, that no audit line exists, **and the failure counter's value**: 0 for rows 1 to
9, 1 for a wrong password.

**`verifyPassword`:** right; wrong; an unknown admin → `wrong_password`, counter untouched; a disabled admin →
`wrong_password` even with the right password, counter at 1; neither ever `not_found`; locked, even with the right password; the
counter cleared by a success; the counter's store failing on the read, and failing on the count; four failures at
the sign-in and one here lock the sign-in.

**Disputes** (`backend/test/dispute_test.dart`): the second open one → `dispute_already_open` with the first's id,
one row, one line; after a resolution a new one opens; a blank reason stays `invalid_input`.

### 8.2 Backend, both stores

`docs/BACKEND.md` §5 requires one contract file run on both stores for every method that writes. The Postgres
half needs `DATABASE_URL`, must be re-runnable against the same database, and cleans what it creates.

- **`AuthRepository`**: `userByEmail` (case, no match on a prefix, null address); `usersByIds` (empty list,
  unknown ids, duplicates); `googleLinked` and `appleLinked` after each kind of
  sign-in, on a new account made by it and on an existing one that receives the sub; `setStatus` with an
  audit (one line on a change, none on a repeat, the right `sessionsEnded`); **a failing audit insert leaves the
  status and the sessions as they were**; `deleteUser` with an audit (one line; none for an unknown id; **a failing
  insert leaves the account, and its codes, there**); `deleteUser` without one writes no line.
- **`AppointmentRepository`** (`backend/test/appointments/appointment_repository_contract.dart`): the three
  slices, for a client and for a salon; the ties by id with an underscore and capitals in the ids; the `now`
  boundary; the limit; the totals and the counts; another client's bookings never counted.
- **`DisputesRepository`**, new contract file: `openIfNone` and its three outcomes; a failing audit leaves no
  dispute; `forAppointments`; `openForUser` ignores resolved ones and other clients.
- **`AuditLogRepository`**: `lastSuspension`, the cases of §8.1.
- **`AdminAuthRepository`**: the cases of `verifyPassword`.

**On Postgres only:** two `openIfNone` at once on one booking → one dispute; two `deleteUser` with an audit at once
→ one true, one false, one line; a ban and a sign-in at once → no session left;
**an erase and a code sign-in at the same address**, in both orders → neither answers 500, the account is gone, and
there is exactly one audit line (the same with `deleteUser` without an audit, as `DELETE /me` calls it). Two calls started together may
happen not to overlap, so each also has a version where the test holds the row's lock itself.

**Wiring** (`dependencies.dart`, in memory): a ban, a reactivation, an erase and a dispute made through the
composition root each appear in `auditLogRepository.list()`. Seen red with a store given its own log.

### 8.3 Backend, routes and contract

- **Handler tests** for each route of §3: 405; each 400; 404; each 403; each 409 with its extra keys; 429; 503 with
  its `retry-after`; the success.
- **The order of the erase's checks**, by pairs of neighbours: a request with two faults gets the answer of the
  earlier. Ten pairs, among them: open dispute **and** wrong password → `open_dispute`, counter at 0.
- **Routing** (`backend/test/admin_gate_routing_test.dart:41-141`): `/admin/users/lookup` reaches its handler;
  `/admin/users/<id>`, `/ban`, `/unban` and `/erase` reach theirs.
- **Contract**, new `backend/test/contract/admin_client_contract_test.dart`, on the model of
  `admin_provider_account_contract_test.dart`: every status of §3.11 is documented; every body matches its closed
  schema; the enum of reasons in the document is the service's; the pattern of the case number is the service's;
  every code the service can answer has a status.
- `backend/test/no_secret_in_url_test.dart` still passes with the new route.

### 8.4 Required negative tests

These gate the merge.

1. No token, an expired admin token, a client's token and a Pro's token, on `GET /admin/users`,
   `GET /admin/users/{id}`, `POST …/lookup`, `POST …/ban`, `POST …/unban`, `DELETE …/erase`, `POST /admin/disputes`: 401 or
   403, nothing written, `no-store` present.
2. Each of the erase's checks alone (§8.1).
3. A wrong password is 403, never 401; five lock the sign-in too; the right password is then refused.
4. `test_account` with a case number → `invalid_input`. `support_request` without one → `invalid_input`.
5. A resolved dispute does not block an erase; an open one on **another** client's booking does not either.
6. An open dispute on a booking outside the 20 shown blocks it.
7. The audit insert fails → the identity is still there, and the route answers 500, not 204.
8. No answer of §3 contains the notes, a booking's phone, the capture's key or a sub: a booking is seeded with
   recognisable values for each, and the raw body is searched for them.
9. `AuthUser.toJson()` has exactly the keys it has today.
10. `DELETE /me` answers 204 with an open dispute, asks for no password, and writes no admin line.
11. The password, the typed address and the case number appear in no log line, on success and on each refusal,
    nor when the password check throws.
12. The case number and the reason of an erase are in its line; the address and the name are not.
13. The review account cannot be erased by an admin, and still deletes itself from the app.

### 8.5 Console

0. **The harness first** (`mobile/test/support/admin_console.dart`): the text stub at `:490-494` becomes the real page;
   `ConsoleProviders` (`:389-452`) gains the detail store and gives both stores the session; the fake server gains the
   client's detail per id, the lookup, the ban, the reactivation and the erase, each scriptable, « no answer »
   included; it keeps the bodies it received, so a test can count requests and read what was sent.
1. **Models:** a whole answer; an older server's (no `bookings`, no marks); an unknown status; an unreadable booking
   among good ones; `bookings` absent is null and not empty.
2. **Service:** each path with an id that needs encoding; each body; the erase's body reaches the server on a `DELETE`;
   each code's sentence; `details` read from the three 409s; a 401 after a request that left is « no answer »; a dropped
   connection, a 500, a 502 in HTML and a 504 `no_answer` are each « no answer ». **For each of the four writes:** a
   first attempt answered 401 and a renewal without an answer → « Pas de connexion. Réessayez. »; the same with a
   renewal answered 500, or renewed by another tab → « Une erreur est survenue. Réessayez. »; in both no new read and
   no S79; a 401, a renewal that works, then no answer → « no answer ».
3. **Time limits** (`mobile/test/core/net/network_limits_test.dart:40`): the client lookup waits as a read, 15 seconds,
   and is not a save.
4. **The list's store:** a late answer is dropped; the tab changes while a page loads; the last page after a deletion;
   a failed reload keeps the rows; « @ » sends nothing; the session's end empties it.
5. **The page's store:** **a late answer for client A never touches client B**, for a read, a ban and an erase; the id
   shown changes during an action; two presses send one request; `eraseBlock` for each of its values, and none for
   upcoming bookings; an erase in flight stays known after leaving and coming back; each outcome of §5.2 from the fake
   server; one new read after « no answer », never two, and no second write; no read at all when the page was left; a
   dispute on a salon's page whose booking is gone from the new read → `DisputeUnanswered`, never `DisputeNotSeen`;
   on a client's page, a booking outside the 20 is settled by `openDisputes`; `lateErase` holds an id and a result.
6. **Widgets, the list and the lookup:** each state of §2.14; the test that pins that « @ » is sent
   (`mobile/test/widget/admin_users_screen_test.dart:110-119`) is rewritten to pin that nothing is; the whole row opens
   the page and the copy buttons do not; each result of the lookup; the focus returns to its button.
7. **Widgets, the client's page:** each line of the suspension; each mark; the two sections with 0, 1, 20 and 25
   bookings; the hour in the salon's zone, with a salon in another zone than the test's machine; the review account; no
   address; the older server.
8. **Widgets, the ban and reactivation dialogs:** the count of upcoming bookings, several, one, zero and unknown, in
   both dialogs; the counter and the limit; each outcome, the page left included, whose bar names the client while
   another one's page is in front; the focus, on « Annuler » when « Réactiver » opens. `FormDialog` without
   `autofocusCancel` and `AppButton` without `isDestructive` are unchanged, their goldens included.
9. **Widgets, the erase dialog:** nothing prefilled, no reason chosen; the case number appears with the request only and
   is not sent with a test account, even when typed before the reason was changed; each field error on its field, with
   the focus on the first; each refusal of §3.7; the two blocking lists, and that their links close the dialog first;
   the password emptied after each answer that keeps the dialog open, the address and the case number kept; no answer,
   its three endings; the page left during the request, with S96 and never S81; the session ended during it.
10. **Widgets, the salon's page and « Journal »:** the client's link, a walk-in's name, an erased client; a second
    dispute refused with its link; the dispute's page left during the request, the bar naming the booking; the client's link in « Journal », and none on `user.erase`; old erase lines unchanged.
11. **Navigation**, with the depth of the stack asserted: list → client → salon → back → back; client A → salon →
    client B → back → back, where client A's page shows its skeleton and then its own data, never B's; after an erase from the list, and after an erase from an address typed by hand.
12. **Accessibility** (`mobile/test/a11y/`): 48 px targets on every new control; 200 % text at both console widths, in the
    page and in each dialog, with the existing checks for clipped and broken words; each booking is read as one sentence;
    a disabled button's reason is in the semantics tree; a new error is announced; no two bookings' buttons have the same name; every focus of §2.15's
    table, « Réessayer » above a client's page included; each bar's kind (§2.16); the three dialog titles join the
    titles' sweep. `admin_bookings_card_test.dart` is rewritten for the new card.
13. **Goldens**, authored on Linux: new, the list (table and blocks), the client's page (wide, narrow, banned), the erase
    dialog (empty, blocked); changed, the salon's page, whose card is now the new one. Every changed image is looked at.

### 8.6 The suites that read another folder

A backend-only change can turn the mobile suite red, and a console change the website's. Before each push:

| When | Run | Why |
|---|---|---|
| the backend PR | `mobile/test/unit/validation_labels_test.dart` | scans the backend's sources for the audit codes, and needs to see `user.ban` and `user.erase` written as `action: '…'` or through `_setStatus(…)` (`:293-318`). The new functions must keep one of the two forms |
| the backend PR | `mobile/test/infra/app_store_forms_client_test.dart`, `play_store_forms_test.dart`, `promise_honesty_pin_test.dart` | read the erasure, the review account and the promises made to the stores |
| the backend PR | in `mobile/test/unit/`: `admin_return_target_test.dart`, `discovery_categories_test.dart`, `phone_numbering_pin_test.dart`, `route_literals_test.dart`, `salon_go_live_test.dart`, `salon_search_service_test.dart`, `slug_twin_test.dart` | read backend sources |
| the console PR | `backend/test/infra/outside_limits_test.dart` | reads the console's time limits, which this round edits |
| the console PR | `web/tests/store-linked-pages.test.tsx` | reads all of `mobile/lib` for links to the website (`:309-354`) and failed on round 2's console PR |
| the backend PR | the website's type check after `npm run gen:api` | the generated types change |

### 8.7 One-line faults each guard must catch

Each is planted on committed work, seen red in the named test, and removed.

| Fault | The test that must go red |
|---|---|
| drop any one check of §3.7 | that check's own test |
| swap checks 9 and 10 | the pair « dispute and wrong password », counter at 0 |
| 403 → 401 for a wrong password | negative test 3, and the console's « one press, one request » |
| a separate key for the counter | « four at the sign-in and one here » |
| ignore a failure to count | « the counter's store fails on the count » |
| `>` → `>=` on `now` | the booking exactly at `now` |
| `ASC` → `DESC` on upcoming; drop the tie on the id | the order, on both stores |
| the limit applied in Dart | the counting store, or the row count asked for |
| `deleteUser` without `retriedTransaction` | the erase and the code sign-in at once, §8.2 |
| « flag never set » in place of « not set at the end » | the 401 then a renewal without an answer, §8.5, 2 |
| `session_unavailable` taken off a write's list | the renewal answered 500, §8.5, 2 |
| an absent booking read as « no open dispute » | the salon's page, §8.5, 5 |
| the store's detail drawn without comparing its id | client A → salon → client B → back → back |
| an unknown admin answering `not_found` | `verifyPassword`, §8.1 |
| `counts` over the 20 shown | 25 past bookings |
| the audit line outside the transaction, for each of the four writes | the failing insert, on both stores |
| the line written on a repeated ban | « first reason kept, one line » |
| a store given its own audit log | the wiring test |
| the ban's refusal of the review account no longer tied to the variable | « allowed when the code is unset » |
| `resolved` counted as open | negative test 5 |
| only the shown bookings searched for disputes | negative test 6 |
| the lock on the booking's row removed | the test that holds the lock |
| `googleLinked` added to `toJson` | negative test 9 |
| the notes added to `AdminBooking` | negative test 8, and the closed schema |
| `DELETE /me` refused on a dispute | negative test 10 |
| `/admin/users/lookup` taken out of the time limits' list | §8.5, 3 |
| `_seq`, `_readSeq`, `_actSeq` or `_epoch` no longer compared, one at a time | the late answer of each kind |
| `clear()` not called at the session's end | the session-end guard and both stores' tests |
| `bookings` absent read as two empty sections | « Effacer » disabled, S42 |
| the address prefilled in the dialog | « nothing prefilled » |
| the password kept after a refusal | §8.5, 9 |
| the case number sent with a test account | the body received by the fake server |
| a second automatic erase after « no answer » | the count of requests |

**What the repository cannot test:** production's data; the live console behind its sign-in; the real file store and
Apple during an erase; a browser's own offer to save a password; the time an erase really takes.

## 9. Rollout

1. **This spec** → the owner's sign-off on §11, the procedure and its replies included: **given on 2026-12-22.**
   Its PR is docs only.
2. **The backend PR** → the suites of §8.6 run before the push → CI green → merge on the owner's word.
   **It is safe alone.** The console in production keeps working (§3.12, right column) and gains two things at
   once: the clients' names on the salon's page, and a ban that cannot lose its line. It has no erase button. What
   changes for a person using the terminal: the erase route now requires its four fields.
3. **The production deploy of the backend**, on the owner's yes at that moment: `deploy-backend.yml` with the
   `image_tag` read in the build's log, then the `backend-production` review. The commits it ships are listed before
   the yes: everything merged since `40b3b959` goes with it, `920efb0b` (B21.2, #1001) included if it has not been
   deployed by then. **Rollback:** the previous revision, `myweli-api-00074-9x9` if nothing was deployed in between. No
   migration to undo.
4. **Reading the backend back.** No token and no person's data in a Claude session.
   - **By Claude:** the revision that serves 100 % of the traffic and its image digest, which prove that the new code
     serves; the health check; `POST /admin/users/lookup` and `DELETE /admin/users/x/erase` with no token → 401 each,
     which proves only that the gate holds, since it answers before any handler; no new error in the logs in the hour
     that follows.
   - **By the owner**, in a separate terminal, with `adm` (`docs/DEPLOYMENT.md` §10.2 step 2). It prints counts and
     state words only, which can be pasted anywhere:

     ```zsh
     adm "$API/admin/users?pageSize=100" | jq -r '.items[].id' | while read -r id; do
       adm "$API/admin/users/$id" | jq -c 'if .error then {failed: .error} else {
         sections: (.bookings != null),
         sums: ((.bookings.upcoming.total + .bookings.past.total)
                >= (.recentAppointments | length)),
         notes: ([.. | objects | has("notes") or has("clientPhone")
                  or has("depositScreenshotUrl")] | any),
         open: (.openDisputes | length), status: .status, line: (.lastSuspension != null)} end'
     done | sort | uniq -c
     ```

     Every line must read `"sections":true`, `"sums":true` and `"notes":false`. A `failed` line means that a read
     was refused, the token lasting about 15 minutes: sign in again and run it whole again. The first 100 clients only;
     a second page when there are more. The salons' pages are read the same way, on their bookings only, since the
     rest of that answer is the salon's own document:

     ```zsh
     adm "$API/admin/providers?pageSize=100" | jq -r '.items[].id' | while read -r id; do
       adm "$API/admin/providers/$id" | jq -c 'if .error then {failed: .error} else {
         sections: (.bookings != null),
         notes: ([[.bookings, .recentAppointments] | .. | objects | has("notes") or has("clientPhone")
                  or has("depositScreenshotUrl")] | any)} end'
     done | sort | uniq -c
     ```
   - The counts also answer what nobody could read for this spec: how many clients are banned, how many of them have no
     line, and how many disputes are open.
   - **Nobody is banned and nothing is erased to test production.** The refusals are tested in the repository.
5. **The console PR** → goldens on Linux, each image looked at → the suites of §8.6 → CI green → merge on the owner's
   word. It is not merged before step 4 has passed.
6. **The text PR on the published pages** (§11, question 411). Its sentence on the wait for a dispute is a
   condition of decision 394, whatever is answered for the two others. Its sentences are shown to the owner first, merged
   outside any store review of these pages, and live **before** step 7. Until it is, a request that meets an open
   dispute is escalated (§10.1).
7. **`deploy-admin.yml`** on the owner's yes (`admin-production` review). It ships every console change merged since the
   last console deploy; the list is read and told before the yes. **Rollback:** the previous console build; the server
   serves both.
8. **The owner's look**, on admin.myweli.com, told in words, with no screenshot in a Claude session or a roadmap entry:
   the list and its tabs; « Trouver par e-mail » on their own address, then on one that has no account; one client's
   page, and its bookings' hours; the way to the salon and back; one salon's page and its client links; « Bannir »,
   « Réactiver » if an account is banned, and « Effacer », each opened and **cancelled**. The first real erase is made
   when a real request arrives, by the procedure of §10.
9. **The records PR:** this spec's status, the roadmap entries, BACKLOG B20.3 and the line for step 10. The
   procedure is already in `docs/DEPLOYMENT.md`: the backend PR copied it (§10). The owner makes the
   « Suppressions clients » folder in the support mailbox before the first case.
10. **Later, a small backend PR** removes `recentAppointments` from both answers, once the new console has been live and
   no rollback of it is in view. BACKLOG keeps the line until then (B20.5, §13).

**The rollback rule, once both are live.** The console is rolled back **first**, then the backend. If the backend must
go back alone, in an emergency, the owner is told **before** the rollback not to press « Effacer » and to reload any open
page of the console: the older route would erase with no typed address, no dispute check and no password (§3.12). A page
loaded after the rollback disables the button by itself.

---

## 10. The written procedure: « Effacer un compte client sur demande au support »

> **Approved by the owner on 2026-12-22 (decision 413, §11).** §10.1, §10.2, §10.3 and
> §10.4 are copied into [DEPLOYMENT.md](../DEPLOYMENT.md) by the backend PR, as a section of their
> own beside « Effacer un compte Pro sur demande au support » (`docs/DEPLOYMENT.md:1083`). From then
> on that copy is the one to follow and to change; this one stays as the approved text. §10.5, which
> says what differs from the Pro procedure, is not copied. In the copy the four parts are titled
> « Client: rules », « Client: steps », « Client: replies » and « Client: a test account of ours »,
> because « 10.1 » to « 10.3 » already name the Pro section's parts in that file.
> Every other « § » and « question » in them is this spec's.

The privacy policy already promises this check to clients: someone who can no longer sign in writes
to us, we answer « pour vérifier, depuis l’adresse e-mail de votre compte, qu’il s’agit bien de
votre compte », then we confirm the deletion (`web/app/politique-confidentialite/page.tsx:347-354`).
No written procedure stood behind that promise for a client account. The approved Pro procedure
(`docs/DEPLOYMENT.md:1096-1367`, decisions 142, 147 and 148) is the source. What follows keeps its
order, its nine step numbers and its six reply names, so that one habit serves both.

**Two words.** The console and this procedure say **erase** (« Effacer »). The replies say
« suppression », because the site and the app say « Supprimer mon compte » to the person.

**When it can start.** The button needs this round's console and this round's server, both live and
read back (§9). Between the backend's deploy and the console's, no client request can be run: a
request that arrives then gets T0 and T1 as usual, and waits. The 30 days leave room for it.

### 10.1 Rules

- **Who.** The owner, the only admin. Claude may draft a reply or a case summary **from the account
  id and the outcome only**. Nobody pastes the person's address, name, number or messages into a
  Claude session, and no picture of a client's page goes into one.
- **Where.** The console, `admin.myweli.com`, in a browser window where no Claude session acts:
  **not** the Claude app's own browser pane, **not** a tab open to Claude in Chrome, and not while a
  session controls the screen. All three can read what the page shows. A separate terminal app is
  used for one thing, making the two values below; it never sees an address.
- **The clipboard.** « Copier l’e-mail » puts the address where any program of the same macOS user
  can read it, a Claude session on that Mac included. Copy it when the message is ready to receive
  it, then copy something else.
- **Never by hand.** The erase is the console's button. It is never a command typed in a terminal,
  because the route now takes the admin's password, and never SQL. If the console is down, the case
  waits.
- **Escalate** (used below): the case leaves these steps. The owner decides it by hand and writes the
  decision, and why, in the case record. Nothing is erased on an escalated case without that line,
  and T0's « au plus tard dans 14 jours » still holds. Escalating never opens a way around the
  server's refusals: it has none.
- **Two values per case.** `CASE` (`MWC-` + 6 random characters, not secret, in every subject) and
  `CODE` (8 random characters, fresh per case, never derived from `CASE`, written only in T1 and the
  case record), each made in that terminal, never typed by hand:
  ```zsh
  echo "MWC-$(LC_ALL=C tr -dc 'A-HJ-NP-Z2-9' </dev/urandom | head -c 6)"   # CASE
  LC_ALL=C tr -dc 'A-HJ-NP-Z2-9' </dev/urandom | head -c 8; echo           # CODE
  ```
  `MWP-` stays the Pro procedure's prefix. The server refuses an `MWP-` number on a client's erase,
  and the other way round.
- **Who receives what.** Every message is a **new** message, never « Répondre », so a `Reply-To:` is
  never used. The challenge (T1) goes only to the address **stored on the account**, read from the
  lookup, never to the sender's. The acknowledgement (T0) and a « could not verify » (T4) or « no
  account » (T5) answer go to the sender's address, as new messages; T2 and T3 go to the stored
  address.
- **Sent from.** Every message, T0 to T5, leaves from the « MyWeli Support » mailbox as
  `support@myweli.com`, never from the owner's own address: check the **From** line before sending.
  The case's thread, its « Suppressions clients » folder and the sent copies stay in that mailbox.
- **What locates an account.** An exact e-mail address, and nothing else. A name, a phone number, a
  salon or a booking date given by the sender is never looked up to find an account: an account's
  number is not proven, and a name fits several people. It also changes no reply. **Never type the person's
  name or number in « Clients »'s search, before or after the erase:** the host's request log keeps what is
  searched there for 30 days (§6.6).
- **No account oracle.** Steps 1 to 4 run the same day. When the sender's own address is the only
  address given, the answer goes to it the same day: T1 if an account holds it proven, T4's second text
  if one holds it unproven, else T5. When the person names another address: T1
  goes to the stored address if an account is found and that address is proven, and nothing goes anywhere
  otherwise; either way the sender's next message is T4's first text, 14 days after the request that named it (T0's day when it was the
  first), unless the stored address has confirmed by then (T2 then closes the case). When another
  address is named, neither the reply nor its timing tells the sender whether an account exists, is
  suspended, or has a dispute. **Accepted:** the answer to the sender's own address does say whether an
  account carries it. It goes to that mailbox alone, so only someone who already reads it learns that; it
  says nothing else about the account.
- **The proof** needs all three: (a) the reply's `From:` is the address the lookup shows, compared
  without regard to case; (b) it is in T1's thread and carries `CODE` and CONFIRMER, within 14 days
  of T1; (c) its `Authentication-Results` header shows `dmarc=pass` or `compauth=pass` **for that
  address's domain**. (b) alone says nothing about the sender: Outlook groups messages by subject,
  and `CASE`, in T0's subject, reached the sender. A reply that misses (a) or (b) is not a proof, and
  the window keeps running. Header results: `fail` → the case is marked forged, nothing is erased,
  and the sender gets T4 when the window closes; `none`, `softfail`, `bestguesspass`, or no result
  for that domain → escalate. **No phone callback.** A person who lost the stored mailbox gets T4,
  and nothing is erased. **Accepted:** whoever can read the stored mailbox, a relative for example,
  can confirm.
- **An address that was never proven proves nothing.** The lookup and the client's page say
  « Adresse non vérifiée » when the account holds an address nobody confirmed. Its holder may be a
  stranger to the account. No T1 goes to it, and the server refuses the erase for a request. The sender
  gets T4: its second text the same day when that address is the sender's own and the only one given, its
  first text on day 14 when another address was named. **The second text never offers the e-mail code**:
  signing in with a code at such an address does not open the account. It takes the address off it and
  opens a new, empty one (`backend/lib/src/db/postgres_auth_repository.dart:159-176`, `:201-210`). The person
  would delete the empty one, believe it done, and leave the real account alive with no address, which the
  console can then never erase. The first text cannot say so without telling that an account was found, so
  it asks everyone to check, before deleting, that they are in the right account.
- **Delays** (the owner's call; no legal deadline claimed): a first reply (T0) within 2 business
  days; every sender hears from us within 14 days of T0, as T0 says; the deletion done within 30 days
  of the confirmation. When T3 was sent, within 30 days of what it waited for: the person's answer
  that the bookings are cancelled, the last booking's date, or the dispute's resolution; of the last of
  them when it waited for both.
- **A dispute is judged for itself.** It is never resolved early to let an erase through, and never
  kept open to delay one.
- **The case record.** Kept by the owner outside the mailbox, **never in git**, with no name, no
  address and no number: `CASE`, dates, the account id, why the person writes (cannot sign in / other),
  the proof (« CODE confirmé dans le fil de T1 le …, depuis l’adresse enregistrée — en-tête : pass »),
  the owner's yes, the outcome, the time of the line in « Journal ». How long the mailbox thread is
  kept stays the owner's to decide; T1 and T2 tell the person that the thread stays.
- **Once, before the first case:**
  - the « Suppressions clients » folder exists in the « MyWeli Support » mailbox;
  - the backend, then the console, are live and read back (§9);
  - the published text says that an open dispute makes a deletion wait (§11, question 411). Until it
    does, a request that meets an open dispute is escalated and neither of T3's two variants that name a
    « réclamation » is sent;
  - nothing to redo for Apple's relay, the readable header and the mailbox itself: the three checks
    were done for the Pro procedure from 2026-11-15 to 2026-11-17 on the same mailbox and the same
    domains (`docs/DEPLOYMENT.md:1156-1176`). What they left open stays open here: nobody has seen
    the header of a reply that comes back **through** Apple's relay. If it shows no pass for the
    relay's domain, the case escalates.

### 10.2 Steps

1. **Receive.** Open a case and make `CASE`. Move the thread into the « Suppressions clients » folder.
   Within 2 business days, send **T0** to the sender's address, as a new message. It never says
   whether an account exists. Steps 2 to 4 follow the same day.

   **Which account?** « Mon compte » can mean a client account, a Pro account, or both. A request that
   speaks of a salon the person runs, or of MyWeli Pro, follows the Pro procedure. One that does not
   say is a client case; if « Trouver par e-mail » on « Salons » also finds a Pro account at that
   address, open a second case under the Pro procedure, with its own `MWP-` number, its own code and
   its own T1. One confirmation never erases two accounts.
2. **Open the console** in a window that respects « Where », and sign in. The session ends after 30
   minutes without use and after 12 hours in any case
   (`backend/lib/src/auth/auth_repository.dart:120-124`).
3. **Locate.** « Clients » → « Trouver par e-mail » → the sender's address, or the one the person
   names. The result shows the stored address, whether it is verified, the account's date and its
   marks; it shows no name. « Ouvrir la fiche » opens the client's page: write its account id, the
   last part of the page's web address, in the case record.

   **Stop:**
   - the sender's own address is the only address given, and it holds no account → **T5**, close;
   - another address is named → « No account oracle »: T1 only if an account is found, and T4 to the
     sender on day 14 whatever was found;
   - « Adresse non vérifiée » → no T1. The sender's own address, and the only one given: **T4**, second
     text, the same day, close. Another address named: T4, first text, on day 14;
   - « Compte de revue » → stop and escalate. Nobody writes from that address: it receives no mail;
   - the writer says they are not the holder (a parent for a child, a relative of someone who died, a
     salon about its client) → escalate, and no T1;
   - the person asks to remove what a salon entered itself (a booking taken at the counter, a card
     with their name) → this is not their account. `/suppression-compte` sends them to support for it
     (`web/app/suppression-compte/page.tsx:192-197`) and no button does it → escalate;
   - the person asks for a copy of their data first → escalate. This procedure gives none, no data leaves
     before « The proof », and no message is written for it here: the owner words the answer when the case
     comes. Someone who can sign in finds the export on the page that T1 and T4 link to
     (`web/app/suppression-compte/page.tsx:100-104`).
4. **Challenge.** Make `CODE`. Send **T1** as a new message to the address the lookup shows. Only
   « The proof » counts. No proof within 14 days → **T4** to the sender, close. A `fail` header →
   marked forged, T4 when the window closes. `none`, `softfail` or `bestguesspass` → escalate.
5. **The owner's yes,** right before step 6. Find the account again with « Trouver par e-mail » and
   open its page: the bookings, the disputes and the address may have changed since the challenge.
   Check, in this order:
   - the account id is the one of the case record, and the stored address is still the one T1 went to.
     Another address, or no account → escalate;
   - « À venir » lists a booking **and** « Litiges en cours » is there → no erase now: send **T3**, third
     variant;
   - « À venir » alone → no erase now: send **T3**, bookings variant;
   - « Litiges en cours » alone → no erase now: send **T3**, dispute variant;
   - a booking carries « Litige résolu » → **the erase goes on.** Its deposit proof is destroyed and the
     dispute's texts stay (§6.5); note it in the case record. It is never a reason to wait: T1 gave the person
     two, a booking to come and an open « réclamation », and decision 394 has no third. The page marks only the
     bookings it shows, 20 a section; an older resolved dispute is not seen from here (§12).

   The case record gains « Oui — <date> — <account id> — CODE confirmé dans le fil de T1 le <date>,
   depuis l’adresse enregistrée — en-tête : pass ». Without it, no step 6.
6. **Run.** On the page, « Effacer le compte ». Choose « Demande vérifiée du client », type the case
   number, type the account's address in full, type the admin password, press « Effacer
   définitivement ». Once. What the console says, and what to do:

   | The console says | Then |
   |---|---|
   | « Compte effacé » | step 8 |
   | « Ce compte n’existe plus : il est effacé. » | step 8. No line of this case in « Journal » means that the person deleted the account in the meantime |
   | an upcoming booking blocks it | T3, bookings variant; the third variant when « Litiges en cours » is on the page too: the server names the bookings first, and only them |
   | an open dispute blocks it | T3, dispute variant |
   | « Ce n’est pas l’adresse de ce compte. » | read the page again. A slip: type it again. Another address than T1's: stop, back to step 5 |
   | the address is not verified | stop: no T1 should have left. Escalate |
   | « Mot de passe incorrect. … » | type it again. The fifth error in a row blocks **the sign-in too** for 15 minutes (`backend/lib/src/auth/login_throttle.dart:25-26`) |
   | « Trop de tentatives. Réessayez plus tard. » | wait 15 minutes, then step 5 |
   | « Service momentanément indisponible. Réessayez dans un instant. » | nothing was erased: the password could not be checked. Wait a moment, type the password again and confirm |
   | « Pas de connexion. Réessayez. » or « Une erreur est survenue. Réessayez. » | nothing was erased: the session could not be renewed, and the erase never started. Check the connection, type the password again and confirm |
   | « Données invalides. » | nothing was erased. Read the four fields again; the same answer twice → stop, and give Claude the sentence, nothing else |
   | « Pas de réponse, et le compte existe encore. … » or « Pas de réponse. Le compte est peut-être effacé. … » | step 7 |
   | the sign-in page: the session ended during the erase | sign in again. A bar says how it ended (§2.16, S83); then step 7 |
   | a bar about « la fiche que vous avez quittée » | the page was left during the erase. « a abouti » → step 8; « n’a pas abouti » → step 5; « sans réponse » → step 7 |
   | « Effacer le compte » is disabled | the line above the button says why (§2.10). No address on the account, or the review account → escalate |
7. **After no answer,** a server error included: the console says both the same way. Wait one minute: the
   server may still be working. Then look the address up again.
   - **Still there** → it may be half done: bookings, favourites and devices already cleared, the
     account still open. Never write to the person that nothing changed. Start step 5 again; the
     erase picks up what is left. Twice in a row → stop, and give Claude the account id and the time,
     nothing else.
   - **« Aucun compte client à cette adresse. »** → it is done. « Journal » holds its line: the
     identity and that line are written together, so one never exists without the other. No line means
     that the person deleted the account themselves; the record says so.
   - **An account with a newer « Compte créé le »** → the erase was done and the person signed up
     again. Do not erase that account: this case does not cover it.
8. **Read back,** in the console: (a) « Trouver par e-mail » on the address → « Aucun compte client à
   cette adresse. »; (b) « Journal », filtered on « Compte client effacé » → one line with this case
   number, and its time goes into the case record. A third proof, if one is wanted: open the page's address
   again with the account id of the case record → « Client introuvable ». **Do not search the person's name:**
   it would put it in the request log for 30 days, just after erasing it, and a namesake would prove nothing.
   There is no salon to hide and no public page to check. Not visible from here: the files in storage,
   Apple's answer to the revocation, the device identifiers.
9. **Reply** with **T2**, a new message to the stored address. The page is gone by then: take the
   address from T1's sent copy. **Close** the case record. In the repository, only a dated count
   (« n effacements de comptes clients sur demande au support le … »): no name, no address, no account
   id.

### 10.3 The replies

French, vouvoiement. The sendable text (the `>` lines) already holds a non-breaking space (U+00A0,
invisible here) before `: ; ? !` and inside « », as the site's pages and the Pro replies write it: copy
it from this file, never retype it. The console's own strings use plain spaces (§2.16); the two are not
mixed. `{…}` marks a value or a paragraph to fill; the notes under a template are for the owner and are
never sent. `{CASE}` may appear anywhere, `{CODE}` only in T1.

**T0 — Accusé de réception** (to the sender's address)
> Objet : Votre demande de suppression de compte MyWeli — réf. {CASE}
>
> Bonjour,
>
> Nous avons bien reçu votre demande de suppression de compte MyWeli. Pour protéger les comptes de nos utilisateurs, nous vérifions d’abord qu’elle vient bien du titulaire du compte. Vous aurez une réponse de notre part au plus tard dans 14 jours. Rien n’est supprimé sans cette vérification.
>
> L’équipe MyWeli

**T1 — Confirmation, à l’adresse enregistrée sur le compte**
> Objet : Confirmez la suppression de votre compte MyWeli — réf. {CASE}
>
> Bonjour,
>
> Nous avons reçu une demande de suppression du compte client MyWeli associé à cette adresse e-mail. Si elle vient de vous, répondez à ce message depuis cette adresse, en y recopiant le code de confirmation {CODE} et le mot CONFIRMER. Ce code n’est envoyé qu’à cette adresse. Ne le communiquez à personne d’autre, pas même à quelqu’un qui dirait travailler pour MyWeli : recopiez-le seulement dans votre réponse à ce message. Sans réponse de votre part dans les 14 jours, la demande est close et rien n’est supprimé.
>
> La suppression est définitive. Votre profil (votre nom, votre adresse e-mail, votre numéro, votre photo, le lien avec votre compte Google ou Apple), vos sessions, vos favoris, vos notifications, les identifiants de vos appareils, les photos jointes à vos avis et vos captures d’acompte sont supprimés. Si notre stockage est indisponible à cet instant, un fichier peut subsister. Vos rendez-vous et vos avis restent, sans votre nom. Si une réclamation a été ouverte à propos de l’un de vos rendez-vous, sa trace écrite reste dans nos dossiers internes. Un compte MyWeli Pro, si vous en avez un, n’est pas concerné.
>
> Tant qu’un rendez-vous confirmé ou en attente est à venir, ou qu’une réclamation est en cours à propos de l’un de vos rendez-vous, la suppression attend. Sinon, nous supprimons votre compte au plus tard 30 jours après votre confirmation. Nos échanges au sujet de cette demande restent dans notre messagerie.
>
> Ce qui est supprimé et ce qui est conservé est décrit ici : https://myweli.com/suppression-compte
>
> Si vous n’avez rien demandé, ignorez ce message : votre compte reste tel quel.
>
> L’équipe MyWeli

*Notes, not sent.* Every T1 carries the two sentences on a « réclamation », whatever the account holds:
said only to some, they would tell whoever reads the mailbox that a dispute exists.

**T2 — Suppression faite** (to the stored address)
> Objet : Votre compte MyWeli est supprimé — réf. {CASE}
>
> Bonjour,
>
> Comme vous l’avez demandé et confirmé, nous avons supprimé votre compte client MyWeli le {date}. Toutes vos sessions sont fermées, dans l’application comme sur le web.
>
> Nos échanges au sujet de cette demande restent dans notre messagerie.
>
> Ce que nous conservons, et pourquoi, est décrit ici : https://myweli.com/suppression-compte
>
> Ce message clôt votre demande.
>
> L’équipe MyWeli

*Notes, not sent.* When the stored address is one of Apple's hidden addresses, T2 may come back
undelivered: the erase has just asked Apple to end the person's « Continuer avec Apple », and whether
Apple still forwards mail after that is **UNVERIFIED**. The record then says « T2 non remis », and the
case is closed all the same. Do not send T2 before the erase to avoid it: it would announce what has
not happened. If the person deleted the account themselves in the meantime, T2 is not sent as it
stands: « nous avons supprimé » would be false. The case closes with no further message.

**T3 — Refus pour l’instant** (to the stored address; three variants: bookings, dispute, both)

*Bookings variant,* when no dispute is open.
> Objet : Votre demande de suppression — rendez-vous à venir — réf. {CASE}
>
> Bonjour,
>
> Nous n’avons pas pu supprimer votre compte : un rendez-vous confirmé ou en attente est encore à venir. Un salon vous garde ce créneau, et nous n’annulons pas de rendez-vous à votre place.
>
> {ANNULER}
>
> L’équipe MyWeli

*Notes, not sent.* `{ANNULER}` is one of three. (a) The account is not suspended:
> Annulez vous-même vos rendez-vous à venir : dans l’application MyWeli ou sur myweli.com, connectez-vous (avec « Continuer avec e-mail », nous envoyons un code à 6 chiffres à cette adresse), puis ouvrez « Mes rendez-vous », dans « Mon compte » sur le site. Vous pourrez ensuite supprimer votre compte vous-même, ou répondre à ce message : nous ferons alors la suppression au plus tard sous 30 jours.

(b) The account is suspended and the owner, by their own decision, has **already** reactivated it on the
client's page:
> Votre compte était suspendu. Nous l’avons réactivé pour que vous puissiez annuler vos rendez-vous à venir : dans l’application MyWeli ou sur myweli.com, connectez-vous (avec « Continuer avec e-mail », nous envoyons un code à 6 chiffres à cette adresse), puis ouvrez « Mes rendez-vous », dans « Mon compte » sur le site. Répondez ensuite à ce message : nous ferons alors la suppression au plus tard sous 30 jours.

(c) The account is suspended and stays so:
> Votre compte est suspendu : vous ne pouvez donc pas annuler vos rendez-vous vous-même. Nous ferons la suppression après le dernier rendez-vous prévu, le {date}, au plus tard 30 jours après cette date. Vous n’avez rien d’autre à nous écrire. Si vous ne comptez pas venir à un rendez-vous, prévenez le salon.

After (b), here and in the third variant, a reactivated person can also book again: read the page again at
step 5. Never ask a salon to
mark a future booking « Terminé » or « Non présenté » to unblock an erase: it would record a visit, or an
absence, that did not happen.

*Dispute variant,* when no booking is to come.
> Objet : Votre demande de suppression — réclamation en cours — réf. {CASE}
>
> Bonjour,
>
> Nous n’avons pas encore supprimé votre compte : une réclamation est en cours à propos de l’un de vos rendez-vous, et la suppression effacerait des éléments qui servent à l’examiner. Dès qu’elle sera close, nous supprimerons votre compte, au plus tard 30 jours après. Vous n’avez rien d’autre à nous écrire. Nous vous écrirons au plus tard le {date} pour vous dire où elle en est.
>
> L’équipe MyWeli

*Notes, not sent.* `{date}` is at most 30 days away, and goes into the case record with a reminder. If the
dispute is still open that day, send this variant again with a new date. Never say who complained, about
what, or which booking.

*Third variant: a booking to come and an open dispute.*
> Objet : Votre demande de suppression — rendez-vous à venir et réclamation en cours — réf. {CASE}
>
> Bonjour,
>
> Nous n’avons pas pu supprimer votre compte, pour deux raisons. Un rendez-vous confirmé ou en attente est encore à venir : un salon vous garde ce créneau, et nous n’annulons pas de rendez-vous à votre place. Et une réclamation est en cours à propos de l’un de vos rendez-vous : la suppression effacerait des éléments qui servent à l’examiner.
>
> {ANNULER, AVEC RÉCLAMATION}
>
> Nous supprimerons votre compte quand il n’y aura plus ni rendez-vous à venir ni réclamation en cours, au plus tard 30 jours après. Nous vous écrirons au plus tard le {date} pour vous dire où en est la réclamation.
>
> L’équipe MyWeli

*Notes, not sent.* `{ANNULER, AVEC RÉCLAMATION}` is one of three, whole, for the same three cases. (a) The
account is not suspended:
> Vous pouvez annuler dès maintenant vos rendez-vous à venir : dans l’application MyWeli ou sur myweli.com, connectez-vous (avec « Continuer avec e-mail », nous envoyons un code à 6 chiffres à cette adresse), puis ouvrez « Mes rendez-vous », dans « Mon compte » sur le site. Répondez ensuite à ce message pour nous le dire.

(b) The account is suspended and the owner has **already** reactivated it:
> Votre compte était suspendu. Nous l’avons réactivé pour que vous puissiez annuler vos rendez-vous à venir : dans l’application MyWeli ou sur myweli.com, connectez-vous (avec « Continuer avec e-mail », nous envoyons un code à 6 chiffres à cette adresse), puis ouvrez « Mes rendez-vous », dans « Mon compte » sur le site. Répondez ensuite à ce message pour nous le dire.

(c) The account is suspended and stays so:
> Votre compte est suspendu : vous ne pouvez donc pas annuler vos rendez-vous vous-même. Si vous ne comptez pas venir à un rendez-vous, prévenez le salon. Vous n’avez rien d’autre à nous écrire.

`{date}` is the dispute variant's. No paragraph of this variant says « supprimer votre compte vous-même » or
gives 30 days from the cancellation alone: the person's own deletion does not wait for a dispute today
(§12), so the first would invite them to destroy the proof the console protects, and the second could not be
kept. When one of the two ends first, nothing is sent until the other does, or until `{date}`.

**T4 — Vérification impossible** (to the sender's address; two texts)

*First text: every case but the one below.* It never says whether an account exists.
> Objet : Votre demande de suppression de compte MyWeli — réf. {CASE}
>
> Bonjour,
>
> Nous n’avons pas pu vérifier que cette demande vient du titulaire du compte. Pour protéger les comptes de nos utilisateurs, nous ne supprimons aucun compte sans cette vérification.
>
> Si vous pouvez encore vous connecter avec Google ou Apple, ou si vous retrouvez l’accès à l’adresse e-mail de votre compte, vous pouvez le supprimer vous-même. Dans l’application MyWeli ou sur myweli.com, connectez-vous ; avec « Continuer avec e-mail », nous envoyons un code à 6 chiffres à cette adresse. Choisissez ensuite « Supprimer mon compte », dans « Profil » pour l’application, en bas de « Mon compte » sur le site.
>
> Avant de supprimer, vérifiez que vous êtes dans le bon compte : votre nom et vos rendez-vous doivent y figurer. S’ils n’y sont pas, ce n’est pas celui que vous cherchez : reconnectez-vous avec Google ou Apple, si vous les utilisiez.
>
> Le détail : https://myweli.com/suppression-compte
>
> L’équipe MyWeli

*Second text: the sender's own address is the only one given, and the account holds it unproven.*
> Objet : Votre demande de suppression de compte MyWeli — réf. {CASE}
>
> Bonjour,
>
> Nous n’avons pas pu vérifier que cette demande vient du titulaire du compte : cette adresse e-mail n’a jamais été confirmée. Pour protéger les comptes de nos utilisateurs, nous ne supprimons aucun compte sans cette vérification.
>
> Si vous vous connectez à MyWeli avec Google ou Apple, vous pouvez supprimer votre compte vous-même. Dans l’application MyWeli ou sur myweli.com, connectez-vous de la même façon que d’habitude, puis choisissez « Supprimer mon compte », dans « Profil » pour l’application, en bas de « Mon compte » sur le site. N’utilisez pas « Continuer avec e-mail » : cela ouvrirait un nouveau compte, vide, et l’ancien resterait.
>
> Le détail : https://myweli.com/suppression-compte
>
> L’équipe MyWeli

*Notes, not sent.* Sent the same day, and it closes the case: nothing is awaited. Never send it when another
address was named: it would tell the sender that an account was found.

**T5 — Aucun compte client à cette adresse** (to the sender's address; only when the sender's own address
is the only address given)
> Objet : Votre demande de suppression de compte MyWeli — réf. {CASE}
>
> Bonjour,
>
> Aucun compte client MyWeli n’est associé à l’adresse depuis laquelle vous nous écrivez. Si votre compte utilise une autre adresse, écrivez-nous depuis celle-ci. Si vous vous étiez connecté avec Apple en masquant votre adresse, votre compte utilise une adresse fournie par Apple, depuis laquelle vous ne pouvez pas nous écrire : connectez-vous avec Apple dans l’application MyWeli ou sur myweli.com, puis choisissez « Supprimer mon compte », dans « Profil » pour l’application, en bas de « Mon compte » sur le site. Si vous n’y parvenez pas, répondez à ce message en nous donnant l’adresse masquée qu’Apple a créée pour MyWeli. Si vous avez un compte MyWeli Pro, il se supprime depuis une autre page : https://myweli.com/pro/suppression-compte
>
> L’équipe MyWeli

*Notes, not sent.* The hidden address given in answer is « another address named »: step 3, then T1 to it,
which Apple forwards to the person, and T4 on day 14 if nothing is found. It is shown in the iPhone's
settings, under the person's name, in « Se connecter avec Apple » (from general knowledge, **UNVERIFIED**
on a device).

### 10.4 The second path: a test account of ours

No request, no case number, no T0 to T5. It exists because our own tests leave accounts in production.
Three were erased that way on 2026-08-18, and the first list held five: the two others were the owner's
own sign-ins (`docs/LAUNCH.md:302-316`). So the risk here is not a forged request. It is a wrong list.

- **What counts.** An account that the owner, or a test run of ours, created, and that the owner can place:
  which test, about which day. An empty profile, a strange name or an unknown address is **not** a test
  account: it is somebody. A paid or invited tester's account belongs to that person, who deletes it
  themselves or asks by the first path. The stores' review account is never erased from the console.
- **Its owner says so.** « It is a test account » from anyone else, by any channel, is a request: first path.

1. **List first.** Write the addresses down from the test's own record, before opening « Clients ». Never
   build the list from what looks like a test on the screen.
2. **Read each page.** « Trouver par e-mail », « Ouvrir la fiche ». The creation date and the bookings must
   match the test. One surprise (a booking nobody remembers, a date that does not fit, a real phone number)
   → stop, leave that account.
3. **Free its bookings and its disputes.** An upcoming booking blocks the erase here too, with no exception. Sign in as the
   test account and cancel it, so that the salon is told. If nobody can sign in to it any more, wait until the
   booking's date has passed. **An open dispute blocks it too, with no exception.** If the test opened it, resolve
   it, saying in the resolution that it was a test, then erase: nobody waits for that decision, so the rule « A
   dispute is judged for itself » is kept. If a real salon or a real client is concerned, leave the account.
4. **Erase.** « Effacer le compte » → « Compte de test de MyWeli » → the address in full → the admin
   password. The case-number field is not shown. One account at a time, reading the page again before each.
5. **Read back.** The lookup says « Aucun compte client à cette adresse. »; « Journal » shows one line,
   « Compte de test ».
6. **Record,** in the owner's own notes: the date, the account id, the test it came from. In the repository,
   only a dated count.

An unproven address is accepted on this path: the proof is that the account is ours, not a mailbox. An
account with **no** address on file cannot be erased from the console by either path. Sign in to it as the
test did and use « Supprimer mon compte ».

### 10.5 What changed from the Pro procedure, and why

« Unchanged » means the Pro text's rule, with only the product's name adapted.

**Rules**

| Rule | Change | Why |
|---|---|---|
| Who | « number » and « picture of a client's page » added | a client's page shows a phone; the Pro lookup did not |
| Where | a browser window no Claude session can read, in place of a separate terminal | the reads and the erase are in the console; the risk is the same, a session that sees the screen |
| Nothing in a command's arguments | replaced by « The clipboard » and « Never by hand » | no command carries a token or an address any more. The clipboard is now the shared place (`docs/design/admin-salons-list-owner.md:643-645`) |
| Escalate | one sentence added: it opens no way around a refusal | the button makes « try another way » tempting |
| Two values per case | `MWC-` for `MWP-`; same generator | decision asked as question 404: « Journal » and a subject line tell the two kinds apart |
| Who receives what | unchanged | |
| Sent from | folder « Suppressions clients » | question 404 |
| What locates an account | new rule: the exact address only; the name and the number are never searched | the Pro procedure also searches by salon name, which a client has not. A phone or a name would let a stranger point at someone, and what is searched stays 30 days in the request log |
| No account oracle | « or a salon » removed; « suspended, or has a dispute » added; the unproven address answered the same day; what the sender's own mailbox learns is said and accepted | both are states a client account can have. The Pro rule already sent T1 or T5 to that mailbox without saying what it reveals |
| The proof | (a) says « the lookup shows »; « a relative » replaces « a salon inbox » | the source is a screen; the shared mailbox is a family's |
| An address never proven | new rule, with a reply of its own | a client account can hold an address nobody confirmed; it was stored unproven until B16.3 (`backend/routes/me/index.dart:57-65`), and a social sign-in can still leave one (`backend/lib/src/auth/auth_repository.dart:606-611`). An e-mail code there opens another account, so T4's usual advice would do harm. Question 407 |
| Delays | the three things T3 can wait for, two of them at once included | the Pro text knew one, the suspended salon |
| A dispute is judged for itself | new rule | decision 394 makes a dispute stop an erase |
| The case record | « no number »; no « access removed » path; no salons | nothing of the kind exists for a client |
| Once, before the first case | folder, deploys, published text; the three mailbox checks are carried over | same mailbox, same domains |

**Steps**

| Step | Change | Why |
|---|---|---|
| 1 Receive | the folder; « Which account? » added | one address can hold a client and a Pro account, in two tables |
| 2 Sign in | the console's sign-in for the terminal's | no token to handle |
| 3 Locate | « Trouver par e-mail » for the `curl`; the salon-name search removed; the stops rewritten | see « What locates an account ». The stops for a salon member are replaced by those a client request can meet. A person who asks for a copy of their data is escalated, and gets no message from this procedure |
| 4 Challenge | unchanged | |
| 5 The owner's yes | bookings and open disputes checked in place of owned salons; a resolved dispute noted, never waited for; the « en-tête » is « pass » only | the header is a required part of the proof since 2026-11-17; « non lisible » no longer applies |
| 6 Run | the button and its password for the `curl` and its four values; the table follows the console's sentences | decision 388 and 393. The closed reason is « Demande vérifiée du client » (392) |
| 7 After no answer, or a 5xx | an erase « with no audit row » can no longer happen; « half done » is said | the identity and its line are one write (§3.7); the rest of the cascade is not |
| 8 Read back | two reads in the console, and no search of the name; the salon, slug and website checks removed | an erased client has no salon and no public page |
| 9 Reply | the address comes from T1's sent copy; no salon condition | the client's page is gone after the erase |

**Replies**

| Reply | Change | Why |
|---|---|---|
| T0 | « MyWeli » for « MyWeli Pro » | nothing else is specific |
| T1 | what is deleted and kept is a client's; the dispute sentences; « un compte MyWeli Pro … n’est pas concerné »; the link is fixed text | the page is already live, so the Pro text's « before S1 » variants have no object. The published page does not say that a dispute's record stays, so T1 says it before the person confirms |
| T2 | the salon sentence removed; « et pourquoi » for « et combien de temps » in the link line | the client page gives a reason for each thing kept, and a duration for one only (`web/app/suppression-compte/page.tsx:169-207`) |
| T3 | the client cancels, not the salon; three cases, by whether the person is suspended; a dispute variant, and a third for a booking and a dispute together; the « SUSPENDRE » offer removed | decisions 394 and 395. The third is whole, so that no promise of the bookings variant contradicts the wait for the dispute. The offer hid a salon, which a client does not have |
| T4 | Google and Apple named; the client's own path; « vérifiez que vous êtes dans le bon compte »; a second text for an unproven address | someone who lost the mailbox may still sign in with Google or Apple, and needs nobody's help. An e-mail code at an unproven address opens an empty account beside the real one |
| T5 | the client's paths; « l’adresse masquée » asked for in place of the salon's name; the pointer goes to the Pro page | a client has no salon to be found by |

---

## 11. The sign-off's questions, all answered (decisions 396–415)

**Answered on 2026-12-22, all 20 at once: « Approve as recommended ».** They are decisions 396–415 in
`docs/BACKLOG.md` §2, under the numbers they carry here. Each « Recommended » below is the answer.
Nothing here is open. Decisions 388–395, the scope, were answered before (§1.2).

1. **(396) Where do « Bannir » and « Réactiver » live?**
   - (a) On the client's page only. Costs one more click.
   - (b) On the list too, as today (`mobile/lib/screens/admin/admin_users_screen.dart:36-55`). Faster, but
     decided where neither the bookings nor the past suspension is visible.

   *Recommended: (a).*
2. **(397) Does « Réactiver » ask first?** Today it is one click with no question (same file, `:52-55`).
   - (a) Yes, a short dialog that recalls why the person was banned and says that they must sign in again.
   - (b) No. A slip lets a banned person back in, and only « Journal » shows it.

   *Recommended: (a).*
3. **(398) The reason of a ban.**
   - (a) Optional free text, 500 characters at most, with a line asking for no name, address or number. Risk:
     what is typed all the same stays in « Journal » with no duration set, even after an erase, as
     `/suppression-compte` says (`web/app/suppression-compte/page.tsx:198-206`).
   - (b) A closed list. Cleaner to keep, but there is no record of past bans in the repository to
     write the list from.
   - (c) No reason. The page could then never say why.

   *Recommended: (a). Decision 295 already accepted that these reasons stay, with no duration set.*
4. **(399) The sign-up date's words.**
   - (a) « Inscrit le » on the list and the page, where the page already says it
     (`mobile/lib/screens/admin/admin_user_detail_screen.dart:148`), and « Compte créé le » in the lookup, the
     sentence approved by decision 347.
   - (b) One wording everywhere, which changes an approved sentence or an existing one.

   *Recommended: (a).*
5. **(400) Clients' e-mails and phones, under the terms decisions 352 and 353 set for owners'?** That is:
   account matters only, no marketing; opening a client's page writes nothing in « Journal »; one admin
   password, no second factor.
   - (a) Yes. Risk: one stolen session reads every client's contact. It already can through the API, and now
     the list shows it. An erase asks the password again (decision 393); a read does not.
   - (b) Record each opening of a client's page. A trace, but a longer log, and the list would still escape it.
   - (c) Build the second factor first. The safest; it delays this round by a round.

   *Recommended: (a), and the second factor soon. The client app's Play form already limits these data to the
   app's functions and account management (`docs/design/play-store-forms.md:1256-1265`).*
6. **(401) Take the booking notes, the photo's address and the deposit proof's storage key out of the admin
   answers?** Nothing draws them. A note is free text and may hold health details.
   - (a) Yes. If support ever needs a note, it is a new decision.
   - (b) Keep them: the browser goes on receiving what nobody reads.

   *Recommended: (a).*
7. **(402) May a banned person whose account was erased come back?** The ban is a value on the account, and
   goes with it.
   - (a) Keep nothing. The dialog says so before the erase. Risk: erase, sign up again, and the ban is gone.
     The app does not offer it to a banned person, whose sessions end with the ban.
   - (b) Keep a list of blocked addresses. It keeps a person's address after we told them that it is deleted,
     and needs the policy and `/suppression-compte` changed first; another address walks around it.

   *Recommended: (a).*
8. **(403) The Pro erase button in this round?**
   - (a) Later, as B0.25, with the dialog built here: its reasons, case prefix and texts are given to it, so it
     is reusable by construction. Until then a Pro erase stays the terminal procedure.
   - (b) Now. A second irreversible button, its own refusals and its own server change (password, dispute) in
     the same round.

   *Recommended: (a).*
9. **(404) The case prefix `MWC-` and a « Suppressions clients » folder?**
   - (a) Yes. `MWP-` stays Pro's, and neither server route takes the other's number.
   - (b) One prefix and one folder for both. Less to set up; two procedures to confuse.

   *Recommended: (a).*
10. **(405) For a test account of ours, does the dialog still ask for the address and the password?**
    - (a) Yes. Only the case number goes. Costs a minute per account.
    - (b) No. That is the path where a wrong list nearly erased two real accounts (`docs/LAUNCH.md:310-316`).

    *Recommended: (a).*
11. **(406) Does « Journal » open a client's page?** Today it prints a type and an id
    (`mobile/lib/screens/admin/admin_audit_screen.dart:124-129`).
    - (a) For lines about a client only, and not for an erase, which has no page left.
    - (b) For every kind of line: each needs its own page and its own « gone » state.
    - (c) Not now.

    *Recommended: (a).*
12. **(407) An account whose address nobody proved: refuse the erase asked by support?**
    - (a) Yes. The address does not prove who asks. The person can still delete the account themselves, **but only
      through Google or Apple**: an e-mail code at that address opens a new, empty account and takes the address
      off this one (`backend/lib/src/db/postgres_auth_repository.dart:159-176`). T4's second text tells them so. An
      account with neither Google nor Apple can then be deleted by nobody (§12). A test account of ours is still
      allowed. How many such accounts exist was not read.
    - (b) No. Someone who receives mail at an address typed by a stranger could erase that stranger's account.

    *Recommended: (a).*
13. **(408) The stores' review account.**
    - (a) The server refuses to ban it, always, and refuses its erase from the console. The console greys both
      and says why. Cost: the written way to close that account for good stops working. It is « remove the code
      and deploy, then « Bannir » », and the ban is what ends the sessions already open
      (`docs/design/client-review-account.md:253-255`; `docs/BACKEND.md` T90). Without it, a phone signed in with
      that public code stays signed in up to 90 days without use, one year at most
      (`backend/lib/src/auth/auth_repository.dart:108-111`).
    - (b) The same, but the server refuses the ban only while the account's code is set (`DEMO_CLIENT_CODE`).
      Once the code is removed, no reviewer depends on the account, and the ban goes through. The console's
      button stays grey in both cases; the closing's ban becomes one call from the owner's terminal, and the
      closing text is corrected in the same PR.
    - (c) Mark it only. A ban by mistake locks the stores' reviewer out, because a new sign-in leaves the status
      as it is.

    In all three, « Supprimer mon compte » in the app keeps working on it, so that a reviewer can test it: the
    account is made again at its next sign-in (`backend/lib/src/auth/demo_client_seam.dart:16-17`).
    *Recommended: (b).*
14. **(409) A second dispute on a booking that already has an open one.** Today it is created
    (`backend/lib/src/admin/dispute_service.dart:35-50`).
    - (a) Refuse it, and link to the open one. The reason just typed is not kept, and the dialog says why.
    - (b) Create it: two cases for one booking, and an erase then waits for both.
    - (c) Return the open one as if it were new: the typed reason disappears without a word.

    With (a) comes one addition to decisions 390 and 391: the dispute marks and their links are drawn on the
    **salon's** page too, not only on a client's, so that the refusal can be foreseen there as well (§1.2).
    Without it, that page keeps « Ouvrir un litige » alone, and a refused one links to the open dispute.

    *Recommended: (a), with the marks on both pages. A resolved dispute does not block a new one.*
15. **(410) Names and phones typed in the search still travel in the web address,** and stay 30 days in the
    host's request log. The policy says so, « e-mail » included
    (`web/app/politique-confidentialite/page.tsx:93-99`).
    - (a) Accept for this round. E-mails leave the search (decision 389); names and phones stay as published.
    - (b) Send every search in the request's body. Nothing personal in the log any more, but the lists and
      their routes all change: its own round.

    *Recommended: (a).*
16. **(411) A small text PR on the published pages.** Three things are true, or become true, and are not
    written there:
    - **A dispute's written record stays** after a deletion (its reason, its resolution, its dates), while the
      deposit capture goes. `/suppression-compte` lists what is kept and does not name disputes
      (`web/app/suppression-compte/page.tsx:169-207`).
    - **A deletion made by support waits while a dispute is open** (decision 394). The policy promises the
      support path « aux mêmes conditions que si vous la faisiez vous-même », and gives « une seule
      condition », the upcoming bookings (`web/app/politique-confidentialite/page.tsx:350-361`). From this
      round on that is no longer exact.
    - **Our team can open a client's account and see its bookings.** The policy names our team for searches,
      for a deposit proof in a dispute and for logged decisions, not for this.

    **The second is not optional.** It is what makes decision 394 true in public: without it the policy
    promises « une seule condition » while the console applies two, every request that meets an open dispute is
    escalated for ever, and T1 links to a page that contradicts it. So the web PR exists in every case, its
    sentences shown to you before it is built, the pages' common date moved, merged outside any store review of
    these pages and **before the console's deploy** (§9 step 6). The choice is about the two others: (a) the
    three together; (b) the wait and the record that stays, not the sentence on our team; (c) the wait alone:
    T1 says that the record stays, to the few people who write to us, and nobody else reads it.

    *Recommended: (a).*
17. **(412) The app's and the site's own deletion while a dispute is open.** Decision 394 leaves it as it is and
    files the gap. Its item, B20.4, is written word for word in §13, with the question it will ask you when it
    is planned: make the person wait, as the console does, or keep the proof aside until the dispute is
    resolved.
    - (a) File it as written, and answer its question when it is planned.
    - (b) Answer its question now. It changes nothing in this round.

    *Recommended: (a).*
18. **(413) The procedure of §10 and its replies: approve as written?** The new choices in it:
    - an exact address is the only thing that finds an account;
    - an unproven address gets no challenge; when it is the sender's own, T4's second text answers the same day,
      which tells the reader of that mailbox that an account carries the address (§10.1);
    - T4 asks everyone to check that they are in the right account before deleting it;
    - T3 offers a suspended person either a reactivation decided by you, or the wait until the last booking;
    - T3 tells a person that a « réclamation » is open, never by whom or about what; when a booking is to come
      as well, a third variant waits for both and does not offer the person's own deletion;
    - a resolved dispute never delays an erase;
    - T1 tells everyone that a dispute's record stays.

    Options: approve; or name the lines to change. Any change after the copy into `DEPLOYMENT.md` is made
    there. *Recommended: approve.*
19. **(414) Every sentence marked « new » in §2.16: approve, or change which?** Two need care.
    - **S75**, the refusal of an erase for upcoming bookings. A salon can refuse a booking that is still
      waiting; it has no way to cancel one it confirmed
      (`backend/lib/src/appointments/pro_appointment_service.dart:48-54`, `:112-119`). Only the client can.
      (a) As §2.16 has it: « Effacement refusé : {N} rendez-vous à venir. Le client peut les annuler. Le salon
      peut seulement refuser ceux qu’il n’a pas encore confirmés. » (b) Shorter, ending on « Seuls le client ou
      le salon peuvent les annuler. »: not exact, and it sends you to a salon that cannot help.
    - **S66** says that the deposit captures « sont supprimés ». The deletion of a file is attempted, not
      guaranteed, as the public page says (`web/app/suppression-compte/page.tsx:134-139`). (a) Keep it short:
      the public page and T1 carry the reserve. (b) Add the reserve to the dialog, which is already long.

    *Recommended: approve all, with (a) for both.*
20. **(415) What comes next?** Decision 378 set the order: the salon's page, Clients, the dashboard,
    « Abonnements » before the first trial ends, about 2027-02-23.
    - (a) Keep it: the dashboard, then « Abonnements ».
    - (b) « Abonnements » first, if this round ends late: it is the one with a date.

    *Recommended: (a), and (b) if the dashboard has not started by the end of January 2027.*

---

## 12. Named limits (known, accepted, written down)

**Not done in this round, and why:**

- **MyWeli cancels nobody's booking** (decision 395). When a booking blocks an erase, only its client can
  cancel it. The salon can refuse one it has not confirmed; for a confirmed one it has only « Terminé » and
  « Non présenté », which would record something false.
- **`DELETE /me` during an open dispute is unchanged** (decision 394). A client who presses « Supprimer mon
  compte », in the app or on the site, still destroys the deposit proof of an open dispute: the cascade asks
  about upcoming bookings only (`backend/lib/src/privacy/user_erasure_service.dart:127-135`, `:160-168`,
  `:190`). So the console waits, and the person it makes wait can sign in and do it at once. Filed as its own
  BACKLOG item by the PR that carries this spec: B20.4, worded in §13 (question 412).
- **No Pro erase button** (question 403), no internal notes, no « last activity », no app version, no reviews
  by client.
- **People without an account are not here.** A booking that a salon entered itself belongs to no client
  account, does not show on a client's page, does not block an erase and is not touched by one.
- **The client's own app can show more than the console.** When a phone is proven, a client also sees the
  salon-entered bookings made to that number (`backend/routes/appointments/index.dart:102-116`). The console
  does not. No client can prove a phone today, since codes by SMS are off.
- **No CSV and no bulk copy** (decision 343), **no « Écrire »** (354), **no second factor** (352), no pager on
  « KYC », « Avis » and « Litiges ».

**The erase itself:**

- **It is not one transaction.** The identity and its « Journal » line are one write; the steps before are not.
  A failure in the middle leaves a live account already without its devices, favourites, or its name on its
  bookings. A second try finishes it, except for files: their addresses are cleared as they are read, so a file
  that the first try failed to delete is found by nobody (`user_erasure_service.dart:178-191`). A deposit
  capture left that way sits in a private store under a random name. A review photo left that way is public to
  whoever has its address.
- **A booking or a dispute created during the erase** passes behind the checks. The window lasts from the check
  to the last step. It was not measured: short when storage answers, up to 5 seconds a call when it does not
  (`user_erasure_service.dart:18-22`). The booking stays in the salon's day without a name; the dispute loses
  its proof.
- **The console stops waiting after 30 seconds** (`mobile/lib/core/net/network_limits.dart:22-24`), and the
  server may still be working. The page says so. Confirming again is safe.
- **Five wrong passwords block the console's sign-in for 15 minutes,** for the only admin, whether they were
  typed in the erase dialog or at the sign-in. Chosen: a counter apart would give a stolen session five fresh
  tries (`backend/lib/src/admin/admin_auth_repository.dart:222-227`). So anyone who holds a live admin session,
  without the password, can lock the admin out for 15 minutes at a time.
- **A password over 72 characters can sign in and cannot erase.** The console cannot set one; only the first
  password, set by the environment, could be that long (§6.3). The way out is to change it in the console.
- **The typed address protects from a slip, not from an attacker.** The page shows it. What stops a stolen
  session is the password.
- **The server does not see the proof of identity.** It checks the shape of a case number, not that the case
  exists. The procedure is what stands between a forged request and an erase.
- **A server rolled back between the page's read and the click** would run the old erase, with no address, no
  dispute check and no password. The console greys the button when the page came from an older server; it
  cannot know about a rollback that happens after. Hence §9's rule: the console is rolled back first.
- **An account with no e-mail on file cannot be erased from the console.** Such accounts can exist: a Google or
  Apple sign-in whose address is already held elsewhere gets an account without one
  (`backend/lib/src/auth/auth_repository.dart:606-619`). Its holder deletes it from the app or the site.
- **An account whose address was never proven is erased by its holder only, through Google or Apple** (question
  407). An e-mail code at that address does not open it: it opens a new, empty account and takes the address off
  the old one (`backend/lib/src/db/postgres_auth_repository.dart:159-176`, `:201-210`), which the console can then
  not erase either. T4 warns; it cannot prevent it. An account with neither Google nor Apple nor a proven address
  can be deleted by nobody: sign-in by SMS is off. How many there are was not read.

**What an erase leaves behind:**

- **The bookings,** without name, phone, notes or proof, still under the old account id
  (`backend/lib/src/db/postgres_appointment_repository.dart:505-522`). In the product that id names nobody any
  more, but it still ties that person's past bookings to one another.
- **The reviews,** without name or photos, with their own text. A review in which the author names themselves
  keeps that name.
- **The salon's card,** without name or phone, with the tags and notes the salon wrote, which are free text.
- **What the salon entered itself:** bookings and cards typed with a name and a number.
- **A dispute's record:** its reason and its resolution, both free text, its dates, and its lines in
  « Journal » (`backend/lib/src/admin/dispute_service.dart:38-50`, `:109-122`). Nothing in the erase touches
  them. A name typed there stays. Its deposit capture goes, **a resolved dispute's included**: decision 331 keeps
  that proof readable once the dispute is resolved, and the erase removes it all the same, as it does today.
- **« Journal »:** the erase's line (the account id, the reason's code, the case number), and the earlier ban's,
  with its written reason. No duration is set (decision 295).
- **The refusal to be contacted again,** kept so that it goes on protecting the person, and the message log, 90
  days once sending is on; it is off today.
- **The host's request log,** 30 days: the account id in the page's address, and any name or phone searched.
- **The database's backups.** An erased account is still in them until they expire: 7 daily copies and 7 days of
  history, as `docs/DEPLOYMENT.md:66-67` says. No published page states it; B0.28 is the item for it.
- **The mailbox thread and the case record,** which the owner keeps. How long is not decided. **Together with
  « Journal » they name the person again:** the thread holds the address and the case number, the erase's line holds
  that number and the old account id, and the bookings and the dispute stay under that id. For an erase made on
  request, the history is therefore anonymous in the product only, for as long as the thread or the record is kept.
- **An access token issued before the erase** is not recalled: it lives 15 minutes at most. The sessions
  themselves go with the account (`backend/lib/src/db/migrations.dart:40-47`).

**Bans:**

- **« Déconnecté de tous ses appareils » is true within 15 minutes.** A token issued before the ban still works
  until it expires (`backend/lib/src/admin/admin_user_service.dart:124-129`). In that time the person can still
  act in the app, and delete the account.
- **A ban's written reason has no duration and survives the erase** (question 398). S54 warns; the older lines
  are not cleaned.
- **A ban made directly in the database** has no line in « Journal »: the page says « Date et motif non
  disponibles. » (S33).
- **An erased ban is a lifted ban** (question 402).
- **A ban leaves the upcoming bookings in the salons' days,** and nobody tells the salons.
- **The stores' review account** cannot be banned from the console, by mistake or on purpose; the ban that
  closes it for good is one call from the owner's terminal, once its code is removed (question 408).
- **To let a banned person cancel, they must be reactivated,** and a reactivated person can also book. The console
  does not ban them again by itself.

**What the published pages say, and do not say:**

- `/suppression-compte` says that deposit captures are deleted, at best effort
  (`web/app/suppression-compte/page.tsx:134-139`), and that a ban's or a deletion's trace stays, with its
  reason (`:198-206`). **It says nothing about disputes:** neither that an open
  one makes support wait, nor that the record of one stays. The first must be live before the console (question 411).
- The policy says « une seule condition » for a deletion, and « aux mêmes conditions » for one made by support
  (`web/app/politique-confidentialite/page.tsx:350-361`). Until question 411's text is live, decision 394 makes that inexact for a client with an open
  dispute.
- The policy does not say that our team can open a client's account and see its bookings (question 411).

**The list and the page:**

- **« Annulés » does not say by whom.** A client's cancellation and a salon's refusal are stored alike
  (`backend/lib/src/appointments/appointment_lifecycle_service.dart:53-55`;
  `backend/lib/src/appointments/pro_appointment_service.dart:48-54`).
- **The three counts are facts, not a judgement.** « Absences » is what salons marked; a client can contest it.
  There is no rate, no colour, no sorting, and no salon receives them: the policy says « aucun profilage, aucun
  score » (`web/app/politique-confidentialite/page.tsx:64-67`).
- **A past booking nobody closed** sits under « Passés ou annulés » and in none of the three counts: only the salon
  closes a booking.
- **At most 20 bookings per section.** The total is shown; the rest is not reachable from this page. An open
  dispute outside the 20 is listed all the same (S48); a **resolved** one is not.
- **A phone is what the client typed.** The page says « Numéro non vérifié » where that is so.
- **Two clients who sign up while the admin turns the pages** can shift a row from one page to the next. The total
  and « Rafraîchir » correct it.
- **A page left open shows what it read.** Nothing is pushed to it.
- **Names and phones typed in the search** are in the logged address for 30 days (question 410).
- **Reading a client's page leaves no trace** (question 400).

**The procedure:**

- **It has never been used.** The repository records no client request to support. The first case will test it.
- **Whoever reads the mailbox can confirm.** Accepted, as for Pro.
- **A person who lost the mailbox, Google and Apple cannot have the account erased.** Accepted: the alternative is to
  erase on somebody's word.
- **T3 left without an answer has no end.** As in the Pro procedure, the confirmation stays good for its case; the
  owner closes an abandoned case and writes it down.
- **It gives no copy of the data** to someone who cannot sign in, and promises none.
- **The sender's own mailbox learns whether an account carries its address,** the same day, by T1, T4's second text
  or T5. Accepted: whoever reads it could already learn it from T1 (§10.1).
- **It tells a person that a dispute exists.** T3 goes only to the proven address, and says no more than that. A person
  so told can still press « Supprimer mon compte », which does not wait (B20.4).
- **A session on the owner's computer could still see the screen.** « Where » is a habit, not a lock.

**Not checked for this spec:**

- In production: how many clients exist, how many have no address or an unproven one, whether any booking has two
  open disputes, and whether any client's dispute is open today.
- Whether Apple still forwards mail to a hidden address after the revocation (T2), and the header of a reply that
  comes through Apple's relay (the proof).
- How the three « new messages in one thread » look in mailboxes other than Outlook.
- The law of Côte d'Ivoire on personal data. Nothing here is legal advice, and no delay above claims to be a legal one.

---

## 13. Definition of done

- [ ] `dart analyze` 0 · `flutter analyze` 0 · format clean · full suites green, one at a time (§8).
- [ ] The required negative tests of §8.4 pass, and each fault of §8.7 was seen red once on committed work.
- [ ] The contract, `web/lib/api/schema.ts`, and every document §5.1 lists, updated in the PR that changes them.
- [ ] Goldens authored on Linux; every changed image looked at.
- [ ] The client procedure in `docs/DEPLOYMENT.md`, as approved.
- [ ] The published pages' text live before the console's deploy (question 411).
- [ ] Each deploy read back as §9 says before it is called live, the owner's counts and look included.
- [ ] A roadmap entry per PR; this spec's status updated; BACKLOG B20.3, and the two items below filed by the PR
      that carries this spec.

**The two items, word for word,** for batch 20 of `docs/BACKLOG.md`, whose last item today is B20.2
(`docs/BACKLOG.md:1374`). If a number is taken by then, the next free one is used, here too.

> - **B20.4 A person's own deletion destroys the proof of an open dispute (P2 · M · decision 394).**
>   « Supprimer mon compte », in the app and on the site (`DELETE /me`), checks upcoming bookings only
>   (`backend/lib/src/privacy/user_erasure_service.dart:127-135`), then clears the deposit capture's key and
>   deletes the file (`:160-168`, `:190`), a booking with an open dispute included. The console's erase waits for
>   the dispute (B20.3); this one does not, so the person the console makes wait can do it alone at once. Rare: it
>   needs an open dispute and a deletion in the same days. How many disputes are open was not read.
>   **Question for you, when it is planned:** (a) the deletion waits, as the console's does: one rule everywhere,
>   but the person cannot leave until MyWeli resolves the dispute, so the app, the site and the two published pages
>   must say it, and a dispute needs a time limit; or (b) the deletion goes through and the proof is kept aside, tied
>   to the dispute alone, until it is resolved, then deleted: the person is never held, but we keep a file we say we
>   delete, so the pages change too, and it needs a place to store it. *Recommended: (a), with a time limit on
>   disputes, unless a store refuses a deletion that waits on us.*
> - **B20.5 Remove `recentAppointments` from the client's and the salon's admin answers (P3 · S).** A legacy key, kept
>   by B20.3 for the console in production before it. A small backend PR, once the new console has been live and no
>   rollback of it is in view: the key, its schema `AdminRecentAppointment`, its reads and its tests go
>   ([admin-clients-page-erase.md](admin-clients-page-erase.md) §9 step 10). Then a production deploy, on your yes.

## 14. As built: where the backend half differs from the text above (2026-12-22)

The text above is what the owner approved, and it stays as written. The backend was built from it the same day.
Each difference below was forced by the code as it is, or found by one of the three reviewers of the build; none
changes a decision. The contract (`docs/api/openapi.yaml`) and the threat model (BACKEND.md §7) say what is built.

**What an admin or the console can see**

- **The ban can answer 400 `invalid_input`**, and so can the opening of a dispute: a reason holding the character
  U+0000 is refused before anything is touched (§3.5 and §3.9 name no such code). Postgres refuses that character
  in a text, so the audit line would have failed after the devices were removed. An address holding a control
  character is `invalid_input` too, in the lookup and in the erase (§3.4, §3.7). The console PR needs a sentence
  for `invalid_input` on the ban.
- **The password's limit is 72 bytes of UTF-8, not 72 characters** (§3.7 check 3, §6.3). bcrypt takes bytes, and
  past 72 its package throws an error that quotes the password. The same guard now covers the admin sign-in and
  `POST /admin/auth/password`, which had that flaw before this round.
- **`future_bookings` can, very rarely, carry an empty list and `total` 0** (§3.7 check 8). It needs a booking
  made after check 8, seen by the erasure's own check, whose hour then passes before its list is read, twice in a
  row: the erasure is asked once more first.
- **A try at the password is counted before it is compared** (§5.1 counted a failure after). Requests sent
  together were all compared before any was counted, and this route has no per-IP limit. Now five at most are
  compared, whatever arrives at once (`LoginThrottle.takeTry`). Consequence: when the counter cannot count, the
  right password is refused too (503 `throttle_unavailable`). The sign-in and the password change still count
  after comparing, behind their per-IP limit: filed as B20.6.
- **`AdminBooking` declares both `salon` and `client`, neither required** (§3.11 wants every key that is always
  sent to be required). One schema serves two pages, and each sends exactly one of the two; the contract test pins
  which. `AdminBookingSalon.timezone` is nullable.

**What only the code sees**

- **More transactions run again after a deadlock than §5.1 names:** the phone-code sign-in, the session renewal
  and the opening of a dispute, beside `deleteUser`. The new order of locks (the account, then its codes) made
  each a possible victim, seen with Postgres's `40P01`. A sign-in that read an account erased before its session
  was written is run again too (`23503`), and finds no account.
- **The e-mail code is deleted under the lower-cased address**, in both stores. Codes are kept lower-cased; an
  address stored with capitals left its code behind.
- **« A ban and a sign-in at once: no session left » (§8.2) is not what the code guarantees**, and §5.1 says to
  leave that transaction as it is. A sign-in that read « active » and commits after the ban leaves its row. That
  row is refused at the next renewal, and « Réactiver » deletes it. The tests assert that.
- **Every audit line is dated by the moment it is written**, no longer by the start of its transaction: a ban that
  began first and got the account second would have been dated before the lifting it follows.
- **The two pages read two things at a time**, not all at once: an instance has four database connections. The
  number of reads is unchanged: nine store calls for a client's page, six for a salon's bookings (§7 says
  « queries »; one of those calls, the salons by id, is up to three statements, still a fixed number).
- **The totals are one read of filtered counts**, not a grouped read (§5.1).
- **The new database tests create and drop their own database** (§8.2 says the shared one): another test file
  empties the shared tables.
- **The erase's service tests are in `backend/test/admin/admin_user_erase_test.dart`** (§8.1 names
  `admin_user_test.dart`).
- **The review account: « four capabilities », five places in the code**; the address change is one capability
  refused in two methods (§5.1).

**In the documents**

- **The copy of §10 in DEPLOYMENT.md** has the code references this build moved corrected, « § » written
  « spec § », and the two paragraphs before §10.1 (« Two words », « When it can start ») reworded into its
  header, so that the copy says by itself that the button is not live yet.
- **T83 of BACKEND.md changed too** (§6.1 does not name it): it said that a stolen admin token could already
  erase a client, which is no longer true.
- **`client-review-account.md` gives the closing ban as a command**, built from DEPLOYMENT.md's `adm`. It was run
  against no server.

**Found and not changed here** (BACKLOG B20.6): the admin sign-in's and the password change's counting; a Pro
or an admin session renewed at the instant its account is deleted can still answer 500; an `ADMIN_PASSWORD` over
72 bytes makes the server stop at start with an error that quotes it; U+0000 in a dispute's resolution answers
500, nothing written.

## 15. Question 411's sentences, as the owner approved them (2026-12-23)

Shown to the owner on 2026-12-23, before anything was built, and approved with « Approve all three ». The
public word is « réclamation », the one of the reply T1 (§10.3); the console's word stays « litige ».

**1. The wait** — `/politique-confidentialite`, « Vos droits », the paragraph on a deletion asked from support,
after « aux mêmes conditions que si vous la faisiez vous-même. »:

> Une différence : si une réclamation est en cours à propos de l’un de vos rendez-vous, nous attendons qu’elle soit close avant de supprimer votre compte.

The paragraph after it said « Une seule condition », which is now true only of a deletion the person makes
themself. It reads: « Pour le faire vous-même, une seule condition : annulez vos rendez-vous à venir avant… ».

**2. A dispute's record stays** — `/suppression-compte`, the last item of « Ce qui est conservé, et pourquoi »:

> **Si une réclamation a été ouverte à propos de l’un de vos rendez-vous**, sa trace écrite est conservée : son motif, sa résolution et ses dates. La capture d’acompte qui l’accompagnait est supprimée avec votre compte. Aucune durée de conservation n’est fixée à ce jour.

**3. What our team can see** — `/politique-confidentialite`, « Les données que nous traitons », after
« Votre acompte »:

> **Votre compte, vu par notre équipe** — pour répondre à une demande que vous nous adressez, traiter une réclamation ou appliquer nos conditions d’utilisation, notre équipe peut consulter votre nom, votre adresse e-mail, votre numéro, la façon dont vous vous connectez, la date de création et l’état de votre compte, ainsi que vos rendez-vous : leur date, leur salon, leur état et leur montant.

What they do and do not say:

- **Sentence 1 is about a deletion made by support only.** `DELETE /me` does not wait on a dispute (B20.4), and
  the page does not say that it does. `web/tests/legal.test.tsx` goes red when the console's erase stops
  refusing `open_dispute`, and when the person's own deletion starts to: either way the sentence is to be read again.
- **Sentence 3 lists what the server sends**, and makes no promise about what the team cannot see. The same
  test reads the keys of `AdminUserService._row` and of a booking in `admin_booking_views.dart`: a key added to
  either turns it red. It cannot see a key added to the page's answer outside those two maps; the server's
  contract test pins the whole answer.
- **One word left as it was:** the policy says « en cas de litige » about the deposit proof, and
  `/pro/suppression-compte` says « litige » to salons. Neither is changed here.
- **The pages' common date** (`LEGAL_UPDATED_AT`, and the manifest's copy) is the merge day.

## 16. As built: where the console half differs from the text above (2026-12-23)

The text above is what the owner approved, and it stays as written. The console was built from it on 2026-12-23, by
six builders in order, then read by three reviewers (18 findings, all confirmed and fixed, each with a test seen
red). Each difference below was forced by the code as it is, by §14, or found by a reviewer; none changes a
decision, and no French sentence was invented.

**Two states §2.16 had no sentence for**

- **An erase refused for bookings to come, with a total of 0** (§14: their last hour passed during the request).
  As first built, the console drew S75's « several » form with the number sent, « Effacement refusé : 0
  rendez-vous à venir. … »: true to the server's answer, and confusing. The owner chose a sentence of its own on
  2026-12-23 (**decision 422**): **S111**, added to §2.16's table. It is said alone, with no number and no list,
  and for a banned client too, since nothing is left to cancel. The password is emptied as after every refusal,
  and a second press is judged anew.
- **A section whose total is above 0 and whose rows cannot be read** says S84's « Une erreur est survenue.
  Réessayez. », since « Aucun rendez-vous à venir. » would be false. Today's server never sends that. The owner
  was told on 2026-12-23 and asked for no change; no decision is recorded for it.

**What an admin sees**

- **A ban or a dispute refused as invalid** (400 `invalid_input`, §14) reads « Données invalides. », inside its
  dialog.
- **« Effacer le compte » is also refused by the store itself** when the page it holds has no `bookings`
  (§3.12 disables only the button): a page read again under an open dialog can show an older server. It says S62
  inside the dialog, and sends nothing.
- **After the server's « Ce n’est pas l’adresse de ce compte. »** the typed address is no longer compared with
  the page's own: the page's is the old one, and the right one could otherwise never be sent.
- **When the reason changes, the case number typed is dropped**, and « Effacement refusé pour ce motif. » leaves
  with the reason it was about.
- **S77 with a list the console cannot read** says « un litige »: the server refused for at least one.
- **An older server:** no line about a ban, a banned client included, and no mark at all, since it sends neither
  `lastSuspension` nor `signInMethods`. S33 would present its silence as a lost record.
- **A client of a kind this build does not know** is drawn « — », with no link. « Compte effacé » would be
  invented.
- **A dispute whose status is unknown** keeps a pill « — » that opens it; a second one is the server's to refuse.
- **S41 is not said for one row out of several**: « Les 1 premiers » is not French. It needs unreadable rows.
- **« Journal » reads itself again on the way back from a client's page** (§2.13 does not say so): a ban or an
  erase done there has its line. « Cible » wraps on every line, not on a client's alone.
- **The salon's hours take the salon's own time zone from its first read**, and from the second one only when the
  first has none: the bookings do not wait for the validation's read, which may fail.
- **On « Retour » to a page drawn again from nothing**, the focus goes to the link that opened the other page
  when it is still shown, else to the client's card, or to the salon page's first control (§2.15 names the link
  only).
- **The console's menu is a Tab group of its own, on every page**: Tab goes through the whole menu, then the
  page. Before, it went by height on the screen and wove the two.
- **« Told at the next sign-in » (S83) is kept in memory only.** A tab reloaded before the next sign-in loses it.

**What only the code sees**

- **The password field is replaced, not only emptied**, after every answer that keeps the dialog: a text field
  keeps what it held for undo, and Ctrl+Z brought the password back. Seen in widget tests, not in a browser.
- **`EraseRefused` carries its `code`**, which decides where the focus goes; the case number has no server code
  of its own (`invalid_input`), so only the dialog checks its shape.
- **The four writes do not go through the service's shared readers**: those turn a save given up on
  (`no_answer`) into `network`, which here means that nothing left.
- **A second press for an action still out sends nothing** and answers « unanswered »; an erase answered by a 2xx
  other than 204 is « no answer »; an erase of a client the page already let go of answers « gone » without a
  request.
- **`AdminService` gains `sessionSerial` and `sessionIsOver()`**: the disputes store has no session of its own,
  and a write answered by something other than a 401 while another tab signed out is not heard otherwise.
- **Rows have keys and their own focus nodes** (`AdminRow`, `AdminStackedRow`), so that a record pushed down by a
  newer one keeps the focus §2.15 gives it; `AdminStackedTable` gains an optional spoken name per row (S108).
- **`AdminProfileCard` has a second constructor** for rows that hold widgets; the three callers that pass strings
  build the same tree. `AppTextField` gains `errorMaxLines` (S69 and S71 were cut after three lines in 360 dp at
  200 % text), beside the two options §2.17 names.
- **The fake server's refusal statuses are a hand copy** of the backend's `adminClientResponse`; no test compares
  the two.
- **No golden for the status, dispute and lookup dialogs**: seven new pictures, the list (table and blocks), the
  client's page (wide, narrow, banned) and the erase dialog (filled in, blocked). §8.5 asks for the erase dialog
  empty: it is drawn filled in, so that the case number's field, which a reason brings, is in the picture. That
  nothing is prefilled is a widget test's.

**Found and not changed here:** « Journal »'s top bar overflows at 840 dp and 200 % text (SYSTEM.md §21) and its
« Acteur » is still cut when long; a salon's page in two columns is heard bookings first; two bookings at one
salon give two links with the same name (§2.15 asks for the salon's name and for no two equal names); a failed
re-read of « Journal » on the way back says nothing.
