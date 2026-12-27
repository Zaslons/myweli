# The Clients list says which numbers are shared: a mark in the row, and a tab that lists those accounts

| | |
|---|---|
| **Module** | Admin console (Flutter Web, `mobile/lib/main_admin.dart`) and its API (`backend/routes/admin/`); `clients` |
| **Surfaces** | « Clients » (`/admin/users`): the row's contact cell and the tabs. On a client's page, one thing that is not seen: the count in its line is glued to the word after it, so the line can no longer break right after the number (§3.2). **Nothing else changes on a client's page; nothing in the two apps or on the website.** |
| **Status** | **Approved 2026-12-25.** The owner answered the eight questions of §0 with « Approve as recommended » (decisions 454–461). Written the same day on their « Write the plan », after their look at the console's new line: « it shows , but what do you think, maybe it would be good if it also shows in the client list directly ? ». Built in two steps, each its own pull request: B22.5 (the server), then B22.6 (the console). **Both are built (2026-12-25; §14 the server, §15 the console), merged and deployed the same day, and the owner has looked at the list: « It shows » (§16).** |
| **Owner** | the project owner: the answers of §0, each merge, the backend deploy, the console deploy |
| **Last updated** | 2026-12-25 |
| **PRD ref / phase** | §11.4 (FR-WEB-AD-*) · V1 |
| **BACKLOG item** | Batch 22, B22.5 (the server) and B22.6 (the console) · decisions 454–461 (§0, answered 2026-12-25) |
| **ROADMAP entry** | [2026-12-25-admin-clients-shared-number-in-list-spec.md](../roadmap/entries/2026-12-25-admin-clients-shared-number-in-list-spec.md) · the server: [2026-12-25-admin-clients-list-shared-number-server.md](../roadmap/entries/2026-12-25-admin-clients-list-shared-number-server.md) · the console: [2026-12-25-admin-clients-list-shared-number-console.md](../roadmap/entries/2026-12-25-admin-clients-list-shared-number-console.md) · live: [2026-12-25-admin-clients-list-shared-number-live.md](../roadmap/entries/2026-12-25-admin-clients-list-shared-number-live.md) |
| **Earlier specs** | [phone-number-one-account.md](phone-number-one-account.md) §3.4 and §15 (the line on a client's page, B22.2; its §3.4 is what left the list out) · [admin-clients-page-erase.md](admin-clients-page-erase.md) §2.2, §2.15, §2.16, §3.1, §3.2, §7 (the list as built in round 3) |
| **Rules it follows** | [BACKEND.md](../BACKEND.md) §2, §3, §4, §7 (T17, T92) · [SYSTEM.md](SYSTEM.md) §3.2, §4, §11.2, §12, §13 · myweli-dev-guardrails · myweli-backend-guardrails · myweli-verification-guardrails |
| **Read at** | `main` `1afa7550` (2026-12-25) |
| **Governs** | `backend/routes/admin/users/index.dart` · `backend/lib/src/admin/admin_user_service.dart` (`list`) · `listUsers` in `backend/lib/src/auth/auth_repository.dart` and `backend/lib/src/db/postgres_auth_repository.dart` · `docs/api/openapi.yaml` (`GET /admin/users`) · `docs/BACKEND.md` §7 (T92) · `mobile/lib/models/admin_client.dart` · `mobile/lib/providers/admin/admin_users_provider.dart` · `mobile/lib/services/admin/admin_service.dart` (`clients`) · `mobile/lib/screens/admin/admin_users_screen.dart` · `mobile/lib/screens/admin/widgets/admin_client_contact.dart` · `mobile/lib/core/utils/client_labels.dart` |

**The marks.** **[O]** observed on 2026-12-25: read in the code at `1afa7550` at the place named, or
run here where the text says so (§8.3). **[I]** inferred from what was observed. **[U]** unverified: §11 says who can check it. No
production row was read for this plan, and nothing here was seen in a browser.

**Size.** One backend pull request of small to medium size (one query changed in each of the two
account stores, one parameter, the contract, tests on both stores) and its deploy; then one console
pull request of small to medium size (the row, a fourth tab, six sentences, two images) and its
deploy. No migration. No session reads production's database.

---

## 0. Questions for the owner

> **Answered on 2026-12-25: « Approve as recommended ».** Each recommendation below is the
> decision (454–461, in the order of the questions): the short words in the row; plain text, not a
> link; a fourth tab named « Numéro partagé »; sorted by number; the two sentences for an empty
> tab; the sentence for an older server; the server first, then the console, each step on the
> owner's word; and the three things that stay as they are.

### What is true today, in plain words

1. **A client's page says when its number is on other accounts** (live since 2026-12-25): « Ce numéro
   figure aussi sur 2 autres comptes clients. », with « Voir ces comptes ». **[O]**
2. **The list says nothing about it.** A row shows the name, the address, the number, « Numéro non
   vérifié » under a number nobody proved, the date and the status. **[O]**
3. **So nothing tells you which numbers are shared.** The search finds the accounts of a number you
   type. To learn *which* numbers are shared you must open clients one by one, which is what your
   look took. The earlier plan left the list out: it judged that the search already gives those
   accounts. That holds only once you know the number. **[O]**
4. **What production holds, from the counts read on 2026-12-24:** 11 client accounts, 7 with a
   number, and one number on three accounts. No other number is shared. **[O], on that day**

### The questions

1. **A mark in the row, under the number.** In the list, under the number and under « Numéro non
   vérifié » when that line is there:

   > « Aussi sur 1 autre compte » · « Aussi sur 2 autres comptes »

   - **(a) These short words.** *Recommended.* The row is narrow, and the page keeps the whole
     sentence.
   - **(b) The page's whole sentence**, « Ce numéro figure aussi sur 2 autres comptes clients. ».
     It takes two or three lines in a row.

   In both cases it is written in the same grey as « Numéro non vérifié », with no colour and no
   warning sign: a shared number is not a fault (a family shares a phone; a typed number proves
   nothing). A screen reader hears the page's whole sentence, which you already approved.

   The mark counts every other client account with that number, whatever its status. Under
   « Actifs », a row can say « Aussi sur 1 autre compte » while that other account is banned, and
   so is not in the tab on screen.

2. **The mark is plain text, not a link.** *Recommended: yes.* The whole row already opens the
   client's page, where « Voir ces comptes » is. A second link inside a row would need its own
   48-point target and would make every such row much taller.

3. **A fourth tab that lists only those accounts.** Beside « Tous », « Actifs » and « Bannis »:
   - **(a) Yes, named « Numéro partagé ».** *Recommended.* The tabs name clients: « Actifs » reads
     « clients actifs », and « Numéro partagé » reads « clients au numéro partagé ».
   - **(b) Yes, named « Numéros partagés »**, in the plural like « Actifs » and « Bannis ». It
     reads as a list of numbers, and the tab lists clients.
   - **(c) Yes, named « Même numéro ».**
   - **(d) No tab: the mark only.**

   Why a tab. The mark helps on the page of the list you are looking at. With a few hundred clients
   the shared numbers would be spread over many pages, and the mark alone would not find them. The
   tab lists every client, active or banned, whose number is also on another client account. The
   search still works inside it.

4. **In that tab, accounts with the same number sit next to each other.** *Recommended: yes*: the
   tab is sorted by number, then newest first. The three other tabs stay newest first. Without it,
   two accounts that share a number could be pages apart.

5. **What the tab says when no number is shared:**

   > « Aucun numéro partagé »
   > « Aucun numéro ne figure sur plusieurs comptes clients. »

   *Recommended: these two sentences* (a title and a line under it, like « Aucun client » today).

6. **What the tab says if the server is older than the console** (it can only happen if the server
   is taken back to an earlier version):

   > « Le serveur ne gère pas encore cette liste. »

   *Recommended: this sentence.* It follows one the console already has, « Le serveur ne gère pas
   encore cette recherche. ». Without it the tab would quietly show every client, which would be
   false.

7. **The order.** *Recommended:* the server first (its pull request, then its deploy, each on your
   word), then the console (its pull request, then its deploy, each on your word). The server
   change shows nothing by itself: what it does is first seen at your look, after the console's
   deploy. There is no change to the database's structure, and no session reads production's
   database.

8. **What stays as it is.** *Recommended: all three.*
   - « Voir ces comptes », on a client's page, still opens « Tous » searched on the number.
   - Nothing for MyWeli Pro accounts (your decision 433).
   - Nothing is done to an account because its number is shared: no ban, no block, no message.

---

## 1. Goal & scope

**Goal.** The console's team sees which client accounts share a number without opening each
client's page, and can list them together.

**In scope.**
- `GET /admin/users`: each row carries `phoneAlsoOn`; a new filter `phone=shared`.
- The console's list: one muted line in the contact cell; a fourth tab; its empty state; the
  « older server » state.
- On a client's page, one thing that is not seen: the count in its sentence is glued to the word
  after it (§3.2).

**Out of scope.**
- Anything else on a client's page. « Voir ces comptes » is unchanged (question 8).
- MyWeli Pro accounts (`provider_users`): nothing (decision 433).
- Any action tied to a shared number.
- A count on the tab. The tabs show none today **[O]**; the pager under the list gives the total.
- The seven decisions for the day SMS returns (B22.3).

**Fit.** Backend: `routes → services → repositories`, one rule on both account stores, the contract
in the same pull request. Console: `models → services → providers → screens`. No new layer, no new
component: `AdminSegmentedControl`, `AdminStackedTable` and the contact cell are reused.

---

## 2. What is true today

### 2.1 The server

- **The route** reads four parameters and no other: `status`, `q`, `page`, `pageSize`
  (`backend/routes/admin/users/index.dart:9-18`). `pageSize` is clamped to 1–100, default 20. **[O]**
- **An unknown parameter is ignored**: nothing reads it. **[O]** So today's server, asked for
  `phone=shared`, answers the whole list.
- **`status` is not checked**: it goes into `status = @status`
  (`backend/lib/src/db/postgres_auth_repository.dart:870-873`), so an unknown value answers an empty
  list with `200`, though the contract lists two values. **[O]** for the code, **[I]** for the answer.
- **The list makes one store call, two queries**: a count, then the rows, `ORDER BY created_at DESC,
  id COLLATE "C" DESC` (`postgres_auth_repository.dart:862-908`). A test holds the list to that one
  call (`backend/test/admin_user_test.dart:351-352`), and the round-3 spec gives its budget:
  « `GET /admin/users` | 2 | 2 | 100 rows » ([admin-clients-page-erase.md](admin-clients-page-erase.md) §7). **[O]**
- **A row has eleven keys**, built by `_row` (`admin_user_service.dart:422-439`), which three answers
  share: the list, the page, and the answer of a ban or of its lifting. **[O]**
- **The page's count** is `othersWithPhone` (`postgres_auth_repository.dart:639-653`): `count(*)` of
  the rows of `users` whose `phone_number` equals this one and whose id differs. `users` holds client
  accounts only; Pro accounts are in `provider_users`. Banned accounts count; the review account
  counts; an erased account's row is deleted (`DELETE FROM users`, `:728`), so it stops counting. **[O]**
- **Equal numbers are equal strings.** A profile saves a number only in its canonical form, `+` and
  digits (`isValidPhoneNumber`, `backend/routes/me/index.dart:54`), and an empty one is stored as no
  number (`postgres_auth_repository.dart:631`). Two other places write a number: the review
  account's own, a constant in the code, and the sign-in by phone code, which is closed. **[O]**
  Whether every row already stored is in that form: **[U]**.
- **The index** `users_phone_number_idx` on `users (phone_number) WHERE phone_number IS NOT NULL`
  exists since migration `0022` (`backend/lib/src/db/migrations.dart:532-533`). It is not unique. **[O]**
- **Three places say the list must not carry the count**: the contract (« Not in the list's
  rows. », `docs/api/openapi.yaml:6296-6297`), a test (« not in the list's rows, nor in the answer
  of a ban », `backend/test/admin_user_test.dart:404`), and
  [phone-number-one-account.md](phone-number-one-account.md) §3.4. **[O]** Each changes with this plan.
- **Who may ask.** `/admin/*` answers `401 unauthorized` without a valid token and `403 forbidden`
  to a client's or a Pro's token, before the route runs (`backend/routes/admin/_middleware.dart:38-50`).
  Reading the list is not written to the admin journal; only changes are. **[O]**

### 2.2 The console

- **The tabs** are one `AdminSegmentedControl` with `['Tous', 'Actifs', 'Bannis']`, inside a
  sideways scroll (`mobile/lib/screens/admin/admin_users_screen.dart:276-283`). A tab is a value of
  `AdminUsersTab`, which carries a `status` and nothing else
  (`mobile/lib/providers/admin/admin_users_provider.dart:16-25`). Labels and tabs are matched by
  position. The Salons list already has four tabs in the same control
  (`admin_providers_screen.dart:296-311`). **[O]**
- **Changing tab** empties the rows, goes to page 1 and keeps the search
  (`admin_users_provider.dart:145-149`, `:199-210`). **[O]**
- **The request**: `/admin/users?page=…&pageSize=50`, plus `status` and `q` when set
  (`mobile/lib/services/admin/admin_service.dart:378-392`). **[O]**
- **The contact cell** (`mobile/lib/screens/admin/widgets/admin_client_contact.dart`) draws, in this
  order: the address or « Pas d’e-mail »; the number or « Pas de téléphone »; « Numéro non
  vérifié » in the muted style; the marks « Relais Apple » and « Compte de revue ». One copy button
  stands beside the whole cell. **[O]**
- **Every string the cell draws is declared for measuring** (`cellTexts`, `:64-97`): the table stays
  a table only while each declared string fits its column; one that does not turns every row into
  blocks. A test fails when the drawn strings and the declared ones differ
  (`mobile/test/widget/admin_users_screen_test.dart:220-235`). **[O]**
- **The cell is read as one sentence** (`sentence`, `:48-60`); what it draws is not read again. **[O]**
- **The model ignores a key it does not know** (`mobile/lib/models/admin_client.dart:79-99`). **[O]**
  So today's console, on a server that sends one key more, shows what it shows today.
- **One class is three answers.** `AdminClient` is, in its own words, « a row of the list, the head
  of its page, and what a ban or a reactivation answers » (`admin_client.dart:36-37`). The page's
  count lives beside it, in `AdminClientDetail` (`:174`), and survives a ban because `withStatus`
  keeps it (`:205-213`); a test holds that (`mobile/test/unit/admin_client_model_test.dart:225-232`). **[O]**
- **A failed read keeps the rows it finds on screen.** With rows held, the list's store puts a
  failure aside (`refreshError`) and the rows stay; the failure state is drawn only with no row
  (`admin_users_provider.dart:35-37`, `:259-264`; `admin_data_table.dart:166`). The pager shows
  while the total is above zero (`admin_users_screen.dart:330`). **[O]**
- **The list reads itself again** when one comes back from a client's page
  (`admin_users_screen.dart:204-209`) and after an erase
  (`admin_user_detail_screen.dart:369-374`). **[O]**
- **Two images show the list**: `admin_clients_list.png` (1440 × 960) and
  `admin_clients_list_blocks.png` (840 × 1500, text at 200 %). **[O]**

---

## 3. The design

### 3.1 The rule: which accounts, and what is counted

One rule, the page's (decision 434), unchanged: **for a client account that has a number, the number
of other client accounts whose number is exactly the same.** Banned accounts count. The review
account counts. A number typed and a number proven count alike. An erased account no longer exists
and does not count. Pro accounts are never counted.

An account is **« shared »** when that number is at least 1. It is judged over **all** client
accounts, whatever else the list is filtered on: an active account whose number is on a banned
account is shared, also when one asks for the active accounts only.

### 3.2 The row (questions 1 and 2)

In the contact cell, after « Numéro non vérifié » and before the marks:

| State of the row | What the cell shows more |
|---|---|
| No number | nothing (« Pas de téléphone », as today) |
| The count is 0, absent, or not a count (a server before this one) | nothing |
| 1 | « Aussi sur 1 autre compte » |
| n > 1 | « Aussi sur n autres comptes » |

- **Style**: the cell's muted style, the one of « Numéro non vérifié » (`AdminOwnerContact.mutedStyle`:
  `bodyMedium`, `textTertiary`). No colour, no icon, no pill: [SYSTEM.md](SYSTEM.md) §13.6 asks
  that no meaning rest on colour, and here the words carry all of it.
