# Admin console, round 1 — the Salons list shows each salon's owner, and no longer hides rows

| | |
|---|---|
| **Module** | Admin console (Flutter Web, `mobile/lib/main_admin.dart`) and its API (`backend/routes/admin/`) |
| **Status** | **Approved 2026-12-21.** The owner signed off the UX, every sentence of §2.10 and the eight questions of §11 with « Approve as recommended » (decisions 347–354). Drafted 2026-12-20 and checked against the code by three reviewers the same day (37 findings, all folded in). **The backend half is merged and live**: PR #991 (`2c831c0f`), in production since 2026-12-21, revision `myweli-api-00073-nww` (built on `feat/admin-salons-owner-backend`; reviewed by four readers, one blocker and eleven smaller findings folded in). **The console half is merged and live**: PR #992 (`d40bb590`), deployed on 2026-12-22 at 03:27 UTC (`deploy-admin.yml`, run 50958780862, built from `d40bb590`). An independent review confirmed 23 findings, no blocker, all fixed before the merge. The live bundle cannot be read from outside its sign-in; the owner read the console and answered « It shows » to « does it show the new Salons list? ». **Decisions 355–357 (2026-12-22)**: six heard-only sentences approved; « Salons à valider » and a request's page emptied at the session's end (§6); the table's measure takes its frame off. Where the build differs from this text is listed in the console's roadmap entry (« Ce qui diffère de la spec »). |
| **Owner** | the project owner: the sign-off, each merge, the backend deploy, the console deploy |
| **Last updated** | 2026-12-22 |
| **PRD ref / phase** | §11.4 (FR-WEB-AD-*) · V1 |
| **BACKLOG item** | Batch 20 (the admin console), B20.1 · decisions 340–346 (answered 2026-12-20) and 347–354 (§11, answered 2026-12-21) |
| **ROADMAP entry** | [2026-12-20-admin-salons-list-owner-spec.md](../roadmap/entries/2026-12-20-admin-salons-list-owner-spec.md) · backend: [2026-12-21-admin-salons-list-owner-backend.md](../roadmap/entries/2026-12-21-admin-salons-list-owner-backend.md) · console: [2026-12-21-admin-salons-list-owner-console.md](../roadmap/entries/2026-12-21-admin-salons-list-owner-console.md) |
| **Skills checked** | myweli-dev-guardrails · myweli-backend-guardrails (both invoked for this spec) · [SYSTEM.md](SYSTEM.md) §11.2, §12, §13, §14, §15, §17 · [admin-console-ui.md](admin-console-ui.md) §2, §3 |

The owner's request, 2026-12-20: « I want to be able to see salon emails in the salons page ».

Every statement about today's code below was read on `main` at `c3b7d1c3`. The branch sits on
`1e3b5309` (#989), which changes nothing under `backend/lib`, `backend/routes` or `mobile/` (one
infra test under `backend/test/infra/`). « INFERRED » marks what
was not read. Lines are cited so the build can re-read them; they will have moved by then.

## 1. Goal & scope

### 1.1 The fact that shapes the feature

**A salon has no e-mail of its own.** The stored salon holds a phone and a WhatsApp number
(`backend/lib/src/providers_repository.dart:959-960`). The only address belongs to a person: the
salon's **owner account**. So the column is titled « Propriétaire », and it shows that account's
address.

Today the address shows in two places: one cut line in « Salons à valider » and the request's page.
A draft that never asked to go live is in neither, and no screen leads to its owner's address:
today it takes `curl` (`docs/DEPLOYMENT.md` §10.2), or the request page's web address typed by
hand with the salon's id.

### 1.2 What the owner decided (2026-12-20)

| # | Question | Answer |
|---|---|---|
| 340 | A phone under the address? | **Both phones**: the owner's sign-up phone, and the salon's own phone when it differs |
| 341 | Buttons | **« Copier »**, and « Écrire » only if it works in a real browser. Tested the same day: it does not (§2.7), so « Copier » only |
| 342 | Find a salon by its owner's address | **A separate box that takes one exact address** (the lookup the server already has) |
| 343 | Every address at once (copy all, CSV) | **Later** |
| 344 | The same block on the salon's own page | **Yes, in this round** |
| 345 | Marks | **Both**: « Relais Apple » and « Compte de revue » |
| 346 | What ships with the column | **The whole Salons list**: a « Brouillons » tab, the total, pages past the first 50 rows, « Rafraîchir », a search box that shows what it applies, and a message when a reload fails |

**Decision 342 brings one thing forward.** The lookup box is the first half of the console screen
that B0.25 and decision 141 keep « P3, later » (`docs/BACKLOG.md` B0.25;
[admin-pro-account-erase.md](admin-pro-account-erase.md) §1, §11). This round builds the **lookup
form only**. The erase button, its typed confirmation and the step-up password check stay in B0.25.
The owner confirmed that reading on 2026-12-21 (§11, decision 351).

### 1.3 In scope

1. **Backend, one PR, no migration.** `GET /admin/providers` returns each row's `owner`. One shared
   reader of « the salon's owner » for the list, the validation queue and the request's page. A
   stable order between pages, the same in both stores. `Cache-Control: private, no-store` on the
   admin answers.
2. **Console, one PR, after the backend is live.**
   - Salons list: the « Propriétaire » column; « Brouillons »; the total; a pager; « Rafraîchir »;
     a search box that shows its query; a line when a reload fails.
   - « Trouver par e-mail »: one exact address → the account's salons.
   - The salon's page: a « Propriétaire » card.

### 1.4 Out of scope (each stays in its own later round)

- Copy every address, CSV (decision 343).
- The salon's page beyond the owner card: the offer and the request shown there, the links between
  the pages, and the fault where « Marquer payé » merges a wrong answer into the page.
- A search by part of an address, the list's order as a product choice, and B16.8's unescaped
  search. This round changes neither what `q` matches nor what a wildcard does.
- Pagers on the four other lists that stop at 50 rows (Clients, KYC, Avis, Litiges). The pager is
  built as a shared widget so they are cheap later. « Journal » already has a pager and moves onto
  the shared one (§2.11).
- The reload line of §2.5 on the other lists. It is opt-in, and only Salons opts in (§2.5).
- Selecting text in the console, « Appeler », WhatsApp, « Écrire » (§2.7).
- The queue's one cut contact line and the request's owner card: they stay as they are drawn today.
- The erase of a Pro account from the console (B0.25).
- Emptying the other lists' stores when the session ends (§6).

### 1.5 Fit with the architecture

Backend: route (unchanged) → `AdminProviderService` (hydrates) → a new reader over
`MembershipRepository` + `ProviderAuthRepository`. No SQL outside repositories, no new table.
Console: model (typed reader) → `AdminService` → `AdminProvidersProvider` → screen and shared admin
widgets. No layer skipped.

## 2. UX & flows

### 2.1 Entry points

- Sidebar « Salons » → the list (`/admin/providers`).
- A row → the salon's page (`/admin/providers/{id}`), unchanged.
- « Trouver par e-mail », on the list → a dialog → a salon's page.

### 2.2 The list

**Above the table**, on one line that wraps: the tabs, then on the right « Trouver par e-mail ».

- Tabs: **Tous · Brouillons · Actifs · Suspendus**. « Brouillons » is the server's
  `status=draft`: every salon that is not online and not suspended (never published, waiting for
  validation, refused, or taken offline for non-payment). The tab row scrolls sideways when it
  does not fit, as « Salons à valider » does.
