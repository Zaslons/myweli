# Admin console, round 2 — the salon's page shows its offer, its request and its links, and « Marquer payé » is made safe

| | |
|---|---|
| **Module** | Admin console (Flutter Web, `mobile/lib/main_admin.dart`) and its API (`backend/routes/admin/`) |
| **Surfaces** | The salon's page (`/admin/providers/:id`) · the request's page (`/admin/salon-validations/:id`: its « Offre » line and its link to the salon's page) · « Journal » (the line of a payment) · `POST /admin/providers/{id}/subscription/paid` · the offer object every offer read returns |
| **Status** | **Approved 2026-12-22.** The owner signed off the UX, every sentence of §2.12 and the 21 questions of §11 with « Approve as recommended » (decisions 363–383). The backend half is merged (#995, `702a06ca`) and in production since 2026-12-22 16:21 UTC (revision `myweli-api-00074-9x9`; no payment was recorded to try it); the console half is merged (#998, `ec9a3864`) and deployed since 2026-12-22 17:31 UTC (run 51123099352; the live page was not read from a session, it is behind Cloudflare Access), and §13 lists where it differs from the text below. Still open: the owner's two reads of §9 (step 4, the counts; step 7, the look), and the link to the public page tried in a real browser. Drafted on 2026-12-22 from a read-only study of the page and its backend, then read against the code by three reviewers (40 findings, one blocker, all folded in). The body is written to each recommendation of §11, and each recommendation is now the answer. |
| **Owner** | the project owner: the sign-off, each merge, the backend deploy, the console deploy |
| **Last updated** | 2026-12-22 |
| **PRD ref / phase** | §11.4 (FR-WEB-AD-*) · V1 |
| **BACKLOG item** | Batch 20, B20.2 · decisions 359–362 (the four scope choices) and 363–383 (the sign-off), all answered 2026-12-22 |
| **ROADMAP entry** | [2026-12-22-admin-salon-page-offer-payment-spec.md](../roadmap/entries/2026-12-22-admin-salon-page-offer-payment-spec.md) |
| **Skills checked** | Read directly for this draft: [BACKEND.md](../BACKEND.md) §3.3–§3.8, §5, §6, §7 (T17, T54, T82, T83) · [SYSTEM.md](SYSTEM.md) §11.2, §12, §12.1, §13, §14, §15, §17, §18, §20, §21 · [admin-console.md](admin-console.md) · [admin-console-ui.md](admin-console-ui.md) §2, §3 · [DEPLOYMENT.md](../DEPLOYMENT.md) §10.1, §10.2. myweli-dev-guardrails and myweli-backend-guardrails were invoked in the session that wrote this spec (2026-12-22); each is invoked again before its PR is built. |

The owner's request, 2026-12-22 (decision 358): the next rounds of the admin console are the
salon's page, Clients, the dashboard and « Abonnements ». This is the first: **the salon's page**
(items P01 and P02 of the console's map of 2026-12-20).

Every statement about today's code below was read on `main` at `23c1d65d` (the branch
`docs/admin-salon-page-round-2` sits on it). **UNVERIFIED** marks what was not read in the code
today. Nothing here says what production holds: no production value was read for this spec.
Lines are cited so the build can re-read them; they will have moved by then.

## 1. Goal & scope

### 1.1 The facts that shape the feature

**The salon's page does not show the offer, and its one money action is a single click.** The
page draws the salon's card, « Propriétaire » and « Derniers rendez-vous »
(`mobile/lib/screens/admin/admin_provider_detail_screen.dart:189-255`). It already reads the
offer and the validation request: its second read is `GET /admin/salons/{id}/validation`, and it
keeps only the owner from the answer (`admin_provider_detail_provider.dart:164-170`). « Marquer
payé » opens a list of four durations; a click on one records the payment at once, with no date
shown before or after (`admin_provider_detail_screen.dart:105-127`).

**MyWeli never holds money.** « Marquer payé » records that a salon paid MyWeli by its own means
(« Nous contacter »). It moves nothing. What it changes is one date, `paid_until`, and that date
decides whether the salon's offer is live.

Six faults were read in the code, and this round is about them:

1. **A payment during the trial buys nothing.** The months count from the later of today and the
   current paid-until date
   (`backend/lib/src/subscription/salon_subscription_service.dart:200-207`); the trial's end is
   not looked at. One month recorded on day 10 of a 90-day trial ends on day 40, inside the
   trial.
2. **A lost answer leads to a double payment.** The server adds months to the date it holds, so
   the same click sent twice credits the salon twice. The console's only guard is a sentence
   that sends the admin to « Journal » (`mobile/lib/services/admin/admin_service.dart:20-23`,
   `:203-214`), and « Journal » shows neither the months nor the salon's name
   (`admin_audit_screen.dart:67-70`, `:128-133`).
3. **The payment's answer is merged over the salon.** The answer is the offer (`tier`, `status`,
   `trialEndsAt`, `paidUntil`, `graceEndsAt`, `unpublishedForBilling`, `seats`:
   `salon_subscription_service.dart:313-324`). The store spreads it over the salon's own map
   (`admin_provider_detail_provider.dart:212-213`, `:231`), so the salon's `status` becomes
   `paid` and its pill reads « Payé » where « Actif » or « Suspendu » was
   (`status_labels.dart:54`), until the page is read again.
4. **A salon with no offer answers « Introuvable. »** The service answers `not_found` for a
   salon that has no offer row, the same code as for a salon that does not exist
   (`salon_subscription_service.dart:197-198`; `admin_service.dart:585`).
5. **The payment and its Journal line are separate writes.** The date is written, the warnings
   are cleared, the salon may be republished, and only then the audit row is appended by another
   object (`salon_subscription_service.dart:204-231`; `admin_provider_service.dart:242-251`).
   None of it is in a transaction. A failure in between leaves a payment with no Journal line.
6. **An action's answer is not tied to the salon on screen.** `_act` checks that the session is
   the same and nothing else (`admin_provider_detail_provider.dart:218-242`): an answer for
   salon A that arrives while salon B is shown is merged into B, and the busy flag outlives a
   change of salon.

### 1.2 What the owner decided (2026-12-22)

| # | Question | Answer |
|---|---|---|
| 359 | Where paid months start | **« Start at trial's end »**: from the latest of today, the current paid-until date and the trial's end. A backend change |
| 360 | Protection against a double payment | **« Page and server »**: the page shows the paid-until date and reads it again after a doubt; the server refuses a payment when that date has changed since the page showed it. No correction action in this round |
| 361 | What the confirmation shows | **« Dates, optional note »**: the salon's name, its current offer and date, the months (1, 3, 6, 12), the new paid-until date, an optional note kept in « Journal », « Annuler » and a confirm button |
| 362 | A salon with no offer yet | **« Disabled, with a reason »**: « Marquer payé » stays visible, disabled, with a sentence saying the salon has no offer yet |

Standing, from decision 358 and the map: the page shows the salon's **offer**, its validation
**request**, a link to its **public page**, links both ways between the request's page and the
salon's page, and « Marquer payé » is made safe. One small backend PR, deployed first; then one
console PR. Each production deploy waits for the owner's yes at that moment.

### 1.3 In scope

- **Backend, one PR:** the paid-from rule of decision 359; the guard of decision 360
  (`expectedPaidUntil`); `no_offer` told apart from `not_found`; the note trimmed and bounded;
  the payment and its Journal line in one write; one additive key on the offer object,
  `nextPaymentFrom`; the contract.
- **Console, one PR, on the salon's page:** an « Offre » card; a « Demande de mise en ligne »
  card with « Ouvrir la demande »; « Voir la page publique »; the owner card's « KYC » line; the
  confirmation of a payment; « Marquer payé » disabled with a sentence where it cannot apply; an
  action's answer tied to the salon on screen; the loader on the button pressed; real sentences
  in place of « Échec » and « Action impossible »; a state for a salon that does not exist.
- **Console, same PR, elsewhere:** on the request's page, the « Offre » line reads the same
  sentence as the salon's page, « Ouvrir la fiche du salon » is always offered, a decision taken
  over the salon's page goes back to it, and « Autres salons du propriétaire » reads the request
  again on the way back (§2.4); in « Journal », the line of a payment says the months and shows
  its note whole.

### 1.4 Out of scope (each stays in its own later round)

- **A correction or undo of a payment** (decision 360). A wrong payment stays until that action
  exists; §12 says what that means.
- **The team of a salon** (§11 question 10). It needs a read the server does not have. The seats
  the offer object already carries (`seats.cap`, `seats.used`) are not shown either: they belong
  with the team. Proposed for the « Abonnements » round.
- **The history of a salon's payments** (§11 question 11): the « Abonnements » round.
- **The link from the owner card to the KYC file** (§11 question 9): the KYC round.
- **« Copier le lien » beside the public page** (§11 question 8).
- **The bookings card** (it lists the 20 furthest-future bookings) and **the salon id's encoding
  in the provider routes**: §12.
- **Automatic unpublishing for non-payment** (decision 69, still open): nothing here turns it on
  or reads its switch.

### 1.5 Fit with the architecture

Backend: route → service → repository, as BACKEND.md §1 asks; one new repository method, on
both stores; no new route, no new table. Console: one store per page (Provider), the one
`AdminService`, the shared dialog component (`FormDialog`), the shared cards. No new dependency
on either side.

## 2. UX & flows

### 2.1 Entry points, and the way back

The salon's page opens **over** the page it came from (`context.push`): from a row of the Salons
list, from the request's page (« Ouvrir la fiche du salon »,
`admin_salon_validation_detail_screen.dart:161-164`; and « Autres salons du propriétaire »,
`:733-734`), and from « Trouver par e-mail », whose dialog closes first
(`account_lookup_dialog.dart:250-257`). « Retour » pops to that
page, or goes to the parent list when nothing is underneath (`admin_scaffold.dart:135-141`,
`:160-165`). None of that changes.

**The goal of the page after this round:** an admin who opens a salon can say, without leaving
the page, whether its offer is live, until when, whether its request was validated, whether it
is online, and can record a payment knowing the date it will produce.

### 2.2 The page, block by block

The page keeps its two layouts: two columns, 2 : 3, while the left one holds what may not break,
else one column (`admin_provider_detail_screen.dart:222-247`, `:262-290`). The left column gains
two cards and two lines. Top to bottom:

| # | Block | What is new | Narrow column: joins the measure, or wraps |
|---|---|---|---|
| 1 | The salon's card (`AdminProfileCard`) | Under its rows, « Page publique »: the link « Voir la page publique », or a sentence (§2.5) | The link's label **joins the measure**: a control's label never breaks (SYSTEM.md §13.3). The sentence wraps between words |
| 2 | « Propriétaire » (`AdminOwnerCard`) | A third row, « KYC » (§2.6) | Its value wraps between words; the count is glued to its noun by `Formatters.count` (`formatters.dart:40-45`) |
| 3 | **« Offre »** (new) | The offer's sentence, then its dates as label/value rows (§2.3) | The sentence wraps at its « · » and between words. A date wraps between words only: « 12 nov. / 2026 », never inside one (`formatters.dart:159-166`). « Réessayer », when shown, **joins the measure** |
| 4 | **« Demande de mise en ligne »** (new) | The request's state pill and « Ouvrir la demande » (§2.4) | The label of the pill actually drawn (the longest is « Aucune demande de mise en ligne ») and the link's label **join the measure**; so does « Réessayer » |
| 5 | « Derniers rendez-vous » (right column) | nothing | unchanged |
| 6 | The action bar | A sentence above the buttons when « Marquer payé » is disabled (§2.8); the loader on the button pressed | The bar wraps (`admin_detail_widgets.dart:340-346`); the sentence wraps between words; « Marquer payé » joins the layout test's list of labels that may not break |

« Joins the measure » means: `_leftColumnHolds` (`admin_provider_detail_screen.dart:262-290`)
answers false when the left column would break that label, and the page stacks to one column.
Measured with `TextFit` in the style the control draws its label in, as `AdminOwnerCard.holdsRetry`
does today (`admin_owner_card.dart:129-142`); never a width constant.

**The order is: salon, owner, offer, request.** The owner card stays directly under the salon's
card, where round 1 put it and its tests expect it; the two new cards come after. Each new
card's title is a level-2 heading in `titleSmall`, as « Propriétaire » is
(`admin_owner_card.dart:190-194`).

### 2.3 The « Offre » card

One sentence, then three rows. The sentence is the one the request's page builds today
(`admin_salon_validation_detail_screen.dart:351-366`), moved to one shared function so the two
pages cannot differ, with one fix.

