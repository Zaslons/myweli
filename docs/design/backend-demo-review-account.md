# Demo review account — a public credential into a sandboxed salon

| | |
|---|---|
| **Status** | **Built** (2026-08-26) — the account-provisioning and console steps (§9) are owner-side |
| **Owner** | Sadreddine |
| **Last updated** | 2026-10-13 — a fifth demo lock: the account cannot delete itself ([demo-account-deletion-lock.md](demo-account-deletion-lock.md); §2, §3, §6, §8, §9 — built, not deployed) · 2026-10-05 — the companion path ([pro-companion-path.md](pro-companion-path.md)): two more demo locks (offer change, salon creation — §3, §6), the capture and every reset create and pin a live Pro offer row (§6.2), §9 step 3 needs no offer choice, and the on-screen refusal sentence of §2 — missing from the app until now — is built · 2026-09-24 — reviewer labels corrected (§2); demo-salon environment unrecorded + deletion not demo-locked (§9 notes) · 2026-08-26 — §10's questions decided (owner), reset designed |
| **PRD ref / phase** | store submission (mobile-external-testing.md §5.2) · V1 |
| **Related** | [backend-q1b-smoke-seam.md](backend-q1b-smoke-seam.md) (prior art) · [pro-salon-lifecycle.md](pro-salon-lifecycle.md) · [mobile-external-testing.md](mobile-external-testing.md) · BACKEND.md §7 **T69 (new)** |
| **Skills checked** | myweli-backend-guardrails · myweli-verification-guardrails |

## 1. Goal & scope