- Top bar: the search field, then « Rafraîchir ».

**Columns** (shares of the width in brackets): Salon (3) · **Propriétaire (4)** · Commune (2) ·
Statut (2) · Note (1) · Action (3).

**A salon with no name reads « Salon »** (`salonNameOr`, `kUnnamedSalon`; SYSTEM.md §17), in the
table, the stacked block and the dialog. Today's list draws « — » for a missing name and an empty
title for an empty one (`admin_providers_screen.dart:131`). « Brouillons » is where unnamed salons
are likeliest (INFERRED).

**Under the table**: « 12 salons » on the left (the server's `total` for the tab and the search);
« Précédent », « Page 2 », « Suivant » on the right. 50 rows a page.

- The line **stays mounted from the first answer on, while a page loads too**. Unmounting it takes
  the focus from the « Suivant » just pressed: the queue keeps its pager for that reason
  (`admin_salon_validations_screen.dart:137-143`; SYSTEM.md §13.5).
- While a page loads, the count keeps the last total and both buttons are disabled.
- It is hidden only on page 1 with a total of 0, and before the first answer.

### 2.3 The « Propriétaire » cell

| Case | The cell shows |
|---|---|
| An owner with an address | Line 1: the address, whole (see « The address » below). Line 2: the owner's phone. Line 3, only when it differs from line 2: « Salon : » and the salon's own phone. One button: « Copier l’e-mail ». |
| An owner with no address and a phone (an account older than the e-mail sign-in) | Line 1: « Pas d’e-mail », muted. Then the phone lines as above. The button is « Copier le numéro » and copies the owner's phone. A phone is never shown as if it were an address. |
| An owner with neither an address nor a phone | « Pas d’e-mail », muted. No phone line of the owner, **no button**: there is nothing to copy. Under it, « Salon : » and the salon's phone when it has one. |
| An Apple « Masquer mon adresse e-mail » address (ends in `@privaterelay.appleid.com`) | The address as stored, and the mark **« Relais Apple »**. |
| The store-review account | The address, and the mark **« Compte de revue »**. The copy button stays. |
| No active owner | « sans propriétaire », muted, no button. The words « Salons à valider » already uses. Under it, « Salon : » and the salon's own phone when it has one: it is the only contact left on the row. |
| A server older than this change (the row has no `owner` key) | « — ». Never « sans propriétaire »: absent means unknown. |

**The address.**

- It is drawn through `Formatters.breakableEmail`, so it breaks **only at its seams**: before its
  « @ », or before a « . » of its name part (SYSTEM.md §13.3; `core/utils/formatters.dart:349-370`).
  Left to the engine, a wrapped address is cut wherever the line runs out, which is why the queue
  cuts it with an ellipsis today (`admin_salon_validations_screen.dart:234-235`).
- The `Text` carries a `semanticsLabel` with the raw address: a screen reader never hears the marks.
- **« Copier » puts the raw address on the clipboard**, never the drawn one: the drawn one holds
  invisible break marks (U+200B). A test asserts that no such mark reaches the clipboard.
- In the table it holds in two lines at most; when one address of the page does not, the table
  becomes blocks (§2.4), where it has the whole width.

**The phones.** Each is drawn through `Formatters.formatPhoneNumber` and stays whole on **one**
line: a phone number may not break (SYSTEM.md §13.3). Two phones are « the same » when, digits
only, one ends with the other and the shorter has at least 8 digits. So `+225 07 07 07 07 07` and
`07 07 07 07 07` are one number and show once.

**The marks.** A neutral pill, `StatusChip` in its `neutral` kind, the console's pill for a fact
that is not an action (`widgets/status_chip.dart`). Capitalised like every pill (SYSTEM.md §21
row 34). Words, never colour alone (§13.6). **No tooltip**: a pill cannot take the keyboard's
focus, so a sentence in a tooltip would reach a mouse only. What each mark means is written in
full on the salon's page (§2.9), where there is room.

Other rules:

- **The owner only.** Managers, reception and collaborators are not listed. An ownerless salon can
  still have active members; the list does not show them (the team belongs on the salon's page,
  with a backend read, in a later round).
- **One owner, several salons**: the same contact on each of their rows.
- **The owner's name is not shown.** Accounts made by today's code have none
  (`backend/lib/src/db/postgres_provider_auth_repository.dart:275-280`), so the line would be empty
  on almost every row.
- **« Copier »** is an icon button, 48 dp, whose tooltip is its name. It copies and says
  « E-mail copié » (or « Numéro copié », the words the deposit sheet already uses), a 3 s success
  bar. Pressing it does **not** open the salon: the row's star and its action button already take
  their own press that way (`admin_providers_screen.dart:177-196`). No confirmation: nothing is
  changed.
- **A copy that fails** (a browser may refuse a clipboard write; INFERRED) says so in an error
  bar: « La copie a échoué. Réessayez. » The write is awaited before either bar shows.
- **A screen reader** hears the cell as one sentence, then the button:

| Case | The sentence |
|---|---|
| Address and phone | « Propriétaire : {adresse}, téléphone {numéro}. » |
| With the salon's phone | … then « Téléphone du salon : {numéro}. » |
| With a mark | … then « Relais Apple. » or « Compte de revue. » |
| No address | « Propriétaire : pas d’e-mail, téléphone {numéro}. » |
| Neither | « Propriétaire : pas d’e-mail. » |
| No owner | « Sans propriétaire. » |
| Older server | « Propriétaire : non disponible. » |

### 2.4 Narrow windows and 200 % text

Six columns do not fit beside the sidebar at 840 dp, and no window fits them at 200 % text. The
table then becomes **one column of blocks**, exactly as « Salons à valider » does: the salon's
name and status, then « Propriétaire » with its lines and its button, « Commune », « Note », then
the actions.

Whether the columns fit is **measured, never a constant**. The table stays a table only when all
of this holds:

1. every header and every wrapping cell keeps its longest word whole (`TextFit`), in the width its
   column has **after** what its controls and padding take: the status pill's padding, the star
   and the action button of « Action » (a control's label may not break), the copy button of
   « Propriétaire »;
2. for every address on the page: each seam piece is no wider than the cell's text width, and the
   marked address lays out in two lines at most;
3. every phone line is whole on one line.

Today's measure is private to the queue (`admin_salon_validations_screen.dart:149-256`). It
measures plain strings only and skips the owner column; in its blocks the salon's name with its
pills is a widget of its own, and every fact under it is text only. It cannot be moved as it is. The shared widget is **new work** (§2.11).

Computed from the tokens, not rendered: at 1440 dp and 1× the « Propriétaire » cell is about
298 dp, about 242 dp of text beside its button, enough for a long address in two lines; at 840 dp
the cell is about 138 dp, about 82 dp of text beside its button, so the list is always blocks
there.

### 2.5 States of the list

| State | What shows |
|---|---|
| Loading, nothing to show yet | The table's skeleton rows (as today). |
| **The tab, the search or the page changed** | The rows of the previous query are **removed** and the skeleton shows. Today they stay on screen under the new tab until the answer comes, and for ever if it fails (`admin_providers_provider.dart:52-57`). A row on screen always belongs to the query on screen (SYSTEM.md §12.1: a view says only what its provider holds). |
| Empty | « Tous », no search: « Aucun salon » · « Aucun salon n’est encore inscrit. » Other tabs: « Aucun brouillon » / « Aucun salon actif » / « Aucun salon suspendu », with « Aucun salon ne correspond à ce filtre. » With a search: « Aucun résultat » · « Aucun salon ne correspond à « {recherche} ». » and the button « Effacer la recherche ». |
| A page past the last (salons were removed meanwhile) | The last page that holds rows is read instead, as the queue does. |
| Error, nothing to show | « Chargement impossible », the failure's sentence, « Réessayer » (`AppErrorView`, as today). |
| **« Rafraîchir » fails while rows are shown** | The rows stay. A line above them: « La liste n’a pas été mise à jour. » then the failure's sentence, and « Réessayer ». Today nothing at all is said (`admin_data_table.dart:98` shows an error only with no rows). |
| « Rafraîchir » under way | The button is disabled until the answer; the rows stay. On success a 3 s bar: « Liste mise à jour », the words `BrandRefresh` already announces. |
| **A quiet re-read**: arriving on the list again with rows already held, coming back from a salon's page that changed the salon, or after a row's action | The rows stay. On success nothing is said. On failure, the same line as a failed « Rafraîchir ». |
| **After a row's action** (suspend, lift, feature) | The row takes the answer at once, as today; then the page is re-read quietly, so a salon that left the tab leaves the list, the total is right, and an emptied page steps back. |
| **An action and a reload cross** | A read asked before an action is thrown away when its answer comes: the action raises the list's sequence number as it starts (§5.2). Today the older answer overwrites the row with its old status. |
| Signed out, session ended | The console's session handling takes the admin to the sign-in. The list's rows, the salon's page and the dialog are emptied (§6). |

**The line is opt-in.** `AdminDataTable` gains a `refreshError` parameter; only the Salons screen
passes it this round. Seven other tables pass `error` beside rows, and their stores keep the
**old** rows when a load fails after a tab, search or page change (`admin_users_provider.dart:31-55`,
`admin_disputes_provider.dart:29-48`, `admin_audit_provider.dart:31-64`). There the line would
read « La liste n’a pas été mise à jour. » above rows of another tab or page than the one
selected. Each of those lists needs the « rows removed » rule first; that is its own round.

### 2.6 The search field

- It **shows the query it applies**. Today the field has no controller: after leaving the page and
  coming back, the list is still filtered and the box is empty
  (`widgets/admin_search_field.dart:28-30`, `admin_providers_provider.dart:68-71`).
- A clear button (« Effacer la recherche », 48 dp) shows while it holds text. It empties the field
  and reloads at once.
- **After either clear** (the field's own, or the empty state's « Effacer la recherche »), the
  focus goes to the search field: both buttons disappear when pressed.
- Enter applies, as today. The hint becomes **« Nom ou adresse du salon… »**: that is what the
  server matches (`postgres_providers_repository.dart:947-950`).
- **A query that holds an « @ » is not sent.** The search rides in the web address
  (`?q=`, `services/admin/admin_service.dart:158-167`), and the web address of every call is in the
  host's request log (decision 296; the privacy policy says so). With a column of addresses in
  front of them, an admin will type one there. The field keeps what was typed, the list is left as
  it is, and under the field: « Pour chercher une adresse e-mail, utilisez « Trouver par e-mail ». »
- A tab change puts the applied query back in the field: text typed and not submitted is dropped,
  so the field never shows one thing while the list applies another.
- The shared widget changes, so « Clients » gains the first three fixes. The « @ » rule is Salons'
  only: the Clients search has no other place to look an address up.

### 2.7 « Écrire » — tested, not offered

Tested 2026-12-20 on a release web build of a probe page, in the owner's Chrome:

- opened the way the app's helper does (`openExternalUrl`), a `mailto:` link **leaves an empty tab
  behind** (`url_launcher_web` 2.4.3 calls `window.open` with a blank target outside Safari);
- opened in the same tab (`webOnlyWindowName: '_self'`), the console stays as it was and no tab
  appears;
- **but no mail app opened either way.** On this Mac, macOS gives `mailto:` to Chrome itself
  (`LSHandlers`), and nothing in Chrome takes it. Flutter cannot tell: the call answers « opened »
  whatever happens.

A button that does nothing and says nothing is worse than no button. So this round ships
« Copier » only. « Écrire » can come back in the later contact round, built the same-tab way, once
a mail app or a webmail is set to take `mailto:` on the Mac and the click is seen to open it. Not
tested: Safari.

### 2.8 « Trouver par e-mail »

A secondary button on the list opens a dialog. It is a `FormDialog` opened with `showFormDialog`
(SYSTEM.md §15: no screen builds its own dialog; `test/unit/design_system_pin_test.dart:73-130`
pins it). Focus goes to the field and returns to the button on close.

- Title: « Trouver un compte Pro par e-mail ».
- One field, « Adresse e-mail », with the help line « L’adresse exacte du compte, en entier. »
- « Rechercher » (also Enter) and « Fermer » (also Esc). The dialog never closes on « Rechercher »:
  its results show inside it.

| Outcome | In the dialog |
|---|---|
| Empty | Under the field: « Saisissez une adresse e-mail. » Checked on submit only (§14 rule 2). |
| Not an address | Under the field: « Saisissez une adresse e-mail valide. » Both sentences are `Validators.email`'s, the app's one e-mail definition. |
| The server refuses the address (400 `invalid_input`) | Under the field, the same « Saisissez une adresse e-mail valide. » (§14: a fault that names a field goes to the field). |
| Searching | « Rechercher » shows its loader and keeps its size. Esc and « Fermer » wait for the answer, as in every `FormDialog`. |
| No account (404 `not_found`) | « Aucun compte MyWeli Pro n’est associé à cette adresse. » |
| Found | The result block below. It is announced (a live region) and takes the focus. |
| No connection | `kNoConnectionMessage`. The typed address stays in the field. |
| Any other failure | `kGenericErrorMessage` (« Une erreur est survenue. Réessayez. »). The typed address stays. |
| The session ends under the dialog | The dialog closes with the page; nothing typed is kept. |

**The result block.**

- « Compte créé le 12 nov. 2026 ».
- « Salons dont ce compte est propriétaire »: each salon's name and its status pill. A press closes
  the dialog (`popOwnRoute`), then opens the salon's page. With none: « Ce compte n’est
  propriétaire d’aucun salon. » An owned salon whose record is gone (the server gives no status)
  reads « Salon introuvable » and cannot be pressed.
- « Autres accès », only when there are any: the account's other accesses. The server's
  `memberships` holds **every** row of the account, the owner rows of the salons just listed
  included, and its `status` is the **access's**, not the salon's
  (`backend/lib/src/admin/admin_provider_account_service.dart:77-113`). So this list is the
  membership rows **minus** the active owner rows of salons already listed above. Each line: the
  salon's name (« Salon » when it has none), the role in the app's words (`teamRoleLabel`:
  « Propriétaire », « Manager », « Réception », « Collaborateur »), and the access in words:
  « Actif », « Invitation en attente », « Accès retiré ». A press opens the salon's page. An
  access row always has its salon in production: the database refuses a member row without one
  (`provider_members.provider_id` references `providers`, `migrations.dart:713`).

The address is sent in the **body** of `POST /admin/provider-accounts/lookup`, never in a web
address, so it is in no request log. That is why this is a separate box and not the search field
(decision 342). The dialog keeps nothing once closed. The lookup returns no name, phone or KYC
(`admin_provider_account_service.dart:58-66`), and the dialog shows none.

`FormDialog` needs two small changes, listed as new work: its child must be able to submit it
(Enter in the field; `admin-console-ui.md:41` promises it and no caller does it today), and its
content is 420 dp wide, which the result block must fit at 200 % text (it scrolls; measured in the
layout test).

### 2.9 The salon's page

Under the salon's card, a card **« Propriétaire »**:

- « E-mail »: the address (drawn and copied as in §2.3) with its copy button, or « Pas d’e-mail ».
- Under a marked address, its mark and one muted line that says what it means:
  « Adresse masquée par Apple. Un message n’arrive que s’il part d’une adresse MyWeli. » or
  « Compte de démonstration des stores. Cette adresse ne reçoit aucun e-mail. »
- « Téléphone »: the owner's, with its copy button.

The salon's own phone is already the « Téléphone » row of the salon's card. It is drawn raw today
(`admin_provider_detail_screen.dart:203`); it goes through `Formatters.formatPhoneNumber` so the
two cards write a number the same way.

The card is read from `GET /admin/salons/{id}/validation`, which already answers for any salon id
with the owner's address and phone (`salon_validation_service.dart:370-427`), and which the
console already calls for the request's page. The page's other reads do not wait for it.

| State | The card shows |
|---|---|
| Loading | Two skeleton bars. |
| No active owner | « sans propriétaire », muted. |
| The read failed | « Propriétaire non chargé. » and « Réessayer ». The rest of the page stays. |
| A server without the route | The card is not drawn. Production has served the route since B0.18; this is for a local server. |

**Narrow windows.** The page is a fixed row of two columns, 2 : 3, never measured
(`admin_provider_detail_screen.dart:172-185`). At 840 dp the left column has about 131 dp of text
beside a copy button (computed), and « @privaterelay.appleid.com » does not hold on a line there
even at the default text size. So the two columns **stack**, the owner card at full width, when an
address's seam pieces or a phone do not hold in the left column. The request's page is the
precedent for stacking only: it stacks under a fixed width times the text scale
(`admin_salon_validation_detail_screen.dart:81-84`, `:269-273`). Measuring the address and the
phone is new code here, with its own test (§2.4: measured, never a constant).

### 2.10 Copy to approve (every new French sentence)

Where the first draft invented a sentence and the app already had one, the app's is used. Each is
marked « existing ».

- **Column and tabs:** « Propriétaire » · « Brouillons » · « Pas d’e-mail » · « Salon : » ·
  « sans propriétaire » (existing) · « Relais Apple » · « Compte de revue » · « Salon » (existing,
  a salon with no name).
- **Buttons and their names:** « Copier l’e-mail » · « Copier le numéro » · « Rafraîchir »
  (existing) · « Effacer la recherche » · « Précédent » · « Suivant » (both existing) ·
  « Trouver par e-mail ».
- **Bars:** « E-mail copié » · « Numéro copié » (existing) · « La copie a échoué. Réessayez. » ·
  « Liste mise à jour » (existing).
- **List:** « 1 salon » / « 12 salons » · « Page 2 » · « Nom ou adresse du salon… » ·
  « La liste n’a pas été mise à jour. » · « Pour chercher une adresse e-mail, utilisez « Trouver
  par e-mail ». » · « Aucun salon n’est encore inscrit. » · « Aucun brouillon » ·
  « Aucun salon actif » · « Aucun salon suspendu » · « Aucun résultat » ·
  « Aucun salon ne correspond à « {recherche} ». »
- **Dialog:** « Trouver un compte Pro par e-mail » · « Adresse e-mail » ·
  « L’adresse exacte du compte, en entier. » · « Rechercher » · « Fermer » ·
  « Saisissez une adresse e-mail. » · « Saisissez une adresse e-mail valide. » (both existing) ·
  « Aucun compte MyWeli Pro n’est associé à cette adresse. » (existing, the first sentence of the
  Pro sign-in's message) · « Compte créé le {date} » · « Salons dont ce compte est propriétaire » ·
  « Ce compte n’est propriétaire d’aucun salon. » · « Salon introuvable » · « Autres accès » ·
  « Actif » · « Invitation en attente » · « Accès retiré » · the four role words (existing).
- **Salon's page:** « Propriétaire » · « E-mail » · « Téléphone » · « Propriétaire non chargé. » ·
  « Adresse masquée par Apple. Un message n’arrive que s’il part d’une adresse MyWeli. » ·
  « Compte de démonstration des stores. Cette adresse ne reçoit aucun e-mail. »
- **Heard, not seen** (§2.3): « Propriétaire : {adresse}, téléphone {numéro}. » ·
  « Téléphone du salon : {numéro}. » · « Propriétaire : pas d’e-mail, téléphone {numéro}. » ·
  « Propriétaire : pas d’e-mail. » · « Sans propriétaire. » · « Propriétaire : non disponible. »

Two choices inside this list, both settled on 2026-12-21 as written here (§11, decision 347):

- **« e-mail » on the copy button**, not « adresse »: the same screen says « adresse » for the
  salon's street (the hint, and the « Adresse » row of the salon's page).
- **« Compte créé le »**: the console says « Inscrit le » on a client's page
  (`admin_user_detail_screen.dart:147`). « Inscrit le 12 nov. 2026 » is the alternative.

### 2.11 Reuse, and what is new

Reused as they are: `AdminSegmentedControl`, `StatusChip`, `AppButton`, `AppTextField` +
`FieldErrors`, `InlineFeedback`, `AppSnackBar`, `AppErrorView`, `LabelValueRow`,
`Formatters.breakableEmail` / `formatPhoneNumber` / `count`, `Validators.email`, `salonNameOr`,
`teamRoleLabel`, `popOwnRoute`, `showFormDialog`.

Changed shared widgets:

- **`AdminDataTable`**: `refreshError` (the line of §2.5, opt-in) and an empty-state action
  (`emptyActionText`, `onEmptyAction`) for « Effacer la recherche ».
- **`AdminSearchField`**: `value`, `onSubmitted`, `onClear`; it becomes stateful and **follows**
  `value`, because the empty state's button changes the query from outside it. An optional
  message under the field for the « @ » rule.
- **`FormDialog`**: its child can submit it (Enter).
- **`TextFit`**: one new measure for an address (each seam piece within the width; the marked
  address in N lines at most). Its token split does not know U+200B today
  (`core/utils/text_fit.dart:56-59`).

New shared admin widgets (added to SYSTEM.md §11.2):

- **`AdminOwnerContact`**: the cell and the card's rows. It takes plain values (address, phone,
  the salon's phone, the review flag, known or unknown), so the list's model and the validation
  view's model both feed it.
- **`AdminPager`**: total, the noun pair, page, `hasPrev`, `hasNext`, two callbacks. The queue's
  private pager and « Journal »'s own copy (`admin_audit_screen.dart:159-195`) both move onto it,
  so the console has one pager. The widget only draws; **each screen decides when it shows**:
  Salons as §2.2 says; the queue as today (its golden must not change); « Journal » as today
  (hidden while loading and with no rows). « Journal »'s line is laid out a little differently
  today (`Text` and a `Spacer`, against the queue's `Expanded(Text)`); it takes the queue's
  layout, which changes only how a long count wraps. No test draws the « Journal » screen today,
  so one is written **before** the move (§8).
- **`AdminStackedTable`**: the measure of §2.4 and the blocks. A **new API**, with unit tests: per
  column, its strings with their style **and** the fixed width its controls and padding use; the
  blocks take widgets, not strings. The queue moves onto it, and its golden must come out
  byte-identical.

## 3. API & contract

### 3.1 `GET /admin/providers` — one new key per row

```jsonc
{
  "items": [
    {
      "id": "provider_…", "name": "…", "status": "draft",   // the salon document, unchanged
      "owner": {                                            // null when no active owner
        "accountId": "…",
        "email": "…",            // string | null
        "phone": "…",            // string | null
        "reviewAccount": false
      }
    }
  ],
  "page": 1, "pageSize": 50, "total": 12
}
```

- **`owner`** is the salon's **active owner row linked to an account**: `role = owner`,
  `status = active`, `account_id` set. With several (never by design), the earliest invited:
  the definition `activeOwnersOf` already applies (`membership_repository.dart:133-138`).
- **`email`** = `member.emailOrNull ?? account.email`. Always `emailOrNull`: an owner row of a
  phone-registered account holds a phone number in its e-mail column (`:53-62`).
- **`phone`** = the account's `phoneNumber`, with `''` turned into `null` (a team member's bare
  account holds `''`). It is the contact number typed at sign-up, not the salon's, and nobody
  verified it (decision 142).
- **`reviewAccount`** = the address is the store-review demo identity (`isDemoIdentity`). Computed
  on the server, so the constant has one home; the console holds no copy of that address.
- « Relais Apple » is not a key: the console tests the address's ending. Nothing is stored about it.
- The key is **additive**. Today's console ignores it. Status, `q`, `page`, `pageSize` and the
  clamps are unchanged.

### 3.2 The same reader behind the queue and the request's page

`GET /admin/salon-validations` and `GET /admin/salons/{id}/validation` keep their shapes. Their
owner now comes from the same reader. Written out, because one existing test depends on it:

| Field | Formula | Changes? |
|---|---|---|
| The queue's `ownerContact`, the request's `contact` | `member.emailOrNull ?? reader.phone ?? member.email` | One edge, below. **Not** the reader's `email`: that one falls back to the account's address, and `backend/test/validation/salon_validation_service_test.dart:830` pins a phone (`startsWith('+225')`) for a phone-registered owner. |
| The request's `owner.email` | `reader.email` (= `member.emailOrNull ?? account.email`) | No. |
| The request's `owner.phone` | `reader.phone` | `''` becomes `null`. |
| The request's `owner.reviewAccount` | new, additive | New key. |

So the two screens can differ for one kind of owner, on purpose: a phone-registered owner whose
account also holds an address shows the **phone** on the queue's line (as today) and the
**address** in the Salons list.

The one edge: an owner whose account phone is `''` and whose row holds no address used to give
`''` (a blank cell). `reader.phone` is `null` there, so the formula now gives the row's stored
contact.

### 3.3 Order, in both stores

Postgres sorts the list by `rating DESC` alone (`postgres_providers_repository.dart:958-959`).
Most salons are drafts with the same rating, and Postgres promises no order among equals between
two queries: with a pager, a salon could show on two pages or on none.

- The order becomes **`rating DESC, id COLLATE "C" DESC`**, a named constant beside
  `kProviderDiscoveryOrder` (`:61-68`). `COLLATE "C"` is byte order, the order Dart's
  `String.compareTo` gives, so the two stores can agree.
- **The in-memory store sorts the same way.** Today it keeps insertion order: the two stores
  differ, and `docs/design/twin-fidelity-survey.md` row A-P4 records it. BACKEND.md §5 asks a PR
  that changes a store's method to bring its twins into agreement, with one contract case run on
  both. This PR does it and closes row A-P4.
- **« Newest first » is true of salons created by the app**: their ids are
  `provider_<microseconds>`. Seed ids (`provider1`…) sort by their letters, not by age.

### 3.4 `Cache-Control`

No admin route sets `Cache-Control` today, the validation queue included, though it already
returns owner contacts. `backend/routes/admin/_middleware.dart` adds `private, no-store`
(`kPrivateNoStore`) to **every answer that passes back through it**: every admin handler's answer,
the sign-in's and the refresh's (they carry tokens), and the gate's own 401 and 403.

It cannot add it to an answer built outside it, and the claim is worded that way everywhere: a
handler that throws (the observability layer builds the 500, and the 400 `invalid_body` of a
wrongly typed body field, which the lookup route can answer), the query check's 400, the
origin gate's 403, the sign-in limiter's 429, the browser's CORS preflight, and a path no route
matches. None of those carries an account's data.

**The router's « no route here » must pass through untouched** (found by the build's review,
2026-12-21). dart_frog mounts `/admin/providers` before `/admin/providers/<id>`; the first mount
also matches the second's paths, answers the shared `Router.routeNotFound`, and the root router
moves on only when it gets that very object back. A gate that copies every answer to add the
header breaks that: every admin route under an `<id>` answers 404. The gate lets that one object
through, and `backend/test/admin_gate_routing_test.dart` pins it over a socket, behind a real
router: no test that calls the middleware directly can see it.

### 3.5 `docs/api/openapi.yaml`

- `/admin/providers`: `status` gains `draft` (the server accepts it, the contract omits it); one
  sentence on what `q` matches and on the order; items typed as the salon document plus `owner`.
  **As built:** the item is an open object (`additionalProperties: true`) with `id`, `name`,
  `status`, `featured` and `owner` declared, not a `Provider`: on Postgres the list's row is the
  stored document plus `featured` and `status`, never hydrated, so its `services` and
  `availability` are the stored copies (§12).
- A named schema **`AdminSalonOwnerContact`** (closed: `accountId`, `email`, `phone`,
  `reviewAccount`), nullable on the item.
- The request's owner schema (closed, `:4308-4330`) gains `reviewAccount`.
- The lookup's description (`:5159-5170`) is reworded: the console now calls it, and it no longer
  « lands in a terminal » only.
- Then `npm run gen:api` in `web/`: CI fails when `web/lib/api/schema.ts` drifts.

### 3.6 Console service

- `AdminService.providers(...)` gains nothing but is read with its `total`.
- `AdminService.findProviderAccount(String email)` → `POST /admin/provider-accounts/lookup`, typed
  (`AdminProviderAccountLookup`: account id, address, created date, owned salons, memberships).
  First caller of that route in the console. It passes `routeMayBeMissing: false`: with the
  default, a plain 404 reads « Le serveur ne gère pas encore la validation des salons. »
  (`admin_service.dart:487-493`), and here a 404 means « no account ».
- The dialog words each failure **by its code**, not by the service's sentence: the service
  answers « Introuvable. », « Données invalides. » and « Une erreur est survenue. » (`:554-578`),
  none of which is §2.8's.
- `AdminService.salonValidationDetail(id)` exists; the salon's page becomes its second caller.

## 4. Data model

No table, no column, no index, no migration. The two extra reads use existing queries:
`provider_members` by `provider_id = ANY(...)` filtered on role and status
(`postgres_membership_repository.dart:50-71`), and `provider_users` by primary key
(`postgres_provider_auth_repository.dart:504-518`).

## 5. Architecture & patterns

### 5.1 Backend

- **`SalonOwnerContacts`** (new, `backend/lib/src/access/salon_owner_contacts.dart`): given salon
  ids, one `activeOwnersOf` and one `accountsByIds`, returning per salon the owner row, the
  account, and the derived `email`, `phone`, `reviewAccount`. No ids → no query. No owner → the
  account read is skipped.
- `AdminProviderService.list` calls it for the page and returns **a copy** of each row:
  `{...row, 'owner': …}`. Never a write on the row: the in-memory store hands out its stored maps
  (`providers_repository.dart:642-655`), and the public salon route spreads that same map into its
  answer (`backend/routes/providers/[id]/index.dart:42`), so a write would put the owner's address
  in the **public** payload there.
- The hydration lives in the **service**, not in `listForAdmin`: `AnalyticsService.northStar`
  calls `listForAdmin` with `pageSize: 100000` (`backend/lib/src/admin/analytics_service.dart:121`).
- `AdminProviderService` takes the reader as a required argument (wiring at
  `dependencies.dart:1106-1115`; five test construction sites).
- `SalonValidationService` **builds** the reader from the two repositories it already holds. Its
  constructor does not change, so its three other construction sites do not either.
- The list's order is the named constant of §3.3, so a test can sort rows of its own with it.
- `backend/test/demo/demo_locks_inventory_test.dart` lists the files that read the demo identity.
  The new file is added there with what it does (« marks the review account on the admin's lists;
  refuses nothing »).
- Comments that say the lookup's answer « lands in a terminal »
  (`admin_provider_account_service.dart:58-63`, `routes/admin/provider-accounts/lookup.dart:8-10`)
  are reworded with the console as its second reader.

### 5.2 Console

- `AdminSalonOwner` (model): a typed reader of a row's `owner` that tells **absent** (unknown),
  **null** (no owner) and **present**; `isAppleRelay` is a test on the address's ending.
- `ValidationOwner` (`models/admin_salon_validation.dart:373-422`) reads `reviewAccount`.
- `AdminProvidersProvider`:
  - four statuses; `page`, `total`, `hasPrev`, `hasNext`; a `query` getter (the field follows it);
  - a sequence number so a late answer never overwrites a newer one (the queue's pattern,
    `admin_salon_validations_provider.dart:53-77`), raised by a row's action too;
  - rows cleared when the query changes, kept on « Rafraîchir » and on a quiet re-read;
  - a `refreshError` apart from the load's error;
  - after a row's action: the row patched, then a quiet re-read of the page. The patch keeps the
    row's `owner`: the action's answer is the salon alone, and the merge is `{...row, ...answer}`;
  - emptied when the session ends (§6).
- `AdminUsersProvider`: a `query` getter, for the shared search field.
- `AdminProviderDetailProvider`: the owner read beside the salon's, keyed to the salon's id (its
  id guard, `:48-60`, fits a second read), with its own loading and error, so a failed owner read
  never blanks the page. Emptied when the session ends.
- The lookup's state lives in the dialog and dies with it.
- `test/unit/admin_management_providers_test.dart:94` and `:152` call `setFilter(1)` for
  « Actifs »; with « Brouillons » second the index moves, and both tests change. The filter is set
  by status, not by position.
- Tokens only (SYSTEM.md); no new colour, size or duration.

## 6. Security & privacy

- **Who can read it.** Only an admin: `/admin/*` is deny-by-default (`_middleware.dart`, T17). The
  list is not audited, like every read-only admin view.
- **What changes.** One request now returns up to 100 owners' addresses and phones. Before, an
  admin token already read the same contact one salon at a time (the validation view answers for
  any salon id), and the queue returned one per pending row. The list makes it 100 per request.
- **Residual, written down.** A stolen admin **session** reads every owner's contact in pages of
  100: an access token for 15 minutes, or a refresh token until 30 minutes idle and 12 hours at
  most. The admin sign-in has no second factor, and these reads are not audited (T82's residual).
  The owner accepted this for now on 2026-12-21 (§11, decision 352); the second factor is its own
  round.
- **What an address is for.** The store forms declare a Pro's e-mail and phone for the app's
  functions and account management only, never marketing or « developer communications »
  (`play-store-forms.md` Data safety, `app-store-forms.md`). The console shows the address so the
  team can write to an owner **about their account or their salon**. Any other use needs the forms
  and the privacy policy changed first, on the owner's decision (§12). Read on 2026-12-20: the
  policy says « nous ne faisons ni publicité, ni profilage »
  (`web/app/politique-confidentialite/page.tsx:50`) and has no sentence on the team writing to a
  Pro by e-mail; a search of the CGU found none either (a search, not a full read).
- **No leak into the public salon.** §5.1's copy rule, pinned by a test on the in-memory store,
  where the leak would happen (on Postgres every read builds a fresh map, so a Postgres-only test
  would see nothing).
- **Nothing logged.** The server logs the path and the error's type only
  (`observability/request_middleware.dart:93-104`). The lookup sends its address in the body. The
  list's search is the one place an address could reach a web address, and §2.6 stops it. No new
  log line. The console reports errors nowhere today (its build has no `SENTRY_DSN`); nothing here
  adds an address to an error message.
- **No shared DTO.** The owner object is built key by key. Never `Member.toJson` (it prints the raw
  e-mail column) nor `ProviderAccount.toJson`.
- **The clipboard** holds what the admin copied, on the admin's own machine. Any process of that
  macOS user can read it, a Claude session on the same Mac included. Copy an address when it is
  needed, not before.
- **The session's end.** `AdminProvidersProvider` is app-wide (made in `main_admin.dart`) and nothing
  empties it at sign-out or when the server ends the session
  (`admin_auth_provider.dart:78-97`). With addresses in its rows, it is emptied on both, with the
  salon's page store; the dialog closes. The other lists' stores hold clients' phones today and
  are not emptied either: named in §12, not fixed here.
  **Since decision 356 (2026-12-22)** « Salons à valider » and a request's page are emptied the
  same way (`AdminSalonValidationsProvider`, `AdminSalonValidationDetailProvider`): they hold the
  same owners' contact. A decision still out when the session ends writes nothing, and moves no
  queue and no count; one that was waiting its turn behind it is never sent. If someone has signed
  in again and the page shows that same request when the old answer lands, the page reads its
  request again (the server did decide it). The queue's page takes §12.1's rule with it: nothing
  asked yet is the loading shape, so a queue emptied under its own page never reads « Aucun
  salon en attente. » while the login comes in. **Two limits, accepted:** (1) the old answer
  moves no queue and no count, so a new session that sits on the queue when it lands keeps that
  request under « En attente », and in the sidebar's number, until « Rafraîchir » or the next
  visit — it needs a sign-out and a sign-in inside one request's lifetime; (2) a decision keeps
  its turn until it answers, and the two decision calls have no time limit of their own: if one
  hangs, the next session's decisions wait behind it until the browser gives up, and its request's
  bar turns meanwhile. `test/infra/admin_session_end_guard_test.dart` lists which stores are emptied and
  which are not yet, and fails when a new store is on neither list.
- **Caching.** §3.4.
- **Reading production after a deploy.** `docs/DEPLOYMENT.md` §10.1: nobody pastes a person's
  address into a Claude session, and the admin token is never in one. §9 names who reads what.
- **Docs that rest on the list not carrying addresses**, each gaining its sentence in the backend PR:
  - `docs/BACKEND.md` T17: the list returns each owner's address and phone; the residual above;
    `no-store` on the answers of §3.4, in §3.4's words.
  - `docs/BACKEND.md` T83: an admin can now list owners' addresses, so the lookup's exact-match
    rule protects those from nobody; it still bounds accounts that own no salon (team members),
    which no list shows; the console is the lookup's second caller.
  - `docs/DEPLOYMENT.md` §10.2 step 3: « never printed whole » now also because the list carries
    the owner's address and phone. The step's commands do not change, and the written erase
    procedure stays the only way to erase. The procedure is approved text (decisions 142, 148):
    the owner said yes to the sentence on 2026-12-21 (§11, decision 349), and a dated line goes in
    the procedure's header.
- **Test data.** No real person's address in a test, a fixture, a doc or a log: `example.com`,
  `.test`.

## 7. Performance

Two more round trips per list page (4 instead of 2), whatever the page size. No N+1. The owner
object adds about 120 bytes a row. The dashboard's large read is untouched (§5.1). The in-memory
sort (§3.3) is the test store's only.

## 8. Testing plan

**Backend**

1. The reader: an owner with an address; an older owner with a phone in the e-mail column (address
   null, phone set); account phone `''` → null; an owner with neither; no owner; a revoked owner;
   an invitation only; one owner of two salons; a relay address returned as stored; the review
   account flagged; an owner row whose account is gone.
2. **No write on the row**: after `list()`, the salon read by id and the public salon answer hold
   no `owner` key (in-memory store).
3. **No N+1**: counting fakes see one `activeOwnersOf` and one `accountsByIds` for a page of 1 and
   of 100, and none for an empty page.
4. The route: 401 without a token; 403 with a Pro token and with a client token; the clamps; 405.
   `Cache-Control` on the 200, on the gate's 401 and 403, on one other admin route, and on the
   sign-in's answer. A list handler made to throw answers the error envelope alone: no row, no
   address.
5. Contract: the 200 answer against the contract, **and `items[i].owner` checked on its own
   against `AdminSalonOwnerContact`**. The checker treats the salon document as opaque
   (`backend/test/contract/openapi_shape.dart:18`), so a test of the whole item would accept any
   `owner`. **As built:** the item is no longer a `Provider` (§3.5), so the checker sees `owner`
   in the whole answer; the test forges five wrong items and each is refused.
6. The queue and the request's page answer as before (their existing tests, the `+225` one of
   §3.2 included), plus `reviewAccount`, plus §3.2's one edge.
7. **The order.**
   - The constant, in `backend/test/db/postgres_repositories_test.dart` (CI): rows of the test's
     own, given **out of id order** in a `VALUES` list and sorted with the constant, as the
     discovery order is tested (`:1864-1882`). Salons created through the repository arrive in id
     order, so a test that only creates and lists would pass without the tie-break.
   - Two pages scoped by a `q` only the test's salons match: the `providers` table is not emptied
     between tests in CI.
   - One contract case run on both stores: equal ratings come back by id, descending.
8. The same service against Postgres in CI, where `providers.data` is stored as a JSON string.
9. The demo inventory lists the new file.
10. Each new guard watched red once by its mutation, on committed work (the copy rule; the opaque
    contract check; `emailOrNull`; the `''` phone; the header; the tie-break; the queue's formula).

**Console**

0. **Harness** (`mobile/test/support/admin_console.dart`), new work before the tests can be
   written: `FakeAdminServer` answers `/admin/providers` per (status, q, page) or through a
   responder (today one answer serves every query); a `lookup` answer and a way to fail with no
   answer at all (« no connection »); `detail['provider_9']` (the salon-page fixture; today every
   salon-page test would draw « Propriétaire non chargé. »); `AdminUsersProvider`, `/admin/users`
   and its route; `AdminAuditProvider`, `/admin/audit` and its route; a clipboard mock. Tabs, pages and late answers are also tested at unit level
   with a `MockClient`, as `test/unit/admin_salon_validation_providers_test.dart` does.
1. The model: absent key, null, address, phone only, neither, a malformed value (→ unknown).
2. The Salons table: each case of §2.3; « — » for an older server; the salon's phone shown only
   when it differs, with `+225…` and the local form counted as one; a salon with no name reads
   « Salon ».
3. « Copier » puts the **raw** address on the clipboard (no U+200B), says so, and does not open
   the salon; a refused write shows the error bar; no button when there is nothing to copy.
4. Tabs, total, pager: « Brouillons » asks `status=draft`; next and previous ask the right page; a
   late answer does not overwrite a newer one; a page past the last falls back; the pager stays
   mounted and keeps the focus while a page loads.
5. §2.5's states: rows removed when the tab changes and the read fails; the line when
   « Rafraîchir » fails and when a quiet re-read fails; no bar after a quiet re-read; after an
   action the page is re-read and a read asked before the action is dropped.
6. The search field: it shows its query after leaving and coming back; both clears reload and put
   the focus in the field; a tab change restores the applied query; **no request to
   `/admin/providers` carries an « @ »**, and the sentence shows. The same first three on
   « Clients ».
7. The lookup dialog: each row of §2.8's table; Enter submits; the result takes the focus;
   « Autres accès » leaves out the owner rows already listed and words each access; a gone salon
   cannot be pressed; the address is in the body and in no web address; the dialog closes when the
   session ends.
8. The salon's page: the four states of §2.9; the mark's sentence; both phones formatted.
9. The session's end: after sign-out and after a session ended by the server, the list's store and
   the salon's page store hold nothing.
10. **Layout** at 840 dp and 1440 dp, at 1× and 2×, with a long address, a relay address and both
    phones: the Salons list (`test/a11y/admin_salon_validation_layout_test.dart` already draws it;
    its fixture gains the owner), **the salon's page**, and the dialog with a result. Named gates:
    - **each phone**: the lines it is drawn on are read, and there is one, equal to the formatted
      number (`test/a11y/booking_contact_test.dart:38-57` does this; its `linesOf` moves to a
      shared helper). `expectNoMidWordBreak` cannot see it: it splits at spaces, a formatted
      number is pairs joined by spaces, so a number on two lines passes it
      (`test/a11y/_a11y.dart:329-347`). Watched red once with a phone forced onto two lines;
    - **each address**: the drawn text found, its lines read, each break at a seam;
    - `expectNoMidWordBreak` on the words; the tap-target and label guidelines on the new buttons.
11. `TextFit`'s new measure and `AdminStackedTable`'s measure, as unit tests.
12. **Goldens**, authored on Linux by `goldens.yml`, every changed PNG looked at: the Salons table;
    a fifth `AdminDataTable` golden (the line above rows); the lookup dialog; the queue's two,
    which must not change. **« Journal » has no golden and no screen test today.** A widget test
    of its pager (the count, the page, both buttons, when it shows) is written and committed
    green **before** its pager moves, and stays green after.
13. Each new guard watched red once.

**After each deploy** (myweli-verification-guardrails): §9.

## 9. Rollout

1. **Backend PR** → CI green → merge on the owner's word. The merge builds the image and deploys
   the website (its types only change). It is merged outside any store review that freezes the
   website's pages.
2. **Production backend deploy** on the owner's yes: `deploy-backend.yml` with the `image_tag`
   **that build printed, read in its log**, then the `backend-production` review. Safe alone: the
   key is additive, today's console ignores it. Rollback: the previous revision; no migration.
3. **Reading the backend back**, with no owner's data in a Claude session:
   - by Claude: the revision and its image; the health check; `GET /admin/providers` with no token
     → 401 **with** `cache-control: private, no-store`. That proves the new code serves, and shows
     no data.
   - by the owner, in a separate terminal, with `adm` (`docs/DEPLOYMENT.md` §10.2 step 2). It
     prints counts and booleans only, which can be pasted anywhere:

     ```
     adm -D - -o /dev/null "$API/admin/providers?pageSize=1" | grep -i cache-control
     adm "$API/admin/providers?pageSize=100" | jq '[.items[] | {owner: (.owner != null), email: (.owner.email != null), phone: (.owner.phone != null), review: (.owner.reviewAccount // false)}] | group_by(.) | map(.[0] + {n: length})'
     ```
4. **Console PR** → goldens → CI green → merge on the owner's word.
5. **`deploy-admin.yml`** on the owner's yes (`admin-production` review). It ships every console
   change merged since the last console deploy; the list of them is read and told before the yes.
6. **Reading the console back**: by the owner, on admin.myweli.com (the column, one copy, one
   lookup, the salon's page), told in words. No screenshot of the live list goes into a Claude
   session or a roadmap entry.

A console newer than the server shows « — » in the column. The owner card is still drawn, without
the « Compte de revue » mark: the route it reads is older than this change. A server newer than
the console changes nothing on screen.

## 10. Definition of done

- [ ] `dart analyze` 0 · `flutter analyze` 0 · format clean · full suites green, one at a time.
- [ ] Contract, `web/lib/api/schema.ts`, BACKEND.md (T17, T83), DEPLOYMENT.md §10.2,
      twin-fidelity-survey.md row A-P4 and BACKLOG B16.8's line (« A-P4 remains » becomes
      « closed by B20.1 »; `listForAdmin(q:)` remains), SYSTEM.md §11.2 and §12.1 (the table's order of states
      changes), admin-console-ui.md §2 (it still says a narrow table scrolls sideways, and names
      another footer) and §3 item 5, updated in the PR that changes them.
- [ ] Every new guard watched red once on committed work.
- [ ] Goldens authored on Linux; every changed PNG looked at.
- [ ] A roadmap entry per PR; this spec's status updated; BACKLOG B20.1 and B0.25's dated note.
- [ ] Feature branches and PRs; owner-authored commits; no attribution line.
- [ ] Each deploy read back as §9 says before it is called live.

## 11. The sign-off's questions, all answered

**Answered on 2026-12-21, all eight at once: « Approve as recommended ».** They are decisions
347–354 in `docs/BACKLOG.md` §2, in this order. Nothing here is open.

1. **The copy of §2.10**, with its two choices (« Copier l’e-mail »; « Compte créé le » or
   « Inscrit le »). Any sentence to change? *Answer: none; « Copier l’e-mail » and « Compte créé
   le » stay (decision 347).*
2. **The order among salons of equal rating** (§3.3): newest first, in both stores. It is needed
   for the pager to be correct; « newest first » is the choice. *Recommended: yes.* *Answer: yes
   (decision 348).*
3. **`docs/DEPLOYMENT.md` §10.2 step 3** (approved text): add « the list also carries each owner's
   address and phone » to its « never printed whole » reason. *Recommended: yes.* *Answer: yes
   (decision 349).*
4. **« Rafraîchir » says « Liste mise à jour »** in a 3 s bar on success (§2.5). *Recommended:
   yes; without it a refresh that changes nothing looks like a button that did nothing.* *Answer:
   yes (decision 350).*
5. **The lookup form comes forward from B0.25** (§1.2); the erase button stays later.
   *Recommended: yes; it is what decision 342 asked for.* *Answer: yes (decision 351).*
6. **One admin password, no second factor, reads not audited** (§6): accept that every owner's
   contact sits behind it for now, or build the second factor first? *Recommended: accept for now.
   The same session already reads the same contacts today, one salon at a time; the second factor
   is its own round and is worth doing soon.* *Answer: accepted for now (decision 352).*
7. **What the addresses are for** (§6): account and salon matters only, no marketing, and no
   change to the privacy policy in this round. *Recommended: yes.* *Answer: yes (decision 353).*
8. **« Écrire »** stays out until a mail app takes `mailto:` on the Mac (§2.7). Nothing to decide
   now; say so if you want it sooner. *Answer: it stays out (decision 354).*

## 12. Named limits (known, accepted, written down)

- **A salon held only by an account's legacy link.** The lookup and the erase count a salon as
  owned through the account's own `providerId` link **or** an active owner row
  (`provider_account_service.dart:119-126`). The list uses owner rows only. A salon whose owner row
  is missing (a crash between two writes at creation) reads « sans propriétaire » on the list and
  is still found by « Trouver par e-mail ». Rare; not fixed here.
- **« sans propriétaire » does not mean « nobody to write to »**: other active members may remain.
- **An unproven address.** An account older than the sign-in overhaul can hold an address nobody
  proved. None on 2026-11-28 (decision 287's read); the column does not say which is which.
- **The owner's phone was never verified** (decision 142). It is what the person typed.
- **« Relais Apple ».** A message through Apple's relay was seen to arrive twice on
  2026-11-17, both to the owner's own hidden address (`docs/DEPLOYMENT.md` §10.1). A reply coming back through the relay is
  UNVERIFIED.
- **Marketing.** The addresses are for account and salon matters. A newsletter or a promotion
  needs the store forms and the policy changed first.
- **A stored address the app's validator refuses** cannot be looked up from the dialog (the
  server's own rule is looser: one « @ », 3 to 254 characters). `curl` still can. INFERRED none.
- **A copy the browser refuses** leaves no other way to take the address out of the console: its
  text cannot be selected yet.
- **The list's rows are the stored salon documents.** On Postgres `listForAdmin` does not read a
  salon's services nor its hours from their tables: a row's `services` and `availability` are the
  copies kept in the document (empty for a salon the app created), while the in-memory store and
  `GET /admin/providers/{id}` give the live ones. Older than this round (found by its review); the
  list shows neither, and the contract says so. Recorded in the twin survey as A-P7.
- **The four other lists** still stop at 50 rows, keep old rows under a new tab, and say nothing
  when a reload fails.
- **Nine stores are still not emptied when the session ends**: the dashboard, « Versions
  client », KYC, « Avis », « Clients » and a client's page, « Litiges » and a dispute's page,
  « Journal ». What they read (clients' names and phones among it) stays in the browser's memory
  after sign-out until the tab is closed or the store reads again. The list is the `notYet` set
  of `test/infra/admin_session_end_guard_test.dart`: a store that starts to be emptied must
  leave it.
- ~~**« Salons à valider » and a request's page keep an owner's contact after the session
  ends.**~~ **Closed by decision 356 (2026-12-22)**: both stores are emptied at the session's end
  (§6). Found by the console PR's review on 2026-12-21.
- **The search** still matches the salon's name or address only, and a `_` or `%` typed in it is
  still a wildcard on Postgres (B16.8).
- **Not measured.** Every width in §2.4 and §2.9 is computed from the tokens, not rendered. The
  layout tests are what decides.