- **Not a control** (question 2): no focus stop, no tap of its own. The row opens the page.
- **The count stays with the word after it.** [SYSTEM.md](SYSTEM.md) §13.3: « a count drawn in a
  sentence goes through `Formatters.count` », which glues them with a no-break space. The mark is
  « Aussi sur » and `Formatters.count(n, 'autre compte', 'autres comptes')`: it can break before
  « comptes », never between « 2 » and « autres ». **The page's sentence is not glued today**
  (`mobile/lib/core/utils/client_labels.dart:21-25`): it gains the same glue in B22.6, since the
  row's spoken sentence is that one. A no-break space is drawn as wide as a space, so the page
  draws the same unless a line broke right after the number.
- **Measured**: declared in `cellTexts` as words that may wrap, with what the copy button takes.
  Its widest piece that cannot break is « 12 autres ». The mark exists only beside a number, which
  the column must already hold on one line (`AdminCellText.oneLine`,
  `admin_client_contact.dart:76-81`): « +225 07 00 00 00 00 » is about twice as long. A short
  foreign number, shown as typed, can be about as short as « 12 autres ». So this line is not
  expected to be the one that turns the table into blocks, and it is not proven: **[I]**, held by
  the layout sweep with a count of three digits beside the shortest valid number (§8.2).
- **Heard**: the cell's sentence gains, last, the page's sentence: « Ce numéro figure aussi sur n
  autres comptes clients. ». Heard alone, « Aussi sur 2 autres comptes » would not say what is on
  them. The cell is not a control, so its heard words need not begin with the drawn ones.
- **In blocks** (a narrow window, or large text): the same line, in the same place of the contact
  block.
- **A proven number** can carry the mark too: the rule of
  [phone-number-one-account.md](phone-number-one-account.md) §3.1 allows other accounts to hold, as
  typed, a number one account has proven. The row then shows the mark without « Numéro non vérifié ».

### 3.3 The tab (questions 3, 4, 5)

A fourth segment, last: **« Tous · Actifs · Bannis · Numéro partagé »**.

- **What it lists**: every shared account (§3.1), active or banned; the row's status pill says which.
- **Its order** (question 4): by number, then newest first. The three other tabs keep theirs.
- **With the search**: both apply, as on the other tabs. Changing tab keeps the search, as today.
- **The pager** counts the shared accounts: « 3 clients ».
- **Empty**, with no search: « Aucun numéro partagé », and under it « Aucun numéro ne figure sur
  plusieurs comptes clients. ». With a search: today's « Aucun résultat » and « Aucun client ne
  correspond à « … ». ».
- **Loading and failure**: the list's own states, unchanged.
- **Narrow window or large text**: the control already scrolls sideways; a fourth segment makes it
  scroll sooner. The segment must come into view when the keyboard reaches it (§8.2).
- **No count on the tab**, like the other three.

**The page's link is unchanged**: « Voir ces comptes » opens « Tous » searched on the number
(decision 434). It could open this tab instead; that is not proposed: the search on the number
already lists those accounts and the one you came from, plus any account whose name, address or
number contains the digits.

### 3.4 A server older than the console (question 6)

Today's server ignores `phone=shared` and would answer every client under a tab that says « Numéro
partagé ». It can happen only if the server is taken back to a revision before B22.5 while the
console is ahead.

**The console checks the answer it gets under that tab: every row must carry a count of at least
1.** A row that does not is not an answer to the question asked. The same check catches a server
that filters wrongly.

