# The client app's review account (decision 301)

| | |
|---|---|
| **Status** | **Approved 2026-12-03** (§11, decisions 322–327: « Approve as recommended »). Written the same day on the owner's « Yes, write the spec », then read against the code by an independent reviewer told to refute it, and redesigned (§14). **Built 2026-12-03** (§15), on the owner's « Merge all, then build ». **In production since 2026-12-04** (§16), each step on the owner's word: the secret, the merge (#970), the server's deploy. Left: the owner's own pass in the next client build (§9.1 step 6) |
| **Owner** | the project owner: the answers, the build's go, the merge, the secret, the deploy and the console entries, each on the owner's word |
| **Last updated** | 2026-12-22 (B20.3: two refusals on the admin's side, and the closing ban made from the terminal, §5.4, §6) |
| **PRD ref / phase** | store submission of the client app (B3) · V1 |
| **ROADMAP entry** | [2026-12-03-client-review-account-spec.md](../roadmap/entries/2026-12-03-client-review-account-spec.md) |
| **Related** | [consumer-store-packet.md](consumer-store-packet.md) (§4.6, §5.3, §12 Q5 and Q6: where decisions 301 and 302 come from) · [backend-demo-review-account.md](backend-demo-review-account.md) (MyWeli Pro's account, threat T69) · [demo-account-deletion-lock.md](demo-account-deletion-lock.md) · [client-phone-for-salon.md](client-phone-for-salon.md) (decision 297) · [account-email-change.md](account-email-change.md) |
| **Skills checked** | myweli-backend-guardrails · myweli-dev-guardrails · myweli-verification-guardrails |

---

## 0. In one paragraph

Apple and Google test an app by signing in to it. MyWeli's client app signs people in with Google, Apple or a code sent by
e-mail, and none of the three can be handed to a tester. This adds one address, `revue.client@myweli.test`, that signs in
with a code that never changes. Behind it is an ordinary client account, **minus two things**: it cannot change its e-mail
address, and it cannot publish a review. It can be deleted for real, and the next sign-in makes it again. Salons see its
bookings under the name « Test MyWeli », and a booking nobody cancelled is cancelled a few hours later.

## 1. Goal & scope

### 1.1 Why

- **Google's rule:** sign-in details « must be accessible at all times, reusable, and valid regardless of user location », and
  an app that normally uses a one-time password must give « reusable login credentials that can bypass these requirements »
  ([Play Console Help](https://support.google.com/googleplay/android-developer/answer/15748846), read 2026-12-03).
- **Apple's rule:** « if your app includes account-based features, provide either an active demo account or fully-featured
  demo mode » ([App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/)). Credentials that expire or
  change before the review starts can have the submission rejected
  ([App Review help](https://developer.apple.com/help/app-review/before-submitting-for-review/complete-review/)). Both read
  2026-12-03.
- **Decision 301** chose this account over « reviewers use their own Apple or Google account », which nobody could promise for
  Play.

### 1.2 In scope

- The server: the fixed code for one client address, the two refusals, the profile put back at each sign-in, what a salon
  reads, and the forgotten bookings cancelled (§11 Q3).
- One sentence in the client app and one on the website, for the two refusals.
- The texts that go into both stores (§9.3). The packets of B3 paste them.

### 1.3 Out of scope, with reasons

- **A salon for the reviewer.** Decision 302: a real public salon, and the owner warns it.
- **A special mode in the app.** Nothing about this account is in the binary, except the sentence.
- **MyWeli Pro's account.** Its code, its salon and its weekly reset do not change.
- **A private or fake salon** shown only to this account: refused by decision 302.

## 2. How it differs from MyWeli Pro's account

Pro's account is safe because of the room it opens: one salon that is never public (T69). **The client has no such room.** A
client books real salons. So the two accounts cannot be the same design:

| | MyWeli Pro's (`revue@myweli.test`) | The client's |
|---|---|---|
| What it can reach | one draft salon, its own | every public salon |
| Why that is acceptable | five powers removed, a weekly reset | **anyone can open a client account with an e-mail address.** This one has the same limits, two powers fewer, and a name that says what it is |
| If it is deleted | gone until it is rebuilt by hand, so it cannot delete itself | the next sign-in creates it again, so it can |
| What must be prepared | a salon, photos, an agenda, a snapshot | nothing |

That last line is what keeps this small. The server makes the account at the sign-in, so there is nothing to register, to
curate or to restore.

## 3. What the reviewer does

1. Accueil → the person icon → « Se connecter ».
2. `revue.client@myweli.test` in « Votre e-mail », then « Continuer avec e-mail ». The app says the code is sent, as for
   anyone. Nothing is sent.
3. The fixed code in « Code à 6 chiffres », then « Se connecter ».
4. Signed in. **The phone step does not show:** the account has its number already (§5.3).

| Then | What happens |
|---|---|
| Browse, search, the map, favourites, notifications, « Mes données » | as for anyone |
| « Modifier le profil »: name, number, photo | works. The next sign-in puts them back |
| Book at a salon | works. The salon receives a real request from « Test MyWeli » |
| Cancel or move the booking | works. The salon is told, as for anyone |
| « Signaler » a review | works. It reaches MyWeli's moderation queue |
| « Modifier », on « Adresse e-mail » | refused: « Compte de démonstration — cette action est désactivée. » |
| « Donner mon avis », once a salon has marked the visit « Terminé » | refused, with the same sentence |
| « Supprimer mon compte » | **works.** With a booking still to come, the app asks to cancel it first, as for anyone. The next sign-in with the same code opens a new account |
| Sign out, sign in again | works |
| Two reviewers at once | works, on one shared account: each sees the other's bookings, and one who deletes it signs the other out. They sign in again |
| Come back the next day | the booking shows « Annulé » (§5.6). Booking again works |

**States.** Nothing new: every screen is the one a client already has. The refusals are the two new answers, and both are
worded.

**Without a network, or with a wrong code:** what anyone sees.

## 4. API & contract

No new endpoint and no new shape.

| Route | For this account |
|---|---|
| `POST /auth/email/otp/request` | 202 as always, and nothing behind it: no code is made, no e-mail sent. The limits by network address apply, as to anyone |
| `POST /auth/email/otp/verify` | the fixed code signs in, and **only** that code: this address never takes the ordinary path. Another code, or no code set on the server: the ordinary « Code incorrect. » |
| `POST /me/email/otp/request`, `POST /me/email/otp/verify` | 403 `demo_account_locked` |
| `POST /appointments/{id}/review` | 403 `demo_account_locked` |
| `POST /internal/cron/reminders` | its answer gains `demoClientBookingsCancelled`, a count |

`docs/api/openapi.yaml` gains the 403 on the three routes, and the website's types are regenerated. Each of the three routes
gets its own line for the code: one answers 500 today to a refusal it does not know, the two others 400.

**An older app** shows its generic failure sentence for the new 403. No client app is in the stores yet, so nobody has one.

## 5. Design

### 5.1 One address, one identifier, one code

- **The address is a constant:** `kDemoClientEmail = 'revue.client@myweli.test'`, beside Pro's in
  `backend/lib/src/auth/demo_seam.dart`. `.test` is reserved (RFC 2606): the address can receive no mail and belongs to nobody,
  and no setting can widen it to a real person's.
- **The account's identifier is a constant too:** `kDemoClientId`. Deleted and made again, it is the same account for every
  rule of the server. This matters twice:
  - the limits count by identifier (`bookingBucket`, `signBucket`). With a new one at each sign-in, deleting the account would
    give ten bookings back each time;
  - the refusals and the cancelling recognise it without reading the account.
- **The code is a secret:** `DEMO_CLIENT_CODE`, six digits, in Secret Manager, pinned in `infra/gcp/service.yaml` like Pro's.
  Absent or of another shape, nobody signs in to this address.
- **Two codes, not one** (§11 Q6). A client account acts on real salons. If it is abused it must be closable without closing
  Pro's, whose review may be running.
- The boot line that says a review sign-in is active in production names each one that is.
- **Not mounted on staging**, which does not exist (`infra/gcp/staging.state`: `absent`).

### 5.2 Signing in

A small service, `DemoClientService` (`backend/lib/src/demo/`), that the verify route calls for this address and no other:

1. the code is compared with the secret, in constant time;
2. the account is put back, or made (§5.3), and its session issued, **in one transaction** (`AuthRepository.loginReserved`).
   Session, refresh and sign-out are then the ordinary ones.

No e-mail code is ever made for this address, so **typing wrong codes locks nobody out,** and nobody can spend an allowance it
does not have. Whoever else holds the address, proven or not, loses it at that moment and keeps their account.

### 5.3 The account, as each sign-in puts it back

The same statement, on both twins, writes the whole row: the constant identifier and address, proven; the name; the
number, not verified; no photo. It creates the row when it is absent and writes it back when it is there. **It never touches
`status`:** a banned account stays banned.

- **Name: « Test MyWeli »** (§11 Q2).
- **Number: `+12025550123`.** The North American plan keeps 555-0100 to 555-0199 for fiction: they are « fictitious,
  non-working numbers » ([NANPA](https://nanpa.com/numbering/555-line-numbers), read 2026-12-03). Since decision 297 a salon can
  press « Appeler », and it must ring at nobody's. Any other invented number may be a real person's. The app's phone step does
  not show either, so nobody is asked to invent one.
- **No photo.** The previous one's file is erased, as when anyone replaces theirs (`eraseReplacedAvatar`).

So each reviewer starts clean, whatever the one before typed, and **no weekly reset is needed**.

**What a salon reads does not depend on the profile.** A salon's client card copies the name once, at the first booking, and
keeps it: a reviewer who renamed the account first would have named every later test at that salon. So for this identifier
`ClientsService` writes « Test MyWeli » on the card (`recordBooking`) and gives the fictional number on the booking
(`contactOf`), whatever the account says at that moment.

*Left as it is:* the favourites and the notifications of the previous reviewer. They are no one's data.

### 5.4 The two refusals

Each is in its service, so no route can go around it, and each is decided by the constant identifier.

- **Changing the address** (`EmailChangeService.request` and `.verify`). The account would stop being the one in the notes,
  and whoever did it would own it. The existing rule already asks for a code sent to the current address, which nobody can
  receive; but a six-digit code with a few attempts an hour is not a lock for a public account. It also stops a public
  account from sending codes to addresses of its choosing.
- **Publishing a review** (`ReviewsService.submitForAppointment`). Reviews come only from a real visit. This account's
  bookings are tests, and a salon that marks one « Terminé » would open the form. One false review on a real salon's page is
  the worst this account could do, and the only public trace it could leave. The refusal comes before any photo is moved.

Everything else stays open on purpose: a reviewer must see the app work.

**Since B20.3 (2026-12-22) an admin is refused two things over this account too**
([admin-clients-page-erase.md](admin-clients-page-erase.md) §3.5, §3.7; both in `AdminUserService`, 403
`demo_account_locked`). They change nothing for a reviewer, so the stores' notes stay as they are.

- **Banning it, while its sign-in is open** (`DEMO_CLIENT_CODE` set). A sign-in never touches `status` (§5.3), so one
  mistaken « Bannir » would have locked every reviewer out. With the code removed the ban goes through: it is the second
  step of the closing (§6). « Réactiver » is never refused.
- **Erasing it**, whatever the variable says. Closing it needs no erase, and « Supprimer mon compte » still works.

### 5.5 Deleting it

`DELETE /me` runs unchanged. The account, its sessions, its photo and its devices go, its bookings lose their person, and the
next fixed-code sign-in makes it again, with an empty « Rendez-vous ». For anyone else a deletion leaves the old identifier on
the stripped bookings, where it means nothing any more; this one comes back, so its bookings take the tombstone
(`deletedUserId`). Apple asks that deletion exist in the app (guideline 5.1.1(v)), and here the reviewer can
test it to the end. Pro's account had to refuse it ([demo-account-deletion-lock.md](demo-account-deletion-lock.md)).

### 5.6 The bookings left behind

The notes ask the reviewer to cancel. Many will not. What stays is a real request at a real salon, for somebody who will never
come; and the next reviewer finds it in « Rendez-vous », where it also blocks the test of the deletion.

**The rule:** between 7:00 and 21:00 in Abidjan, a booking of this account that is « En attente » or « Confirmé », still to come,
and **made more than 3 hours ago**, is cancelled, and the salon is told as when any client cancels (§11 Q3).

- **It rides the reminders task** (`runRemindersCron`), which already runs every 15 minutes, as a step of its own, with the
  shape of the admin's summaries there: best effort, after the reminders. A failure is one line
  (`cron_reminders step=demo_client_bookings outcome=failed`) and a 0 in the answer. It never costs a reminder, and the next run
  does it.
- **Not the nightly task,** where the first draft had it: that one runs at 3:30, when the salon's phone should stay silent, and
  a booking made in the afternoon for the next morning would have been too young that night and already past the next.
- **The service cancels and tells the salon itself,** waiting for both (`AppointmentLifecycleService.cancel`, then
  `SalonNotifier`). Today the notice is sent by the route of the client's own « Annuler », not by the service. The client's side
  is not told: there is nobody to tell.
- **Twenty at a time,** because each one waits for its notices and the task has three minutes; the next run takes the rest. One that
  cannot be cancelled is one line and keeps none of the others.
- **It runs whether or not the code is set.** If the account is closed for abuse, its bookings must still go.
- It reads only the bookings made by this identifier, never those matched by a phone number.
- Bookings whose time has passed are left: the salon closes them as it wants.

**What it does not catch:** a booking made for less than 3 hours later. The salon sees « Test MyWeli » on it.

### 5.7 Messages to the number

WhatsApp and SMS are off in production. The day they are on, each booking would send messages to the fictional number, paid for
and lost. `BookingNotifier` finds no recipient for this identifier, from this build on, so that nobody has to remember it then.

### 5.8 Layering

`routes → services → repositories`, no migration. One repository method is new (§5.3), on both twins with one contract test
(decision 223).

| File | What |
|---|---|
| `backend/lib/src/auth/demo_seam.dart` | the address, the identifier, the name, the number, `isDemoClient`, `DemoClientSeam` (the code) |
| `backend/lib/src/demo/demo_client_service.dart` | new: the sign-in, and the cancelling |
| `backend/lib/src/auth/auth_repository.dart` and its Postgres twin | `loginReserved`: the account put back and its session, in one transaction |
| `backend/lib/src/privacy/user_erasure_service.dart`, the appointment repositories | a deletion moves its old bookings to the tombstone |
| `backend/routes/auth/email/otp/request.dart`, `verify.dart` | the branch for this address |
| `backend/lib/src/auth/email_change_service.dart`, `backend/lib/src/reviews_service.dart` | the refusals; their three routes answer 403 |
| `backend/lib/src/clients/clients_service.dart`, `backend/lib/src/messaging/booking_notifier.dart` | what a salon reads; no message to the number |
| `backend/lib/src/messaging/reminders_cron.dart`, `dependencies.dart`, `routes/_middleware.dart` | the step, the wiring, the boot line |
| `infra/gcp/service.yaml`, `backend/.env.example` | the secret, pinned |
| `mobile/lib/services/api/api_auth_service.dart`, `api_review_service.dart` | `demo_account_locked` → the sentence Pro already says |
| `web/components/account/ReviewForm.tsx`, `web/lib/demo-account.ts` | the same sentence, shared with the Pro pages. The website has no address change |

## 6. Security

**The credential is public by design:** it is read by people at Apple and Google, and it works on myweli.com too. So the
question is not how to protect it but what it opens.

**New threat row, T90:** *the client review account* (S/T/D).

| What a holder can do | Why it is acceptable |
|---|---|
| Be someone else | impossible: `.test` is nobody's, and the code opens that one address only |
| Reach other people's data | the account sees its own bookings. Its holders see each other's test bookings, which is accepted |
| Take the account for good | refused (§5.4). There is no password to change, and no Google or Apple account can carry this address |
| Book real salons, again and again | under the limit of any account (10 an hour, `LIMIT_BOOKING`), which a deletion does not reset (§5.1), signed « Test MyWeli », and cancelled after 3 hours (§5.6). Each booking and each cancellation tells a salon, as for anyone |
| Put false reviews on a salon | refused (§5.4) |
| Send mail to strangers | refused with the address change. Salons receive the ordinary notices of a booking |
| Upload images | the limits of any account (10 an hour for a photo, 10 for a deposit's capture). A photo is erased at the next sign-in; a capture stays on its booking, seen by that salon |
| Flood the moderation queue | one report per review and per account, as today |
| Get in the reviewer's way | a holder can delete the account, which signs the reviewer out, or use up the ten bookings of the hour. The reviewer signs in again, or waits. A public credential cannot rule it out; the answer is to close the account and mint a new code |

**Closing it** takes two steps, in this order: remove the code from the manifest and deploy, then ban the account. The first
stops new sign-ins; a session already open would last up to 90 days without use. The second ends the sessions. The other way
round, a holder still signed in could delete the banned account and come back with the code.

*Changed by B20.3 (2026-12-22):* **the ban is one call from the owner's terminal**, no longer « Bannir » in the console, which
keeps that button disabled on this account in every case. After the sign-in of [DEPLOYMENT.md](../DEPLOYMENT.md) §10.2 step 2,
which defines `API` and `adm`:

```zsh
adm -X POST "$API/admin/users/user_revue_client/ban" -H 'content-type: application/json' \
  --data '{"reason":"Compte de revue fermé"}' | jq '{status, error}'
```

`"status": "banned"` → closed. `"error": "demo_account_locked"` → the code is still set on the server that answers: the first
step is not done. Opening it again later: « Réactiver » in the console, then a new code.

**It must not be closed between reviews,** and nobody should ban it by habit. Google asks for details that always work, and
re-reviews apps on its own calendar. The advice of the Pro spec (§9 step 5, « MAY be unset between review cycles ») does not hold
for Play.

**Left over, accepted:**
- a phone that signed in and never signed out still receives this account's notifications, until it signs out or the system
  drops its token;
- the salon's figures count the booking if the salon marks it « Terminé ».

**Privacy.** The account is no person, and the policy needs no word. The number given to salons is nobody's.

**Logs.** Never the code. The address is a constant, and may appear.

## 7. Performance

One string comparison per e-mail code request or check, and one per review, address change, first booking at a salon and number
read. The step of the reminders task: one read by index every 15 minutes in the day, almost always empty.

## 8. Tests

Each guard is watched red on the committed code.

- **The seam** (`demo_seam_test.dart`, extended): absent when unset or not six digits; one address, exactly, whatever its case;
  **Pro's code does not open the client's address, nor the client's code Pro's.**
- **The routes:** twenty requests in a row send nothing, spend no e-mail budget and make no code; the fixed code signs in; another is « Code incorrect. »; five wrong ones, then the right one, signs in; with the code unset,
  nothing opens the address, not even a code the repository made; **a real address with this code is refused as today.**
- **The account** (contract, both twins): made when absent; put back when its name, number or photo changed; the photo is a real
  null; `status` untouched, so a banned one answers « Compte suspendu. »; the old photo's file erased, another account's kept.
- **The refusals:** through their routes, with nothing written, no code sent, no photo moved; an ordinary account's control beside each.
- **Two at once:** forty deletions, each racing two sign-ins, on both twins: every sign-in is the same account, and no other holds
  the address.
- **What a salon reads:** renamed and renumbered before the first booking, the card and the booking still say « Test MyWeli » and
  the fictional number; another client's are their own.
- **The deletion:** with a booking to come, 409; without, 204, the session dead, and the next sign-in makes the account again, with no
  booking in it.
  **The booking limit is still spent after it.** On both twins.
- **The cancelling:** made 3 h 01 ago, cancelled and the salon told once; 2 h 59, kept; at 6:59 and 21:01, nothing; already past,
  kept; another client's, and a walk-in with the same number, never touched; done with the code unset; a failure says so and the
  reminders are sent all the same.
- **No message** to the number when a channel is on.
- **The list of locks.** `demo_locks_inventory_test.dart` pins Pro's five. It sees only the record `error: 'demo_account_locked'`,
  one site per file, and Pro's constant. The client's refusals go through two helpers of the same service, so the test is
  extended with a list of its own: each method, its route, and every file that reads the client's constants.
- **The apps:** the sentence on both screens of the client app and on the website's form, each red without its line.
- **The manifest:** the secret is pinned (`98-verify-secret-pins.sh` and `service_files_test.dart` read it already).

## 9. Rollout

### 9.1 The order

1. The owner's answers (§11, given 2026-12-03); this spec merged.
2. **One PR:** the server, the sentence in the app and on the website, the contract, T90, BACKEND.md.
3. **The secret, before the merge,** on the owner's word: `DEMO_CLIENT_CODE` made from six random digits, piped into Secret
   Manager without being shown, and readable by the server's service account. The manifest pins its version 1: without it the
   deploy fails, and from the merge on the daily check of the pins is red.
4. Merge, then the server's deploy, on the owner's word and approval. No migration. The merge redeploys myweli.com first, which is
   harmless: it only learns a sentence. Rolling back is the previous revision, **with the account banned**: that revision has
   neither the two refusals nor the cancelling for a session still open.
5. **Reads after the deploy,** with the code piped and never shown: no account has this address beforehand; the sign-in
   answers 200 with the name and the number; the address change answers 403; a wrong code is refused; Pro's sign-in is
   unchanged; `demoClientBookingsCancelled` is in the reminders task's answer.
6. **The owner, in the app,** when the next client build exists: the reviewer's path of §3 to the end, a booking at a salon
   that agreed, its cancellation, then the deletion and a second sign-in.

### 9.2 What it unblocks

B3's two packets (`consumer-store-packet.md` §6) can then be written with real steps, and the submission of the client app
has its « Sign-in required ». It does not wait for the public salons of decision 164. The notes do: they must name one.

### 9.3 The texts for the stores

*2026-12-04: the texts to paste are in the two packets, [app-store-forms-client.md](app-store-forms-client.md) §6 and
[play-store-forms.md](play-store-forms.md) §8.2. They start from these and correct them: the booking shows « En attente », and a
forgotten one is gone by the next morning in Abidjan, not « after a few hours ».*

**App Store:** « Sign-in required » checked; user name `revue.client@myweli.test`; password: the code, read by the owner from
Secret Manager and typed by them, never in the repository or the chat. In the notes of B3 §4.6, these paragraphs replace the
bracketed ones:

```
SIGN-IN (to book, keep favourites, see bookings)
Tap the person icon at the top right of « Accueil », then « Se connecter ». Enter the user name above under « Votre e-mail », tap « Continuer avec e-mail », enter the password above in « Code à 6 chiffres », tap « Se connecter ». The code is fixed and reusable; no e-mail is sent. This account cannot change its e-mail address or publish a review: the app answers « Compte de démonstration — cette action est désactivée. » Everything else works. « Continuer avec Apple » and « Continuer avec Google » open an ordinary account; the app then asks for a phone number, which the booked salon uses to reach the client. No SMS is sent.

BOOKING
Please book at [the salon of decision 302], which knows about the review. The request stays « en attente de confirmation du salon » until the salon accepts it in its own app. Please cancel it afterwards: « Rendez-vous », the booking, « Annuler le rendez-vous ». A test booking left there is cancelled automatically after a few hours.

ACCOUNT DELETION
Profil (the person icon) > « Supprimer mon compte », then type SUPPRIMER. A future booking must be cancelled first. The review account can be deleted for real: signing in again with the same details opens a new one. Also at https://myweli.com/suppression-compte.
```

**Google Play,** sign-in details (≤ 500 characters; user name and password have their own fields). *2026-12-27: the text to paste is
[play-store-forms.md](play-store-forms.md) §8.2; it says that the salons are real. Below, the first draft:*

```
Browsing needs no account. To sign in: person icon at the top right of « Accueil » > « Se connecter ». Enter the user name under « Votre e-mail », tap « Continuer avec e-mail », enter the password in « Code à 6 chiffres », tap « Se connecter ». The code is fixed and reusable; no e-mail is sent. A booking stays « en attente de confirmation du salon » until the salon accepts it. Please cancel it afterwards.
```

The packets' tests hold their labels to the app's code and weigh them (B3 §9), so a renamed button turns them red.

## 10. Definition of done

- [x] The owner's answers, recorded as decisions 322 to 327; this spec → Approved (2026-12-03).
- [ ] The PR: format and analyze 0, the full backend, app and website suites, each guard watched red, an independent review.
- [ ] Contract, T90, BACKEND.md and `.env.example` in the same PR; the Pro spec's « MAY be unset » corrected.
- [ ] The secret, the merge and the deploy, each on the owner's word; §9.1's reads done and dated here.
- [ ] B3's §4.6 and §5.3 point here; BACKLOG B0.10; the roadmap entries.
- [ ] Feature branch and PR; CI green; no attribution line.

## 11. Questions for the owner (each with a recommendation)

**Answered 2026-12-03: « Approve as recommended »** — decisions 322 (Q1, (a)), 323 (Q2, (a)), 324 (Q3, (a)), 325 (Q4, (a)), 326 (Q5, (a)), 327
(Q6, (a)).

1. **Can the review account be deleted?**
   - **(a)** Yes, for real. The next sign-in makes it again. The reviewer can test what Apple requires, to the end.
   - **(b)** No: refused, like Pro's.

   *Recommended: (a).* Pro's had to refuse because nothing could bring its salon back. Here there is nothing to bring back.
2. **What does a salon see when a reviewer books?**
   - **(a)** « Test MyWeli », and a number kept for fiction that rings nowhere.
   - **(b)** « Test MyWeli », and a number of yours, so that a salon can ask you. Everyone who has the code can then read it.

   *Recommended: (a).* You warn the salon yourself (decision 302), and your number stays yours.
3. **The bookings a reviewer forgets to cancel?**
   - **(a)** Cancelled by the server 3 hours after they were made, between 7:00 and 21:00 only. The salon is told « Le client a
     annulé le rendez-vous ».
   - **(b)** Left: the notes ask the reviewer to cancel, and a salon can refuse.

   *Recommended: (a).* It gives the slot back to a real salon, never at night, and it lets the next reviewer delete the account.
4. **Where can it book?**
   - **(a)** At any public salon. The notes name the one you warned. A reviewer who picks another sends « Test MyWeli » to a salon
     that does not expect it, and the request goes after 3 hours.
   - **(b)** Only at the one you warned; elsewhere the app refuses. No other salon is ever disturbed, but a reviewer who skips the
     notes meets an app that refuses to book, and can reject it for that.

   *Recommended: (a).* A refused booking is the likeliest reason to fail a review. You can tell the other salons when they join.
5. **Reviews from this account?**
   - **(a)** Refused, with the sentence.
   - **(b)** Allowed, and you hide them from the console.

   *Recommended: (a).* A false review on a real salon's page is public as soon as it is sent.
6. **The code?**
   - **(a)** Its own, apart from Pro's. One secret more; each account can be closed alone.
   - **(b)** The same as Pro's. Nothing to create, and closing one closes both.

   *Recommended: (a).*

## 12. Found while writing, outside this spec

- **The Pro spec says its code may be unset between reviews** (§9 step 5). Google asks that the details always work. The
  correction is in this build's PR; nothing to do in production, where the code is set.
- **Production shows one public salon today: « test », in Adjamé** (read 2026-12-03 on `api.myweli.com/providers`). A reviewer
  would book there. It is the open question of decisions 161 and 164, not this spec's.
- **A banned person can come back with the same address.** « Bannir » ends the sessions, but a token already given works for up
  to 15 minutes, and `DELETE /me` does not look at the ban (`principal.dart`, `UserErasureService.eraseUser`). Someone quick
  enough deletes the banned account and signs up again. It concerns every client. Not urgent: signing up is open, so they can
  already come back with another address, and refusing a deletion touches the right to be erased. No fix is proposed here.
  *Read in the code, not run.*

## 13. Not verified

| Item | How it would be checked |
|---|---|
| That Play's reviewers accept a code in the password field | the first review. Pro's form has the same shape, and Google approved its closed test on 2026-11-20 |
| What a call to `+12025550123` from Côte d'Ivoire sounds like | a call from a phone there. NANPA says these numbers do not work |
| That no production account has this address today | a read-only count before the deploy (§9.1 step 5) |

## 14. Independent review (2026-12-03)

Read once against the code by a reviewer told to refute it. Two blockers, seven points to fix, five small ones; each was checked
in the code and is folded in above.

| Found | Now |
|---|---|
| **Blocker.** The nightly rule (« made over 24 h ago, still to come ») missed the likeliest booking: one made in the afternoon for the next morning | cancelled after 3 hours, every 15 minutes, in the day (§5.6) |
| **Blocker.** « Strictly less than a new account » was false: deleting it gave a new identifier, and ten more bookings each time | one constant identifier (§5.1) |
| Any account could spend the review address's resend allowance by naming it as its own new address, and lock the reviewer out | refused as a target; then, with the build, no allowance left to spend (§15.1) |
| « Unset the code » ended no session, and a ban could be undone by a deletion | closing is two steps, in order; a rollback bans too (§6, §9.1) |
| A reviewer's typed name stayed for good on the salon's client card | the salon's side does not read the profile (§5.3) |
| The service that cancels tells nobody, and the night task would have rung the salon at 3:30 | the new service tells the salon itself, in the day (§5.6) |
| « No photo » could not be written: the profile write keeps a null and stores an empty text | one statement writes the whole row (§5.3) |
| The inventory test would not have seen the client's refusals | extended, with its own list (§8) |
| Two questions were missing: where the account can book, and at what hour a salon may be told | §11 Q3 and Q4 |

## 15. As built (2026-12-03)

On the owner's « Merge all, then build » (the spec merged as #968, `3dd94d15`). Branch `feat/client-review-account`, PR #970, merged 2026-12-04 (`3b46f17b`). The design above is the one built; §5 was corrected
where the build changed it.

### 15.1 What a second review changed

The code was read by an independent reviewer told to refute it. One blocker, one point to fix, five small ones, all fixed:

| Found | Now |
|---|---|
| **Blocker.** The sign-in was four steps (put the account back, erase the photo, make a code, redeem it). A deletion between two of them left **another** account holding the address for good: every later sign-in failed. Reproduced on a real Postgres, about 45 times in 200 | one transaction, and no e-mail code at all. Whoever else holds the address loses it |
| After a deletion, « Rendez-vous » showed the previous reviewer's bookings: the identifier was the same | they take the tombstone (§5.5) |
| At 7:00, a night of test bookings would have been cancelled in one go, each waiting for its notices | twenty at a time |
| One booking that fails kept the rest | it no longer does |
| The evening bound, the variable each code is read from, and two people at once had no test | they do |
| The secret has to exist before the **merge**, not only before the deploy: the daily check reads the manifest | §9.1 |

With no code made for the address, two things of the first design had no reason left and are gone: giving the resend allowance
back, and refusing the address to everyone else.

### 15.2 Checked

- **62 behaviours removed one at a time,** each caught by a test, from committed code, in a copy: the code, the account on both
  stores, the refusals, what a salon reads, the cancelling, the two apps' words, the website's. Two passed unseen at first: one was a
  line that did nothing and is gone, the other got its test.
- **The suites:** the server's 3,638 tests, on both stores (a real Postgres); the app's 5,770; the website's 3,861, and its 9 browser
  tests of `salon-live-fallback`.
- **Not checked at the build:** production. It was read on 2026-12-04, after the deploy (§16).

### 15.3 Fixed on the way

- The browser test « 2b. a client navigation to it renders it » (`salon-live-fallback.spec.ts`) called Next's router before the page
  had set it. It failed a run of #966 on a loaded runner, with the 855 others green. It now waits for it.

## 16. In production (2026-12-04)

Each step on the owner's own word: « Yes, create it », « Yes, merge 970 », « Yes, deploy it », « Yes, approve it ».

| When (UTC) | What |
|---|---|
| 02:37 | the secret `DEMO_CLIENT_CODE`, version 1: six random digits piped into Secret Manager, never displayed; readable by the server's service account alone, as Pro's. The check of the pins: 21 of 21 |
| 10:01 | #970 merged (`3b46f17b`); myweli.com redeployed at 10:04, and the review form it serves knows `demo_account_locked` |
| 10:31 | the server: run 47316233694, `image_tag=3b46f17`, revision `myweli-api-00071-fwt`, no migration. The previous one is `myweli-api-00070-6ch` |

**Read on the live server** at 10:34, with the codes read into memory and never printed, and no booking made:

| Read | Answer |
|---|---|
| before the deploy: who holds the address, the number or the identifier | nobody, of 9 client accounts; no Pro account has the address |
| asking for a code | 202, no code in the answer; no code was stored |
| a wrong code; Pro's code | 400 `otp_invalid`, both |
| the code | 200: `user_revue_client`, « Test MyWeli », `+12025550123` |
| changing the address, both steps | 403 `demo_account_locked` |
| a review | 403 `demo_account_locked` |
| signing out, then renewing that session | 204, then 401 |
| Pro's review sign-in, its salon, its sign-out | 200, 200, 204 |
| nine public answers, before and after | identical |
| the reminders task, 10:45 | 200, and 32 bytes longer than on the previous revision: the length of `,"demoClientBookingsCancelled":0`. Its body is logged nowhere, so it was not read itself |
| the server's log since the deploy | no 5xx, no error line; the code in no message, the address only in the start-up warning |
| the account, in the database | one row, active, no photo, no session left, no booking |

**Left open by the reads:** one session of Pro's demo account. The first run of the check stopped on its own mistake, after the
sign-in and before the sign-out. It ends by itself.

**Not seen yet:**

- a forgotten booking cancelled on the live server: there was none, and making one would tell a real salon;
- the sentence on a screen: the form's code is live, no one has read it there;
- the app itself: the reviewer's path of §3, by the owner, in the next client build (§9.1 step 6).
