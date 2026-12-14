# The deposit proof: our team sees it in a dispute, and nowhere else (F1)

| | |
|---|---|
| **Status** | **Approved 2026-12-14** on the owner's « Merge all, then build », with §9's answer as recommended (decision 331: a resolved dispute keeps its proof). **Built and merged 2026-12-14** (#981, `c22bf43f`, §11). **Live 2026-12-14 at 15:41 UTC** on the owner's « Deploy it » and « Yes, approve it » (§12) |
| **Owner** | the project owner: the answer, the merge and the deploy, each on their word |
| **Last updated** | 2026-12-14 |
| **PRD ref / phase** | FR-WEB-AD-003 (disputes) · V1 |
| **ROADMAP entry** | [2026-12-04-deposit-proof-spec.md](../roadmap/entries/2026-12-04-deposit-proof-spec.md) |
| **Related** | [consumer-store-packet.md](consumer-store-packet.md) §10 F1 · decision 305 · [consumer-deposit.md](consumer-deposit.md) §6 · [admin-console.md](admin-console.md) §12 · threats T16 and T17 of [BACKEND.md](../BACKEND.md) §7 |
| **Skills checked** | myweli-backend-guardrails · myweli-verification-guardrails |

## 1. What is wrong

The privacy policy says that a deposit's proof can be seen by the client, by the salon « et, en cas de
litige, par notre équipe » (`web/app/politique-confidentialite/page.tsx:155-158`). The server allows more.

- **In the admin console, the sentence is true.** It opens a proof only from a dispute's page
  (`DisputeService.detail`). An admin opens a dispute with a reason, and the audit log keeps who and why.
- **On the server, it is not.** `GET /appointments/{id}/deposit-screenshot`, the address the two apps and
  the website use, also answers any admin's token, for any booking, with no dispute and no record
  (`backend/lib/src/deposit_service.dart:165-166`). No screen of ours uses it that way. Someone holding an
  admin's session could.

The API's contract already says the opposite: « Restricted to the two parties to the transaction […]
anyone else gets 403 » (`docs/api/openapi.yaml`, this path). So the code is what is wrong, not the texts.

**Not known:** whether an admin ever read a proof this way. The request logs keep the address and not the
role, so they cannot say.

## 2. Scope

**In:** the server only. One address stops answering admins; a dispute's page keeps its proof.

**Out:**
- the policy and the terms: they become true as written, so neither changes;
- the three apps, the website and the console: none of them asks for a proof this way as an admin;
- how long a proof is kept, and what an account's deletion erases: unchanged.

## 3. What changes

1. **`DepositService.screenshotUrl`** (the address above) knows two people: the booking's client and its
   salon. Any other token gets `403 forbidden`, an admin's included, as a stranger's does today.
2. **`DepositService.disputeProofUrl(appointmentId)`**, new, gives the proof to a dispute. Only
   `DisputeService.detail` calls it, after it has read the dispute. It takes no role: the dispute is the
   permission, and `/admin/*` already refuses everyone but an admin.
3. **Both use the same last check,** in one private function: the file must be the booking's own
   (`deposit/{client}/…`), or the answer is « not found ». It is today's check, moved, not changed.

No new table, no migration, no new address, no new error code.

## 4. A closed dispute

A dispute is `open` or `resolved`, and a resolved one cannot be reopened. Today its page still shows the
proof. **Proposed: keep that** (§9, Q1). The case stays complete if a client or a salon comes back, and
the dispute is still the reason our team sees it.

## 5. Contract

`docs/api/openapi.yaml`: the description of this path gains one sentence, « An admin reads a proof from
the dispute only (`GET /admin/disputes/{id}`) ». The codes are already right.

## 6. Security

- **T16:** the proof's readers become « the booking's client, its salon, and an admin through a dispute ».
- **T17:** « admins are authorized on `DepositService.screenshotUrl` » is replaced by the dispute.
- **What this does not stop:** an admin can open a dispute on any booking, with any reason, and then see
  its proof. That is decided (admin-console.md §12.1, item 3) and recorded each time, which is the point:
  no proof is read without a dispute, and every dispute's opening is in the log with its admin and reason.
- **No line is added to the audit log when the page is opened.** `dispute.open` is already there before
  any proof can be. **So the log does not say who looked** (the independent review, 2026-12-14): it names
  the admin who opened the dispute, and any other admin can open the same page with no new line.
  `DisputeService.detail` keeps its `adminId` parameter unused. Recording each view would be a separate
  change, not made here.

## 7. Tests (each watched red before the fix)

- **The address itself,** with a real admin token: 403 on a booking that has a proof, with an open dispute
  and without one. The client and the salon still get 200.
- **A dispute's page:** the proof is there, open and resolved; with no proof the field is null.
- **The file of someone else** is « not found » on both roads, as today.
- **A source guard:** only `DisputeService` calls `disputeProofUrl`.
- The existing test « its own proof presigns for all three audiences » states the defect. It becomes two
  audiences, and the dispute.

## 8. Rollout

1. One backend PR, with `BACKEND.md`, `openapi.yaml`, `consumer-deposit.md` and `admin-console.md`.
   Merging it changes nothing in production.
2. The deploy, on the owner's word, then their approval of the production review.
3. **Read back:** the live revision and its image, and `/health`. The refusal itself needs an admin's
   session, which only the owner has: they open one dispute's page in the console, if there is one, and see
   that it still loads. The tests hold the 403.

**Back out:** the previous revision. Nothing is stored differently.

## 9. Question for the owner

1. **Once a dispute is resolved, can our team still open its proof?** *Recommended: yes,* as today (§4).
   The other answer, hiding it, is as short to build; a client who comes back would then need a new
   dispute before we can look again.
   **Answered 2026-12-14 (decision 331): yes**, by « Merge all, then build ».

## 10. Definition of done

- [x] `dart format` clean, `dart analyze` at 0, the suite green, the new tests watched red first (§11)
- [x] the contract, T16, T17 and the two specs say the same thing as the code
- [x] deployed on the owner's word, and read back (§8, §12). The owner's look at one dispute page is still owed

## 11. As built (2026-12-14)

- **`DepositService.screenshotUrl`** authorizes `role == 'provider'` (the salon's `journal.viewAll`) and
  `role == 'user'` (the booking's client). Every other role is `forbidden`. That is a little stricter than
  §3 says: an unknown role used to be compared with the client's id, and now it is refused outright.
- **`DepositService.disputeProofUrl(appointmentId)`** and `screenshotUrl` end in one private function,
  `_presignOwnProof`, which holds the own-file check unchanged.
- **`DisputeService.detail`** calls `disputeProofUrl` once it has read the dispute. Its `adminId` is no
  longer used there; the signature stays, because the route passes it.
- **The contract** says it on both paths, and `web/lib/api/schema.ts` is regenerated (two comment lines).
- **Tests:** `backend/test/deposit_proof_access_test.dart`, 11 tests. They check five things:
  - the address with real tokens: the client and the salon get 200 and an admin 403, with and without an
    open dispute;
  - deny by default, with the client's own id under another role;
  - a dispute's page, open, resolved, without a proof, and with someone else's file (the test without a
    proof pins today's behaviour: it passed before the fix too);
  - two source guards over `lib/`, `routes/` and `main.dart`:
    - the name `disputeProofUrl` appears in code twice, its declaration and `DisputeService`; a
      tear-off counts, a comment does not;
    - the shared presign function has its declaration and two callers, and the server presigns a read
      link in two places only, the deposit bucket once and the KYC bucket once, each bucket written at
      the call;
  - the comment stripper itself: it keeps strings, so a `//` inside `'https://…'` hides nothing.

  `deposit_claim_test.dart` now says « its two parties and a dispute ».
- **The independent review (2026-12-14)** found no way around the fix and no broken caller. It found two
  holes in the first source guard, both closed in the same PR:
  - the guard counted a name, so a new method calling the shared presign, plus a route using it, was a
    second road with every test green;
  - its regex comment stripper read the `//` of a URL as a comment, so a call written after a URL on the
    same line was invisible.
- **Watched red** on a copy of the commit: 13 mutations, each red.
  - M1: the admin branch put back;
  - M2: the old « else » that compared any role's id;
  - M3: the dispute road without the own-file check;
  - M4: the page asking the parties' address as admin, as before;
  - M5: a second caller in the route;
  - M6: a tear-off;
  - M8: a resolved dispute hiding its proof;
  - M9: the parties' road without the own-file check;
  - M10: the review's bypass, a new method on the shared presign;
  - M11: a presign of the deposit bucket in a route;
  - M12: a call written after a URL on one line;
  - M13: the KYC presign switched to the deposit bucket;
  - M14: a tear-off in `main.dart`.

  Two controls stayed green: M0, nothing changed, and M7, a comment naming the method. A first run of
  M12–M14 failed to compile because the script restored M11's two edits in the wrong order. That counted
  as no result, and they were run again.
- **Not checked:** the refusal against production. It needs an admin's session (§8.3).

## 12. In production (2026-12-14)

- **Deployed** by `deploy-backend.yml` run 49324194217, dispatched with `image_tag=c22bf43` on the owner's
  « Deploy it ». The `backend-production` review was approved through the API on their « Yes, approve it ».
  The run's log reads `IMAGE_TAG: c22bf43` and verifies the serving digest.
- **Read back at 15:42 UTC:**
  - revision `myweli-api-00072-pph` takes 100 % of the traffic;
  - its image is `c22bf43`'s Linux build (`sha256:d297b7b8…`), the build inside `c22bf43`'s multi-platform
    digest `sha256:9414a938…`; the run's log shows one resolving to the other;
  - the image differs from the previous revision's (`sha256:8d660638…`), so the code did change;
  - `/health` answers 200, and the revision's log holds no error.
- **Read again at 16:02 UTC:** still 100 %, health 200, no error. 57 requests answered 200; the only
  401s were the two probes below. No client or salon asked for a proof in those 20 minutes, so a real
  party's 200 is not observed in production either.
- **Rollback:** `myweli-api-00071-fwt`, live from 2026-12-04 until this deploy. Nothing is stored
  differently.
- **Not observed in production:** the 403 itself. It needs an admin's session, which only the owner has.
  A request without a token answers 401 before and after, so it proves nothing about this change. The tests
  hold the refusal (§11). The owner's look at one dispute page in the console is the remaining check.