**A failed check is an outcome of its own**, not an ordinary failed read, because an ordinary one
keeps the rows it finds on screen (§2.2), and the commonest read under a tab is a quiet one (back
from a client's page, « Rafraîchir », after a ban):

- the rows leave and the total goes to 0, so neither a row nor « 11 clients » stays under the
  sentence;
- « Le serveur ne gère pas encore cette liste. » goes where a load's failure goes (`error`), never
  where a quiet read's goes (`refreshError`);
- the read reports a failure, so « Liste mise à jour » is not said after « Rafraîchir »;
- « Réessayer » asks again;
- the check is made against the tab the read left with, not the tab on screen when the answer
  arrives.

*(As built, §15.1: the list also goes back to page 1 (point 1), and the sentence is said aloud when
it appears (point 12).)*

**An empty answer passes the check, and that is right**: a server that ignores the filter answers
no row only when no client at all matches, and then no shared one does either. « Aucun numéro
partagé » and « Aucun résultat » are true in that case.

**No false alarm on the right server**: the filter and the count of a row are computed in one
statement (§5), so a listed row always has a count of at least 1. A row the console cannot read is
dropped before the check, as today.

**Not chosen: the server repeating `phone: shared` in its answer**, for the console to look for. It
would add a key to the list's envelope, which is the same four keys on every list of the API, and
it would not catch a server that filters wrongly.

Under the three other tabs, a server that sends no count means no mark, with no message: the rule of
the page (§3.4 of the phone plan: an absent count shows nothing more).

### 3.5 What could go out of date, and when it is read again

A row's mark is true at the moment of the read. It can go out of date when another account is
erased, or when a client changes their number in the app. The list reads itself again when one comes
back from a client's page, after an erase, on « Rafraîchir », and on any change of tab, search or
page (§2.2). Nothing more is added: it is the list's rule for every other fact of a row.

*(As built, §15.1, point 11: « after an erase » was true only when the console went from the erased
page to the list. An erase that ends after its page was left now reads the list again too, when a
row it still holds is on a shared number.)*

### 3.6 The words

New, for the owner to approve (questions 1, 3, 5, 6):

| # | Where | Words |
|---|---|---|
| W1 | the row, one other account | « Aussi sur 1 autre compte » |
| W2 | the row, several | « Aussi sur n autres comptes » |
| W3 | the fourth tab | « Numéro partagé » |
| W4 | the tab, empty: title | « Aucun numéro partagé » |
| W5 | the tab, empty: line under it | « Aucun numéro ne figure sur plusieurs comptes clients. » |
| W6 | the tab, on an older server | « Le serveur ne gère pas encore cette liste. » |

Reused, already approved: « Ce numéro figure aussi sur 1 autre compte client. » / « … sur n autres
comptes clients. » (decision 434), for what a screen reader hears of the row.

W1 and W2 go through `Formatters.count` (§3.2). W6 follows `ClientLabels.lookupOlderServer`,
« Le serveur ne gère pas encore cette recherche. » (`client_labels.dart:54-55`).

They live in `ClientLabels`, whose note « The two filtered tabs have no sentence under their
title » (`:40-41`) changes with W5. The three tab labels of today are written in the screen itself
(`admin_users_screen.dart:279`); the four move to `ClientLabels` together, so that the list of
labels and the list of tabs are built from one place.

---

## 4. API & contract

`GET /admin/users` (admin token; not audited, like every read):

| | Today | After |
|---|---|---|
| Parameters | `status`, `q`, `page`, `pageSize` | the same, and `phone` |
| `phone` | not read | absent or empty: no filter. `shared`: only the shared accounts (§3.1). Any other value: `400 invalid_input` |
| A row | the eleven keys of `AdminClientRow` | the same, and `phoneAlsoOn` (integer, 0 or more) |
| Order | newest first, a tie by the id | the same; with `phone=shared`: by number, then newest first, then the id |
| Statuses in the contract | 200, 401, 403 | 200, 400, 401, 403 |

- `status`, `q` and `phone=shared` apply together.
- A `400` exists on this route today without being in the contract: a control character anywhere
  in the query is refused at the boundary, before the admin gate, token or not
  (`querySanityMiddleware`, `backend/routes/_middleware.dart:167`).
- **Contract** (`docs/api/openapi.yaml`): the parameter `phone` (`enum: [shared]`); a `400`; the
  path's description, which says « Newest first », gains the order under `phone=shared`. A new
  schema `AdminClientListRow` = `AdminClientRow` and a required `phoneAlsoOn`, with the one
  description of that key, without « Not in the list's rows. ». The list's items are
  `AdminClientListRow`. `AdminClientDetail` becomes `AdminClientListRow` and its own keys: the
  same keys as today, the count described once. `AdminClientRow` keeps its eleven keys, because
  the answer of a ban and of its lifting (`AdminClientStatus`) is built on it and carries no count.
- **The website's generated copy** of the contract (`web/lib/api/schema.ts`) is regenerated in the
  same pull request; the website uses none of it.
- **Console service**: `AdminService.clients` gains `phone`, sent only by the fourth tab.

**Not chosen: the count in `AdminClientRow` for all three answers.** A ban's answer would then need
a read it does not make today, for a number a ban cannot change.

**Not chosen: `status=shared`.** `status` is the account's state, and a shared number is not one.
And a server before this one answers an unknown `status` with an empty list (§2.1): the tab would
say « Aucun numéro partagé », which could be false, with nothing for the console to tell it by. A
parameter the older server ignores gives an answer the console can recognise as not its own (§3.4).

---

## 5. Data model

**No migration, no new column, no new index.** The count and the filter read `users.phone_number`
through `users_phone_number_idx`, which exists.

**`listUsers`**, on both account stores, gains a flag for the filter and returns the counts with the
rows, **in the same statement as the rows**, so that a row and its count are of the same instant:

```sql
SELECT u.*,
       (SELECT count(*)::int FROM users o
         WHERE o.phone_number = u.phone_number AND o.id <> u.id) AS phone_also_on
  FROM users u
 WHERE …today's conditions…
   AND EXISTS (SELECT 1 FROM users o                -- only with phone=shared
                WHERE o.phone_number = u.phone_number AND o.id <> u.id)
 ORDER BY u.phone_number COLLATE "C",               -- only with phone=shared
          u.created_at DESC, u.id COLLATE "C" DESC
 LIMIT @ps OFFSET @off
```

The count query takes the same `WHERE`. An account with no number has a null `phone_number`: the
comparison is never true, its count is 0 and it is never « shared ». The list stays at **one store
call and two queries**.

The store's answer becomes the rows, the total and the counts by account id. `AuthUser` does not
change: the count is a fact of the list, not of the account. The one other caller of `listUsers`
reads the total only (`backend/lib/src/admin/analytics_service.dart:37`) and is not affected.

The in-memory store follows the same rule, and the tests of §8.1 run on both.

---

## 6. Architecture & patterns

**Server.**
- Route: reads `phone`, hands it to the service; nothing else.
- Service (`AdminUserService.list`): refuses a `phone` that is neither empty nor `shared`
  (`invalid_input`, which `adminClientResponse` already maps to 400); builds each item as the row of
  today and `phoneAlsoOn`.
- Stores: §5.

**Console.**
- Model: **`AdminClient` is not changed.** It is three answers at once (§2.2), and one of them, a
  ban's, has no count. The console follows the contract: the list's count travels beside the row.
  `AdminClientsPage` gains the count of each of its rows, by account id, read as strictly as the
  page reads its own today (a whole number above zero, else 0; `_others`,
  `mobile/lib/models/admin_client.dart:644`). `AdminClientDetail`, its `phoneAlsoOn`, `withStatus`
  and the test that holds them are untouched: the page that is live is not rebuilt.
  **Not chosen: the count as a field of `AdminClient`.** A page would then hold it twice, and
  `withStatus`, which takes its client from a ban's answer, would have to carry it over by
  rebuilding the client field by field: a field added later and forgotten there would reset at
  every ban.
- Store: `AdminUsersTab` gains a fourth value, which carries no `status` and the filter. The enum
  keeps positional fields and no brace inside it: a source guard reads enums up to their first
  closing brace (`mobile/test/infra/admin_clients_guard_test.dart:63`). The store keeps the
  counts of the page it holds and gives a row's count to the screen. The « older server » check
  and its outcome are §3.4's.
- Screen: four labels. The empty state's title is a `switch` on the tab, which does not compile
  without its fourth case (`admin_users_screen.dart:306-312`). **The line under the title is not**:
  it is « the first tab, or nothing » (`:313-317`), so W5 forgotten would compile and show
  nothing. It becomes a `switch` too, and a test reads W5's exact words (§8.2).
- Contact cell: takes the row's count as a parameter, 0 by default; the line is drawn, declared in
  `cellTexts`, and said in `sentence`.
- `ClientLabels.phoneAlsoOn` (the page's sentence, also what a row says aloud) glues its count
  (§3.2).
- After a ban the list reads itself again and takes no row from the ban's answer
  (`admin_user_detail_screen.dart:266`), so a row's mark does not depend on it.

No layer skipped; no new interface.

---

## 7. Security & authz

- **Who can ask**: an admin token, as today. The gate answers before the route: a request with no
  token and a wrong `phone` (`phone=all`) gets `401`, not `400`. One refusal comes before the gate,
  today as after: a control character in the query (§4).
- **What it adds to what an admin sees**: nothing they could not already find. The numbers are in
  the list today, and the page gives the count. The filter gathers them.
- **Nothing outside the console changes.** No route a client or a salon can call learns whether a
  number is on another account: the reason for decision 430 holds.
- **The web address**: `phone=shared` is a fixed word. Unlike the search, the filter puts no number
  and no name in the address that the host's log keeps.
- **Input**: `phone` is checked against its one value; anything else is refused.
- **Journal**: a read, not written, like the list today.
- **Threat model** ([BACKEND.md](../BACKEND.md) §7): T92 says « the console reads a count,
  `phoneAlsoOn`, never the accounts ». It becomes: the console reads a count on a client's page and
  in each row of the list, and the list can be narrowed to the accounts that share a number, behind
  the admin gate only. No new row: no new surface, no new trust boundary.
- **Misuse by a team member**: reading a shared number as a fault. The words are neutral, the style
  is the quietest the cell has, and no action hangs on the mark (question 8).

---

## 8. Testing plan

Each new guard is seen failing on purpose, on committed work, in a clean copy, and listed in the
commit message; a break that does not apply is no result.

### 8.1 Server (both account stores, through the shared store tests)

- **The count per row**: no number → 0; a number nobody else has → 0; on one other → 1; on two → 2;
  a banned holder counts; equality is exact (a number that contains another is not the same).
- **One rule, held as one**: the page's count (`othersWithPhone`) and the list's are two pieces of
  code in each store. For every row of a list, its count equals `othersWithPhone` of its number
  and id; beside `backend/test/auth/phone_proven_contract.dart:228`.
- **The filter**: only shared accounts; the total; with `status` (an active account whose number is
  on a banned one is listed under `status=active`); with `q`; page 2; an account with no number is
  never listed.
- **The order** under the filter: by number, then newest, then the id; unchanged without it.
- **The service**: a row's keys on the list (twelve), on the page, and in a ban's answer (eleven,
  no count: the test of today, kept for the ban); `phone` empty, `shared`, another value.
- **The route**: `400 invalid_input` for another value; `405` for another verb; **required
  negatives**: no token → 401, a client's token → 403, a Pro's token → 403, each with
  `phone=shared`; no token and a plain wrong value (`phone=all`) → 401.
- **The read count**: the list is still one store call (`['listUsers']`).
- **The contract**: the list's statuses are 200, 400, 401, 403 and no other; a real answer matches
  `AdminClientListRow`; a ban's answer still matches `AdminClientStatus`; `AdminClientListRow`
  joins the hand-kept list of closed schemas
  (`backend/test/contract/admin_client_contract_test.dart:166-193`); the contract's values for
  `phone` are the ones the service takes, as the Salons list pins its `status`
  (`backend/test/admin_salons_list_test.dart:441-450`).
- **Before the push**: the tests of `mobile/test` that read `../backend` source.

### 8.2 Console

- **Model**: a row's count as sent, absent, not a number, a fraction, negative; a row the console
  cannot read is dropped with its count. The page's test of a ban (`admin_client_model_test.dart:225-232`)
  still passes, untouched.
- **Fixtures**: the page's and the ban's fixtures are both built on the row's
  (`mobile/test/support/admin_clients_fixtures.dart:212-232`). The count is given to the list's
  fixture only, never to the shared row, or it would leak into a ban's answer and into the page
  « from before the count ».
- **Service**: the exact query string of each tab; the fourth sends `phone=shared` and no `status`.
- **Store**: the tabs' test of today, which expects three statuses
  (`mobile/test/unit/admin_users_store_test.dart:80-84`); the search kept across tabs; the « older
  server » check (a row with no count, a row with 0, all rows with 1 or more, an empty answer),
  **on a first read and on a quiet one**: no row and no total left, the sentence in the failure
  state, « Liste mise à jour » not said, « Réessayer » asks again; an answer that arrives after the
  tab was left is not checked against the new tab.
- **The row**: the four states of §3.2; a blank number shows nothing; the drawn strings equal the
  declared ones (the test of today); what a screen reader hears, in order, with no doubled full
  stop; the count is kept with « autres » (`expectKeptTogether`), in the row and in the page's
  sentence.
- **The tabs**: the four labels in order; the keyboard's order; the fourth segment comes into view
  when it takes the focus at 840 points wide with text at 200 %; « Numéro partagé » and the mark
  join the words checked for a break inside a word
  (`mobile/test/a11y/admin_clients_list_test.dart:125-138`).
- **The states**: empty with and without a search, W4 and W5 read word for word; the « older
  server » sentence, with no row and no pager.
- **Layout**: the sweeps of today (840 to 1700 points, text at 100 % and 200 %) with rows that
  carry the mark, a count of three digits beside the shortest valid number included: the table is
  a table or blocks at the same widths as before (§3.2).
- **Images**, made on Linux and looked at: `admin_clients_list.png` and
  `admin_clients_list_blocks.png` gain a row with the mark and the fourth tab. The page's images
  are expected to stay as they are: a no-break space is drawn as wide as a space. Any other
  image that changes is looked at and explained, or the change is undone.

### 8.3 Measured, not a guard

**Tried on 2026-12-25, before this plan was sent**, on the local test database (Postgres 16 in
Docker on this Mac; a temporary table of invented rows, rolled back, nothing kept). **[O]**

- **The rule, on eight invented accounts**: no number → 0; a number nobody else has → 0; a number
  on one other account, that one banned → 1 for each; a number on three accounts → 2 for each; a
  number that only begins like another → 0. With the filter: the five shared accounts and no
  other, the two of one number next to each other, then the three of the other. With the filter
  and `status = 'active'`: the active account whose number is on a banned one is listed. The
  search's condition, written without the table's name as today, is not ambiguous beside the
  nested query.
- **With 100 000 invented accounts**, 10 000 of them on 5 000 shared numbers and 20 000 with no
  number: the list as today with the count per row, 17 ms; the filter's count, 17 ms; the
  filter's rows, 18 ms. The count per row reads `users_phone_number_idx` (100 lookups for 100
  rows). The filter reads the whole table once, as the list's sort already does today.

It is this Mac, not Cloud SQL, and one run of each. The build measures it again and writes it into
its « as built » section. Not a test in CI: a timing test fails for reasons that are not the
code's.

---

## 9. Rollout

1. **This plan**, its pull request; the owner's answers, recorded here and in the backlog.
2. **B22.5, the server**: one pull request. Merging deploys nothing.
3. **Its deploy**, on the owner's word. No migration, so the revision serving before it is a clean
   way back. Read back from a session: the revision that serves and the image it runs (the commit
   of B22.5), health, and `GET /admin/users?phone=shared` with no token → 401.
   **That 401 proves the gate and nothing of B22.5**: the gate answers before the route, so the
   revision before it answers the same to any query and any verb. No request a session can send
   tells the new server from the old one.
4. **B22.6, the console**: one pull request. Merging deploys nothing.
5. **Its deploy**, on the owner's word and approval. **The owner's look is the first proof that
   B22.5 does what it says in production:** the three rows carry « Aussi sur 2 autres comptes »;
   « Numéro partagé » lists those three, next to each other, and its pager says « 3 clients »; the
   other rows carry nothing new. Three is a forecast from the counts of 2026-12-24, not a fact of
   today. If the tab says « Le serveur ne gère pas encore cette liste. », the server is not the
   one of B22.5, or it filters wrongly.
6. **The records.**

**All six steps are done (2026-12-25). §16 says how each one ran.**

**Between 3 and 5** the console is older than the server: it ignores the new key and shows what it
shows today (§2.2). **If the server is taken back after 5**: no mark, and the tab says W6 (§3.4).

V1 only. No flag: an admin-only read with a safe way back.

---

## 10. Found while reading, not changed here

- **`status` on this route is not checked.** An unknown value answers an empty list instead of a
  400, though the contract lists two values (§2.1).
- **[BACKEND.md](../BACKEND.md) §2 says `pageSize` is at most 50**; this route and the contract
  allow 100, and the console asks for 50.
- **The segments of `AdminSegmentedControl` touch each other** (a `Row` with nothing between its
  children, `mobile/lib/screens/admin/widgets/admin_segmented_control.dart:29-32`), while
  [SYSTEM.md](SYSTEM.md) §13.2 asks for 8 points between adjacent targets. True of the three tabs of
  today and of the Salons list's four. A fourth segment does not change it.
- **Four rows of the threat model still say « not deployed »** (T17, T59, T83, T91). Not checked.
- **A query with a malformed percent-escape makes the server's own query check throw** (found by
  the reviewer of B22.5's code, §14.5). `?q=%FF` is not valid UTF-8: `hasControlCharacters`
  (`backend/lib/src/query_sanity.dart`) reads the decoded parameters, and decoding throws a
  `FormatException`, where `?q=%C3%A9` answers « no control character » (seen in a throwaway run,
  with that control). It is the first check of every route, before any gate. What then leaves the
  server was not run: by reading, the root's 500 and an error report, where a 400 is meant.
  Backlog B22.7.

---

## 11. Unverified, and who can check

| What | Who |
|---|---|
| That every number already stored is in the canonical form, so that the same number is never written two ways, and that none is blank (two blank numbers would count as shared, and the console draws nothing for a blank one) | A counts-only read of production, on the owner's word; not needed to build |
| That the queries stay inside the budget on Cloud SQL (on this Mac, with 100 000 invented accounts: 17 to 18 ms, §8.3) | Cloud SQL's own timing after the server's deploy, if the list ever feels slow; with 11 accounts today it cannot be seen |
| The list in a real browser, a real screen reader, text at 200 % in a real browser | The owner's look after the console's deploy. **Looked at on 2026-12-25: « It shows » (§16). The answer says nothing of a screen reader or of text at 200 %: those two stay unverified** |
| That the shared tab's total is 3 in production | The owner's look after the console's deploy (§9, step 5). **Asked on 2026-12-25 in these words: « Does « Clients » show the tab « Numéro partagé » with 3 clients? ». Answer: « It shows » (§16)** |
| That the fourth segment, when the sideways scroll cuts it at 840 points with text at 200 %, still passes the checks on targets and on cut text | **Checked at build time (§15.1, point 5): they pass.** The segment's right edge is out of view at that size until one scrolls or the keyboard reaches it |

---

## 12. Definition of done

- [x] The owner's answers to §0 recorded here and in the backlog.
- [x] Server: `dart format`, `dart analyze --fatal-infos --fatal-warnings` at 0, the suite green on
      both stores; each new guard seen red, listed in the commit message. *(§14.)*
- [x] Contract, threat model (T92), `web/lib/api/schema.ts` and this spec updated in the same pull
      request as the server code. *(The threat model: a new row, T93, beside T92: §14.1, point 5.)*
- [x] Server deployed on the owner's word and read back. *(§16.)*
- [x] Console: `flutter analyze` at 0, tests green, the two images made on Linux and looked at;
      each new guard seen red, listed in the commit message. *(§15.)*
- [x] The pointers that say « on the page only » or « three tabs » corrected, each in the pull
      request that makes it false. Server: the contract's description;
      `backend/lib/src/auth/auth_repository.dart:393-397` and `:462-467`;
      [phone-number-one-account.md](phone-number-one-account.md) §3.4 (and a pointer from its
      « as built » record, which is not rewritten);
      [admin-clients-page-erase.md](admin-clients-page-erase.md) §3.2. Console:
      `mobile/lib/models/admin_client.dart:169-173`;
      `mobile/lib/providers/admin/admin_users_provider.dart:12-15` and `:27-29`;
      `mobile/lib/core/utils/client_labels.dart:40-41`;
      [admin-clients-page-erase.md](admin-clients-page-erase.md) §2.2.
- [x] Console deployed on the owner's word; the owner's look. *(§16.)*
- [x] Feature branches and pull requests; no push to `main`; authored as the owner. *(Three pull
      requests merged by squash, each on the owner's word: #1028, #1029, #1031; the records in a
      fourth. §16.)*

---

## 13. Independent review, 2026-12-25

A separate reader was given this plan and the code, with the task of refuting it. **No flaw found
on the server's side** (the query, the store's callers, the contract's shape, what the log keeps).
Fourteen findings; the main ones were read again in the code before being taken, and all are in
the text above. The ones that changed the plan:

| Finding | What changed |
|---|---|
| A failed read keeps the rows on screen: the « older server » sentence would have stood over the old rows, or over « 11 clients » | §3.4: a failed check is an outcome of its own; §8.2 tests it on a quiet read |
| The read-back after the server's deploy could not tell the new server from the old one, and the plan asked the owner for a number while saying « no read of production » | §9: the 401 is said to prove the gate only; the owner's look is the first proof; the separate read is gone |
| The count was put on the object that a ban's answer also builds, against the plan's own reasoning for the contract | §6: `AdminClient` is not changed; the list's count travels beside the row; the live page is not rebuilt |
| The design system asks that a count stay with its noun; neither the proposed words nor the page's live sentence did | §3.2: both go through `Formatters.count`; « cannot make the table into blocks » is no longer claimed as proven |
| The line under the empty state's title is not a `switch`: W5 forgotten would have compiled | §6, §8.2 |
| A source guard reads enums up to their first closing brace | §6 |
| Tests and fixtures the plan did not name; nothing held the page's rule and the list's as one | §8.1, §8.2 |
| « No token and a wrong value → 401 » has an exception: a control character is refused before the gate | §4, §7, §8.1 |
| The contract said both « `AdminClientDetail` is unchanged » and that its description changes | §4: the count is described once, in `AdminClientListRow` |
| For the owner: the mark counts accounts of any status; a plural label was missing from the choices; one sentence was quoted that the earlier plan does not contain | §0 |

**Not checked by that reader**, and said so: anything that needs a run (tests, the timing of §8.3,
the images), what production holds, the page in a browser.

---

## 14. The server as built (B22.5, 2026-12-25): where it differs from this text, and what was checked

Branch `feat/admin-clients-list-shared-number`, cut from this plan's branch. Not merged, not
deployed. No production row was read, and no cloud setting was read or changed.

### 14.1 Where the build differs from the text above

| # | This text said | What was built, and why |
|---|---|---|
| 1 | §4: the contract gains « a `400` » | Written out on the route, with its code named (`invalid_input`), as the lookup's and the ban's are, and not through the shared `BadRequest`. It also says the second way this route answers 400: a control character in the query, refused before the admin gate. The contract test holds that the description names the code. |
| 2 | §8.1, the order: by number, then newest, then the id | The same, and **one case more: numbers come in byte order on both stores.** A number stored with a space (« +225 08… ») sorts after « +22507… » under `en_US.utf8`, where a space is ignored at the first level, and before it in byte order, which is the in-memory store's. The case fails on Postgres without `COLLATE "C"` (fault P10 below). **It cannot fail on a cluster whose default is already byte order**: CI's is (`C.UTF-8`), as the existing « [tie, collation] » case says of itself. It discriminates on the local database, and on production's if its default is not byte order (§11). |
| 3 | §8.1, the service: `phone` empty, `shared`, another value | The same, and: a refused value **reads nothing** from the store (the test counts the store's calls); « Shared », « ␠shared » and « shared␠ » are refused, so the value is neither trimmed nor read without its case. |
| 4 | §8.1, the required negatives: no token, a client's token, a Pro's token with `phone=shared`; no token with `phone=all` | The list with its filter is one more route in the existing loop, so it is also asked with an **expired admin token** (401); and `phone=all` is asked by all four callers, not only without a token. Each is refused by the gate, never by the route's own 400. |
| 5 | §12: the threat model, row T92 | **A new row, T93**, placed after T92, whose line is left as it is: the records pull request [#1027](https://github.com/Zaslons/myweli/pull/1027) changes that one line, and a second change to it would collide. The two rows touch, so whichever of the two pull requests is merged second needs main merged into it first. |
| 6 | §4: any other value of `phone` is `400 invalid_input` | The same, and **a `phone` given more than once is refused too** (§14.5, point 3). The route read the last value of a repeated parameter, so `phone=all&phone=` was « no filter ». The contract's 400 says it. The other parameters keep the last value, as on every route. |
| 7 | §4: `web/lib/api/schema.ts` is regenerated | Regenerated with the generator the site's lock file pins (`openapi-typescript` 7.13.0), run from the main checkout's installed copy: this worktree has no `node_modules`. 19 lines added, 4 removed, and one line changed again with the 400's description. The pull request's check « API types match the contract » regenerates it and compares. |

Nothing else differs: one store call (`listUsers`) and two queries for a page; no migration, no new
index; `AuthUser` is unchanged; `AdminClientRow` keeps its eleven keys and a ban's answer carries no
count.

### 14.2 What was checked

- `dart format` (596 files, none changed) and `dart analyze --fatal-infos --fatal-warnings`:
  nothing to report.
- The shared cases of `test/auth/user_list_contract.dart` on both stores: 20 in memory, and the
  same 20 on a local Postgres 16 (default collation `en_US.utf8`), on a database of this session's
  own.
- **The whole server suite** with that Postgres: **4,330 passed, 6 skipped, none failed** on
  commit `f22f498a`, which holds the review's fixes (§14.5); 4,326 passed on `1a1ff1f1`, before
  them. Before this step: 4,293 passed, 6 skipped.
- The app's twelve test files that read the server's sources or the contract: 214 passed. None of
  them names a file this step changes.
- The site uses nothing of the changed part of the contract: `AdminClient` and `admin/users`
  appear in `web/` only in the generated copy (searched).
- **Today's console, in production, keeps reading the list:** its model takes the keys it knows
  from a row and ignores the others (`mobile/lib/models/admin_client.dart:79-99`, read; not run
  against this server).

### 14.3 Each guard, broken on purpose

On commit `f22f498a`, in a clean copy of it (a separate checkout, never the work). Each fault below
was introduced alone. The harness refuses a fault whose text does not match the file or changes
nothing, checks that the copy is clean before and after each one, and reads the names of the failed
tests from the runner's own events. Faults on the database store ran against a local Postgres 16, on
a database of their own.

**51 faults: each applied, each turned at least one test red** (172 test failures in all, on 52
test names, a case that runs on both stores counted once for each). **Every test this step adds or
changes was seen red at least once, and each shared case on each of the two stores.**

A first pass ran on `1a1ff1f1`, before the review: 47 faults, all red (159 failures). The review's
fixes added four (P14, M12, S11, R02), and all 51 ran again on `f22f498a`. **One of them did not
apply on that second pass** (M06): its text matched a comment the review had corrected. It was no
result. Its text was corrected and it ran again alone: red, five tests. P14 and M12, which leave
the creation time out of the order, turned red the one new case and no other, which is what the
reviewer had said of the tests before it.

G01 and G02 are contrived on purpose: they open the admin gate for a request that carries
`phone=shared`, or `phone=all`, so that the two new refusals are the lines that fail, and not the
older ones before them in the same test. Each failed on its own line: « GET
/admin/users?phone=shared, no token », 200 where 401 is expected; « phone=all, no token », 400 where
401 is expected.

Some runs waited up to two minutes before ending where the others took seconds. Seen while one
waited: the test runner's process used no processor and held one open connection to a Google
address; `dart --help` waited the same way; with the Dart tool's usage report switched off
(`--suppress-analytics`) the same run ended in two seconds. The second pass ran with it off. No
result was read from a run that was cut short: each result comes from the test events of a run
that ended by itself.

| Fault, introduced alone | Tests red | Among them |
|---|---|---|
| P01 postgres: an account counts itself (and so is « shared » with itself) | 9 | « [count] each row: how many OTHER accounts hold exactly its number, typed or proven, banned or no… » · « [count, one rule] for every row, its count is `othersWithPhone` of its number and id » · and 7 more |
| P02 postgres: every row says 0 | 5 | « [count] each row: how many OTHER accounts hold exactly its number, typed or proven, banned or no… » · « [count, one rule] for every row, its count is `othersWithPhone` of its number and id » · and 3 more |
| P03 postgres: a banned holder is not counted | 2 | « [count] each row: how many OTHER accounts hold exactly its number, typed or proven, banned or no… » · « [count, not narrowed] under a status or a search a row still counts every other account, listed … » |
| P04 postgres: the count is taken among the accounts of the row's status | 2 | « [count] each row: how many OTHER accounts hold exactly its number, typed or proven, banned or no… » · « [count, not narrowed] under a status or a search a row still counts every other account, listed … » |
| P05 postgres: phone=shared is judged among the accounts of the same status | 1 | « [shared + status] an active account whose number is on a banned one is listed among the active, … » |
| P06 postgres: phone=shared keeps every account that has a number | 5 | « [shared] only the accounts whose number another account holds; an account with no number never, … » · « [shared + status] an active account whose number is on a banned one is listed among the active, … » · and 3 more |
| P07 postgres: phone=shared filters nothing | 5 | « [shared] only the accounts whose number another account holds; an account with no number never, … » · « [shared + status] an active account whose number is on a banned one is listed among the active, … » · and 3 more |
| P08 postgres: under the filter the accounts are not put by number | 3 | « [shared, order] the accounts of one number together: by number in byte order, then newest first » · « [shared, order, bytes] numbers come in byte order, not in the database's own » · and 1 more |
| P09 postgres: every list is sorted by number, the filter or not | 5 | « [order] newest first » · « [tie] accounts created at the same instant come by id, descending, in byte order » · and 3 more |
| P10 postgres: numbers in the database's own order (no COLLATE "C") | 2 | « [shared, order, bytes] numbers come in byte order, not in the database's own » · « the user list — [shared, order, collation] under the filter the numbers come in byte order, not … » |
| P11 postgres: under the filter, oldest first within a number | 5 | « [shared, order] the accounts of one number together: by number in byte order, then newest first » · « [order, time] newest first is by the creation time, not by the id: an account made first and dat… » · and 3 more |
| P12 postgres: a tie by id ascending | 3 | « [tie] accounts created at the same instant come by id, descending, in byte order » · « [shared, tie] one number, one instant: by id, descending » · and 1 more |
| P13 postgres: numbers in descending order under the filter | 3 | « [shared, order] the accounts of one number together: by number in byte order, then newest first » · « [shared, order, bytes] numbers come in byte order, not in the database's own » · and 1 more |
| P14 postgres: the creation time is left out of the order (the id alone) | 1 | « [order, time] newest first is by the creation time, not by the id: an account made first and dat… » |
| M01 memory: an account counts itself | 15 | « the list: the count in each row, and `phone=shared` each row carries the count its page shows » · « the list: the count in each row, and `phone=shared` `shared` keeps the accounts whose number ano… » · and 13 more |
| M02 memory: every row says 0 | 10 | « the list: the count in each row, and `phone=shared` each row carries the count its page shows » · « the list: the count in each row, and `phone=shared` `shared` keeps the accounts whose number ano… » · and 8 more |
| M03 memory: the holders are counted among the accounts of the status listed | 4 | « the list: the count in each row, and `phone=shared` `shared` with a status and with a search: an… » · « [count, not narrowed] under a status or a search a row still counts every other account, listed … » · and 2 more |
| M04 memory: phone=shared keeps every account that has a number | 8 | « the list: the count in each row, and `phone=shared` `shared` keeps the accounts whose number ano… » · « [shared] only the accounts whose number another account holds; an account with no number never, … » · and 6 more |
| M05 memory: under the filter the accounts are not put by number | 3 | « the list: the count in each row, and `phone=shared` `shared` keeps the accounts whose number ano… » · « [shared, order] the accounts of one number together: by number in byte order, then newest first » · and 1 more |
| M06 memory: every list is sorted by number, the filter or not | 5 | « [order] newest first » · « [tie] accounts created at the same instant come by id, descending, in byte order » · and 3 more |
| M07 memory: numbers compared with their spaces left out (a linguistic order) | 1 | « [shared, order, bytes] numbers come in byte order, not in the database's own » |
| M08 memory: under the filter, oldest first within a number | 4 | « [shared, order] the accounts of one number together: by number in byte order, then newest first » · « [order, time] newest first is by the creation time, not by the id: an account made first and dat… » · and 2 more |
| M09 memory: a tie by id ascending | 2 | « [tie] accounts created at the same instant come by id, descending, in byte order » · « [shared, tie] one number, one instant: by id, descending » |
| M10 memory: a page answers the counts of every account kept, not of its rows | 1 | « [count, page] a page carries the counts of its own rows » |
| M11 memory: numbers in descending order under the filter | 3 | « the list: the count in each row, and `phone=shared` `shared` keeps the accounts whose number ano… » · « [shared, order] the accounts of one number together: by number in byte order, then newest first » · and 1 more |
| M12 memory: the creation time is left out of the order (the id alone) | 1 | « [order, time] newest first is by the creation time, not by the id: an account made first and dat… » |
| S01 service: any other `phone` is read as « no filter » | 4 | « the list: the count in each row, and `phone=shared` no `phone`, or an empty one: every client. A… » · « GET /admin/users 400 invalid_input for any other `phone`: never read as « no filter » » · and 2 more |
| S02 service: `shared` is not passed on to the store | 3 | « the list: the count in each row, and `phone=shared` `shared` keeps the accounts whose number ano… » · « GET /admin/users each row carries `phoneAlsoOn`; `phone=shared` keeps the accounts whose number … » · and 1 more |
| S03 service: a row leaves without its count | 7 | « a client's row exactly its keys: the eleven and the count on the list, the page's own on the pag… » · « the list: the count in each row, and `phone=shared` each row carries the count its page shows » · and 5 more |
| S04 service: every row says 0 | 5 | « the list: the count in each row, and `phone=shared` each row carries the count its page shows » · « the list: the count in each row, and `phone=shared` `shared` keeps the accounts whose number ano… » · and 3 more |
| S05 service: the count joins the shared row, so a ban's answer carries one | 3 | « a client's row exactly its keys: the eleven and the count on the list, the page's own on the pag… » · « « ce numéro figure aussi sur … »: the count on the page not in the answer of a ban, nor of its l… » · and 1 more |
| S06 service: one more read of the store for each row that has a number | 1 | « the list: the count in each row, and `phone=shared` one read of the store for a page, with or wi… » |
| S07 service: the filter's word is another one | 8 | « the list: the count in each row, and `phone=shared` `shared` keeps the accounts whose number ano… » · « GET /admin/users each row carries `phoneAlsoOn`; `phone=shared` keeps the accounts whose number … » · and 6 more |
| S08 service: `phone` is read without its case or its spaces | 2 | « the list: the count in each row, and `phone=shared` no `phone`, or an empty one: every client. A… » · « GET /admin/users 400 invalid_input for any other `phone`: never read as « no filter » » |
| S09 service: an empty `phone` is refused | 3 | « the list: the count in each row, and `phone=shared` no `phone`, or an empty one: every client. A… » · « GET /admin/users each row carries `phoneAlsoOn`; `phone=shared` keeps the accounts whose number … » · and 1 more |
| S10 service: the refusal comes after the read of the store | 1 | « the list: the count in each row, and `phone=shared` no `phone`, or an empty one: every client. A… » |
| S11 service: a ban's answer reads the count of the number, and drops it | 1 | « « ce numéro figure aussi sur … »: the count on the page not in the answer of a ban, nor of its l… » |
| R01 route: `phone` is not passed on to the service | 4 | « GET /admin/users each row carries `phoneAlsoOn`; `phone=shared` keeps the accounts whose number … » · « GET /admin/users 400 invalid_input for any other `phone`: never read as « no filter » » · and 2 more |
| R02 route: of a `phone` given more than once, the last value decides | 1 | « GET /admin/users 400 invalid_input for a `phone` given more than once: the last value does not d… » |
| G01 gate: a request with phone=shared goes through without an admin token | 1 | « REQUIRED 1 (§8.4): no token, an expired admin's, a client's and a Pro's are refused on the seven… » |
| G02 gate: a request with phone=all goes through without an admin token | 1 | « REQUIRED 1 (§8.4): no token, an expired admin's, a client's and a Pro's are refused on the seven… » |
| C01 contract: the list declares no 400 | 3 | « the document every status each route answers, and no other » · « the list's rows and its `phone` the document's values for `phone` are the service's, and its 400… » · and 1 more |
| C02 contract: `phone` takes a second value the service does not | 1 | « the list's rows and its `phone` the document's values for `phone` are the service's, and its 400… » |
| C03 contract: the list's rows are the plain row, with no count | 2 | « the list's rows and its `phone` the count is described once: the list's row is the account's row… » · « the routes answer what the document says the list, the lookup, the ban and its lifting: every ki… » |
| C04 contract: a ban's answer is built on the list's row | 2 | « the list's rows and its `phone` the count is described once: the list's row is the account's row… » · « the routes answer what the document says the list, the lookup, the ban and its lifting: every ki… » |
| C05 contract: the count is optional in a row of the list | 2 | « the list's rows and its `phone` the count is described once: the list's row is the account's row… » · « the routes answer what the document says the check is not blind: a key more, or one less, is ref… » |
| C06 contract: the page describes the count a second time | 1 | « the list's rows and its `phone` the count is described once: the list's row is the account's row… » |
| C07 contract: the list's row lets any key through | 2 | « the document the closed schemas are closed: none lets any key through » · « the routes answer what the document says the check is not blind: a key more, or one less, is ref… » |
| C08 contract: the page is built on the plain row, and loses the count | 4 | « the list's rows and its `phone` the count is described once: the list's row is the account's row… » · « the routes answer what the document says the list, the lookup, the ban and its lifting: every ki… » · and 2 more |
| C09 contract: `phone` is required | 1 | « the list's rows and its `phone` the document's values for `phone` are the service's, and its 400… » |
| C10 contract: the list's 400 names no code | 1 | « the list's rows and its `phone` the document's values for `phone` are the service's, and its 400… » |

### 14.4 Not checked here

- **Production.** No row read; the form of the numbers stored there, and whether any is blank,
  stay as §11 says.
- **The deploy.** Nothing is deployed *(when this was written; deployed since, on 2026-12-25 at
  19:59 UTC: §16)*. After it, a session can read the serving revision and the
  gate only (§9); the first proof of this step in production is the owner's look, after the
  console's deploy.
- **The time on Cloud SQL.** §8.3's 17 to 18 ms were measured on this Mac.
- **The byte-order case on CI**, which cannot fail there (§14.1, point 2); the database's own
  case says « skipped » there (§14.5, point 4).
- **A console against this server.** The console of B22.6 is not built; today's ignores the new key.
  *(Built and deployed since: §15, §16.)*

### 14.5 The independent review of the code (2026-12-25)

A second reader was given the two commits of the build and this plan, with the task of refuting
the change. It read only: it ran nothing.

**It could not refute it.** Through the routes it found no input and no state where the two
stores answer differently (order, counts, totals, no number, an empty number, ties, a page past
the end); no fault in the SQL (every column written without the table's name sits in the outer
query, and nothing from the request is put into the statement's text); no path where a wrong
`phone` reads the store; no count in a ban's answer; no other caller or implementer of the store
that the change breaks; and today's console reads the new answer unchanged.

Seven smaller findings, each read again in the code before anything was changed:

| # | Finding | What was done |
|---|---|---|
| 1 | **« Newest first » was held by no test against the id.** An account's id holds the instant it was made at (`_newId` in both stores), so a list sorted by the id alone passed every case, with the filter and without. In production the review account's id (`user_revue_client`) would then come first whatever its age. The gap was there before this step for the plain list; the filter's order extended it. | One case more, on both stores: an account made first and dated later comes first, with the filter and without (« [order, time] »). Faults P14 and M12. |
| 2 | The test of a ban's answer said « makes no read for one » and counted no read. | It counts the store's calls: neither `othersWithPhone` nor `listUsers` is made. Fault S11. |
| 3 | **A parameter given twice: the route read the last value.** `phone=all&phone=` was « no filter », and `phone=all&phone=shared` the filter; the wrong value was refused in neither. The console builds its query from a map and cannot send this. | A `phone` given more than once is `400 invalid_input`: the route joins the values, and the service refuses the result like any other wrong value. The contract's 400 says so. Fault R02. |
| 4 | The byte-order case is reported « passed » on CI, where it cannot tell. | The database file gains the same question asked of the database alone (« [shared, order, collation] »), which says « skipped » where the cluster already sorts in byte order, as « [tie, collation] » does. The shared case stays: it holds the in-memory store. CI's count of skipped tests goes from 6 to 7. |
| 5 | Two comments said more than the code does: Dart's `compareTo` is code-unit order, which is byte order only below U+E000 (no number holds a character above it); and the database store's comment cited this plan's §7, which is security. | Both corrected. |
| 6 | One assertion sat after the checks of its case and could not fail. | Removed. |
| 7 | `r.phoneAlsoOn[u.id] ?? 0`: a store that left an id out would answer 0 without a sound. | Left as it is: both stores fill every row, and the shared cases hold the answer's keys to the page's ids (fault M10). |

**Outside this change**, found by the same reader, checked, and not changed here: a query with a
malformed percent-escape makes the server's own query check throw, on every route (§10, backlog
B22.7).

**Not checked by that reader**, and said so: anything that needs a run; whether the generated
copy of the contract is the generator's own output (the pull request's check compares it); what
production holds; the console half.

---

## 15. The console as built (B22.6, 2026-12-25): where it differs from this text, and what was checked

Branch `feat/console-clients-list-shared-number`, cut from the server's branch (§14). Not merged,
not deployed *(when this was written; both since, on 2026-12-25: §16)*. No production row was read, and no cloud setting was read or changed. **Nothing here
was tried against a real server:** in every test the console is answered by a stand-in. Points 10
to 12 below come from the independent review (§15.5).

### 15.1 Where the build differs from the text above

| # | This text said | What was built, and why |
|---|---|---|
| 1 | §3.4: under « Numéro partagé », when a row is not on a shared number, the rows leave and the total goes to 0 | The same, **and the list goes back to page 1.** With no row there is no pager to say which page one is on, and « Réessayer » must ask for the tab's first page, not for a later page of a list that was never shown. |
| 2 | §3.4, §8.2: the check is made against the tab the read left with; « an answer that arrives after the tab was left is not checked against the new tab » | Both are true of the code, and **no test can tell the first from an older rule of the store**: only the latest read writes, so an answer that arrives after its tab was left writes nothing at all, before it reaches the check. The test holds exactly that (neither its rows nor the sentence appear under the other tab) and its name says so. Fault P19 (§15.3) judges the answer against the tab on screen instead: every test stays green, as expected. The line is held by reading. |
| 3 | §3.2: the line « is not expected to be the one that turns the table into blocks, and it is not proven » | **Measured, on six rows: the table becomes blocks at the same widths with the line as without it.** Each row is drawn twice, with the line and without, at every width from 840 to 1700 points in steps of 4 (216 widths), and the two shapes are compared width by width. True of these six rows, which include the hardest one the plan named (a count of three digits beside the shortest number the server accepts, `+12025550`); not proven for every row. |
| 4 | §8.2: the sweeps at 100 % and 200 % | **At 100 %, 160 % and 200 %.** With the shortest number the row is a table at every width swept at 100 %, with the line and without: that case can only say « the line does not make it blocks ». At 160 % the same row is blocks first (the table begins at 1,044 points) and at 200 % at 1,220, with the line and without, so the change of shape itself is compared (measured in a throwaway run, then held by the sweep). Each case states which shapes it compares, and fails if its sweep saw fewer. |
| 5 | §3.3: the fourth segment « makes it scroll sooner » and must come into view when the keyboard reaches it | Measured at 840 points with text at 200 %: the four segments are 572 points wide in a strip of 551, so **the last segment's right edge is out of view until one scrolls sideways or the keyboard reaches it** (it shows in `admin_clients_list_blocks.png`; its words are whole). The test first checks that premise, then that the whole segment, the area that is pressed and not only its words, is inside the strip once it has the focus. At that size the list's checks on targets (48 points, named) and on cut text pass with the four tabs (§11, last row). With three tabs the strip did not scroll at that size. |
| 6 | §3.6, §6: the four labels move to `ClientLabels`, so that the labels and the tabs are built from one place | The words are in `ClientLabels`, and the screen gives each tab its label by a `switch` on the tab: a fifth tab without its words does not compile, as for the empty state's title and, now, the line under it. |
| 7 | §6: the store keeps the counts of the page it holds | The same, **and a count leaves with its row everywhere a row leaves:** a change of tab, of search or of page, a page past the last, the end of the session, and the erase of a client (its row is removed at once, and its count with it). |
| 8 | §3.2: the page's sentence gains the glue | Done in `ClientLabels.phoneAlsoOn`. Three test files of the client's page quoted the sentence with a plain space and now quote the glued one; two of them also hold that the count stays with « autres » at every width they sweep. **The page's images did not change** (§15.2), which is what the plan expected of a no-break space. |
| 9 | §8.2, the images: « a row with the mark and the fourth tab » | Two rows carry the line, so that both of §3.2's cases are in the picture: a number nobody proved, on 2 others (« Numéro non vérifié », then the line, then « Relais Apple »); and a proven one, on 1 other (the line alone). |
| 10 | §4, §6: the service's `clients` gains `phone` | It gains **`sharedPhone`, a yes or no**, and writes `phone=shared` itself. The console has one value to ask for; a text parameter would let a caller send another, which the server refuses with a 400. |
| 11 | §3.5: the list reads itself again after an erase | True when the console goes from the erased client's page to the list. **An erase that ends after its page was left read nothing**, and the other rows of the same number kept counting the erased account, under « Numéro partagé » too (found by the review, §15.5, point 1). The store now reads the list again, quietly, **when a row it still holds is on a shared number**. With no such row nothing is read, as before (the erase's own tests hold it): no count on screen can have changed. [The erase's plan](admin-clients-page-erase.md) carries a pointer (§2.9, « Told later »). |
| 12 | §3.4: the sentence goes where a load's failure goes | It does, and **it is said aloud when it appears**, which a load's failure is not on any console table. This one can take the place of rows after « Rafraîchir » or on the way back from a client's page, away from what asked for the read (found by the review, §15.5, point 2). `AdminDataTable` and `AdminStackedTable` gain `errorIsLive`, off unless a screen says so; the Clients list passes it for this sentence only. Nothing is drawn differently. |

Nothing else differs. `AdminClient` and `AdminClientDetail` are unchanged; « Voir ces comptes » still
opens « Tous » searched on the number; nothing is said for a row with no number, with a count of 0,
or from a server that sends no count. None of the eight changed files of `mobile/lib` is imported
outside the console (searched: the two tables by the console's screens only, the six others by its
entry point and its router only): the client app and MyWeli Pro do not change.

### 15.2 What was checked

- `dart format` (1,000 files, none changed) and `flutter analyze` on the whole app: nothing to
  report. No raw no-break space in a changed source file (searched by its bytes): each is written
  as an escape.
- The nineteen test files around the Clients list, a client's page and the two tables:
  707 passed, 7 skipped (the images, which a Mac does not compare), none failed.
- **The whole app suite, run alone:** **8,017 passed, 152 skipped (the images), none failed**, on commit `dbfa2c19`. An earlier whole run, on `473729db` while other runs loaded this Mac, had one failure in a test that builds a throwaway git repository (`test/infra/release_build_test.dart`: git could not write a temporary file); that file alone then passed (110), and the run reported here had none.
- **The two images**, made on Linux by `goldens.yml` on the branch (run 51808655892, on
  `473729db`), and looked at: `admin_clients_list.png` and `admin_clients_list_blocks.png` show the
  four tabs and the grey line on two rows. Of the 152 images of that run, those two differ from the
  repository's and no other; a client's page draws as before. The review's fixes came after that
  run and change no drawing (a semantics wrapper, and a read): the pull request's own check draws every image again on Linux, on its last commit, and compares.
- The app's test files that read the server's sources or the contract are in the whole suite above.
  The site's test that reads all of `mobile/lib` could not be run here (this checkout has no
  `node_modules`): the pull request's checks run it.

### 15.3 Each guard, broken on purpose

On commit `dbfa2c19`, in a clean copy of it (a separate checkout, never the work), with the same
harness as §14.3: a fault whose text does not match once, or changes nothing, is refused and is no
result; the copy is checked clean before and after each fault; the failed tests are read from the
runner's own events, of a run that ended by itself. Eleven test files ran under each fault
(519 tests with none).

**74 faults: each applied; 73 turned at least one test red** (732 test failures in all, on 227 test names). **Every test this step adds or changes (68 names) was seen red at least once.**

A first pass ran on `473729db`, before the review: 59 faults, all red (547 failures on 142 test
names), then K01 and P19 alone. The review's fixes added thirteen faults (L09, C15, V08 to V10, P20
to P24, T01 to T03). Seventy-three ran on `dbfa2c19` in two clean copies at once, the first forty
in one and the rest in the other; L09 was written after reading their results and ran alone, on the
same commit.