**Goal.** Both stores require working sign-in credentials when an app is
gated by a login. The Pro app opens to `/pro/login` and shows nothing without
one (`ProSplashScreen`'s `_routeWhenReady`), and none of its three methods can be
handed to a reviewer: Google/Apple signs the reviewer into a **fresh account**
— the registration funnel, not a dashboard — and the email OTP goes to an
address we control. This is the blocker for TestFlight external review and for
Play's *App access* declaration, which demands credentials that are
**reusable and bypass one-time passwords**.

What is needed: a fixed credential that signs a reviewer into a
**pre-provisioned, populated, permanently-draft salon**.

**In scope:** the Pro-realm seam (one identity, one fixed code), the sandbox
that bounds what the account can do, and the send-skip for `.test` addresses.

**Out of scope, with reasons:**

- **The consumer app needs no seam.** It opens to `/home` and is fully
  browsable signed-out (`splash_screen.dart:36`); a reviewer who needs an
  account can use Sign in with Apple or Google **as themselves** — consumer
  registration is open and that is the normal product. Booking notes for the
  review form ("bookings require salon confirmation; no money moves through
  the app") are store metadata, not code.
- **No admin-console access** for reviewers, ever.
- **No app changes.** The reviewer walks the existing email-OTP screens; the
  seam lives entirely server-side. Zero Flutter diff is a feature: nothing
  demo-related can ship in the binary.

## 2. The reviewer's experience (UX)

1. Open MyWeli Pro → the « Espace Pro » login screen.
2. Type `revue@myweli.test` in « Votre e-mail », tap « Continuer avec
   e-mail » (the app shows the normal « Code envoyé » state — the server sent
   nothing, see §5).
3. Type the fixed code from the review notes in « Code à 6 chiffres », tap
   « Se connecter ».

*Corrected 2026-09-24 (App Store audit): step 1 said « Se connecter par
e-mail », a label that exists nowhere in the app — the e-mail field sits
directly on the login screen under Google and Apple (`pro_login_screen.dart`).
The store-facing wording lives in [app-store-forms.md](app-store-forms.md) §8
and [play-store-forms.md](play-store-forms.md) §2.*
4. Land on the dashboard of « Maison Nala » (named « Salon Démo MyWeli »
   until 2026-10-11, §9) — a complete draft salon:
   3+ services, photos, a weekly schedule, a filled agenda and client list
   (manual bookings work on drafts by design — `booking_service.dart:301`,
   « the salon owns its calendar »), revenue on the dashboard, the works.

Everything a salon owner does daily works: agenda, manual bookings, clients,
catalogue edits, availability, journal, exports. The two things that do not
(publish, team invitations) fail with a clear French message (§6), and the
review notes say so up front.

*2026-10-13 — three things, for a reviewer in the app: deleting the account
is refused too* ([demo-account-deletion-lock.md](demo-account-deletion-lock.md)).
« Supprimer mon compte » stays visible — the reviewer has to see that
deletion exists (App Review 5.1.1(v)) — and the refusal comes after the
`SUPPRIMER` confirmation, with the same sentence; the reviewer stays signed
in. The two other locks (offer change, salon creation — §3) are not offered
by the app to this account: the app has no offer choice, and `canAddSalon`
is false for it.

**Copy** for the refusals:
« Compte de démonstration — cette action est désactivée. » (403,
`demo_account_locked`).

*2026-10-05 — that sentence was never on screen.* The App Store audit of the
companion path found it nowhere in the app: the publish refusal fell through
`api_pro_service.dart`'s message map to « Une erreur est survenue. », and the
invite refusal through `teamErrorMessage` to « Une erreur est survenue.
Réessayez. » — while the store notes promised the sentence. It is wired in on
`feat/pro-companion-path` for both refusals
([pro-companion-path.md](pro-companion-path.md) §2.2). "Zero Flutter diff"
(§1) stayed true for the seam itself; this is the app learning one more error
code, not demo logic in the binary.

## 3. API & contract

**No new endpoints and no shape changes** — the seam alters the behaviour of
three existing routes for exactly one identity:

| route | for the demo identity |
|---|---|
| `POST /auth/provider/email/otp/request` | 202 as always; **no mail sent, no OTP record, no budget reserved** |
| `POST /auth/provider/email/otp/verify` | the fixed code (constant-time) replaces the emailed one; everything downstream (session issue, LOGIN-ONLY 404, invitation bridge) unchanged |
| `POST /auth/provider/register` | same substitution — used exactly once, by us, to create the account through the real product (§9) |

`docs/api/openapi.yaml` is untouched: requests and responses are
byte-identical in shape. The 403 `demo_account_locked` is a new error code on
`POST /providers/{id}/publish` and the team-invitation route — those two enum
additions are the only contract diff.

*2026-10-05 — two more routes refuse the demo identity with the same 403
`demo_account_locked`* ([pro-companion-path.md](pro-companion-path.md) §3.2):
`PUT /providers/{id}/subscription` (an offer change — its credential is public
and the web dashboard accepts it) and `POST /me/salons` (creating salons).

*2026-10-13 — and a fifth:* `DELETE /me/provider`
([demo-account-deletion-lock.md](demo-account-deletion-lock.md) §3). The
complete list, with the service that answers each, is the header of
`backend/lib/src/auth/demo_seam.dart`; a test derives it from the code
(`backend/test/demo/demo_locks_inventory_test.dart`).

## 4. Data model

The demo account and salon are ordinary rows created through the ordinary
registration flow. Nothing marks them in the database — the identity itself is
the marker (§5), which means there is no flag an operator can forget to set or
accidentally set on a real salon.

**One tiny table** for the reset (§6.3): `demo_snapshot` — a single row
holding the curated salon document (`doc` jsonb), `provider_id`,
`captured_at`, and `last_reset_at`. Interface + in-memory + Postgres, like
every repository. *(The first draft claimed "no migration"; the automatic
reset is what changed that, and one row is the whole cost.)*

## 5. Architecture — the seam

### 5.1 The identity is a compile-time constant

```dart
/// lib/src/auth/demo_seam.dart
const String kDemoProviderEmail = 'revue@myweli.test';
```

`.test` is reserved by RFC 2606 §2 and can never be delegated in public DNS
— the address can never receive mail and can never belong to a real person.
The same structural argument as the Q1b smoke seam
([backend-q1b-smoke-seam.md](backend-q1b-smoke-seam.md) §3.1): the constraint
is not an allowlist an operator maintains, it is a property of the string,
and **no configuration mistake can widen it**. A constant rather than an env
var for the same reason: there is nothing to misconfigure.

### 5.2 The code comes from Secret Manager, and unset means absent

`DEMO_PROVIDER_CODE`, 6 digits (the app's OTP field and `isValidOtpCode`
already expect that shape, and the app must not change). Unset → the seam is
**absent**: the demo identity cannot sign in at all, which is the off switch
if the account is ever abused. Same posture as `SMOKE_OTP_SECRET`; same
boot-time warning when active in production, because a disclosure path
quietly left on is the failure mode worth engineering against.

### 5.3 A pure function, in the `boot_config.dart` shape

```dart
bool demoLoginAllowed({
  required String? configuredCode,   // null/short → seam absent
  required String email,
  required String code,              // constant-time compare
})
```

Routes call it and branch; `ProviderAuthRepository` never learns the seam
exists — the same layering argument as Q1b §3.2. The request route
additionally short-circuits before the repository AND before the send budget:
a `.test` address is structurally undeliverable, so attempting the send would
convert every demo login into a failed Resend call that still consumed a
`cold` budget unit (reserve-before-send is deliberate and stays).

### 5.4 The send-skip generalises, cheaply

While here: **`BudgetedEmailProvider.send`** — the wrapper every send passes
through, and crucially the layer that reserves budget BEFORE delegating —
refuses any `to` ending in `.test` (`ok: false, error: 'unroutable'`) before
the reserve. This also stops the subscription scheduler's future notices to
the demo owner (trial-expiry warnings) from burning budget on an address that
cannot exist. *(First drafted into `ResendEmailProvider`, which is the wrong
layer: the budget is already spent by the time the raw provider runs —
verified against `email_provider.dart` before writing this, not after.)*

## 6. Security & authz — design the room, not the lock

**The credential is public by design.** It will be printed in App Store
Connect review notes and Play's App access form, both read by third-party
staff. Rotation, lockout and brute-force analysis are therefore secondary:
assume everyone has the code, and bound what it opens.

What a holder of the code can do — and the mechanism that bounds each:

| capability | bound by |
|---|---|
| see/edit the demo salon | ownership checks (T50) — the account owns exactly this salon; every other salon's data returns 403 exactly as for any account |
| manual bookings, clients, catalogue, exports | per-identity rate limits (`LIMIT_*`), same as any account; all writes land on the demo salon only |
| **publish** | **refused, structurally** (§6.1) — the salon can never appear on myweli.com, in discovery, or in the sitemap, and can never fire a site rebuild |
| **team invitations** | **refused** — the only surface that emails an arbitrary third party (« X vous invite ») from an authenticated session; a public credential must not become a mail cannon |
| uploads (photos, KYC) | existing signing rate limits; own-prefix storage |
| sessions | normal JWT + rotating refresh; many holders share one account, which is fine — reuse-detection revokes families as designed |
| junk / defacement inside the demo salon | the **7-day automatic reset** (§6.3) — restore from snapshot, wipe + regenerate |
| **offer change** *(2026-10-05)* | **refused** — a tier switched by a reviewer survived the weekly reset (the reset only extended `paidUntil`, and the subscription update leaves `tier` alone when none is given), and a switch to Réseau would have opened « Ajouter un salon » on the demo account |
| **salon creation** *(2026-10-05)* | **refused** — `POST /me/salons` had no demo lock, so the public credential could create real draft salons once the demo salon was on a live Réseau offer |
| **deleting the account** *(2026-10-13)* | **refused** — `DELETE /me/provider` had no demo lock: only the 409 `future_bookings` stood in the way, about two and a half days out of seven, and the account could cancel those bookings itself. Nothing recreates the identity automatically, so one deletion would have ended every later review until the demo was rebuilt by hand ([demo-account-deletion-lock.md](demo-account-deletion-lock.md)) |

### 6.1 The publish refusal

`SalonProvisioningService.publish()` resolves the salon's **owner membership
email** (the membership rows already carry it — `_ensureOwnerRow` writes it)
and refuses with 403 `demo_account_locked` when it is `kDemoProviderEmail`.
In the service, not the route, for the reason the rebuild fires live in
services: no future caller can route around it. The same check, same error,
in `TeamService.invite`. *2026-10-05: and on the two routes added in §3 — the
offer change and salon creation ([pro-companion-path.md](pro-companion-path.md)
§3.2).* *2026-10-13: and on the account's own deletion — keyed there on the
calling account's e-mail, the caller being the subject
([demo-account-deletion-lock.md](demo-account-deletion-lock.md) §5).*

Draft is not a degraded state for review purposes — the dashboard is fully
functional on drafts by design (T51), which is precisely why the sandbox
costs the reviewer nothing.

### 6.2 The automatic reset — one mechanism, three problems

**Owner decision (2026-08-26): the demo resets automatically every 7 days.**

*2026-11-30 — it ran every 7 or 8 days until B16.2's cadence fix: the gate compared exactly 7 days with a nightly tick whose `now` moves by tenths of a second, and every reset in the 30 days of logs fell on the 8th night. It is now due from 6 d 12 h after the last reset, every 7th night ([demo-reset-cadence.md](demo-reset-cadence.md), decision 289), in production since 2026-11-30 (`myweli-api-00067-ffv`).*

The design makes that one mechanism answer three of §10's original questions
at once:

1. **Junk & defacement** — anyone holding the public code can fill the demo
   salon's agenda, rename it, or upload photos. The reset restores the salon
   **document** (name, description, services, photos, availability) from a
   snapshot captured after the owner curates it once through the real app.
2. **A live-looking agenda, forever** — restoring *frozen* bookings would show
   September dates in January. So the reset wipes the salon's appointments and
   clients and **regenerates a small fixed agenda with dates relative to now**
   (a few completed, one today, a couple upcoming), through the real
   `bookManual` path so the rows — and the auto-created client records — are
   exactly what the product produces.
3. **Trial expiry** — rather than a human remembering a periodic `markPaid`
   (a human pretending to be a cron) or a demo-exempt trial (a special case
   inside *real* billing logic, the kind of carve-out that bites later), the
   reset **extends the demo subscription's paid coverage** as it runs. Demo
   concerns stay inside the demo module; billing logic stays untouched; a
   future reviewer never sees an expired banner.

   *2026-10-05 — the capture and every reset now **create and pin** the row*
   ([pro-companion-path.md](pro-companion-path.md) §3.3): both ensure the
   demo salon **has** a subscription row (created if absent), pin
   `tier = 'pro'` and set `paidUntil = now + 30 days`. Until now the reset
   only updated an existing row (`update` changes nothing when no row
   exists). That was harmless while the owner chose the offer in the app
   (§9 step 3). The Pro app no longer offers a choice, the web choice is
   demo-locked, and the publish-time trial of the companion path never fires
   for this salon (its publish is refused first). So the demo module is the
   only writer left for this row. It writes the row at the **capture** too,
   not only at the reset: a capture restarts the 7-day reset clock, so with
   the reset alone, a demo salon recreated and captured would have shown the
   setup state for up to 7 days. A row the capture creates also gets the
   ordinary `trialEndsAt = now + 90 days`, a fallback that still reads as
   live if the resets ever stop. Pinning the tier also undoes any switch a
   reviewer made before the offer change was locked
   (`demo_reset_service.dart` `_pinDemoOffer`; tests in
   `backend/test/demo/demo_reset_test.dart`, including « a demo with NO offer
   row gets one at capture: pro, paid 30 days »).

**Mechanics.**

- **Capture**: `POST /admin/demo/snapshot` (admin-authenticated) stores the
  current demo-salon document. Owner-triggered once after curating — and
  re-triggerable any time the demo is improved. *2026-10-05: it also pins the
  demo offer, as the reset does (step 3 above).*
- **Schedule**: the reset **rides the existing daily subscriptions cron** as
  `tickIfDue(now)` — a no-op unless ≥7 days since `last_reset_at`. The cron
  route's own comment reserves extraction of `/internal/cron/maintenance` for
  the day a third task arrives; this is that task, but it is *due-gated
  internally*, so it would need its own cadence logic even on a dedicated
  job — riding is strictly cheaper: no new Scheduler job, no new audience,
  nothing new that can stop silently. The comment is updated to record this.
- **Safety, in the code and not the operator's head**: every destructive step
  re-verifies the target salon's owner-membership email is
  `kDemoProviderEmail` before acting, and the whole reset is a no-op when the
  seam is absent or no snapshot exists (logged, not silent).
- **No rebuild fires** — the salon is draft before and after; the reset never
  touches `status`.
- *2026-11-25 — until B16.2, the restore reached neither the services nor,
  in Postgres, the hours* ([demo-reset-restore.md](demo-reset-restore.md)).
  It sent the snapshot through `updateProfile`, which writes only the salon's
  document, so a reviewer's services, hours and before/after pairs stayed
  for the next reviewer. The restore now puts them back through their own
  writers, leaves `featured` and the rating to their owners, and refuses a
  snapshot it cannot apply (`refused:bad_snapshot`). In production since
  2026-11-26 (`myweli-api-00060-bwq`); the first fixed reset is due
  2026-11-30 03:30 UTC.

### 6.3 Threat-model delta — new row T69

**T69 — demo review account** (S/E/D): a deliberately public credential into
production. Spoofing a real user: impossible structurally (`.test`).
Elevation: bounded by ownership + the two refusals; the account is an
ordinary provider account with two capabilities subtracted, never a special
path with capabilities added. *(2026-10-05: four — offer change and salon
creation joined publish and invite, [pro-companion-path.md](pro-companion-path.md)
§6.)* *(2026-10-13: five — the account can no longer delete itself,
[demo-account-deletion-lock.md](demo-account-deletion-lock.md) §6.)* Disclosure of others' data: none reachable.
DoS/abuse: per-identity rate limits; the off switch is unsetting
`DEMO_PROVIDER_CODE`; junk data accumulates only inside the demo salon (§10
resets). Residual, stated: someone who signs in can deface the demo salon's
own content — visible to the next reviewer only, and cured automatically
within 7 days by the reset (§6.2), or immediately by re-running it.

## 7. Performance

One string comparison per OTP request/verify (the constant-time compare runs
only for the demo identity); one membership read on `publish()` — a rare,
owner-initiated call. Nothing on any hot path.

## 8. Testing plan

Unit (`demo_seam_test.dart`): allowed only when code configured ∧ email
matches ∧ code matches; short/unset code → absent; wrong identity with the
right code → false; constant-time compare used (structural assertion).

Route tests: request for the demo identity sends nothing and reserves no
budget (a recording `EmailProvider` + a recording `SendBudget` both stay
empty) while returning 202; verify with the fixed code issues a session;
wrong fixed code → the normal error, no lockout interference for other
identities; **seam unset → the demo identity behaves exactly like any
unknown address** (the absence case, asserted, not assumed); a **real**
address with the demo code → normal flow untouched (the non-interference
case, the one that matters most).

Service tests: publish on the demo-owned salon → 403 `demo_account_locked`
and **no rebuild fired** (a recording notifier stays empty — this composes
with the [rebuild slice](backend-web-rebuild-hook.md)); invite from the demo
salon → 403; both refusals keyed on the membership email, watched red by
mutating the constant.

Send-skip: a `.test` recipient is refused before the budget reserve (the
recording budget stays empty).

Reset (`demo_reset_test.dart`): due-gating (6 days → no-op, 7 → runs, runs
again only 7 days later); restore actually reverts a defaced document;
appointments/clients wiped and regenerated relative to `now` (asserted
against the injected clock); subscription coverage extended and notices
cleared; **a non-demo salon is untouchable** — the safety check keyed on the
membership email, watched red by mutating the constant; seam absent or no
snapshot → logged no-op; **no rebuild fires** (recording notifier empty).

Each guard watched red; comments stripped before any source-level match; the
mutation list recorded in the PR.

*2026-10-05 additions* ([pro-companion-path.md](pro-companion-path.md) §8):
`PUT /providers/{id}/subscription` and `POST /me/salons` → 403
`demo_account_locked` for the demo identity; the reset **creates** the row
when none exists and **pins** `tier = 'pro'` over a switched one.

*2026-10-13 additions* ([demo-account-deletion-lock.md](demo-account-deletion-lock.md)
§9): `DELETE /me/provider` → 403 `demo_account_locked` for the demo identity,
with and without upcoming bookings, nothing mutated, and the same rows erased
under any other address as the control; the inventory of the locks, derived
from the code.

## 9. Rollout

1. Land the seam (one PR: seam + refusals + send-skip + tests + this spec's
   status flip).
2. Mint `DEMO_PROVIDER_CODE` (Secret Manager, pinned version in
   `service.yaml` per the pinning convention), deploy.
3. **Owner, through the real app** (staging first as rehearsal, then prod):
   register `revue@myweli.test` with the fixed code, build « Salon Démo
   MyWeli » — 3+ services, photos, schedule, a plausible agenda of manual
   bookings, the 90-day trial offer. No seed script: the demo salon is
   created through the product it demonstrates, which is itself a rehearsal
   of the salon-onboarding flow.

   *2026-10-05 — recreating the demo no longer involves an offer choice.* The
   Pro app offers none any more, on either platform (App Store 3.1.3(f),
   [pro-companion-path.md](pro-companion-path.md)), and the demo salon cannot
   go live, so the first-publish trial never starts for it. Its offer row
   comes from the **snapshot capture** (`POST /admin/demo/snapshot`, the last
   step of curating), which creates the row if absent and pins Pro, paid
   30 days. Every weekly reset then does the same (§6.2). So a recreated demo
   shows « Offre Pro active » as soon as it is captured. It does not wait
   7 days for the first reset, which the capture's restart of the reset clock
   would otherwise impose ([app-store-forms.md](app-store-forms.md) §13
   point 3).
4. Paste the credentials into both consoles' review forms.
5. ~~After store approval, the code MAY be rotated or unset between review
   cycles; the account data stays.~~ **Corrected 2026-12-03:** the code stays
   set. Google asks for sign-in details that work at all times, and re-reviews
   apps on its own calendar
   ([client-review-account.md](client-review-account.md) §1.1, §6). Unset it
   only to close an abused account.

**Ops note:** ~~the trial expires after 90 days … a periodic admin `markPaid`
keeps the demo clean~~ — superseded by §6.2: the weekly reset extends the
demo subscription's coverage, so no operator task exists. (Kept for the
record: `markPaid` on the demo salon would have been safe — its republish
branch cannot fire on a never-published salon.)

**Rollout gains one step:** after curating the salon (step 3), capture the
snapshot — `POST /admin/demo/snapshot` — before pasting credentials into the
consoles.

**Recorded 2026-10-14 — the snapshot re-saved after a description fix.** The
salon's public description read « …de  beauté… dans un cadre chakereux »; the
owner asked for the typo to be fixed. Done through the Pro app on the demo
account (« Profil du salon » → « Description » → « Enregistrer »: « de
beauté », « chaleureux »; the owner preview, which re-reads the server, shows
it), then `POST /admin/demo/snapshot` **200** (`provider_1787778426683705`)
with the admin credentials read from Secret Manager at run time and never
shown, one login attempt. Without the re-save the weekly reset would have
restored the typo. The re-save restarts the reset clock. Not changed, noted:
the description has no final full stop; the address reads « marcory ».

**Recorded 2026-10-11 — the demo salon lives in PRODUCTION** (`provider_1787778426683705`;
the weekly reset ran there on 2026-10-07, staging held no demo activity and has
since been deleted). The owner, signed in as the demo identity on the TestFlight
build, renamed it **« Maison Nala »** and uploaded its logo, then recaptured
the snapshot — production log: demo sign-in 10:29 UTC, upload sign + two
`PATCH /providers/provider_1787778426683705` 10:29–10:30, `POST /admin/demo/snapshot`
**200** at 10:37. Why a new name: « Salon Démo MyWeli » showed « Démo » in every
App Store screenshot, and a MyWeli logo in the salon's circle would read as
« MyWeli's salon » rather than « your salon, run with MyWeli ». « Maison Nala »
was chosen by the owner from three candidates that web searches found unused by
any salon in Côte d'Ivoire (eight checked; Ahou Beauté collides with the
booking app Ahoufé, Kady/Kadi with five Ivorian beauty businesses, Adjoua and
Bintou with *Aya de Yopougon*). Caveat recorded at the time: « Nala » evokes
*The Lion King* — no animal in the logo for that reason. The logo is original,
drawn for the demo (an ivory Didot « N » and « MAISON » in a ring on clay,
`#96402A` / `#F5E9DA`, contrast 5.7:1), safe inside the app's circle crop:
[assets/demo-salon/maison-nala-logo.png](assets/demo-salon/maison-nala-logo.png)
(1024 × 1024, opaque — what was uploaded) and its
[SVG source](assets/demo-salon/maison-nala-logo.svg) (live text: re-rendering
needs macOS's Didot and Avenir Next). **If the demo identity is ever lost**
(the deletion risk below), re-curate under this name with this file, then
recapture.

> ~~**Unrecorded as of 2026-09-24**~~ — *answered 2026-10-11, see the record
> above.* The original note, kept for the history:
>
> **Unrecorded as of 2026-09-24 — check before anything else happens.** The
> roadmap shows the owner curated « Salon Démo MyWeli » around 2026-08-26/27
> (`2026-08-27-status-bar-and-lightbox`, `2026-08-27-gallery-set-cover`) and
> that a snapshot **recapture** is owed after the real logo upload
> (`2026-08-27-salon-logo`). Nothing records **which environment** holds the
> curated salon (step 3 says staging first, then prod), nor whether the
> snapshot was ever captured **in production**. Production has been down
> since the billing account closed on 2026-09-16, so none of it can be
> checked today. **Once prod is back, and BEFORE anything touches the staging
> database** (it may hold the only curated copy, and stopping, resetting or
> retiring it would lose that copy): sign in as the demo identity against prod, confirm
> the salon (services, photos, agenda, the 403 on publish and invite), upload
> the logo, recapture the snapshot, and write the date and the environment
> here. Owner checklist: [app-store-forms.md](app-store-forms.md) §13.
>
> **2026-10-13 — closed in code, not yet in production.** The paragraph below
> is the finding as written on 2026-09-24. `DELETE /me/provider` now refuses
> the demo identity with 403 `demo_account_locked`, before the agenda gate
> ([demo-account-deletion-lock.md](demo-account-deletion-lock.md)) — built on
> `fix/demo-account-deletion-lock`, **not deployed**: until production serves
> it, everything below is still the real state, and the review notes to
> paste stay the ones in force ([app-store-forms.md](app-store-forms.md) §8:
> one dated line decides). Its « probably keeps restoring an
> orphaned salon (INFERRED) » is now observed, on the in-memory repositories:
> the reset does keep running on the orphaned salon and never recreates the
> identity. What remains after the deploy: an identity lost out of band (a
> database operation) is still not recreated automatically — re-register,
> re-curate, recapture, as below; and since the code is public, someone
> else can register the address first
> ([demo-account-deletion-lock.md](demo-account-deletion-lock.md) §2).
>
> **The demo identity is not protected from deletion** (found by the same
> audit). Publish and invite are demo-locked; `DELETE /me/provider` is not.
> The only thing that stops a reviewer's deletion is the 409
> `future_bookings`, and the reset (§6.2) creates upcoming appointments only
> at +1 and +2 days (`demo_reset_service.dart`), so for most of each week
> nothing stops it. A deleted identity is not re-created: the next login
> falls into `provider_not_found`, and the reset probably keeps restoring an
> orphaned salon (INFERRED from the code, not run). Mitigation chosen for now: the App Store review notes ask reviewers
> not to delete the shared account and to test deletion end to end on a
> fresh Sign in with Apple account ([app-store-forms.md](app-store-forms.md)
> §8). If it happens anyway: re-register through the app, re-curate,
> recapture. The code alternative — the reset re-provisions a missing
> identity — is listed in app-store-forms.md §14, not built.

## 10. Decisions (were open questions — owner, 2026-08-26)

1. **Reset cadence: automatic, every 7 days** — designed in §6.2.
2. **Trial expiry: folded into the reset** (§6.2 point 3). A periodic manual
   `markPaid` is a human pretending to be a cron; a demo-exempt trial is a
   special case inside real billing logic. The reset extending coverage keeps
   demo concerns inside the demo module.
3. **Play App access wording, as proposed**: the form entry reads — email
   `revue@myweli.test`, code `<the 6 digits>`, both static and reusable; no
   real one-time password is sent for this identity. *(The App Store
   equivalent — code in the Password field, English notes with the French
   labels — is [app-store-forms.md](app-store-forms.md) §8, 2026-09-24.)* The fallback (a
   dedicated password field in the app) stays a documented contingency, built
   only if a reviewer rejects this shape.

## 11. Definition of done

- [ ] `analyze` 0 · format clean · full backend suite green · mutations red.
- [ ] OpenAPI error-enum additions in the same PR; threat model T69 added.
- [ ] Boot warning when the seam is active in prod, asserted by a test.
- [ ] Spec status → Built; cross-linked from `demo_seam.dart`, the two
      refusal sites, and `mobile-external-testing.md` §5.2.
- [ ] The store-side halves (§9 steps 2-4) listed as owner tasks, never
      claimed done from here.
