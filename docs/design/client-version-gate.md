# Client version gate — design spec

| | |
|---|---|
| **Status** | **Built** — all three slices |
| **Owner** | Sadreddine Daher |
| **Last updated** | 2026-08-18 |
| **PRD ref / phase** | LAUNCH.md §5.3 · V1 (launch gate) |
| **ROADMAP entry** | added when the first slice ships |
| **Skills checked** | myweli-dev-guardrails · myweli-backend-guardrails |
| **Related** | [LAUNCH.md](../LAUNCH.md) §1.4 §5.3 · [SYSTEM.md](SYSTEM.md) §11 §13 §17 · [mobile-store-submission.md](mobile-store-submission.md) |

## 1. Goal & scope

**You cannot roll back an app release.** A bad version sits on people's phones
until they choose to update, and some never will (LAUNCH.md §1.4). A minimum
supported version is the only lever that reaches a phone we cannot otherwise
reach — and it is the one gate that is **cheaper before the first release than
ever again**: a v1.0 shipped without the check can never be told to update, so
the floor would only ever apply from v1.1 onward. No build has been published,
so this is the last moment it is free.

**In scope**, as three slices:

1. **Backend** — schema, repository, verdict service, the public endpoint, and an
   audited admin control.
2. **Mobile** — the gate in `main()` for both flavours, the blocking screen, the
   dismissible nudge, and the prerequisites (real version reporting, the Android
   `<queries>` fix).
3. **Admin console** — a screen to read and set the floors.

**Out of scope:** maintenance mode / kill switch (same channel, genuinely
different decision — it blocks *everyone* including the current build); a general
remote-config service; staged or per-user floors (one integer per app × platform,
or the floor becomes a targeting system); `X-App-Version` on every request.

## 2. What exists today

Nothing. Verified 2026-08-18:

| | |
|---|---|
| Client version sent to the API | **never** — no interceptor, no shared client; 16 `Api*Service` classes each build their own `http.Client` |
| App's own version | `AppConstants.appVersion` — a hand-typed `'1.0.0'`, pinned to nothing, no build number |
| `package_info_plus` | in the tree **transitively** via `sentry_flutter`; imported by no Dart file |
| Boot network calls | **zero**. Splash burns a hard-coded 3800 ms, then goes to `/home` |
| Android `<queries>` | `PROCESS_TEXT` only — **no `https`, no `market`** (`ROADMAP.md:200` recorded this TODO and it was never done) |

## 3. The constraints that force the design

- **C1 — the iOS update URL is unknowable today.** Play's listing key *is* the
  `applicationId`; iOS needs the numeric `adamId`, minted only when the App Store
  Connect record exists. **So the URL must be served by the backend**, or v1.1
  ships an iPhone button that opens nothing.
- **C2 — only one shape in this codebase is genuinely inescapable.**
  `misconfiguredBuildScreen()` (`main.dart:38-42`) `runApp`s and **returns**,
  before DI and before the router exists. Anything route-based loses to push
  cold-start replay, which does `AppRouter.router.push` and would stack a real
  screen on top of the gate.
- **C3 — a gate that hard-blocks on a flaky network is worse than no gate.** The
  house rule is already written (`refreshing_http_client.dart:102`): distinguish
  *"the server said no"* from *"I could not reach the server."*
- **C4 — the lever's value is its latency**, which is why the floor lives in the
  database (owner decision) rather than in an env var. An env var change is a
  revision rollout — single-digit minutes at best, and **blocked outright by a
  rollback traffic pin**, i.e. exactly during the incident you would want it.

## 4. The endpoint

```
GET /client-version?app=com.myweli.app&platform=android&build=7&version=1.0.0
→ 200 { "status": "ok" | "update_available" | "update_required",
        "updateUrl": "https://play.google.com/store/apps/details?id=…" }
```

Unauthenticated — the check runs before login. Non-GET → 405.
**`Cache-Control: no-store`**: the `/localities` precedent (`max-age=3600`) would
insert up to an hour between the decision and its effect, which defeats the point.

**The server decides; the client only renders.** Not "serve the floor and let the
client compare" — the comparison logic and the update URL are precisely the two
things you cannot patch on a client you are trying to block. Keeping both server
side means the whole policy is changeable in one place, and a v1.0 client that
only knows how to render a verdict never becomes the bug.

**Build numbers, not semver.** `pubspec`'s `+N` feeds `versionCode`,
`CFBundleVersion` and `FLUTTER_BUILD_NUMBER`, so it is one monotonic integer with
a total order and no parsing traps. `version` is carried for logs only.

**Fail open on the server too.** Unknown `app`/`platform`, missing or unparseable
`build` → `200 {"status":"ok"}`, deliberately not 400: a future flavour or a
malformed client must never be indistinguishable from an outage.

**And a platform with no `updateUrl` never blocks, whatever the floor says** —
you cannot block users you have nowhere to send. That is a unit test, not a
comment, and it is what makes shipping the mechanism before the iOS listing
exists safe.

## 5. Data model

Migration `0032_client_version_floors`:

```sql
CREATE TABLE IF NOT EXISTS client_version_floors (
  app_id            text NOT NULL,
  platform          text NOT NULL,
  minimum_build     int  NOT NULL DEFAULT 0,   -- 0 = no floor
  recommended_build int  NOT NULL DEFAULT 0,   -- 0 = no nudge
  update_url        text,                       -- NULL ⇒ never block
  updated_at        timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (app_id, platform)
)
```

Four rows seeded at `0/0` — consumer and pro × android and iOS. **Seeded with no
floor**, so shipping the mechanism changes nobody's behaviour on day one; the
policy is a separate, deliberate act.

`update_url` is seeded for Android (derivable from the `applicationId`) and left
NULL for iOS until the App Store Connect record exists.

## 6. Security & authz

- The public endpoint is unauthenticated and takes **no** user data. It reveals
  the current floors, which is not sensitive — a client below the floor learns it
  is below the floor, which is the entire purpose.
- The admin control is `/admin/*`, so the existing middleware gates it
  (`role != 'admin'` → 403); every write is audited as `client_floor.set`.
- **Threat-model delta (BACKEND.md §7), T63:** a raised floor is a denial of
  service to every user below it. The mitigations are that it is admin-only and
  audited, that `update_url == NULL` refuses to block, and that the client fails
  open on everything except a well-formed `update_required`.

## 7. Where the check runs (mobile slice)

Kicked off at the top of `main()`, **not awaited**, so it runs concurrently with
init the app already pays for; awaited immediately before `runApp`. Added wall
clock is therefore `max(0, deadline − elapsed_init)` — usually zero.

The verdict is known **before the first frame**, so the block is decided before
the router exists, before DI-owned providers mount, and before push replay has a
router to push onto (C2). No splash change, no router change, no new escape
surface — the `misconfiguredBuildScreen()` shape exactly.

**A dedicated 1500 ms deadline.** Not `AppConstants.apiTimeout` — that was 30 s and
referenced by nothing. It went on 2026-12-22, when every request got a limit
([network-time-limits.md](network-time-limits.md)): a read's 15 s is still ten times
too long for something the first frame waits on.

**Fail open on everything**: timeout, socket error, DNS failure, 4xx, 5xx,
unparseable JSON, missing field, **unrecognised `status`**. Only a well-formed
200 carrying `update_required` blocks. The unrecognised-status rule is the other
half of the order-sensitivity argument: v1.0's parser must treat a verdict it does
not know as `ok`, so a later server can add verdicts without breaking the oldest
clients it is trying to manage.

Stated plainly because it is the design's cost: **a device offline at every
launch is never blocked.** That is the correct trade — the backend must stay
backward-compatible with old clients anyway, so serving one is survivable;
bricking a working app on a flaky Abidjan network is not.

## 8. UX

### 8.1 Blocking screen — `update_required`

Replaces the application at `runApp`; `main()` returns. No route is ever created,
so there is nothing to pop to and no deep-link target.

Reuses **`EmptyState`**, which reads `AppColors`/`AppTextStyles` statically rather
than through `Theme.of(context)` — the property that lets it render under a
DI-less, theme-less root, the same one `build_config_guard` relies on. **No
`AppBar`** (inside a route it paints a back button, and omitting it sidesteps §21
row 79 by construction).

| Slot | Consumer | Pro |
|---|---|---|
| Icon | `Icons.system_update_outlined` @ `iconXL` | same |
| Title | « Mise à jour requise » | same |
| Body | « Cette version de MyWeli n'est plus prise en charge. Installez la dernière version pour continuer à prendre vos rendez-vous. » | « … pour continuer à gérer votre salon. » |
| Action | « Mettre à jour » | same |

**Deliberately not offered:** no dismiss, no « Plus tard », no back affordance, no
retry — SYSTEM.md §12: *the way out is a retry only when retrying can succeed*.
The only way out is the store.

**No `updateUrl`** → the identical screen with **no button**. A dead button is
worse than none. Unreachable in production thanks to §4's server-side guard, but
the client must still render it correctly.

### 8.2 Nudge — `update_available`

Dismissible, shown once per recommended build, inside the normal app. Not a
screen: a banner on the home surface, following `push_blocked_banner.dart`'s
idiom — state the fact, name the action taken outside the app.

Dismissal persists per `recommended_build` in `shared_preferences` (not secure
storage — it is not sensitive), so raising the recommendation shows it again while
re-launching does not nag.

## 9. Testing

- **Backend:** verdict unit tests (below/equal/above floor; unknown app; unknown
  platform; missing build; **NULL `updateUrl` never blocks**); route tests
  (200 shapes, 405, `no-store` header); admin route tests (audited, 403 without
  admin, 404 on unknown app×platform).
- **Mobile:** verdict-parsing unit tests including every fail-open path;
  widget tests for both surfaces with an injected URL-opener seam; `a11y/
  vertical_fit_test.dart` (the only test that sees a *vertical* overflow) and
  `layout_test.dart`; goldens `_w360` and `_w360_x2` via `./tool/update_goldens.sh`
  **on Linux only** — a Mac run skips silently and a Mac-authored baseline fails
  CI forever.

