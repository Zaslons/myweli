# What the server tells a client about a deposit becomes true

| | |
|---|---|
| **Status** | **Built on 2026-12-23**, in the same pull request as this spec ([PR #1008](https://github.com/Zaslons/myweli/pull/1008)), after the owner's « Approve as recommended » on the five questions of §0 the same day. **Merged on 2026-12-23 at 19:24 UTC** (`0ff91275`, « Merge 1008 ») **and deployed at 20:08 UTC** (« Deploy it now », then « Yes, approve it »: revision `myweli-api-00077-p55`, image tag `0ff9127`). Seen after the deploy: the image served is the one built from the merge, it holds migration 0055 and the new texts where the previous image holds neither, and nothing failed. **Not seen:** that migration 0055 changed any stored notice (the server writes no log line for a migration; it serves only once every migration has run, and it serves), how many notices it changed, and any of the texts on a phone. §13 says where the build differs from the text below, §14 what is left open |
| **Owner** | the project owner: the answers of §0, the merge, the production deploy |
| **Last updated** | 2026-12-23 |
| **PRD ref / phase** | FR-NOTIF-001, FR-NOTIF-002 · V1 |
| **BACKLOG item** | decision 421, answered on 2026-12-23 (« Approve as recommended ») and recorded by [PR #1007](https://github.com/Zaslons/myweli/pull/1007): « fix both in their own small PR, with its own short spec ». B0.10: the client app's submission |
| **ROADMAP entry** | [2026-12-23-booking-notices-true-sentences.md](../roadmap/entries/2026-12-23-booking-notices-true-sentences.md) |
| **Skills checked** | myweli-backend-guardrails · myweli-dev-guardrails · myweli-verification-guardrails |
| **Related** | [messaging-notifications.md](messaging-notifications.md) (the templates) · [notification-center.md](notification-center.md) (« Actu ») · [consumer-app-truth.md](consumer-app-truth.md) §2.2 and [web-true-sentences.md](web-true-sentences.md) (the same repair, on the screens) · [client-book-then-deposit.md](client-book-then-deposit.md) (decision 416) · [app-store-forms-client.md](app-store-forms-client.md) §6 (the review notes) |
| **Read at** | `main` `c10966f6` |
| **Governs** | `backend/lib/src/messaging/messaging_models.dart` (`renderTemplate`) · `backend/lib/src/messaging/booking_notifier.dart` · `backend/lib/src/db/migrations.dart` (0055, `_noticesTrueSentences`) · `mobile/lib/core/utils/message_templates.dart` (the app's copy) · `docs/design/fixtures/booking-notices.json` (the table both suites read) · the guards of §8 and §13 |

**The marks.** **[O]** observed on 2026-12-23 in the code at `c10966f6`, at the place named. **[I]** inferred
from what was observed. **[U]** unverified: §11 says who can check it. Nothing here was seen on a phone.

---

## 0. Questions for the owner

**All five answered on 2026-12-23: « Approve as recommended ».** Each answer is the recommendation written
under its question. **Questions 1 to 5 are decisions 437 to 441**, in this order
([BACKLOG.md](../BACKLOG.md) §2). The numbers were given on 2026-12-24: decisions 417 to 436 had taken
the lines where these would have gone.

1. **What a client is told when the salon accepts.** *Recommended:* « Votre réservation chez {salon} le
   {date} à {heure} est confirmée. À bientôt ! », in every case. The words « Acompte reçu : … » go.
2. **What a client is told when the salon refuses.** *Recommended:* « {salon} ne peut pas honorer le
   créneau du {date}. » And only when the booking has a deposit **and** the client sent a proof, one more
   sentence: « Pour votre acompte, voyez directement avec le salon : MyWeli ne détient aucun acompte. »
   Its last two clauses are the sentence already approved for the booking's page.
3. **A third sentence of the same kind, found while reading.** When a client attaches a proof, the server
   tells them « Acompte reçu » and « Acompte de 7500 FCFA bien reçu pour votre rendez-vous chez {salon}.
   Merci ! ». Nobody has received or checked anything at that moment. *Recommended: repair it in the same
   PR.* Title « Justificatif envoyé », text « Votre justificatif d’acompte de {montant} est transmis à
   {salon}. Le salon confirmera après vérification. » The second sentence is the one the booking's page
   already shows in that state.
4. **Amounts: « 7 500 FCFA », as the app writes them, instead of « 7500 FCFA ».** *Recommended: yes, in
   the same PR.* After questions 1 to 3, one sentence still carries an amount (question 3).
5. **The notices already stored.** « Actu » keeps every notice until the account is deleted (§5). So a
   client who was told « Votre acompte sera remboursé. » can read it again next year. *Recommended:
   correct the stored notices at the deploy,* with one data change that touches the three sentences only,
   in clients' notices only, and nothing else. How many there are is not known from here (§11).

---

## 1. Goal & scope

**What:** three sentences the server sends to a client about a deposit say something MyWeli does not
know, or promise something MyWeli does not do. They become true.

**Why now:** the client app is about to go to Apple. Its reviewer books at a salon that asks for no
deposit, the salon accepts, and « Actu » then says « Acompte reçu : 0 FCFA ». Real clients of the one
public salon get the same today.

**In scope:** the three texts and one title; the same words in the app's copy; the amount's grouping; the
stored notices (question 5); the tests and guards of §8.

**Out of scope:**
- the salon's own notices: they already say « Justificatif d’acompte reçu »
  (`backend/lib/src/messaging/salon_notifier.dart:224`) [O];
- the reminders, the reschedule and the cancellation notices: none speaks of a deposit [O];
- « Remboursement de … effectué » (`messaging_models.dart:81-83`): no route sends it [O: a search of
  `backend/lib`, `backend/routes` and `backend/bin`]. §8 adds a guard so that it stays unsent;
- the length and the cost of an SMS: sending is switched off in production. The committed manifest sets
  `MESSAGING_PROVIDER` to `disabled` (`infra/gcp/service.yaml:132-133`) [O: the manifest; the running
  service was not read today];
- the WhatsApp templates: none is registered. When they are, they take these words.

---

## 2. What is sent today

A booking's event goes to `BookingNotifier.notify`, which writes one text and uses it three times
(`booking_notifier.dart:53-90`) [O]: as an SMS or WhatsApp message, as a push notification when the
person allows them, and as a line in « Actu », always. The store-review account receives the push and
the line like anyone else; only the SMS is held back for it (`:133-141`) [O].

| Event | Sent by | Title | Text (`messaging_models.dart`) |
|---|---|---|---|
| the salon accepts | `routes/appointments/[id]/accept.dart:26-33` | « Réservation confirmée » | « Votre réservation chez {salon} le {date} à {heure} est confirmée. **Acompte reçu : {montant}.** À bientôt ! » (`:57-60`) |
| the client attaches a proof | `routes/appointments/[id]/deposit.dart:48-53` | **« Acompte reçu »** | « **Acompte de {montant} bien reçu** pour votre rendez-vous chez {salon}. Merci ! » (`:61-63`) |
| the salon refuses | `routes/appointments/[id]/reject.dart:26-33` | « Réservation refusée » | « {salon} ne peut pas honorer le créneau du {date}. **Votre acompte sera remboursé.** » (`:72-74`) |

**Why each is false.**

- **The acceptance.** Accepting moves a booking from `pending` to `confirmed` and checks nothing about a
  deposit (`backend/lib/src/appointments/pro_appointment_service.dart:40-46`) [O]. A booking at a salon
  that asks for none stores `depositAmount: 0.0` (`booking_service.dart:292-294,310`), and the notifier
  prints the amount whenever it is not null (`booking_notifier.dart:173`) [O]. So the text reads
  « Acompte reçu : 0 FCFA » where no deposit exists, and « Acompte reçu : 7500 FCFA » where one is due and
  no proof was sent [I: the two cases follow from the three lines above; neither was produced on a
  device]. With a proof, it states a payment that only the salon can know of. The app's own code already
  says so: « A salon confirms a booking, not a payment »
  (`mobile/lib/core/utils/deposit_state.dart:39-42`) [O].
- **The proof.** A proof can be attached only while the booking is `pending`
  (`backend/lib/src/deposit_service.dart:63-64`) [O]. At that moment a screenshot was stored and the
  salon was told to look at it. Nobody received money through MyWeli, and nobody checked.
- **The refusal.** The terms say MyWeli « n’encaisse, ne détient et ne rembourse aucun fonds »
  (`web/app/cgu/page.tsx:56-69`) [O], and the server has no refund logic. The promise is also made when
  no deposit exists and when no proof was sent.

The same repair was made on the screens: the cancel sentence on 2026-11-02 for the site and later for
the app (B12.11, [consumer-app-truth.md](consumer-app-truth.md) §2.2), and the booking's deposit row
(decision 197). The notices were not part of either.

**The app's copy.** `mobile/lib/core/utils/message_templates.dart` holds the same texts, word for word
(`:10-13`, `:14-16`, `:25-27`) [O]. Only the sample messaging service uses it
(`mobile/lib/services/mock/mock_messaging_service.dart:62`) [O], so no store build shows them. The
sample notices of `mock_notification_service.dart:34` say « Acompte reçu » too.

---

## 3. After

| Event | Title | Text |
|---|---|---|
| the salon accepts | « Réservation confirmée » (unchanged) | « Votre réservation chez {salon} le {date} à {heure} est confirmée. À bientôt ! » |
| the client attaches a proof | « Justificatif envoyé » | « Votre justificatif d’acompte de {montant} est transmis à {salon}. Le salon confirmera après vérification. » |
| the salon refuses, no deposit or no proof | « Réservation refusée » (unchanged) | « {salon} ne peut pas honorer le créneau du {date}. » |
| the salon refuses, a deposit and a proof | « Réservation refusée » (unchanged) | « {salon} ne peut pas honorer le créneau du {date}. Pour votre acompte, voyez directement avec le salon : MyWeli ne détient aucun acompte. » |

**What makes each true.**

- The acceptance states the one thing the server did: the booking is confirmed.
- The proof: the screenshot is stored and the salon is told (`deposit.dart:48-62`). « Le salon confirmera
  après vérification. » is the booking page's sentence in that state (`deposit_state.dart:55-60`), and
  the booking is `pending` whenever this notice is sent.
- The refusal promises nothing. Its second sentence is `kDepositSeeTheSalon`
  (`deposit_state.dart:34-35`) with « Pour votre acompte, » in front: on the page the label « Acompte »
  says what the sentence is about, and a notice has no label.

**The rule for the refusal's second sentence:** `depositAmount` above zero and a stored proof
(`depositScreenshotUrl` not empty) on the booking the salon refused. The notifier decides and passes it
as one more parameter; `renderTemplate` stays a function of its parameters, with no read of its own.

**Amounts (question 4):** whole units, thousands grouped by a no-break space (U+00A0), then the unit:
« 7 500 FCFA ». The space is written in the source as an escape, never typed, and a test reads the
character's code. **Built with U+202F, the app's own character: §13.1.**

**The app's copy** takes the same four texts, and the sample notices the same titles.

**Not changed:** which events send a notice, to whom, on which channels, and the kind stored with each
line of « Actu » (the proof's line keeps the internal kind `depositReceived`, which the apps map to an
icon).

---

## 4. API & contract

None. A notice's `title` and `body` are plain strings in the contract, and its `type` list does not
change (`docs/api/openapi.yaml:7277-7296`) [O]; no field, status or code changes. A push still carries `template`, `appointmentId` and `route` as today.

## 5. Data model

No schema change.

**The stored notices (question 5).** The table `notifications` keeps `title` and `body` as written at
the time. Rows leave it only when an account is deleted or a salon is purged
(`backend/lib/src/db/postgres_notifications_repository.dart:95`,
`postgres_salon_purge_repository.dart:365`) [O]: there is no expiry.

If the answer is yes, one data-only migration, of the kind `migrations.dart` already holds (`:1389`).
**Built narrower than this table, and made to run a second time: §13.4.**

| Rows | Change |
|---|---|
| a body ending with « Votre acompte sera remboursé. » | that sentence is removed; the first sentence stays |
| a body holding « est confirmée. Acompte reçu : {montant}. » | « Acompte reçu : {montant}. » is removed |
| title « Acompte reçu » and a body starting with « Acompte de » | title « Justificatif envoyé »; body « Votre justificatif d’acompte a été transmis au salon. » |

- The third row's text is in the past and promises nothing: an old booking may since have been
  confirmed, refused or held.
- The salon's notices have another title and are not matched.
- Running it twice changes nothing the second time.
- It adds no sentence about « voir avec le salon » to an old refusal: whether a proof existed then is not
  in the notice.
- The log of SMS sent (`outbound_messages`) is not rewritten: it records what was sent.
- It cannot be undone by a second migration, since the removed words are not kept. The build says how the
  repository's migration rules treat that, before writing it.

## 6. Security & privacy

No new endpoint, no new data, no new recipient, no change of authorization; the threat model
(BACKEND.md §7) is unchanged. The texts carry what they carry today: the salon's name, a date, a time
and an amount. Nothing new is logged.

## 7. Performance

None: the same single text per event. The migration reads one table once, at the deploy.

## 8. Tests and guards

Each is watched red before the PR is opened, by breaking what it guards, on committed work.
**Where each was built, and what was added: §13.3.**

- **The texts, exactly** (`backend/test/messaging_test.dart`): each of the four rows of §3, as a whole
  string.
- **The acceptance never speaks of a deposit** (`backend/test/booking_notifier_test.dart`): with no
  deposit, with a deposit and no proof, with a deposit and a proof. Read on the line written to « Actu »
  and on the push.
- **The refusal:** the second sentence with a deposit and a proof; absent in the three other cases.
- **A denial that holds:** no text a route can send contains « remboursé » or « reçu ». The guard renders
  every template a route or the reminder job sends, with every parameter filled.
- **What must stay unsent:** a guard that reads the source and fails when a file other than the two
  messaging files names `MessageTemplate.refund`. Comments and progress messages are stripped first.
- **The two amount tests** (`booking_notifier_test.dart:132-175`) ride the acceptance text today. They
  move to the proof's text, which still carries an amount, and read « 5 000 FCFA » and « 5 000 EUR ».
- **The app's copy equals the server's:** a mobile test reads the server's file and compares the texts,
  so one cannot change without the other. `mobile/test/unit/messaging_test.dart:11-21` and the two
  mentions in `book_then_deposit_test.dart` follow the new words.
- **The migration,** if question 5 is yes: a row of each of the three shapes, a salon's notice that must
  not change, an unrelated notice that must not change, and a second run that changes nothing.

`dart format`, `dart analyze --fatal-infos --fatal-warnings`, the backend suite and the mobile suite,
one after the other.

## 9. Rollout

1. One PR: the server, the app's copy, the tests. Merged on the owner's word.
2. A production deploy, on the owner's word, then the environment's approval. The migration runs with it.
3. The app's copy ships with the next builds of the two apps. It changes nothing a person sees: only
   sample builds use it.
4. **The next backend migration, whatever it is for, repeats the three statements** (§13.4). A guard
   fails in that pull request until it does. A deploy that adds no migration does not repeat them.

**What the deploy can and cannot show.** The image and the revision are read as usual. The new texts are
not seen until a real salon accepts or refuses a real booking: nothing is staged in production for it.
The tests hold them until then. The first acceptance at the review salon, which is agreed with that
salon anyway, is where a person first reads one.

## 10. Definition of done

- [x] the four texts and the title of §3, in the server and in the app's copy, word for word
- [x] amounts grouped (question 4), with the app's character (§13.1)
- [x] the stored notices corrected by migration 0055 (question 5). It runs at the deploy, which is the
      owner's word; its second run waits for the next migration (§13.4)
- [x] every guard of §8 and §13 seen red, and the list in the commit message
- [x] analysis at zero, both suites green
- [x] one French roadmap entry; this spec's status and §0 updated with the answers
- [x] the review notes re-read: they do not quote a notice today [O], so nothing changes there

## 11. Unverified, and found while reading

- **How many stored notices carry one of the three sentences** [U]. It needs a count in production's
  database, which is the owner's to allow. The migration is correct for any number, zero included.
- **None of the three was seen on a phone** [U]. « Actu » cuts a text at two lines, so the end of a
  sentence may not show there; the push shows more.
- **Amounts in the SMS log and in old notices** keep « 7500 »: only new texts are grouped.
- **« Remboursement de … effectué »** stays in the code, unsent. Removing it is a larger change (it is
  part of the list the app and the server share) and is left for the day refunds are specified.
- **A notice stored by the previous revision while the deploy runs** keeps the old words until the
  next migration (§13.4). How long that window is in practice was not measured [U].
- **How U+202F reads beside the app's own amounts in « Actu »** was not seen on a phone [U].

## 12. Open questions

None: the five of §0 were answered on 2026-12-23.

## 13. Where the build differs from the text above

Found while building, by an independent review of the first commit, and by breaking each guard on
purpose.

1. **Thousands are set apart by U+202F, not U+00A0** (§3, question 4). The app writes « 7 500 » with
   the narrow no-break space (`mobile/lib/core/utils/formatters.dart:103-108`, pinned in
   `mobile/test/unit/formatters_test.dart`), and so does the site (`web/lib/format.ts:7`). What was
   approved is « as the app writes them »; U+00A0 was this spec's mistake. The space before the unit
   is a plain one, as in the app.
2. **A no-break space (U+00A0) stands before the colon** of « voyez directement avec le salon : MyWeli
   ne détient aucun acompte. » The sentence approved for the page has one
   (`deposit_state.dart:34-35`); §0 and §3 show a plain space.
3. **The tests are not in the files §8 names, and there are more of them.**
   - The texts, the acceptance, the refusal, the amounts and the denial are in
     `backend/test/booking_notices_test.dart`.
   - « The app's copy equals the server's » is held by one table,
     `docs/design/fixtures/booking-notices.json`, read by both suites
     (`mobile/test/unit/messaging_test.dart` on the app's side). It is the way the booking page's
     deposit wording is already held. A mobile test cannot run the server's Dart file, and a
     comparison of two source texts would fail on a line break.
   - The table says which texts are sent, and gives the title of each of those. A scan of the source
     ties « sent » to the code: the templates named outside the two messaging files are exactly the
     ones marked sent. It refuses a template picked at run time. It also counts the refund text
     inside the two files it skips, where a helper that sends it would be written.
   - The denial is made twice: on what `renderTemplate` returns, and on what the notifier really
     writes (the SMS, the push and the line of « Actu », titles included) for a booking with a
     deposit and a proof.
   - Only « yes » counts for the refusal's parameter (`depositProof`); the table has a row for
     another value.
4. **The stored notices (§5).**
   - Each statement is narrower than its row of the table. It also names the kind the notifier
     stored (`cancellation`, `bookingConfirmed`, `depositReceived`) and the fixed words around the
     salon's name. The kind is what keeps a note typed by an admin out. The test has one row for
     each condition of each statement.
   - **It has to run twice, and a guard makes it.** A migration runs when the new revision boots,
     while the previous one still serves. A notice stored by the old code in those seconds, or
     during a rollback, keeps the old words, and nothing runs 0055 again. The statements change
     nothing on a second run. So they are a list of their own (`_noticesTrueSentences`), and
     `backend/test/db/notices_true_sentences_again_test.dart` fails in the pull request that adds
     the next migration until that migration is followed by `NNNN_notices_true_sentences_again`
     with the same list. **Done on 2026-12-24:** the next migration was `0056` (B22.1,
     [phone-number-one-account.md](phone-number-one-account.md) §3.3), and
     `0057_notices_true_sentences_again` follows it with the same list. It runs at that server's
     deploy and changes only notices the old code stored after 0055 had passed.
   - How the repository's migration rules treat it: data only, no DDL, so
     `migration_reversibility_test.dart` has nothing to flag. It cannot be undone, and the list says
     so.
5. **The app's sample notice** is built with the app's text function and the app's amount formatter,
   and its title is read from the table.
6. **Found on the way, and left:** the rebook reminder, which no route sends, differs between the
   two copies. The app writes « 6 semaines » with a no-break space and « 1 semaine » in the
   singular; the server writes a plain space and « 1 semaines ». The table states the difference in
   the one row that has it (`appText`).
7. **`depositProof` is a flag carried with the text's parameters.** It is stored with them in the SMS
   log (`outbound_messages.params`), which no route serves. It is in neither the contract nor the
   push. The day the WhatsApp templates are registered, a refusal is two templates and this flag
   picks one.

## 14. Left open

- **A proof attached after the booking's time, or where no deposit is due** (BACKLOG B12.15, found by
  the review). **Closed on 2026-12-23: approved and built in [PR #1011](https://github.com/Zaslons/myweli/pull/1011),**
  per [deposit-proof-late-or-not-due.md](deposit-proof-late-or-not-due.md): the service refuses both. It holds in production
  from the server deploy that follows the merge. What stood when this was written: the server accepted a proof on any `pending` booking
  (`backend/lib/src/deposit_service.dart:63-65`): it looks neither at the time nor at the deposit
  due. The app offers the button only before the booking's time and only when a deposit is due
  (`deposit_state.dart:47-66`), so this needs a sheet left open or a direct call. The notice would
  then say « Le salon confirmera après vérification. » for a visit whose time has passed, or
  « … d’acompte de 0 FCFA ». The repair is in the service, which must refuse such a proof; that
  changes what the app shows, so it is not part of this PR.
- §11 still holds: how many stored notices there are is not known, and nothing was seen on a phone.
