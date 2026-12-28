# Launch readiness — and how we develop once we are public

| | |
|---|---|
| **Status** | Living document. Nothing here is done until its box is ticked **with evidence**. |
| **Pro 0.0.1** | **2026-11-10: approved, and released by the owner — Côte d'Ivoire only (owner-reported; later that day, every country possible: BACKLOG decision 108); Apple's public lookup lists 0.0.1 on `ci`, released 2026-11-10T00:22:17Z, and nothing on `fr` (read here). The Apple keys deployed the same night (`myweli-api-00048-9f4`); their real sign-in test passed the same day (the Pro app, myweli.com); B0.5's iOS update link set the same day, read back** (§6.2, BACKLOG B0.1, B0.5, B0.12). *Before that:* **2026-11-04: resubmitted at 00:02:00 UTC with build 719, in review (`WAITING_FOR_REVIEW`, release `MANUAL`, per the API); B0.1 applies. Still open: Apple's decision; a successful Apple sign-in on an iPad, unobserved; the production backend deploy after Apple's decision, the one that switches on the Apple keys; the release by hand after approval.** Closed later on 2026-11-04 ([app-review-round-2.md](design/app-review-round-2.md) §12): the green scheduled « Production checks » run, `41838514759`, which ran before #730's deploy, so the next one is the first against the new look; and the docs record, on `main` as `bb59b7de`. The record: §6.2 and [design/app-review-round-2.md](design/app-review-round-2.md) §12. |
| **Pro on Google Play** | **2026-12-22, 15:04 UTC: approved, and published by the owner** — 0.0.2 (build 960), every country and region, for everyone at once. The public page read back without a sign-in; Sentry read on 2026-12-23 and 25, no new kind of problem, with five openings in all ([design/android-play-release.md](design/android-play-release.md) §11). |
| **Order** | **Web first → iOS → Android last** (§3) — *amended 2026-09-24 (owner): the **Pro app goes to the Apple App Store first** — TestFlight and App Review now, the public release still behind production restored and stable (§3)* |
| **Related** | [ROADMAP.md](ROADMAP.md) · [BACKLOG.md](BACKLOG.md) (what is left, and how we will solve it) · [DEPLOYMENT.md](DEPLOYMENT.md) · [BACKEND.md](BACKEND.md) · [design/mobile-store-submission.md](design/mobile-store-submission.md) |

## 0. Why this document exists

We have been shipping quickly and well, but every gate we have answers the same
question: *does the code do what the code says?* Launch introduces three
questions none of our gates can answer:

1. ~~**Is the data real?**~~ **Closed 2026-08-12.** Production served four
   fictional salons with invented ratings; they are deleted, and the deletion
   held through a cold boot. The marketplace is now empty rather than fake —
   which is the correct state before the first real salon.
2. ~~**Can we work without breaking the people using it?**~~ **Closed 2026-08-18.**
   Staging exists and serves — `myweli-api-staging` + `myweli-db-staging`,
   deploying itself on every merge to `main`, with its own secrets, PITR and
   alerting — and **Vercel Preview now reads it**, verified on a real preview
   deployment rather than in the dashboard. Previews no longer write to the
   production database (§5.4).
   **Reopened on purpose, 2026-10-07:** staging is being retired for cost
   (≈ $11.7/month) while there are no users. The switch `infra/gcp/staging.state`
   reads `absent`, so a merge builds the image and deploys nothing; the cloud
   deletions are planned, not done
   ([design/infra-staging.md](design/infra-staging.md) §9). Until it returns,
   a production release is a promotion by tag **with no rehearsal**, and once
   it is deleted previews reach no backend. It comes back before the launch rehearsals and
   the first real salon — §6.5, last box.
3. **Would we know if it broke?** **Two surfaces of three** — this line said
   "Closed 2026-08-12" and over-claimed (corrected 2026-08-18 by verifying each
   surface against the deployed artifact rather than the source):
   - **backend — yes.** `SENTRY_DSN` is mounted on the serving revision with a
     real `RELEASE`, and production logs carry the request id that tags the event.
   - **web — yes.** The deployed bundle on `myweli.com` contains a live DSN and
     its own project id, with `environment=production` and the release set to the
     HEAD commit.
   - **app — wired, not yet proven in a store build.** `MOBILE_SENTRY_DSN`
     exists in Secret Manager (created 2026-08-18, its own Sentry project,
     distinct from the backend's and the web's), and `tool/release_build.sh`
     injects it as `--dart-define=SENTRY_DSN` — refusing to build if it is
     missing, malformed, or the backend's. What is still owed is not the DSN but
     a **signed build**: none exists yet (§6.2), so no store artifact has ever
     carried it (§5.2). *(2026-09-24: one exists — the Pro IPA, build 536,
     signed 2026-08-29 — but it is superseded by the App Store audit and was
     never uploaded as far as this repo records; the next one is a rebuild,
     §6.2.)*
     *(2026-10-22: Pro builds 551 to 587 have been signed and uploaded since;
     587 (0.0.1) is in App Review. `release_build.sh` built every one, so they
     carry the DSN; whether an event from a store build has reached Sentry is
     not recorded here.)*
     *(2026-11-03: Apple refused 587 on 2026-10-19 and its replacement, 698, on
     2026-11-03. The next build of 0.0.1, 719, was made the same night by the same
     script and carries the DSN (2 occurrences in the binary, compared without
     printing). It is uploaded, in TestFlight and attached to version 0.0.1. Not submitted on
     that date; on 2026-11-04 the API reads `WAITING_FOR_REVIEW`, submitted at 00:02:00 UTC:
     [design/app-review-round-2.md](design/app-review-round-2.md).)*
   Uptime checks on `/health` and a database-backed route are live and alerting
   to a human, verified against real probe data
   (§5.2, [design/observability-error-reporting.md](design/observability-error-reporting.md)).

This document is the answer to those three, plus the per-surface checklists.

---

## 1. How companies actually solve "we cannot test on production"

Two separate mechanisms, routinely confused. You need both.

### 1.1 Environments — *which backend and which data*

The standard is three, and the middle one is the one we do not have:

| Environment | Data | Who touches it | Purpose |
|---|---|---|---|
| **local** | mocks, or a throwaway Postgres in Docker | a developer | fast loops, no network |
| **staging** | **fake but realistic**, freely destroyable | developers, testers, automated e2e | the rehearsal — everything is tried here first |
| **production** | real customers, real money, real reputation | nobody, directly | the actual product |

The rule that makes staging worth having: **it must be the same *shape* as
production** — same migrations, same config keys, same storage layout — and
**never the same data**. A staging environment that has drifted structurally
tells you nothing; one that shares production's database is just production
with extra steps.

Concretely for us that means a second Cloud Run service, a second database, a
second set of R2 buckets and a second Firebase project. It is not free, and it
is the single highest-value thing to build before launch.

**Designed in detail in [design/infra-staging.md](design/infra-staging.md)** — **$13–17/month**. It was blocked on three code changes, all now landed (phase 1), plus six production bugs found while auditing the project ([design/infra-prod-hardening.md](design/infra-prod-hardening.md), phase 2). Among them the one that made §5.1 below *untickable*: `seedProvidersIfEmpty` was gated only on the `providers` table being empty, not on `ENV`, so purging the demo salons and deploying re-created them. **Fixed — the purge will now stick.** **Staging is now built and serving** (2026-08-16): its own Cloud Run service, Cloud SQL instance, secrets, PITR and alerting, deploying itself on every merge to `main`. *(2026-10-07: being retired for cost until the launch rehearsals — §0 item 2.)*

### 1.2 Pre-release distribution — *which build, in whose hands*

This is the part that surprises people coming from web: an app in the store
cannot be "deployed to a subset of users" the way a website can. The stores
provide separate **tracks** instead.

**iOS — TestFlight.** You upload a build; it goes to testers, not the public.
- *Internal testers* — up to 100 people on your team, **no review**, available
  in minutes. This is the day-to-day one.
- *External testers* — up to 10,000, needs a short review of the first build in
  a version. This is your beta.
- Builds expire after 90 days, which is a feature: it stops stale builds
  lingering.

**Android — Play Console tracks.** Same idea, four rungs:
`internal` (up to 100, minutes) → `closed` (alpha, invited) → `open` (beta,
public opt-in) → `production`. You promote a build up the ladder; the artifact
does not change.

### 1.3 The two axes are independent, and that is the point

A TestFlight build can point at **staging** or at **production**. You want both,
for different jobs:

| Build | Points at | Answers |
|---|---|---|
| dev / simulator | staging — *while staging is retired: the local backend* ([design/infra-staging.md](design/infra-staging.md) §2.2) | "does my feature work at all?" |
| TestFlight / internal track | **staging** — *while retired: production, there is nothing else* | "does it work on a real device, for someone who is not me?" |
| TestFlight / internal track | **production** | "is this exact artifact safe to release?" — the release candidate |
| store release | production | the public |

We already have the machinery for this: `--dart-define=API_BASE_URL=…` and the
`consumer`/`pro` flavours, and the staging backend to point at now exists
*(retired for cost from 2026-10-07 until the launch rehearsals — §0 item 2)*. What
is missing is a build actually pointed at it — no TestFlight or internal-track
build has been produced at all (§6.2, §6.3). *(2026-09-24: a signed Pro IPA
exists but was never uploaded; nothing is in TestFlight yet.)*
*(2026-10-22: Pro builds have gone through TestFlight since 555, on
2026-10-10 — every one pointed at production. A staging-pointed build still
does not exist.)*

### 1.4 The constraint that makes mobile different from web

**You cannot roll back an app release.** Web is a redeploy; a bad app version is
on people's phones until they choose to update, and some never will. Three
consequences, all of which change how we work:

- **The API must stay backward compatible.** Once v1.0 is installed, the backend
  serves v1.0 *forever* — or at least until we can prove nobody is on it. New
  fields are additive; removing or renaming one breaks phones we cannot reach.
  Database migrations follow the same discipline (expand → migrate → contract,
  never a destructive change in one step).
- **Staged rollout.** Play supports percentage rollouts (1% → 5% → 20% → 100%);
  the App Store has phased release over 7 days. Both let you halt. Use them, and
  watch the crash rate between steps — which requires §5.2. *(2026-10-28: on
  iOS, BACKLOG B0.7's three issue alerts watch it —
  [observability §8.3](design/observability-error-reporting.md).)*
  *(2026-12-22: the « new issue » one covers a single release, the highest
  version Sentry knows, and had been silent since it was made; during a
  rollout, also read the release's own count of new issues, §8.3.)*
  *(2026-12-22: on Play, percentages exist for updates only. An app's first
  release goes to everyone at once, in the countries chosen
  ([android-play-release.md](design/android-play-release.md) §8).)*
- **A forced-upgrade path.** A minimum-supported-version check the app honours,
  so that when we *must* retire an old client we can tell it to update rather
  than serve it something it will mishandle. **This is built** (§5.3); what is
  still owed is the iOS `updateUrl`, which stays NULL until the App Store listing
  exists.
  *(2026-10-22: the listing exists — Apple ID 6805272779; setting the URL is
  BACKLOG B0.5.)* *(2026-11-10: set after the release and read back — §5.3.)*

### 1.5 Feature flags — deploying without exposing

Shipping code to production and *enabling* it are separate acts. `FeatureFlags`
already exists in the app and is used this way (`futureProviderFeatures`,
`appleSignIn`). Post-launch this becomes the normal way to work: merge early,
behind a flag, off; enable for ourselves; then everyone. It also gives a kill
switch that does not need a store release — which, per §1.4, is the only kind of
switch that works quickly on mobile.

**Before turning `futureProviderFeatures` on** (the V2/V3 Pro screens), settle
what was decided while they slept:
- **The « Rapports » chart counts « Total réalisé »** — completed bookings, the
  « Revenus » screen's word — not « Revenus prévus » (decision 30,
  [product-questions-batch8.md](design/product-questions-batch8.md) §2.4). Its
  figures are written by hand today.

---

## 2. What we already have, honestly assessed

Not everything is missing. Worth being precise so we build what is actually
absent:

> **This table is an INDEX, not a status board.** It used to carry a `State`
> column, and that column is why `Crash / error reporting` could read
> « three of three wired and proven » while the checkbox eleven hundred lines
> away read « two of the three are now live », and why `Forced upgrade` read
> « ❌ nothing » about a gate that had been built, shipped and tested. Two
> hand-maintained copies of one fact disagree; it is only a question of when.
>
> The checkbox is now the single place the answer lives. This tells you which
> one to read.

| Capability | Where the answer lives |
|---|---|
| Per-PR web previews | §5.4 |
| Backend `ENV` seam | §1.1 — background capability, not a launch gate |
| App environment switch | §1.1 — background capability, not a launch gate |
| Flavours (consumer/pro, both platforms) | §1.2 — background capability, not a launch gate |
| CI: analyze, unit, widget, golden, e2e, APK size, secret scan, funnel smoke | §7, and `.github/workflows/ci.yml` |
| Release signing + store prep | §6.2 (iOS) and §6.3 (Android) |
| **Staging environment** | §4 — "A staging environment exists" |
| **Crash / error reporting** | §5.2 — four boxes, and §4 — "Crash reporting and error tracking" |
| **Uptime alerting** | §4 — "Uptime alerting on `api.myweli.com`" |
| **Outbound-email alerting** | §4 — "Outbound-email alerting" |
| **Forced upgrade** | §5.3 — three boxes, plus the iOS `updateUrl` (set 2026-11-10) |
| **Production data hygiene** | §4 — "Production contains no seeded/demo data" |
| **Backup / restore rehearsal** | §5.5, and §4 — "A database restore has actually been performed" |

---

## 3. Launch order, and why

**Web → iOS → Android.**

- **Web first** because it is the only surface we can fix in minutes. Every
  early mistake — copy, pricing, a broken funnel — is a redeploy rather than a
  store review. It also lets real salons and clients use the product while the
  app is still in TestFlight, so the app launches into something that already
  works.
- **iOS second** because it is furthest along (account exists, signing prepared)
  and because App Store review is the slower gate — starting it while web is
  live costs nothing. *This line used to say "Sign in with Apple working"; it is
  not *proven*, because no signed build exists (2026-09-24: one exists, with
  the entitlement baked in, but Sign in with Apple has never been exercised on
  a device — §6.2). *(2026-10-22: signed builds 551–587 exist; Sign in
  with Apple has still not been exercised on a device — BACKLOG B0.2.)* The entitlement itself is
  in **both** files — `Runner.entitlements` and `RunnerRelease.entitlements`,
  pinned by `mobile/test/infra/ios_entitlements_test.dart` — since 2026-08-18.
  This line said « the entitlement is absent » for four days after it landed.*
- **Android last.** It has the most outstanding work (no keystore, no Play
  account, R8 unproven) and the widest device variance, which is where the
  reference low-end Android in ROADMAP §6 has to be honoured.
  *(2026-11-11: two of those three were out of date. The upload key and both
  Play Console records, under Play App Signing, exist since 2026-08-26. R8 runs
  in release builds: Flutter's Gradle plugin enables it unless told otherwise.
  What
  remains is [design/android-play-release.md](design/android-play-release.md),
  approved that day as decisions 110–115.)*

Each surface has a hard prerequisite: **the one before it is live and stable for
at least a week**, with §5.2's monitoring proving it rather than our impression.

