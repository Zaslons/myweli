# F3 — a session ends: refresh-token expiry, a logout that revokes, a ban that signs out

| | |
|---|---|
| **Module** | Backend auth (`backend/lib/src/db/refresh_exchange.dart`, the three auth repositories, new logout routes, the maintenance tick, the front door's IP limit); the four clients' sign-out (MyWeli, MyWeli Pro, the website's two BFFs, the admin console) |
| **Status** | **Approved 2026-12-01: the owner answered §11's eight questions « Approve as recommended », decisions 306–313.** Written the same day on the owner's « Start F3 first » (decision 305). Read once by an independent security reviewer told to refute it: 2 blockers, 13 should-fix and about 15 nits, all taken in or answered (§13). Nothing built. Next, each on the owner's word: the read-only count (§7 step 2), then the backend PR |
| **Owner** | the project owner: the answers, each merge, the production deploy |
| **Last updated** | 2026-12-01 |
| **PRD ref / phase** | Security model (BACKEND.md §3.1, threats T4, T17, T71) · V1 |
| **BACKLOG item** | B0.10, decision 305 (F3 of [consumer-store-packet.md](consumer-store-packet.md) §10) |
| **ROADMAP entry** | [2026-12-01-session-end-spec.md](../roadmap/entries/2026-12-01-session-end-spec.md) |
| **Skills checked** | myweli-backend-guardrails, myweli-verification-guardrails · [BACKEND.md](../BACKEND.md) §3.1, §7 |
| **Related** | [backend-refresh-rotation-atomic.md](backend-refresh-rotation-atomic.md) §9 (where these follow-ups were first filed) · [consumer-privacy-truth.md](consumer-privacy-truth.md) (the nightly prunes this one joins) · [deleted-owner-salon-purge.md](deleted-owner-salon-purge.md) (the rehearse-first precedent) |

OBSERVED = read in the code at `main` `38269fe9` (2026-12-01). INFERRED = reasoned from it. UNVERIFIED
= not checkable from the repository.

## 0. In one paragraph

Today a MyWeli session never ends, except when the person's account is deleted.
- **Refresh tokens never expire.** No table has an expiry column.
- **Rotated rows are never pruned.**
- **No client tells the server it signed out.** The apps clear their storage and the website clears
  its cookies, so a refresh token copied before « Déconnexion » stays valid until someone uses it.
- **A ban or a disabled admin blocks new sign-ins only.** Refresh reads neither `users.status` nor
  `admins.status`.

BACKEND.md §3.1 has promised a revoking logout since October, and the rotation spec filed these as
follow-ups. F3 builds them on the existing atomic exchange **without weakening its reuse detection**:
- an idle and an absolute lifetime per session, which end an **unrotated** token only;
- a logout route per principal that revokes the token's family;
- a ban (and a disabled admin) that deletes the sessions, and that refresh honours;
- a nightly prune;
- the four clients calling logout before they clear their state, and ending a session only when
  refresh truly refuses it.

## 1. Goal & scope

**In:**
- **Expiry** for all three principals: `refresh_tokens` (clients), `provider_refresh_tokens`
  (MyWeli Pro), `admin_refresh_tokens`.
- **Logout:**
  - `POST /auth/logout`, `/auth/provider/logout` and `/admin/auth/logout`;
  - each app and each website BFF calls it on « Déconnexion », best effort, before clearing.
- **The ban:**
  - a client ban deletes the client's sessions and, on the owner's answer, their devices (§11 Q5);
  - refresh refuses a banned client and a disabled admin.
- **The nightly prune**, in the maintenance tick.
- **The client fixes the review found:**
  - the website's BFFs clear a dead session's cookies;
  - the admin console signs out when its refresh is refused;
  - the app ends a session on a refusal (401), not on a 429 or a 5xx.

**Out:**
- « sign out every device » from a screen;
- revoking an access JWT already issued (≤ 15 min);
- binding a refresh token to a device;
- an alert on `outcome=reused` (still a rotation follow-up);
- the Apple refresh tokens (T79);
- the website's shared IP bucket itself (LAUNCH, open; §3.6 only keeps logout out of it).

## 2. What the code does today

| Fact | Evidence |
|---|---|
| Three tables, one shape: `token_hash`, owner, `family_id`, `rotated`, `rotated_at`, `created_at`; **no expiry column** | `migrations.dart:40-47`, `:133-141`, `:298-306` |
| One exchange for the three: claim, 30 s grace on the database clock, family revoke past it (repeated until it deletes nothing) | `backend/lib/src/db/refresh_exchange.dart` |
| What deletes rows today: the reuse revoke (a family); an account's deletion (cascade, or Pro's explicit `DELETE`); an admin password change (an owner). **Always a whole family or a whole owner** | `refresh_exchange.dart:83-89`; `postgres_provider_auth_repository.dart:694`; `postgres_admin_auth_repository.dart:175` |
| No logout route on the server | `backend/routes/auth/`, `routes/admin/auth/` |
| **The client app's logout:** clears the phone's session store; **MyWeli Pro's:** the same | `mobile/lib/services/api/api_auth_service.dart:375-378`, `:869-873` |
| **The website's two logouts:** clear their cookies, never reach the API | `web/app/api/auth/logout/route.ts`; `web/app/api/pro/auth/logout/route.ts` |
| The website's refresh cookies live 30 days and are re-set on every rotation (a 30-day idle cap) | `web/lib/session.ts:34,51`; `web/lib/bff.ts:132` |
| **On a refused refresh, the website answers 401 `session_expired` but keeps the dead cookie**, re-sent on every call | `web/lib/bff.ts:96-98`; `web/lib/bff-pro.ts:81-83` |
| **The app ends the session on any non-200 refresh,** a 429 or a 5xx included | `mobile/lib/services/api/refreshing_http_client.dart:158-161` |
| **The admin console has no ended-session listener:** after a refused refresh it stays « signed in » and shows « Veuillez vous reconnecter. » | `mobile/lib/providers/admin/admin_auth_provider.dart:48-52`; `admin_service.dart:87,521` |
| **A ban:** `users.status = 'banned'` blocks sign-in only; access is a stateless JWT verify; refresh never reads the status | `postgres_auth_repository.dart:484-490,508-523`; `backend/lib/src/auth/principal.dart:17` |
| **A disabled admin:** `admins.status` blocks login and a password change; refresh and the admin middleware never read it | `migrations.dart:294`; `postgres_admin_auth_repository.dart:104-105,150,190-205`; `routes/admin/_middleware.dart:14-24` |
| **Every `/auth/` and `/admin/auth/` path is limited to 10 per minute per IP** (T71). The website's BFF forwards no browser IP, so its visitors share Vercel's egress bucket | `backend/lib/src/security/origin_front_door.dart:54-67,172-191`; LAUNCH.md (open item) |
| Device tokens are keyed by user, not by session | `migrations.dart:429-441` |

## 3. Design

### 3.1 Expiry — on unrotated tokens only

**The data, migration `0054`, built to take no long lock:**
- `ALTER TABLE … ADD COLUMN family_started_at timestamptz` on the three tables. It is nullable with no
  default: a metadata change, so the tables are not rewritten while the old revision serves.
- **No backfill.** Reads use `COALESCE(family_started_at, created_at)`. A session that exists at the
  deploy starts its absolute clock at its current token (generous, and stated). From the deploy on:
  - a new session's first row writes `now()`;
  - a child copies its parent's value in `issueChild`, inside the exchange's transaction;
  - the shared `_issueInFamily` of each repository takes it as a parameter (consumer
    `postgres_auth_repository.dart:488,516`; Pro `:211,249,381,438`; admin `:120,200`).

**The rule.** Step 2 of the exchange already reads the presented row `FOR UPDATE`. It gains three
columns: `rotated`, `in_grace` (unchanged), and `expired`:
```sql
created_at < now() - @idle:interval
OR COALESCE(family_started_at, created_at) < now() - @absolute:interval
```

| The row | Answer | Log `outcome=` |
|---|---|---|
| unrotated, not expired | claimed and rotated (step 1, unchanged) | `rotated` |
| **unrotated, expired** | **refused, `refresh_invalid`; nothing rotated, nothing revoked** | `expired` |
| rotated, in the 30 s grace | a sibling, unchanged, **even if the parent crossed a limit within those seconds** (the website fires parallel refreshes) | `grace` |
| rotated, past the grace | **reuse: the family is revoked**, unchanged, whatever its age, as long as the row exists | `reused` |
| unknown (or pruned) | `refresh_invalid` | `invalid` |

- **Step 1's claim** gains `AND NOT expired` (the same two conditions), so an expired token is never
  rotated. Step 2 then tells « expired » from « unknown ».
- **Why expiry never turns off reuse detection:** a rotated token presented again past the grace
  means its family has another branch. That may be a thief's, whatever the age of the presented
  row. Today such a presentation revokes, and so it still will, as long as the row is kept (§3.5).
- **The limits:**
  - each principal has its own constants beside `kRefreshReuseGrace`: `kSessionIdle` and
    `kSessionAbsolute` for clients, Pro's pair, and the admin's (§11 Q1–Q4);
  - they are compared on the database clock, as the grace is, and inclusively, like the grace
    (`>=` survives);
  - « idle » is the age of the current token: each refresh mints a new row, so a person active
    within the limit stays signed in, up to the absolute limit.
- **The answer:** `401 refresh_invalid`, as today. The clients' handling of it is fixed in §3.7.

### 3.2 Logout

| Route | Body | Answer |
|---|---|---|
| `POST /auth/logout` | `{ "refreshToken": "…" }` | **204** whatever happened |
| `POST /auth/provider/logout` | same | 204 |
| `POST /admin/auth/logout` | same | 204 |

- **What it does:** one transaction under `retriedTransaction` (`backend/lib/src/db/transaction_retry.dart`),
  so a deadlock with a concurrent revoke or prune retries instead of answering 500.
  1. Read the family by the token's hash, without a lock.
  2. `DELETE FROM <table> WHERE family_id = @f`, **repeated until it deletes nothing**: the exchange's
     own revoke loop, which catches a child a racing refresh commits meanwhile.

  The whole family goes, the live token and its ancestors. Other devices' families are untouched.
- **Any row of the family serves,** an expired or rotated one included. Holding an ancestor already
  lets its holder revoke the family through reuse, so logout adds no power.
- **Authentication:** possession of the refresh token. No access token is required, because it may
  have expired by then.
- **No oracle:**
  - an unknown token gets 204;
  - a missing or malformed body gets `400 invalid_body`;
  - other verbs get 405.
- **The log line:** `INFO: auth_logout principal=consumer|provider|admin outcome=revoked|unknown
  request_id=…`. Never the token, its hash or an id.
- **An admin's logout** is also written to the admin audit log (`admin.logout`, the admin's id only).
- **The rate limit:** §3.6.