**One fault is green, and is expected to be: P19.** It judges the answer against the tab on screen
when it arrives, not the tab it was asked under. No test can tell the two apart, because an answer
that arrives after its tab was left is dropped before it reaches the check (§15.1, point 2). The
line is held by reading, and by the comment above it.

Where a test was written for one fault, that fault turns it red and no other test: K01 (the keyboard reaching the fourth tab), V08 (the line under « Actifs » and « Bannis », on screen), P22 (the console arriving on the list: the store asks nothing), V10 (an ordinary load's failure is not announced), G01 (the source guard on the tabs' enum); and C15, on the two tests that press the line. C13, which declares the line as one that cannot wrap, is the only fault that turns the with-and-without sweep red on its own property, on its six rows. L09 sends a row with no count at all: it turns red the contact's « older server » test, which a count of 0 in that row had kept out of its reach (§15.5, point 7).

| Fault, introduced alone | Tests red | Among them |
|---|---|---|
| L01 model: the list's counts are not read | 48 | « Tab: the search, « Rafraîchir », the tabs, « Trouver par e-mail », then for each row the row and its button; Enter on… » · « a page of the list how many other accounts carry a row’s number a row that cannot be read is dropped with its count » · and 46 more |
| L02 model: a count of 0 is kept as a count | 8 | « a page of the list how many other accounts carry a row’s number a server that does not send it: none, and the rows ar… » · « a page of the list how many other accounts carry a row’s number as sent, by account id, beside the rows and not in th… » · and 6 more |
| L03 model: a row that cannot be read leaves its count behind | 1 | « a page of the list how many other accounts carry a row’s number a row that cannot be read is dropped with its count » |
| L04 model: two pages that differ by a count alone are equal | 1 | « a page of the list how many other accounts carry a row’s number two pages that differ by a count alone are not the sa… » |
| L05 model: the counts can be changed from outside the page | 1 | « a page of the list how many other accounts carry a row’s number the count cannot be changed from outside the page » |
| L06 model: a row with no count is said to be on 1 other account | 18 | « a page of the list how many other accounts carry a row’s number a server that does not send it: none, and the rows ar… » · « a page of the list how many other accounts carry a row’s number as sent, by account id, beside the rows and not in th… » · and 16 more |
| L07 model: a fraction is rounded into a count | 2 | « a client’s page « ce numéro figure aussi sur … » a fraction is not rounded into a count, and a number too large to be… » · « a page of the list how many other accounts carry a row’s number what is not a count is none, and takes neither its ro… » |
| L08 model: a count written as text is read as a count | 5 | « a client’s page « ce numéro figure aussi sur … » what is not a count is none: never a sentence about fewer than no ac… » · « a page of the list how many other accounts carry a row’s number what is not a count is none, and takes neither its ro… » · and 3 more |
| L09 model: a row that carries no count at all is read as on 1 other account (a count of 0 stays 0) | 11 | « a page of the list how many other accounts carry a row’s number a server that does not send it: none, and the rows ar… » · « a page of the list how many other accounts carry a row’s number what is not a count is none, and takes neither its ro… » · and 9 more |
| S01 service: the fourth tab sends no `phone` | 9 | « a row under a number other client accounts carry each row its own count, under each of the four tabs: a row of « Acti… » · « the states « Numéro partagé » on a server that does not narrow the list coming back from a client’s page to an older … » · and 7 more |
| S02 service: every read of the list sends `phone=shared` | 15 | « a row under a number other client accounts carry each row its own count, under each of the four tabs: a row of « Acti… » · « the tabs are set by what they ask, each at page 1 with its rows gone » · and 13 more |
| S03 service: `phone` is sent with another value | 9 | « a row under a number other client accounts carry each row its own count, under each of the four tabs: a row of « Acti… » · « the states « Numéro partagé » on a server that does not narrow the list coming back from a client’s page to an older … » · and 7 more |
| P01 store: the fourth tab does not ask for the shared numbers | 21 | « a row under a number other client accounts carry each row its own count, under each of the four tabs: a row of « Acti… » · « the states « Numéro partagé » on a server that does not narrow the list choosing the tab, the rows at 0: the sentence… » · and 19 more |
| P02 store: the fourth tab asks a status too | 5 | « the states « Numéro partagé » on a server that does not narrow the list « Réessayer » asks again, with the focus on «… » · « the tabs are set by what they ask, each at page 1 with its rows gone » · and 3 more |
| P03 store: the tab's flag is not handed to the service | 8 | « a row under a number other client accounts carry each row its own count, under each of the four tabs: a row of « Acti… » · « the states « Numéro partagé » on a server that does not narrow the list coming back from a client’s page to an older … » · and 6 more |
| P04 store: the answer under the fourth tab is not checked | 16 | « the states « Numéro partagé » on a server that does not narrow the list choosing the tab, the rows at 0: the sentence… » · « the states « Numéro partagé » on a server that does not narrow the list choosing the tab, the rows with no count: the… » · and 14 more |
| P05 store: only the first row is checked | 4 | « « Numéro partagé » on a server that does not narrow the list on a first read — one row of three carries 0: no row, no… » · « « Numéro partagé » on a server that does not narrow the list on a first read — one row’s count is not a count: no row… » · and 2 more |
| P06 store: the check is made under every tab | 160 | « a page past the last reads the last one » · « a read that fails over rows keeps them, and says so apart » · and 158 more |
| P07 store: an answer with no row fails the check | 4 | « how many other accounts carry a row’s number an erase that ends after its page was left: nothing else reads the list … » · « the states empty, « Numéro partagé »: « Aucun numéro partagé », no button » · and 2 more |
| P08 store: a refused answer leaves the total of before | 7 | « the states « Numéro partagé » on a server that does not narrow the list coming back from a client’s page to an older … » · « the states « Numéro partagé » on a server that does not narrow the list « Rafraîchir » over the right rows, answered … » · and 5 more |
| P09 store: a refused answer leaves the page of before | 1 | « « Numéro partagé » on a server that does not narrow the list from its second page: back to page 1, with nothing to pa… » |
| P10 store: a refused answer leaves the rows of before | 7 | « the states « Numéro partagé » on a server that does not narrow the list coming back from a client’s page to an older … » · « the states « Numéro partagé » on a server that does not narrow the list « Rafraîchir » over the right rows, answered … » · and 5 more |
| P11 store: after a quiet read the sentence goes where a quiet failure goes | 7 | « the states « Numéro partagé » on a server that does not narrow the list coming back from a client’s page to an older … » · « the states « Numéro partagé » on a server that does not narrow the list « Rafraîchir » over the right rows, answered … » · and 5 more |
| P12 store: a refused answer is reported as a read that worked | 5 | « the states « Numéro partagé » on a server that does not narrow the list « Rafraîchir » over the right rows, answered … » · « « Numéro partagé » on a server that does not narrow the list on a quiet read — every row carries 0: the rows that wer… » · and 3 more |
| P13 store: a refused answer shows its rows all the same (the sentence over them) | 16 | « the states « Numéro partagé » on a server that does not narrow the list choosing the tab, the rows at 0: the sentence… » · « the states « Numéro partagé » on a server that does not narrow the list choosing the tab, the rows with no count: the… » · and 14 more |
| P14 store: the counts of the answer are not kept | 31 | « Tab: the search, « Rafraîchir », the tabs, « Trouver par e-mail », then for each row the row and its button; Enter on… » · « a row under a number other client accounts carry both marks and a number nobody proved: said last » · and 29 more |
| P15 store: a count outlives the rows it came with | 9 | « how many other accounts carry a row’s number a count leaves with its rows: another tab, another search, another page,… » · « how many other accounts carry a row’s number an erase that ends after its page was left: nothing else reads the list … » · and 7 more |
| P16 store: an erased client's row leaves its count behind | 2 | « how many other accounts carry a row’s number an erase that ends after its page was left: nothing else reads the list … » · « how many other accounts carry a row’s number an erased client’s row leaves with its count. The console is arriving on… » |
| P17 store: a row with no count is said to be on 1 other account | 32 | « a row the contact — a phone nobody proved » · « a row the contact — an address and a proven phone » · and 30 more |
| P18 store: an answer that arrives after its tab was left is written | 7 | « an answer that comes too late writes nothing another page » · « an answer that comes too late writes nothing another search » · and 5 more |
| V01 screen: a row is not given its count | 23 | « Tab: the search, « Rafraîchir », the tabs, « Trouver par e-mail », then for each row the row and its button; Enter on… » · « a row under a number other client accounts carry both marks and a number nobody proved: said last » · and 21 more |
| V02 screen: the fourth tab has another tab's label | 23 | « Tab: the search, « Rafraîchir », the tabs, « Trouver par e-mail », then for each row the row and its button; Enter on… » · « a row under a number other client accounts carry each row its own count, under each of the four tabs: a row of « Acti… » · and 21 more |
| V03 screen: the empty fourth tab has the title of « Tous » | 1 | « the states empty, « Numéro partagé »: « Aucun numéro partagé », no button » |
| V04 screen: the empty fourth tab has no line under its title | 1 | « the states empty, « Numéro partagé »: « Aucun numéro partagé », no button » |
| V05 screen: the empty fourth tab has the line of « Tous » | 1 | « the states empty, « Numéro partagé »: « Aucun numéro partagé », no button » |
| V06 screen: « Actifs » and « Bannis », empty, gain a line under their title | 2 | « the states empty, « Actifs »: « Aucun client actif », no button » · « the states empty, « Bannis »: « Aucun client banni », no button » |
| V07 screen: the labels are not in the order of the tabs | 16 | « Tab: the search, « Rafraîchir », the tabs, « Trouver par e-mail », then for each row the row and its button; Enter on… » · « a row under a number other client accounts carry each row its own count, under each of the four tabs: a row of « Acti… » · and 14 more |
| C01 cell: the line is not drawn | 23 | « Tab: the search, « Rafraîchir », the tabs, « Trouver par e-mail », then for each row the row and its button; Enter on… » · « a row under a number other client accounts carry both marks and a number nobody proved: said last » · and 21 more |
| C02 cell: the line is drawn and not declared for the table's measure | 4 | « a row under a number other client accounts carry both marks and a number nobody proved: said last » · « a row under a number other client accounts carry no address: beside the button that copies the number » · and 2 more |
| C03 cell: the line is not said to a screen reader | 4 | « a row under a number other client accounts carry both marks and a number nobody proved: said last » · « a row under a number other client accounts carry no address: beside the button that copies the number » · and 2 more |
| C04 cell: a screen reader hears the drawn words, not the page's sentence | 4 | « a row under a number other client accounts carry both marks and a number nobody proved: said last » · « a row under a number other client accounts carry no address: beside the button that copies the number » · and 2 more |
| C05 cell: the sentence is said with a second full stop | 4 | « a row under a number other client accounts carry both marks and a number nobody proved: said last » · « a row under a number other client accounts carry no address: beside the button that copies the number » · and 2 more |
| C06 cell: the sentence is said first, not last | 4 | « a row under a number other client accounts carry both marks and a number nobody proved: said last » · « a row under a number other client accounts carry no address: beside the button that copies the number » · and 2 more |
| C07 cell: the line is drawn above « Numéro non vérifié » | 2 | « a row under a number other client accounts carry both marks and a number nobody proved: said last » · « a row under a number other client accounts carry one other, a number nobody proved » |
| C08 cell: the line is drawn after the marks | 1 | « a row under a number other client accounts carry both marks and a number nobody proved: said last » |
| C09 cell: a blank number counts as a number | 1 | « a row under a number other client accounts carry nothing more — a blank number, whatever the count » |
| C10 cell: the line is drawn with no number at all | 2 | « a row under a number other client accounts carry nothing more — a blank number, whatever the count » · « a row under a number other client accounts carry nothing more — no number, whatever the count » |
| C11 cell: the line is drawn in the phone's style, not the grey | 1 | « a row under a number other client accounts carry in the grey of « Numéro non vérifié », with no colour, no icon and n… » |
| C12 cell: the line is drawn as a pill | 1 | « a row under a number other client accounts carry in the grey of « Numéro non vérifié », with no colour, no icon and n… » |
| C13 cell: the line is declared as one that cannot wrap | 6 | « table or blocks at the same widths with the line of a shared number as without it — a usual number nobody proved, on … » · « table or blocks at the same widths with the line of a shared number as without it — an address and a usual number, on… » · and 4 more |
| C14 cell: the line is a control (it takes the focus and a press) | 3 | « Tab: the search, « Rafraîchir », the tabs, « Trouver par e-mail », then for each row the row and its button; Enter on… » · « a row under a number other client accounts carry pressed on the line, the row opens the client’s page: the line takes… » · and 1 more |
| W01 words: in the row the count is not glued to the word after it | 24 | « Tab: the search, « Rafraîchir », the tabs, « Trouver par e-mail », then for each row the row and its button; Enter on… » · « a row under a number other client accounts carry both marks and a number nobody proved: said last » · and 22 more |
| W02 words: in the page's sentence the count is not glued | 17 | « a row under a number other client accounts carry both marks and a number nobody proved: said last » · « a row under a number other client accounts carry no address: beside the button that copies the number » · and 15 more |
| W03 words: in the row one account is said in the plural | 11 | « Tab: the search, « Rafraîchir », the tabs, « Trouver par e-mail », then for each row the row and its button; Enter on… » · « a row under a number other client accounts carry no address: beside the button that copies the number » · and 9 more |
| W04 words: in the row no other account says something | 13 | « a row the contact — a phone nobody proved » · « a row the contact — an address and a proven phone » · and 11 more |
| W05 words: the fourth tab is worded otherwise | 19 | « Tab: the search, « Rafraîchir », the tabs, « Trouver par e-mail », then for each row the row and its button; Enter on… » · « a row under a number other client accounts carry each row its own count, under each of the four tabs: a row of « Acti… » · and 17 more |
| W06 words: the empty tab's title is worded otherwise | 2 | « the states empty, « Numéro partagé »: « Aucun numéro partagé », no button » · « the words the list’s fourth tab, its empty state, and a server that does not narrow the list: word for word (decision… » |
| W07 words: the empty tab's line is worded otherwise | 2 | « the states empty, « Numéro partagé »: « Aucun numéro partagé », no button » · « the words the list’s fourth tab, its empty state, and a server that does not narrow the list: word for word (decision… » |
| W08 words: the older server's sentence is the lookup's | 6 | « the states « Numéro partagé » on a server that does not narrow the list choosing the tab, the rows at 0: the sentence… » · « the states « Numéro partagé » on a server that does not narrow the list choosing the tab, the rows with no count: the… » · and 4 more |
| K01 screen: a tab that takes the focus is not brought into view | 1 | « the fourth tab comes into view when the keyboard reaches it: 840 dp, text at 200 % » |
| P19 store: the answer is judged against the tab on screen when it arrives, not the tab it was asked under | none (expected: see above) | |
| C15 cell: the line takes a press of its own, with no button under it (a bare handler) | 2 | « a row under a number other client accounts carry pressed on the line, the row opens the client’s page: the line takes… » · « a row under a number other client accounts carry pressed on the line, the row opens the client’s page: the line takes… » |
| V08 screen: a row of « Actifs » or of « Bannis » is not given its count | 1 | « a row under a number other client accounts carry each row its own count, under each of the four tabs: a row of « Acti… » |
| P20 store: under « Actifs » and « Bannis » every count is 0 | 2 | « a row under a number other client accounts carry each row its own count, under each of the four tabs: a row of « Acti… » · « how many other accounts carry a row’s number as the page on screen was answered, under each of the four tabs; 0 for a… » |
| P21 store: an erase that ends after its page was left does not read the list again | 4 | « how many other accounts carry a row’s number an erase that ends after its page was left: nothing else reads the list … » · « how many other accounts carry a row’s number an erase that ends after its page was left: nothing else reads the list … » · and 2 more |
| P22 store: the store reads the list again when the console arrives on it too (the list reads itself: two reads) | 1 | « how many other accounts carry a row’s number an erased client’s row leaves with its count. The console is arriving on… » |
| P23 store: after an erase whose page was left, the list is read again whatever its rows carry | 5 | « how many other accounts carry a row’s number an erase that ends after its page was left: nothing else reads the list … » · « how many other accounts carry a row’s number an erase that ends after its page was left: nothing else reads the list … » · and 3 more |
| P24 store: an empty answer to a quiet read under the fourth tab is refused | 2 | « how many other accounts carry a row’s number an erase that ends after its page was left: nothing else reads the list … » · « « Numéro partagé » on a server that does not narrow the list no row at all passes, on a first read and on a quiet one… » |
| V09 screen: the older server's sentence is not announced | 5 | « the states « Numéro partagé » on a server that does not narrow the list choosing the tab, the rows at 0: the sentence… » · « the states « Numéro partagé » on a server that does not narrow the list choosing the tab, the rows with no count: the… » · and 3 more |
| V10 screen: every failure of the list is announced | 1 | « the states the first read fails: « Chargement impossible », the cause, « Réessayer », which gives the focus to « Rafr… » |
| T01 table: `errorIsLive` is ignored | 7 | « `errorIsLive`: a failure announced as it appears OPT-IN: the page’s error is announced only when the screen says so, … » · « `errorIsLive`: a failure announced as it appears `AdminStackedTable` passes it on » · and 5 more |
| T02 table: every failure is announced | 3 | « `errorIsLive`: a failure announced as it appears OPT-IN: the page’s error is announced only when the screen says so, … » · « `errorIsLive`: a failure announced as it appears `AdminStackedTable` passes it on » · and 1 more |
| T03 blocks: `errorIsLive` is not passed on to the table | 6 | « `errorIsLive`: a failure announced as it appears `AdminStackedTable` passes it on » · « the states « Numéro partagé » on a server that does not narrow the list choosing the tab, the rows at 0: the sentence… » · and 4 more |
| G01 store: the tab's enum gains a brace inside it (a named field) | 1 | « no store of the console has a member named after a password » |

