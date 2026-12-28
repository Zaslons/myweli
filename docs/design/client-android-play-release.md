# MyWeli (client) on Google Play: the first Android release

| | |
|---|---|
| **Module** | release (mobile, client flavour `com.myweli.app`; Play Console) |
| **Status** | **Approved 2026-12-27:** « approve as recommended but they can book in the real salon, I will warn it » (§12, decisions 161, 164 and 466 to 470). Steps 1 and 2 are done (§11): the images and the texts are approved. Step 5: the bundle, build 1012, is cut and read. Step 6: it is on the internal track, for the owner alone. Step 7: the device pass is done on the Galaxy A73, with parts of rows 6, 8 and 9 and all of row 11 left unverified (§6). Step 8, done 2026-12-28: every form, text and image is saved in the console and read back; nothing is sent to Google's review. **Step 9, 2026-12-28: the closed test is live.** Sent to Google at 10:35 UTC, without waiting for Apple, on the owner's word; approved and published at 10:44. Next: 12 testers for 14 days (step 10). |
| **Last updated** | 2026-12-28 |
| **BACKLOG items** | B0.10 · decisions 161, 164, 466 to 470 |
| **PRD ref / phase** | V1 · NFR-PERF-002 (APK < 30 MB) |
| **ROADMAP entry** | [2026-12-27-client-android-play-plan.md](../roadmap/entries/2026-12-27-client-android-play-plan.md) |
| **Skills checked** | myweli-dev-guardrails · myweli-verification-guardrails |
| **Related** | [play-store-forms.md](play-store-forms.md) §8 (every answer typed in the console) · [android-play-release.md](android-play-release.md) (MyWeli Pro's path, done on 2026-12-22) · [consumer-store-packet.md](consumer-store-packet.md) · [client-review-account.md](client-review-account.md) · [consumer-app-store-screenshots.md](consumer-app-store-screenshots.md) · [consumer-location.md](consumer-location.md) §8.4 · [observability-error-reporting.md](observability-error-reporting.md) §8.3 |

How to read it: **observed** means read or run on 2026-12-27. **Recorded** means
an earlier session observed it and the repo says so. **Inferred** means deduced.
**UNVERIFIED** means nobody here has seen it.

## 1. Goal & scope

MyWeli, the client app, becomes public on Google Play, by the path MyWeli Pro
took: internal track, closed test, production access, production.

- **In scope:** the listing images, the signed bundle, the device pass, the
  console forms, the closed test and its testers, production access, the
  release, and the records.
- **Out of scope:** any change to the app. The Android build is the code Apple
  is reviewing (§2). Tablets, and turning the Play account into an
  organisation's.
- **Not applicable from the template:** API contract, data model and
  architecture. No screen, route or table changes.

## 2. What exists, and what is missing

| Part | State | What is missing |
|---|---|---|
| The code | Observed: `git diff f9389e3d origin/main -- mobile backend web` is empty, so `main` is the code of build 1007, the one Apple is reviewing | Nothing. Cut the bundle before another app change merges, or compare again |
| The version | `consumer: 0.0.1` in `mobile/store_versions.yaml`; decision 464 says 0.0.1 on Play too | Observed in the console: four August uploads, all 1.0.0, builds 524, 526, 530 and 535; 535 is on the internal track. Ours will be above 1000, which is what Play needs. A lower version name being accepted is inferred |
| Signing | Observed on the owner's Mac: the upload key, `key.properties` and `sentry-cli` | Nothing |
| Google sign-in | Recorded 2026-08-26: Play's certificate for this app (`b73647c6…`) read from an installed APK and registered; sign-in then worked | Proof on the new build (§6, row 3) |
| Texts and forms | Written, play-store-forms §8.1 to §8.5. Observed: 1 of the dashboard's 12 set-up tasks is done, trader status | Typing the other 11, and one change to the reviewer's instructions (§8) |
| Images | A trial was made on scratch copies (§3) | The tool change, the owner's look, the upload |
| Trader status | Observed: declared; it waits in the publishing overview with the French listing | It leaves with the first review |
| The precise location form | Not needed: this app asks for the approximate position only | Read on the bundle |
| The closed test | Observed: never started, 0 testers, and required (§7.1) | 12 testers for 14 days |

**One difference matters more than the others.** Pro was tested on private test
salons. The client app shows public salons only, and today there is **one, a
real business**. Whoever finishes a booking sends that salon a real request:
testers, Google's reviewers and Google's robots alike. §7.2 and §8 answer that.

## 3. The images

Google's rules, observed on its help page
([9866151](https://support.google.com/googleplay/android-developer/answer/9866151)):

| Image | Rule | Ours |
|---|---|---|
| Icon | 512 × 512, 32-bit PNG, at most 1 MB | The client app's own icon, scaled down |
| Feature graphic, required | 1024 × 500, JPEG or 24-bit PNG, no transparency | Same layout as Pro's: « MyWeli », « Réservez votre salon de beauté à Abidjan, sans appel. », and the home screen |
| Phone screenshots | 2 to 8, 9:16 or 16:9, at most 8 MB each. At least 4 at 1080 × 1920 to be recommended by Play | Six, at 1080 × 1920 |
| Tablet screenshots | Optional | None |

**The six approved App Store frames can be reused, but not as they are.** The
console takes 9:16 or 16:9 only (recorded with Pro's), and theirs is taller
(1206 × 2622). The trial re-composed the six approved
captures at 1080 × 1920 and cut the iPhone status bar off, as was done for Pro.
Observed on the result: captions whole, nothing important cut, no 09:41.

Three things stay visible. The owner accepted them (decision 469):

- the iPhone's back arrow « ‹ » on some frames;
- dates of 29 and 30 December 2026 inside three frames, which will be past;
- salons invented for the shoot (decision 423). Google asks that images show
  what the app really does. They do; the salons in them cannot be booked.

**Built on 2026-12-27:** `play_screenshots.py` and `feature_graphic.py` were
written for Pro only. They now take `--app client` or `--app pro`, and read what
differs from `play.py`. Pro stays the default, and its images come out byte for
byte as before (11 files compared). Each image has an alt text of at most 140
characters (play-store-forms §8.1). The owner saw the images on 2026-12-27: « They
look right ». Each upload still waits for their yes at that moment.
The « created with AI » box stays unticked, as for Pro (decision 59).

## 4. The order

« Yes » is the owner's word at that moment. A finished file or a green check is
never a go-ahead. After every save in the console, the page is read back.

| # | Step | Who | Evidence |
|---|---|---|---|
| 0 | This plan | the owner signs off, then says merge | the PR |
| 1 | **Look at the console, read-only.** *Done 2026-12-27* | Claude, on the owner's yes | §11 |
| 2 | **The images and texts PR:** §3's tools, the reviewer's instructions (§8), the testers' guide in French and English (§7.2) | Claude; the owner looks at the images. *Built and approved 2026-12-27* | the PR |
| 3 | **Sentry's alert** (§9). *Postponed 2026-12-27, on the owner's « Yes, go ahead »: Sentry's website does not open from where they are. It no longer holds steps 5 to 13; the reads of §9 stand in for it* | the owner, the day the website opens | the rule read back |
| 4 | **The owner warns the public salon, before step 6:** test requests will arrive for about three weeks, from people it does not know. The review account's are signed « Test MyWeli » | the owner | their word |
| 5 | **The bundle** (§5). *Cut and read 2026-12-27: build 1012* | the owner, in their own Terminal; Claude reads the file | §8.7's table filled in |
| 6 | *Done 2026-12-27.* Upload to the **internal** track. Its testers' list, « OG TESTER » (the owner alone), is already ticked (observed) | yes for the upload, yes for the release | the track read back |
| 7 | *Done 2026-12-27, except parts of rows 6, 8 and 9 and all of row 11 (§6).* **The device pass** | the owner holds the phone; Claude reads the log and Sentry | §6 filled in |
| 8 | *Done 2026-12-27 and 28 (play-store-forms §8.8).* **Type the forms and the images,** play-store-forms §8. The owner types the review account's code, and fills in the age rating themselves: its terms forbid automatic programs | yes | each page read back, never the sign-in details in a screenshot |
| 9 | *Done 2026-12-28, live at 10:44 (§11).* **The closed track:** every country Play offers, the testers' group, the same release promoted, sent to Google's review | yes to send | the track read back |
| 10 | **14 days** with at least 12 testers. Weekly read of the count, the feedback and Sentry. A fix, if needed, goes to the same track: Pro's count survived one (recorded) | Claude reads; yes for any new build | the dashboard's day count |
| 11 | « Publication gérée » **on**, then **apply for production access** with answers written from what really happened | yes for each | the application's text |
| 12 | **Production:** every country, the tested release promoted, sent to review. A first release cannot be staged | yes | the overview read back |
| 13 | **Publish** | yes, about 5 public salons (decision 164) and a week after the iPhone app (LAUNCH §3) | the public page read without an account |
| 14 | Read Sentry the same day and at 24 h and 48 h; the records PR. Then its own web PR: `appStoreUrl()` in `web/lib/appStore.ts` gives the Android link to everyone once it is set, iPhones included | Claude; merge on a yes | the entry |

**While Apple is reviewing:** nothing changes in front of `api.myweli.com`, on
the pages the app opens, or in the review account's code. Steps 1 to 7 touch
none of them. The upload of step 6 is what brings Google's robots (§8); no
sign-in details are saved for them today (observed, step 1). *(2026-12-28: the
reviewers' details are saved, and the robots' switch is off, §11.)* Step 9 gives
Google the **same review account** as Apple: someone who deletes it signs the
other reviewer out, who can sign in again (client-review-account §5). So step 9 waits for Apple's answer if it is a
matter of a few days, and otherwise goes on the owner's word.

**Apple's first answer, 2026-12-27 20:22 UTC, is not an approval** (told by the
session that handles the App Store; not read here): build 1007 rejected under
guideline 2.1, « Information Needed - New App Submission ». No fault named; a
recording made on a physical iPhone and written answers are asked for. The review
goes on, so the three rules above stay, and « Apple's answer » now means the
approval of 0.0.1. **Answered on 2026-12-28; the same build is back in review
since 07:38 UTC** ([app-store-forms-client.md](app-store-forms-client.md) §12).

**Step 9 did not wait for that approval,** on the owner's word of 2026-12-28:
« we can just start the closed test ». They also asked about a second review
account. One account serves both stores: deleted, it is made again at the next
sign-in, so the worst case is a reviewer who has to sign in again. A second one
needs a server change while Apple reviews. The rules above hold during a review by
Google too: its next ones are a new build, a change of testers and production.

## 5. The bundle

The owner runs it in their own Terminal, in the main checkout, which is one
commit behind `main` (observed). In order:

1. `cd "/Users/sadreddinedaher/beauty app"`
2. `git checkout main && git pull --ff-only`
3. `SENTRY_CLI=~/.local/sentry-cli/node_modules/@sentry/cli-darwin/bin/sentry-cli ./tool/release_build.sh android consumer`
4. the Sentry and tag commands the script prints, one by one.

The script refuses a build that is not `main`, a test address or a missing key,
and it checks the Google sign-in certificates. As there is no earlier client
build on this platform, it says it cannot list commits since the last one:
expected.

Then Claude reads the file with play-store-forms §8.7: the package, the
permissions (no precise location, no advertising ID, no fingerprint), portrait
optional, the version answer from the server, the TLS line, R8, 16 KB pages,
symbols removed, and Sentry's files received. **If a read contradicts a form's
answer, the answer changes.**

## 6. The device pass

On the owner's Galaxy A73 (Android 14), with the build **installed from Play**.
A line nobody could observe stays UNVERIFIED.

| # | Check | Observed by |
|---|---|---|
| 1 | Cold start reaches « Accueil », with no crash | screen; no new Sentry issue for `com.myweli.app@0.0.1+N` |
| 2 | E-mail code sign-in | the server log: 200 with the app's name `MyWeli/… (com.myweli.app; Android)` |
| 3 | **« Continuer avec Google »** | `/auth/google` 200 with the same name. **A wrong certificate fails silently:** the app sees « cancelled » and shows nothing. So « nothing happened » is a failure, not a pass |
| 4 | No Apple button on sign-in | screen |
| 5 | Home, search, filters, a salon's page, its photos | screen |
| 6 | « Carte »: no system question at first, only MyWeli's own; « Activer » offers the approximate position only; refused for good, « Ouvrir les réglages » opens the right page; « Près de moi » after a refusal | consumer-location §8.4, rows 1 to 5 |
| 7 | The map's tiles, and the links out (route, privacy, support) | screen |
| 8 | **One real booking, by the owner, with the salon warned,** for a later day; then cancelled | screen; the salon's side |
| 9 | Notifications: asked once, a push arrives, a tap opens the right screen | screen, server log |
| 10 | Killed and reopened: still signed in; « Se déconnecter » signs out | screen |
| 11 | On the owner's Orange fibre Wi-Fi, where Pro's build 785 could not connect: rows 1, 2 and 5 | screen, server log |
| 12 | Cold start time over 5 runs (budget: 95 % under 3.5 s) | `adb shell am start -W` |

**Results, 2026-12-27, build 1012** (Galaxy A73, Android 14, installed from Play).
« Screen » is the owner's word; the rest was read in the server's log or on the
phone, by cable. Times are UTC.

| # | Result |
|---|---|
| 1 | Passed: starts, no crash. The server got its first calls at 18:28, under `MyWeli/0.0.1+1012 (com.myweli.app; Android)`. Sentry: no error received (§11) |
| 2, 3 | Passed (« Both work »): e-mail code 200 at 18:31; `/auth/google` 200 at 18:32 |
| 4 | The owner was asked to report an Apple button, and reported none |
| 5, 7 | Passed (« All works »): search, the salon's page, a favourite added then removed, « Itinéraire », « À propos », « Aide & Support ». Every call answered 200 or 204 |
| 6 | Passed (« All as expected »): MyWeli's own question first; two refusals; « Ouvrir les réglages » from the commune chooser; allowed there; the dot. On the phone: approximate location granted. **UNVERIFIED:** the phone's location turned off, and the circle's radius |
| 8 | Passed (« All worked »): booked 18:42, accepted by the salon 19:02:43, cancelled 19:03:11. **UNVERIFIED:** what the salon saw of the cancellation |
| 9 | Passed: notifications allowed after the booking; « Réservation confirmée » reached the phone one second after the salon's answer, and the tap opened that booking. The cancellation's notice also came within a second. **UNVERIFIED:** a tap on that one, which the start-up measure below cleared from the phone first |
| 10 | Passed: still signed in after being closed; signing out answered 204. A session older than its access token renewed itself (401, then `/auth/refresh` 200) |
| 11 | **UNVERIFIED:** the owner is not near that Wi-Fi |
| 12 | Passed: 1.07 to 1.29 s over 5 cold starts, median 1.15 s. A 2022 mid-range phone, not the reference one |

Android stopped the app once, during row 6: it does so to any app whose permission
is taken back in the settings (`PERMISSION CHANGE`). It is not a crash.

**Found, and not blocking:** at the install, Android put back the data of an older
install from its automatic backup. The saved session's key cannot be restored, so
the storage library reported « Failed to unwrap key », erased the old session and
went on; it did not come back after the sign-in. Both apps are concerned: neither
manifest says anything about backups. Filed as BACKLOG B0.30.

**Known gaps:** the deposit proof cannot be tried, as the public salon asks for
no deposit. The reference low-end phone (Android 9, 2 to 3 GB) is not available:
the owner's old Samsung stands in if it starts, and LAUNCH §6.3's box stays open.

## 7. The closed test

### 7.1 Does the rule apply again? Yes

**Observed on 2026-12-27, on MyWeli's own dashboard in the console.** Production
is locked, with three conditions of its own: publish a closed test, « Avoir au
moins 12 testeurs inscrits à votre test fermé » (« 0 testeur actuellement
inscrit »), and run it « pour au moins 14 jours ». MyWeli Pro's test does not
count for it.

Google's page says the same for every personal account created after 13 November
2023 ([14151465](https://support.google.com/googleplay/android-developer/answer/14151465)).
An organisation's account is not under the rule. It needs a registered company
and a D-U-N-S number, and no page of Google says that changing the account frees
an app that already exists. So it is not a shortcut today.

### 7.2 Who tests, and what they may do

- **Paid testers again:** Testers Community, the « Pro » offer, $20 last time
  (owner-reported). It brought at least 12 for the whole time. The owner orders
  and pays.
- **Changed by the owner on 2026-12-28: « Paid testers only ».** MyWeli Pro was
  accepted with paid testers alone. The next point stays possible later: our group,
  `myweli-testeurs@googlegroups.com`, exists, is on no track, and needs a change
  sent to Google first.
- ~~**And**~~ *(not now)* **People the owner knows in Abidjan,** through a Google Group of ours,
  added beside theirs. Google asks whether the testers used the app as real
  clients would, and can ask for more testing if they did not. Paid testers
  abroad cannot answer that alone.
- **The owner's own address stays out of the 12.** Google says someone opted in
  to the internal test cannot join the closed one.
- **Testers may book at the real salon** (decision 466, the owner's change to the
  plan). It answers Google's question about real use better than a test that
  stops before the last button. The salon is a working business, so the guide
  asks each tester for **one booking, on a later day, cancelled from the app
  afterwards unless they really go**. Cancelling is a feature to test too, and it
  gives the time back to a real client. Each tester writes TEST in front of their
  name, which is what the salon sees, and does not call or message it. The two
  guides are in play-store-forms §8.6.

A public « test salon » is **not** proposed: real clients would see it, and
Apple was told on 2026-12-27 that the app lists one real salon.

### 7.3 Risks of a refusal

- **« Not enough engagement »** (Google's words for asking 14 more days): the
  people in Abidjan are the answer. *(2026-12-28: accepted risk, paid testers only
  for now; they can be added if Google asks for more.)*
- **An app that looks empty,** with one salon. Inferred, not a written rule.
- **Content written by users.** Google wants reporting and blocking « as is
  reasonable » for the kind of content. The app has « Signaler » on reviews and
  the terms at sign-in, but no way to block a person. There is no messaging and
  no public profile.
  **Corrected on 2026-12-27:** the same page (9876937) goes further for content
  anyone can read, « such as social networking apps and blogger apps »: such an
  app must let people report users and content, **and block users**. Our reviews
  are public, so the rule may apply as written; whether Google applies it to
  salon reviews is not known. The risk is real, not low. MyWeli Pro, which shows
  the same reviews, was approved (observed). Apple's message of the same day
  mentions « blocking mechanisms » too. Blocking is a new feature, with its own
  plan and the owner's sign-off.

## 8. Google's reviewers and robots

- **Reviewers** get the same account as Apple's. The approved text names a salon
  and says « Please book at… ». Apple's notes no longer name one, so Google's
  changes the same way (472 characters of 500):

  ```text
  Browsing needs no account. To sign in: person icon at the top right of « Accueil » > « Se connecter ». Enter the user name under « Votre e-mail », tap « Continuer avec e-mail », enter the password in « Code à 6 chiffres », tap « Se connecter ». The code is fixed; no e-mail is sent. The salons are real businesses: a booking sends them a real request. If you book, pick a later day, at 9:00 or after, then cancel it. Salons are in Abidjan only: elsewhere, refuse location.
  ```

- **Robots** open every uploaded bundle for a few minutes and tap at random. For
  Pro they had the demo account (decision 57), and one changed a demo salon's
  setting. Here a random tap can book the real salon again and again, or delete the
  account Apple's reviewer is using. So: **robots do not get the account**
  (decision 467). They may still sign in with a Google account of their own
  (Google's page), so after the first upload the bookings made that hour are
  counted, read-only, on a yes.

## 9. Security & monitoring

- The review account's code, the upload key's passwords and tokens are typed by
  the owner only. No screenshot of a sign-in details page.
- **Sentry would stay silent for this app.** The « new problem » alert covers one
  release only, the highest version in the project. Pro's 0.0.2 is above the
  client's 0.0.1, so a new client problem would e-mail nobody. The fix, recorded
  as due before this app's first store build, is to remove that condition. The
  cost: a few more e-mails, about old builds too (decision 470).
  - **Postponed on 2026-12-27.** Sentry's website answers 403 from where the
    owner is, in any browser, and our key cannot touch alerts. Asked whether the
    first Android build can go before the change, the owner said « Yes, go ahead ».
  - **Until then:** a read of the release's own `newGroups` through Sentry's API,
    each on the owner's yes: after the first upload, on each day of the closed
    test this session is open, then at the publish, at 24 h and at 48 h. These
    reads need someone to make them, so they are weaker than an e-mail.
  - The alert « more than 3 users in 1 h » has no such condition, so it covers
    this app too. No real problem has tested it yet.
- Testers open real accounts in production. Nothing of theirs is deleted without
  the owner's word.
- Threat model: no change.

## 10. When the app can be public

Counted from sign-off in the last days of December. Google's own times are
« usually seven days or less » for the application. Pro's real times were the
same evening for the closed test, 4 days for the application and 46 minutes for
the last review.

| | Closed test live | 14 days done | Access granted | Public, at the earliest |
|---|---|---|---|---|
| Everything as fast as Pro | 30 Dec, 12 testers on 31 Dec | 14 Jan | 18 Jan | **about 18 Jan 2027** |
| Likely | 2 to 7 Jan | 16 to 21 Jan | 20 to 28 Jan | **20 Jan to 1 Feb** |
| Google uses all its time | 9 Jan | 23 Jan | 30 Jan | **about 7 or 8 Feb** |

These are estimates. A request for more testing adds at least 14 days.

## 11. Testing, rollback, done

- **The images PR:** the tools' tests cover both apps, and Pro's images must come
  out byte for byte as before. Each new guard is broken on purpose and seen red.
  `mobile/test/infra/play_store_forms_test.dart` pins §8's texts: it changes with
  the reviewer's text and must fail on the old one.
- **If a step goes wrong:** a bad build in a test track is replaced by the next
  one. A public build cannot be taken back from the phones that have it: the
  next build fixes it.
- **Done when:** the app installs from its public Play page on a phone outside
  the tests; Google sign-in works on that install; Sentry was read at 0, 24 and
  48 hours; and play-store-forms, LAUNCH, BACKLOG and the roadmap say so.

**Outcome log** (one line per step, with its date and what was read):

- 2026-12-27: the plan is written, then approved the same day.
- 2026-12-27, **step 1, the console, read only.** On the owner's approval of
  question 8. Nothing was typed, ticked or saved.
  - *Dashboard:* « Application (brouillon) », production « Inactif », 1 set-up
    task of 12 done (trader status). Sign-in details are among the 11 left, so
    neither reviewers nor robots have an account today.
  - *Production access:* the three conditions of §7.1, none met.
  - *Uploads:* 524, 526, 530 and 535, all « 1.0.0 ». 535 is on the internal track
    since 28 August, « Accessible aux testeurs internes ».
  - *Internal testers:* « OG TESTER », one person, ticked.
  - *Closed track:* « Tests fermés - Alpha » exists, with no release.
  - *Publishing overview:* « Publication gérée désactivée »; two changes wait, the
    French listing and trader status; sending is locked until set-up is finished.
- 2026-12-27, **step 2, built:** the image tools, the images, their alt texts, the
  reviewer's text (472 characters, no salon named) and the two guides. Nothing is
  uploaded or typed. The six captures match the approved checksums. The owner,
  shown the images and pointed to the guides: « They look right ».
  - *Found on the way, not fixed here:* what a client types in « Notes
    (optionnel) » when booking is never shown to the salon, in the Pro app or on
    the website (read in the code). So the guides do not use it.
- 2026-12-27, **step 5, the bundle:** build 1012, version 0.0.1, from `cb6187b8`,
  cut by the owner in their own Terminal at 17:40 UTC. Every read of
  play-store-forms §8.7 passes and no form's answer changes. Between build 1007,
  the iPhone build Apple is reviewing, and this commit, no file of the app
  changed. There is no store tag yet: it waits until Play has saved the bundle.
  - *Sentry's files,* sent at 17:59 UTC on the owner's « Yes, send them », then read
    on the server: ten new files, none of them there before. For the R8 mapping
    sentry-cli printed « Nothing to upload », as it did for Pro's build 794, yet the
    server lists it, created at that moment.
  - *Not done:* the release `com.myweli.app@0.0.1+1012` was not created by hand. The
    app's first report should create it (inferred); it is read after the device pass.
- 2026-12-27, **step 4:** the owner warned the salon (their word, « Warned, upload it »).
- 2026-12-27, **step 6, the upload:** the owner dragged the bundle into the console
  in their Chrome; Claude's browser tool takes files up to 10 MB. Then read:
  - *The draft:* « 1012 (0.0.1) » on the internal track, saved; 535 « Non inclus »;
    no release notes.
  - *The preview:* « La release est prête », no error, no warning. No device lost
    or gained against 535: phones 12,736, tablets 6,990, desktop 77, car 30, TV 8,
    XR 2. A new install downloads 12.2 MB, an update 5.49 MB.
  - *Testers:* « OG TESTER », one person, ticked.
  - *Published* to that track on the owner's « Yes, publish it ». Read back after a
    reload: « Accessible aux testeurs internes », 27 December 18:10, « Non examinée ».
    535 is no longer there. Google shows the app under a temporary name,
    « com.myweli.app (unreviewed) », until it has reviewed it.
- 2026-12-27, **step 7, the device pass:** done with the owner in five groups; the
  results, what stays unverified and the backup finding are in §6.
- 2026-12-27, on the owner's « Yes, all three »:
  - *The store tag* `store/android/consumer/1012` is on `cb6187b8`, read back on the
    server.
  - *Sentry, 19:11 UTC:* the release `com.myweli.app@0.0.1+1012` does not exist there
    (404), while Pro's `com.myweli.pro@0.0.2+960`, the control, answers with its 2
    `newGroups`. Sessions are off, so the first **error** creates it: none was
    received. The bundle carries the right Sentry address, and Sentry starts on the
    phone. **UNVERIFIED:** a real report from this app on Android; none was sent.
  - *The records* are merged: #1043, 19:41 UTC, `48993fa4`.
- 2026-12-27 and 28, **step 8, the forms and the images,** on the owner's « Yes,
  fill them in ». Everything is saved and read back after a reload; the detail is in
  play-store-forms §8.8. Nothing is sent to Google's review.
  - *Set-up:* finished. The dashboard's « Tests fermés » section is open.
  - *Two mistakes found by reading back:* the switch that lets Google's robots use
    the review account was on by default (turned off, decision 467); and the first
    age rating lacked « Interactivité des utilisateurs », which Pro's has in all seven
    regions. The owner sent the questionnaire again; the mention is there.
  - *Published at once, on the owner's yes:* the two public contact details.
  - *Since build 1012:* #1045 changed the Android app (no automatic backup). `main`
    is no longer the code of the bundle in test; the next build carries it.
- 2026-12-28, **step 9, the closed track « Tests fermés - Alpha »:** prepared, then
  sent on the owner's « Yes, send it ».
  - *The track,* read back after a reload: 178 countries and regions, « Reste du
    monde » included; the group `testers-community@googlegroups.com`; feedback to
    `support@myweli.com`. No other group: paid testers only, on the owner's word
    that day (§7.2).
  - *The release:* 1012 (0.0.1), the bundle of step 6, taken from the console's
    library; « La release est prête », no error, no warning, no release notes.
  - *Before sending:* Google's quick checks found nothing. `/health` 200;
    `/client-version` for `com.myweli.app`, Android, build 1012: `ok` (control,
    build −1: `update_required`); the privacy, deletion, support and terms pages 200
    (control, an absent page: 404).
  - *Sent at 10:35 UTC:* « Envoyer 16 modifications pour examen », the 7 of the track
    and the 9 of step 8. « Publication gérée » is off: an approval opens the test at
    once, to the group's members only.
  - *The testers' link,* read in the console:
    `https://play.google.com/apps/testing/com.myweli.app`.
  - *Approved and published at 10:44,* nine minutes later. Read at 10:47 UTC:
    « Dernière publication le 28 décembre 2026 », nothing pending; the track « Actif »,
    1012 « Disponible pour certains testeurs »; « Conformité aux règles »: « Aucun
    problème détecté »; the temporary name is gone. Without an account, the public
    page answers 404 (control, MyWeli Pro's: 200).
  - *The counter:* « 0 testeur actuellement inscrit ». The first of the three
    conditions of §7.1 is ticked.
  - **UNVERIFIED:** whether anyone at Google used the review account or read the
    reviews' rules (§7.3). An approval this fast proves neither; production has its
    own review.

## 12. The owner's answers (2026-12-27)

« approve as recommended but they can book in the real salon, I will warn it ».

| Q | Decision | Answer |
|---|---|---|
| 1 | 161 | The iPhone app goes public first. Google's closed test starts now, as soon as the bundle passes on the owner's phone. Android is public at least 7 days after the iPhone app (LAUNCH §3) |
| 2 | 164 | About **5 public salons, in at least 3 of the 5 categories**, before either app goes public. Only the last « publish » waits for them; tests and reviews go on |
| 3 | 466 | **Changed by the owner:** testers may book at the real public salon. The owner warns it |
| 4 | 467 | Google's robots do not get the review account; its reviewers do |
| 5 | 468 | Testers Community again, ordered and paid by the owner, ~~plus 5 to 10 people they know in Abidjan~~ *(2026-12-28: « Paid testers only »)* |
| 6 | 469 | The six approved screens at Play's size, and the banner with « Réservez votre salon de beauté à Abidjan, sans appel. » The owner sees them all before the upload |
| 7 | 470 | Sentry: the « latest release » condition is removed, so every new problem in either app e-mails the owner |
| 8 | – | The read-only look at the console: yes, done the same day (§11) |

Waiting instead for the first salons would have cost 3 to 5½ weeks from the day
the test started. If 5 salons are public by mid-January, no day is lost, the
iPhone's week included.

Countries follow decisions 114 and 117, as for Pro: every one Play offers. This
approval covers the plan. Each upload, console change, submission, invitation and
merge still waits for its own yes.