**Owner decision, 2026-09-24 — the Pro app goes to the Apple App Store
first.** The order above is kept as the history of the reasoning, and it
still governs the **public release**; what changes is when the Apple work
starts. Concretely:

- **Now:** TestFlight and App Review for **MyWeli Pro** (`com.myweli.pro`).
  Review is the slow gate, so it starts before web is proven, not after.
- **Not now:** pressing « Release ». The version is set to *manual release*,
  and it waits for production to be restored and stable — the gate this
  section already states.
- **Not even the submission while production is down.** App Review signs in
  with the demo account against `api.myweli.com` (guideline 2.1), so the
  outage (billing disabled by 2026-09-16, both databases suspended on
  2026-09-23) blocks the submission itself; only the upload and internal TestFlight can precede it.
  *(2026-10-22: billing reopened on 2026-10-06 and production was restored;
  build 587 was submitted and is in App Review, its release set to manual —
  BACKLOG B0.1.)*
  *(2026-11-03: Apple refused 587 on 2026-10-19 and 698 on 2026-11-03; the next
  submission waits on the owner — [design/app-review-round-2.md](design/app-review-round-2.md) §12.)*
  *(2026-11-04: resubmitted at 00:02:00 UTC with build 719, in review; the release stays manual and stays behind this section.)*
- The consumer app and Android keep their places in the order.

The form-by-form packet, the rebuild commands and the owner's ordered
checklist are [design/app-store-forms.md](design/app-store-forms.md).

---

## 4. Before ANY launch — the shared gate

These block everything. None is surface-specific.

- [x] **Staging exists** and the full funnel has been rehearsed on it end to
      end. **Done 2026-08-18 — 47/47 assertions**, against
      `myweli-api-staging-00014-v6h`: sign-in, salon registration, the go-live
      gate, booking, the pro accepting, cancellation, suspension and every
      refusal in BACKEND.md §5's required list.
      **It had never been run there, and that hid three things:**
      - the harness needed `SMOKE_OTP_SECRET` mounted on staging, since closing
        the `devCode` echo took away its old way in;
      - two assertions were about the **dev fixture**, not the platform — a
        seeded catalogue that only `Env.dev` has, and a `cdn.stub` gallery URL
        that only an empty origin allowlist accepts. Both would have failed
        against production too;
      - the gallery now **uploads for real** (presign → PUT → promote), which
        makes this the first thing in the repo to exercise **R2 end to end**.
      The web half still needs §5.4's preview — which is done, so the remaining
      web rehearsal is a manual walk.
- [x] **Production contains no seeded/demo data** (§5.1). **Closed 2026-08-18**,
      in two halves a month apart.
      - **Demo salons** — purged 2026-08-12 and still gone: `/providers` →
        `total: 0`, with the `ENV` gate that makes it stick in the deployed
        image.
      - **Smoke-test residue** — the Q1b seam ran against production on
        2026-08-06 (production logs show the `SMOKE_OTP_SECRET is set` warning
        and three `POST /auth/email/otp/verify → 200`), and
        [design/backend-q1b-smoke-seam.md](design/backend-q1b-smoke-seam.md) §7's
        "purge by identity suffix" was never run. Erased 2026-08-18 through the
        new `DELETE /admin/users/{id}/erase`, so the tested cascade ran instead
        of hand-written SQL. Verified: **5 → 2 users**, three `user.erase` audit
        rows, and a repeat call returns 404 rather than crashing.
      - **The count in this line was wrong, and it mattered.** It said "the ~5
        `users` rows the PITR restore found", equating the residue with the whole
        table. Two of those five are the owner's own sign-ins — one Google, one
        Apple — so purging "the 5" would have deleted them. Reading the table
        before deleting from it is the only reason that did not happen, and it is
        the reason this checklist now records **what was verified**, not what was
        remembered.
- [ ] **Crash reporting and error tracking** are live on backend, web and app,
      and have been *proven* by deliberately triggering an error and seeing it
      arrive. **The code is done on all three surfaces and is inert**: create the
      Sentry org and three projects, set the DSNs, then prove it. Until that
      happens this box is not merely unticked — it is untestable, and a
      dashboard that has never received an event is indistinguishable from one
      that is not wired up. **Updated 2026-08-22: all three are wired.** This line said « two of the
      three are now live … what remains is the mobile project and DSN » for four
      days after that DSN landed: it has been in Secret Manager since
      2026-08-18, and `tool/release_build.sh` refuses to build without it. **The
      blocker is not the DSN — it is that no signed build exists**, so the app
      half cannot be proven where it has to be. *(2026-09-24: a signed Pro IPA
      exists but has never run in anyone's hands, so no mobile event has been
      seen from a store build; and while the billing account is closed the
      script cannot read the DSN at all.)* *(2026-10-22: billing is restored and
      signed builds exist; the app half now waits on BACKLOG B0.7 — sessions
      are off, so a crash-free rate has nothing to measure.)* *(2026-10-28: B0.7
      done — three issue alerts on `production`, observability §8.3.)* Whether the *web* trigger was
      seen in the Sentry dashboard is recorded twice in this document with
      opposite answers (§5.2 names an issue id; §8 says it never happened):
      **UNVERIFIED from this repo** — only the Sentry UI settles it.
- [x] **Outbound-email alerting.** Done 2026-08-19 — two Cloud Monitoring
      policies on the send budget, **both watched fire** against staging rather
      than assumed. *Added as a box on 2026-08-22: it was claimed in §2's table
      and tracked by no checkbox, which is exactly the Cloudflare Access failure
      this document diagnoses in §4 — "this file did not track it at all, so an
      unverified assumption spent months doing load-bearing work."*
- [x] **Uptime alerting** on `api.myweli.com` reaching a human. Done
      2026-08-12 — and on **two** paths, not one: `/health` never touches the
      database, so a check on it alone would miss the outage where the service
      is up and useless.
- [x] **A database restore has actually been performed.** Done 2026-08-12 by
      cloning to a point six minutes before the demo-salon purge: the clone came
      back holding all four salons — data production no longer has. **~23
      minutes** end to end, which is the number to plan an incident around
      (§8 of the hardening doc).
- [x] **Secrets: the exposure question asked and answered** (2026-08-21) — the
      box used to say "rotated", and rotating everything on a hunch would have
      ticked it without learning anything. What it needed was evidence, and
      three concrete defects turned up instead.
      - **Git history scanned, not just the working tree.** CI ran
        `gitleaks detect --no-git`, which reads the checked-out files and
        **never one historical commit** — so 25 green runs answered a narrower
        question than the box asks. Now scanned with full history
        (`fetch-depth: 0`, no `--no-git`): **no leaks**, over a walk containing
        main's full **491-commit (470 when written)** history. The printed count varies with how
        many refs the checkout holds — gitleaks walks all of them, so CI said
        496 and a 16-branch working copy said 548; the coverage is the
        evidence, not the number. Proven to
        discriminate by committing a fake AWS/GitHub-shaped credential and
        removing it in the next commit — the old form saw nothing wrong with a
        clean HEAD, the new form found it. The probe commits were then dropped
        from the branch.
      - **`SMOKE_OTP_SECRET` deleted.** A live **OTP-disclosure** secret in
        production, mounted by **nothing** — `service_files_test.dart` (the assertion moved when the file grew; find it
        by name, not by line — a line-number citation into code rots silently,
        and this one already had)
        asserts production must not carry it, and staging reads its own
        `STAGING_SMOKE_OTP_SECRET`. Before deleting: the serving revision was
        checked for the mount (absent) and the boot log for the `is set`
        warning (last seen **2026-08-06**, the cutover — and the filter was
        proven able to find those, so the silence since is evidence rather than
        an empty query). Disabled, production verified healthy, then destroyed.
      - **The admin credential could not be rotated at all.** `ADMIN_PASSWORD`
        is mounted and documented as the staff login, but `ensureSeedAdmin` is
        **insert-only** — on any database that already holds the admin the
        value is read and **discarded**. Changing the secret and redeploying
        looks exactly like a rotation and changes nothing, which is how this
        box could have gone green over a password that never moved. Fixed the
        durable way rather than by patching the seeder (overwriting at boot
        would mean anyone who can set an env var owns the account): an
        authenticated `POST /admin/auth/password`, the seed made explicitly
        bootstrap-only in code **and audible at boot**, and the docs corrected.
        [design/backend-admin-password-change.md](design/backend-admin-password-change.md)
      - **And then actually rotated — 2026-08-21, through the route.** The
        mechanism shipping is not the same as the credential moving, and this
        box would have been a lie until it did. Verified in **both** directions,
        which is the check the old « rotation » could never have survived:

        ```
          login with the CURRENT password -> 200   (proved before changing anything)
          POST /admin/auth/password       -> 204
          login with the NEW password     -> 200
          login with the OLD password     -> 401   <- the point
        ```

        The audit row is exactly what it should be: `admin.password_changed`,
        actor equal to target, metadata `{"refreshTokensRevoked": true}`, **no
        bcrypt prefix anywhere in it**, 275 characters end to end. And the boot
        log carries the notice that made the old no-op visible —
        `NOTICE: ADMIN_PASSWORD was NOT applied — an admin already exists`.

        The new value was written to Secret Manager **before** the rotation, so
        a mid-flight failure could not lose it, and version 1 — the 2026-08-06
        cutover password — is now **disabled**, so a rebuilt database cannot come
        up holding it. No password passed through a transcript: the script read
        from Secret Manager and printed status codes only.
      - **One was exercised for real earlier**: `CRON_SECRET` was printed into a
        working transcript on 2026-08-18 and **deleted** rather than rotated,
        because the header it authenticated had just been retired
        ([design/infra-cron-oidc-evidence.md](design/infra-cron-oidc-evidence.md) §8).
      - **The two items that were named and not built, now built (2026-08-21).**
        A re-audit found both still open after the box was ticked. `gitleaks`
        cannot silently narrow again: `ci_secret_scan_test.dart` asserts
        `fetch-depth: 0` is present and `--no-git` is absent, finds the job by
        what it RUNS rather than by name, and checks the step cannot be made
        non-blocking — four mutations watched red. And `changePassword` finally
        has **Postgres-backed** coverage: the production claim that every refresh
        token is revoked in the same transaction as the hash update was asserted
        only against an in-memory double, whose revocation is a
        `removeWhere` on a map rather than the `DELETE` that actually runs.
        Three mutations watched red against a real database.

        The scan test caught a defect **in itself** while being written: it
        matched `gitleaks` inside a `run:` block's COMMENTS and selected the
        wrong job entirely. That is the third time in this repo a check has
        matched a string present only in a comment.

      - **Still owner-only, and deliberately not done blind:** narrowing
        `CLOUDFLARE_API_TOKEN` (a Pages:Edit GitHub Actions secret from
        2026-06-29, the oldest credential in the system, and one a Secret
        Manager sweep misses entirely). No evidence it leaked; the argument for
        touching it is age and scope, not exposure.
- [ ] **Legal pages live and accurate** — CGU, privacy policy, mentions légales
      (the RCCM line is still "not registered"; that must be true or updated).
      **The privacy policy is live and contains two false statements** (found
      2026-08-18 by reading the deployed page and the deployed bundle side by
      side). Both were true when written and were made false by later changes,
      which is exactly why "accurate" needs re-checking rather than remembering:
      1. « aucun rapport de plantage tiers — pas de Sentry, pas de Crashlytics »
         — the bundle served from `myweli.com` posts to `ingest.de.sentry.io`.
      2. « aucun journal applicatif : notre serveur n'enregistre ni votre
         adresse IP, ni votre navigateur, ni le détail de vos requêtes » —
         Cloud Run logs all three on every request.
      A privacy policy is a **representation to users and to the App Store**;
      a false one is not a documentation bug. Corrected in the same change that
      found it.
      **It happened a second time, on the same subject, 2026-08-20.** The page
      said « nous n’envoyons **aucun** rapport à Sentry lorsque rien n’a échoué »
      and « aucun outil de mesure d’audience ». Measured on the deployed site: a
      clean load with no error sent **three session envelopes** carrying the
      session id, the release and the full user-agent, plus the IP at the network
      layer — `browserSessionIntegration` is Sentry Release Health, which counts
      sessions and users. Two further claims failed at once: Google’s sign-in
      script sets a **JS-readable** third-party `g_state` cookie before any
      sign-in, against « deux cookies », « inaccessibles au JavaScript » and
      « limités à notre site ».
      **The guard written after the first incident could not catch the second**,
      and not by accident: its own comment records that a broader version
      "failed on a sentence that is true", so it was scoped to exempt that
      sentence — resolving an ambiguity by assuming instead of measuring. It is
      also source-level, and **both** failures lived in the served bundle.
      Replaced by `web/tool/check-privacy-promise.spec.ts`, which runs against a
      **deployed** url, carries a control asserting the SDK is actually live so
      it cannot pass vacuously, and was **watched failing against production**
      before the fix shipped. The French copy review is still owed and now has a
      home: §8.1.

      **A THIRD time, and this one was the fix's own doing (2026-08-21).** The
      remedy for the `g_state` incident above was written as a *rewrite of the
      sentence* rather than a change to the software — which inverts this plan's
      opening instruction, and did not even work: the reworded page still
      justified having no consent banner with « tout ce qui précède est
      strictement nécessaire », while the Google script kept loading at mount.
      Measured on production, zero interaction, with `/` as the control:
      `/connexion` fetched `accounts.google.com` and `fonts.gstatic.com` and
      carried `g_state`.

      **Fixed in the software this time.** `GoogleSignInButton` renders our own
      facade at first paint and loads GSI only on the visitor's tap; verified
      live afterwards — every sign-in route reports no third-party host and no
      cookie on a cold load, with the tap as the control proving the button is
      not merely dead. Two follow-ons came out of it: the shared `loadScript`
      helper **hung on the second tap after a failed load**, which would have
      left the sign-in card looking alive and doing nothing (fixed, with the
      shipped bug mutated back and watched fail); and `/pro/inscription` was
      fetching a flag SVG from **GitHub Pages** on load — an undisclosed third
      party — now self-hosted.

      **And a fourth, 2026-08-22, found by audit rather than by the page
      changing:** the cookies section named Google as « la seule chose qui ne
      vienne pas de nous », which was never true — « Continuer avec Apple »
      loads a script from `appleid.cdn-apple.com` on the same terms. Apple is
      now described rather than counted.

      **The pattern is the point.** Four incidents, all on the same page, none
      found by a user and none by the guard written after the previous one. What
      caught the third and fourth was auditing the deployed artifact against the
      plan rather than reading the source.