### 15.4 Not checked here

- **The console against a real server.** In every test it is answered by a stand-in. That today's
  production server ignores `phone` (so the three tabs of before are unchanged, and the fourth
  says the « older server » sentence until B22.5 is deployed) was read in the server's code at
  `696d7e40`, not run.
- **A real browser, a real screen reader, text at 200 % in a real browser.** The owner's look,
  after the console's deploy. *(Looked at on 2026-12-25, « It shows »: §16. Nothing was said of
  a screen reader or of text at 200 %.)*
- **Production.** No row read. The « 3 clients » expected under the tab is a forecast from the
  counts of 2026-12-24.
- **The number too large to be a count**, in the console as it runs. The tests run on the Dart VM,
  where `1e999` is refused because it is not a whole number; compiled to JavaScript it would pass
  for one, and the model's check that the number is finite is for that. No test here runs compiled
  to JavaScript: that one check is held by reading.
- **P19**, as §15.3 says.

### 15.5 The independent review of the console's code (2026-12-25)

A second reader was given the console's commit (`473729db`) and this plan, with the task of
refuting the change. It read the code and ran tests of its own in a separate clean checkout.

**It could not refute what the change does.** It found no wrong account under the tab, no count on
another row, no false « older server » refusal, no race between two reads; the words are the
approved ones, letter for letter; no raw no-break space; the client app and MyWeli Pro untouched.