## 10. Rollout

Backend first, seeded at `0/0` so nothing changes for anyone. Mobile next. The
admin console last — until it exists the floors are set by SQL, which is
acceptable because the value being set is `0`.

## 11. Open questions

1. **iOS `updateUrl`** stays NULL until the App Store Connect record exists. The
   server-side "no URL ⇒ never block" rule means this is safe rather than
   pending, but it must be filled before an iOS floor can ever be raised.
   — **Filled 2026-11-10 for MyWeli Pro** (`https://apps.apple.com/app/id6805272779`,
   read back through `GET /client-version`, BACKLOG B0.5). MyWeli's iOS row stays
   NULL until that app has a listing.
2. **The Android `<queries>` fix is unverified on a device.** Whether
   `launchUrl(externalApplication)` currently fails without it is UNVERIFIED — no
   device run. The manifest entry landed in slice 2 regardless.

## 14. Slice 3 — the admin console screen

**The UX section this spec owed.** §10 said "the admin console last — until it
exists the floors are set by SQL", which was acceptable only while every value
was `0`. The moment a floor is raised in anger, the person raising it should not
be writing SQL against production.

### The screen

`/admin/client-version`, in the sidebar under **Opérations**. One
`AdminDataTable` of four rows — the (app × platform) pairs migration 0032
created and that nothing can add to — with an **Modifier** action per row.

| Column | Value |
|---|---|
| Application | `MyWeli` / `MyWeli Pro`, from the app id |
| Plateforme | Android / iOS |
| Build minimum | the number, or « aucun » for 0 |
| Build recommandé | the number, or « aucun » for 0 |
| Lien | a `StatusChip` — configured, or **« manquant »** |

**The « manquant » chip is the point of the Lien column.** A platform with no
store URL is never blocked whatever the floor says (§4), so a floor set on a
row with no link is a setting that silently does nothing. Showing it as a status
rather than a URL is what makes that visible before someone relies on it.

### The edit dialog

Three fields: minimum build, recommended build, update URL. Not a single-field
`showReasonDialog` — that widget takes one sentence-cased text area and this is
two integers and a URL.

**Errors belong to fields, not toasts** (SYSTEM.md §830). That includes the
*server's* errors: `invalid_minimum_build`, `invalid_recommended_build`,
`invalid_update_url` and `recommended_below_minimum` all name a field, so they
attach to it via `FieldErrors.set` rather than surfacing as a snackbar the user
must remember while retyping. Only the outcome — saved, or `not_found` — is a
snackbar, and only after the dialog closes (a snackbar under an open dialog is
invisible and pruned from the semantics tree).

**A new validator, because none of the existing ones fit.** `Validators.amount`
rejects `0`, and `0` is the legal value meaning *no floor* — the most common
value on this screen. Reusing it would make the default state unsavable.

### The system gained a component, because it lacked one

The design-system pin refused a hand-built `AlertDialog` (§15: *"one
ConfirmDialog"*), and it was right to. But `ConfirmDialog` does not fit either:
it is a **decision** — at most one field, and it **pops on confirm**. A form has
to survive its own failure, because a server fault that names a field must
attach to that field with the dialog still open and the values still typed.
Popping first and reporting after is how an operator retypes three inputs from a
snackbar they can no longer see.

So `FormDialog` was added to the system rather than worked around in a screen —
the split is by **behaviour**: decide → `ConfirmDialog`, edit → `FormDialog`.
Both own their `AlertDialog` and both expose an entry point, so the pin's rule
stays a grep rather than a convention. It gained a second allowed file, not an
exception.

### What this screen deliberately does not do

- **No row creation or deletion.** The four pairs are a property of what we
  ship; the backend refuses to create rows for the same reason (§6), and an
  admin who could invent `com.myweli.typo` would get a row that governs nothing.
- **No "apply to all platforms".** iOS review latency means the same build ships
  days apart; a single control that moved both floors would be the easiest way
  to lock out an iPhone user for a build Apple has not approved yet.

## 13. What slice 2 changed about this spec

**The action is pinned, not inside `EmptyState`.** §8.1 said to reuse
`EmptyState` whole, action included, and that was right for every screen except
this one. The 2× golden showed why: on a 780dp floor phone the column grows past
the viewport and the button lands **below the fold**. Elsewhere you scroll, or
you leave — this is the one screen a user cannot leave, so its single way out
must never have to be hunted for. The message scrolls; the exit does not.

Worth recording *how* it was found: the widget test passed, because it scrolled
to reach the button first. Only looking at the picture caught it. The test now
taps without scrolling, so the fold is the assertion.

**Two seams the tests forced into the gate**, both instances of "a check that
cannot fire":

- it checked `AppConfig.useApiBackend` itself, which is a `bool.fromEnvironment`
  and false under `flutter test` — so every test exercised the early return
  rather than the gate. The caller decides whether to ask now;
- the platform came from `dart:io`, and a test VM is neither Android nor iOS, so
  the gate returned `ok` on the only machine that can run its tests.
