# What the server tells a client about a deposit becomes true

| | |
|---|---|
| **Status** | **Approved by the owner on 2026-12-23**: « Approve as recommended », on the five questions of §0. Written the same day. It is not a word to merge or to deploy |
| **Owner** | the project owner: the answers of §0, the merge, the production deploy |
| **Last updated** | 2026-12-23 |
| **PRD ref / phase** | FR-NOTIF-001, FR-NOTIF-002 · V1 |
| **BACKLOG item** | decision 421, answered on 2026-12-23 (« Approve as recommended ») and recorded by [PR #1007](https://github.com/Zaslons/myweli/pull/1007): « fix both in their own small PR, with its own short spec ». B0.10: the client app's submission |
| **ROADMAP entry** | [2026-12-23-booking-notices-true-sentences-spec.md](../roadmap/entries/2026-12-23-booking-notices-true-sentences-spec.md) |
| **Skills checked** | myweli-backend-guardrails · myweli-dev-guardrails · myweli-verification-guardrails |
| **Related** | [messaging-notifications.md](messaging-notifications.md) (the templates) · [notification-center.md](notification-center.md) (« Actu ») · [consumer-app-truth.md](consumer-app-truth.md) §2.2 and [web-true-sentences.md](web-true-sentences.md) (the same repair, on the screens) · [client-book-then-deposit.md](client-book-then-deposit.md) (decision 416) · [app-store-forms-client.md](app-store-forms-client.md) §6 (the review notes) |
| **Read at** | `main` `c10966f6` |
| **Will govern** | `backend/lib/src/messaging/messaging_models.dart` (`renderTemplate`) · `backend/lib/src/messaging/booking_notifier.dart` · `mobile/lib/core/utils/message_templates.dart` (the app's copy) · the guards of §8 |

**The marks.** **[O]** observed on 2026-12-23 in the code at `c10966f6`, at the place named. **[I]** inferred
from what was observed. **[U]** unverified: §11 says who can check it. Nothing here was seen on a phone.

---

## 0. Questions for the owner

**All five answered on 2026-12-23: « Approve as recommended ».** Each answer is the recommendation written
under its question. Their decision numbers are given by the next records PR, once
[PR #1007](https://github.com/Zaslons/myweli/pull/1007) has merged: that PR holds decisions 417 to 421
on the lines where these would go.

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
character's code.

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

If the answer is yes, one data-only migration, of the kind `migrations.dart` already holds (`:1389`):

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

**What the deploy can and cannot show.** The image and the revision are read as usual. The new texts are
not seen until a real salon accepts or refuses a real booking: nothing is staged in production for it.
The tests hold them until then. The first acceptance at the review salon, which is agreed with that
salon anyway, is where a person first reads one.

## 10. Definition of done

- [ ] the four texts and the title of §3, in the server and in the app's copy, word for word
- [ ] amounts grouped (question 4)
- [ ] the stored notices corrected, or left by decision (question 5)
- [ ] every guard of §8 seen red, and the list in the commit message
- [ ] analysis at zero, both suites green
- [ ] one French roadmap entry; this spec's status and §0 updated with the answers
- [ ] the review notes re-read: they do not quote a notice today [O], so nothing changes there

## 11. Unverified, and found while reading

- **How many stored notices carry one of the three sentences** [U]. It needs a count in production's
  database, which is the owner's to allow. The migration is correct for any number, zero included.
- **None of the three was seen on a phone** [U]. « Actu » cuts a text at two lines, so the end of a
  sentence may not show there; the push shows more.
- **Amounts in the SMS log and in old notices** keep « 7500 »: only new texts are grouped.
- **« Remboursement de … effectué »** stays in the code, unsent. Removing it is a larger change (it is
  part of the list the app and the server share) and is left for the day refunds are specified.

## 12. Open questions

None: the five of §0 were answered on 2026-12-23.