Its findings, the first two read again in the code before anything was changed:

| # | Finding | What was done |
|---|---|---|
| 1 | **An erase that ends after its page was left leaves the other rows out of date.** The page tells the list to drop the row and nothing reads the list again; a ban, in the same position, does read it. | Fixed (§15.1, point 11). Faults P21, P22, P23; one test drives it through the erase dialog. |
| 2 | **The « older server » sentence is not said aloud** when it replaces rows after « Rafraîchir » or on the way back from a page: it is drawn where a load's failure is drawn, which is no live region. | Fixed (§15.1, point 12). Faults V09, V10, T01, T02, T03. |
| 3 | « Words, not a control »: the assertions read a node above an `ExcludeSemantics`, and a bare press handler around the line left every test green. | A test presses the line, in the table and in blocks: the client's page opens. Fault C15. |
| 4 | Two tests said « on every tab » and used « Tous » only: a count answered as 0 under « Actifs » or « Bannis » left everything green. | Both go through the four tabs. Faults V08, P20. |
| 5 | The check against the tab the read left with is held by no test. | True, and it cannot be (§15.1, point 2; P19 in §15.3). |
| 6 | The cases of a number too large to be a count do not exercise the « finite » check on the Dart VM. | The test's comment says so; §15.4. |
| 7 | In the contact's tests, the « older server » row carried a count of 0, not an absent one. | It is sent with no count at all. Fault L09. |
| 8 | No test for an empty answer to a quiet read under the fourth tab (it behaved). | Added. Fault P24. |
| 9 | The plan said the service gains `phone`; it gained a yes or no. | §15.1, point 10. |
| 10 | The documents and the two images were not in the commit. | In this pull request. |