| The offer | The sentence |
|---|---|
| none (the salon has no offer row) | « Aucune offre : l’essai démarrera à la validation » (existing) |
| trial | « Essai gratuit · Pro · jusqu’au 23 févr. 2027 » (existing) |
| paid | « Offre Pro active · jusqu’au 24 mai 2027 » (existing) |
| grace | « Période de grâce · Pro · jusqu’au 2 mars 2027 » (existing) |
| expired | « Offre expirée » (existing) |
| any of the four, **and** still unpublished for non-payment | the same sentence, then « · salon dépublié pour impayé » (new) |

**The fix.** Today an expired offer on an unpublished salon reads « Salon dépublié » alone, and
a paid offer on a salon that is still unpublished reads « Offre Pro active », which hides that
the salon is offline (`admin_salon_validation_detail_screen.dart:357-365`). After: the suffix is
added whatever the status, so « Offre expirée · salon dépublié pour impayé » and « Offre Pro
active · jusqu’au 24 mai 2027 · salon dépublié pour impayé ». « Salon dépublié » alone is
retired.

**The rows**, shown whenever the salon has an offer, so that nothing is hidden once a date has
passed:

- « Fin de l’essai » — the date.
- « Payé jusqu’au » — the date, or « Aucun paiement enregistré ».
- « Fin de la période de grâce » — the date.

Each label reads true before and after its date. Dates are written « 12 nov. 2026 », in the
salon's time zone: `Formatters.formatDateCompact(toSalonTime(d, tz: zone))`, the zone being the
salon's own from the same read (`admin_salon_validation.dart:287`); a salon with no zone, or an
unknown one, is read in Abidjan's (`salon_time.dart:42-54`).

**Under the rows, one more line in three cases.** One line at a time; when two apply, the first
of this list is shown:

- **A date in doubt** (§2.7 steps 7 and 8). Until the date has been read again: « Date à
  vérifier : un paiement a peut-être été enregistré. » Once a read answered with the same date:
  « La date n’a pas changé : le dernier paiement, resté sans réponse, n’apparaît pas. » Both
  carry « Réessayer », which reads the offer again. §2.10 says how the line behaves and when it
  leaves.
- **The salon of the stores' review account** (the owner is marked `reviewAccount`,
  `admin_salon_validation.dart:429`): « Salon du compte de revue des stores : sa date de
  paiement est réécrite chaque semaine. » The weekly reset writes it
  (`backend/lib/src/demo/demo_reset_service.dart:344-356`).
- **A paid offer on a salon that is not online** (§2.9 says which sentence).

**An expired offer on a salon that is still online** reads « Offre expirée » in this card, and
« Actif » in the salon's card. Nothing more is said: whether the server unpublishes such a salon
is a switch (`SUBSCRIPTION_ENFORCEMENT`, off unless set:
`backend/lib/src/dependencies.dart:949-950`) whose live value nobody read, and decision 69 is
open.

No pill in this card: `StatusChip.forStatus` has a label for `paid` only and draws « — » for
`trial`, `grace` and `expired` (`status_chip.dart:23-44`, `status_labels.dart:43-61`). The
sentence says the state in words.

### 2.4 The « Demande de mise en ligne » card

- The request's state, as the pill the request's page draws (`StatusChip.forValidation`,
  `status_chip.dart:53-62`): « En attente de validation », « Validé », « Refusé », « Validation
  à terminer », « Aucune demande de mise en ligne », or « — » for a state this build does not
  know (`validation_labels.dart:25-46`).
- **« Ouvrir la demande »**, a text button, always shown once the read answered, also for a
  salon that never asked: the request's page then shows the salon as a validation would see it.

**One salon's two pages never stack a third.** When the page underneath is already this salon's
request (the admin came from it), « Ouvrir la demande » goes **back** to it. Otherwise it opens
the request's page over this one, and on the way back the salon's page reads the salon and its
second read again, as the request's page already does in the other direction
(`admin_salon_validation_detail_screen.dart:161-164`). The same rule holds for « Ouvrir la fiche
du salon » on the request's page.

**Another salon can stack more.** The request's page lists « Autres salons du propriétaire »,
and each opens that salon's page (`admin_salon_validation_detail_screen.dart:733-734`): request A
→ salon B → request B is three pages, and « Retour » takes them one by one. Each kind of page has
one store for the whole console, so request A, shown again, would find B in it and draw its
skeleton with no end: today that link does not read again on the way back, and the request's page
draws the loading shape for another request's data (`:186`, `:205-208`;
`app_async_view.dart:83`). Today no path leads there; « Ouvrir la demande » opens one. So **every
link that opens one of these two pages over the other reads its own page again when the admin
comes back**, « Autres salons du propriétaire » included.

**A decision taken over the salon's page goes back to it.** After « Valider la mise en ligne » or
« Refuser », the request's page leaves for « Salons à valider » (`context.go`, `:119`, `:147`),
which would drop the salon's page underneath. After: when the page underneath is this salon's
page, a decision that succeeds goes back to it, it reads again, and the same bar is shown there.
Otherwise it leaves for the queue, as today.

