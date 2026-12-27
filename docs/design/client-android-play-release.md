# MyWeli (client) on Google Play: the first Android release

| | |
|---|---|
| **Module** | release (mobile, client flavour `com.myweli.app`; Play Console) |
| **Status** | **Draft, waiting for the owner's sign-off.** Nothing is built, uploaded or typed in the console. The eight questions of §12 are open. |
| **Last updated** | 2026-12-27 |
| **BACKLOG items** | B0.10 · decisions 161 and 164 (both open, asked again in §12) |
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
| The version | `consumer: 0.0.1` in `mobile/store_versions.yaml`; decision 464 says 0.0.1 on Play too | Recorded: Play holds an August upload that says 1.0.0, never public. Its track and build number are UNVERIFIED (§4, step 1). A higher build number is what Play needs; a lower version name being accepted is inferred |
| Signing | Observed on the owner's Mac: the upload key, `key.properties` and `sentry-cli` | Nothing |
| Google sign-in | Recorded 2026-08-26: Play's certificate for this app (`b73647c6…`) read from an installed APK and registered; sign-in then worked | Proof on the new build (§6, row 3) |
| Texts and forms | Written, play-store-forms §8.1 to §8.5 | Typing them, and one change to the reviewer's instructions (§8) |
| Images | A trial was made on scratch copies (§3) | The tool change, the owner's look, the upload |
| Trader status | Recorded: declared 2026-11-19, among two changes waiting in the publishing overview | Read back |
| The precise location form | Not needed: this app asks for the approximate position only | Read on the bundle |
| The closed test | Never started | 12 testers for 14 days (§7) |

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

Three things stay visible. I judge them acceptable, and the owner decides (Q6):

- the iPhone's back arrow « ‹ » on some frames;
- dates of 29 and 30 December 2026 inside three frames, which will be past;
- salons invented for the shoot (decision 423). Google asks that images show
  what the app really does. They do; the salons in them cannot be booked.

**To build, one small PR:** `play_screenshots.py` and `feature_graphic.py` are
written for Pro only. They get an option per app, tests, and an alt text of at
most 140 characters per image. The owner looks at every image before upload.
The « created with AI » box stays unticked, as for Pro (decision 59).

## 4. The order

« Yes » is the owner's word at that moment. A finished file or a green check is
never a go-ahead. After every save in the console, the page is read back.

| # | Step | Who | Evidence |
|---|---|---|---|
| 0 | This plan | the owner signs off, then says merge | the PR |
| 1 | **Look at the console, read-only.** Where August's upload sits and its number; what waits in the publishing overview; whether production is locked behind 12 testers and 14 days | the owner signs in; Claude reads. Yes first | §11 |
| 2 | **The images and texts PR:** §3's tools, the reviewer's instructions (§8), the testers' guide in French and English (§7.2) | Claude; the owner looks at the images | the PR |
| 3 | **Sentry's alert** (§9) | the owner, or Claude in the browser on a yes | the rule read back |
| 4 | **The owner talks to the public salon** and gets its agreement: test requests may arrive. The review account's are signed « Test MyWeli »; the owner gives the salon the names of the other people who will book | the owner | their word |
| 5 | **The bundle** (§5) | the owner, in their own Terminal; Claude reads the file | §8.7's table filled in |
| 6 | Upload to the **internal** track; tick the « OG TESTER » list (the owner alone) for the pass | yes for the upload, yes for the release | the track read back |
| 7 | **The device pass** (§6) | the owner holds the phone; Claude reads the log and Sentry | §6 filled in |
| 8 | **Type the forms and the images,** play-store-forms §8. The owner types the review account's code | yes | each page read back, never the sign-in details in a screenshot |
| 9 | **The closed track:** every country Play offers, the testers' group, the same release promoted, sent to Google's review | yes to send | the track read back |
| 10 | **14 days** with at least 12 testers. Weekly read of the count, the feedback and Sentry. A fix, if needed, goes to the same track: Pro's count survived one (recorded) | Claude reads; yes for any new build | the dashboard's day count |
| 11 | « Publication gérée » **on**, then **apply for production access** with answers written from what really happened | yes for each | the application's text |
| 12 | **Production:** every country, the tested release promoted, sent to review. A first release cannot be staged | yes | the overview read back |
| 13 | **Publish** | yes, decision 164's condition (§12, Q2) and LAUNCH §3's week after the iPhone (Q1) | the public page read without an account |
| 14 | Read Sentry the same day and at 24 h and 48 h; the records PR. Then its own web PR: `appStoreUrl()` in `web/lib/appStore.ts` gives the Android link to everyone once it is set, iPhones included | Claude; merge on a yes | the entry |

**While Apple is reviewing:** nothing changes in front of `api.myweli.com`, on
the pages the app opens, or in the review account's code. Steps 1 to 7 touch
none of them. The upload of step 6 is what brings Google's robots (§8): step 1
reads that no sign-in details are saved for them yet. Step 9 gives Google the **same review account** as Apple: someone
who deletes it signs the other reviewer out, who can sign in again
(client-review-account §5). So step 9 waits for Apple's answer if it is a
matter of a few days, and otherwise goes on the owner's word.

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

**Known gaps:** the deposit proof cannot be tried, as the public salon asks for
no deposit. The reference low-end phone (Android 9, 2 to 3 GB) is not available:
the owner's old Samsung stands in if it starts, and LAUNCH §6.3's box stays open.

## 7. The closed test

