# Admin / ops console — UX & design plan (Flutter Web)

| | |
|---|---|
| **Status** | **Console complete** — UI-1 (auth/shell/dashboard/KYC) · UI-2 (moderation) · UI-3 (Salons/Clients mgmt + support views) · UI-4 (disputes) · **UI-5 (audit-log viewer — Journal)**. All on the shared admin design system. |
| **Owner** | Sadreddine |
| **Last updated** | 2026-12-23 (§2, §3 items 5, 6 and 8, for round 3: [admin-clients-page-erase.md](admin-clients-page-erase.md)) · 2026-12-22 (§3 items 5 and 8, for round 2 of the 2026-12-20 improvements: [admin-salon-page-offer-payment.md](admin-salon-page-offer-payment.md)) · 2026-12-21 (§2 and §3 item 5, for round 1: [admin-salons-list-owner.md](admin-salons-list-owner.md)) |
| **Backend** | [admin-console.md](admin-console.md) (Slices 1–3 — the API this UI drives) |
| **PRD ref** | §11.4 (FR-WEB-AD-*), §6.1 (stack — **Flutter Web**) |
| **Skills** | myweli-dev-guardrails (**UX-first**: plan + sign-off before code) |

> **Why this doc exists.** UI-1 (login + dashboard + KYC, PR #88) was shipped functional but **without a real UX/design pass or sign-off** — a process miss. This plan defines the admin **design system** and every screen's UX *first*, gets sign-off, then UI-1 is reworked to it and the remaining screens are built to the same bar.

## 1. Principles & fit with the app's identity
The app is **minimalist monochrome**: pure-black primary (`#000`), white / very-light-gray surfaces (`#FAFAFA`, `#F5F5F5`, bg `#F6F7F9`), muted-dark semantic colors (success `#2D5016`, error `#8B0000`, warning `#6B5B00` + lighter variants), semibold headlines, spacing 4/8/16/24/32, radius 12 default. **The admin reuses these exact tokens** — same `AppColors`/`AppTextStyles`/`AppTheme` — so it reads as "Myweli, for the team."

The admin is **not a phone screen blown up**. It's an **internal desktop tool**, so the design optimizes for:
- **Scannability & density** — operators triage queues fast → **data tables**, not stacked cards.
- **A persistent frame** — sidebar + top bar always visible; content scrolls.
- **Status at a glance** — consistent **status chips** (verified/pending/suspended/open) in the semantic palette.
- **Safe, reversible actions** — destructive actions (suspend, hide, reject) confirm + take a reason; everything's audited server-side.
- **Calm monochrome** — black/white/gray dominates; color is reserved for **status + the single primary action**, never decoration.

## 2. The admin design system
**Layout (desktop-first):**
- **Sidebar** (240px, white, right border): wordmark "Myweli · Admin" → nav groups (**Vue d'ensemble**; **Modération**: KYC, Avis; **Marché**: Salons, Clients, Litiges; **Journal**: Audit) → footer: admin email + Déconnexion. Active item = black text + a 3px black left rule on `surfaceVariant`.
- **Top bar** (64px): current page title (`headlineSmall`) left; contextual actions (search/refresh/filter) right; thin bottom divider.
- **Content** (`background` `#F6F7F9`, padding 32): a max-width ~1200 column; cards/tables on white with `border` + radius 12.
- **Responsive:** desktop-first. (Admin use is desktop; this is graceful-degrade, not a mobile redesign.) *(Revised 2026-12-21.)* This line said « < ~1000px → sidebar collapses to icons; tables become horizontally scrollable ». Neither was built: the sidebar keeps its 240px, and **no table scrolls sideways**. A table whose columns cannot hold their content becomes **one column of blocks**, each fact under its label — measured from the strings on the page, never a width constant (`AdminStackedTable`; [SYSTEM.md](SYSTEM.md) §11.2, §13.3; [admin-salons-list-owner.md](admin-salons-list-owner.md) §2.4). « Salons à valider », the Salons list and the Clients list do; the other tables keep their columns at every width. Only a row of tabs scrolls sideways when its labels do not fit.

**Components (shared admin widgets):**
- **`AdminScaffold`** — the sidebar + top-bar frame; every screen is a body inside it.
- **`StatCard`** — KPI: big value (`headlineMedium`), label (`bodySmall` secondary), optional accent for attention metrics (pending KYC, open disputes, no-show rate). White, border, radius 12.
- **`AdminDataTable`** — the workhorse: header row (`bodySmall`, tertiary), zebra-free rows with a 1px divider, the theme's own hover, the actions in a column of their own like any other, click-row → detail. Built-in **states**: loading (skeleton rows), empty (icon + title + line, and a button where an action can fix it: « Effacer la recherche »), error (« Chargement impossible », the failure's sentence, Réessayer). *(Revised 2026-12-21.)* When a re-read fails **under rows that stay**, a screen that asks for it gets a line above them: « La liste n’a pas été mise à jour. », the failure's sentence, Réessayer (`refreshError`, opt-in; the Salons and the Clients lists pass it). **The footer is not the table's**: this line named « "X résultats · page N" + prev/next » inside the table, which was never built. Under a table that has pages sits **`AdminPager`**: the server's count on the left (« 120 salons »), then « Précédent », « Page 2 », « Suivant ». The Salons list, the Clients list, « Salons à valider » and « Journal » have it; KYC, Avis and Litiges still stop at their first 50 rows.
- **`AdminStackedTable`** — the table that becomes blocks (see « Responsive »).
- **`AdminOwnerContact`** — a salon's owner: the account's address, its phone, the salon's own phone when it differs, the marks « Relais Apple » and « Compte de revue », and one « Copier » button. The Salons list's « Propriétaire » cell, and as `AdminOwnerCard` the card on a salon's page.
- **`AdminClientContact`** — a client's address, phone, marks and one « Copier » button: the Clients list's « E-mail et téléphone » cell.
- **`AdminBookingsCard`** — the bookings of a client's page and of a salon's, to come then past, each with its dispute.
- **`AdminSearchField`** — the top bar's search: it shows the query its list applies, and clears with one button.
- **`StatusChip`** — pill, semantic color on a light tint: `vérifié`/`actif` (green), `en attente`/`ouvert` (amber), `rejeté`/`suspendu`/`banni`/`masqué` (red), neutral (gray).
- **`PageHeader`** — title + optional subtitle + right-aligned filter/segment control.
- **`ConfirmDialog` / `ReasonDialog`** — standard confirm; reason variant for reject/suspend/hide (textarea + required/optional rule).
- **Buttons:** reuse `AppButton` (primary = black, secondary = outline, text). One primary action per context.
- **States everywhere:** loading (skeleton), empty (EmptyState), error (retry), success (snackbar). No raw spinners on data tables.

**Interaction standards:** server-side pagination (50 a page, prev/next through `AdminPager`); destructive actions always confirm; success → snackbar + optimistic row removal from queues; French copy throughout; keyboard: Enter submits dialogs, Esc cancels. *(2026-12-21: Enter submits a dialog whose field asks for it — `FormDialog.submit`; « Trouver par e-mail » is the first. The reason dialogs' note takes Enter as a new line.)*

## 3. Screens (flow · states · copy)
Every screen lives in `AdminScaffold`. States = loading · empty · error · success unless noted.

1. **Login** (`/admin`, no frame) — centered card on `background`: wordmark, email, password, "Se connecter". States: idle · loading · `Identifiants invalides` (401) · `Trop de tentatives, réessayez plus tard` (429). No signup.
2. **Vue d'ensemble** (`/admin/dashboard`) — `PageHeader` + a **StatCard grid** (responsive wrap): Rendez-vous total/terminés, **Taux de no-show** (accent), Taux d'annulation, **KYC en attente** (accent, → KYC), Salons vérifiés/actifs/suspendus, **Litiges ouverts** (accent, → Litiges), Avis signalés (→ Avis), Clients actifs/bannis. Below: a compact **"À traiter"** panel linking the open queues with counts. (North-Star chart is a later add.)
3. **KYC** (`/admin/kyc`) — `AdminDataTable`: Salon · Type · Soumis le · Documents · (row →). Empty: "Aucune vérification en attente." Row → **detail** (`/admin/kyc/:id`): a two-column layout — left: business info + status chip; right: **document thumbnails** (signed view URLs, click → lightbox; a PDF is a « Document PDF » tile that opens in a new tab). Sticky action bar: **Approuver** (primary) · **Rejeter** (secondary → `ReasonDialog`, reason required), only while the detail's `awaitingReview` is not `false`; otherwise « Aucune soumission en attente. » in its place. The detail is also opened from a salon request's « Ouvrir le dossier KYC » (B0.18), whose owner may already be verified or refused. Success → toast + back to the (refreshed) queue. *(Revised 2026-11-12: [admin-kyc-queue-submitted.md](admin-kyc-queue-submitted.md) §4.5–§4.7.)*
4. **Avis (modération)** (`/admin/reviews`) — a **segmented** screen with two tabs (`AdminDataTable` each):
   - **Signalés** — reported reviews from `GET /admin/reviews/reports`: rating · review (truncated, + reporter + last reason) · report-count chip (amber 1 / red 2+) · inline **Masquer** (→ `showReasonDialog`, reason optional → `hide`) / **Ignorer** (→ `dismiss`). Empty: "Aucun avis signalé."
   - **Masqués** — hidden reviews from **`GET /admin/reviews/hidden`** (new backend read): rating · review · the salon · inline **Restaurer** (→ `restore`, back to feed + rating). Empty: "Aucun avis masqué."
   Acted rows drop out optimistically + snackbar. Signed off (mockup) incl. the hidden/restore view (UI-2b).
5. **Salons** (`/admin/providers`) — *(redrawn 2026-12-21 by round 1 of the 2026-12-20 improvements: [admin-salons-list-owner.md](admin-salons-list-owner.md) §2. **Built on `feat/admin-salons-owner-console`; not merged, not deployed.** Until `deploy-admin.yml` runs, admin.myweli.com still shows the list as first built: Salon · Commune · Statut · Note · actions, Tous/Actifs/Suspendus, the first 50 rows.)*
   - **Above the table**, on one line that wraps: the tabs **Tous · Brouillons · Actifs · Suspendus** (« Brouillons » is the server's `status=draft`), and at its end the secondary button **« Trouver par e-mail »**. Top bar: the search (« Nom ou adresse du salon… »; it shows the query it applies; a query that holds an « @ » is never sent, and the field says where to look an address up) and « Rafraîchir » (« Liste mise à jour » on success).
   - **Table**: Salon · **Propriétaire** · Commune · Statut (chip) · Note · Action (« Mettre en avant », **Suspendre / Lever la suspension**). « Propriétaire » is the owner account's address, its phone, « Salon : » and the salon's own phone when it differs, a mark for an Apple relay address or the store-review account, and « Copier l’e-mail ». A salon with no name reads « Salon ». Blocks instead of columns when the columns cannot hold the page's strings.
   - **Under the table**: the server's total and the pager, 50 rows a page.
   - **States**: the rows of the last query are removed when the tab, the search or the page changes; a refresh or a quiet re-read that fails says so in a line above the rows that stay; each tab and a search have their own empty words.
   - **« Trouver par e-mail »** → a dialog: one exact address, sent in the request's body → when the account was made, the salons it owns, its other accesses; a press opens the salon's page. The lookup only: erasing an account stays the written procedure (B0.25).
   - **Row → detail** (`/admin/providers/:id`): profile + **a « Propriétaire » card** (the address and the phone, each with its copy button; what a mark means, in full; and its KYC line) + its bookings (`AdminBookingsCard`: to come, then past, each with its client, who opens; round 3) + **Suspendre / Lever la suspension** (reason) + **Mettre en avant** toggle + « Marquer payé ». *(Redrawn 2026-12-22 by round 2: [admin-salon-page-offer-payment.md](admin-salon-page-offer-payment.md) §2. Not on admin.myweli.com until `deploy-admin.yml` runs.)*
     - **Page publique**, in the salon's card: « Voir la page publique » (a new tab) for an online salon, else a sentence.
     - **« Offre »** card: the offer in one sentence, its three dates, and one line when a payment's date is in doubt or a paid salon is still offline.
     - **« Demande de mise en ligne »** card: the request's state and « Ouvrir la demande ». The request's page has « Ouvrir la fiche du salon » under « Statut du salon ». Each opens over the other, or goes back to it when it is the page underneath, and each reads itself again on the way back; a decision taken over the salon's page goes back to it.
     - **« Marquer payé »** → a dialog: 1, 3, 6 or 12 months, an optional note, and the date the payment will produce, before « Enregistrer le paiement ». Where it cannot apply it is disabled, and the bar says why.
     - **A salon that does not exist** is a state of its own, « Salon introuvable », with « Voir les salons ».
     - The two columns stack when the left one cannot hold what may not break: the address, a phone, a button's label, the request's pill.
6. **Clients** (`/admin/users`) — *(redrawn 2026-12-23 by round 3: [admin-clients-page-erase.md](admin-clients-page-erase.md) §2. Not on admin.myweli.com until `deploy-admin.yml` runs.)*
   - **Above the table**: the tabs **Tous · Actifs · Bannis** and **« Trouver par e-mail »**. Top bar: the search (« Nom ou téléphone… »; a query that holds an « @ » is never sent, as on Salons) and « Rafraîchir ».
   - **Table**: Client · **E-mail et téléphone** (`AdminClientContact`) · Inscrit le · Statut. **No action in a row**: a press opens the client's page. Blocks instead of columns when the columns cannot hold the page's strings; the server's total and the pager under it.
   - **« Trouver par e-mail »** → a dialog: one exact address, sent in the request's body → the address and whether it is proven, the marks, the status, the day of the account, « Ouvrir la fiche ».
   - **Row → detail** (`/admin/users/:id`): the client's card (the ban and its reason at its foot), **« Litiges en cours »** when there is one, and **« Rendez-vous »** — « À venir » and « Passés ou annulés », each booking with its salon, which opens, its dispute's pill or « Ouvrir un litige ». A client that does not exist is a state of its own, « Client introuvable », with « Voir les clients ».
   - **The bar**: **« Effacer le compte »**, quiet and in the error colour, then **Bannir** (outline) or **Réactiver** (filled). Where the erase cannot apply it is disabled, and the bar says why.
   - **Bannir / Réactiver** → a dialog that says what happens to the account and to its bookings to come, and stays open until the answer; a ban's reason is optional.
   - **« Effacer le compte »** → a dialog: one of two reasons, the case number of the request, the account's address, the admin's password. Bookings to come or an open dispute stop it, and are listed there with their links. Erased, the console goes to the list.
7. **Litiges** (`/admin/disputes`) — table: Réservation · Statut · Ouvert le · Motif; row → detail (booking + signed deposit screenshot evidence) + **Résoudre** (resolution). *(later UI slice)*
8. **Audit** (`/admin/audit`) — read-only table of admin actions: Date · Admin · Action · Cible · Motif; filter by admin/action. A payment's line says its months (« Abonnement marqué payé · 3 mois »), and « Cible » and « Motif » are shown whole. An erase says why beside its action — « Compte client effacé · Demande vérifiée, dossier MWC-… », or « · Compte de test » — and its « Motif » is « — ». A line about a client that still exists has a button in « Cible », « Ouvrir la fiche du client », which opens the page over the log. *(later UI slice)*

## 4. UI-1 rework (what changes vs. what shipped)
UI-1 stays functionally correct but is **reworked to this system**:
- `NavigationRail` → the **sidebar** (`AdminScaffold`) with groups + admin identity + logout in the frame (not a rail trailing icon).
- KYC queue: mobile **ListTile cards → `AdminDataTable`** (columns + states + pagination footer).
- KYC detail: ad-hoc column → the **two-column + sticky action bar** layout; reject dialog → `ReasonDialog`.
- Dashboard: loose `Wrap` of cards → `StatCard` grid + the **"À traiter"** panel; accent only on attention metrics.
- Introduce the shared `AdminScaffold`/`StatCard`/`AdminDataTable`/`StatusChip` widgets (UI-1 screens refactor onto them).

## 5. Build sequencing (after sign-off)
- **UI-2a — design system + UI-1 rework:** `AdminScaffold`, `StatCard`, `AdminDataTable`, `StatusChip`, `PageHeader`, dialogs; refactor login/dashboard/KYC onto them. *(no new backend surface)*
- **UI-2b — moderation** (Avis) on the new system.
- **UI-3 — Salons + Clients management.**
- **UI-4 — Litiges + Audit.**

## 6. Security / a11y (carried)
Admin session isolated (`myweli_admin_session`), tokens in secure storage (on the web: `localStorage`, encrypted with a key beside it), all calls bearer-authed (backend enforces `role=admin` + audits). Since F3 (2026-12-02) « Déconnexion » ends the session on the server, and a session that ended, refused by the server or signed out in another tab, goes to the login and back ([backend-session-end.md](backend-session-end.md) §17). a11y: focus order, dialog focus trap, ≥4.5:1 contrast (the monochrome palette passes), tooltips on icon-only controls.

## 7. Decisions
1. **Flutter Web**, `main_admin.dart`, reuse app tokens (§6.1 updated). ✓
2. Desktop **data-table-centric** design system reusing the monochrome identity (not a blown-up mobile layout). **← needs sign-off**
3. **Rework UI-1** (dashboard + KYC) onto the new system. **← needs sign-off**
4. Sequencing UI-2a (system + rework) → moderation → mgmt → disputes/audit. **← needs sign-off**

## 8. Open questions
1. Sidebar grouping/labels (above) OK, or flat list?
2. Density: comfortable (rows ~52px) vs compact (~40px) — recommend **comfortable**.
3. North-Star chart on the dashboard now or a later "Analytics" page — recommend **later**.
