# The demo salon's weekly reset runs every 7 nights, not 7 or 8 (B16.2, cadence)

| | |
|---|---|
| **Module** | backend: the store-review demo (`DemoResetService.tickIfDue`, its due-gate only) |
| **Status** | **Approved 2026-11-30.** The owner answered the two questions of §11 at once, « Approve as recommended »: decisions 289–290 in BACKLOG, batch 16. Read once by an independent reviewer told to refute it against the code: no blocker, its points folded in (§13). **Merged** on the owner's « Merge and build » (#933, `8eda0b92`). **Built 2026-11-30** (§8.4), on the same word, in its own backend PR, branch `fix/b16-2-demo-reset-cadence`. **Merged** on the owner's « Merge it » (#938, `3f717193`). **Deployed 2026-11-30** on the owner's « Deploy it » and « Yes, approve it » (`myweli-api-00067-ffv`, image `3f71719`) and read back (§9.1). **Read after 2026-12-28** (§9.2): the reset ran on 2026-12-01, 12-08, 12-15 and 12-22, 7 nights apart, and on no other night. |
| **Owner** | the project owner: the answers, the build's go, the merge, the deploy and the read after it, each on the owner's word |
| **Last updated** | 2026-12-28 |
| **PRD ref / phase** | the store-review account (threat T69) · V1 |
| **ROADMAP entry** | [2026-11-30-demo-reset-cadence-spec.md](../roadmap/entries/2026-11-30-demo-reset-cadence-spec.md) (the spec) · [2026-11-30-demo-reset-cadence-b16-2.md](../roadmap/entries/2026-11-30-demo-reset-cadence-b16-2.md) (the build) · [2026-11-30-records-demo-reset-cadence-deploy.md](../roadmap/entries/2026-11-30-records-demo-reset-cadence-deploy.md) (the merge and deploy) |
| **Skills checked** | myweli-backend-guardrails · [BACKEND.md](../BACKEND.md) §5 (decision 223: contracts on both twins), §7 (T69) |
| **Related** | [demo-reset-restore.md](demo-reset-restore.md) §9.1 step 4 and §12 (where this was found, merged with records PR #932) · [backend-demo-review-account.md](backend-demo-review-account.md) §6.2 (the owner's decision of 2026-08-26: « every 7 days ») · [infra-cron-maintenance.md](infra-cron-maintenance.md) (the 03:30 UTC tick) · BACKLOG B16.2 |

---

## 1. Goal & scope

**The defect.** The owner decided on 2026-08-26 that the demo salon resets every 7 days. It resets every 7 or 8 days, and every reset the logs still hold was 8 days after the one before. The reset of 2026-11-30 did not run: the tick came 0.39 s short of 7 days.

**What it costs.** Not much, but it is real:
- a store reviewer's changes stay one night longer, for every reviewer after;
- the agenda the reset rebuilds ages one night longer;
- the cadence that the docs, T69 and the owner's decision call weekly is not.

**Goal.** The reset runs on every 7th nightly tick, however the tick's arrival moves within its second, or by a few minutes.

**In scope:**
- the comparison in `tickIfDue` (one constant and one line);
- the comments that state the cadence;
- one contract case on both twins (decision 223).

**Out of scope:**
- the rest of the reset (restore, wipe, rebuilt agenda, offer pin, KYC erasure), unchanged since B16.2;
- the Scheduler job, unchanged: `'30 3 * * *'`, UTC;
- what `last_reset_at` stores, unchanged: the tick's `now`;
- a log line for `not_due` (§12).

---

## 2. What exists today (OBSERVED)

### 2.1 The gate

- `kDemoResetInterval = Duration(days: 7)` (`demo_reset_service.dart:17`).
- `last = snap.lastResetAt ?? snap.capturedAt`; when `now.difference(last) < kDemoResetInterval`, the tick answers `not_due` (`:158-160`).
- The reset's last step is `markReset(now)` (`:251`), so `last` is the previous reset's `now`.
- `now` is `DateTime.now().toUtc()`, taken by the route after the OIDC check (`routes/internal/cron/maintenance.dart:32`). `MaintenanceTick.run` hands it on unchanged (`maintenance_tick.dart:58`).
- The job is `'30 3 * * *'` in time zone UTC, with a 180 s deadline (`infra/gcp/99-scheduler-jobs.sh:42`, `:71`, `:82`). The script's header records « no retries », as read on 2026-10-21 (`:24-25`): « the next tick is the retry ».

So the 7th night's tick is due only if its `now` falls at or later in the second than the last reset's `now`.

### 2.2 Production (read on 2026-11-30, [demo-reset-restore.md](demo-reset-restore.md) §9.1 step 4)

- `last_reset_at` = 2026-11-23 03:30:01.902302 UTC. Postgres keeps the instant to the microsecond.
- On 2026-11-30 the call reached the service at 03:30:01.515: about 0.39 s short, so `not_due`.
- Over 16 nights the arrival moved between 03:30:01.515 and 03:30:01.897.
- These arrivals are the request log's times. The stored `now` comes a little later, after the OIDC check: the 11-23 arrival is not in that range, yet its `now` is .902302. So 0.39 s is approximate; the conclusion holds.
- The resets in the 30 days of logs: 2026-11-07, 11-15 and 11-23, each 8 days after the one before.
- The next one is 2026-12-01 03:30 UTC (8 days on). It needs no change here.

### 2.3 Reproduced in memory

A throwaway probe (deleted after) ran the real `DemoResetService` on the in-memory stores:
- it captured at 03:30:01.700;
- it then ticked nightly, with arrivals between 03:30:01.515 and 03:30:01.902.

The reset ran on nights 7, 15 and 23. After the first, it ran every 8 nights: each time, the 7th night's arrival came earlier in the second than the last reset's.

### 2.4 Every other use of `now` and `last_reset_at`, checked against a new rule

| Use | Where | Reads the gate? | What a new rule changes |
|---|---|---|---|
| **The capture** writes `captured_at = last_reset_at = now`, at whatever hour the owner captures | `capture` (`demo_reset_service.dart:105-135`); both stores (`demo_snapshot_repository.dart:46-59`, `postgres_demo_snapshot_repository.dart:21-29`); `POST /admin/demo/snapshot` passes `DateTime.now().toUtc()` (`routes/admin/demo/snapshot.dart:21-22`) | it sets the clock | **Today:** the first reset after a capture is the first tick at least 7 days later. That is the 8th night for a capture made after the 03:30 tick, the 7th before. **Under Q1 A:** at least 6 d 12 h later. That is the 7th night for a capture made before 15:30 UTC, the 8th for one after. « A capture restarts the clock » stays true. |
| **The offer pin**: `paidUntil = now + 30 d`; a row it creates gets `trialEndsAt = now + 90 d` | `_pinDemoOffer` (`:331-343`), at the capture and at each reset | no | Nothing. With a reset every 7 nights, coverage stays about 23 days ahead or more (about 22.5 after a capture made after 15:30 or a run forced by hand, §5.1). |
| **The rebuilt agenda**: dates relative to `now`'s UTC date, at fixed UTC hours, from 52 days back to 2 ahead | `_regenerateAgenda` (`:363-409`) | no | Nothing. The reset still runs on the 03:30 tick, so « yesterday » and « two ahead » mean the same; the agenda is rebuilt one night sooner. |
| **`markReset(now)`** | `:251`; Postgres `timestamptz`, read back `.toUtc()` (`postgres_demo_snapshot_repository.dart:45`, `:50-55`); in memory, the `DateTime` itself (`demo_snapshot_repository.dart:74-83`) | it sets the clock | Nothing: the stored value keeps its meaning. One difference between the twins matters to Q1 B only: the in-memory store hands back the `DateTime` as given, not converted to UTC. |
| **The salon purge** reads `demo_snapshot.provider_id`, to leave the demo salon alone | `postgres_salon_purge_repository.dart:30`, `:54`, `:222` | no | Nothing. |
| **The production reads** computed « next due » as `last + 7 d` | demo-reset-restore.md §9.1 step 2 | — | **Under Q1 A:** the first 03:30 tick at or after `last + 6 d 12 h`, i.e. 7 nights on. |

### 2.5 Why no test saw it

- `demo_reset_test.dart:187` ticks at whole days after a capture: 6 days `not_due`, 7 days `ran`, 8 days `not_due`.
- The restore contract ticks at `t0 + 7 d` exactly.
- No test lets the tick arrive earlier in the second than the instant the clock started from.

---

## 3. API & contract

None. `tickIfDue` answers the same five outcomes; `openapi.yaml` is untouched.

## 4. Data model

None. No migration; `last_reset_at` keeps what it stores.

---

## 5. Design

### 5.1 The rule (Q1, recommended: A)

**A — due from 6 days 12 hours after the last reset.**

```dart
/// How often the demo salon is restored: every 7th nightly tick.
const Duration kDemoResetInterval = Duration(days: 7);

/// How much earlier than a full [kDemoResetInterval] the 7th night's tick
/// may come and still be due: half a day. The tick's `now` moves by
/// tenths of a second from night to night, so an exact 7 days often missed
/// the 7th night by a fraction of a second, and the reset ran on the 8th
/// (docs/design/demo-reset-cadence.md).
const Duration kDemoResetEarlyBy = Duration(hours: 12);

if (now.difference(last) < kDemoResetInterval - kDemoResetEarlyBy) {
  return (ran: false, error: null, outcome: 'not_due');
}
```

**Why half a day.** With one tick a day, the 6th night after a reset is about 6 days on and the 7th about 7 days on. Half a day puts the line midway, 12 hours from each. That covers:
- the jitter seen (tenths of a second);
- a cold start or a slow OIDC check (seconds);
- a run forced by hand minutes later, or retries turned on one day (the job has none today);
- a job moved to another hour: the cadence shifts once, then holds.

**What it changes besides.** A run forced by hand more than 6 d 12 h after the last reset now runs the reset at that hour (today: more than 7 days). That is after 15:30 UTC on the 6th day, up to half a night early. The next reset still falls on its usual night: 6 d 12 h after the forced run is past the 03:30 tick of the 13th day, so the 14th day's tick takes it. (Only a run forced within the tick's own fraction of a second after 15:30 would let the 13th day's tick take it.)

**The twins cannot differ.** The rule subtracts two instants. It involves no time zone and no date, so it gives the same answer whether `last` comes back from `timestamptz` or from memory.

### 5.2 The alternatives

**B — compare UTC calendar dates.** The reset is due when the tick's UTC date is 7 or more days after the last reset's. On today's 03:30 tick it behaves the same as A. It differs in four ways:
- its line falls at midnight UTC: a job moved near midnight would bring back 6 and 8 days, silently;
- the dates must be UTC dates. The route's `now` and the Postgres store's `last` already are; the in-memory store hands back `last` as given, so the rule must convert it itself. A missing conversion is invisible on a UTC machine, which is what CI runs;
- the first reset after a capture is always on the 7th date, at any hour of the capture;
- its one advantage: a run forced at any hour of a day that is not due never runs the reset.

**C — leave it,** and change the docs to « every 7 or 8 nights ». No code. A reviewer's changes stay a night longer about half the time.

**Rejected:**
- **Store the minute, not the instant,** in `markReset`. That changes what `last_reset_at` means, and the production reads use the exact time. An arrival a minute late (a retry, a cold start) still brings back the 8th night.
- **A small tolerance** (a minute, an hour). It works on today's jitter, but its line sits only that far from the tick's usual time.

### 5.3 Layering

The change stays in the service. The stores, the route and the tick are untouched.

---

## 6. Security & authz

- No new surface. The gate decides only when the destructive half runs. The demo-owned check and the snapshot's shape check still come before any write.
- Under A, the reset can run at most 12 hours before a full 7 days, so never more often than every 6 d 12 h. The cron's door (`CronAuth`) is unchanged.
- **T69:** its « 7-day automatic reset » becomes true. A dated line in BACKEND.md §7 says so, in the build PR.

## 7. Performance

None. One subtraction more; the reset runs once a week.

---

## 8. Testing plan — red first, on committed code, both twins

### 8.1 Red first

**One case, `[cadence]`, in `test/demo/demo_reset_restore_contract.dart`.** It has its own demo world, as `[bad snapshot]` does, so both runs pick it up: in memory (`demo_reset_restore_test.dart`) and on Postgres (`db/postgres_repositories_test.dart`). On Postgres, `last_reset_at` makes the round trip through `timestamptz`.

**It goes last, after `[bad snapshot]`.** On Postgres the group empties `demo_snapshot` only before and after all its cases (`postgres_repositories_test.dart:1843-1845`), and the table holds one row. A capture of its own overwrites that row, so placed before `[snapshot kept]` (`demo_reset_restore_contract.dart:315-324`) it would turn that case red, on Postgres only. In memory each world has its own store, so the failure would show only in CI. The contract's header (« the last case runs a scenario of its own », `:46-47`) is updated to name both.

Its salon has no services (`services: []` in a new salon's document), so each reset is cheap: the agenda is skipped, and the tick still answers `ran`.

| Step | The tick's `now` (UTC) | Expected | Today | Guards |
|---|---|---|---|---|
| 1 | capture at 2026-11-16 03:30:01.700 | — | — | |
| 2 | 2026-11-23 03:30:01.902302, the 7th night | `ran` | `ran` | a line beyond 7 days (a flipped sign) |
| 3 | **2026-11-30 03:30:01.515, the 7th night after, 0.387302 s earlier in the second** | **`ran`** | **`not_due`** | the defect: 2026-11-30's read |
| 4 | 2026-12-06 03:30:01.999, the 6th night after step 3, later in the second | `not_due` | `ran` (step 3 did not run, so this is 13 days after step 2) | a tolerance of a day or more |
| 5 | step 3 + 6 d 12 h − 1 µs | `not_due` | `not_due` | the line, from below |
| 6 | step 3 + 6 d 12 h | `ran` | `not_due` | the line itself |

Each step carries a bracketed reason. Today, step 3 is red on both twins with `Expected: 'ran' Actual: 'not_due'`; that red is committed and seen before the fix.

`demo_reset_test.dart`'s due-gate test (6 days, 7 days, 8 days) stays as it is and stays green.

### 8.2 Mutations, on committed code, each red on both twins with its text

| # | Mutation | Red at |
|---|---|---|
| m1 | the tolerance dropped from the comparison (today's code) | step 3 |
| m2 | `kDemoResetEarlyBy = Duration(days: 1)` | step 4 |
| m3 | `<` turned into `<=` | step 6 |
| m4 | `kDemoResetEarlyBy` 1 µs longer | step 5 |
| m5 | `kDemoResetEarlyBy` 1 µs shorter | step 6 |

### 8.3 The rest

Full backend suite green, analyze at 0, format clean.

The comments that state the cadence are corrected:
- `demo_reset_service.dart:16-17`, the constant's comment, and `:53` (« on a 7-day clock »);
- `demo_reset_service.dart:137-141`, which also says the reset « rides the daily subscriptions cron »; it moved to the maintenance tick on 2026-10-21;
- `maintenance_tick.dart:35-36`;
- `demo_snapshot_repository.dart:29` (« the 7-day due-gate ») and `:51-52`.

The same stale « subscriptions cron » is in two more places:
- `migrations.dart:1020-1022`: a comment only, the statements unchanged;
- BACKEND.md §7 T69 (« riding the subscriptions cron »), corrected with its dated line (§10).

### 8.4 As built (2026-11-30)

- **Red first, committed alone** (`246b0abe`): the `[cadence]` case, last in `demo_reset_restore_contract.dart`. Red at step 3 on both twins, for the stated reason, every other case green (10 of 11 on Postgres, the restore cases with `[snapshot kept]` among them):
  - in memory: `Expected: 'ran' Actual: 'not_due'`, « [cadence] the 7th night, earlier in the second than the last reset, did not run »;
  - on Postgres, a throwaway local database (a `postgres:16` container, deleted after): the same.
- **The fix** (`b574beae`): `kDemoResetEarlyBy = Duration(hours: 12)`, the comparison `now.difference(last) < kDemoResetInterval - kDemoResetEarlyBy`, and the comments of §8.3. Green on both twins: the demo tests in memory, 50 of 50; the snapshot store and reset contracts on Postgres, 14 of 14.
- **The full backend suite,** on a throwaway Postgres as CI runs it (`DATABASE_URL` set):
  - two runs, each on a fresh database with the whole log kept: 3,420 passed, 2 skipped, none failed;
  - before them, a first run had one failure among 3,422 tests, which did not recur; its name was lost to my output filter, and the Postgres repository file alone then passed 337 of 337.
- **Analyze** at 0, **format** clean, over all of `backend/`.
- **Mutations,** each on the committed file, each restored from the commit, the tree checked clean before each:

  | # | Mutation | Red on both twins with |
  |---|---|---|
  | m1 | `< kDemoResetInterval` (today's code) | « [cadence] the 7th night, earlier in the second than the last reset, did not run » |
  | m2 | `kDemoResetEarlyBy = Duration(days: 1)` | « [cadence] the 6th night ran » |
  | m3 | `<=` for `<` | « [cadence] at 6 d 12 h it did not run » |
  | m4 | `Duration(hours: 12, microseconds: 1)` | « [cadence] 1 µs before 6 d 12 h ran » |
  | m5 | `Duration(hours: 12, microseconds: -1)` | « [cadence] at 6 d 12 h it did not run » |

  The control, unmutated, green on both twins.
- **Where the build differs from §8:**
  - the contract's header comment now names both cases that run a scenario of their own, `[cadence]` last;
  - the comment at `:137-141` keeps « the subscriptions cron before » as history, beside the maintenance tick.

---

## 9. Rollout & scope discipline

1. **Build,** in its own backend PR, on the owner's word (Q2); merge on the owner's word.
2. **Deploy** on the owner's word.
   - Nothing runs at the deploy, and no data changes, so there is no read before it.
   - `main` holds no backend change since production's image `7144f4d` (read 2026-11-30), so the deploy carries this fix alone, unless something merges first.
   - Deployed before 2026-12-08 03:30 UTC, the reset of 2026-12-08 is the first this rule decides. Without the fix, that reset falls on 12-08 or on 12-09. (Deployed before 2026-12-01 03:30, the rule also decides 12-01; it answers `ran` there either way, 8 days on.)
3. **Read after,** on the owner's word: the logs only, no database. On a weekly cadence they show:
   - the first `demo_reset ran` line after the deploy, on the 03:30 tick 7 nights after the last reset before it;
   - none on the six nights between.

**Rollback.** The previous image; no migration. The cadence goes back to 7 or 8 nights.

**Residual.** A run forced by hand after 15:30 UTC on the 6th day runs the reset that evening, up to half a night early; the next one keeps its night (§5.1).

### 9.1 As run (2026-11-30)

**The merge,** on the owner's « Merge it »: #938 squash-merged at 12:53 UTC as `3f717193`. Its tree equals the tested head `24872f4f`; one parent; no attribution line; 12 checks of 12.
- The push run on `main` (46422893191) built and pushed image `3f71719`. `infra/gcp/staging.state` reads `absent`, so it deployed nothing.

**The deploy,** on the owner's « Deploy it », then « Yes, approve it » for the `backend-production` review:
- `deploy-backend.yml`, production, `image_tag=3f71719`, from `main` at `3f717193`: run 46426575217, dispatched at 13:15 UTC, approved through the API (the approval read back), success at 13:21 UTC.
- The image was promoted, not rebuilt.
- Since production's previous image `7144f4d`, `backend/` changed only in #938's five files: no migration, and no file of B0.24's salon purge, whose next night runs on this revision.

**Read back:**
- `myweli-api-00067-ffv` takes 100 % of the traffic, follows the latest revision (no pin) and carries the label `commit: 3f71719`.
- It serves index `sha256:6690765f…` (amd64 child `889ad8a4…`), the digest run 46422893191 pushed.
- `/health` 200 with `env: prod`, on `api.myweli.com` and on the service's own URL.
- No log line at WARNING or above from the new revision.
- **`production-checks.yml`,** dispatched afterwards (run 46427663838): 13 checks of 13; its two alarm steps skipped, nothing having failed.
- **Not read:** Sentry, and the database. Nothing runs at the deploy and no data changes (step 2).

**Rollback:** `myweli-api-00066-x84` (image `7144f4d`). Safe: no migration. The cadence goes back to 7 or 8 nights.

**Next, step 3, on the owner's word.** The reset of 2026-12-01 03:30 UTC answers `ran` under either rule, 8 days after the last one. The first this rule decides is 2026-12-08 03:30 UTC: a `demo_reset ran` line that night, and none on 2026-12-02 to 2026-12-07.

*2026-12-01:* that reset ran (`demo_reset ran` at 03:30:03 UTC; `last_reset_at` 03:30:01.768 UTC), and the read after it finds the demo equal to its snapshot ([demo-reset-restore.md](demo-reset-restore.md) §9.1). Under this rule the next is due from 2026-12-07 15:30:01 UTC, so on the tick of 2026-12-08 03:30 UTC.

### 9.2 The read after (step 3, 2026-12-28)

On the owner's « do it », at 12:08 UTC: Cloud Run's logs only (`gcloud logging read`, 2026-11-28 onwards), no database. **The reset is weekly.**

| Reset | The call arrived (UTC) | Since the last reset's call | Under the old rule (exactly 7 days) |
|---|---|---|---|
| 2026-12-01 | 03:30:01.762 | 8 days − 0.14 s (from the stored 2026-11-23 03:30:01.902) | due |
| 2026-12-08 | 03:30:01.873 | 7 days + 0.111 s | due |
| 2026-12-15 | 03:30:01.851 | 7 days − 0.022 s | **not due** |
| 2026-12-22 | 03:30:01.784 | 7 days − 0.067 s | **not due** |

- **One `demo_reset ran` line on each of these four nights,** and on no other. The control: the maintenance call answered 200 on each of the 30 nights from 2026-11-29 to 2026-12-28.
- **No `demo_reset REFUSED` line,** and no line at WARNING or above between 03:29 and 03:35 on the four nights.
- **A correction to §9 and §9.1.** They call 2026-12-08 the first reset this rule decides. By the arrival times, the old rule would have run it too: the call came 0.111 s later in its second. The first night where the two rules differ is 2026-12-15, then 2026-12-22.
- **How sure:** the table compares the calls' arrival times, not the stored `last_reset_at`, which is a few milliseconds later (6 ms on 2026-12-01). The margin of 2026-12-15 is small, 22 ms; that of 2026-12-22, 67 ms, is the stronger proof.
- **Not read:** the database, so neither `last_reset_at` nor what the resets put back.

---

## 10. Definition of done (for the build)

- [x] §8.1 red first on both twins for the stated reason, then green; m1–m5 red with their texts (§8.4).
- [x] Full backend suite green (two runs in a row; one earlier failure did not recur, §8.4); analyze 0; format clean.
- [x] The rule and its constant link this spec; the comments of §8.3 corrected.
- [x] BACKEND.md §7 T69 gets a dated line; [backend-demo-review-account.md](backend-demo-review-account.md) §6.2 gets a dated line (« every 7 days » was 7 or 8 until this build); BACKLOG B16.2, this spec's status, the index row and a roadmap entry.
- [x] Feature branch and PR; CI green; owner-authored, no attribution (#938, §9.1).

---

## 11. Questions for the owner — answered 2026-11-30, « Approve as recommended » (decisions 289–290)

Numbered from **289**, after B16.4's 284–288.

**Q1 (289). What rule should the reset's 7 days follow?**
- **Recommended: A, due from 6 days 12 hours after the last reset** (§5.1). The reset lands on the 7th night whatever the tick does within half a day, and the twins cannot differ. → ✅ **Decision 289.**
- B: compare UTC calendar dates (§5.2). The same on today's tick, but its line is midnight UTC, and both sides must be converted to UTC.
- C: leave it, and write « every 7 or 8 nights » in the docs.

**Q2 (290). When?**
- **Recommended: build now as one backend PR, on your word;** then the deploy on your word, before 2026-12-08 03:30 UTC, so that reset is the first weekly one. → ✅ **Decision 290.**
- Or with the next backend deploy that carries other work.

---

## 12. Found next to it

- **`not_due` leaves no trace.** It goes into the tick's response, which nothing keeps, and writes no log line. The 2026-11-30 diagnosis had to infer it from what was absent (§9.1 of the restore spec). The read after this build works the same way: a `ran` line on the 7th night, none before. A daily `demo_reset not_due` line would make each night visible. Not decided here.
- **A stale « subscriptions cron »** in `demo_reset_service.dart:139`, `migrations.dart:1020-1022` and BACKEND.md T69: the reset has ridden the maintenance tick since 2026-10-21 ([infra-cron-maintenance.md](infra-cron-maintenance.md)). Corrected in the build (§8.3).

---

## 13. Review log

- **2026-11-30, drafted.** Read:
  - the gate, the capture, the offer pin, the rebuilt agenda and `markReset`;
  - both snapshot stores, the maintenance route and tick, and the Scheduler script;
  - the reset's tests;
  - the restore spec's §9.1 and §12 (on records PR #932's branch).

  Reproduced the 8-night cadence on the real service in memory with a throwaway probe, deleted after (§2.3).
- **2026-11-30, reviewed once by an independent read-only reader, told to refute it against the code.** No blocker. Every line reference right except one description (`:16-17`); the arithmetic and the mutation table hold, and no tolerance survives the six steps. Folded in:
  - **Should-fix:**
    - the case's place: last, or on Postgres it overwrites the one snapshot row `[snapshot kept]` reads (§8.1);
    - step 4's « today » is `ran`, not `not_due`, since today step 3 does not run;
    - four more comments that state the cadence or the old cron (§8.3).
  - **Nits:**
    - « at or later » in the second;
    - the script's « no retries » (§2.1, §5.1);
    - the log's arrival is not the stored `now` (§2.2);
    - coverage after a late capture is about 22.5 days;
    - only the in-memory `last` needs a UTC conversion under B;
    - a deploy before 12-01 also decides 12-01.
- **2026-11-30, answered:** « Approve as recommended », both (decisions 289–290, batch 16 in the BACKLOG).
- **2026-11-30, merged and built** (§8.4), on the owner's « Merge and build »: the spec merged (#933, `8eda0b92`, the tree of `main` that of the tested head); red first on both twins for §8.1's reason, then green; m1–m5 red with their texts.
- **2026-11-30, merged and deployed** (§9.1): #938 merged on the owner's « Merge it » (`3f717193`, the tree of `main` that of the tested head); deployed on « Deploy it » and « Yes, approve it » (`myweli-api-00067-ffv`, image `3f71719`); read back: `/health` 200, no warning, production checks 13 of 13.
- **2026-12-28, read after** (§9.2), on the owner's « do it », the logs only: four resets, 7 nights apart, none on another night. The old rule would have missed 2026-12-15 and 2026-12-22, not 2026-12-08, which §9 had expected to be the first difference.