### 3.3 A ban signs out (§11 Q5)

**A client ban:**
- **`setStatus(id, 'banned')`**, in one transaction with the status change:
  - deletes the client's `refresh_tokens` rows, repeated until it deletes nothing (a sign-in or claim
    racing the ban commits a row the first snapshot missed);
  - on the owner's answer, deletes the client's `device_tokens`, so a banned person's phone stops
    receiving pushes.
- **The exchange** gains a per-table predicate, applied in **step 1 and step 2** (so a banned
  client's surviving row is neither rotated, nor graced, nor mistaken for reuse). It is answered
  `refresh_invalid`, logged `outcome=suspended`:
  ```sql
  EXISTS (SELECT 1 FROM users u WHERE u.id = <table>.user_id AND u.status = 'active')
  ```
  The predicate is `EXISTS` and not an `UPDATE … FROM users` join, because both tables have
  `created_at` and the join would make it ambiguous.
- **Lifting a ban** deletes the client's rows once more, so nothing minted in a race comes back. The
  person signs in again.
- **The audit row** of the ban carries the number of sessions and devices removed.

**A disabled admin:**
- the admin exchange gets the same predicate on `admins.status`;
- disabling an admin deletes their rows, as the password change already does.

**MyWeli Pro:** an account has no account-level status (a salon's suspension acts on the salon), so
nothing changes.

### 3.4 The nightly prune (§11 Q7)

The maintenance tick gains `refreshTokensPruned` and runs it **before** the demo reset and the salon
purge, which throw on purpose.

**Three rules per table**, each in batches of 5,000, at most 20 a night, each batch its own short
transaction, on the database clock:

| Rows | Pruned when |
|---|---|
| unrotated | `created_at` is past the idle limit (the token is dead) |
| rotated | `rotated_at` is past the idle limit. Reuse stays detectable for that long after a rotation |
| any row of a family | `COALESCE(family_started_at, created_at)` is past the absolute limit (the session is dead) |

- **A failure** logs `refresh_tokens_prune_failed` and answers `null`; the other prunes still run.
- **No index** is added: the count of §7 step 2 says the tables' size, and an index follows only if a
  batch is slow.

**The trade, stated:** a stolen token replayed after its rotated row is pruned (one idle limit after
the rotation) is `invalid`, not `reused`, and revokes nothing.

### 3.5 What does not change

- The access JWT stays 15 minutes and stateless. A revoked family does not kill an access token
  already issued: the residual BACKEND.md already states.
- The 30 s grace and the atomic claim are unchanged.

### 3.6 Logout and the per-IP limit (§11 Q6)

- **The front door:** every `/auth/` and `/admin/auth/` path counts against 10 calls a minute per IP,
  and the website's visitors share one bucket (§2).
- **The cost:** a logout that spends from it makes a neighbour's refresh more likely to be refused.
  A logout refused with 429 silently revokes nothing.
- **The change:** `isIpLimitedPath` excludes the three logout paths. A guess has to be a 256-bit
  token, and the answer is 204 either way, so the limit protects nothing there. The Cloudflare edge
  rule gets the same exception.

### 3.7 The clients

**Logout first:** each sign-out calls its logout route **before** clearing its state. The call is
best effort, with a 5 s timeout and any failure ignored, and the local sign-out always completes.

**The changes:**

| Client | Change | Reaches people |
|---|---|---|
| MyWeli and MyWeli Pro (apps) | `logout` / `logoutProvider` call the route first. The refresh client ends the session **only on a 401**: a 429, a 5xx or a transport failure keeps it (`refreshing_http_client.dart:158-161`). Account deletion skips the call, since its sessions are gone. A refresh in flight at logout does not save its tokens back | with the next builds |
| The website, client and Pro | each logout route (`web/app/api/auth/logout/route.ts`, `web/app/api/pro/auth/logout/route.ts`) sends its refresh cookie to the API, then clears. Both BFFs **clear the session's cookies** when refresh is refused (`bff.ts:96-98`, `bff-pro.ts:81-83`). Both logout routes check `Origin` / `Sec-Fetch-Site`, so a same-site page cannot force a logout | on the web PR's merge |
| The admin console | its sign-out calls `/admin/auth/logout` first. It **listens for an ended session** and returns to the login screen, as the apps do | its next deploy |

## 4. Contract (`docs/api/openapi.yaml`)

- **Three paths:** `POST /auth/logout`, `/auth/provider/logout`, `/admin/auth/logout`. Each takes
  `RefreshRequest` and answers 204, 400 `invalid_body` or 405.
- **The maintenance tick's answer** gains `refreshTokensPruned` (integer or null).
- **The web types** are regenerated.

## 5. Security

**The threat model (BACKEND.md §7):**
- **T4:** the expiry of unrotated tokens, with reuse detection kept for the idle limit; the logout
  revoke; the prune and its trade; the ban and the disabled admin.
- **T17:** a disabled admin is refused at refresh.
- **T71:** logout is outside the IP limit.
- **New T-row, « Logout »** (S/D/R):
  - no oracle (always 204), and possession of a token of the family as the proof;
  - no IP limit;
  - the website's logout checks its origin;
  - an admin logout is audited.

**BACKEND.md §3.1:** the « not built yet » and « no absolute expiry, never pruned » residuals are
replaced by what ships. These residuals remain:
- the 15-minute access JWT;
- no « all devices » sign-out;
- bearer refresh tokens bound to nothing;
- the reuse window bounded by the idle limit;
- **the admin console stores its session in the browser** (`SecureSessionStore` on the web,
  INFERRED readable by a script on that origin), which the admin limits bound;
- **a device keeps its push token after its session expires** unprompted, until the person signs out,
  signs in elsewhere, or is banned.

## 6. Tests (each watched red on the committed code)

| Test | Mutation that turns it red |
|---|---|
| An unrotated token idle past the limit → 401, `outcome=expired`, not rotated, family intact | drop the idle condition |
| A family past the absolute limit → refused, even with a fresh token | drop the absolute condition |
| `COALESCE`: a row with no `family_started_at` uses its `created_at` | drop the `COALESCE` |
| A child copies its parent's `family_started_at` | mint it with `now()` |
| **A rotated token past the grace revokes the family even when the row is old** (the thief branch survives otherwise) | filter step 2 on expiry |
| A rotated token in the grace gets a sibling even if the parent just crossed a limit | refuse expired before the grace |
| The limits are inclusive, on the database clock | `>` instead of `>=`; the instance clock |
| Logout deletes the whole family; another family of the same user survives | delete by `token_hash`, or by owner |
| Logout catches a child committed by a racing refresh | one `DELETE` instead of the loop |
| Logout with an unknown token → 204, nothing deleted; a missing body → 400; GET → 405, for each route | answer 404 |
| Logout paths are outside the IP limit; refresh paths are still inside | drop the exception, or widen it |
| A ban deletes the client's families (and devices, per Q5); a refresh after it → 401 `outcome=suspended` | drop the delete |
| **The predicate alone:** a banned client's surviving row is refused, not rotated, not graced, not « reused » | drop the predicate from step 1, or from step 2 |
| Lifting a ban deletes the rows minted in a race | drop the second delete |
| A disabled admin's refresh → 401 | drop the admin predicate |
| The prune: the three rules, in batches, live and recent rows kept, before the demo reset | an off-by-one, no batch bound, the wrong order |
| The tick answers `refreshTokensPruned`, `null` on a failure, and the others still run | — |
| The migration adds a nullable column and nothing else | a default, or a backfill |
| The constants: the owner's values (§11), pinned | — |

**The client tests:**
- **The app:**
  - logout calls the route before clearing, and clears even when the call fails or times out;
  - the session ends on a 401, not on a 429 or a 503.
- **The website:**
  - each logout sends its cookie and clears it;
  - a refused refresh clears the cookies;
  - a cross-origin logout is refused.
- **The admin console:** a refused refresh returns to the login screen.

The full backend suite runs with Postgres, and both twins get the same tests.

## 7. Rollout

1. This spec, the owner's answers, merge.
2. **Before the backend merge, a read-only production count**, by the precedent of B2 and B0.24:
   - rows per table, with the oldest `created_at`;
   - the live (unrotated) rows past each proposed limit: the sessions the deploy will end at their
     next refresh;
   - the rotated rows the first prune night would delete;
   - **client accounts whose only way in is the phone code,** which cannot be delivered while
     messaging is off. If any have a live session, **stop and ask** before merging: expiry would lock
     them out.
3. **The backend PR:** migration `0054`, expiry, the three routes, the IP exception, the ban, the
   admin predicate, the prune, the contract, BACKEND.md. It is reviewed, merged and deployed on the
   owner's word. The deploy is the yes for the first prune night, on the count of step 2.
4. **The web PR:** the logout routes, the cookies cleared, the origin check. Its merge deploys
   `myweli.com`.
5. **The apps:** the logout call, and the session ended on a 401 only. With the next builds.
6. **The admin console:** the logout call and the ended-session listener, on its next deploy.
7. **The reads after the deploy and after the first tick:**
   - no live row past the limits;
   - `outcome=expired` lines appearing, and no unexpected `reused`;
   - a logout from the website leaves no row of its family;
   - `refreshTokensPruned` is not null.

**Order and rollback:**
- The routes exist before any client calls them, and a client's call is best effort, so a build that
  ships first fails harmlessly.
- The migration is a metadata change. Rolling back to the previous revision is safe: the old code
  ignores the column, and its new rows carry NULL, which reads as `created_at`.

## 8. Edge cases

- **Offline at logout:** the phone signs out, and the token dies by expiry.
- **Two devices:** each has its own family. A logout on one leaves the other signed in.
- **A refresh racing a logout:**
  - if the claim commits first, its child carries the family id and the repeated `DELETE` takes it;
  - if the logout deletes first, the claim finds nothing and mints nothing.
- **A sign-in racing a ban:** the repeated delete takes the row the first snapshot missed. Lifting the
  ban deletes again.
- **The demo review accounts (T69):** each sign-in mints a fresh family, and their families expire
  like any other. The funnel smoke presents its tokens within seconds.
- **The website after expiry:** the cookies are cleared, and the next page shows the signed-out state
  instead of re-sending a dead token.
- **The admin console after expiry:** it returns to its login screen.

## 9. Performance

- **The exchange:** one more expression in step 2's read, and an `EXISTS` on a primary key for
  clients and admins.
- **The logout:** two or three statements on the `family_id` index.
- **The prune:** bounded batches at 03:30 UTC, sized by §7's count.

## 10. Not verified

| Item | How |
|---|---|
| How many sessions each limit ends at the deploy, and whether any phone-only account has one | §7 step 2's count |
| That `flutter_secure_storage` on the web keeps the admin session in script-readable storage | its package source, at the console's PR |
| That every released app build treats `refresh_invalid` as signed out (old builds in the stores) | each released build's client code, by tag |
| The Cloudflare edge rule's exact path list | the zone's rules, the owner (or `infra/cloudflare/`) at the backend PR |

## 11. Questions for the owner (each with a recommendation)

**Answered 2026-12-01: « Approve as recommended »**, decisions 306 (Q1: 90 days), 307 (Q2: 1 year), 308 (Q3:
Pro 30 days and 1 year), 309 (Q4: admin 30 minutes and 12 hours), 310 (Q5: yes to all three), 311 (Q6:
yes), 312 (Q7: from the first night) and 313 (Q8: the backend first).

1. **MyWeli (client) — the idle limit** (no refresh at all for that long, so sign in again)?
   *Recommended: 90 days.* The website's cookie already caps it at 30 days there.
2. **MyWeli (client) — the absolute limit?** *Recommended: 1 year.*
3. **MyWeli Pro — its own limits?** A salon's phone or tablet may be shared, and it opens client
   records. *Recommended: idle 30 days, absolute 1 year.*
4. **The admin console** (global access, a password sign-in)? *Recommended: idle 30 minutes, absolute
   12 hours* (OWASP ASVS 4.0.3 V3.3.2, level 2). Signing in again each working day is the cost.
5. **The ban:** a client ban deletes their sessions **and their devices**, and refresh refuses a
   banned client and a disabled admin, in this slice? *Recommended: yes to all three.*
6. **Logout outside the per-IP limit** (§3.6)? *Recommended: yes.*
7. **The first prune night:** delete from the first night, on the deploy's yes and §7's count? Or
   one count-only night first, like the salon purge? *Recommended: from the first night.* These rows
   are dead tokens, not people's data, and the count is read before the merge.
8. **The order of the PRs?** *Recommended:* the backend first (count, deploy), then the website, then
   the apps and the admin console in their next builds (§7).

## 12. Definition of done

- [x] Answers recorded as decisions 306–313; this spec → Approved (2026-12-01).
- [ ] The pre-merge count read; no phone-only account with a live session, or the owner's decision.
- [ ] Backend PR: §6's tests green and each watched red; analyze 0; format; the full suite with
      Postgres; contract; BACKEND.md §3.1 and §7; reviewed; merged; deployed; read back after the
      deploy and the first tick.
- [ ] Web, apps and admin console PRs merged; their reads.
- [ ] Feature branches and PRs; CI green; no attribution line.

## 13. Independent review (2026-12-01)

One security reviewer, told to refute this spec, read it against the code.
- **Blocker 1 — « no rate limit, like refresh » was false.** Every `/auth/` path is limited per IP,
  and the website's visitors share one bucket. Now §3.6 and Q6.
- **Blocker 2 — the first draft filtered expired rows out of reuse detection.**
  - A victim back after 90 days, presenting a token a thief had rotated, would no longer revoke the
    thief's branch.
  - The prune's two rules overlapped, leaving almost no detection window.
  - Now: expiry ends unrotated tokens only, rotated rows past the grace stay reuse until pruned by
    `rotated_at` (§3.1, §3.4), and a test pins it.
- **Should-fix, all taken:**
  - **The exchange:**
    - `outcome=expired` told from unknown (step 2's columns);
    - the ban predicate in step 2 as well as step 1;
    - the repeated delete at the ban and a delete at its lifting;
    - `admins.status` at refresh.
  - **The clients:**
    - the website's dead cookies cleared;
    - the admin console's missing ended-session listener;
    - the app ending a session on any non-200;
    - the Pro logout route's right file.
  - **Rollout:**
    - the migration rebuilt to take no lock (nullable, no backfill, `COALESCE`);
    - phone-only accounts in the pre-merge count, with a stop;
    - the first prune night made an explicit question (Q7);
    - devices of a banned client (Q5);
    - the admin limits re-recommended to ASVS level 2 (Q4).
- **Nits, taken:**
  - the grace sibling across a limit;
  - inclusive comparisons on the database clock;
  - `retriedTransaction` for logout, with no `FOR UPDATE`;
  - the prune before the demo reset;
  - the admin logout audited;
  - T17 and T71;
  - the residuals stated (bearer tokens, the console's browser storage, pushes after expiry);
  - a Pro-specific limit (Q3);
  - account deletion skipping the call;
  - a refresh in flight at logout;
  - the origin check on the website's logouts.
