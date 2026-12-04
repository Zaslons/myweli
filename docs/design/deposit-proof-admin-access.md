# The deposit proof: our team sees it in a dispute, and nowhere else (F1)

| | |
|---|---|
| **Status** | **Draft, 2026-12-04.** Written on the owner's « Yes, start them », which chose to close the access and keep the policy's sentence. Waits for approval (§9). Nothing is built |
| **Owner** | the project owner: the answer, the merge and the deploy, each on their word |
| **Last updated** | 2026-12-04 |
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
  no proof is read without a name and a reason in the log.
- **No line is added to the audit log when the page is opened.** `dispute.open` is already there before
  any proof can be.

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

## 10. Definition of done

- [ ] `dart format` clean, `dart analyze` at 0, the suite green, the new tests watched red first
- [ ] the contract, T16, T17 and the two specs say the same thing as the code
- [ ] deployed on the owner's word, and read back (§8)
