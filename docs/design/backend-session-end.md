# F3 — a session ends: refresh-token expiry, a logout that revokes, a ban that signs out

| | |
|---|---|
| **Module** | Backend auth (`backend/lib/src/db/refresh_exchange.dart`, the three auth repositories, new logout routes, the maintenance tick, the front door's IP limit); the four clients' sign-out (MyWeli, MyWeli Pro, the website's two BFFs, the admin console) |
| **Status** | **Approved 2026-12-01** (§11, decisions 306–313). **The backend is live** (§14): #948 merged 2026-12-02 (`54e860f5`) and deployed the same day (revision `myweli-api-00069-klf`), after the read-only count (§14.1). The Cloudflare rule exempts the three logouts since 2026-12-02 09:34 UTC. **The website is live** (§15): #949 merged 2026-12-02 11:24 UTC (`c958f162`) and read back on myweli.com. **The two apps are merged** (§16): #950, 2026-12-02 (`c86ee454`); they reach people with the next builds. **The admin console is live** (§17): #951 merged 2026-12-02 (`180eac6f`) and deployed the same day. **The first prune night removed exactly what the count predicted** (§18.2). Written 2026-12-01 on the owner's « Start F3 first » (decision 305); read once by an independent security reviewer told to refute it (§13). Left: the next builds of the two apps, and a real sign-out on a phone |
| **Owner** | the project owner: the answers, each merge, the production deploy |
| **Last updated** | 2026-12-03 (§18, read in production after the first night) |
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
| ~~How many sessions each limit ends at the deploy, and whether any phone-only account has one~~ | Read 2026-12-01 (§14.1): none phone-only |
| ~~That `flutter_secure_storage` on the web keeps the admin session in script-readable storage~~ | Read in `flutter_secure_storage_web` 2.1.1 (2026-12-02): yes. `localStorage`, encrypted with a key stored raw beside it (§17.4) |
| That every released app build treats `refresh_invalid` as signed out (old builds in the stores) | each released build's client code, by tag |
| ~~The Cloudflare edge rule's exact path list~~ | Read at the backend PR from `infra/cloudflare/96-api-front-door.sh`: the three prefixes. The script carries the logout exceptions, and the live rule has them since 2026-12-02 (§14.2) |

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
- [x] The pre-merge count read; no phone-only account with a live session (§14.1).
- [x] Backend PR: §6's tests green and each watched red; analyze 0; format; the full suite with
      Postgres; contract; BACKEND.md §3.1 and §7 (§14.3); reviewed; merged; deployed; read back after the
      deploy and the first tick (§18.2).
- [x] Web, apps and admin console PRs merged (#949, #950, #951); the website and the console read in
      production.
- [ ] The two apps read on a real phone, with their next builds: a sign-out, then
      `auth_logout … outcome=revoked` in the server's log.
- [x] Feature branches and PRs; CI green; no attribution line.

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

## 14. As built — the backend PR (2026-12-01)

Branch `feat/f3-session-end-backend`, from `main` `27d57033`.

### 14.1 The count before the merge (§7 step 2)

Read 2026-12-01 21:52 UTC on the owner's « Yes, run the count », by B2's method:
- **How:**
  - the Cloud SQL Auth Proxy on the owner's gcloud login, stopped afterwards;
  - `DATABASE_URL` read into memory and never printed;
  - `default_transaction_read_only=on`, the reads inside `BEGIN READ ONLY … ROLLBACK`;
  - counts and dates only.
- **The control:**
  - a `CREATE TEMP TABLE` was refused on production;
  - on a throwaway database (all 53 migrations, one seeded row per case) the same statement passed without the setting and was refused with it;
  - every count on the throwaway matched its hand-worked value.
- **The stop is not met:** no client account and no Pro account has no way in but the phone code (no Google, no Apple, no proven address).
- **What the deploy ends**, at each session's next refresh (live = unrotated):

| | Live rows | Ended | Kept | Accounts |
|---|---|---|---|---|
| Clients (90 days) | 21 in 13 families | 6 | 15 | 4 of 8 sign in again |
| MyWeli Pro (30 days) | 62 in 35 families | 16 | 46 | 1 of 6 |
| Admin (30 minutes) | 12 | 12 | 0 | the owner, on the console |

  More live rows than families are the grace siblings that today never die.
- **The first prune night:**
  - clients 6 rows, 11 counting the rotated rows with no `rotated_at`;
  - Pro 75 rows (80);
  - admin all 34 rows.
  - The tables are 48 to 128 kB, so no index is needed.
- **Bans:** no client is banned and no admin is disabled today.

### 14.2 What shipped, and where it departs from §3

- **The exchange** (`refresh_exchange.dart`):
  - each table is one `RefreshTable` constant: the table, its owner column, its `SessionLimits`, and its owner predicate (`kClientRefreshTable`, `kProRefreshTable`, `kAdminRefreshTable`);
  - step 1 claims only a row within the limits whose owner is active;
  - step 2 reads `rotated`, `in_grace`, `expired` and `active`, and answers in that order: `suspended`, then `expired` for an unrotated row, then `grace`, then `reused`;
  - a child copies `COALESCE(family_started_at, created_at)` from its parent. A session from before 0054 therefore starts its absolute clock at its current token, as §3.1 says.
- **Two outcomes** join `RefreshOutcome`: `expired` and `suspended`. Both answer `401 refresh_invalid`.
- **Logout:**
  - `revokeFamilyByToken` reuses the reuse revoke's loop (`deleteFamilyUntilEmpty`);
  - each store wraps it in `retriedTransaction`;
  - the routes read the body as the refresh routes do: a non-text value is the middleware's `400 invalid_body`.
- **The ban:**
  - `AuthRepository.setStatus` now answers `StatusChange` (the user, and `sessionsEnded`);
  - the status and the delete loop share one transaction, in both directions.
  - **Departure:** the devices are removed by `AdminUserService` through `DeviceTokenRepository.deleteForUser`, after the status commits, not inside its transaction:
    - the device registry is the push module's store, and both twins go through it, as the erasure does;
    - a crash between the two leaves the devices, and banning again removes them;
    - `deleteForUser` now answers the count;
    - the audit row carries `{sessionsEnded, devicesRemoved}` on a ban and `{sessionsEnded}` on a lift.
- **A disabled admin:**
  - no route disables an admin; it is an operator's SQL. So the admin predicate is the guard, and « disabling deletes their rows » (§3.3) has no code path to live in.
  - **the runbook therefore:** whoever disables an admin by SQL deletes that admin's `admin_refresh_tokens` rows in the same act. Otherwise re-enabling the admin revives a surviving row still inside the 30-minute idle limit (BACKEND.md T17).
  - the in-memory twin has a test seam, `setStatusForTest`.
- **The prune** (`refresh_token_prune.dart`):
  - each batch deletes by primary key from a `LIMIT`ed sub-select and re-checks its rule on the rows it locks;
  - a rotated row with no `rotated_at` (rotated before 0037) is pruned, as the exchange already treats it as rotated long ago;
  - the batch and the bound are 5,000 and 20, per rule per table.
- **The per-IP exception:** `kIpUnlimitedLogoutPaths`, matched exactly. The Cloudflare rule's script (`96-api-front-door.sh`) carries the same three paths with `ne`, and a test pins the two sets equal. **The live edge rule carries them since 2026-12-02 09:34 UTC**, on the owner's « Yes, update the rule »: steps 1 and 5 of the script only, read back, then bursts of 15 requests — 45 logouts in a row all answered by the server, `/auth/refresh` and `/admin/auth/refresh` still blocked by Cloudflare from the 11th. Before it, the 13th logout of a burst was refused.
- **The admin console's label** « Déconnexion admin » for `admin.logout` (`audit_actions.dart`), because a test requires one for every code the backend writes.

### 14.3 Tests, each watched red

- `test/auth/session_end_test.dart`, 37 tests: the three in-memory twins, the logout routes, the ban service, the refresh route's two new lines, the per-IP exception.
- `test/db/postgres_session_end_test.dart`, 43 tests, on a database of its own: the three Postgres twins, the boundaries exact on one transaction's `now()`, the two racing revokes held by an advisory lock, the prune, the migration.
- Updated: the tick's order and answer, the prune's wiring, the 429 contract (selected by `isIpLimitedPath`; the logout paths document 204, 400 and 405), the edge script's exceptions.
- 53 mutations, each applied to the committed code and each turning its test RED for a test failure (not a compile error), the file restored after each (six more after the review, §14.4: five RED, and `FOR UPDATE` green, explained there):
  - **expiry:** the idle condition dropped (SQL and memory); the absolute condition dropped (SQL and memory); the `COALESCE` dropped; a child minted with `now()` (each of the six stores); step 2 filtered on expiry; memory refusing expiry before the rotation; an expired token refused before the grace; `<=` for `<` (SQL and memory); the wall clock (`clock_timestamp()`) for the transaction's; an unrotated row always answered unknown; `refresh_expired` for `refresh_invalid`; the client's idle at 91 days;
  - **logout:** by token hash (SQL and memory); by owner; one DELETE instead of the loop; 404 for an unknown token (client and admin routes); the admin's audit row skipped; `revoked` and `unknown` swapped in the line;
  - **the per-IP limit:** the exception dropped; widened to a prefix; a 429 documented on a logout; one path dropped from the edge script;
  - **the ban:** no delete (SQL and memory); a lift that deletes nothing (SQL and memory); one DELETE instead of the loop; the devices kept; the client predicate off in step 1, in step 2, and in memory; the admin predicate off (SQL and memory);
  - **the prune:** stopping after one batch; no bound; rule A on rotated rows; a NULL `rotated_at` kept; rule C off; run after the demo reset; wired to a fake;
  - **the migration:** a `DEFAULT now()`; a backfill;
  - **the console:** the « Déconnexion admin » label removed.
- **A first pass** reported three without a result: two did not apply (the code had been reformatted), and one failed to compile (it lost a null promotion). Corrected to the real text, all three are RED.
- **Not mutated, and why:** the prune's re-check of its rule on the rows it locks — a defence against a concurrent change that no test drives.
- **The suites:** `dart analyze --fatal-infos --fatal-warnings` 0 issues; `dart format` clean; the full backend suite with Postgres 3,529 passed, 3 skipped; web `tsc --noEmit` 0; the console's label test green.

### 14.4 An independent review of the build (2026-12-01)

One reviewer, told to refute the branch, read it against §3, §6 and §8 and ran nothing against a database.
- **No blocker.** It confirmed that reuse detection is intact (step 2 never filters on expiry), that the NULL handling and `now()` are sound, that every `Sql.named` call passes exactly its parameters, that the prune pairs each table with its own limits, that the logout routes leak nothing, and that the twins agree.
- **Taken, each with a test watched red** (`39c017f8`):
  - **a ban was not always audited.** A device store failing after the ban committed answered 500 with no `user.ban` row. The failure is now caught: the row is written with `devicesRemoved: null`, and one line names the failure by its type;
  - **an unban could sign a person out of every device.** « active » set on an active client deleted every session, audited as `user.unban`. Only a change to or from `banned` deletes now. The previous status is read `FOR NO KEY UPDATE`: `FOR UPDATE` would conflict with the foreign-key `KEY SHARE` a racing refresh's child insert takes. Under that mutation the server log showed the deadlock (2026-12-01 23:15:07 UTC), and the ban's retry absorbed it, so the test stays green. The log showed no such deadlock without the mutation. It is the one mutation the tests cannot see;
  - **the admin password change used one DELETE** (it predates F3), so a refresh racing it kept its child. It now uses the ban's loop.
- **Stated, not changed:**
  - **a refresh aborted by a deadlock answers 500** (PLAUSIBLE): a reuse revoke racing a logout, ban or prune batch on the same family. The logout and the ban are retried; the refresh is not. Wrapping the three refreshes in `retriedTransaction` is a follow-up, kept out of an untested change to the hot path;
  - **an admin logout's audit row is written after the revoke commits**, as the password change's is. A failed append answers 500 after a real logout;
  - **§6's « a refresh after a ban → `outcome=suspended` »:** the ban deletes the rows, so that refresh is `invalid`. `suspended` answers only a row minted in a race with the ban, and the tests assert exactly that.

## 15. As built — the website (2026-12-02)

Branch `feat/f3-web-logout`, from `main` `54e860f5`, on the owner's « Yes, build the website ».

### 15.1 What ships

- **« Se déconnecter », client and Pro** (`web/lib/logout-bff.ts`; the two routes only name their API
  path, their cookie and what to clear):
  1. the origin check;
  2. the session's refresh token to `POST /auth/logout` or `/auth/provider/logout`, awaited for 5 s at
     most, whatever the answer;
  3. the cookies cleared, and the same `{ ok: true }` as before. No refresh cookie: no call.
- **The origin check** (`web/lib/same-origin.ts`): `Sec-Fetch-Site` must be `same-origin`. A browser
  too old to send it is judged on `Origin` against the `Host` asked, port included; `null` matches
  nothing. With neither header, the request is served: no page is driving that client. A refusal is
  `403 forbidden`; nothing is called and no cookie moves.
- **A refused refresh clears the cookies,** for every route of both BFFs. `callApi` and `callApiPro`
  mark the answer `ended`, and `respond` / `respondPro` clear. The Pro one also drops the chosen
  salon, as a sign-out does.
- **The salon switch** built its answer by hand and would have kept a dead session's cookies. It goes
  through `respondPro` now.

### 15.2 Where it departs from §3.7

- **Only a 401 is a refusal.** §3.7 says « when refresh is refused », and the code read every non-200
  as one. A 429, a 5xx or an unusable OK is now `500 session_unavailable` with the cookies kept: a page
  shows its error and « Réessayer », a write says its own failure sentence. It is the rule §3.7
  gives the apps, and the website needs it more: its visitors share one address in the per-IP limit
  (T71), so one person's 429 can be caused by others. Before, that person was sent to the sign-in page
  over a live session; with the cookies cleared, they would really have been signed out.
  - **An OK without its tokens** is the one case where the server may have spent the token: a retry
    within the 30 s grace recovers, a later one ends the session as reuse.
  - **The account and the Pro home** stop at a first read that failed. Each further read would have asked
    the busy API for the session again.
- **The deposit photo's redirect carries the renewed tokens** (`carrySession`). Not in the spec, found
  while mapping who sets cookies: `?redirect=1` answered a bare 307, so a refresh made on that click
  was lost, the browser kept a spent token, and its next use past the 30 s grace ended the session as
  reuse.

### 15.3 Tests, each watched red

- `web/tests/session-end-bff.test.ts`, 118 tests: 55 on the routes themselves, client and Pro, and 63
  on the source of the 62 routes that call the API. Such a route may not build its answer from the
  API's by hand, which is how the salon switch and the deposit photo lost the session.
- `web/tests/e2e/session-end.spec.ts`, 12 tests in a real browser and against a real server:
  - the sign-out reaches the API and empties the jar;
  - a page on another port of the same host (the same **site**, so its POST carries the cookies, which
    the test reads) gets a 403 and the session lives; so does a page of another site, which sends none;
  - without `Sec-Fetch-Site`, `Origin` decides, against the `Host` the server was really asked on;
  - a refused refresh empties the jar;
  - a 429 keeps it, the page does not read on, and « Réessayer » brings it back.
- **The control:** on `main`'s code, all 12 browser tests fail. There, the form posted from another site
  emptied the jar: OBSERVED, not only reasoned.
- **Mutations:** 43 on the route tests and 7 on the browser tests, all RED. In the browser, each fails
  only the tests of the thing it breaks.
- **One test was wrong first:** it read the cookies once « Réessayer » had gone, which is before the
  renewal answered, and failed in the full suite. It waits for the page's own content now; 80 of 80 over
  eight rounds in parallel.
- **Another heard two pages** (2026-12-03, red once in CI on #957, which changes nothing in `web/`). The
  sign-in helper returns on the address, while the page it landed on is still reading; « a 429 […] the
  page does not read on » then recorded that page's second read. Forced, it was red for the client and
  for Pro; under load, `main`'s test failed 10 times in 120. « A refused refresh empties the jar » had
  the same shape and stayed green: the old page emptied the jar before the page under test loaded. Both
  now sign in on a page of their own and close it first.

### 15.4 Residuals

- **The API unreachable, or slower than 5 s, at a sign-out:** this browser is cleared, and the token
  lives until it expires. One line says so (`[logout] … not confirmed`), never the token.
- **A request already renewing when someone signs out** can set cookies again after they were cleared,
  so the browser is signed in again. `main` has the same race, with a worse end.
  - If the API confirmed the logout, the refresh token in them is dead (the whole family went) and the
    access token works for 15 minutes at most.
  - If it did not confirm within 5 s, that refresh token is **live**.
  - Closing it needs a « signed out » mark only a sign-in removes. Not built: a mistake in it would lock
    people out after signing in, for a race that needs a renewal slower than the sign-out.
- **A slow answer arriving after a new sign-in** can clear the new cookies (a dead session's) or put the
  previous person's back (a live one's). It needs a request still open through a whole sign-in (INFERRED
  rare); the second predates this PR.
- **The other BFF routes check no origin.** `SameSite=Lax` keeps other sites out; a page on another
  `myweli.com` host is not kept out, as before.
- **Read on myweli.com after the merge** (2026-12-02 11:27 UTC): Vercel passes `Sec-Fetch-Site` and the
  asked `Host`. Both logouts answered 200 to our own origin and 403, with no `Set-Cookie`, to another
  site, `admin.myweli.com`, `same-site` and `cross-site`; before the merge, 200 to all of them.

### 15.5 An independent review (2026-12-02)

One reviewer, told to refute the branch, read it with the API's refresh path and ran nothing.
- **No blocker.** No bypass of the origin check, and no status other than 401 by which the API ends a
  session. Every other route that calls the API already handed the session on.
- **Taken:**
  - **the 502 was the wrong answer** for a session that could not be renewed. To the four creating
    writes (`sendIdempotent`) it means a lost answer: the booking form asked again at once, into the same
    limit, then told an online person « Pas de connexion ». It is a 500 now, asked once;
  - the sign-out race was understated (§15.4, corrected);
  - the two pages that read on, the line for an unconfirmed sign-out, the source test, the `Origin`
    fallback against a real server, and two comments that claimed too much.
- **Not taken:** the « signed out » mark (§15.4), left for the owner to ask for.

## 16. As built — the two apps (2026-12-02)

Branch `feat/f3-apps-logout`, from `main` `c958f162`, on the owner's « Yes, build the apps ». MyWeli and
MyWeli Pro share the code. Nothing here reaches a phone before the next builds.

### 16.1 What ships

- **« Déconnexion »** (`RefreshingHttpClient.signOut`, called by `ApiAuthService.logout` and
  `logoutProvider`):
  1. the phone's notification token is withdrawn, as before, and now given up on after 5 s;
  2. the stored refresh token goes to `POST /auth/logout` or `/auth/provider/logout`, 5 s at most,
     whatever the answer;
  3. the session is forgotten. A storage that cannot be read is cleared all the same.
- **A deletion asks for no logout:** its sessions went with the account. It only forgets. MyWeli Pro's
  sign-out that follows finds nothing stored.
- **Only a 401 to a refresh ends a session.** Until now any other answer ended it, a 429 or a 503
  included, and so did a 200 the app could not read.
- **An answer that comes back after a sign-out** belongs to nobody any more. The client counts the sessions
  that ended in each store (signed out, deleted or refused), and everything that writes compares the count
  first:
  - a renewal saves nothing, ends nothing and announces nothing; the next person's is never shared with it;
  - a late 401 is not sent again with the next person's token, nor is a booking whose answer was lost;
  - a profile edit is not written over the next person's session;
  - Pro's copies in the session (membership, chosen salon, market, facts) no longer undo a sign-out that
    lands between their read and their write.
- **What was saved while a renewal was out is kept** (a name, the chosen salon): the renewal writes the
  new pair into what is stored now, not into what it read before asking.
- **The four sign-out controls say they are working:** the two « Déconnexion » buttons, the icon of
  « Impossible de charger votre salon » (the screen a person without a network is on), and « Fermer » on
  the sign-in's phone step. The gate « Invitations » already held its own. Leaving « Profil » meanwhile no
  longer loses the end of the sign-out: the sign-in page for Pro, « Vous êtes déconnecté·e. » for clients.

### 16.2 Where it adds to §3.7

- **What a screen is told when the session is kept.** §3.7 says only that it stays. The client used to
  hand back the original 401 when nothing answered the refresh, so a person whose session was alive read
  « Veuillez vous reconnecter. ».
  - A busy or failing server: a `500 session_unavailable` made by the client, « Une erreur est survenue.
    Réessayez. ». Not the server's own 502 or 503, which a creating write reads as a lost answer and asks
    again (§15.5 found it on the website).
  - Nothing answered: « Pas de connexion. Réessayez. », like any other call.
- **The admin console** shares the client, so its session too ends on a 401 only, from its next deploy.
  Its logout call and its return to the login screen stay for its own PR.
- [consumer-account-scope.md](consumer-account-scope.md) §2.4 announced an unreadable renewal as the end
  of a session. It no longer is one.

### 16.3 Tests, each watched red

- `test/unit/session_sign_out_test.dart`: both apps' sign-out through the service the screens use, the
  two deletions, and the answers that come back late, with a storage as slow and as ordered as a phone's.
- `test/unit/refreshing_http_client_test.dart` and `session_ended_test.dart`: every answer that is not a
  refusal keeps the session, and the sentence a person reads. Four tests there pinned the old rule and
  were turned around.
- `test/widget/sign_out_busy_test.dart` and `sign_in_leave_test.dart`: the four controls; two sign-outs
  asked at once are one; « Profil » left meanwhile.
- `test/unit/push_registration_test.dart`: the unregistration's limit, and that given up it sends nothing.
- **56 mutations, all RED,** each for a failed test and not a compile error.
- **The suites:** `flutter analyze` 0 issues, `dart format` clean, 4,859 tests passed and 115 skipped (the
  goldens, which CI runs on Linux).
- **Against the production API** (2026-12-02), the apps' own sign-out code with made-up tokens: 204 on both
  routes, logged `auth_logout … outcome=unknown` for `consumer` and `provider`.

### 16.4 Residuals

- **Offline at a sign-out,** or a server slower than 5 s: this phone is signed out, and the token lives
  until it expires. The same request may still land later, and then it ends the session.
- **A renewal whose 200 cannot be read** may have spent the token. A retry within the 30 s grace recovers;
  a later one is refused as reuse, and the person signs in again.
- **The app killed while a sign-out waits** (up to 5 s for the notifications, then 5 s for the logout)
  opens signed in again: §3.7's order tells the server before the phone forgets. If the server had already
  ended the session, the access token still works for 15 minutes at most.
- **Installed builds** keep today's behaviour until they update: a sign-out that tells the server nothing,
  and a session ended by a 429 or a 5xx. Nothing on the server depends on them changing.
- **Not read:** a real phone against the production server. It is the owner's device pass of the next
  builds: sign out, and the API's log says `auth_logout principal=consumer outcome=revoked` (`provider`
  for Pro).

### 16.5 An independent review (2026-12-02)

One reviewer, told to refute the branch, read it with both providers and the server's refresh path, and ran
nothing.
- **No blocker.** The renewal's own guard holds on a phone, whose storage works in the order it is asked.
  Every refused token answers 401, and a way to sign out stays reachable on every screen.
- **Two defects of this branch, fixed, each with a test watched red:**
  - the unregistration given up after 5 s was not stopped. If its token came after the next person had
    signed in, it withdrew that person's notifications;
  - two tabs of the admin console share their storage but not their memory. The slower renewal found the
    other's pair and answered « sign in again ». It is « try again » now.
- **Older than the branch, fixed because §16.1 claimed it:** the profile edit, Pro's copies in the session,
  the lost booking, and a refusal that did not count as an ending.
- **Also taken:** the phone step's « Fermer », « Profil » left meanwhile, one sign-out at a time in Pro, a
  « Pas de connexion » that could no longer be true, and two assertions that could not fail.
- **Not taken:** the app killed mid sign-out, stated in §16.4, and Pro's shared read of the salon, fixed
  since in its own PR ([pro-account-scope.md](pro-account-scope.md) §12). The web storage's own order (its
  writes wait for an encryption, its erasures do not) is for the console's PR.

## 17. As built — the admin console (2026-12-02)

Branch `feat/f3-console-logout`, from `main` `c86ee454`, on the owner's « Yes, build the console ».
Merged as #951 and live since 2026-12-02 22:54 UTC (§18.1).

### 17.1 What ships

- **« Déconnexion »** sends the refresh token to `POST /admin/auth/logout` first (5 s at most, whatever the
  answer), then forgets the session. Its icon shows it is working, and a second press is the same sign-out.
- **A session that ended without it goes to the login,** which says « Votre session a expiré.
  Reconnectez-vous. » and leads back to the same page, a page opened from its list included (go_router
  keeps the list's address for both: `shownPlace`). Before, every action of every page answered « Session
  expirée ou hors ligne », and nothing led to the login.
  - **The server refused to renew it:** 30 minutes without a renewal, 12 hours, or the admin disabled. A
    renewal happens at the first action once the access token's 15 minutes are over, so it takes 15 to 30
    minutes without an action.
  - **Another tab signed out.** The tabs of one browser share the stored session but not their memory. The
    next action finds it gone, and so does coming back to the tab (`AdminSessionWatch`), with nothing asked:
    a page showing identity documents does not wait for a click.
  - Nothing is said to somebody who never signed in, nor after « Déconnexion ».
- **One sentence, one fact.** « Session expirée ou hors ligne » is gone: no answer is « Pas de connexion.
  Réessayez. », and no session is the login.
- **« Paiement reçu » with no answer** never says « Réessayez ». The server adds the months to the date it
  has, so a payment recorded twice credits the salon twice, and the salon's page does not show that date.
  It says: « Pas de connexion. Le paiement a peut-être été enregistré : vérifiez dans le Journal avant de
  recommencer. » *(Replaced 2026-12-22 by [admin-salon-page-offer-payment.md](admin-salon-page-offer-payment.md)
  §2.7: the console sends the date it showed, reads it again after no answer, and says what it found.)*
- **The browser's storage runs one operation at a time** (`SecureSessionStore`, on the web only). The web
  plugin encrypts before it writes and erases at once, so a sign-out during a renewal was undone by the
  write that landed after it. The phones' plugins already keep the order.

### 17.2 Where it adds to §3.7

§3.7 asks for the logout call and the ended-session listener. Added: the tabs, the storage's order (left to
this PR by §16.5), the sentence. `kSessionEndedMessage` moved to `core/constants/failure_messages.dart`, so
that a login screen no longer imports the client app's notice and its routes.

### 17.3 Tests, each watched red

- `test/unit/admin_session_end_test.dart`: the sign-out, every way a session ends, and what is no ending.
- `test/unit/secure_session_store_test.dart`: the storage's order, with the control that shows the undone
  sign-out.
- `test/widget/admin_session_end_test.dart`, on the console's real router and screens: the way to the login
  and back, from a page opened by its row too, a dialog left open, coming back to a tab, the busy icon.
- **41 mutations, all RED.** One was green first: nothing tested a request refused while the session still
  stood. It has its test.
- **The suites:** `flutter analyze` 0 issues, `dart format` clean, 4,895 tests passed and 115 skipped (the
  goldens, which CI runs on Linux).
- **In Chromium, on the release build,** against a fake API: the sign-out reaches the API and empties
  `localStorage`; a refusal goes to the login and back to `/admin/kyc`; a second tab leaves its page on
  coming back to it, with nothing asked; a sign-out during a renewal is not undone. The same build without
  the storage's order brings the session back. « Coming back to the tab » was the browser's blur and focus
  events sent by the test, a headless browser having no tabs to switch.
- **The live API** answers the preflight of `POST /admin/auth/logout` from `https://admin.myweli.com`.

### 17.4 Residuals

- **A script running on `admin.myweli.com` can read the session.** It is in `localStorage`, encrypted with a
  key that sits beside it. The limits bound it (30 minutes unused, 12 hours), and the page is behind
  Cloudflare Access. A cookie the page cannot read would need a server of its own for the console, as the
  website has.
- **The console does not watch the clock.** A page left open keeps showing what it showed until the next
  action, even after 30 minutes. Only the action finds the session over.
- **Two tabs renewing at the same moment:** the slower one answers « Une erreur est survenue. » once, and the
  next try works (§16.1). Between tabs nothing orders the storage: a renewal in one tab can write back a
  session another has just signed out of. Its refresh token is dead on the server, and its access token
  works for 15 minutes at most.
- **What was being typed is lost** when the session ends: a refusal's note, a version floor. The dialog goes
  with its page.
- ~~**« Paiement reçu » has no idempotency key.** The sentence above is the only guard against recording the
  same payment twice.~~ **Closed on the server, 2026-12-22**
  ([admin-salon-page-offer-payment.md](admin-salon-page-offer-payment.md) §3.1, §6), without a key: a caller
  that sends the paid-until date it showed (`expectedPaidUntil`) is refused with 409 `paid_until_changed` once
  that date has moved. The console sends it (same spec, §5.2); a console build from before that change sends
  no date and is not compared: for it, the sentence stays the only guard.
- **What the console read stays in its memory** until the page is reloaded, behind the login screen.

### 17.5 An independent review (2026-12-02)

One reviewer, told to refute the branch, read it with the plugin, go_router and the Flutter web engine, and
ran nothing.
- **No blocker.** The storage's order holds and cannot stop for ever; the phones are untouched; every call
  goes through the check; the engine does report « resumed » when the person comes back to the tab.
- **Taken, each with a test watched red:**
  - **« back to the same page » was false** for a page opened by its row, which is how a request is
    reviewed: the sign-in led to the list. The test had opened the page by its address;
  - **« Paiement reçu »:** the new « Réessayez » invited the double credit (§17.1);
  - a refused POST and a refused PUT were tested by nothing;
  - the refused action's snackbar followed to the login and said the same thing twice; a stored session with
    no token, or one that cannot be read, counted as one.
- **Stated, not changed:** the typing lost (§17.4).

## 18. Read in production (2026-12-02 and 2026-12-03)

### 18.1 The admin console

- **Deployed 2026-12-02 22:54 UTC** on the owner's « Yes, deploy it » and « Yes, approve it »: run 46988652782,
  `main` `180eac6f`, Cloudflare deployment `29d3dbd7`. The rollback is `3749e1e1` (2026-11-13), from the Pages
  dashboard.
- **From outside:** Cloudflare Access still answers 302 on the three hostnames, for `/`, `/main.dart.js` and
  `/version.json`. The page itself is the owner's to see.
- **The owner's own check, read in the API's log (UTC):**

| Time | What the log says |
|---|---|
| 23:19:47 | Their session of before: one refresh, `auth_refresh principal=admin outcome=expired`. The first real expiry, and the one §14.1 predicted |
| 23:20:04 | One sign-in refused (401) |
| 23:22:56 | Signed in (200) |
| 23:23:05 | « Déconnexion »: `auth_logout principal=admin outcome=revoked`, the first real one. One `admin.logout` row in `audit_log` at the same second |

### 18.2 The first prune night (§7 step 7)

- **The tick ran on 2026-12-03 at 03:30:01 UTC** on `myweli-api-00069-klf`: 200 in 0.36 s, and no
  `refresh_tokens_prune_failed` line.
- **Its answer is logged nowhere.** Only the salon purge writes a summary line, so `refreshTokensPruned` itself
  was not seen. The tables were counted instead, at 11:24 UTC, by §14.1's method and with its control: a
  `CREATE TEMP TABLE` was refused.

| | Rows on 2026-12-01 | Predicted to go | Rows left | Gone | Still usable: before → after |
|---|---|---|---|---|---|
| Clients | 34 | 11 | 23 | **11** | 15 → **15**, for the same number of accounts (4) |
| MyWeli Pro | 172 | 80 | 92 | **80** | 46 → **46**, for the same number of accounts (5) |
| Admin | 34 | 34 | 0 | **34** | 0 → 0 |

- **125 rows, exactly the prediction, and every usable session is still there.** Nothing aged past a limit
  between the count and the tick. That the tick removed them is INFERRED: between the two counts the log has
  no account deletion, no ban, no password change and no sign-out but the owner's on the console.
- **No row past a limit is left.** The three rules, taken at the tick's own instant, match 0 rows in each
  table. The control, the two idle rules with their limit divided by ten, matches 17 client rows and 83 Pro
  rows, so the query can see one.
- **The edges are where they should be.** The oldest usable client token dates from 2026-09-05 (the edge was
  2026-09-04), the oldest Pro one from 2026-11-03 22:53 (the edge was 03:30 that day).
- **The log since the deploy,** 2026-12-02 09:16 to 2026-12-03 11:24 UTC: one `expired` and one `revoked`, both
  the owner's; the rest are probes with made-up tokens. No `reused`, no `suspended`, no 5xx.

### 18.3 Not seen yet

- **A real client's or a real salon's session on this revision.** None came back between the deploy and the
  read: every refresh of theirs in the log is a probe. Their sessions are intact in the table, and the first
  renewal will show in the log as a 200 on `/auth/refresh` or `/auth/provider/refresh`.
- **A real sign-out on the website,** and that it leaves no row of its family.
- **A real sign-out on a phone,** with the next builds.

Optional, none of them started: one log line with the tick's counts, so that the next night can be read
without the database; the three refreshes inside `retriedTransaction` (§14.4); the website's « signed out »
mark (§15.4).