**Seen by the same reader, and left as they are:**

- At 480 points wide the console's top bar overflows by 105 points. It did before this change
  (the same at the parent commit), it stops at 588 points, and the console's narrowest supported
  width is 840.
- At 840 points with text at 200 %, the fourth tab is 240 points wide and 224 of them are in view
  until one scrolls sideways or the keyboard reaches it (§15.1, point 5). Arriving with that tab
  already chosen shows the same cut. Its words are whole; it is whole at 100 %, 130 % and 150 %.
- A blank number that a right server listed under the tab would sit there with no line (§11, first
  row).
- On the way back from a client's page the focus is on the page's frame, not on a control: an
  older behaviour of the list, not changed here.

**Not checked by that reader**, and said so: a real server, a real browser, a screen reader,
production.

---

## 16. After the builds: the three merges, the two deploys and the owner's look, as run (2026-12-25)

All times UTC. Each step on the owner's own word, quoted. No production row was read at any step,
and no test account, booking or payment was made.

| When | What | The owner's word |
|---|---|---|
| 18:32 | `main` had gained #1030 (documents). It is merged into the plan's branch with no conflict (`5d44e9a9`), and its twelve checks pass again. | « Merge 1028 and 1029 » |
| 19:08 | The plan, #1028, is merged by squash: `f19ef264` on `main`. Its tree is the tree of the head `5d44e9a9`. | the same |
| 19:09 | The server's branch is put on the new `main` (`git rebase --onto origin/main 4d8cc58c`: its head `887ad516` becomes `716ed428`). No file differs between the two heads under `backend/`, `web/`, `mobile/`, `infra/`, `docs/api/` or `.github/`. Its twelve checks pass on the new head. | the same |
| 19:44 | The server, #1029, is merged by squash: `3779a880` on `main`, the tree of `716ed428`. The push builds the image `api:3779a88` (run 51838413847, index `sha256:fc72c878…cecb`) and deploys nothing: staging is absent. | the same |
| 19:45 | The console's branch is put on that `main` (`git rebase --onto origin/main 887ad516`: `92355bee` becomes `3035f56b`; no file differs under the same folders). It stays a draft. | |
| 19:55 | `deploy-backend.yml` is started on `main` (run 51839640028: `environment=production`, `confirm=deploy`, `image_tag=3779a88`). It waits on the environment `backend-production`. | « Deploy it now » |
| 19:57 | The approval is sent through the API and read back: approved, for `backend-production`. | « Yes, approve it » |
| 19:59 | The run ends in success; its job took 90 seconds. `myweli-api-00079-r8v` gives way to `myweli-api-00080-jrt`. | |
| 20:06 | The server being merged and deployed (decision 460), the console's pull request is taken out of draft. Its thirteen checks pass on `3035f56b`; the iOS build had first found no macOS runner and was run again. | « Merge when green » |
| 20:18 | The console, #1031, is merged by squash: `9047330d` on `main`, the tree of `3035f56b`. | the same |
| 20:29 | `deploy-admin.yml` is started on `main` (run 51843740891, `confirm=deploy`). It waits on the environment `admin-production`. | « Deploy the console » |
| 20:31 | The approval is sent through the API and read back: approved, for `admin-production`. | « Yes, approve it » |
| 20:33 | The run ends in success; its job took 118 seconds. | |
| 20:41 | The owner's answer, after their look at « Clients ». | « It shows » |

