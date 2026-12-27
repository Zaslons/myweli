# Observability — error reporting across the three surfaces

| | |
|---|---|
| **Module** | cross-cutting (`backend/`, `web/`, `mobile/`) |
| **Status** | **All three surfaces done** (#359, #360, mobile). Every one is inert until a DSN exists — §9, which is now the only remaining step. |
| **Closes** | [LAUNCH.md](../LAUNCH.md) §5.2 — *"we would not know if it broke"* |
| **Related** | [BACKEND.md](../BACKEND.md) §2, §3.6 · [WEB.md](../WEB.md) · [infra-staging.md](infra-staging.md) §1.1 |

## 1. Why now

LAUNCH.md names three questions the existing gates cannot answer. Two are
closed: production no longer serves fictional salons, and a restore has been
rehearsed. This is the third — **there is no crash reporting, no error tracking
and no alerting anywhere in the stack.**

It is not merely a gap; it **blocks the launch plan**. §1.4 requires staged
rollout for mobile, and staged rollout works by *watching the crash rate between
steps*. Without a crash-free-rate number there is nothing to watch, so the
mechanism that makes an unrecallable app release survivable does not function.

Today a crash on a user's phone is invisible to us forever, and a 500 in the
backend exists only in a Cloud Run log nobody is reading.

## 2. Tool — Sentry, on all three surfaces

**Chosen for one reason above the others: it is error *tracking*, not crash
reporting.** Crashlytics tells you the app died. Most production failures are not
crashes — a 500 on the booking route, a deposit screenshot that fails to upload,
a caught exception that leaves a user on a spinner. Those are the ones that lose
salons, and only handled-error capture sees them.

The rest of the case:

| | |
|---|---|
| **One tool, three surfaces** | When a booking fails, the first question is *which surface broke*. With Crashlytics + Cloud Error Reporting that is answered by correlating timestamps across dashboards. |
| **Release health is cross-surface** | "Did 1.0.3 make things worse" is one question, not three — and it is precisely what §1.4's staged rollout needs. |
| **Symbolication everywhere** | iOS dSYMs, Android R8 mapping (relevant while R8 remains an open decision), and JS source maps. Crashlytics does mobile only. |
| **Portable** | Open-source and self-hostable, so the decision is reversible. |

**Rejected, honestly:** Crashlytics is free and unlimited where Sentry's free
tier is 5,000 errors/month, it feeds Play Console's Android vitals directly, and
Firebase is already wired for push so setup would be smaller. The volume ceiling
is not a real constraint here — exceeding 5k errors/month means a worse problem
than the bill — and **Crashlytics cannot cover backend or web at all**, which
would leave us running three tools at the exact moment we are trying to reduce
the number of places to look.

## 3. What exists today, per surface

Wildly uneven, and the middle row is the finding:

| Surface | Seam | State |
|---|---|---|
| **mobile** | `AppLogger` + `runZonedGuarded` + `FlutterError.onError` | **Ready.** `logger.dart`'s own doc says it exists "so a crash reporter (Sentry / Crashlytics) can be plugged in later without touching call sites." `main.dart` funnels framework errors and uncaught async errors through it already. |
| **backend** | *none* | **BACKEND.md describes middleware that does not exist** — §1 lists `middleware/ … request-id, error→envelope, logging`, §2 says "catch at the edge, log with a request-id, return a generic 500", §3.6 requires "structured logs with a request-id". The chain in `routes/_middleware.dart` is **pure DI providers**. An unhandled throw is whatever dart_frog does by default. |
| **web** | *none* | No `error.tsx`, no `global-error.tsx`, no reporting. |

That backend row is why PR 1 is the largest of the three: it is not "add Sentry",
it is "build the error-handling layer the docs have claimed for months, then
report from it."

## 4. PR 1 — backend

### 4.1 The middleware that should already exist — **shipped as ONE, not two**

`observabilityMiddleware`, just **inside CORS** in the chain. CORS is the
outermost layer since 2026-10-15, so the envelope 500 it returns still reaches
an allowed browser origin with the CORS headers — a 500 without them is an
opaque network failure in the browser, which is how a server error gets
misdiagnosed as a client one. This paragraph used to say "outermost, outside
CORS", and that order was the defect
([backend-cors-error-responses.md](backend-cors-error-responses.md)). It:

- takes `X-Request-Id` from the caller when present (a proxy in front may set
  one — the load balancer did until 2026-09; minting a second makes one request
  look like two across the two logs), else
  mints a UUID — and echoes it on **every** response, success and failure
- returns the **standard envelope** (`{"error":"internal_error"}`, 500) on any
  throw — never a stack trace, per §2's "never leak internals", enforced by
  nothing until now
- logs structurally with the id, method and path, recording the error's **type**
  and not its `toString()`: a thrown Postgres exception can carry row values
- reports it, fire-and-forget, so a slow reporter cannot become the request's
  latency

**Designed as two and shipped as one.** Split, the error handler had to read the
id back out of the request context — a `try`/`catch` around a diagnostic lookup,
inside the handler for the error being diagnosed — plus an ordering rule
("request-id must be outermost") that nothing enforced. Merged, the id is a
local, in scope for both paths.

**The reporter is passed as a callback, and that is load-bearing.** dart_frog
builds the middleware chain *before* the custom entrypoint runs: the generated
`server.dart` calls `buildRootHandler()` on one line and `entrypoint.run(...)` —
where `initializeDatabase()` configures the reporter — on the next. The first
version captured the instance, which froze the no-op that exists at build time:
every error afterwards would have been silently unreported, in a system that
looked wired and green. Caught before merge and pinned by a regression test.

### 4.2 What must never reach Sentry

The scrubbing is the security-sensitive part of this slice, and it is easier to
get right by allowlisting than by blocklisting.

| Never sent | Why |
|---|---|
| `Authorization` header, `X-Cron-Secret` | credentials |
| Request bodies | they carry OTP codes, phone numbers, names, deposit references |
| Query strings | `?secret=` is gone (#352) but the class of mistake is not |
| Cookies | the web session is httpOnly; forwarding it defeats that |
| `phone_number`, `email`, `client_phone`, `client_name` in any captured context | PII, and Ivorian data-protection law applies |

`sendDefaultPii` stays **false** (Sentry's default) and a `beforeSend` hook
strips the above explicitly rather than trusting it. The hook rebuilds
`event.request` from an **allowlist** — an allowlist stays correct when the SDK
adds a field, a blocklist silently does not — and clears `user`, `breadcrumbs`
and `extra` outright. Nothing sets those today, which is exactly why they are
cleared: the guarantee should hold for the code someone writes next year.

`contexts` is deliberately **kept**: OS, runtime and app metadata, no user data,
and the most useful thing left in the event once the request is stripped.

Tested with a synthetic event carrying one of everything forbidden — and the
decisive assertion is on the **serialised payload**, not field by field, because
per-field checks can each pass while a value escapes through a field nobody
thought to check.

### 4.3 Config

`SENTRY_DSN`, optional. **Unset → reporting is a no-op**, so dev and CI need no
setup and a missing DSN is never a boot failure. It is *not* added to the
`guardsOn` fail-fast list: an unreportable error is worse than a missing DSN,
but a backend that refuses to boot because its telemetry is unconfigured is
worse than both.

- `environment` = the `Env` enum (`dev` / `staging` / `prod`) from phase 1, so
  staging noise never pollutes production's release health
- `release` = the image tag (the git SHA), which is what makes release health
  meaningful
- `tracesSampleRate` = 0 initially. Performance monitoring is a separate
  decision with its own cost; this slice is errors only.

## 5. PR 2 — web — **done**

`app/error.tsx` (route segments) and `app/global-error.tsx` (the root layout
itself, which `error.tsx` cannot catch — it renders *inside* it). Neither
existed: a thrown error showed Next's default page, English, no way out, nothing
reported.

`error.tsx` **reuses `ErrorState`** rather than restating the shape — §12/B6 had
already settled that an error state is "a human French message + a RETRY
control", and Next's `reset` *is* that retry, so the two contracts meet exactly.
`global-error.tsx` cannot reuse it: replacing the root layout means rendering its
own `<html>`/`<body>`, and the thing that failed is the thing `ErrorState`'s
surroundings come from.

**The wiring was the hard part, and the first version of it was dead.** Adding
the SDK and three `sentry.*.config.ts` files produced a green build in which
`Sentry.init` never ran — the config files are inert without `withSentryConfig`,
and Next 14 does not load `instrumentation.ts` without
`experimental.instrumentationHook`. Caught by grepping the built output for
`sentry` and finding nothing; the fixed build shows `instrumentation.js`
server-side and Sentry in the client chunks.

That is the same failure as the backend's captured reporter and the deploy
workflow's unreachable verify URL: **a check that cannot work, in a system that
looks fine.**

Scrubbing is `lib/sentry-scrub.ts`, cookies above all — the session is httpOnly
precisely so JavaScript cannot read it, and forwarding it to an error tracker
would hand over the credential that design protects.

## 6. PR 3 — mobile — **done**

The smallest change, because the seam was built for it. `logger.dart` carried a
literal `TODO(observability)` saying to forward errors "once a DSN is
configured" and to "keep this the single integration point" — so that is exactly
what happened.

`AppLogger` gains a **hook, not an import**, so the file still knows nothing
about Sentry. That matters beyond tidiness: `AppLogger` is imported by roughly
every layer, and a reporter dependency there would put a network SDK in the
import graph of every unit test. The hook is null in tests, so the suite neither
reports nor needs a DSN.

Wiring one call site covers everything, because `main.dart` already funnels
`FlutterError.onError` and every uncaught async error through `runZonedGuarded`
into `AppLogger.error`.

- **`release` is deliberately not set.** SentryFlutter reads it from the platform
  package info and produces `package@version+build` — the shape wanted, and the
  number §1.4's staged rollout is watched on. Setting it by hand would mean a
  `package_info_plus` dependency to reproduce what the SDK already does.
- **Screenshots and view hierarchy are explicitly off.** A screenshot of a
  booking form is a picture of someone's name and phone number, and a default
  can change.
- **Breadcrumbs are dropped entirely.** The booking flow's navigation and taps
  carry salon names, client names and phone numbers, and no filter over
  free-form strings stays safe as screens are added.
- **`sentry_flutter` was pinned to 9.x** to match the backend's major version.
  8.x resolved first and makes `SentryEvent`'s fields final, which leaves no way
  to null them in `beforeSend` — the scrubbing would have had to be rebuilt
  around `copyWith`, which cannot set a field to null anyway.

Size: the release APK is **22.7 MB** against the 30 MB budget, so the native
SDKs cost little — measured rather than assumed, since that gate is the one this
change was most likely to break.

## 7. Proving it

**LAUNCH.md §5.2 requires this explicitly:** *"trigger one real error per
surface and watch it arrive."* A dashboard that has never received an event is
indistinguishable from one that is not wired up — which is the same class of
failure as the deploy workflow's verify step that could never have passed.

Each PR ships with its error deliberately triggered and the result recorded.

## 8. Alerting

Reporting without alerting is a dashboard nobody opens. But an alert nobody can
act on is worse, so the rules are staged against what the signal is actually
worth at each point.

### 8.1 Now — one rule per project, and an environment filter

**Rule:** *a new issue is created* → notify.

Sentry creates something close to this by default when a project is made, so
check before adding a second one; two rules firing on the same condition is how
alerting starts being ignored.

**Every rule filters its project's production environment** — `prod` for the
backend, `production` for the web and the app (the names differ; §8.1.1 has
where each comes from). Without it:
- the `local-verification` event from `tool/verify_sentry.dart` would have paged
  someone,
- and **staging will page constantly** the moment it exists — it is the
  environment where things are *supposed* to break, which is the fastest way to
  train yourself to dismiss the notification that matters.

At today's volume — pre-launch, no users — *new issue* is high signal: any error
is notable, and there are few enough that reading all of them is realistic.

> **2026-10-28 — what Sentry actually holds**, read through its API. The rule
> above was never applied to Sentry's default « Send a notification for high
> priority issues » alerts: the backend's (`757123`) and the web's (`757125`)
> filter **no** environment. The app's default (`757127`) is turned off (BACKLOG
> decision 49), replaced by §8.3's three alerts, which filter `production` — the
> name `tool/release_build.sh` sends, not `prod`.

#### 8.1.1 The backend and the web default alerts filtered, too (2026-10-28)

The owner asked for both defaults to watch production only.

**What each project actually sends.** Read through Sentry's API: the error
events of the last 90 days, grouped by environment.

| Project | Environments seen | Where the name comes from |
|---|---|---|
| `myweli-backend` | `prod` only — 8 events, 2026-10-07 → 10-22 | `ENV` in `infra/gcp/service.yaml`, sent as `Env.name` (`error_reporter.dart`) |
| `myweli-web` | `production` (15 events, 2026-09-29 → 10-17), **and one with none** | `NEXT_PUBLIC_SENTRY_ENV` per Vercel environment (§9.6), default `development` |

**The backend's alert `757123` now filters `prod`.**
- Set in « Monitors → Alerts » and read back through the API.
- Its two triggers, its detector and its e-mail action are unchanged.

**The web needed one more step first: its CSP reports.**
- The web event without an environment was **a CSP violation report**, which
  Sentry ranked high priority: `MYWELI-WEB-9`, « Blocked 'script' from
  'connect.facebook.net' » on `https://myweli.com/`, 2026-10-21.
- The browser posts these reports itself, to the `report-uri` that
  `next.config.mjs` derives from the DSN. No Sentry SDK is involved, so no
  environment is attached.
- With the alert filtered as it was, it would have silenced the one detector
  the privacy promise relies on (`tool/check-privacy-promise.spec.ts`: « no
  report-uri — violations would go nowhere »).

**The decision (owner, 2026-10-28):** filter, and tag the reports.
- **The tag.** `sentryReportUri` appends `&sentry_environment=<name>`, the
  parameter Sentry's security endpoint reads.
- **The name** is the expression the three `sentry.*.config.ts` use:
  `process.env.NEXT_PUBLIC_SENTRY_ENV ?? 'development'`.
  - So a report and an SDK event from the same deployment carry the same
    environment.
  - A test pins that the four places agree.
- **The header is built at `next build`.** Merging therefore redeploys the
  site, and the deployed `Content-Security-Policy-Report-Only` header is what
  to read back.
- **Only then is `757125` filtered to `production`.** Filtering first would
  leave a window in which a production CSP report e-mails no one.

**Done, 2026-10-28.**
- **#717 merged** as `1a3aae34`.
- **The deployed header, read on myweli.com** about 4½ minutes later: `/`,
  `/support` and `/pro/connexion` send `report-uri …&sentry_environment=production`.
  The control, read before the merge, had no such parameter.
- **`757125` then set to `production`** at 12:03 UTC, and read back through
  the API: detector `myweli-web`, triggers and e-mail action unchanged.
- **So every default alert now filters its project's production name:**

  | Alert | Environment |
  |---|---|
  | backend `757123` | `prod` |
  | web `757125` | `production` |
  | app's §8.3 alerts | `production` (the app's own default stays off) |

- ~~**Not yet observed:** a real CSP report arriving under `production`.~~
  **Observed 2026-12-17:** `MYWELI-WEB-6`, a font blocked on
  `/coiffure/abidjan`, reached the owner by e-mail with
  `environment = production`. The font (Poppins, from fonts.gstatic.com) is
  not ours: the live page loads 48 files, all from myweli.com. The visitor's
  own browser added it, an extension most likely (INFERRED). Nothing was
  blocked, the policy being report-only. The reasons as first written:
  - Sentry documents the parameter on its security endpoint.
  - Sending a fabricated report to prove it would have opened an issue and
    e-mailed the owner, so it was not done.
  - The next real violation is the observation; until then, this line is the
    documentation's word.

### 8.2 Not yet — rate and spike thresholds

Meaningless without a baseline. "More than N errors in M minutes" needs a normal
N, and normal is currently zero.

Revisit once there is real traffic. The concrete case for them already exists:
the null-byte 500 (BACKEND.md §3.4) would have fired one alert **per scanned
request** before it was fixed. That is the shape of alert fatigue — not a flood
of different problems, one problem arriving repeatedly.

### 8.3 When mobile ships — ~~the crash-free-rate alert~~ three issue alerts (B0.7, live 2026-10-28)

**Superseded.** Sessions are off to keep the privacy promise, so a crash-free
rate has nothing to measure. Instead, on `myweli-app`, environment `production`,
each e-mailing the owner (created in Sentry's « Monitors → Alerts » screens and
read back through its API on 2026-10-28):

| Alert | When | If | Throttling |
|---|---|---|---|
| `1425724` « App — nouveau problème, dernière version » | a new issue is created | the issue is in the latest release — any level (decision 44: Dart errors arrive as « error », only native crashes as « fatal ») | 5 min |
| `1425732` « App — plus de 3 utilisateurs en 1 h » | every event | more than 3 users in 1 h; `exception.type` does not contain `App Hang` and does not equal `ApplicationNotResponding` | 60 min |
| `1425742` « App — blocages, plus de 3 utilisateurs en 1 h » | every event | two blocks: more than 3 users in 1 h **and** `exception.type` contains `App Hang` (build 698's three names); or more than 3 users in 1 h **and** it equals `ApplicationNotResponding` (Android) | 60 min |

- **Why « every event »:** Sentry no longer has a « seen by more than N users »
  trigger. The user count is a filter, and under « a new issue is created » it
  would only ever see the first user.
- **Why two blocks:** one block takes one qualifier (all, any or none), so
  « more than 3 users **and** (one name **or** the other) » is two blocks.
- **Proven:** a test notification fired for each block; the e-mails arrived, as
  reported by the owner. The alerts' own conditions are only proven by a real
  issue — the first will be the test.

**2026-12-22: `1425724` had never fired, and now does.** The first real issues
were the test, and it failed them in silence.

- **Seen:** builds 788, 794, 956 and 960 each opened an issue, and the
  owner's mailbox holds no e-mail for any of them. Its last ones for the app
  are the test notifications of 2026-10-28, which skip the conditions.
- **Why:** « the latest release » is not the newest build. For version
  numbers, Sentry takes the **highest** one, among releases that are open and
  seen in the alert's environment (read in its source, `get_latest_release`).
  In `production` that was `com.myweli.pro@1.0.0+565`, built in October
  before the numbering went back to 0.0.1. No 0.0.x could be the latest.
- **Fixed for now,** on the owner's « Yes, archive it »: that release's status
  is `archived`, so it no longer counts. Nothing is deleted; the undo is the
  same API call with `open`. The highest open one is now `0.0.2+960`.
- **Proven,** on the owner's « Yes, send it »: one error made by hand, sent as
  960 in `production` at 13:03:30 UTC, titled « Test de l'alerte, à ignorer »
  (`MYWELI-APP-J`). The e-mail came at 13:05, « triggered by App — nouveau
  problème, dernière version ».
- **Still wrong: one release at a time.** `myweli-app` holds both apps on both
  platforms, and only one release is ever the latest. So today:
  - a new problem on 956, the closed track's build, e-mails no one;
  - once a newer build exists, even on an internal track, the one in
    production goes quiet;
  - once the client app ships, one of the two apps goes quiet.
- **The lasting fix: remove the « latest release » condition** from `1425724`.
  Every new issue in `production` would then e-mail the owner, old builds
  included, which decision 44 did not ask for: the owner's word first. It
  needs Sentry's website, not reachable for now, as the API token cannot touch
  alerts. ~~Due before the client app's first store build~~
  ([consumer-store-packet.md](consumer-store-packet.md) §7.2). *2026-12-27: the
  owner approved the change (decision 470), and let that build go before it,
  « Yes, go ahead », while the website stays closed to them.* Until then, a
  rollout reads the release's own `newGroups`
  ([android-play-release.md](android-play-release.md) §8).
- **`1425732` and `1425742` do not have this condition.** No real problem has
  tested them yet.

The plan it replaces, kept for the record:

This is the one that matters most, because **[LAUNCH.md](../LAUNCH.md) §1.4's
staged rollout is watched on it**. Without this alert, "halt the rollout if the
crash rate spikes" is a manual habit rather than a mechanism.

- **Metric alert** on `myweli-app`, on the **crash-free sessions rate**
- **Threshold:** below **99%** over a 1-hour window during a rollout
- Cannot be created yet: it needs sessions, and sessions need a real build
  carrying `--dart-define=SENTRY_DSN` (see
  [mobile-store-submission.md](mobile-store-submission.md) §5)

The backend and web projects will never populate crash-free *sessions* — a
server has no sessions, and the web SDK is configured for errors only. Their
"Start Setup" prompts for that metric should be left alone rather than clicked.

### 8.4 Where alerts go

Email, plus **the Sentry mobile app**, which sends push notifications.
*(2026-10-28: §8.3's alerts e-mail the owner; the phone push is not set up yet.)*

Chosen because it reaches a phone without building anything: MyWeli's team works
in WhatsApp, and Sentry has no native WhatsApp integration — bridging it means a
webhook and something to host, which is a service to maintain in order to be told
that a service is broken. Revisit if email proves ignorable in practice.

## 8.5 Uptime monitoring — live, and separate from error alerting

**Error alerting and uptime alerting answer different questions, and only one of
them was ever going to catch the worst case.** Sentry tells you the service
threw. It cannot tell you the service is *gone* — a crashed, unreachable or
unrouted API generates no errors at all, so the dashboard stays clean while
nothing works. That silence is the failure.

Two Google Cloud Monitoring uptime checks, probing `api.myweli.com` every
**5 minutes** from multiple regions:

| Check | Path | Catches |
|---|---|---|
| `api-health` | `/health` | the process is down or unreachable |
| `api-providers-database` | `/providers` | the **database** is unreachable |

**Two, deliberately.** `/health` never touches the database — it reported `ok`
throughout the Render outage, which is precisely why a single check on it would
be one more thing that looks like monitoring and is not. The pair also
*diagnoses*: `/health` quiet while `/providers` fires means the process is up and
Postgres is gone; both firing means the service itself is down.

This mirrors the deploy workflow's verify step, and for the same reason.

### Alert policies

Both notify the owner email channel when **2 or more regions fail for 5+
minutes**. The two-region threshold exists so a single flaky probe location does
not page anyone at 3am; the duration exists so a momentary blip does not either.

Each policy carries `documentation` explaining what its firing means, so the
notification is actionable rather than merely alarming.

**A notification channel had to be created first** — the project had none, so any
alert policy would have been a policy that notifies nobody. Worth stating because
it is the same failure shape as everything else in this document: configured,
green, and silent.

### Verified, not assumed

Confirmed by querying the Monitoring API for actual results rather than by the
`create` commands exiting 0:

```
api-health--JDCry3em2M:              passed=104  failed=0
api-providers-database-kxq3vEwoNZ4:  passed=102  failed=0
```

Free at this volume — 2 checks × 5-minute period × a handful of regions is far
under Cloud Monitoring's 1M free executions per month.

The configuration lives in **`infra/gcp/80-uptime-checks.sh`**, following the
same idiom as the load balancer script. Not because it will be re-run often, but
because otherwise the only record of what is watching production would be inside
production — and a deleted check leaves no trace of what it used to assert.

### Not covered

- **Web and the app.** Vercel has its own availability, and an app cannot be
  probed. Uptime here means the API.
- ~~**Certificate expiry.**~~ **Covered since B9.4**
  (`infra/gcp/81-uptime-tls-latency.sh`): both checks validate the certificate
  (`--validate-ssl=true`), and an alert fires when the certificate has less
  than 14 days left. Before, a check passed against an expired certificate,
  and nothing alerted on the days left — the metric itself was recorded all
  along (990 points in the hour before the switch, read from the Monitoring API on 2026-10-25; a first draft of this line said otherwise).
  **Applied 2026-10-25**: both checks validate, and with validation on they
  still pass (53/0 and 60/0 in the first eight minutes); the certificate,
  Google Trust Services via Cloudflare, ends 2027-01-23 (89.4 days).
- ~~**Latency.**~~ **Covered since B9.4**, coarsely: the mean probe latency
  across regions above 3 s for 15 minutes alerts, per check. A real latency
  budget still belongs with performance monitoring, which stays off (§9.3,
  decision 34).
- **Error-rate thresholds** — still not (§8.2): no traffic, no baseline.

## 9. What is NOT wired yet — the account-side step

**There is no Sentry account, project or DSN.** All three surfaces are complete
and inert: no DSN → the no-op path, which is why dev, CI and every test need no
setup and why the three merges changed nothing at runtime.

### 9.1 The three projects, and which SDK each is

One project per surface — **not** one shared project. Separate projects give each
surface its own issue stream, its own alert rules and its own release health,
which is the whole point of being able to ask "did 1.0.3 make things worse" per
surface.

| Project | Platform to pick in Sentry | Why that one | What we already import |
|---|---|---|---|
| `myweli-backend` | **Dart** | A pure Dart server, not a Flutter app. Picking Flutter here would give instructions for a widget tree that does not exist. | `package:sentry` (9.x) |
| `myweli-web` | **Next.js** (under JavaScript/Browser) | Not "React" and not "Node.js": the Next.js SDK covers client, server and edge runtimes in one, which is what `sentry.{client,server,edge}.config.ts` are. | `@sentry/nextjs` (10.x) |
| `myweli-app` | **Flutter** | Covers Dart errors *and* native iOS/Android crashes. A "Dart" project here would miss the native half, which is most of what a crash-free rate measures. | `sentry_flutter` (9.x) |

### 9.2 Skip every install step the wizard shows

The setup wizard will offer to install packages, write config files and add a
build plugin. **All of that already exists**, and following it would duplicate or
overwrite working configuration.

The **only** thing needed from each project is its **DSN** —
`https://<key>@<org>.ingest.sentry.io/<project-id>`. It is safe to hold in
config: a DSN authorises *writing* events, nothing else. Sentry also shows it
later under *Settings → Projects → <project> → Client Keys (DSN)*.

### 9.3 Products: **Error Monitoring only**

The creation flow asks which products to enable. Pick error monitoring and
nothing else — and none of it is permanent, so the rest can be turned on later
from project settings.

| Product | Now | Why |
|---|---|---|
| **Error Monitoring** | **yes** | The whole point of the slice. |
| Tracing / Performance | no | Every surface ships `tracesSampleRate: 0`, so the tab would receive **nothing** — a dashboard indistinguishable from a broken one, which is the failure shape this project has already hit three times. It is also the main cost driver: billed by span volume, orders of magnitude above error volume. Genuinely useful *later*, once there is traffic worth sampling and a rate worth choosing. |
| Logs | no | The backend already logs structurally to **Cloud Logging** (50 GiB/month free), which is where the container output lives. Sending them to Sentry too means paying to duplicate and creating a second place to look for the same thing. **The bridge already exists**: every unhandled error logs `request_id=…` and Sentry carries that value as a tag, so you read the error in Sentry and grep Cloud Logging for the id. |
| Session Replay | **no** — see §9.4 | It records the session, which here means a booking form being filled with a name and a phone number. |
| Profiling | no | Depends on tracing. |

### 9.4 Two settings that matter, in the web project especially

- **Session Replay: OFF.** Recent Next.js wizards enable it by default. It
  records the user's session — which on MyWeli means a booking form being filled
  with a name and a phone number. Our config never adds the replay integration;
  the risk is accepting a wizard default that does.
- **Data scrubbing: ON** (*Settings → Security & Privacy*), including scrubbing
  IP addresses. Redundant with `beforeSend` on all three surfaces, and worth
  having: the scrubbers run server-side, so they still apply to anything a future
  code path forgets to strip.

Leave performance monitoring alone — every surface ships `tracesSampleRate: 0`,
and it is the main cost driver.

### 9.5 Linking the GitHub repository — yes, with one caveat

Worth doing, and cheap here: **the repo is public**, so the usual objection —
granting a third party read access to private source — does not apply.

It buys **suspect commits** ("this error appeared in `ac36bab`, by this author")
and stack-frame → GitHub line links.

**But it only works where the release identifier maps to a commit**, which is not
uniform across the three:

| Surface | Release | Suspect commits |
|---|---|---|
| `myweli-backend` | the git SHA (`RELEASE=__IMAGE__`, which ends in it) | works |
| `myweli-web` | the git SHA | works |
| `myweli-app` | `package@version+build` | **does not** — that is a version, not a commit |

Mobile's release is deliberately the version + build, because that is what maps a
crash-free rate to a specific TestFlight or Play build — the number §1.4's staged
rollout is watched on. It is the right identifier; it simply is not a commit, so
suspect commits there needs a release-to-commit association wired separately.
**Since B9.4, `tool/release_build.sh` prints it** for each store build — the
app's release (`com.myweli.<app>@<version>+<build>`) and the commit it was
built from, which is always `origin/main` now (B9.2):
`sentry-cli releases set-commits "<release>" --commit "Zaslons/myweli@<sha>"`.
Printed, not run, like the symbols upload: it needs the Sentry token. It also
needs Sentry's GitHub integration to know `Zaslons/myweli` — a console fact
this repository cannot see (BACKLOG batch 10).

*Corrected 2026-12-15 ([store-build-sentry.md](store-build-sentry.md) §4):*
one commit is the wrong form for this project. Given one, Sentry starts the
range at the newest release of **any** app in `myweli-app` (Pro or consumer,
iOS or Android), so build 956's release carried 0 commits. The script now
prints `--commit "Zaslons/myweli@<previous>..<sha>"`, starting from the
previous store build of the same app and platform, and the `commitCount` the
server must then show. Each store build is recorded as a git tag,
`store/<platform>/<flavour>/<build>`. With no earlier tag, the script prints
no `set-commits`. Sentry keeps the newest 100 commits of a release, so past
100 the script asks for 100 (store-build-sentry §13).

**Do not block on any of this.** Errors flow without the integration; it is an
enhancement, and a fiddly one can wait until events are arriving.

### 9.5.1 Symbol upload — first done 2026-08-27 (build 530), amendments

The Android obfuscation symbols were uploaded for the first time on
2026-08-27, and three things this document could not know are now measured:

- **The auth token** lives in Secret Manager as `SENTRY_AUTH_TOKEN` (an
  *organization token* named `symbol-upload`, created in the Sentry UI —
  the same env name `web/next.config.mjs` reads, so web sourcemap upload is
  unlocked by the same secret). A token's value is visible only at creation;
  the pre-existing 15-day-old org token could not be reused and was left
  untouched (it likely belongs to an integration).
- **No `--url` is needed** despite the org living on Sentry EU
  (`ingest.de.sentry.io` is the DSN half only): organization tokens embed
  their own API address, and `sentry-cli` uses it — a manually-passed
  `--url` is ignored with a warning. Measured, not assumed.
- **Uploads are debug-ID-matched and release-independent** — no build
  number is named, both flavours share `myweli-app`, and re-uploading is a
  no-op. Verification is server-side, never the upload log:
  `GET /api/0/projects/myweli/myweli-app/files/dsyms/` listed the 12 new
  entries (3 ABIs × sources+companion × 2 flavours).

- *Added 2026-12-15 ([store-build-sentry.md](store-build-sentry.md) §3):*
  **the debug files do not give Dart type names back.** Stack frames read,
  but an issue's title is the exception's type, which `--obfuscate` renames:
  one `PlatformException` was titled « YJ » on builds 788 and 794, then
  « eK » on 956. Sentry needs the build's obfuscation map, uploaded with
  `sentry-cli dart-symbol-map upload` once per debug file. Each copy is
  marked with its own debug ID, because the server dedupes identical maps
  and keeps them on the first ID while sentry-cli says « ok »
  (sentry-dart-plugin#401). The script writes the map and prints these
  uploads for every build after this change. Builds up to 956 have none.

The exact command is printed by `tool/release_build.sh` at the end of every
Android build, with real values — no placeholders.

### 9.6 Then, to switch it on

1. **Backend** — put the DSN in Secret Manager, add `SENTRY_DSN` (via
   `secretKeyRef`) and `RELEASE` (`__IMAGE__`, substituted by the deploy) to
   `infra/gcp/service.yaml`, then run `deploy-backend.yml`.
2. **Web** — set `NEXT_PUBLIC_SENTRY_DSN` and `NEXT_PUBLIC_SENTRY_ENV` **per
   Vercel environment** (Production → `production`, Preview → `preview`), so
   preview noise never pollutes production's release health. `SENTRY_AUTH_TOKEN`
   is optional and server-side only; without it the build still succeeds and
   stack traces stay minified.
3. **Mobile** — add `--dart-define=SENTRY_DSN=…` and `--dart-define=SENTRY_ENV=…`
   to the release build commands in
   [mobile-store-submission.md](mobile-store-submission.md).
4. **Then §7** — trigger one real error per surface and watch it arrive. Until
   that happens the boxes are not merely unticked, they are **untestable**: a
   dashboard that has never received an event is indistinguishable from one that
   is not wired up.

## 10. Open questions

1. **Where do alerts go?** Email is the default and is easy to ignore. WhatsApp
   is where this team already works, but Sentry has no native WhatsApp
   integration — it would need a webhook.
2. **Do we want performance monitoring?** `tracesSampleRate: 0` for now. **Since 2026-11-02 the code is also out of the bundle** (`webpack.treeshake.removeTracing` in `next.config.mjs`, 45 KB on every page, WEB.md §7), so turning it on takes both changes: a sample rate alone would silently do nothing. `tests/sentry-bundle.test.ts` holds the two together.
   Revisit once error volume is understood; it is the main cost driver.
3. **Self-host later?** Not now. Recorded because the portability argument in §2
   is only real if it is occasionally checked.