**Where « Ouvrir la fiche du salon » sits on the request's page:** in the salon's first card (the
one titled with the salon's name), directly under « Statut du salon » (`:302-308`), a text button
in both layouts. The decision bar keeps its own beside the sentence that sends there
(`:867-876`), so the two can show together; both follow the rule above.

### 2.5 The public page

In the salon's card, a last row labelled « Page publique »:

- **The salon is online** (its status is `active`) **and has a slug**: a text button, « Voir la
  page publique ». It opens `https://myweli.com/{slug}` in a new browser tab
  (`AppConfig.siteBaseUrl`, whose default the console's build keeps:
  `mobile/lib/core/config/app_config.dart:89-92`, `.github/workflows/deploy-admin.yml:110-113`;
  `openExternalUrl`, `mobile/lib/core/utils/external_link.dart:38-60`). A slug that is not made
  of `a-z`, `0-9` and `-` is treated as no slug: that is the shape the website serves
  (`web/middleware.ts:27`). If the browser refuses, the existing bar says « Impossible d’ouvrir
  le lien. »
- **Otherwise:** « Aucune : le salon n’est pas en ligne. », muted, and no link. An online salon
  with no usable slug reads « — ».

**UNVERIFIED:** that `openExternalUrl` opens a **new tab** in the console's web build. It is
tried in a real browser before the console PR is called done, as « Écrire » was in round 1.

Not said on the page: the website may keep serving a salon's page for up to 5 minutes after a
suspension (`web/app/[slug]/page.tsx:34`). The link is hidden at once; the page it led to is
not (§12).

### 2.6 The owner card's « KYC » row

A third row, under « Téléphone »: « aucun document », or « 3 documents · En attente », the
words the request's page uses (`admin_salon_validation_detail_screen.dart:687-696`). No link:
the KYC file's page has no « Retour » and leaves for its list after a decision
(`admin_kyc_detail_screen.dart:68`, `:94`, `:108`), so a link from here would lose the salon's
page. It waits for the KYC round.

### 2.7 « Marquer payé », click by click

**The dialog is a `FormDialog`** (SYSTEM.md §15): it holds a choice, a note and computed dates,
and it must stay open when the server refuses. The `SimpleDialog` the screen builds by hand
today goes (`admin_provider_detail_screen.dart:106-118`). The confirm button is not drawn as
destructive: nothing is destroyed.

1. **The click.** « Marquer payé » is enabled (§2.8). The dialog opens; the first duration takes
   the focus (`form_dialog.dart:33-34`).
2. **What it shows**, top to bottom:
   - the title, « Enregistrer un paiement »;
   - the salon's name (« Salon » when it has none);
   - « Offre actuelle »: the sentence of §2.3;
   - « Payé jusqu’au »: the current date, or « Aucun paiement enregistré »;
   - « Durée payée (obligatoire) », a level-2 heading over one radio group: « 1 mois », « 3 mois »,
     « 6 mois », « 12 mois », each with its length under it: « 30 jours », « 90 jours »,
     « 180 jours », « 360 jours ». None is chosen on opening;
   - « Les mois comptent à partir du »: the date, and why: « 23 févr. 2027, fin de l’essai
     gratuit », « 30 juin 2027, fin de la période déjà payée », or « 22 déc. 2026,
     aujourd’hui »;
   - « Nouvelle date »: « — » until a duration is chosen, then « Payé jusqu’au 24 mai 2027 ».
     A live region: a screen reader hears « Nouvelle date : payé jusqu’au 24 mai 2027. » each
     time the choice changes;
   - « Note (facultative) », three lines, with its counter « 0 / 500 » and, under it, « Note
     interne, lue dans le Journal seulement. Par exemple : le moyen de paiement, la référence
     du reçu. »;
   - « MyWeli n’encaisse rien : cette fenêtre enregistre seulement que le salon a payé. »;
   - after a failure, its message, last in the content and brought into view when it appears or
     changes (`RevealWhenShown` around `InlineFeedback`): the content scrolls and the buttons do
     not (`form_dialog.dart:138-144`), so at 200 % text it could otherwise sit out of sight;
   - « Annuler » and « Enregistrer le paiement ».
3. **Keyboard.** Space chooses the duration that has the focus; an arrow moves to the next
   duration **and chooses it**, as in the refusal's dialog
   (`mobile/test/widget/admin_refusal_dialog_test.dart:117-127`), so the new date follows each
   arrow. Tab goes on to the note. Entrée in the note is a new line; Entrée never confirms unless
   the focus is on « Enregistrer le paiement ». Échap and a click outside cancel, except while
   the payment is out (`form_dialog.dart:131`).
4. **Confirming with no duration** sends nothing: « Choisissez une durée. » appears under the
   group and the focus goes to its first radio. A note over 500 characters is refused under the
   note, with the existing sentence « La note dépasse 500 caractères. », counted as the server
   counts (code points of the trimmed text, `mobile/lib/models/salon_validation.dart:61-64`).
5. **While the payment is out:** the confirm button shows its loader, « Annuler » is disabled
   (`form_dialog.dart:148-150`, `:163-167`), the radios and the note are disabled, and the
   dialog cannot be dismissed. The request carries the months, the note, and the paid-until
   date the dialog shows.
6. **Recorded.** The dialog closes; the focus returns to « Marquer payé ». The offer card shows
   the answer's dates at once (the answer is the offer). A bar says the outcome (§2.9). The page
   then reads the salon and its second read again, quietly, and the Salons list and the
   « Salons à valider » count are refreshed.
7. **Refused because the date changed** (409 `paid_until_changed`). The offer is read again
   **inside the same submit**: the loader stays, and « Annuler », the fields and the dismissal
   stay disabled until that read ends. What is said depends on whether an earlier payment from
   this page is still in doubt (step 8):
   - **no payment in doubt:** the dialog stays, its lines show the new dates, and with them:
     « La date de paiement de ce salon a changé depuis l’ouverture de cette fenêtre. Rien n’a
     été enregistré. Vérifiez les dates ci-dessus avant de confirmer. » Confirming again sends
     the date then shown;
   - **a payment in doubt** (an attempt with no answer, in this dialog or in one closed since):
     that first payment may be what changed the date, so « Rien n’a été enregistré » is never
     said. The dialog closes and the bar of step 8's first case says « Un paiement a été
     enregistré : payé jusqu’au {date}. » A next payment starts from a new dialog, on the new
     date;
   - **the new read fails:** the dialog stays with the old dates, and any confirm from them is
     refused again. No payment in doubt: « La date de paiement de ce salon a changé et n’a pas
     pu être relue. Rien n’a été enregistré. Fermez cette fenêtre, puis réessayez depuis la
     carte « Offre ». » A payment in doubt: « Un paiement a été enregistré, mais la nouvelle date
     n’a pas pu être relue. Fermez cette fenêtre, puis réessayez depuis la carte « Offre ». » The
     offer card carries « Date à vérifier » (§2.3);
   - **the new read brings an offer that can no longer be paid from here** (§2.8; the same in
     step 8): the dialog closes and a bar says that state's sentence of §2.8; with a payment in
     doubt, « Pas de réponse pour {salon} : le paiement a peut-être été enregistré. Vérifiez la
     date sur sa fiche. »
8. **No answer.** Everything that is not a refusal the server is known to write (§5.2 lists
   them): the connection dropped, a 5xx, an answer that is not the server's, and a success the
   console cannot read, which **is** a recorded payment. The payment is **in doubt**. The dialog
   stays, and inside it: « Le serveur n’a pas confirmé le paiement : la date est relue. » The
   offer is read again inside the same submit, everything disabled as in step 5, and then one of
   three things happens:
   - **the date changed:** the dialog closes, and a bar says « Un paiement a été enregistré :
     payé jusqu’au 24 mai 2027. » The wording does not say whose payment it was: another admin
     may have recorded one. « Journal » shows each line;
   - **the date did not change:** the dialog is given back, and the message becomes « La date n’a
     pas changé : le paiement n’apparaît pas. Vous pouvez confirmer de nouveau, il ne sera pas
     compté deux fois. » It says what is known and no more: a slow first request may still land.
     If it does, the second is refused (step 7, a payment in doubt);
   - **the new read fails too:** the dialog is given back, and the message becomes « Pas de
     connexion. Le paiement a peut-être été enregistré. Vous pouvez confirmer de nouveau : il ne
     sera pas compté deux fois. »

   In the last two cases the doubt outlives the dialog: after « Annuler », the offer card
   carries its line (§2.3). It ends when the paid-until date read is no longer the one that
   payment carried: the payment is then either recorded or refused by the server for good.
9. **The salon has no offer after all, or no longer exists** (409 `no_offer`, 404 `not_found`):
   the dialog closes, the page reads the salon again, and a bar says « Ce salon n’a pas encore
   d’offre : rien à marquer payé. » or « Ce salon n’existe plus. » In the second case the page
   lets go of the salon it held and becomes « Salon introuvable » (§2.10).
10. **Any other refusal**: inside the dialog, « Données invalides. » (400), « Action non
    autorisée. » (403) or « Veuillez vous reconnecter. » (401), all three existing. Nothing was
    recorded. `note_too_long` goes under the note, as in step 4.
11. **« Annuler »** at any time the payment is not out: the dialog closes, nothing is sent, the
    focus returns to « Marquer payé », and what the dialog said goes with it, except a doubt
    (step 8).

Every failure that leaves the dialog open is said **inside it** (`InlineFeedback`): a bar under a
modal is neither seen nor heard (SYSTEM.md §15). `InlineFeedback` is a live region, so each
message is heard when it appears, and again when it is replaced. The bars of steps 6 to 9 are
shown after the dialog has closed: `FormDialog` closes when its submit answers true
(`form_dialog.dart:107-122`), so a refusal that closes it answers true too and hands its outcome
to the page.

**The focus.** A disabled button cannot hold it, and both buttons concerned are disabled while
the payment is out. So:

- **after a failure**, « Enregistrer le paiement » takes the focus again once it is enabled,
  unless a field took it (**UNVERIFIED** that `FormDialog` does this by itself; if its test says
  no, `FormDialog` changes, §2.13);
- **after the dialog closed**, « Marquer payé » has its own focus node and is given the focus
  once it is enabled again (`AppButton` takes no focus node today: §2.13);
- **when « Marquer payé » stays disabled** (step 7's last case, step 9's `no_offer`), the offer
  card's node takes it; when the salon no longer exists, « Voir les salons » does.

**The session ends under the dialog.** The console goes to the sign-in and the dialog goes with
its page (`docs/design/backend-session-end.md:788-789`). **UNVERIFIED:** that this also holds
while the payment is out and the dialog refuses to be dismissed; the widget test of §8 settles
it. The store is emptied, as today (`admin_provider_detail_provider.dart:246-258`). If the
payment's answer arrives after that, none of its data is written, but the store keeps one notice,
with the salon's id and no other data. The next time that salon's page is opened in the same tab,
a bar says « Un paiement envoyé juste avant la fin de la session précédente a été enregistré. »
(or « … n’a pas été enregistré. », or « … est resté sans réponse : vérifiez la date dans la carte
« Offre ». »). After signing in, the console returns to the place the admin was, so that page is
normally the next one shown.

**The page is left while the payment is out** (the browser's back button): the outcome is still
said, in a bar on whatever page is in front, and it names the salon (« Salon » when it has no
name):

- recorded: « Paiement enregistré pour {salon} : payé jusqu’au 24 mai 2027. »
- refused, whatever the reason: « Paiement non enregistré pour {salon}. »
- no answer (step 8's meaning): « Pas de réponse pour {salon} : le paiement a peut-être été
  enregistré. Vérifiez la date sur sa fiche. »

The answer is written nowhere: it is not the salon on screen.

### 2.8 When « Marquer payé » is disabled

The button stays in the bar, disabled, and the bar says why in a line above the buttons, with an
icon, in words (SYSTEM.md §13.6; the request's page does it this way,
`admin_salon_validation_detail_screen.dart:859-865`). One sentence, the first that applies:

| The state | The sentence |
|---|---|
| The offer is being read | none; the button is disabled until the read answers |
| The offer's read failed | « Offre non chargée : aucun paiement ne peut être enregistré. » |
| The server is older than this round (§9) | « Le serveur ne gère pas encore l’enregistrement des paiements depuis cette page. » |
| The offer cannot be read by this build | « Offre illisible par cette version de la console. » |
| **No offer yet** (decision 362) | « Ce salon n’a pas encore d’offre : son essai démarrera quand MyWeli validera sa mise en ligne. » With no owner either: « Ce salon n’a ni offre ni propriétaire : aucun paiement à enregistrer. », because a salon with no active owner cannot be put online (`admin_service.dart:596-598`) |
| The stores' review account's salon | « Salon du compte de revue des stores : aucun paiement à enregistrer. » |
| No owner (§11 question 19) | « Ce salon n’a pas de propriétaire : aucun paiement à enregistrer. » |

It is **enabled** for a suspended salon, a draft, a salon never validated, and any state of an
existing offer: a salon may pay before it is online. §2.9 says what the page shows then.

**The other buttons.** While any action is out, the three buttons are disabled and **the one
pressed** shows the loader. Today the loader is always on the middle button
(`admin_provider_detail_screen.dart:339`).

### 2.9 After a payment: what the page says

The bar, once the dialog has closed:

- the salon was online: « Paiement enregistré : payé jusqu’au 24 mai 2027. »
- the payment put it back online (it was unpublished for non-payment, and the answer says it no
  longer is): « Paiement enregistré : payé jusqu’au 24 mai 2027. Le salon est de nouveau en
  ligne. »
- the salon is not online: « Paiement enregistré : payé jusqu’au 24 mai 2027. Le salon n’est
  pas en ligne : la carte « Offre » dit pourquoi. »

The offer card then carries one line, for as long as the offer is paid and the salon is not
online, chosen from the salon's status and its request once they are read again:

| The salon | The line |
|---|---|
| suspended | « Le salon est suspendu : un paiement ne le remet pas en ligne. Commencez par lever la suspension. » |
| a draft whose request was never validated | « Le salon n’est pas encore validé : un paiement ne le met pas en ligne. Ouvrez la demande. » |
| a draft, validated but never taken live (« Validation à terminer ») | « La validation n’est pas terminée : un paiement ne met pas le salon en ligne. Ouvrez la demande. » |
| a draft, validated **and** taken live once, marked unpublished or not | « Le salon est encore hors ligne, bien que son offre soit payée. Son propriétaire peut le remettre en ligne depuis MyWeli Pro, si son profil est complet. » |

**The third line** is a real state: a validation that found the offer lapsed stops there and waits
for the payment (`backend/lib/src/validation/salon_validation_service.dart:185-191`), and the
request's page finishes it.

**The last line names no cause, because the page does not know it.** A payment republishes only a
salon that is a draft at that moment and passes the go-live checks
(`salon_subscription_service.dart:210-222`). A salon paid while suspended keeps its unpublished
mark, and « Lever la suspension » then makes it a draft with a complete profile
(`admin_provider_service.dart:169-170`, `:202`): blaming the profile would be false there. What is
true in every case is the way out: its owner's « Remettre en ligne » in MyWeli Pro puts such a
salon back online and clears the mark, once the profile is complete, with no added month
(`backend/lib/src/salon_provisioning_service.dart:289-310`, `:385-419`). No button of the console
does it (§11 question 21). When the salon has no owner, or the request's state is one this build
does not know, the line stops after its first sentence.

For the same reason the suspended line does not promise that lifting brings the salon back: the
lift's own bar says where it went (`restore_outcome.dart:29-33`), and this line changes with it.

### 2.10 States

**The page** (SYSTEM.md §12):

| State | What is drawn |
|---|---|
| Loading | the skeleton, as today |
| Failed (no connection, a server error) | « Chargement impossible », the sentence, « Réessayer » |
| **The salon does not exist** (404 `not_found`) | « Salon introuvable » · « Aucun salon ne correspond à ce lien. » · a button, « Voir les salons ». No « Réessayer »: it cannot succeed (`app_async_view.dart:68-70`). Today this state gets « Introuvable. » and « Réessayer ». It also replaces a page already drawn: a `not_found` on the salon's own read, or as a payment's answer, lets go of the salon held, which a failed read keeps today (`admin_provider_detail_provider.dart:129-138`) |
| Loaded | §2.2 |

The page has no empty state: a salon that exists always has a card to draw.

**The second read** is the one the page already makes, `GET /admin/salons/{id}/validation`; it
now feeds three cards and the bar. Its five states keep their meaning
(`admin_provider_detail_provider.dart:17-35`); the enum is renamed from the owner's to the
view's (`AdminSalonViewRead`: `idle`, `loading`, `loaded`, `failed`, `routeMissing`).

| The read | « Offre » | « Demande de mise en ligne » | « Propriétaire » | « Marquer payé » |
|---|---|---|---|---|
| `idle`, `loading` | two skeleton bars | one skeleton bar | two skeleton bars (today) | disabled, no sentence |
| `failed` | « Offre non chargée. » + « Réessayer » | « Demande non chargée. » + « Réessayer » | « Propriétaire non chargé. » + « Réessayer » (today) | disabled, §2.8 row 2 |
| `routeMissing` (a server from before B0.18) | not drawn | not drawn | not drawn (today) | disabled, §2.8 row 3 |
| `loaded`, the offer has no `nextPaymentFrom` (a server from before this round) | drawn whole | drawn | drawn | disabled, §2.8 row 3 |
| `loaded`, the offer cannot be read | « Offre illisible par cette version de la console. », no retry | drawn | drawn | disabled, §2.8 row 4 |
| `loaded`, no offer | « Aucune offre : l’essai démarrera à la validation », no rows | drawn | drawn | disabled, §2.8 row 5 (its second sentence with no owner) |
| `loaded`, no request | drawn | « Aucune demande de mise en ligne » + « Ouvrir la demande » | drawn | by the offer |
| `loaded`, no owner (an erased account) | drawn | drawn | « sans propriétaire » (today) | disabled, §2.8 row 7 |
| `loaded`, the review account's salon | drawn, with its line (§2.3) | drawn | drawn, with « Compte de revue » (today) | disabled, §2.8 row 6 |
| `loaded`, suspended / draft / never validated | drawn | drawn | drawn | enabled |
| `loaded`, unpublished for non-payment | the sentence with its suffix | drawn | drawn | enabled |
| `loaded`, trial ended / grace / expired | the sentence, and the three dates | drawn | drawn | enabled |
| `loaded`, a payment in doubt | drawn, with the doubt's line and « Réessayer » (§2.3) | drawn | drawn | enabled: the server's guard protects (§2.7 step 7) |

**One « Réessayer » reads once.** The three cards are fed by one read, so any of the three
buttons starts the same read, and all three cards answer together. Each button leaves the page
under its own press; the focus-keeping of round 1 (`admin_owner_card.dart:148-183`) moves into
a card shared by the three (§2.13).

**The doubt's line.** Its « Réessayer » is busy while it reads (the read is otherwise quiet, and a
press would show nothing). A failed read leaves the line and gives the button back. A read with
the same date changes the line to its second wording. A read with another date, or a payment
recorded since, removes the line, and the focus goes to the offer card. The doubt also goes when
another salon is opened, or when the session ends (§12).

**A quiet re-read that fails** (after an action, or on the way back from the request's page)
keeps what is shown, as today (`admin_provider_detail_provider.dart:171-172`), with one
exception: after a payment whose answer was lost, or a refused one whose new date could not be
read, the offer card says so (§2.3, « Date à vérifier »). After a payment that was answered, the
card shows the answer's own offer, so a failed re-read hides nothing about the date.

### 2.11 Edge cases

- **Two tabs, or two admins.** Each page shows the date it read. The second one to record a
  payment from the same date is refused (§2.7 step 7) and sees the new date. Nothing is pushed
  to an open page: a page left open shows what it read until an action or a « Réessayer ».
- **A slow network.** The dialog stays busy until an answer or a failure. **UNVERIFIED:**
  whether the console's HTTP client gives up by itself after a delay; if it does not, the
  browser's own limit ends the wait (§12).
- **The salon changes under the page** (suspended elsewhere, its request decided): the cards
  show what was read; a payment is recorded whatever the salon's status (§2.8); the re-read
  after it shows the present state.
- **An unknown tier or status** from a newer server: the tier reads « — »; an unknown status
  makes the offer unreadable (§2.10), never « expirée » by default. Today's shared reader
  invents « Pro », « expired » and today's date for what it cannot read
  (`mobile/lib/models/salon_subscription.dart:70-93`); the console stops using it (§5.2).
- **200 % text.** The dialog scrolls (`form_dialog.dart:138`); the page stacks to one column
  when a control's label would break (§2.2); every target is at least 48 px.
- **Console newer or older than the server:** §3.7.

### 2.12 Copy to approve (every new French sentence)

Where the console or the website already had the words, they are used and marked « existing ».
`{date}` is « 12 nov. 2026 » in the salon's time; `{offre}` is « Pro », « Business » or
« Réseau ».

- **Salon's card:** « Page publique » · « Voir la page publique » (existing on the website's
  Pro dashboard, `web/components/pro/SalonPreviewClient.tsx:91`; new in the console) · « Aucune :
  le salon n’est pas en ligne. » · « Impossible d’ouvrir le lien. » (existing).
- **Owner card:** « KYC » · « aucun document » · « {N} documents · {statut} » (all three
  existing on the request's page).
- **« Offre » card:** « Offre » (existing, the request page's label) · the five sentences of
  §2.3 (existing) · « · salon dépublié pour impayé » · « Fin de l’essai » · « Payé jusqu’au » ·
  « Aucun paiement enregistré » · « Fin de la période de grâce » · « Offre non chargée. » ·
  « Offre illisible par cette version de la console. » · « Salon du compte de revue des stores :
  sa date de paiement est réécrite chaque semaine. » · « Date à vérifier : un paiement a
  peut-être été enregistré. » · « La date n’a pas changé : le dernier paiement, resté sans
  réponse, n’apparaît pas. » · « Réessayer » (existing) · the four lines of §2.9: « Le salon est
  suspendu : un paiement ne le remet pas en ligne. Commencez par lever la suspension. » · « Le
  salon n’est pas encore validé : un paiement ne le met pas en ligne. Ouvrez la demande. » · « La
  validation n’est pas terminée : un paiement ne met pas le salon en ligne. Ouvrez la demande. » ·
  « Le salon est encore hors ligne, bien que son offre soit payée. Son propriétaire peut le
  remettre en ligne depuis MyWeli Pro, si son profil est complet. »
- **« Demande de mise en ligne » card:** « Demande de mise en ligne » (existing, the request
  page's title) · the five state labels (existing) · « Ouvrir la demande » · « Demande non
  chargée. »
- **The bar's sentences** (§2.8): « Offre non chargée : aucun paiement ne peut être
  enregistré. » · « Le serveur ne gère pas encore l’enregistrement des paiements depuis cette
  page. » · « Offre illisible par cette version de la console. » · « Ce salon n’a pas encore
  d’offre : son essai démarrera quand MyWeli validera sa mise en ligne. » · « Ce salon n’a ni
  offre ni propriétaire : aucun paiement à enregistrer. » · « Salon du compte de revue des
  stores : aucun paiement à enregistrer. » · « Ce salon n’a pas de propriétaire :
  aucun paiement à enregistrer. »
- **The dialog:** « Enregistrer un paiement » · « Offre actuelle » · « Payé jusqu’au » · « Aucun
  paiement enregistré » · « Durée payée (obligatoire) » · « 1 mois » · « 3 mois » · « 6 mois » ·
  « 12 mois » · « 30 jours » · « 90 jours » · « 180 jours » · « 360 jours » · « Choisissez une
  durée. » · « Les mois comptent à partir du » · « {date}, fin de l’essai gratuit » · « {date},
  fin de la période déjà payée » · « {date}, aujourd’hui » · « Nouvelle date » · « Payé jusqu’au
  {date} » · « Note (facultative) » · « Note interne, lue dans le Journal seulement. Par exemple
  : le moyen de paiement, la référence du reçu. » · « 0 / 500 » · « La note dépasse 500
  caractères. » (existing) · « MyWeli n’encaisse rien : cette fenêtre enregistre seulement que le
  salon a payé. » · « Annuler » (existing) · « Enregistrer le paiement ».
- **Inside the dialog, after a failure:** « La date de paiement de ce salon a changé depuis
  l’ouverture de cette fenêtre. Rien n’a été enregistré. Vérifiez les dates ci-dessus avant de
  confirmer. » · « La date de paiement de ce salon a changé et n’a pas pu être relue. Rien n’a
  été enregistré. Fermez cette fenêtre, puis réessayez depuis la carte « Offre ». » · « Un
  paiement a été enregistré, mais la nouvelle date n’a pas pu être relue. Fermez cette fenêtre,
  puis réessayez depuis la carte « Offre ». » · « Le serveur n’a pas confirmé le paiement : la
  date est relue. » · « La date n’a pas changé : le paiement n’apparaît pas. Vous pouvez
  confirmer de nouveau, il ne sera pas compté deux fois. » · « Pas de connexion. Le paiement a
  peut-être été enregistré. Vous pouvez confirmer de nouveau : il ne sera pas compté deux
  fois. » · « Données invalides. » (existing) · « Action non autorisée. » (existing) ·
  « Veuillez vous reconnecter. » (existing).
- **Bars**, each with its kind, which sets the colour, the icon and the time it stays
  (`app_snack_bar.dart:16-19`):
  - *success*: « Paiement enregistré : payé jusqu’au {date}. » · « Paiement
    enregistré : payé jusqu’au {date}. Le salon est de nouveau en ligne. » · « Paiement
    enregistré pour {salon} : payé jusqu’au {date}. »
  - *info*: « Paiement enregistré : payé jusqu’au {date}. Le salon n’est pas en ligne : la carte
    « Offre » dit pourquoi. » · « Un paiement a été enregistré : payé jusqu’au {date}. » · « Un
    paiement envoyé juste avant la fin de la session précédente a été enregistré. »
  - *error*: « Ce salon n’a pas encore d’offre : rien à marquer payé. » · « Ce salon n’existe
    plus. » · « Paiement non enregistré pour {salon}. » · « Pas de réponse pour {salon} : le
    paiement a peut-être été enregistré. Vérifiez la date sur sa fiche. » · « Un paiement envoyé
    juste avant la fin de la session précédente n’a pas été enregistré. » · « Un paiement envoyé
    juste avant la fin de la session précédente est resté sans réponse : vérifiez la date dans la
    carte « Offre ». » · a sentence of §2.8, when §2.7 step 7 closes the dialog on it.
- **A salon that does not exist:** « Salon introuvable » (existing, round 1's dialog) · « Aucun
  salon ne correspond à ce lien. » (existing, the request's page) · « Voir les salons ».
- **In place of « Échec », « Action impossible » and « Erreur lors du chargement » on this
  page**, « Lever la suspension » and « Ouvrir un litige » included: « Une erreur est survenue.
  Réessayez. » (existing, `failure_messages.dart:14`).
- **« Journal »:** « Abonnement marqué payé · {N} mois » (« Abonnement marqué payé » existing,
  `audit_actions.dart:20`).
- **Retired:** « Paiement reçu — combien de mois ? » · « Paiement enregistré ({N} mois) » ·
  « Pas de connexion. Le paiement a peut-être été enregistré : vérifiez dans le Journal avant
  de recommencer. » · « Salon dépublié » (alone) · « Échec » · « Action impossible » (on this
  page).
- **Heard, not seen:** « Voir la page publique de {salon}, nouvel onglet » (the link's name) ·
  « Nouvelle date : payé jusqu’au {date}. » (the dialog's live line) · « Nouvelle date : aucune
  durée choisie. » (the same line before a choice).

One choice inside this list, for §11 question 1: **« Enregistrer le paiement »** on the confirm
button, a verb that names the outcome (SYSTEM.md §17); « Marquer payé » is the alternative, the
same words as the button that opened the dialog.

### 2.13 Reuse, and what is new

**Reused as they are:** `showFormDialog` (`form_dialog.dart:182-200`), `RevealWhenShown`,
`InlineFeedback`, `AppSnackBar`, `AppTextField`, `StatusChip.forValidation`,
`AdminDetailCard`, `AdminActionBar`, `EmptyState`, `AppAsyncView`, `TextFit`,
`Formatters.formatDateCompact`, `Formatters.count`, `toSalonTime`, `openExternalUrl`,
`ValidationLabels`, the refusal dialog's way of counting a note.

**Changed shared widgets:**

- `AdminProfileCard` gains an optional `footer` (the « Page publique » row). The client's page
  and the dispute's page pass none and draw the same pixels.
- `AdminOwnerCard` gains the « KYC » row and is rebuilt on the new shared card below.
- `SalonValidationDetail` reads its offer with the console's own reader (§5.2).
- `AppButton` gains an optional `focusNode` (it has none:
  `mobile/lib/widgets/common/app_button.dart`); without one it behaves as today.
- `FormDialog` is reused as it is, unless its test shows that the submit button loses the focus
  after a failure (§2.7): it then gives it back.
- `showRestoreOutcome` (`restore_outcome.dart:26`): « Échec » becomes the sentence of §2.12. The
  Salons list uses the same function and gets the same sentence.

**New shared admin widgets** (each added to SYSTEM.md §11.2 in the console PR):

- `AdminReadCard`: a titled card fed by a read, with its skeleton, its failed line with
  « Réessayer », and the focus node that keeps the focus when « Réessayer » leaves the page. It
  is `AdminOwnerCard`'s machinery (`admin_owner_card.dart:148-229`), shared by three cards.
- `AdminOfferCard` and `AdminRequestCard`: the two new cards.
- `AdminBarNote`: the icon-and-sentence line of an action bar, lifted from the request's page
  (`_BarNote`) so both pages use one.
- `showPaymentDialog`: the confirmation, built on `showFormDialog`.
- `OfferLabels`: the one function that words an offer, used by both pages.

## 3. API & contract

### 3.1 `POST /admin/providers/{id}/subscription/paid`

The route and its method stay. Admin only, by the `/admin` gate
(`backend/routes/admin/_middleware.dart:38-50`).

**Request, today** (`routes/admin/providers/[id]/subscription/paid.dart:14-25`;
`docs/api/openapi.yaml:4829-4838`):

```jsonc
{ "months": 3, "reason": "…" }   // reason optional, stored as sent
```

**Request, after:**

```jsonc
{
  "months": 3,
  "reason": "Wave, reçu 4821",                      // optional; the note
  "expectedPaidUntil": "2027-01-04T09:12:44.301Z"   // optional; a date-time or null
}
```

- **`months`**: an integer from 1 to 24, as today. Anything else: 400 `invalid_input`. The
  console offers 1, 3, 6 and 12.
- **`reason`** (the note; the key keeps its name, which the contract already has): a string or
  absent. Trimmed; empty after trimming is stored as no note; more than 500 code points after
  trimming: 400 `note_too_long`, the rule and the code the refusal of a request uses
  (`backend/lib/src/validation/salon_validation_service.dart:244-259`). Today it is stored
  untrimmed and unbounded, and a non-string is silently dropped
  (`admin_provider_service.dart:249`). A non-string becomes 400 `invalid_body`, through
  `optionalString` (`backend/lib/src/http/body_fields.dart:40-45`).
- **`expectedPaidUntil`**: the paid-until date the caller showed its user.
  - **Absent:** no comparison. This is what today's console sends, and it keeps working.
  - **`null`:** the caller showed « no payment yet »; the stored date must be null.
  - **A date-time:** it must be the stored date. The two are equal when they fall in the same
    millisecond: the server stores microseconds, and a browser's dates hold milliseconds (the
    documented behaviour of Dart on the web; not re-measured here).
  - A string that is not a date-time: 400 `invalid_input`. Another JSON type: 400
    `invalid_body`.
  - **Absent and `null` are different**, so the route asks whether the key is in the body. The
    body readers read both as null (`body_fields.dart:13-16`) and cannot tell them apart.
- **The body itself:** not JSON, or not an object: 400 `invalid_body`, as the validation routes
  answer (`routes/admin/salons/[id]/validation/approve.dart:23-31`). Today such a body is read
  as empty and answers `invalid_input` (`paid.dart:14-19`).

**Answers:**

| Status | `error` | When | Today |
|---|---|---|---|
| 200 | — | recorded; the body is the offer object (§3.3) | same, without the new key |
| 400 | `invalid_body` | the body is not a JSON object; `reason` or `expectedPaidUntil` has the wrong JSON type | `invalid_input`, or silently accepted |
| 400 | `invalid_input` | `months` is not an integer from 1 to 24; `expectedPaidUntil` is not a date-time | same for `months` |
| 400 | `note_too_long` | the note is over 500 code points | accepted |
| 401 / 403 | `unauthorized` / `forbidden` | no session; not an admin | same |
| 404 | `not_found` | **no salon has this id** | also answered for a salon with no offer |
| 409 | **`no_offer`** | the salon exists and has no offer row | 404 `not_found` |
| 409 | **`paid_until_changed`** | `expectedPaidUntil` was sent and is not the stored date; or the date changed under this very request three times running (§5.1) | — |
| 405 | `method_not_allowed` | not a POST | same |

All in the standard envelope, `{ "error": "…" }` (BACKEND.md §3.3). The two new codes are 409:
the salon's state is in the way, not the admin's input. The route answers through
`salonValidationResponse`, which gains the two cases (`backend/lib/src/responses.dart:104-126`);
`resultResponse` would answer them 400 (`responses.dart:60-85`). Nothing is written on any
refusal: no date, no cleared warning, no Journal line.

### 3.2 Where paid months start (decision 359)

```
paid from  = the latest of: now, paid_until (if any), trial_ends_at
paid until = paid from + months × 30 days
```

Today: `the later of now and paid_until`, plus `months × 30 days`
(`salon_subscription_service.dart:200-207`). **A « mois » stays 30 days**: 12 mois are 360 days
(§11 question 2). The rule lives in one function of the service, used by the payment and by the
offer object's `nextPaymentFrom`.

Worked examples, for a salon whose trial runs from 2026-11-25 to **2027-02-23** (90 days,
`backend/lib/src/subscription/subscription.dart:6`):

| # | The salon, on the day of the payment | Recorded | Paid until, today's code | Paid until, after |
|---|---|---|---|---|
| A | Trial, day 10 (2026-12-05), never paid | 3 mois | 2027-03-05 (10 days past the trial) | **2027-05-24** (trial's end + 90 days) |
| B | Trial, day 80 (2027-02-13), never paid | 1 mois | 2027-03-15 (20 days past the trial) | **2027-03-25** (trial's end + 30 days) |
| C | Paid until 2027-06-30, on 2027-06-10 (20 days left) | 3 mois | 2027-09-28 | 2027-09-28 (unchanged) |
| D | In grace: trial ended 3 days ago (2027-02-26), never paid | 1 mois | 2027-03-28 | 2027-03-28 (from today: the days of grace are not charged) |
| E | Expired: 2027-04-10, never paid | 6 mois | 2027-10-07 | 2027-10-07 (from today) |
| F | Unpublished for non-payment, validated, complete: 2027-04-10 | 6 mois | 2027-10-07, and the salon is back online | the same |
| G | Suspended, any offer | any | by the row that fits its offer; the salon **stays suspended**, and an unpublished mark stays | the same |
| H | Trial, day 25 (2026-12-20), already paid until 2027-01-04 under today's rule | 1 mois | 2027-02-03 (still inside the trial) | **2027-03-25** (trial's end + 30 days) |

Row H is the only way an old payment shows: a month recorded during a trial before this round
stays absorbed by the trial. Nothing recomputes it, and no correction exists in this round
(§12).

After a payment the offer's status is `paid` at once, also during the trial: `paid` is read
before `trial` (`salon_subscription_service.dart:295-302`). The offer card then reads « Offre
Pro active · jusqu’au 24 mai 2027 », and its « Fin de l’essai » row keeps the trial's date.

What a payment does besides the date is unchanged: the warning cycle is reopened; a salon
unpublished for non-payment goes back online when it was validated and taken live, is a draft
and passes the go-live checks; the website is asked to rebuild
(`salon_subscription_service.dart:208-232`).

### 3.3 The offer object: one new key

Four answers carry it: this route's; `GET /admin/salons/{id}/validation` (`offer`,
`backend/lib/src/validation/salon_validation_service.dart:385`); the salon's own
`GET /providers/{id}/subscription`; and `PUT /providers/{id}/subscription`, the choice of an offer
(`backend/routes/providers/[id]/subscription.dart:42`, `:51`). One function builds all four
(`salon_subscription_service.dart:307-325`).

```jsonc
{
  "tier": "pro",
  "status": "trial",
  "trialEndsAt": "2027-02-23T09:00:00.000Z",
  "paidUntil": null,
  "graceEndsAt": "2027-03-02T09:00:00.000Z",
  "unpublishedForBilling": false,
  "seats": { "cap": 5, "used": 2 },
  "nextPaymentFrom": "2027-02-23T09:00:00.000Z"   // NEW
}
```

- **`nextPaymentFrom`**: the instant a payment recorded now would count from: the latest of the
  server's now, `paidUntil` and `trialEndsAt`. Always present from this round's server, never
  null. When it is the server's now, it is already in the past when it is read; a reader takes
  the later of it and its own clock.
- It is derived from dates the salon's members already read, and it is no billing secret. The
  Pro app's reader takes the keys it knows and ignores the rest
  (`salon_subscription.dart:70-93`). The website reads `paidUntil` by name
  (`web/lib/pro/subscription-plans.ts:124-125`); **UNVERIFIED** that nothing on the website
  refuses an unknown key: its type check and its tests run in the backend PR's CI.

**Why the server sends it** (§11 question 17): the dialog must show the new date before the
click. If the console recomputed « the latest of three dates » itself, the rule would live
twice, and the first change to one side would show the admin a date the server does not write.
With the key, the rule lives once; the console adds `months × 30 days`, and that arithmetic is
pinned on both sides by one shared fixture (§8).

### 3.4 `GET /admin/salons/{id}/validation`

Unchanged, except that its `offer` carries the new key. The console reads from it what it
already receives: `offer`, `validation`, `owner` (with `kycStatus`, `kycDocCount`,
`reviewAccount`) and the salon's `timezone` and `status`
(`salon_validation_service.dart:374-439`).

### 3.5 The audit row

One row per recorded payment, as today, with more in it
(`admin_provider_service.dart:244-251`; the table, `backend/lib/src/db/migrations.dart:309-318`):

| Column | Value |
|---|---|
| `actor_admin_id` | the admin's id |
| `action` | `subscription.paid` |
| `target_type`, `target_id` | `provider`, the salon's id |
| `reason` | the note, trimmed, or null |
| `metadata` | `{ "months": 3, "paidFrom": "…", "paidUntilBefore": "…" or null, "paidUntilAfter": "…" }` (today: `{ "months": 3 }`) |

The three dates make a line readable by itself, and they are what a later correction would
need. The note is in `reason` and not in `metadata` because the purge of a salon already erases
the `reason` of every row about it and keeps the row
(`backend/lib/src/db/postgres_salon_purge_repository.dart:346-350`): the note follows that path
with no new code. `GET /admin/audit` already returns `reason` and `metadata`
(`postgres_audit_log_repository.dart:65-90`), so « Journal » needs no server change.

### 3.6 `docs/api/openapi.yaml`

- `/admin/providers/{id}/subscription/paid` (`openapi.yaml:4817-4848`): the description says
  the rule of §3.2, in 30-day months (today: « from max(now, current) »); the request gains
  `expectedPaidUntil` (`string`, `date-time`, `nullable`, not required, with « absent is not
  null » in words) and `reason` gains `maxLength: 500`; the responses gain `409` (`no_offer`,
  `paid_until_changed`) and the `400` names its three codes; `404` says « no such salon » only.
- `SalonSubscription` (`openapi.yaml:6792-6810`): one new property, `nextPaymentFrom`
  (`string`, `date-time`), **not** added to `required` (§12 says why `required` is left as it
  is).
- Then `npm run gen:api` in `web/`: the website's types change, its pages do not.

### 3.7 Console newer or older than the server

The backend is deployed first (§9), so « console newer than the server » only happens after a
backend rollback, or against a local server.

| What changed | New console × old server | Old console × new server |
|---|---|---|
| `offer.nextPaymentFrom` | Absent: the offer card is drawn whole; « Marquer payé » is **disabled** with « Le serveur ne gère pas encore l’enregistrement des paiements depuis cette page. » (§11 question 18) | Ignored. The old console merges the payment's answer over the salon as before, one key more |
| `expectedPaidUntil` | Never sent: the button is disabled | Not sent: no comparison; the payment is recorded |
| The paid-from rule | Not reachable: the button is disabled | The new rule applies. The old console shows no date, so nothing it shows becomes false; its bar still says « Paiement enregistré (3 mois) » |
| `reason` trimmed and bounded | Not reachable | The old console sends no note |
| 409 `no_offer` | Not reachable (and the console disables the button on « no offer » by itself) | The old console says « Une erreur est survenue. » where it said « Introuvable. » Neither helps; the new console fixes it |
| 409 `paid_until_changed` | Not reachable | Never answered to it: it sends no expected date. (The server's own retry, §5.1, is invisible) |
| 400 `invalid_body` for a malformed body | Not reachable | The old console never sends one |
| The audit row's `metadata` | Today's rows already hold `months` (`admin_provider_service.dart:250`), so « Journal » says the months for old lines and for an old server's lines; a line with no `months` shows the action's label alone | « Journal » of the old console shows what it showed |
| The validation view (a server from before B0.18) | The three cards are not drawn, as the owner card today; the button is disabled | — |

A window remains: the server is rolled back between the page's read and the click. The old
server then records the payment by today's rule, without the guard, and the dialog had shown
another date. The answer's own date is what the bar and the card show afterwards (§12).

## 4. Data model

**No table, no column, no index, no migration.** Checked: `provider_subscriptions` has
`paid_until timestamptz` nullable and `trial_ends_at` (`migrations.dart:749-757`);
`subscription_notices` is unchanged (`migrations.dart:761-766`); `audit_log` has `reason text`
and `metadata jsonb` (`migrations.dart:309-318`). The guard is a condition on an existing
column. `audit_log` has no index on `target_id` (its two indexes: `migrations.dart:319-320`):
this round reads no audit rows by salon, so none is added; the payment history's round will
need one.

## 5. Architecture & patterns

### 5.1 Backend

**One write.** `SalonSubscriptionRepository` gains one method, on both stores:

```dart
/// Records one payment: the new date, the reopened warning cycle and the
/// Journal line, or nothing. Null when the row's paid-until date is no longer
/// [readPaidUntil] (somebody else wrote it), or when the row is gone.
Future<SalonSubscriptionRow?> recordPayment(
  String providerId, {
  required DateTime? readPaidUntil,
  required DateTime paidUntil,
  required AuditEntry audit,
});
```

- **Postgres:** one transaction. `UPDATE provider_subscriptions SET paid_until = @new,
  updated_at = now() WHERE provider_id = @p AND paid_until IS NOT DISTINCT FROM @read
  RETURNING *`; no row: stop, nothing written. Then the delete of `subscription_notices` and the
  insert into `audit_log`. A repository that writes `audit_log` inside its own transaction
  already exists (`postgres_salon_purge_repository.dart:425-437`). Today's `update` builds its
  `SET` without any condition (`postgres_salon_subscription_repository.dart:69-102`).
- **In memory:** the same three effects or none, with the same answer. The store is given the
  **same** in-memory audit log that `auditLogRepository` is (`dependencies.dart:839-841`,
  `:1089-1091`: two separate objects today), so a local server's « Journal » shows the payment.
  The purge's in-memory twin is no model: it keeps its audit rows in a list of its own
  (`backend/lib/src/maintenance/salon_purge_repository.dart:365-366`). Without an audit log, which
  is how the tests that never record a payment build it, `recordPayment` throws: a forgotten
  wiring is loud, never an empty « Journal ».

**`SalonSubscriptionService.markPaid`**, in order:

1. `months` out of 1–24 → `invalid_input`.
2. The note is trimmed and bounded (§3.1) → `note_too_long`.
3. The offer row is read. **Only when there is none**, the salon is read (`byId`), to answer
   `not_found` or `no_offer`. In Postgres a row cannot exist without its salon
   (`migrations.dart:750`), and the existing tests record payments for a salon that is in the
   offer store only (`salon_subscription_test.dart:288-292`): they stand.
4. `expectedPaidUntil` sent and not the row's date (same millisecond) → `paid_until_changed`.
5. `paidFrom` = the latest of now, the row's date, the trial's end; `paidUntil` = `paidFrom` +
   `months × 30 days`.
6. The audit entry is built **here, at each attempt**, from that attempt's dates (§3.5), and goes
   with `recordPayment`; `readPaidUntil` = the row's date **as read from the store**, exact.
   Null back: the date moved between the read and the write. With an expected date:
   `paid_until_changed`. Without one (today's console): start again from step 3, at most three
   times in all, then `paid_until_changed`. Today two payments sent at the same moment both
   read the same date and both write the same result: one is lost, and both have a Journal
   line.
7. The republish step, unchanged and after the write (`salon_subscription_service.dart:210-232`).
   It stays outside the transaction: it writes another table through another repository and
   asks the website to rebuild. If it fails, the payment and its line are recorded, the request
   answers 5xx, and the console treats that as « no answer » (§2.7 step 8): it reads the date
   again and finds the payment.
8. The answer: the derived offer, with `nextPaymentFrom`.

`AdminProviderService.markSubscriptionPaid`, the only caller of `markPaid`, hands down the admin's
id and the note, and no longer appends by itself (`admin_provider_service.dart:233-253`). It
cannot build the entry: the three dates exist only once the row is read, and change at each
attempt.

**The route** (`paid.dart`) reads the body as the validation routes do, asks whether
`expectedPaidUntil` is present, reads `reason` and `expectedPaidUntil` with `optionalString`,
and answers through `salonValidationResponse`.

### 5.2 Console

**The store** (`AdminProviderDetailProvider`):

- **It keeps the whole second read**, not the owner alone: the offer, the validation, the owner
  and the salon's zone, keyed to the salon's id and dropped with it, as the owner is today
  (`admin_provider_detail_provider.dart:113-119`, `:184-189`). `ownerRead` becomes `viewRead`;
  `retryOwner` becomes `retryView`.
- **The offer has its own field.** The payment's answer is written there and nowhere else. The
  salon's map is never patched with an offer again: `_whole` goes for `markPaid`
  (`admin_provider_detail_provider.dart:212-215`).
- **`_act` takes the salon's id and the action.** An answer whose id is not the one on screen is
  written nowhere. The busy state is `acting: AdminSalonAction?` (`feature`, `suspend`,
  `restore`, `pay`), reset when the salon changes, so the bar can put the loader on the button
  pressed.
- **After a payment, a suspension or a lift**, the store reads the salon and the second read
  again, quietly. Today an action asks for nothing (a test pins it:
  `mobile/test/unit/admin_detail_providers_test.dart:383-393`; it changes with this).
- **`errorCode`** is kept beside `error`, so the page can tell a salon that does not exist from
  a failed read (the request's page does: `admin_salon_validation_detail_screen.dart:193-204`).
- **`offerInDoubt`**: the paid-until date the payment in doubt carried. Set when a payment got no
  answer (§2.7 step 8), and when a refused one's new date could not be read (step 7). A
  successful read with the **same** date does not clear it; a read with another date, a recorded
  payment, another salon or the session's end does. Step 7 reads it to choose its words, for the
  attempts of step 8 only: the field also says which of the two it was.
- **`latePayment`**: the data-free notice of §2.7 (the salon's id and one of three outcomes),
  the only thing `clear()` keeps.
- **A `not_found` on the salon's own read empties the salon held** (§2.10).
- A missing error sentence is `kGenericErrorMessage`, never « Action impossible » or « Erreur
  lors du chargement » (`admin_provider_detail_provider.dart:135`, `:176`, `:234`); the same for
  « Ouvrir un litige », whose store has its own (`admin_disputes_provider.dart:58`) and whose
  fallback on the page is « Échec » (`admin_provider_detail_screen.dart:159`).

**The page reads nothing of another salon.** Today it guards the salon's data by id and passes
the store's loading flag and error as they are (`admin_provider_detail_screen.dart:171-175`),
and it asks for its own salon only after its first frame (`:52-57`): the first frame can draw
the previous salon's error. After: the loading flag, the error and its code count only when the
store holds this page's id, as on the request's page
(`admin_salon_validation_detail_screen.dart:186-214`).

**The offer's reader.** A console model, `AdminSalonOffer`, read from the `offer` object with
no invented value: the tier or « unknown »; the status or « unreadable »; each date or absent;
`paidUntil` **also kept as the string the server sent**, which is what `expectedPaidUntil`
sends back, untouched; `nextPaymentFrom` or absent (an older server). `SalonValidationDetail`
uses it (`mobile/lib/models/admin_salon_validation.dart:553-555`), so the request's page and
the salon's page read one model. `SalonSubscription.fromJson` stays the Pro app's
(`mobile/lib/services/api/api_pro_subscription_service.dart:60`) and is no longer called by the
console.

**The service.** `markSubscriptionPaid(SalonId id, {required int months, String? note,
required String? expectedPaidUntil})` returns a typed answer (`AdminResponse<AdminSalonOffer>`),
keeps the server's code, and sends the id as one encoded path segment, as the validation calls
do (`admin_service.dart:347-352`). `kPaymentMaybeRecordedMessage` is replaced by the sentences
of §2.7.

**What counts as « no answer »** is told by exclusion. The typed answer keeps no HTTP status
(`mobile/lib/services/admin/admin_response.dart:14-42`), an HTML error page has no code, and a
success that cannot be read is worded as a failure (`bad_response`, `admin_service.dart:507-514`).
So one list holds the refusals that prove nothing was written: `paid_until_changed`, `no_offer`,
`not_found`, `invalid_body`, `invalid_input`, `note_too_long`, `forbidden`, `unauthorized`. **Any
other failure puts the payment in doubt.** The call passes `routeMayBeMissing: false`: with the
default, a 404 that is not the server's would say « Le serveur ne gère pas encore la validation
des salons. » (`:516-525`, `:607-608`).

**The dialog** (`showPaymentDialog`) watches the store, so its dates change when a read
answers. The preview is `the later of offer.nextPaymentFrom and AppClock.now()` + `months × 30
days`. It computes one other thing, **why** the months start there, by comparing instants: the
start is `offer.trialEndsAt` → « fin de l’essai gratuit »; it is `offer.paidUntil` → « fin de la
période déjà payée »; anything else, the console's own clock included → « aujourd’hui ». When the
two dates are the same instant, the paid period is named.

**Navigation.** One helper beside `shownPlace` (`mobile/lib/core/router/admin_router.dart:109-118`):
« open this page, or go back to it when it is the page underneath ». Both pages' links use it, the
decision bar's included, and so does a decision that succeeds (§2.4). It answers when the page it
opened is left, and the caller then reads its own page again.

**The pin.** `design_system_pin_test.dart` forbids a hand-built `AlertDialog` and
`showDialog<bool|String>` outside the two dialog components
(`mobile/test/unit/design_system_pin_test.dart:103-132`); `SimpleDialog` and `showDialog<int>`
passed under it. It gains both.

## 6. Security & privacy

- **Authorization is unchanged.** Admin role, at the `/admin` gate (T17). A salon's member, a
  client, a cron token and no token are refused before the handler.
- **The threat-model row T54** (« `paid_until` flips only through the audited admin action »)
  gains three sentences in the backend PR: the action and its Journal line are one write; a
  caller that says which date it saw is refused when the date has moved; a salon with no offer
  is told apart from a salon that does not exist. No new row.
- **`no_offer` versus `not_found`** tells an admin, and nobody else, whether a salon id exists.
  The admin's own salon read already tells it.
- **The note** is free text typed by an admin about a salon. It is bounded (500), stored in
  `audit_log.reason`, shown in « Journal » only, never sent to the salon, never logged, and
  erased with the salon's other reasons when the salon is purged (§3.5). The dialog says what
  it is for; it does not ask for an account number, and MyWeli holds no payment credential
  anywhere.
- **Idempotency** (BACKEND.md §3.7; `docs/design/backend-session-end.md:790-791` names the gap).
  The guard does the job an `Idempotency-Key` would do here, and more simply: a repeated
  request carries the date the page showed, the first one changed that date, so the second is
  refused. The difference: a key replays the first answer (200), the guard answers 409 and the
  console reads the date again. No key is added (§11 question 20). BACKEND.md §3.7's sentence
  about money endpoints is about endpoints that move money; this one records a date, and the
  backend PR says so there.
- **The review account's salon** is refused by the console only (§2.8). The server still
  accepts a payment for it; the weekly reset rewrites the date (§11 question 13).
- **A salon with no owner** is refused by the console only. The server has no owner check on a
  payment (§12).
- **Session end.** The store is emptied as today, and the page's new fields (the offer, the
  validation) are emptied with it. `latePayment` holds a salon id and an outcome, nothing
  personal. `AdminProviderDetailProvider` already receives the session where the console builds
  it (`mobile/lib/main_admin.dart:123-128`), which is what the session-end guard checks.
- **Reads are still not audited**, and the session is still one password (decision 352). This
  round adds no new read.
- **Nothing public changes.** The offer never enters a public salon payload (T54): the new key
  is on the offer object only.

## 7. Performance

- **Server:** a payment makes no more reads than today (the salon is read only when there is no
  offer row) and one transaction of three statements where it made three separate ones.
  `nextPaymentFrom` costs no query.
- **Console:** the salon's page makes the same two reads on opening. After a payment, a
  suspension or a lift it makes them again (two requests). The dialog makes none on opening.
- No list changes; no new polling; nothing is read per row.

## 8. Testing plan

No full suite is run in parallel with another; goldens are authored on Linux (`goldens.yml`).

### Backend

**Unit** (`backend/test/subscription/salon_subscription_test.dart`, group `markPaid`, a fixed
clock):

- one case per row A–H of §3.2, each asserting the exact date;
- `12 months are 360 days`;
- the existing case titled « extends from max(now, paidUntil) » never reads the date it names
  (`salon_subscription_test.dart:194-239`): rewritten to assert it;
- `nextPaymentFrom`: trial → the trial's end; paid → the paid-until date; grace, expired → now;
  paid until a date before the trial's end → the trial's end;
- `expectedPaidUntil equal to the stored date → recorded`; `… equal to the millisecond, stored
  with microseconds → recorded`; `… null, nothing stored → recorded`; `… null, a date stored →
  paid_until_changed`; `… another date → paid_until_changed`; `absent → recorded whatever the
  stored date`; `not a date-time → invalid_input`;
- on every refusal: the date is unchanged, the warnings are not cleared, no audit row, no
  rebuild asked;
- `unknown salon → not_found`; `a salon with no offer row → no_offer` (today both are
  `not_found`, and only the unknown id is tested: `salon_subscription_test.dart:300-304`);
- the note: `trimmed`; `blank → null`; `500 code points kept`; `501 → note_too_long`;
- the audit row: `months`, `paidFrom`, `paidUntilBefore` (null the first time),
  `paidUntilAfter`, `reason`;
- **the lost race**, with a store that lets another payment in between the read and the write
  (the pattern exists: `_RacingSubscriptions`, `salon_subscription_test.dart:1066-1089`). Each
  case is seen red under the fault it names:
  - an expected date sent → `paid_until_changed`, one change of date, one audit row (fault:
    trying again without comparing);
  - no expected date, one race lost → recorded once, on top of the other payment's date, and the
    line's `paidUntilBefore` is that date (faults: writing the first computed date; reusing the
    first attempt's audit entry);
  - no expected date, three races lost → `paid_until_changed`, nothing written by this request
    (fault: no limit);
- `suspended: recorded, the salon stays suspended, the unpublished mark stays`;
- suspended, paid, then lifted: the salon is a draft, still marked unpublished, its offer paid;
- the republish cases, kept as they are.

**Twin contract** (both stores; the Postgres suite re-runnable): `recordPayment` writes the
date, clears the warnings and appends the line; with a stale `readPaidUntil` it writes none of
the three and answers null; with a failing audit insert the date is unchanged; two calls from
the same read: one succeeds, the other answers null. On Postgres also, two `markPaid` in one
`Future.wait` with the same expected date: one recorded, one refused, one audit row (the pattern:
`backend/test/db/postgres_repositories_test.dart:4247-4273`). The two may happen not to overlap,
so the stale-read case above is the one that must go red without the `IS NOT DISTINCT FROM`.

**Wiring:** a payment recorded through the composition root (`dependencies.dart`, in memory)
appears in `auditLogRepository.list()`; seen red without the shared audit log.

**Handler** (`backend/test/subscription/salon_subscription_routes_test.dart`): 405 on GET; 400
`invalid_body` for a body that is not JSON, an array, `reason: 5`, `expectedPaidUntil: 5`; 400
`invalid_input` for `months` 0, 25, `"3"`, absent; 400 `note_too_long`; 404; 409 `no_offer`;
409 `paid_until_changed`; `expectedPaidUntil: null` is not « absent »; 200 with the new key.

**Contract** (new, `backend/test/contract/admin_subscription_paid_contract_test.dart`): the 200
body against `SalonSubscription`; each documented status and code; the 200 of
`PUT /providers/{id}/subscription`, which carries the same object. The contract checker refuses
a key the schema does not declare (`backend/test/contract/openapi_shape.dart:11-16`), so this
test and the existing validation contract test are **seen red** with the new key before the
schema is edited.

**Security / negative:** no token → 401; a client's and a salon member's token → 403 (the gate's
routing test already names this route, `backend/test/admin_gate_routing_test.dart:58`, `:112`);
a note is never in a log line; a refusal appends no audit row.

**Shared fixture:** one JSON file of cases (`nextPaymentFrom`, `months` → the new date), read by
a backend unit test and by a console unit test. It pins `months × 30 days` on both sides.

### Console

0. **The harness first** (`mobile/test/support/admin_console.dart`). `FakeAdminServer` has no
   branch for `/suspend`, `/feature` or `/subscription/paid`: they fall to the last line and
   answer 404 `not_found` (`admin_console.dart:218-284`). It gains the three, each scriptable;
   `providerDetail` becomes one answer per salon id (today one for all,
   `admin_console.dart:186-189`, `:264-266`). The fixtures' `detailJson` has one offer shape
   (`mobile/test/support/admin_salon_validation_fixtures.dart:114-119`): it gains an `offer:`
   parameter and one builder per state (none, trial, paid, grace, expired, unpublished, paid
   and unpublished, an older server's shape, a paid-until date with microseconds, an unknown
   status). Fixture addresses stay on `example.com`.
1. **Store** (`mobile/test/unit/admin_detail_providers_test.dart`): the second read keeps the
   offer and the validation; a payment's answer goes to the offer and **never** into the salon
   (the salon's `status` is unchanged: seen red on today's merge); an answer for another salon
   writes nothing; the busy action is reset by a change of salon; after a payment, a suspension
   and a lift the two reads are asked again (the pinned test at `:383-393` is rewritten); a lost
   answer sets `offerInDoubt`, a read with the same date keeps it, a read with another date
   clears it; a `not_found` on the salon's read empties the salon held; `clear()` empties
   everything but `latePayment`; an answer after the session ended writes only `latePayment`;
   `not_found` keeps its code.
2. **Reader:** `AdminSalonOffer` on each fixture; an unknown status is unreadable, never
   « expired »; the paid-until string is kept byte for byte.
3. **Service:** the request's body (months, note, `expectedPaidUntil` present and null when
   there is no date); each code keeps its sentence; each code of §5.2's list is a refusal, and a
   dropped connection, a 500 `internal_error`, a 502 in HTML, an unreadable 200 and a 404 that is
   not the server's are each « no answer »; no answer is never « Réessayez » by itself
   (the existing test, `mobile/test/unit/admin_session_end_test.dart:240-248`, is rewritten for
   the new sentence and seen red first). `mobile/test/unit/salon_id_type_test.dart:168` pins
   the method's signature as text and is updated.
4. **Widget, the page:** each row of §2.10's two tables; the three « Réessayer » start one
   read; the focus after « Réessayer » stays in its card; the link to the public page only for
   an online salon with a slug, and the URL it opens; « Ouvrir la demande » goes back when the
   request is underneath and pushes otherwise (and the same for « Ouvrir la fiche du salon »),
   with the stack's depth asserted; the page reads again on the way back; **request A → salon B →
   request B → « Retour » → « Retour » draws request A**, not its skeleton (seen red without the
   new read); a decision taken over the salon's page goes back to it, and to the queue otherwise;
   each line of §2.9, the salon paid while suspended then lifted included; the doubt's line (busy
   button, failed read, same date, new date, focus); the loader is on the
   button pressed; the not-found state has no « Réessayer »; a page opened after another
   salon's failed read draws its skeleton on the first frame, never that error (seen red).
   `mobile/test/widget/admin_provider_detail_owner_test.dart` keeps passing with the owner
   card directly under the salon's card.
5. **Widget, the dialog:** what it shows for each offer state; the new date for each duration,
   from the shared fixture; no duration → the field's error and the focus; the note's counter and
   limit; busy state (loader, « Annuler » disabled, no dismissal, fields disabled), also while
   the date is read again; the three reasons for the starting date (trial, paid period, today,
   and today again when the console's clock is the later one); an arrow chooses; each case of
   steps 6–11 of §2.7; **no answer, then a 409: the dialog closes and « Rien n’a été enregistré »
   is never said**, also when the dialog was cancelled and opened again in between; the page left
   while the payment is out, for its three outcomes; Entrée in the note does not confirm; Échap
   cancels; the focus returns to « Marquer payé »; the session ends under the open dialog, and
   under a dialog whose payment is out.
6. **Accessibility** (`mobile/test/a11y/`): 48 px targets on the new controls; 200 % text on the
   page at `kConsoleWide` and `kConsoleNarrow` (`admin_console.dart:511-512`) and in the dialog,
   where a failure's message is in view when it appears, with `expectNoMidWordBreak`,
   `expectNoVerticalClip` and `expectNoUndeclaredTruncation` (`mobile/test/a11y/_a11y.dart:391`,
   `:1111`, `:1176`); the two cards' titles are level-2 headings; the live line is heard; the
   disabled button's reason is in the semantics tree; a busy button keeps a name (**UNVERIFIED**
   today). The dialog's title joins a title sweep: `dialog_titles_test.dart` reads the titles
   passed to `showConfirmDialog` and `showInputDialog` only
   (`mobile/test/a11y/dialog_titles_test.dart:14`).
7. **Layout** (`mobile/test/a11y/admin_salons_owner_layout_test.dart`): the page stacks to one
   column when « Voir la page publique », « Ouvrir la demande », « Réessayer » or the
   request pill's label would break in the left column, tried with the longest, « Aucune demande
   de mise en ligne »; « Marquer payé » joins the labels that may not
   break; a date breaks between words only.
8. **« Journal »:** a payment's line reads « Abonnement marqué payé · 3 mois »; a line without
   `months` reads the label alone; a 500-character note is drawn whole.
9. **The request's page:** its « Offre » line for each state, from the same function; « Ouvrir
   la fiche du salon » is always there, under « Statut du salon », and the decision bar keeps its
   own.
10. **Goldens:** new, the salon's page wide and narrow, and the dialog; changed,
    `admin_validation_detail.png` (the new link). Every changed image is looked at.

**Guards, each seen red once on committed work:** the design-system pin's two new patterns
(with today's `SimpleDialog` still in place); a new pin that nothing under
`lib/screens/admin`, `lib/providers/admin` or `lib/models/admin_*` calls
`SalonSubscription.fromJson`; the contract tests of the new key; the store's « never into the
salon » test; the session-end guard, unchanged, still green.

**What the repository cannot test:** that the link opens a new tab in a real browser; anything
about production's data or its `SUBSCRIPTION_ENFORCEMENT`; the live console behind its sign-in;
a real network that never answers.

## 9. Rollout

1. **This spec** → the owner's sign-off (§11): given on 2026-12-22. Its PR is docs only.
2. **Backend PR** → CI green → merge on the owner's word. The merge builds the image; the
   website's types change, its pages do not.
3. **Production backend deploy** on the owner's yes at that moment: `deploy-backend.yml` with
   the `image_tag` that build printed, read in its log, then the `backend-production` review.
   **Safe alone:** today's console sends no expected date and keeps working (§3.7); from this
   deploy on, a payment it records follows the rule of decision 359. **Rollback:** the previous
   revision; no migration to undo. A payment recorded in between keeps its date.
4. **Reading the backend back**, with nobody's data in a Claude session and the admin token in
   none:
   - by Claude: the revision that serves 100 % of the traffic and its image digest, which are
     what proves the new code serves; the health check; `POST` on the route with no token → 401,
     which proves only that the gate holds (it answers before the handler, and the previous image
     answers the same: `backend/routes/admin/_middleware.dart:42-45`);
   - by the owner, in a separate terminal, with `adm` (`docs/DEPLOYMENT.md` §10.2 step 2). It
     prints counts and state words only, which can be pasted anywhere:

     ```
     adm "$API/admin/providers?pageSize=100" | jq -r '.items[].id' | while read -r id; do
       adm "$API/admin/salons/$id/validation" |
         jq -c 'if has("offer") then {offer: (.offer.status // "none"), unpublished: (.offer.unpublishedForBilling // false), from: (.offer.nextPaymentFrom != null)} else {failed: (.error // "unknown")} end'
     done | sort | uniq -c
     ```

     Every line with an offer must read `"from":true`: that is the proof of the new behaviour. A
     `failed` line means a read was refused (the token lasts about 15 minutes): sign in again and
     run it whole again. The counts also answer two things nobody
     could read for this spec: how many salons have no offer, and whether any is marked
     unpublished for non-payment. The first 100 salons only; a second page when there are more.
   - No payment is recorded to test production. The route's refusals are tested in the
     repository.
5. **Console PR** → goldens on Linux → CI green → merge on the owner's word.
6. **`deploy-admin.yml`** on the owner's yes (`admin-production` review). It ships every console
   change merged since the last console deploy; the list is read and told before the yes.
   **Rollback:** the previous console build; the server serves both (§3.7).
7. **Reading the console back:** by the owner, on admin.myweli.com: one salon's page (the two
   cards, the links both ways, the public page), and the dialog opened and **cancelled**. The
   first real payment is recorded when a salon really pays. Told in words; no screenshot of a
   live page goes into a Claude session or a roadmap entry.
8. **The records PR:** this spec's status, the roadmap entries, BACKLOG B20.2.

## 10. Definition of done

- [x] `dart analyze` 0 · `flutter analyze` 0 · format clean · full suites green, one at a time.
- [x] The contract, `web/lib/api/schema.ts`, BACKEND.md (T54, §3.7's sentence), SYSTEM.md §11.2
      (the new shared widgets) and §21 (any row this closes), admin-console-ui.md §3 item 5,
      `docs/design/backend-session-end.md` §17.4 (the gap it names is closed),
      `docs/design/team-access-r2a-offers.md` (`:51-53`: the rule decision 359 replaces, and the
      guard) and `docs/design/pro-companion-path.md` (`:408`: the minor it lists is closed),
      updated in the PR that changes them.
- [x] Every new guard watched red once on committed work.
- [x] Goldens authored on Linux; every changed PNG looked at.
- [ ] The link to the public page tried in a real browser.
- [x] A roadmap entry per PR; this spec's status updated; BACKLOG B20.2.
- [x] Feature branches and PRs; owner-authored commits; no attribution line.
- [ ] Each deploy read back as §9 says before it is called live. *(2026-12-22: Claude's part of
      step 4 is done, the revision, its digest, health and the 401; the owner's counts and the
      owner's look at the console, step 7, are not reported yet.)*

## 11. The sign-off's questions, all answered

**Answered on 2026-12-22, all 21 at once: « Approve as recommended ».** They are decisions
363–383 in `docs/BACKLOG.md` §2, in this order: question 1 is decision 363, question 21 is
decision 383. Each « Recommended » below is the answer. Nothing here is open.

1. **The copy of §2.12.** Any sentence to change? One choice inside it: « Enregistrer le
   paiement » or « Marquer payé » on the confirm button. *Recommended: none to change;
   « Enregistrer le paiement ».*
2. **A « mois » is 30 days** (12 mois = 360 days, five days short of a year). Options: keep 30
   days; or calendar months (the same day of a later month). *Recommended: keep 30 days. It is
   today's rule, the dialog shows « 360 jours » and the exact end date, and calendar months
   need a rule for the 29th to the 31st. Fact: `salon_subscription_service.dart:204-207`.*
3. **The « Offre » card's wording:** the sentence the request's page already uses, shared by
   both pages, plus the three dates as rows; and the fix that adds « · salon dépublié pour
   impayé » whatever the status (§2.3). *Recommended: yes. Without the rows a passed date
   disappears; without the fix a paid offer hides that the salon is offline.*
4. **An expired offer on a salon still online** reads « Offre expirée » beside « Actif », and
   nothing more. Options: that; or a warning that the salon should be offline. *Recommended:
   nothing more. Whether such a salon is unpublished is a server switch, off unless set, whose
   live value nobody read, and decision 69 is open.*
5. **The request's card** shows the request's state and « Ouvrir la demande », always, also for
   a salon that never asked. A decision taken there then goes back to the salon's page, instead of
   leaving for « Salons à valider » as today; from the queue nothing changes (§2.4). Options:
   that; or always leave for the queue, which drops the salon's page. *Recommended: yes, and go
   back.*
6. **On the request's page, « Ouvrir la fiche du salon » is always offered** (today only when a
   validation meets a suspension or a lapsed offer). It is added in the salon's first card, under
   « Statut du salon »; the one in the decision bar stays where it is, beside the sentence that
   sends there. *Recommended: yes.*
7. **Between the two pages:** opened over one another, and when the page underneath is already
   the one asked for, the link goes back to it (§2.4). One salon's two pages never stack a third;
   « Autres salons du propriétaire » can still stack another salon's pages over them, and each
   page reads itself again on the way back. *Recommended: yes; « Retour » then always means one
   step back.*
8. **The public page:** a link only for a salon that is online, in a new tab, and no « Copier
   le lien ». Options: that; or add « Copier le lien ». *Recommended: the link only. Copying is
   one more button and one more bar; it can join the round that adds « Copier » elsewhere.*
9. **KYC:** the owner card shows the KYC status; the link to the file waits for the KYC round.
   *Recommended: yes. Fact: the file's page has no « Retour » and leaves for its list after a
   decision (`admin_kyc_detail_screen.dart:68`, `:94`, `:108`).*
10. **The team is not in this round.** It needs a new server read. *Recommended: the
    « Abonnements » round, with the seats (5 for Pro, 15 for Business and Réseau).*
11. **The payment history is not in this round** (« Abonnements »). But « Journal » should make
    a payment readable. Options: (a) the action's cell says the months, and the « Motif » cell
    shows its text whole instead of two lines, for every line of « Journal »; (b) the months
    only; (c) nothing in « Journal » this round. *Recommended: (a). It is console-only: the
    server already returns both. Fact: the « Motif » cell cuts at two lines
    (`admin_audit_screen.dart:79-86`).*
12. **Dates** are written « 12 nov. 2026 », in the salon's time zone. *Recommended: yes; the
    request's page already does (`admin_salon_validation_detail_screen.dart:1013-1014`).*
13. **The stores' review account's salon:** « Marquer payé » disabled with a sentence, and a
    line in the offer card. Options: console only; or the server refuses too
    (`demo_account_locked`, the code a tier change already gets, as a 403:
    `backend/routes/providers/[id]/subscription.dart:59-60`). *Recommended: console only. A
    payment recorded there harms nothing and the weekly reset rewrites the date.*
14. **The other faults that join this round** (§1.1 items 3 and 6, §2.8, §2.10): an answer tied
    to the salon on screen; the offer never merged over the salon; the loader on the button
    pressed; « Échec » and « Action impossible » replaced; a state for a salon that does not
    exist; the previous salon's error never drawn on a new page's first frame (§5.2); a
    payment's lost or late answer never silent. Not in this round: the bookings card
    and the salon id's encoding in the provider routes (§12). *Recommended: yes.*
15. **A payment recorded for a salon that is not online** (suspended, never validated,
    incomplete): the page reads the salon and its request again, the bar says the salon is not
    online, and the offer card says why and names the next step (§2.9). *Recommended: yes.*
16. **The order of the four rounds:** the salon's page, Clients, the dashboard, « Abonnements »
    (before the first trial ends, about 2027-02-23). It is proposed, not confirmed (decision
    358). *Recommended: confirm it. This round is the ground « Abonnements » stands on.*
17. **Where the date shown before the click comes from.** Options: (a) the server's offer says
    from when a payment would count (`nextPaymentFrom`), and the console adds the months; (b)
    the console recomputes the rule from the three dates, and one shared fixture pins both
    sides; (c) a « dry run » request. *Recommended: (a), with the fixture pinning the
    month arithmetic. One rule, in one place; (b) puts the rule in two languages; (c) is a
    second request for a date the server can send with the offer.*
18. **A console newer than the server** (after a backend rollback): « Marquer payé » is
    disabled with a sentence. Options: that; or fall back to today's flow without dates.
    *Recommended: disabled. The older server would record by the old rule, with no guard,
    behind a dialog that promised another date. A rollback is rare and short.*
19. **A salon with no owner** (an erased account): « Marquer payé » disabled with a sentence, in
    the console only. Options: that; leave it enabled; or have the server refuse too.
    *Recommended: disabled in the console. Nobody is there to have paid, and such a salon is on
    its way to deletion. Fact: the server has no owner check on a payment.*
20. **No `Idempotency-Key` on the route.** The guard of decision 360 already refuses a repeated
    payment; a key would replay the first answer instead of refusing. *Recommended: no key.
    BACKEND.md §3.7 gains one sentence saying why this route has none.*
21. **A paid salon that stays offline**, although it was validated and online before: its profile
    was no longer complete when the payment was recorded, or it was suspended then. No button of
    **the console** puts it back online. Its owner can, with « Remettre en ligne » in MyWeli Pro,
    once the profile is complete, and no month is added
    (`backend/lib/src/salon_provisioning_service.dart:289-310`, `:385-419`); a further payment
    does it too, and adds months. Options: say so in the offer card, which names the owner's way
    (§2.9); or add a « Remettre en ligne » to the console, which needs a new server action.
    *Recommended: say so, and settle the rest with decision 69. The owner's read of §9 step 4
    counts the salons still marked unpublished.*

## 12. Named limits (known, accepted, written down)

**Not done in this round, and why:**

- **No correction of a payment** (decision 360). A payment recorded for the wrong salon, or for
  too many months, stays. Until the action exists, the fix is a database change by hand, which
  is a production change of its own with the owner's yes.
- **Months recorded during a trial before this round** stay absorbed by the trial (§3.2 row H).
  Nothing recomputes them. Whether any exists in production was not read.
- **Nothing tells the salon** that a payment was recorded: no e-mail, no notification. The Pro
  app shows the new date the next time it reads the offer.
- **The server accepts a payment for a salon with no owner, and for the review account's
  salon.** The console refuses both; a bare request is still recorded.
- **A paid salon that stays offline** (§11 question 21): a salon unpublished for non-payment
  that pays while its go-live checks fail, or while it is suspended, keeps its unpublished mark.
  « Lever la suspension » then answers that it is unpaid, though it paid
  (`admin_provider_service.dart:198-202`). The offer card says it is paid and still offline, and
  names the way out: its owner's « Remettre en ligne » in MyWeli Pro (§2.9). No button of the
  console does it. It belongs with decision 69.
- **« Validation à terminer » writes no audit row** (from the study; **UNVERIFIED** today).
- **The dialog's new date is right only if the computer's clock is.** The console starts from the
  later of the server's instant and its own clock. A clock that runs ahead shows a date too late
  by as much, at any hour, for a salon in grace or expired, and for another when it is ahead by
  more than the time left. With a right clock, the date can still be one day off around midnight
  in the salon's zone. The server refuses nothing for that; the bar and the card show its date
  afterwards.
- **A payment in doubt is forgotten when another salon is opened, or the tab is reloaded.** If
  the lost request lands after that, « Journal » and the new date are the only signs. The server
  still refuses a second payment sent from the old date.
- **A rollback between the page's read and the click** records by the old rule (§3.7).
- **A late answer after the session ended is said only if the same salon's page is opened again
  in the same tab** (§2.7). Otherwise « Journal » is the only trace.
- **Nothing is pushed to an open page.** A page left open shows what it read.
- **A quiet re-read that fails still says nothing** after a suspension, a lift or a « Mettre en
  avant », and on the way back from the request's page: the page keeps what it showed. Only a
  payment's doubt is said (§2.10).
- **Where the focus is after « Suspendre », « Lever la suspension » or « Mettre en avant »** was
  not measured: the button pressed is disabled while its action is out. This round tests the
  focus around the payment's dialog only.
- **The dialog has no time limit of its own**, and it cannot be left while the payment or the
  read after it is out (**UNVERIFIED** whether the HTTP client has one).
- **The website may serve a suspended salon's page for up to 5 minutes**
  (`web/app/[slug]/page.tsx:34`).
- **« Journal »** still shows « provider · {id} » as the target, not the salon's name, and
  filters by action and admin only (`admin_audit_screen.dart:128-133`;
  `backend/routes/admin/audit/index.dart:12-17`). It says « abonnement » where the pages say
  « offre ». The « Abonnements » round takes the payment history; the words go with it.
- **The purge clock of a salon whose owner was erased** is shown on no admin page.
- **The bookings card** lists the 20 furthest-future bookings under the title « Derniers
  rendez-vous » (`admin_provider_service.dart:117-121`: **UNVERIFIED** which 20 the repository
  returns first). Its own change, not this round's.
- **The salon id is not encoded** in the console's provider routes (`admin_service.dart:170-196`).
  The payment call is fixed here because it is rewritten; the other four wait for one PR that
  does them together.
- **The KYC file's page has no « Retour »** (§11 question 9), and still says « Action
  impossible » (`admin_kyc_detail_screen.dart:73`, `:99`). « Échec » stays on the console's other
  pages too (clients, moderation, disputes, the Salons list's other actions).
- **A reload of the salon's page lands on the list:** a page opened over a list keeps the
  list's address (`admin_router.dart:109-112`).
- **The contract stays behind in three places:** `SalonSubscription.required` omits `paidUntil`
  and `unpublishedForBilling`, which the server always sends (`openapi.yaml:6797`;
  `salon_subscription_service.dart:317`, `:322`); `GET /admin/providers/{id}` documents no
  response body (`openapi.yaml:4777`); admin-console-ui.md §2 says « radius 12 » where the cards
  use the medium radius. Widening `required` changes the website's generated types and its
  fixtures: its own small PR.
- **The test router is a hand copy** of the console's (`admin_console.dart:420`).
- **`SalonSubscription.fromJson` still invents defaults for the Pro app.** The console stops
  using it; the Pro app's reader is not this round's.
- **Nine console stores are still not emptied at the session's end** (round 1's §12). This
  round adds none.
- **A payment with no answer across the session's end leaves no doubt in the next session.** The
  next session reads the date again and holds nothing else. If the lost payment lands later
  still, a second attempt is refused by the server, and the dialog then says « Rien n’a été
  enregistré » (found while building, 2026-12-22). « Journal » shows the line.
- **A lift that succeeds while another salon's page is on top says nothing:** the store holds
  that other salon, and has no outcome to word. Payments are said wherever the admin is (§2.7).
- **Below the console's floor of 840 dp, at 200 % text,** « Aucune demande de mise en ligne »
  wraps between words in the one-column layout. From 840 dp up it is whole.
- **Not tried in a browser:** the browser's own back and forward buttons while a payment is out
  (the tests move the router), « Voir la page publique » opening its new tab (it uses
  `openExternalUrl`, as the request's page does for a photo), and a screen reader on Flutter Web
  (the focus and the live lines are proven in widget tests only).

**Production facts nobody could read for this spec:**

- the live value of `SUBSCRIPTION_ENFORCEMENT`;
- how many salons have no offer, and whether any is marked unpublished for non-payment (the
  owner's read of §9 step 4 answers both);
- whether a payment was ever recorded, and so whether any trial has absorbed one;
- whether every online salon has a slug of the shape the website serves;
- which console build is live: its bundle sits behind the console's sign-in.

## 13. As built: where the console half differs from the text above (2026-12-22)

The text above is what was signed off, and the build follows it. The points below are where the
code does something the text does not say, or says otherwise. Each was found by the builders or
by the three reviewers of the console change. None adds or changes a French sentence of §2.12.

- **§2.7, the page left while the payment is out.** The text says a refusal is told as « Paiement
  non enregistré pour {salon}. », whatever the reason. When an earlier payment from the same page
  is still in doubt, the bar says « Pas de réponse pour {salon} : le paiement a peut-être été
  enregistré. Vérifiez la date sur sa fiche. » instead: the earlier payment may be what moved the
  date, and step 7 forbids denying it.
- **§2.7, one payment at a time per salon.** A payment still out when the admin leaves the salon
  and opens it again keeps « Marquer payé » busy, and a second one sends nothing until the first
  has ended. Without it, a second payment refused because the first moved the date was told as
  « Rien n’a été enregistré ».
- **§2.7, a dialog left under another page** (the browser's « Suivant » to the request's page
  while the payment is out): the dialog closes whatever the outcome, and the outcome is said in
  the bar that names the salon. `FormDialog` closes its own route wherever it is, so this also
  holds for the refusal's, the e-mail lookup's and the version floor's dialogs.
- **§2.7, the 401 that ends the session.** A payment whose own refusal ends the session is kept
  as the « … n’a pas été enregistré. » notice for the next session: nothing else could say it. A
  connection that drops while the session ends is « no answer », never that refusal.
- **§2.7 step 8.** An answer whose bytes cannot be decoded, and anything that throws on the way,
  count as « no answer ». So does a 200 with no paid-until date the console can read; a 200 with
  a readable date and a status this build does not know is a recorded payment.
- **§2.5.** A salon that is online with no slug of the served shape shows « — », not « Aucune : le
  salon n’est pas en ligne. », which would be false for it.
- **§2.9.** The offer card's line for a paid salon that is offline shows as soon as the payment
  is recorded, with one exception: when the answer says the payment put the salon back online,
  the line waits for the salon's own re-read, because the status held is the one from before. A
  paid salon in a status that is neither suspended nor a draft gets the last line's first
  sentence.
- **§2.10.** A paid-until value that is not a date makes the offer unreadable: « Aucun paiement
  enregistré » would be false there. A `not_found` on the salon's own read drops the offer, the
  request and the owner with the salon. `no_offer` drops the offer held and any doubt.
- **§2.4.** A decision answered while another page is over the request's page moves nobody: the
  bar is shown, and the admin stays where they are. Before, the console pulled them to the queue.
- **§5.2.** `clear()` keeps, besides `latePayment`, the ids of the salons with a payment out:
  ids only, so that the bar stays busy in the next session. The store's `markPaid` takes no
  expected date: it sends the string it holds, which is the one the page and the dialog draw.
- **« Journal ».** « 3 mois » is written with a no-break space, as the console's other counts are.
- **Shared widgets.** `AppButton` takes a `focusNode`, and a busy button keeps its name for a
  screen reader (all three apps; nothing visible changes). `EmptyState` takes an
  `actionFocusNode`. `FormDialog.focusSubmit` gives the confirm button the focus back after a
  failure that is no field's: it lost it, which settles §2.7's first UNVERIFIED point.
  `AdminActionBar` takes a `note`, and spans the page on the salon's page.
- **The salon's page follows its address.** Going from one salon's address to another's in the
  same tab loads the second salon; before this round the page kept the first.
- **The client's page** also lost « Échec » for « Ouvrir un litige »: it is the same action and
  the same store as the salon's page (§2.12's last replacement).