**The server's deploy, read in the run's log.** `IMAGE_TAG: 3779a88`, « promoting existing »: the
image the push had built is taken as it is, not built again (index `sha256:fc72c878…cecb`).
`infra/gcp/service.yaml` is applied. The run's own checks pass: that digest serves, `/health`,
`ENV=prod`, `/providers` (the database answers). The log holds no error line.

**Read from a session afterwards.** At 20:00: `myweli-api-00080-jrt` takes 100 % of the traffic and
was created at 19:58:41; its image, `sha256:b29af476…20a2`, is the linux/amd64 manifest of that
index (read in the registry); `myweli-api-00079-r8v`, the way back, is still there and ready;
health `200`. Counted, and nothing else read, over the twenty minutes before: the new revision
had answered 11 times `200` and twice `401` (this session's two calls without a token), with no
log line at ERROR or above and no answer `5xx` on the service; the control, the revision before
it, shows 126 answers `200` in the same window, so the count reads what it says. At 20:34, half
an hour after the deploy: still 100 %, health `200`, 183 times `200`, the same two `401`, no
ERROR line, no `5xx`.

**What that deploy carries.** The image production served before was built from `e5e8a0df`
(B22.1). Between the two, #1029 is the only commit that changes a file under `backend/` or
`infra/gcp/`. No migration.

**What a session could not tell, as §9 said.** `GET /admin/users?phone=shared` without a token
answers `401` before the deploy and after it (both read). No authenticated read was made: no
session has read that the rows carry `phoneAlsoOn` in production, or that the filter lists the
shared numbers there.

**The console's deploy, read in the run's log.** The checkout took `9047330d`. The build was
`lib/main_admin.dart` with `USE_API_BACKEND=true` and `API_BASE_URL=https://api.myweli.com`. 329
files, of which 2 were sent and 327 were already there; then « Deployment complete ». The log
holds three error lines, all from the one step that is allowed to fail, in its own words: « A
project with this name already exists » (code 8000002).

**What that deploy carries.** The console's deploy before this one had built `1afa7550` (B22.2, the
same morning). Between the two, #1031 is the only commit that changes a file under `mobile/lib`,
`mobile/web`, `mobile/assets` or the two `pubspec` files: eight files, all of the console. One
other commit touches `mobile/` at all: #1026, one test file.

**Not read from a session: the live console.** It stands behind the owner's sign-in, and that was
not worked around. That the row and the tab are in what is served, and that they are answered by
the server of B22.5, is the owner's look and only that.

**The owner's look.** The question put was: « Does « Clients » show the tab « Numéro
partagé » with 3 clients? », with three things to look at: the tab counting 3 clients, side by
side; under each of the three numbers the grey line « Aussi sur 2 autres comptes »; the three
older tabs as before, with that line under those three clients. The answer: « It shows ». It
answers the question as put. It does not say apart that the second and the third were looked at,
and it says nothing of a screen reader or of text at 200 % (§11).

**`main`'s own checks, and a mistake of the session that ran these steps.** `main`'s run on
`3779a880` had one red check: « Web — Lighthouse », on `/connexion`, a largest contentful paint
of 2,915.5 ms against a limit of 2,900 (three measures: 2,490, 2,925 and 2,915.5; the middle one
counts). #1029 changes one file of `web/`, `web/lib/api/schema.ts`, which exports types only, and
the same tree had passed that check on the pull request's head minutes before. Run again at 20:20,
it passed. But `ci.yml` puts the runs of one ref in one group and cancels the one in progress:
that second run **cancelled `main`'s run on `9047330d`**, started 83 seconds earlier, with
seven jobs unfinished. The cancelled jobs were run again at 20:25, once nothing else was in
progress, and nine of the ten ended green. The tenth, « Analyze & Test », was thirty minutes
in when the next push to `main` (`1a0d3c3f`, #1032, at 20:56: another session's documents and
one data file of the screenshots tool) cancelled it by the same rule. **So on `main`,
« Analyze & Test » never ended on `9047330d`.** It had passed on the same tree on the pull
request's head (`3035f56b`). `main`'s next run, on `1a0d3c3f`, holds the same code (#1032 changes nothing under `mobile/`,
`backend/` or `web/`) and ended green at 21:29, ten jobs of ten, « Analyze & Test » among them.
`main`'s iOS build on `9047330d` first found no macOS runner; run again at 20:37, it passed at
20:51.

**Left as it is:** the measure of `/connexion` sits within 1 % of its limit and can fail again on
a slow runner.