### 7.1 Does the rule apply again?

**Plan on yes.** Observed on Google's page
([14151465](https://support.google.com/googleplay/android-developer/answer/14151465)):
a personal account created after 13 November 2023 must run a closed test « for
their app », with at least 12 testers opted in for the last 14 days without a
break. It says nothing about a developer who already has an app in production.
The app's own dashboard decides, and step 1 reads it. If production is open
there, steps 9 to 11 shrink to one short closed release.

### 7.2 Who tests, and what they may do

- **Paid testers again:** Testers Community, the « Pro » offer, $20 last time
  (owner-reported). It brought at least 12 for the whole time. The owner orders
  and pays.
- **And people the owner knows in Abidjan,** through a Google Group of ours,
  added beside theirs. Google asks whether the testers used the app as real
  clients would, and can ask for more testing if they did not. Paid testers
  abroad cannot answer that alone.
- **The owner's own address stays out of the 12.** Google says someone opted in
  to the internal test cannot join the closed one.
- **The booking rule.** The guide lets everyone search, open salons, choose a
  service and a time, and **stop before « Confirmer la réservation »**. Only the
  owner and the people they name make real bookings, at the salon that was
  warned. The guide says it first, in capitals.

A public « test salon » is **not** proposed: real clients would see it, and
Apple was told on 2026-12-27 that the app lists one real salon.

### 7.3 Risks of a refusal

- **« Not enough engagement »** (Google's words for asking 14 more days): the
  people in Abidjan are the answer.
- **An app that looks empty,** with one salon. Inferred, not a written rule.
- **Content written by users.** Google wants reporting and blocking « as is
  reasonable » for the kind of content. The app has « Signaler » on reviews and
  the terms at sign-in, but no way to block a person. There is no messaging and
  no public profile, so I judge the risk low. If Google asks, it is a new
  feature with its own plan.

## 8. Google's reviewers and robots

- **Reviewers** get the same account as Apple's. The approved text names a salon
  and says « Please book at… ». Apple's notes no longer name one, so Google's
  changes the same way (454 characters of 500):

  ```text
  Browsing needs no account. To sign in: person icon at the top right of « Accueil » > « Se connecter ». Enter the user name under « Votre e-mail », tap « Continuer avec e-mail », enter the password in « Code à 6 chiffres », tap « Se connecter ». The code is fixed; no e-mail is sent. The salons are real businesses: a booking sends them a real request. If you book, pick a later day, then cancel it. Salons are in Abidjan only: elsewhere, refuse location.
  ```

- **Robots** open every uploaded bundle for a few minutes and tap at random. For
  Pro they had the demo account (decision 57), and one changed a demo salon's
  setting. Here a random tap can book the real salon, or delete the account
  Apple's reviewer is using. So: **do not give robots the account** (Q4). They
  may still sign in with a Google account of their own (Google's page), so after
  each upload the bookings made that hour are counted, read-only, on a yes.

## 9. Security & monitoring

- The review account's code, the upload key's passwords and tokens are typed by
  the owner only. No screenshot of a sign-in details page.
- **Sentry would stay silent for this app.** The « new problem » alert covers one
  release only, the highest version in the project. Pro's 0.0.2 is above the
  client's 0.0.1, so a new client problem would e-mail nobody. The fix, recorded
  as due before this app's first store build, is to remove that condition. The
  cost: a few more e-mails, about old builds too (Q7).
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

- 2026-12-27: the plan is written. No console read, no build.

## 12. Questions for the owner

1. **Decision 161: do we start Google's closed test now, or wait for more salons?**
   *Recommended: start now, as soon as the bundle passes on your phone. The
   iPhone app still goes public first.*
   - Now: public possible from about 18 January, likely between 20 January and
     1 February (§10).
   - After the first salons: 3 to 5½ weeks **after the day it starts**.
   - The iPhone first: LAUNCH §3 asks that it be live and stable for a week
     before Android. I recommend keeping that week. Android is then public at
     least 7 days after the iPhone app, even if Google is ready sooner.
2. **Decision 164: how many public salons before the app goes public?**
   *Recommended: about 5, in at least 3 of the 5 categories.* It is a business
   choice. My reason: with one salon, a client opens the app and finds nothing to
   choose from. This would hold only the last « publish » click, on both stores.
   Tests and reviews go on meanwhile.
   - If 5 salons are public by mid-January: no day lost, the iPhone's week
     included.
   - If not: the app is ready and waits for them.
   - No minimum: public as soon as Google agrees, with whatever salons are there.
3. **Testers and the real salon.** *Recommended: you warn the salon; testers stop
   before « Confirmer la réservation »; only you and people you name really book.*
4. **Google's robots and the review account.** *Recommended: do not give it to
   them.* This differs from Pro (decision 57). Reviewers still get it.
5. **Who are the 12 testers?** *Recommended: Testers Community again (about $20,
   which you order and pay), plus 5 to 10 people you know in Abidjan.*
6. **The images.** *Recommended: the six approved screens at Play's size, and the
   banner with « Réservez votre salon de beauté à Abidjan, sans appel. »* You see
   them all before anything is uploaded.
7. **Sentry's alert.** *Recommended: remove the « latest release » condition, so
   that every new problem in either app e-mails you.*
8. **May I look at the client app's pages in the Play Console, reading only?**
   You sign in; I change nothing. *Recommended: yes, it is step 1.*

Countries follow decisions 114 and 117, as for Pro: every one Play offers.