- [x] **A support channel exists** and someone is behind it (WhatsApp per the
      product's context). **Checked 2026-10-28 — e-mail, not WhatsApp**
      (messaging waits on company registration):
      - **The page:** `https://myweli.com/support` answers 200, and its only
        contact is `support@myweli.com`.
      - **The address exists:** myweli.com's Microsoft 365 mail server accepts
        it (`250`) and rejects a made-up address (`550 5.4.1`).
      - **Someone reads it:** the owner's test e-mail arrived where they read
        mail (owner-reported).
      - **2026-11-17, a mailbox of its own** (owner-reported): `support@myweli.com`
        is a Microsoft 365 shared mailbox, and answers leave from it; until then it
        was an extra address on the owner's mailbox, so answers left from the
        owner's own address. Apple's relay delivers it to hidden addresses
        (DEPLOYMENT.md, « Effacer un compte Pro sur demande au support », 10.1).
      - BACKLOG batch 10.
- [x] **Rate limiting** verified on the auth and booking routes against a real
      hostile pattern, not a unit test. **All three probed against deployed
      environments, each with its control** — see the bullets below. The separate
      line that follows tracks *deployed*, a different claim, and is now ticked too. **Measured 2026-08-18 — it failed, and
      is now closed in three layers**
      ([design/backend-rate-limiting.md](design/backend-rate-limiting.md) ·
      [design/backend-identity-rate-limits.md](design/backend-identity-rate-limits.md)).
      - **Holds:** brute-forcing one identity stops at 5 wrong codes
        (`otp_locked`); resending stops at 4 (`otp_resend_limit`). Both live in
        Postgres, so they hold across instances.
      - **Did not exist when measured:** any per-IP limit, anywhere — not in
        the app, not at the load balancer. Measured: **60/60 accepted, 23 OTP
        requests per second from one client**, simply by rotating the
        identifier. And **100/100** unauthenticated reads at 42 req/s. Past
        tense rather than deleted: the measurement is why everything below
        exists.
      - On production that is **23 real emails a second** from
        `no-reply@myweli.com` to addresses an attacker chooses — a
        deliverability attack on the launch domain, not a billing one.
      - **Layer 1 is live and observed refusing, 2026-08-18.** Cloud Armor on
        `myweli-api-backend`, 10/min per IP on `/auth/*`. Verified **on
        production, in both directions**: an 18-request burst gave `202 ×10`
        then `429 ×8`, and the control burst on `/providers` gave `200 ×18` —
        so the rule refuses what it should and nothing else. 23/second
        unbounded became 10/minute: a 99.3% reduction.
        **It needed ~7 minutes to propagate.** A burst 2 minutes after
        attaching passed 18/18, which is indistinguishable from a rule whose
        expression never matches — worth knowing before concluding one is
        broken.
      - **Enforced rather than previewed, deliberately.** Preview calibrates
        against real traffic and there is none: 2 users (both the owner's), 0
        providers, 0 bookings, and 37 `/auth/*` requests in seven days, most of
        them these probes. Preview would have learnt nothing while the hole
        stayed open. Revisit the threshold when real traffic exists — shared
        NAT in a salon is the false-positive risk, and it is a risk about a
        future with users.
      - **Layer 2** (the per-IP app-level limiter) still enforces nothing,
        pending the `X-Forwarded-For` measurement in
        [design/backend-rate-limiting.md](design/backend-rate-limiting.md) §4.
        It still owes the **anonymous** surface — the 100/100 reads above — and
        layer 3 cannot touch those, because there is no identity to key on.
        **2026-09 — layer 1 moves and layer 2 finally enforces (built, rollout
        pending).** Cloud Armor and the load balancer are being retired for
        cost ([design/infra-cloudflare-front-door.md](design/infra-cloudflare-front-door.md)
        §9; they serve until `infra/gcp/71-retire-load-balancer.sh` runs): the
        edge becomes a Cloudflare free-plan rule (per IP, 10 per 10 s), and the
        10/min per IP on `/auth/*` + `/admin/auth/*` lives **in the app**,
        keyed on `CF-Connecting-IP` read only behind the origin gate — verified
        by construction, which is what the §4 measurement was for. The
        anonymous-read surface is still unbounded. To be proven on the live
        path by `infra/gcp/72-verify-front-door.sh` before the load balancer
        goes. **2026-10-07: live and proven** — `72` green on the live path
        (from one address: 10 accepted, then 5 × 429 `rate_limited` in the
        app's JSON envelope), the edge rule accepted by the Free plan, and only
        then the load balancer and Cloud Armor deleted (spec §9.4). The
        anonymous-read surface is still unbounded.
      - **The ADMIN surface was covered by none of the layers, and the reason
        recorded for that was false** (2026-08-19).
        [design/backend-rate-limiting.md](design/backend-rate-limiting.md) left
        `LoginThrottle` in memory because admin login *"sits behind Cloudflare
        Access."* Wrong twice: **no evidence Access is configured anywhere** —
        every mention in the repo is an unexecuted instruction, and this file mentioned it **zero** times at the time, so nothing tracked it
        (there is a box for it now) — and even configured
        it would front `admin.myweli.com` on Pages, while the API is
        `api.myweli.com`, kept **DNS-only on purpose** so Google can validate
        the managed certificate, so Cloudflare is not in the request path
        *(true until the 2026-09 front door puts Cloudflare in the path)*.
        Layer 1's rule matches `/auth/`, which `/admin/auth/login` does not. The
        effective bound was **~20 guesses per 15 minutes, reset by any cold
        start**, on the account that bypasses every tenant boundary. The lockout
        now lives in Postgres
        ([design/backend-admin-login-throttle.md](design/backend-admin-login-throttle.md)).
        **Layer 1 now covers it, applied and measured 2026-08-19** — before:
        `401 ×15` (unbounded); after: `401 ×10` then `429 ×5`; control: 15 ×
        `/health` → `200 ×15`. Addresses rotated on every request, because the
        app itself returns 429 for `locked_out` at five failures and a repeated
        address would have measured the wrong refusal. The 429s carry Cloud
        Armor's HTML page, not the app's JSON envelope.
        **And layer 1 now covers it too** (2026-08-19):
        `infra/gcp/89-admin-auth-rate-limit.sh` adds a rule at priority 1100 for
        `startsWith('/admin/auth/')`, 10/min per IP — scoped to the login rather
        than all of `/admin/`, because a rule over the whole console would
        throttle ordinary paginated reads and the team plausibly shares one
        address.
        **Closed 2026-08-19**, measured against production in three
        directions: before the rule, 15 admin logins → `401 ×15` (unbounded);
        after, `401 ×10` then `429 ×5`; control, 15 × `/health` → `200 ×15`.
        Addresses rotated per request, because the app itself returns 429 for
        `locked_out` at five failures and a repeated address would have measured
        the wrong refusal.
      - **Layer 3 is live: per-identity limits on booking, review submission and
        upload signing** (2026-08-19). Keyed on the JWT-verified `sub`, so
        nobody can choose another's key and there was nothing to measure first —
        which is precisely why this could ship enforcing while layer 2 cannot.
        Booking 10/hour, review submission 5, signing 10–60 by purpose; refusal
        is `rate_limited` at **429**. Design:
        [design/backend-identity-rate-limits.md](design/backend-identity-rate-limits.md).
        **Probed against the deployed staging service, 2026-08-19**, with two
        real tokens minted through the Q1b seam:

        | | |
        |---|---|
        | identity A, 13 × `POST /appointments` | `404 ×10` then **`429 ×3`**, body `{"error":"rate_limited"}` |
        | **control** — identity B, same window | `404 ×5`, `provider_not_found` — untouched |
        | A once more | still `429` — not an artefact of ordering |

        Without the control a burst of 429s is equally consistent with having
        broken booking for everyone, which is the whole reason the box demanded
        a hostile pattern rather than a unit test.
        **Production is OBSERVED rather than probed, and deliberately so.** The
        probe needs a token, the only way to mint one without a real account is
        the Q1b seam, and that seam is absent from production on purpose — a
        standing disclosure path on the real thing is a permanent invitation.
        Reintroducing it to make testing easier would trade a security property
        for evidence. So `allowUnderLimit` logs every refusal and
        `infra/gcp/92-identity-limit-alert.sh` alerts on it: behaviour proven on
        staging, the artifact proven identical by digest, and presence proven the
        moment the limit acts.
        **And it demonstrates "count attempts, not successes" on the real
        service**: every one of those bookings *failed* with
        `provider_not_found`, and consumed budget anyway. An attacker chooses
        whether their attempt succeeds, so they must not choose whether they are
        counted. The 429 also arrives through `POST /appointments`' own bespoke
        switch — the arm that would have shipped as a 400 had the status mapping
        not been written before the emitter existed.
      - **WHAT CLOSED IT.** The box asks for a real hostile pattern, **not a
        unit test**, and for a long time only the auth half had one: Cloud Armor
        probed on production in both directions, with a control. The booking half
        was unit and handler tests, and ticking on those would have been exactly
        the defect this document keeps finding. Closed 2026-08-19 against the
        deployed **staging** service: a real access token, `POST /appointments`
        looped past the ceiling, the 429 observed — **and the control run**, a
        second identity still answering in the same window. Without that control
        a burst of 429s is equally consistent with having broken booking for
        everyone.
      - **THE OBSERVABILITY HALF WAS ASSERTED BEFORE IT WAS TRUE.** This box
        claimed production was observed *"the moment the limit acts"* on
        2026-08-19. It was not: the emitter shipped in `#445`, which merged
        **after** that day's production deploy, so production ran a commit
        without the log line while the alert filtered for it — a check that could
        not fire, on the one surface it was built for. True since `94973a7`
        (revision `myweli-api-00023-hxm`) on 2026-08-20. Full account in
        `docs/ROADMAP.md`.
- [x] **Cloudflare Access is configured on the `myweli-admin` Pages project.**
      **Verified 2026-08-19 by fetching it**, which is the only thing that could
      settle it: an anonymous `GET https://admin.myweli.com` redirects to
      `blue-base-1ad1.cloudflareaccess.com/cdn-cgi/access/login/admin.myweli.com`
      and serves *"Sign in ・ Cloudflare Access"*. It works.
      **Ticked late, and the delay is the point.** Three files asserted it as
      settled fact (`DEPLOYMENT.md` §"Restrict", `deploy-admin.yml:8,24`, and —
      until 2026-08-19 — `design/backend-rate-limiting.md`, where it was the
      stated reason for leaving the admin lockout in memory), and none of them
      was evidence. This file did not track it at all. So an unverified
      assumption spent months doing load-bearing work, and when it was finally
      checked it turned out to be **true** — which is the outcome that teaches
      the least and costs the most, because nothing distinguishes a lucky
      assumption from a checked one until someone looks.
      **It protects the console UI only**, and that is measured too: an
      anonymous `POST https://api.myweli.com/admin/auth/login` answers `401`
      **directly**, no redirect. So this box does **not** close the admin half
      of the rate-limiting box above — different origin, different provider,
      and `api.myweli.com` was deliberately DNS-only so Google could validate
      its certificate *(proxied once the 2026-09 front door lands; Access
      still fronts only the console)*.
      **It covered the custom domain only, until 2026-11-13.** Checked while
      deploying the console that day: an anonymous
      `GET https://myweli-admin.pages.dev/main.dart.js` answered `200` with
      the whole bundle (5.17 MB), and so did every deploy's preview address.
      Nobody could sign in from there (the API's preflight for that origin
      carries no `Access-Control-Allow-Origin`), but the console's code and its
      admin routes were public. On the owner's yes, the Access application
      « Myweli Admin » gained `myweli-admin.pages.dev` and
      `*.myweli-admin.pages.dev`. Read back the same day, anonymously: all
      three hostnames, `main.dart.js` and the preview
      `3749e1e1.myweli-admin.pages.dev` included, answer `302` to
      `blue-base-1ad1.cloudflareaccess.com/cdn-cgi/access/login/<host>`. The
      first fetch right after saving still answered `200`; the change took
      about a minute to reach the edge.
      **Re-checked every morning, from the first scheduled run after its
      merge,** by the `access` job of `production-checks.yml`
      (`infra/cloudflare/98-verify-console-access.sh`,
      `docs/design/infra-console-access-check.md`): the three hostnames, at
      `/` and at `/main.dart.js`, must each redirect to the Access sign-in for
      that hostname, or the alarm issue opens.

- [x] **The per-identity limits are deployed to PRODUCTION.** **Enforcing since
      2026-08-19** — revision `myweli-api-00022-t9x`, commit `34d55c0`, which
      contains #438 and migration `0034_identity_rate_limits`. **Their instrument
      followed on 2026-08-20** — revision `myweli-api-00023-hxm`, commit
      `94973a7`, digest `sha256:844de7f5…`, byte-identical to the image staging
      had been running and promoted by `image_tag` rather than rebuilt. Kept as
      its own line because *verified* and *deployed* are different claims, and
      collapsing them is how a green box comes to describe something nobody is
      running — which is exactly what happened to the observability half of the
      box above, for about two hours, and this line is how it was caught.

- [ ] **The funnel has been walked by a person who did not build it**, on a real
      phone, on a real Ivorian network.

---

## 5. The specific gaps, with what to do

### 5.1 Production was serving fictional salons — **purged 2026-08-12**

*Written in the present tense until 2026-08-22, four days after it was fixed.
That is the defect this document keeps recording about itself, and it had it in
three more places at once — see §5.2 and §5.3.*

`GET https://api.myweli.com/providers` **used to return** `provider3`
« Barber King », « Beauté Divine », « Élégance Coiffure », « Nails & Co » —
`seedProviders` from `providers_repository.dart`, complete with invented ratings
and review counts. It now returns `total: 0`. The seed data itself still lives
in `backend/lib/src/providers_repository.dart`, correctly: it is `Env.dev`-gated
and is what the test suite runs against.

This is fine today (no users) and unacceptable at launch: a marketplace whose
listings are fabricated is a trust problem and, with invented review counts,
arguably a consumer-protection one.

- [x] Seeding runs **only** when `ENV != prod`, enforced in code rather than by
      remembering. **Done** — two independent gates: the call site
      (`dependencies.dart` `if (_env == Env.dev)`) and `seedProvidersIfEmpty`
      itself, which throws before any query for anything but `dev`. Pinned by
      `backend/test/db/seed_gate_test.dart`, and the commit is an ancestor of the
      serving revision.
- [x] Production database purged of seed rows before the first real salon.
      **Done 2026-08-12** and still true four revisions later: `/providers` →
      `total: 0`, and the seed ids/slugs 404. (Test-account residue is a
      separate item — see §4.)
- [ ] The `asset:` image convention retired for real salons — they upload to R2
      (the convention exists only to serve the demo set; see §21 row 90).
      **Nothing enforces it**: `asset:` is still accepted by the gallery origin
      allowlist in every environment. It holds today only because no real salon
      has uploaded yet. Gate it on `Env.dev` and add a test that a
      prod-configured gallery PUT rejects an `asset:` URL.

### 5.2 We would not have known if it broke — **wired on all three surfaces**

*This paragraph read « **No Crashlytics, Sentry, or equivalent anywhere** » until
2026-08-22, with three ticked boxes beneath it saying otherwise. It is the same
sentence that made the published privacy policy false **twice** (§4, the legal
box), which is why it is corrected here rather than deleted: the wording is the
hazard, not just the fact.*

Sentry now ships on all three surfaces — `mobile/pubspec.yaml`
(`sentry_flutter`), `backend/pubspec.yaml` (`sentry`), `web/package.json`
(`@sentry/nextjs`). Before that, a crash on a user's phone was invisible to us
forever and a 500 in the backend existed only in Cloud Run logs nobody was
watching. What remains is proof on a **signed** build, not wiring — see the
boxes below.

- [x] **App**: Sentry on both flavours, with the release version attached.
      **Done 2026-08-18.** The `myweli-app` project exists, its DSN is in
      Secret Manager as `MOBILE_SENTRY_DSN` (verified distinct from the backend
      and web projects), and `tool/release_build.sh` injects it — refusing to
      build if it is missing, malformed or the backend's. The release string is
      the SDK's own `package@version+build`, which is the build number §1.4's
      staged rollout is watched on and the same one the version gate compares.
- [x] **Backend**: structured error reporting to the same place, with the
      request id already in the logs. **Done** — verified on the serving
      revision, not in source: `SENTRY_DSN` mounted, `RELEASE` a real short SHA,
      and production logs show `unhandled_route_error request_id=… method=… path=…`
      with the same id tagged on the event.
- [x] **Web**: browser error reporting. **Done** — verified in the *deployed*
      bundle on `myweli.com`, which carries its own DSN, `environment=production`
      and `release=<HEAD sha>`; error boundaries and scrubbing are in
      `app/error.tsx`, `app/global-error.tsx`, `lib/sentry-scrub.ts`.
- [x] **Prove it**: trigger one real error per surface and watch it arrive.
      **Three of three, all seen in the dashboard.**
      - **Web — transmitted and accepted 2026-08-20, against production.** A
        deliberate uncaught error on `myweli.com`, thrown from a `setTimeout` so
        it travels `window.onerror` → the Sentry global handler → `scrubEvent` →
        the transport, **not** the SDK's capture API — which would prove only
        that a function works, not that a real break is reported. Evidence, in
        order: the error object came back carrying Sentry's own
        `__sentry_captured__: true`; Resource Timing recorded **7 envelope POSTs**
        to `o4511899558281216.ingest.de.sentry.io/api/4511899664318544/envelope/`;
        every one returned **HTTP 200**. Search Sentry for
        `MYWELI_WEB_SENTRY_PROOF` to see them.
        **The oracle nearly lied, and that is worth recording.** A patched
        `window.fetch` plus the browser's own network recorder both showed
        *nothing* — `patchedFetchSaw: 0` against seven real requests — because
        the Sentry transport caches a native `fetch` at init precisely to dodge
        app-level instrumentation. On that evidence alone the honest-looking
        conclusion was "web crash reporting is broken", and it was wrong. Only
        Resource Timing, which sees every request however it was made,
        discriminated.
        **Confirmed in the Sentry UI, 2026-08-20** — issue `141896043` in
        `myweli-web` (project `4511899664318544`), 3 events. Two tags in it prove
        more than the transmission did:
        `mechanism: auto.browser.browserapierrors.setTimeout` and `handled: no`.
        That is Sentry's own record that the event arrived through the automatic
        global instrumentation as an **unhandled** error — the path a real crash
        takes — and not through a manual `capture` call. `environment:
        production` and a real `release` confirm the deployed bundle's config
        alongside it.
      - **App — done 2026-08-18, on a real iPhone.** A deliberate uncaught error
        in a `--release` build arrived in `myweli-app` carrying
        `logger_message: Uncaught zone error` — the proof it travelled the path
        a real crash takes (`runZonedGuarded` → `AppLogger.error` → the hook
        `initErrorReporting` installs) rather than a direct capture, which would
        have skipped every piece of wiring between. Release `1.0.0 (1)`, the
        build number §1.4's rollout is watched on and the version gate compares.
        Environment `device-proof`, never `production`, so release health stayed
        clean.
        **What it does NOT prove, corrected the same day.** This first read
        "the owner was signed in with Google and Sentry recorded zero users, so
        the scrubber stripped the identity". Wrong on two independent grounds,
        the first spotted by the owner: the error fires five seconds after
        launch, before a sign-in completes — and, more fundamentally, **nothing
        in the app ever sets a Sentry user**. No `configureScope`, no
        `setUser`, nowhere in `lib/`. So `event.user` was already null before
        `_scrub` ran, and `Users: 0` is exactly what an app with *no* scrubber
        would show.
        The scrubber's guarantee is real but it is proven **elsewhere** — by
        `error_reporting_test.dart`, which builds an event carrying a user,
        breadcrumbs and a request and asserts all three are gone. The
        user-stripping line is deliberate defence for code someone writes later,
        exactly as the web scrubber says of its own: *"Nothing sets these today,
        and that is exactly why they are cleared."*
      - **Backend** has a flush record. Whether **web** has been triggered against
        production** — the one still outstanding.
      The wiring also stays held by `test/unit/error_reporting_test.dart`, run
      in CI **with a fake DSN**: `String.fromEnvironment` means a plain test run
      can only reach the "no DSN → stay inert" branch, and a device run proves
      only the build in front of you. Both mutations (PII on, scrubber leaking)
      were watched red.
      **A correction worth keeping.** The issue shows *two* events — the second
      is a simulator run from earlier the same day, which was reported here as
      having produced nothing. It reported fine; the log being read (`flutter
      run` stdout) never carried the SDK's output. Absence of evidence in a
      channel that could not have shown it.
- [ ] Alert thresholds agreed — what crash rate halts a staged rollout. The
      number must land **in this document**, not only in a design doc, and the crash-free-sessions alert waits on a **signed build** — the mobile
      DSN itself has existed since 2026-08-18. *(2026-10-22: signed builds exist;
      the alert is replaced by three issue alerts instead — sessions are off to
      keep the privacy promise — BACKLOG B0.7.)* *(2026-10-28: the three alerts
      exist — a new issue in the latest release; more than 3 users in an hour;
      freezes for more than 3 users in an hour. What halts a phased release on
      them is still to be written here.)*

### 5.3 No forced-upgrade path — **built 2026-08-18**

Per §1.4 we cannot recall a release. Without a minimum-version check we can also
never *retire* one.

*This paragraph said « **Nothing has been built** (verified 2026-08-18) » —
naming three specific absences — while sitting **three lines above** a box
reading « Done 2026-08-18 ». All three now exist: `/client-version` in
`docs/api/openapi.yaml`, `backend/routes/client-version/`, and
`mobile/lib/core/version/client_version_gate.dart` wired into both flavours.*

It is the one gate that is **cheaper before the first release than after** — a
v1.0 shipped without the check can never be told to update, so the floor can
only ever apply from v1.1 onward. That makes this an iOS-blocker, not a
post-launch item.

- [x] Backend exposes a minimum supported client version. **Done 2026-08-18** —
      `GET /client-version`, the floor in the database so it moves in seconds
      rather than a revision rollout
      ([design/client-version-gate.md](design/client-version-gate.md)).
- [x] App checks it at startup and, below the floor, blocks with a « Mettre à
      jour » screen rather than failing in strange ways. **Done** — both
      flavours, decided before the first frame, and **failing open on every
      ambiguity** so a flaky network never bricks a working app.
- [x] Chosen deliberately: this is the only lever that works on a phone we
      cannot reach. **And it is set from the admin console**, not SQL.
- [x] **~~Still owed:~~ the iOS `updateUrl` — set 2026-11-10.** It stays NULL until the App Store
      Connect record mints an `adamId`, and the server refuses to block a
      platform it has nowhere to send — so the mechanism is safe today and the
      iOS half is inert until that listing exists. *Step and value for the Pro
      app: [design/app-store-forms.md](design/app-store-forms.md) §12
      (2026-09-24).* *2026-10-05: the Pro record exists — Apple ID
      6805272779 — so the value is known:
      https://apps.apple.com/app/id6805272779. Setting it needs production
      back (the admin console); still unticked.* **Ticked 2026-11-10, after
      the release:** the owner saved it in the admin console, both floors at
      0 (owner-reported); read here through `api.myweli.com`, `build=-1`
      answers `update_required` with that link (`ok` before), `build=0` and
      `build=719` answer `ok` (both floors still 0), and Pro Android and
      MyWeli iOS are unchanged (the controls) — BACKLOG B0.5.

### 5.4 Web previews DID write to production — ~~confirmed 2026-08-12~~ **fixed 2026-08-18**

Not "may". `NEXT_PUBLIC_API_BASE_URL` is a **single Vercel entry scoped to
Production *and* Preview**, so one value serves both — and since production
works, that value is the production API.

**Every PR preview therefore reads and writes the production database.** A
preview deployment can create real accounts and real bookings against real
salons, and nothing distinguishes them from genuine ones afterwards.

It is harmless *today* and only today: the marketplace is empty (§5.1) and there
are no users. It stops being harmless the moment a real salon signs up.

**The sequencing that followed, which was the real point:** the fix is to point
Preview at staging, and **staging did not exist** (phase 3 of
[design/infra-staging.md](design/infra-staging.md)). There was no good interim
patch either — pointing Preview at nothing breaks the build, and pointing it at
localhost publishes a preview with no salons and no error, which is the failure
§1.3 was built to prevent.

So this is not a task that can be scheduled freely. **Staging must exist before
the first real salon is onboarded**, or previews have to be switched off until
it does. That is a launch-order constraint, not a backlog item.

**Done 2026-08-18.** Preview points at the staging `*.run.app`; Production keeps
`https://api.myweli.com`. Four things this section had wrong, all found by
checking rather than assuming:

1. **It named one variable; two were scoped Production+Preview.** `API_BASE_URL`
   is the one the BFF actually reads (`resolveApiBase()` prefers it over the
   `NEXT_PUBLIC_` one), so splitting only the public one would have left every
   preview talking to production while *looking* split.
2. **The staging `WEB_ORIGINS` change this section demanded was never needed.**
   No browser call crosses origins: the web is a BFF with 72 same-origin route
   handlers, and 227 observed requests across five production pages went to
   `myweli.com` without exception. An exact-match allowlist could not have
   covered previews anyway — Vercel mints a hostname per deployment.
3. **That property was true but unenforced, and eroding.** The API base already
   shipped in four client chunks (via pure helpers living beside a fetcher),
   with `createClient()`'s result discarded. Now `web/lib/api/client.ts` carries
   `import 'server-only'`, so a client component that imports it fails the build
   by name. Measured after: **0** client chunks carry the API base.
4. **There IS a CORS wall — Cloudflare R2, not the backend.** Browser uploads
   (gallery, before/after, KYC, deposit proof, review photos) PUT *directly* to
   R2, whose staging allowlist is `http://localhost:3000`. **Uploads do not work
   on previews.** Accepted deliberately; see §6.1.

- [x] Split the API base into two Vercel scopes — Production →
      `https://api.myweli.com`, Preview → the staging service. **Done
      2026-08-18**, for **both** `API_BASE_URL` and `NEXT_PUBLIC_API_BASE_URL`,
      and verified by reading the values back per scope and by a real preview
      deployment — not from the dashboard.
- [x] ~~Until then, treat every preview deployment as writing to production, and
      do not exercise booking or registration flows on one.~~ **No longer
      necessary.** The production `users` table still carries the test accounts
      from an earlier seam run (§4) — the residue of exactly this hazard, and
      ~~still owed a purge~~ — **purged 2026-08-18**, verified 5 → 2 users.

### 5.5 Backups are unrehearsed — **rehearsed 2026-08-16**

- [x] Restore `myweli-db` from PITR and confirm the data. **Done** —
      [design/infra-dr-restore.md](design/infra-dr-restore.md). We now know we
      have backups: a point-in-time clone came up with **31 migrations and 39 tables** *(35 and 43 as of 2026-08-22 — growth, not
      corruption; dated because an operator seeing a different number needs to
      know which)* intact, in **26 min 14 s**.
      - Restored into a **standalone instance**, not staging as this line
        originally said. Staging is `ingress: all` and echoes OTP dev-codes, and
        production held 5 user rows when this was written — **2 since the
        2026-08-18 purge**
        (infra-staging.md §2.1).
      - **26 minutes is a floor**, measured against a 10 MB database. Quote the
        RTO as *"at least half an hour"* and expect it to grow with the data.
      - Five traps found, all of which read as a different problem — the worst
        being that Cloud SQL's `postgres` role cannot see the app's tables, so a
        healthy restore reports **zero tables**.
- [x] **Promotion rehearsed 2026-08-17** (infra-dr-restore.md §8) — and it is
      **not** a `DATABASE_URL` change, which four documents including this line
      claimed. The instance is named in the service manifest **twice** (the
      `cloudsql-instances` annotation and the proxy's argv); `DATABASE_URL` holds
      `127.0.0.1:5432` and names no instance. Promotion is a **two-line diff plus
      a deploy — 17 s**, with every secret untouched and no IAM step.
      - **Commit the change.** A hand-edited service config is reverted by the
        next deploy of the committed manifest — the same trap as a rollback
        traffic pin.
      - The **write-loss window** (everything written after the restore point)
        is the only part that stays a judgement call. No rehearsal can remove it.
- [ ] **Still owed:** RTO against real data. 26 min is the empty floor.

---

## 6. Per-surface checklists

### 6.1 Web (first)

- [x] **Lighthouse/CWV budgets green on the real domain — and re-checked daily**
      (2026-08-21). The tick used to rest on a **single manual run**: `check:cwv`
      was an npm script someone had to remember, and `grep "schedule:|cron:"`
      over `.github/workflows/` returned **nothing at all** — the repo had no
      scheduled job of any kind. A Vercel deploy could regress LCP or CLS on
      myweli.com and nothing would fire. `production-checks.yml` now runs it
      daily, with `check:privacy` beside it.

      **First executed 2026-08-21** — until then it was a mechanism with no
      evidence behind it, which is not the same as a working check. Both jobs
      passed: 3 URLs × 3 runs asserted against the real domain, and 10 privacy
      assertions including the phone-field routes. A failure now also opens a
      GitHub issue rather than only reddening a row in the Actions tab.

      The gate also stopped flattering: `/connexion` carried an LCP ceiling of
      **2900 ms** in the production config — a ratchet meant for the *local*
      build, against a target that measures **1457 ms**. Now 2500 ms, **docs/WEB.md** §7's own
      number, pinned by `tests/cwv-budget.test.ts` along with
      `aggregationMethod: median` (lhci defaults to *optimistic*, the best of N).

- [x] SEO: sitemap, robots, canonical URLs, JSON-LD validating.
      **Measured on the live domain 2026-08-20**, not on a preview. `robots.txt`
      and `sitemap.xml` exist and every listed URL answers 200; the home and
      landing pages carry title, description, canonical, OG, Twitter and valid
      `Organization` / `WebSite` / `BreadcrumbList` / `FAQPage` JSON-LD, all
      parsing.
      **The sitemap was missing its whole third level.** It derived
      root×city×area from `getLandingParams`, which lists "combos present in the
      catalogue" — and production has zero salons, so **~187 live, indexable,
      200-answering commune pages were absent**. `/coiffure/abidjan/cocody` and
      its siblings each have their own title, canonical and `BreadcrumbList`;
      the pages existed, nothing told a crawler. Now derived from the locality
      **tree**, which knows every commune whether or not a salon has opened
      there — 39 URLs → 278 locally, deduped, asserted in `served-html.spec.ts`.
      **`Organization.sameAs` is empty by decision, not omission** (2026-08-20):
      MyWeli has no public social profiles yet, and listing a URL that 404s — or
      one we do not control — ties the brand entity to something that is not us,
      which is worse than listing nothing. To be filled the day the accounts
      exist; the reason is recorded in `web/lib/seo/jsonld.ts` beside the field.
      Provider pages cannot be listed until there is a provider.
- [x] **The full funnel on a real phone browser on a slow connection**
      (2026-08-21) — scripted, throttled, and now able to fail.

      `slow-phone.spec.ts` walks `/` → `/recherche` → the salon → the booking
      funnel → a 404 under Fast-3G and a 4× CPU slowdown, every CI. **Three of
      its four original steps could not fail**, which is why it is listed here
      as done only now: `/` matched the static hero and the install banner,
      `/recherche` matched the **echoed query string**, and the booking step
      matched `/réserv/i` against **the site footer** — present on every page,
      including a blank error page. Each now asserts a value only the working
      page can produce (`Beauté Divine`, `Soin visage`), scoped to `#contenu`
      so the chrome cannot satisfy it.

      **Proven by mutation:** with the stub returning an empty catalogue the new
      assertions fail, while the old regexes still match the same empty page.
      Its elapsed-time budget was also unreachable — asserted at 30 000 ms
      against a 30 000 ms test timeout, so a slow step died on the timeout and
      the assertion never ran; it is now a real 20 000 ms budget under a 90 s
      timeout. And a **no-JS pass** was added, because every other assertion
      runs a JS-enabled browser and would pass on a page that renders nothing
      server-side — exactly what the 404 did for weeks.

- [x] **404 and error states reachable and correct** (2026-08-21) — and the
      mechanism is now measured rather than guessed. Every `notFound()` path
      serves the real 404 document, **311 visible characters**, where five of
      them served a 44-character `__next_error__` shell:

      | path | before | after |
      |---|---|---|
      | a route matching nothing (control) | real | real |
      | `/[slug]` unknown | shell | **real** |
      | `/[slug]` a suspended salon | shell | **real** |
      | `/[slug]/[city]` | shell | **real** |
      | `/[slug]/[city]/[area]` | shell | **real** |
      | `/[slug]/reserver` | shell (never measured before) | **real** |

      **The mechanism.** `notFound()` produces the real page only when it
      happens during PRERENDERING — and not even always then: a static route
      whose whole body is `notFound()` prerenders the shell too. So the fix is
      to make an unknown param never enter the route: `dynamicParams = false`,
      which hands it to Next's already-working unmatched path. Ruled out by
      measurement, not assumption: a framework upgrade (identical on 14.2.35 /
      15.5.23 / 16.3.1), a colocated `not-found.tsx` (its marker reaches the RSC
      payload and nothing else), `force-dynamic` (`/reserver` already had it and
      still shelled), and a segment `layout.tsx` carrying the bound (does not
      gate a dynamically-rendered child).

      **Two things closing the params broke, both caught and fixed.** Legacy
      flat landings 308 from inside `[slug]`, and a PRERENDERED redirect answers
      308 with **no `Location` header at all** — the redirect lives in the RSC
      payload, the same defect one level up. They moved to `next.config.mjs`,
      where they are real HTTP redirects resolved before routing. And
      `/[slug]/reserver` reads `searchParams`, which forces a per-request render
      and defeats the bound; giving that up would have cost the funnel its
      server-rendered service list, so it hands its 404 one segment up instead.

      **The cost, stated:** the slug set is fixed at build, so admin
      suspend/restore and salon creation now ask Vercel to rebuild
      (`WEB_DEPLOY_HOOK_URL`, absent by default — see DEPLOYMENT.md for the
      three owner steps; until then a new salon's page waits for the next
      deploy).

- [x] Analytics decision made (we currently have none — deliberate or not).
      **Decided 2026-08-20: none, deliberately.** No Google Analytics, no
      Plausible, no PostHog, no Vercel Analytics — nothing. Verified in the
      served bundle, not just in `package.json`: the live homepage references
      exactly two external hosts, `myweli.com` and `schema.org` (the JSON-LD
      `@context`), and all twelve script tags are our own chunks.
      **The decision is load-bearing in three places**, which is why leaving it
      unrecorded was worse than it looked: the privacy policy publishes it as a
      promise (« aucun outil de mesure d’audience »), `web/tests/legal.test.tsx`
      pins the vendor names, and it is the reason the site needs no consent
      banner. **Adding any analytics is therefore a policy change and a legal
      review, not a config change** — and it would land alongside the cookie
      banner the site currently, honestly, does not need.
      **What it costs, stated plainly:** at launch we will not know how many
      people reach the booking page or where they abandon. Sentry reports errors,
      not indifference. Revisit once there is traffic worth measuring; the
      cheapest honest option then is a cookieless, EU-hosted tool, which keeps
      the no-banner posture.
- [x] Install-the-app prompts point somewhere real, or are hidden until the apps
      exist. *This box's own sentence used to read « They currently promise apps that
      are not published », contradicting its own tick. Resolved by making the
      promise conditional on the link: `web/lib/appStore.ts` returns `null` with
      no store URL, and both the banner and the button then render nothing at
      all rather than copy without a link.*
- [ ] **Uploads cannot be exercised on a preview** — the browser PUTs straight to
      Cloudflare R2, and R2's staging allowlist is exact-match on
      `http://localhost:3000` while Vercel mints a hostname per deployment. Test
      uploads locally, or pin one stable preview alias and allowlist it. The
      failure is now **reported** (`lib/upload-telemetry.ts` tags
      `upload_likely_cors`), where before it produced no signal at all — a user
      saw « Le téléversement a échoué. » and we saw nothing.

### 6.2 iOS (second)

> **2026-09-24 — the Pro app goes first (owner decision, §3), and its packet
> is [design/app-store-forms.md](design/app-store-forms.md)**: every App Store
> Connect answer pre-derived, the rebuild and upload commands in order, and
> the owner's checklist from today to « Submit for Review ». The five-lens
> audit behind it found the signed build of 2026-08-29 unsubmittable; the code
> half is fixed (commit `68fc33c`, pinned by
> `mobile/test/infra/ios_store_readiness_test.dart`), the rest is owner-side:
> billing (production down), the Xcode 27 license, the App Store Connect
> record, the demo salon in production, and the 3.1.1 decision.
>
> **2026-10-05 — three of those five are done.** The Xcode 27 license and
> first launch are done, and an unsigned Pro build under Xcode 27 was read
> (app-store-forms.md §11.1). The App Store Connect record **exists** — Apple
> ID 6805272779, SKU myweli-pro, verified read-only in App Store Connect
> (app-store-forms.md §3). The 3.1.1 decision is **taken**: path (a), the
> free companion app of guideline 3.1.3(f) *(2026-11-03: the product decision
> stands and that guideline is no longer cited, its list being closed:
> [design/pro-companion-path.md](design/pro-companion-path.md) §1)*, on **both** apps — no plan choice
> in the Pro app on iOS or Android, the trial starting at a salon's first
> publish when it never chose ([design/pro-companion-path.md](design/pro-companion-path.md),
> built 2026-10-05). PR #550 is merged (`f6ffb585`). **Still owner-side:**
> billing, the demo salon in production, **deploying the companion-path
> backend to production before the submission** (from « Accueil », App
> Review can open « Configurer mon profil » and take its fresh account live;
> against the old backend that publish is refused, and the app reads « …l’offre
> de votre salon n’est plus active. » for an offer that never existed), and
> two App Store Connect notices — EU trader
> status (DSA) and the new social-media age-rating questions
> (app-store-forms.md §9.1, §6).
>
> **2026-10-10 — the Pro build is in TestFlight.** Build 555 (1.0.0) is
> uploaded and processed `VALID`, with the ITMS-90683 fix that Apple's email
> on build 551 asked for (#559); 551 stays in TestFlight and is never
> submitted. An internal group « Équipe MyWeli » holds only 555, and the owner
> is invited. Dart and native symbols for 555 are in Sentry. Still open: the
> device checks of app-store-forms.md §11.6, screenshots, the App Store
> Connect version page, the demo salon's logo and snapshot.
>
> **2026-10-12 — build 560 replaces 555.** From `main` after #562–#567: the
> CARTO map key, the « MyWeli Pro » open animation, the salon cover photo, and
> the fix for salon owners being signed out on a cold start. Validated,
> uploaded, `VALID`, the only build in « Équipe MyWeli »; symbols in Sentry.
> The demo salon is « Maison Nala », logo uploaded and snapshot recaptured
> (#566). The backend's atomic refresh rotation (#567) is in production.
> Still open: the device checks of §11.6 on 560, screenshots, the App Store
> Connect version page.
>
> **2026-10-12 (evening) — build 565 replaces 560.** The owner's checks on 560
> found the open animation closing before the logo finished its turn, and no
> map on the salon page. From `main` at `75503243` (#569, #570): one full turn
> of the logo before the app, a map of the salon's address in « Contact »
> that opens the map-app picker, and the Pro profile map's credits in a
> sheet. IPA re-read, validated, uploaded, `VALID`; the only build in
> « Équipe MyWeli », with its French « What to Test »; symbols in Sentry, read
> back from the server's listing. ~~565 is the build to submit~~ — replaced
> by 569 below.
>
> **2026-10-13 — build 569 replaces 565, and the version is now 0.0.1.** From
> `main` at `79bfcf1f` (#573, #574, #575): « Nouveau » instead of « ★ 0.0 ·
> 0 avis », the four display defects the App Store shoot found (« Dernière »,
> the raw phone, « Réessayer », the home stat cards), « Client sans numéro »
> without the SMS switch, and the version 1.0.0 → 0.0.1 (owner). An
> adversarial review of everything since 565 found no blocker. IPA re-read,
> validated (Apple accepts 0.0.1 after the 1.0.0 builds — nothing was ever
> published), uploaded, `VALID`; the only build in « Équipe MyWeli »; added to
> « Testeurs externes » and **submitted for beta review**; symbols in Sentry,
> read back. ~~569 is the build to submit~~ — see 577 below. The App Store Connect version
> page was renamed « 1.0 » → « 0.0.1 » the same day (owner's go; read back
> through the API, no build attached yet). The screenshot set was redone on
> 569: the Aperçu on the salon header at position 2, the booking form and the
> client card reshot. Still open: the device checks of app-store-forms.md
> §11.6 on 569, the push test (postponed by the owner), the owner's sign-off
> on the screenshots and their upload, the rest of the version page.
>
> **2026-10-13 (afternoon) — build 577 replaces 569.** From `main` at
> `d2fb12c6` (#577–#582): an amount no longer breaks inside its number (the
> Pro client card, the Pro home and the consumer visit summary choose their
> shape by measuring), one space before « FCFA », a client's number on one
> line, and on the consumer side the review count after a resend. IPA
> re-read, validated, uploaded, `VALID`; the only build in « Équipe MyWeli »;
> in « Testeurs externes » and available there at once (Apple had approved
> the 0.0.1 beta review on 569 the same day); symbols in Sentry, read back.
> ~~577 is the newest build~~ (579 below), not yet « the build to submit »: App Store
> Connect was read field by field (app-store-forms.md §13.1) — the listing is
> a shell, release is still set to « after approval », and three decisions
> touch the binary or the server (the language App Store Connect reads, as
> English today; landscape; deletion of the shared demo account).
>
> **2026-10-13 (evening) — build 579 replaces 577; the listing is filled.**
> From `main` at `6850fabe` (#584): French is the iOS project's development
> language, the bundle carries an `fr.lproj`, iPhone is portrait-only. IPA
> re-read, validated, uploaded, `VALID`. **App Store Connect now reads the
> build as French** (`buildBundles.locales = ["fr"]`; 577, re-read at the
> same moment, still `["en"]`). The only build in « Équipe MyWeli »; in
> « Testeurs externes » and available at once; symbols in Sentry, read back;
> **attached to version 0.0.1**. The same evening, with the owner's go, the
> listing was written through the API and every value read back: subtitle,
> categories, privacy and support URLs, description, keywords, promotional
> text, copyright, **manual release**, review information (sign-in required,
> demo username, the notes in force) and the **16 approved screenshots**
> (app-store-forms.md §13.1). **Left to the owner, on the site**: the App
> Privacy label, the content-rights declaration, the demo password and
> contact details. **Open**: the demo account's deletion lock is merged
> (#585) and **not deployed** — production still deletes that account today;
> the App Preview video is approved by the owner and not yet produced
> (design/pro-app-preview.md) — its second decision, fixing « Ma journée »
> first, means one more build after 579; the device checks.
>
> **2026-10-14 (night) — build 581 replaces 579.** From `main` at `322bd799`
> (#587): « Ma journée » shows a booking the moment it is created. IPA
> re-read, validated, `VALID`, read as French; the only build in « Équipe
> MyWeli », available in « Testeurs externes »; symbols in Sentry, read back;
> **attached to version 0.0.1 in place of 579**. The fix was seen working on
> the simulator (a debug build of the same commit, against production): the
> booking is in the list about 1.25 s after the tap, with no gesture.
> **2026-10-14, 01:06 UTC — the deletion lock is in production**, deployed
> with the owner's explicit go (image `3d88d0e`, revision
> `myweli-api-00037-zzq` at 100 %), and seen answering in the app three
> minutes later: « Compte de démonstration — cette action est désactivée. »
> on the demo account, nothing deleted (app-store-forms.md §8). The amended
> review notes are not in App Store Connect yet — the API wants the owner's
> contact details in the same request.
> **2026-10-14 (evening) — build 587 replaces 581; the App Preview is on the page.**
> Build 587 (`main` at `e105aabd`, #592: « Revenus prévus » on the home,
> « Total réalisé » on « Revenus »): `VALID`, read as French, the only build of
> the internal group, in the external one, symbols on Sentry, **attached to
> version 0.0.1**. The film the owner chose (version 2, cut 1, 28.7 s) is
> uploaded in both iPhone slots, processed, ahead of the screenshots. The demo
> salon's description typo is fixed and the demo snapshot re-saved
> (`POST /admin/demo/snapshot` 200), so the weekly reset keeps the fix.
> **Left to the owner on the App Store Connect site**: the App Privacy label,
> the content-rights declaration, the demo code, contact details and the
> amended review notes, the iPhone checks on 587, « Submit for Review ».
> **Still open (superseded above)**: the App Preview's real take — the tool is built
> (#588), a rehearsal was cut, the day of 14 October is staged on the demo
> salon, and the take itself can only be shot in daytime; the owner's steps
> on the App Store Connect site; the device checks on 581.
>
> **2026-10-22 — catching up (BACKLOG B9.1).** Build 587 (0.0.1) was
> submitted and is **in App Review**, its release set to manual (BACKLOG
> B0.1). Since 2026-10-14: production restored (billing reopened 2026-10-06);
> the backend deployed twice — batch 6 (`1e3bd81`) and batch 8 (`eca4db6`,
> revision `myweli-api-00046-bzg`); the app changes merged after #592 (#596
> onwards) reach users only through 0.0.2 (BACKLOG B0.3). **Still owed**: the
> device checks on 587 (B0.2); the iOS `updateUrl` (B0.5); the crash alerts
> that replace the crash-free rate (B0.7 — *done 2026-10-28*); and what App Store Connect itself
> says — the privacy label, the DSA status, the review's progress — read
> back in batch 10 (*2026-10-28: all read back; the label matches
> app-store-forms §7*).
>
> **2026-10-25 — 0.0.1 rejected.** Apple refused build 587; the owner gives
> the reason next. **The resubmission is a new build of 0.0.1** carrying every
> app fix since 587 (batches 1–9), not a 0.0.2 first (BACKLOG decision 1).
> Decided the same day (BACKLOG decisions 2–7): the device checks run on the
> resubmitted build (B0.2); the privacy policy is redrafted for the owner's
> approval before it goes live (B0.4); the iOS `updateUrl` waits for the
> release (B0.5); the developer account is **Individual**, and KYC and the
> deposit switch are hidden on iOS only if Apple cites 5.1.1(ix) (B0.6); the
> store media change only if needed (B0.8); the unused `remote-notification`
> mode is removed (B0.9).
>
> **2026-10-26 — the reason: guideline 3.1.1.** App Review (2026-10-19, an
> iPad Air) cited business account registration in the app as access to
> external purchase mechanisms, and nothing else. **The Pro app becomes
> login-only on iOS and Android** (BACKLOG B0.11, decisions 38–43,
> [pro-app-login-only.md](design/pro-app-login-only.md)): sign-up and
> « Ajouter un salon » stay on the web, invitations stay, and « S’inscrire
> sur myweli.com » opens the web sign-up — a link the owner keeps knowingly,
> one widget to remove if App Review objects. The review notes and the
> Resolution Center reply say so plainly (app-store-forms §8, §13.2).
> *(2026-11-19: no longer true of Android. Decision 116 brought the sign-up
> back into the Android app, built in #806 and #807; iOS stays sign-in only,
> and its binary carries none of it. [design/pro-android-signup.md](design/pro-android-signup.md).)*
>
> **2026-10-26 — build 698, the resubmission, is in TestFlight.** From
> `main` at `54b02dac` (#711, with every app fix since 587): built by
> `release_build.sh`, the IPA re-read (no background mode; B0.11's sign-up
> strings gone, the web link in), validated, uploaded, `VALID`, read as
> French; the only build in « Équipe MyWeli », with a new « What to Test »
> (sign up on myweli.com); not in « Testeurs externes »; symbols and 20
> commits on Sentry (app-store-forms §11.5, §12). **Left to the owner**: the
> device checks on 698 (BACKLOG B0.2), then attach 698 to version 0.0.1,
> paste the §8 notes, send the §13.2 reply and resubmit (B0.3).
>
> **2026-10-26 (night) — 0.0.1 resubmitted with build 698.** Read back
> through the App Store Connect API: 698 attached to version 0.0.1 in place
> of 587 and the §8 notes in place (both written through the API on the
> owner's go); at 23:33 UTC the owner resubmitted, and the same submission
> (`45ed9726…`) went from `UNRESOLVED_ISSUES` to `WAITING_FOR_REVIEW`, with
> manual release. As reported by the owner, not observable from here: the
> device checks on 698 (BACKLOG B0.2) and the Resolution Center reply
> (app-store-forms §13.2). BACKLOG B0.1's « while in review » constraints
> apply again.
>
> **2026-11-03 — refused again: guidelines 2.3.4 and 3.1.1, build 698.** App Review (an
> iPad Air) cited the framing around the film's capture, and the sign-in's « S'inscrire
> sur myweli.com », with « remove features, account registration links, and any other
> links to your site… ». So the link kept knowingly above is gone, on iOS and Android. **The
> answer was built on `fix/app-review-round2` and merged the same day, below** (BACKLOG B0.16, decisions 71–81,
> [app-review-round-2.md](design/app-review-round-2.md)): no link on the sign-in; the five pages
> the app opens without the salon links; the full-bleed cut of the film, its end card and « Total »
> an accepted risk; review notes without 3.1.3(f); a focused device pass. **Web merges are production
> deploys: the five pages went live at the merge, and the build came after. No production backend deploy**
> (decision 47): no step needs one. Until the next « Add for Review », B0.1's constraints are lifted. *They apply again from 00:02:00 UTC on 2026-11-04, per the API: below.*
>
> **2026-11-03, night — #731 merged, the web live, build 719 in TestFlight; not resubmitted.** Squash
> `713114a5` at 22:25:58 UTC, all 13 checks green; Vercel's production deployment of it succeeded. Read live
> at 22:37:15 UTC with an iPad user agent, the five pages hold 0 of `/professionnels`, `/pro/inscription`,
> `/pro/connexion`, `/pro/salons/nouveau` and « facturation »; `/` and `/connexion` still hold the links (the
> limits of that read: the spec's §13). Build **719**, from `713114a5`: IPA read, validated, uploaded, `VALID`,
> read as French, the only build in « Équipe MyWeli », symbols and a release on Sentry (app-store-forms §11.3,
> §11.5). Version 0.0.1 was then still `REJECTED`, release `MANUAL`, with 698 attached: the next paragraph changes that.
>
> **2026-11-03, later that night — App Store Connect holds the new page; not resubmitted at that read.** *Owner-reported:* the focused
> pass, « my results passed », on their iPhone, on signed build 719; « Continuer avec Apple » there showed « Aucun compte
> MyWeli Pro… »; the Instagram bio does not link to salon sign-up; the demo salon's « Avis » has no review. *Step 5 ran on
> that iPhone, not an iPad.* At about 23:43 UTC, on an iPad Air 11-inch (M3) simulator, a debug build from `713114a5` showed no
> link on the sign-in, and one tap on « Continuer avec Apple » ended on B0.14's sentence after Apple's system dialog was
> closed. A successful Apple sign-in on an iPad remains unobserved. After the owner's results, as they had been told: the film at
> 23:49 UTC, previews `17000019-5a03-88cb-8118-40e21663fe37` (`IPHONE_67`) and `f3000019-5a03-88cb-8114-ec9980fce3b8`
> (`IPHONE_61`), 14,309,442 bytes, `sourceFileChecksum` `543d367a6caf1b1069d0cd62e2246177` read back on both, `COMPLETE`, poster
> `00:00:13:00` read back on both (Apple ignored the time at reservation and at commit, and a PATCH after processing took); the
> framed films deleted after that (204); the description, 1,039 characters; build 719 attached (204), read back as
> `4eb50f72-f6d1-4ca2-ad6a-e5e544fdb25f`; the notes, 3,991 bytes, with one clause the owner delegated (decision 81). The
> description and the notes read back identical. Version 0.0.1 was `PREPARE_FOR_SUBMISSION`, release `MANUAL`; submission `45ed9726…` was `UNRESOLVED_ISSUES`, as it
> stood then. **Not done at that read:** the demo sign-in and the no-account address on that iPad, « View All Sizes in Media Manager », the
> reply (given to the owner with 719), « Add for Review », the read-back after it. The last scheduled « Production checks » run
> was green at 13:16 UTC on `4e78e485`, before the merge; a green run after `713114a5` has not been observed. The backend is
> not deployed.
>
> **2026-11-04 — in review, per the API.** Read twice by Claude's review of this record, the second at 00:18 UTC: version 0.0.1
> `WAITING_FOR_REVIEW`, release `MANUAL`; submission `45ed9726…` `WAITING_FOR_REVIEW`, submitted at 00:02:00 UTC by an actor of type
> `USER`, not an API key, its item `READY_FOR_REVIEW`. B0.1's constraints apply from then, and a merge to `main` is a production
> deployment even when it is docs only. Not readable there: whether the Resolution Center reply was sent, and which person
> submitted. #732 (the
> `%2F` and `%5C` spellings) merged at 23:59:03 UTC on 2026-11-03 as `7a2c7e15` and its production deployment succeeded at 00:01:08 UTC, 52 seconds
> before the submission; the raw read is clean, as it was before #732, so it proves nothing about the fix.
>
> **2026-11-04 — the owner's answers and the rendered read.** *Owner-reported, not observable from here:* on an iPad Air 11-inch (M3)
> simulator, a debug build of the pro flavour from `713114a5`, not signed 719: « demo sign-in on the iPad passed, Maison Nala loaded, and I received the code on another email and when entered it said aucun compte myweli... ». And « I checked Media Manager and
> sent the reply », the reply being the app-store-forms §13.2 block with 719. The owner did not say whether the Media Manager read came
> before or after the submission, so no order is stated. *Observed by Claude:* at 00:04 UTC, on that simulator, the no-account screen:
> the full sentence « Aucun compte MyWeli Pro n’est associé à cette adresse. Si votre salon vous a invité, connectez-vous avec l’adresse qui a reçu l’invitation. », with only « Se connecter », « Renvoyer le code » and
> « Changer d’e-mail » beside it: nothing about signing up. At 00:05 UTC, through the API: submission `45ed9726…` `WAITING_FOR_REVIEW`,
> `submittedDate` 2026-11-04T00:02:00.35Z, item `READY_FOR_REVIEW`; version 0.0.1 `WAITING_FOR_REVIEW`, release `MANUAL`, build 719
> attached; the film, the description and the notes still as written. At 00:06 UTC, raw, with an iPad user agent: the five pages show 0 of
> `/professionnels`, `/pro/inscription`, `/pro/connexion` and « facturation », the controls `/` 4, 1, 1 and `/connexion` 2, 1, 1, and
> `/support%2F`, `/%2Fsupport` and `/support%5C` are also 0. **The rendered read owed by #732, done for one address:** real Safari on
> that simulator at 00:06 UTC opened `/support%2F` and, after hydration, the header ends on « Mon compte » with no « Espace pro ». The
> frame shows the header, the body and the top of the footer's wordmark, not the footer's links. Before #732 the same address showed the
> salon links after hydration, which is the control. The other spellings were read raw in that pass, and all 20 forms rendered in Chromium (#733).
>
> **Still open on 2026-11-04:** Apple's decision; a successful Apple sign-in on an iPad, unobserved, since the signed
> build ran on the owner's iPhone (where it gave « Aucun compte MyWeli Pro… ») and the simulator has no Apple account; the production
> backend deploy after Apple's decision, the one that switches on the Apple keys; the release by hand after approval. B0.1 applies
> since 00:02:00 UTC.
>
> **Closed later on 2026-11-04** ([app-review-round-2.md](design/app-review-round-2.md) §12): the green scheduled « Production checks » run, `41838514759`, at 13:29 UTC on
> `bb59b7de`, before #730's deploy, so the next one is the first against the new look; and the docs record, on `main` as `bb59b7de`. That
> merge started no deployment. GitHub reports #734 as closed, not merged. The comment there puts that down to a 502 from GitHub. It went out from the owner's GitHub account, but the owner neither wrote nor reported it: the working session that did the merge posted it and saw the 502s itself.
>
> **2026-11-10 — approved and released; the Apple keys deployed.** *Owner-reported:* Apple approved build 719, and the owner
> released 0.0.1 by hand on 2026-11-10, Côte d'Ivoire storefront only (later that day, every country possible: BACKLOG decision 108). *Read here that night, public data only:* Apple's lookup
> (`itunes.apple.com/lookup?id=6805272779&country=ci`) returns MyWeli Pro, `com.myweli.pro`, version 0.0.1,
> `currentVersionReleaseDate` 2026-11-10T00:22:17Z; the same lookup on `fr` returns nothing (the control: one storefront);
> `apps.apple.com/ci/app/id6805272779` answers 200, « MyWeli Pro ». The approval itself was not read here. B0.1's review
> constraints end with the release. Then, on the owner's go (« deploy the Apple keys now »), the production backend deploy that
> switches on the Apple keys: run `42731941335` at 00:55 UTC, `image_tag=4e78e48`, revision `myweli-api-00048-9f4` at 100 %, no Apple
> `NOTICE` at its boot, `/health` 200 through `api.myweli.com`, « Production checks » green (run `42732235069`)
> ([apple-signin-keys.md](design/apple-signin-keys.md) §9 steps 6–7). Later the same day, with the owner's Apple ID: a real
> Apple sign-in on myweli.com and in the Pro app each kept a token (0 → 2, read here), and deleting the account in the Pro app
> erased both (0) — the owner saw MyWeli Pro and MyWeli leave their Sign in with Apple list (B0.12). The iOS `updateUrl`, set
> by the owner in the admin console, answers through `api.myweli.com` (B0.5, §5.3). **Still open:** the MyWeli app's own Apple
> client, at its first build; a successful Apple sign-in on an iPad, unobserved.

- [ ] Everything in [mobile-store-submission.md](design/mobile-store-submission.md) §5.
      Two of its claims are **stale as of 2026-08-18** and must be corrected
      before they are relied on: the Sign in with Apple line below, and the §4
      privacy table, **corrected 2026-08-18** — it now answers « crash data:
      Yes », naming `sentry_flutter`, so that reason is spent. An App Store privacy answer that
      contradicts the binary is a rejection *and* a legal exposure.
      *2026-09-24: §4 is superseded for the Pro app by app-store-forms.md §7
      (it under-declared Pro — address, Mobile Money number, KYC documents,
      push token, performance data), and its location row is corrected for the
      consumer app.*
- [ ] A **signed** build verified — production `aps-environment` baked, not just
      configured, and a real push received from the production FCM project.
      *2026-09-24: half of this now exists and is superseded.* The Pro IPA,
      1.0.0 build 536, signed 2026-08-29 (« Cloud Managed Apple Distribution »,
      App Store profile for `com.myweli.pro`), has `aps-environment =
      production` **baked** — read from the bytes by the App Store audit. But
      the audit found that build unsubmittable (SDKs without privacy
      manifests, a consumer location string, iPad declared, Sentry sessions,
      purchase pointers), so **a rebuild is required** (app-store-forms.md §1,
      §11), and a real production push has still never been observed. Stays
      unticked.
- [ ] TestFlight internal build exercised by someone other than the developer.
      **No *signed* build exists** — the only archive ever produced was built
      `--no-codesign` (submission spec §6), which is why the box above says the
      production `aps-environment` is configured but not baked. Nothing has been
      uploaded anywhere, so every remaining line in §6.2 is downstream of one
      signed archive. *Corrected 2026-09-24: a signed archive exists (above)
      but is superseded; nothing has been uploaded, as far as this repo
      records. The device checks this box asks for are listed in
      app-store-forms.md §11.6.*
      *2026-10-22: builds 555–587 went through internal TestFlight; the owner
      is invited. Someone other than the developer exercising one is still
      owed — the device checks are BACKLOG B0.2.*
- [ ] Screenshots, description, keywords, age rating, privacy questionnaire.
      *2026-09-24: for the Pro app every answer is pre-derived —
      app-store-forms.md §4 (texts, counted in characters and bytes), §6 (age
      rating), §7 (App Privacy), §10 (6.9-inch iPhone screenshots only: Pro is
      iPhone-only since `68fc33c`). Unticked until typed into App Store Connect
      and the screenshots exist.*
      *2026-10-22: the texts and 16 screenshots were entered on 2026-10-13, and
      the version was submitted — App Store Connect takes no submission
      without its privacy answers. Ticking waits for the read-back of what
      they say (BACKLOG batch 10).*
- [ ] Sign in with Apple working in the signed build (rule 4.8). **Both halves
      are in place** as of 2026-08-18: `com.apple.developer.applesignin` is in
      both entitlements files (pinned by `test/infra/ios_entitlements_test.dart`,
      which also catches the shape where the key exists only in a comment), and
      the capability is enabled on both App IDs.
      **Still unticked on purpose:** neither half has been exercised by a
      *signed* build, because none exists. The repo half was verified by
      reading the files; the account half by the owner. Working in a signed
      build is a third thing, and it is what this box asks for.
      *2026-09-24: the signed IPA 536 carries the entitlement and its profile
      grants it; exercising it on a device is still owed (app-store-forms.md
      §11.6).*
- [ ] Phased release enabled. *(2026-09-24: Apple's phased release applies to
      updates, so there is nothing to phase on 1.0.0; the first version is set
      to manual release instead — app-store-forms.md §9.)* *(2026-10-22: the first
      version is 0.0.1, not 1.0.0 — still manual release; phased release
      applies from 0.0.2, after B0.7.)* *(2026-10-28: B0.7 done.)*

### 6.3 Android (last)

- [x] **The AAB is built on Flutter ≥3.47.8** (GHSA-frr6-h895-5pxp: below it, `dart:io` on Android trusts eight compromised eMudhra CAs). So from `main` after BACKLOG B13.1 merges; no closed-test build before it. *(Added 2026-11-10, [design/mobile-flutter-3.47-upgrade.md](design/mobile-flutter-3.47-upgrade.md) §1(c).)* *(2026-11-11, B13.10: no longer only a sentence — `tool/release_build.sh android` reads the AAB it just built and refuses, renaming it `*.refused`, unless every `libflutter.so` carries Dart ≥ 3.13.7 and the eight blocked eMudhra key hashes; CI's `apk-size` does the same on every PR. Tick this box on the script's « carries the eMudhra blocklist » line. [design/android-tls-artifact-gate.md](design/android-tls-artifact-gate.md).)* *(2026-11-18: ticked on that line, printed for build 785 and again for build 788, the build on the internal track: Dart 3.13.7, blocklist 8/8 on the three ABIs (android-play-release.md §11). A later AAB passes the same gate, or the script refuses it.)*
- [x] Upload keystore created and **backed up** — losing it ends the listing.
      *(2026-11-11: created 2026-08-26, `infra/mobile/signing-manifest.json`. The
      owner remembered no backup and none was found on this Mac, so they made
      one the same day. The file is on their Google Drive, and its download
      proved byte-identical to the original. The passwords are in Apple
      Passwords, and the owner's check found they match `key.properties`;
      `keytool` opens the key with them (android-play-release.md §4, step 4).
      « Losing it ends the listing »
      stopped being true when Play App Signing was enrolled: Google holds the
      signing key, and a lost upload key is replaced by an upload key reset,
      with no update shipping meanwhile (android-play-release.md §11, O1).)*
- [x] Play Console records for both apps; Play App Signing enrolled.
      *(Recorded 2026-08-26: each app's Play signing certificate was read from
      the bytes of the APK Play installed, and `signing-manifest.json` says
      `"enrolled": true`. The console itself was not re-read for this tick;
      android-play-release.md §2.)*
- [ ] R8 decision made and, if enabled, verified on a device (§2 of the
      submission spec).
      *(2026-11-11: R8 is on. Flutter's Gradle plugin enables it on release,
      nothing in this repo turns it off, and a release APK built that day
      carries the full-mode R8 marker; the submission spec said « off ». Decision 112 keeps it. The
      box closes after the device pass, android-play-release.md §5.)*
      *(2026-11-19: build 788, R8 on, installed from Play: rows 1, 2, 5 to 9,
      18 and 19 of that pass work. Row 3 (Google sign-in) is not run yet, and
      row 17, the mapping at run time, waits for a first Sentry event, so the
      box stays open.)*
- [ ] Tested on the **reference low-end device** (2–3 GB RAM, Android 9), not
      only an emulator.
- [ ] Staged rollout starting at a small percentage.
      *(2026-12-22: not possible for MyWeli Pro's first release on Play, which
      stages updates only (android-play-release.md §8). The box is for the
      first update.)*
- [ ] Data safety form completed, consistent with the iOS privacy answers.
      **Every answer is pre-derived** — store listing texts, App access (the
      demo review credentials), IARC and the full Data-safety tables for BOTH
      apps live in [design/play-store-forms.md](design/play-store-forms.md),
      each derived from the published privacy policy or the binary, never
      invented. The operator types; the thinking is done.
      *(2026-10-28, B0.10: re-audited for **MyWeli Pro only** (decision 51),
      against the release APK, Google's pages and the iOS label:
      - crash data takes « Analyses »; « ID utilisateur », « Fichiers et
        documents » and « Historique des recherches » are added;
      - the sign-in text is in English.
      Claude types it in the browser pane, the owner signed in (decision 53).
      Production waits for a 12-tester, 14-day closed test (decision 52).
      MyWeli is re-audited before its own submission.)*
      *(2026-11-19, step 7: MyWeli Pro's form is completed in the console
      and read back, its preview read beside the live privacy policy and the
      live Pro deletion page (play-store-forms §0.4). The box stays open on
      its second half: the App Store label declares « Search History » only
      after the owner's step for decision 144, which nobody has read back
      yet.)*
      *(2026-12-27: MyWeli's form is completed in the console and read back
      (play-store-forms §8.8); a test holds its rows against its App Store
      label. The box waits only for Pro's half.)*
- [x] **Play's precise-location declaration** (`ACCESS_FINE_LOCATION`),
      mandatory from **2027-01-27** (Google's policy announcement of
      2026-10-29). *(Added 2026-11-11: android-play-release.md §7.1,
      play-store-forms §5.)* *(2026-11-19: no form in the console yet.)*
      *(2026-12-22: the form opened; filled in, read back after a reload and
      sent with the production release (play-store-forms §5.1, §0.7). ~~Google's
      review of it is awaited.~~ The release was approved and published the
      same day, and the console asks for nothing more. MyWeli needs none: approximate location only,
      decision 272.)*
- [x] **Play's trader status declaration**, for the account and then the app,
      by **2027-02-01**. Without it, Google may block updates and remove the
      app worldwide. *(Added 2026-11-11: decision 115, « trader », confirmed
      by the owner that day with the corrected cost, android-play-release.md
      §3.6.)* *(2026-11-19: the account is declared « Professionnel » and
      read back, with `support@myweli.com` as the public email (decision 149).
      MyWeli Pro and MyWeli each confirm it (decision 150), and each app's
      answer waits in its publishing overview until that app's first review
      request (step 8, for MyWeli Pro). The box closes then for MyWeli Pro.
      play-store-forms §0.4.)*
      *(2026-11-20: closed. MyWeli Pro's answer went with step 8's review
      and was published on 2026-11-19; the publishing overview holds nothing
      pending (play-store-forms §0.5). MyWeli's own answer still waits for
      that app's first review request.)* *(2026-12-28: MyWeli's went with its
      closed test and was published the same day, play-store-forms §8.9.)*

---

### 6.5 Pre-launch economy — MUST be reverted before announcing

Taken 2026-08-30 (owner decision): with zero public users, the always-on
production pod was a large part of the GCP bill (~90 USD/mo projected). The
knob worked — `billable_instance_time` fell 1.00 → 0.008 — but **the bill
lands at ~50 USD/mo, not the ≈25 this section claimed until 2026-09-09**:
the global load balancer's forwarding-rule minimum (18.26) and Cloud Armor
(8.21) are flat 24/7 charges that no compute knob touches. Read from
Billing → Reports, by SKU; the anatomy is in DEPLOYMENT.md. **Both were
deleted on 2026-10-07** (the front door, below): expected ≈ 24 USD/mo now and
≈ 44 at launch — projected until a settled Billing day after the deletion
shows neither row.

**Flipping the knob back costs 0.64 USD/day, and that is measured, not
estimated** — 2026-08-30 and 08-31 each billed **2.29 USD/day** in exactly
the launch configuration, against **1.65** now. **Expect ~70 USD/mo from
launch week.** Budget for it before announcing, not after. One knob
remains moved — **it reverts before launch is announced, and this section
is the gate**:

- [ ] `infra/gcp/service.yaml` `minScale: '0'` → back to `'1'` (+ the
      `service_files_test.dart` pin back to `greaterThanOrEqualTo(1)`), PR +
      prod deploy. Rationale in the manifest comment: a cold start runs
      migrations behind the advisory lock; paying traffic must never trigger
      one. `pool_sizing_test.dart` already asserts the launch arithmetic.
- [x] ~~Staging database restarted for the launch rhythm~~ — **already
      awake**: the sleep was reversed on 2026-09-04 (a stopped instance's
      public IPv4 is billed idle, so sleeping saved $1.60/mo for real
      friction — DEPLOYMENT.md, staging section). Nothing to restart.
      *Corrected 2026-10-07 (from the 2026-10-06 cost audit): ~$0.44/mo,
      not $1.60 — the idle IP bills at the measured $0.0116/h, not the
      $0.01/h headline, against the instance's $0.0122/h.*

**The front door (2026-09) — what to re-apply, what to decide.** The load
balancer and Cloud Armor are being retired for the Cloudflare front door
([design/infra-cloudflare-front-door.md](design/infra-cloudflare-front-door.md));
the owner asked that this list be kept here, where launch is decided.
**Live since 2026-10-07**: `api.myweli.com` is Cloudflare → the Worker →
`run.app` with the origin gate enforcing; the load balancer and Cloud Armor
were deleted the same night (spec §9.4). The list below is unchanged by
that — it is what launch still has to re-apply or decide:

- [ ] **Workers plan** — Free is 100 000 requests/day, fail **closed**
      (Error 1027 beyond). If any launch day could near it, switch to Paid
      ($5/month, unlimited) in the Cloudflare dashboard **before** announcing.
      Re-read the route's fail mode while there. *2026-10-07: it reads « Fail
      closed (block) », Cloudflare's own default (verified in the dashboard,
      nothing set by hand) — re-read anyway, because a plan change is exactly
      what moves a default.*
- [ ] **Web BFF forwards the browser IP** — today every web visitor shares
      Vercel's egress address in the per-IP auth bucket (10/min for all of
      them together). A second trusted header from Vercel only, never from the
      world. Spec §11 item 6.
- [ ] **Load balancer + Cloud Armor back? — decide.** +$26.5/month. Buys
      300 s bans, adaptive protection, Google anycast and no Cloudflare
      dependency; loses nothing the front door ships. If yes, in order:
      `infra/gcp/70-load-balancer.sh` (new IP) → the `api.myweli.com` A record
      DNS-only at that IP → wait for `myweli-api-cert` `ACTIVE` →
      `infra/gcp/87-rate-limit-policy.sh`, `infra/gcp/89-admin-auth-rate-limit.sh`,
      `infra/gcp/91-armor-deny-alert.sh` → `ingress: internal-and-cloud-load-balancing`
      in `infra/gcp/service.yaml` + deploy → remove the Worker route → restore
      the `91` line in `infra/gcp/policy-bodies.sh`. The scripts carry RETIRED
      banners so nobody runs them by accident.
- [ ] **Re-read the two Cloudflare facts the design leans on** — Free = one
      rate-limiting rule, per IP, 10 s window; Workers Free = 100k/day. Plans
      change; a design doc does not notice.
- [ ] **Staging back before the launch rehearsals and the first real salon.**
      Retired for cost from 2026-10-07 — the switch `infra/gcp/staging.state`
      reads `absent`; the deletions were done on 2026-10-07, with a final
      database backup kept until 2027-10-07
      ([design/infra-staging.md](design/infra-staging.md) §9.2). The recreate,
      in order (§9.3 has every command; about 30–45 minutes):
      - [ ] the shared pieces are still there — `myweli-deployer@`,
            `myweli-scheduler@`, the `backend-staging` WIF binding, the shared
            secrets — and `STAGING_DATABASE_URL` does **not** exist
      - [ ] Cloudflare: the three `*-staging` buckets
            (`infra/cloudflare/90-staging-r2.sh` if they are gone), a **new**
            bucket-scoped token, `r2_token_scope_test.dart` green
      - [ ] `infra/gcp/90-staging.sh` with the seven values exported — it
            creates point-in-time recovery at one day; read it back (`True 1`)
      - [ ] `status.url` read back equals `CRON_OIDC_AUDIENCE` in
            `infra/gcp/service-staging.yaml` and the Vercel Preview API base
      - [ ] *optional:* the final backup restored, `myweli_app` reset to the
            password in `STAGING_DATABASE_URL`
      - [ ] a PR flipping `infra/gcp/staging.state` to `present`, merged — its
            push run is staging's first real deploy
      - [ ] both crons resumed; one forced → 200 in its log; an anonymous
            `POST /internal/cron/reminders` → 403
      - [ ] acceptance: the funnel smoke against staging, `98` green across
            both manifests, `95` green, a PR preview reaching staging, the next
            day's production checks green

## 6.4 The first real salon — the one hop nothing has exercised

Production has held **zero salons** throughout everything above, which means one
link in the web's correctness has never been tested and cannot be until a real
salon exists. This is the list for that day.

**Why there is anything to check at all.** The web's `/[slug]` route sets
`dynamicParams = false` — the only mechanism that makes Next serve a real 404 in
the HTML rather than a 44-character blank page — so the set of salon slugs is
**fixed at build time**. The backend therefore asks Vercel to rebuild on every
transition that changes the public set — **MyWeli's validation** (the one the
first salon exercises), the republish, billing unpublish, erasure, and admin
suspend/restore. *(Until 2026-08-25 this paragraph said "whenever a salon is
created" — creation makes a `draft`, which the slug set excludes, and the
publish transition fired nothing, so this checklist could pass while the page
404s. Until B0.18 (2026-11-12) the transition was the owner's publish: it is
now a request, which changes nothing public, and the validation takes the
salon live — [salon-go-live-approval.md](design/salon-go-live-approval.md).)*
Every link in that chain is verified except the last one: *does Cloud Run
actually reach Vercel*.

- [ ] **The request reached the admin, and MyWeli validated it.** The owner's
      « Demander la mise en ligne » answers 202 and the salon stays a draft —
      **no rebuild yet, and none is expected**. The request arrives in the
      `ADMIN_EMAIL` inbox (« Nouveau salon à valider : {Salon} ») and in the
      console's « Salons à valider ». Open it, check the pin, the phone's
      country prefix and the photos (decision 123: a salon outside Côte
      d'Ivoire is refused with `outside_ci`), then « Valider la mise en
      ligne ». The answer is the salon `active`; a 409 names what is in the
      way (incomplete, offer no longer live, suspended, no owner).
      *Exercised up to the request on 2026-11-13, with the owner's test
      salon after the backend deploy: 202 at 12:37 UTC, still a draft, the
      queue counting 1, and the e-mail received. The validation itself, and
      the rebuild below, wait for the first real salon (the test request is
      refused as « Salon de test »).*

- [ ] **The rebuild fired.** Within seconds of the VALIDATION (not the
      request, and not the creation), a deployment starts in Vercel, and the
      backend log carries
      `site_rebuild sent reason=salon.approved status=201`. Since B21.2 the
      server waits 2 s at most, and Vercel takes about 8: the usual line reads
      `status=unanswered`, sometimes followed by `site_rebuild answered …
      status=201`. **The deployment in Vercel is the proof**, not the line:

      ```bash
      gcloud logging read 'resource.type="cloud_run_revision" AND textPayload=~"site_rebuild (sent|answered|unanswered|FAILED|skipped)"' --project=myweli --limit=20 --freshness=1h --format='value(timestamp,textPayload)'
      ```

      **`FAILED` instead means egress is the problem** — the salon is still
      created, because the notifier fails open. That case is covered by the
      *"The web rebuild hook FAILED"* alert (`infra/gcp/96-rebuild-hook-alert.sh`),
      so it will find you rather than waiting to be looked for.

      **Neither line appearing** is the worse outcome, and the alert cannot see
      it: it means the no-op notifier is wired, so check the serving revision
      mounts `WEB_DEPLOY_HOOK_URL` and that the boot log has no warning for it.

- [ ] **The salon's public page exists after that build.** `/{slug}` returns 200
      with the salon's name in the **served HTML**, not only after hydration:

      ```bash
      curl -s https://myweli.com/THE-SLUG | sed 's/<script[^>]*>.*\?<\/script>//g; s/<[^>]*>/ /g' | tr -s ' ' | head -c 400
      ```

      If it 404s, the rebuild did not happen or did not include it — trigger a
      deploy and re-check. This is the failure the whole `dynamicParams` trade
      accepts, and the rebuild hook is what pays for it.

- [ ] **The landing pages stop being empty.** The commune page for that salon
      (`/coiffure/abidjan/<commune>`) now lists it. Until the first salon these
      pages were correct but empty, which is also why their `noindex` was
      removed on 2026-08-21 — that rule had quietly made the entire site
      unindexable.

- [ ] **Suspend and lift the suspension once**, in the admin console, and
      confirm each transition produces its own `site_rebuild sent` line. The
      validation is the only one the first salon exercises by itself, and
      suspension is the transition that matters most later: a departed salon
      whose page keeps serving is a worse failure than a new one whose page is
      late. « Lever la suspension » puts the salon back online — and fires
      `provider.restore` — only because it was validated, went live, has its
      owner and a live offer; otherwise it lifts to a draft, says why, and
      fires nothing (B0.18). (Two transitions inside
      60 s log `skipped cause=cooldown` for the second, then a trailing `sent`
      at window expiry — deferred, not lost.)

- [ ] **Re-run the real-domain checks with actual content in them.** Every
      Lighthouse and privacy measurement to date was taken against a site with
      no salons, and an empty page flatters every number:

      ```bash
      cd web && npm run check:cwv && npm run check:privacy
      ```

      These also run daily from `production-checks.yml`, so a regression after
      this point becomes a comment on the issue « Production checks are failing ».
      A comment is all it becomes: a false alarm stayed red for 13 days (2026-10-21
      to 2026-11-02) before anyone looked. Read the last run too:
      `gh run list --workflow=production-checks.yml --limit 3`.

Design: [design/backend-web-rebuild-hook.md](design/backend-web-rebuild-hook.md).

## 7. After launch — the working rhythm

1. Branch → PR → CI, exactly as now — **and enforced since 2026-08-22 rather
   than merely practised.** `main` is protected: no direct pushes, no
   force-pushes, no branch deletion, required checks that must be green against
   **current** main (`strict`), conversations resolved, and `enforce_admins` on
   so the owner is not exempt.

   **All ten of `ci.yml`'s jobs are required contexts** — verified against the
   API on 2026-08-22, the required set equal to the job set with nothing missing
   and nothing extra.

   *It was nine for part of that day.* « The production monitor is still
   firing » — the dead-man's switch — was added in #488, **after** protection
   was configured in #482, and nothing reconciled the two: it ran, it passed,
   and it could block nothing, which is the one thing it exists for. The gap was
   found by a sweep of this document, closed the same day, and is the reason for
   the pin below rather than a story about it.
   `backend/test/infra/launch_doc_test.dart` now fails when a job is added
   without this being revisited. Verified by attempting a
   direct push and reading `GH006: Protected branch update failed` — a
   protection nobody has watched refuse something is the same shape as a test
   nobody has watched fail.

   **Approving review is NOT required, and that is a deliberate limit, not an
   oversight.** There is one collaborator, and GitHub does not let anyone
   approve their own pull request, so requiring an approval would mean nothing
   could ever merge. Every PR of this launch effort was therefore self-merged
   with zero reviews — which an audit rightly called out, since the plan
   governing that work reserved legal corrections for review before merge. The
   honest position is written down here rather than left as a contradiction:
   **what is structural is "via a PR, on green CI"; the second pair of eyes is
   not, and will not be until there is a second person.** Revisit the moment
   there is one.
2. Merge deploys to **staging** automatically. *While staging is retired
   (`infra/gcp/staging.state` reads `absent`, from 2026-10-07): the merge
   builds and pushes the image, deploys nothing, and its run prints
   `promote with image_tag=<sha>` —
   [design/infra-staging.md](design/infra-staging.md) §9.1.*
3. Rehearse on staging: the funnel, the migration, the new screen. *While it
   is retired there is no rehearsal: CI's boot smoke and the deploy's own
   verify step are all that run before production. That is the cost accepted
   until §6.5's last box — which is why staging must be back before launch.*
4. Promote the same artifact to production behind a **flag, off**. *Enforced
   since 2026-08-19*: a production dispatch with an empty `image_tag` is
   refused, and the refusal prints the tag and commit staging is serving — so
   "promote the same artifact" is a guard rather than a habit. *(While staging
   is retired the refusal lists the five newest images whenever staging
   yields no verified tag; the merge run's notice names the one it built.)*
   Every revision also carries a `commit` label, so what production is running
   is one command away instead of four steps of log archaeology
   ([infra-rollback.md](design/infra-rollback.md) §4.1).
5. Enable for ourselves, then a slice, then everyone.
6. For app changes: internal track → beta → staged rollout, watching crash rate
   at each step.
7. Anything schema-shaped: expand → deploy → migrate → contract, never in one
   move, because old clients are still out there.

The discipline this replaces is the one we have been using — merge and it is
live — which is correct for a product with no users and wrong the moment there
is one.

---

## 7.1 What three audits cost, and what actually worked

Recorded because the method transferred and the conclusion is not obvious.

**The plan was reported closed three times. It was closed none of them.** Audit
one graded every phase partial. A round of fixes shipped; audit two still graded
three of four partial **and found a live bug in the fix itself**. A second round
shipped; audit three found no new live defect but six guards that could not fail
on what they watched, and one more instance of a defect a previous fix had half
closed.

**What did not work:** reading the source, trusting a green CI run, and
remembering what had been done. Every false closure was written in good faith
from a correct-looking diff.

**What worked, every time:** probing the **deployed artifact** against the plan,
with a control — load `/` and the page under test in the same session and
compare; call the route that should exist and one that should not; read the
policy the server actually serves rather than the file that generates it.

**What the failures had in common** is now rules 11 to 13 of
`myweli-verification-guardrails`: the guard nobody mutated was every time the one
that could not fire; widening a list fixed the instance and never the blindness;
and three times running, the newest defect was in the previous round's fix.

**The cost.** Roughly twenty PRs, three multi-agent audits, and a great deal of
re-work — against a checklist that grew as fast as it was ticked (the ratio is the point,
and it is why no count is quoted here — one written three edits ago was already
wrong) and, more to the
point, from ticks that recorded intentions to ticks that record measurements.
The alternative was launching on the first "closed", which would have shipped a
privacy policy contradicting the served bundle, a 404 that was a blank page, and
a staff credential whose rotation did nothing.

## 8. Reconciled 2026-08-18 — what is actually left

Every box above was re-checked against the **deployed** artifact rather than the
source or the design docs, in both directions: a box ticked that is not true is
worse than one left unticked. Four were ticked, one was **unticked** (production
data hygiene — §4), and a dozen gained the specific reason they are not done.

**What the re-check cost, which is the argument for doing it again before
launch:** three claims in this file were false, and every one had been true when
written. Staging "does not exist" (it does), Sign in with Apple "working" (the
entitlement is absent), error reporting "closed on all three surfaces" (mobile
has no DSN). The same drift had reached the **live privacy policy**, where two
statements had become false — corrected in this change, and now pinned by a test
that fails if the page denies a vendor listed in `package.json`.

Ordered by what unblocks what, not by size:

0. ~~**Stop staging handing out OTP codes.**~~ **Done 2026-08-18**, and it was
   not on this list because nobody knew: staging is `ingress: all` with a
   hostname in a public repo, and returned a `devCode` for **any** address — so
   anyone could hold a session there as anyone. (No mail was involved: staging's
   Resend key is a deliberate dud. An adversarial review caught that
   overstatement before it shipped.) Found by asking what pointing previews at
   staging would actually expose
   ([design/backend-staging-otp-disclosure.md](design/backend-staging-otp-disclosure.md)).
1. ~~**Point Vercel Preview at staging**~~ **Done 2026-08-18** (§5.4), closing
   §0's question 2. It needed **two** variables rather than the one this list
   named, needed **nothing** from staging's `WEB_ORIGINS`, and surfaced a CORS
   wall in Cloudflare R2 that no document had mentioned.
2. ~~**Purge the smoke-test accounts from production**~~ **Done 2026-08-18**
   (§4) — and the target was 3 rows, not the 5 this list had claimed; the other
   two are the owner's real accounts.
3. ~~**Create the mobile Sentry project and DSN**~~ **Done 2026-08-18** (§5.2),
   device proof included: a deliberate error from a `--release` build on a real
   iPhone arrived, carrying `logger_message: Uncaught zone error` — the tag that
   shows it took the path a real crash takes. **Read §5.2 for the two things
   that run did NOT prove**, both of which were claimed here first and corrected
   after. What remains under "prove it" is **UNVERIFIED**: §5.2 records web as
   triggered on 2026-08-20 with a Sentry issue id, and this line records it as
   never triggered against
   production.
4. ~~**Minimum supported version**~~ **Done 2026-08-18** (§5.3), in three
   slices. The mechanism is in the first build, which was the whole point of the
   ordering; every floor ships at 0, so it changes nobody's behaviour until
   someone deliberately raises one.
5. ~~**Enable Sign in with Apple on the App ID**~~ **Already done** (§6.2) —
   the entitlement landed in the repo on 2026-08-18, and the capability was
   already enabled on both App IDs. This list claimed otherwise for a few hours:
   nothing here can see the Apple Developer portal, so that was a guess stated
   as a fact. It remains untickable in §6.2 only because no *signed* build has
   ever exercised it.
6. ~~**Rehearse the funnel on staging**~~ **Done 2026-08-18 — 47/47** (§4).
   It had never been run there, and that hid three dev-shaped assumptions in the
   harness: it needed `SMOKE_OTP_SECRET` mounted (the seam it was built for),
   two assertions were about the dev *fixture* rather than the platform, and the
   gallery had to start **uploading for real** — which made it the first thing
   in the repo to exercise R2 end to end.
7. **The rest of the §4 gate — now the only engineering left on this list:**
   ~~the secrets audit~~ (closed 2026-08-21), the support channel,
   ~~rate limiting~~ (closed 2026-08-19) against a real hostile
   pattern, and the walk-through by someone who did not build it. None of it was
   ever unblocked by anything above.

**One thing is owner-side and cannot be done from this repo:** the Apple/Play
account steps in
[design/mobile-store-submission.md](design/mobile-store-submission.md) §5. The
device Sentry send was the other, and it was done on 2026-08-18 — see §5.2 for
what it proved and, more usefully, the two things it did **not**.

**A note on how this list can be wrong.** It said the Sign in with Apple
capability was outstanding. It was not — and nothing in this repo can see the
Apple Developer portal, so the honest marking was **UNVERIFIED**, not "owed". A
checklist that states account-side facts it cannot observe will drift exactly
the way §5.1's seeded-data line and §6.2's "already working" line did. Where an
item depends on a console this repo cannot reach, say so.

**Items 0–6 are closed, and item 7 is down to two of its four.** What is left
is the support channel and the stranger's walk-through, plus the owner-side step
above.

The ordering did its job: items 1 and 2 were the ones that stopped being safe
the moment a real salon signed up, and 3–5 were the ones that became expensive
the moment a build reached someone's hands. Item 4 in particular could only ever
have been done before the first release.

**What the closed items cost, since it is the argument for how to do item 7.**
**Not one of the seven was the work this list described.** Item 1 needed two
Vercel variables rather than one, needed nothing from the backend allowlist it
had demanded for months, and surfaced a CORS wall in Cloudflare R2 no document
had named. Item 2 named five rows when the target was three — and two of the
other five were the owner's own accounts. Item 5 found a button that had been
rendering for eleven days against a capability that did not exist. Item 6 found
three dev-shaped assumptions in a harness that had "supported" staging since it
was written. Item 3's proof had to change instrument entirely.

Every one of them was written from what was remembered, and every one was
corrected by reading the live thing first. That is the habit item 7 wants — its
two remaining pieces (a support channel and a walk-through by a stranger;
the secrets audit closed 2026-08-21 and rate limiting against
a real hostile pattern, a walk-through by a stranger) are all *"we believe this
is fine"* statements that nobody has tested.

### 8.1 The French legal copy still owes a review

The four documents were written in French by an engineer, not a lawyer, and
`§4`'s legal box has twice pointed at a `§"Legal"` section that **did not
exist** — so the review it promised had no home and was silently skipped both
times. This is its home.

**What is owed, and what is not.** The *factual* half is now measured rather
than remembered: the processor list, the storage regions, what each bucket
holds, what erasure actually deletes, which cookies are set and by whom. Each of
those is checked by `web/tool/check-privacy-promise.spec.ts` against a deployed
url, or traceable to a file in this repo.

What no test can settle is the *legal* half: whether the liability limits, the
jurisdiction clause and the consumer-rights language hold under Ivorian law, and
whether « société en cours d'immatriculation » in the mentions légales is still
true. Those need a professional and the owner respectively.

**The registration half is now asked, if not answered.** No API can tell this
repo whether MyWeli has been registered, so nothing here verifies the claim.
What it does now is record *when someone last confirmed it*
(`infra/legal/registration-manifest.json`) and fail the daily
`production-checks` run once that confirmation passes 90 days, which opens the
usual tracking issue. Until 2026-08-22 the only automated guard on *this*
claim asserted it was still PENDING — a guard that went red the day the claim
was **corrected** and stayed green while it went stale. (Other published legal
copy was already guarded: `legal.test.tsx` pins the vendor denials against
`package.json` and asserts the « 30 jours » sentence is present, while
`backend/test/infra/log_retention_test.dart` is what holds that sentence to
`infra/gcp/logging-manifest.json`. It was this claim that had nothing.)

The consistency half is a merge gate rather than a monitor:
`web/tests/registration-claim.test.ts` holds every recorded surface of the claim
to the others, so no one can correct one paragraph and leave the mentions
légales contradicting themselves. The surfaces are listed in the manifest and
re-derived from the tree on every run, so the number is not written down
anywhere — a count beside a list is a second source of truth. Flipping `registered` in the manifest turns
that test into a checklist naming every file and what it must become.

**Two facts a reviewer will need and cannot get from this repo:**

- **Where the production R2 buckets physically live.** Staging is pinned `weur`;
  production "was configured by hand before the staging script existed"
  (`infra/cloudflare/r2-manifest.json`), and the policy says
  « serveurs répartis mondialement ». Only the Cloudflare dashboard knows.
- **Whether the RCCM registration is still pending.** Still owner-only — but no
  longer unwatched, and no longer only in the repo. The date of the last
  confirmation is in `infra/legal/registration-manifest.json` and the cron asks
  again every 90 days; `web/tool/check-registration-claim.spec.ts` fetches the
  live mentions légales and privacy policy daily and fails if what myweli.com
  publishes disagrees with what the manifest records — which is what a rollback
  to a pre-registration deployment looks like, and `web/` has no deploy
  workflow, so production is whatever Vercel last promoted. And because a
  monitor that stops firing looks exactly like a monitor with nothing to
  report, `infra/ci/99-verify-monitor-alive.mjs` runs in CI and fails a build
  when the schedule has been silent for three days.

