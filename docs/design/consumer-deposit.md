# Consumer deposit / Mobile Money flow — design spec

| | |
|---|---|
| **Status** | B1 (backend) **Built** (PR #79, merged) · B2 (app) **Built** |
| **Owner** | Sadreddine |
| **Last updated** | 2026-06-26 |
| **PRD ref / phase** | Payments & deposits · V1 (PRD §6.1 custody model, §9.4, FR-PAY-001…005) — **top risk** |
| **ROADMAP entry** | Phase 3 — Backend build + integration (added on build) |
| **Skills checked** | myweli-backend-guardrails ✓ + myweli-dev-guardrails (deposit/accept UX) |

## 1. Goal & scope

Complete the **no-custody deposit flow** on the real backend, **securely**. Per PRD §6.1 (binding) + §9.4: Myweli **never holds money** — the client pays the salon's Mobile Money **directly** (Wave deep-link / copyable number+amount), **attaches a screenshot** as proof, and the salon **views it and confirms** (accept → `confirmed`). Deposits are **opt-in per salon**; refunds are salon↔client. **No aggregator** in V1.

**This is mostly hardening + wiring** — most of the flow already exists. The audit:

| Already built | Gap this slice closes |
|---|---|
| Deposit **policy** (%, MoMo handle), server-authoritative | — |
| Booking computes `depositAmount`/`balanceDue`, stores `depositScreenshotUrl`, `pending` | — |
| Consumer **deposit sheet**: Wave deep-link, "Copier", attach screenshot, book | screenshot goes to the **public** bucket (✗) + uses the **mock picker** (✗ in API mode) |
| Salon **sees** the screenshot on accept; **accept = confirm receipt** | salon renders a **public URL** (✗) |
| — | **no "pay later"** (attach a screenshot to an already-pending booking) |

**In scope:**
- **B1 (backend):** a `deposit` upload purpose (**consumer-authenticated, private**, prefix `deposit/{userId}`); **signed-GET** viewing (`StorageService.presignGet`) so only the consumer + the owning salon can see the screenshot; `POST /appointments/{id}/deposit` (pay-later submit) + `GET /appointments/{id}/deposit-screenshot` (signed URL); `depositScreenshotUrl` becomes a **private key**.
- **B2 (app):** the deposit sheet uploads via the **private** path with the **real picker** (key, not public URL); preview shows the just-picked **local file**; a **pay-later** "Envoyer l'acompte" entry on the **consumer appointment-detail** screen (submit-mode sheet → `POST …/deposit`); the consumer "view my proof" + the **pro accept screen** fetch the **signed URL** to display.

**Out of scope:** real Mobile Money **aggregator** / one-tap pay (deferred, OQ-1); in-app **full payment**, wallet, tipping (V2/V3); **automated refunds** (salon↔client — Myweli surfaces the policy only, FR-PAY-005); Myweli-issued receipts (no Myweli-side transaction).

## 2. UX & flows
**At booking** — *changed 2026-12-23, decision 416: [client-book-then-deposit.md](client-book-then-deposit.md).* « Confirmer la réservation » **books first** (`pending`, no key). The deposit sheet then opens on the booking made, with the server's amounts: "Acompte X · Solde Y", **Payer avec Wave** / copy number, **attach screenshot** (real picker in API mode → private upload → key; preview = the local file), **"Envoyer l'acompte"** → `POST /appointments/{id}/deposit`. **« Plus tard »** leaves the booking as it is; the deposit is then sent from the appointment (below). *Before: the sheet came first and "J'ai payé l'acompte" made the booking, with an optional screenshot (decision B2-1) — a time taken meanwhile was money with the salon and no booking.*

**Pay-later (consumer appointment detail)** — an **Acompte card** reflecting real state:
- *pending, no proof* → "Acompte à envoyer" + **"Envoyer l'acompte"** → the same sheet in **submit mode** (attach → `POST /appointments/{id}/deposit`).
- *proof attached, awaiting* → "En attente de confirmation" + **"Voir ma capture"** (fetch signed URL → view).
- *confirmed* → "Acompte confirmé par le salon".

**Pro appointment detail** — replace the direct-URL render with a **signed-GET fetch** (provider session): thumbnail (tap to enlarge) · "Aucune capture jointe" · loading · fetch-error. "Confirmez une fois l'acompte reçu" guidance stays; **accept = confirm receipt** → `confirmed`.

**States** (every surface): loading · empty (no salon handle / no proof) · error (upload/network/fetch) · success · offline. French copy. Reuses `AppButton`, `TimedCachedImage`, the API-mode picker-gating pattern. Cancellation policy stays display-only (FR-APPT-003/005). Notifications deferred.

## 3. API & contract
- **`POST /uploads/sign`** gains **`purpose=deposit`** — **consumer** (`user`) token → presigns into the **private** bucket, prefix `deposit/{userId}` (server-built from the token), returns the `key` only (images: jpeg/png/webp). (gallery/kyc remain provider-only; the route gates role by purpose.)
- **`POST /appointments/{id}/deposit`** — **consumer owner** (`appointment.userId == sub`); body `{ "screenshotKey": "deposit/{userId}/…" }` (validated under the caller's prefix); the booking must be `pending` — *and, since 2026-12-23 ([deposit-proof-late-or-not-due.md](deposit-proof-late-or-not-due.md), BACKLOG B12.15), must ask for a deposit (`409 no_deposit_due`) and have its time still ahead (`409 appointment_passed`; exactly at the time counts as past; the same key sent again after a lost answer is still answered `200`)*; sets `depositScreenshotUrl = key`. → 200 the updated `Appointment`. (Booking can still include the key inline at create — **and since
[backend-upload-claim-hardening.md](backend-upload-claim-hardening.md) §6.1 the create path
applies the SAME prefix check, size verification and promotion; before that it stored the
string verbatim, which made the read endpoint presign keys the booking did not own and let
production's daily `pending/` expiry delete every honestly-attached proof.** This endpoint
enables pay-later/replace.)
- **`GET /appointments/{id}/deposit-screenshot`** — authorized to the booking's **consumer** (`userId == sub`) **or** the booking's **salon** (since the access module: a member of the salon with `journal.viewAll`; at first, the provider account's `providerId == appointment.providerId`); returns `{ "url": "<short-lived signed GET URL>" }`. 404 if no screenshot. **Anyone else gets 403, an admin's token included (F1, 2026-12):** our team reads a proof from a dispute's page only (`GET /admin/disputes/{id}` → `DepositService.disputeProofUrl`), as the privacy policy says. Until then this address also answered any admin's token, for any booking ([deposit-proof-admin-access.md](deposit-proof-admin-access.md)).

Errors: 400 `invalid_input` (foreign/missing key, wrong content-type), 401, 403, 404, 405. No new money endpoints (Myweli moves nothing).

**Replace and replay (2026-08-15).** Neither surface offers a « renvoyer la
capture » control — both gate the attach CTA on the proof being *absent* — so a
second submit is never a deliberate act. It is exclusively a failure retry, and
the two clients retried differently, hitting different defects:

- **Web** re-uploads a fresh key on every click, so a request that landed but
  whose reply was lost left the superseded object behind. It sits at its
  promoted path, outside `pending/`, where no lifecycle rule reaches it — and
  `anonymizeUser` hands erasure only the key each row *currently* holds, so a
  real person's payment proof outlived `DELETE /me` with nothing pointing at it.
  `submit` now deletes the object it supersedes: **after** the row points at the
  new one (delete-then-failed-update would leave a live booking pointing at
  destroyed proof the salon and an admin can both request), re-validated against
  the caller's own `deposit/{userId}/` prefix, and best-effort — one leaked
  object must never fail a recorded payment.
- **Mobile** keeps the key across a failure and re-sends it. Claiming deletes the
  pending source, so the retry HEADed an object we had deleted ourselves and got
  `upload_not_found` → 400; the only way out was « Retirer » and re-pick. A
  re-send whose **promoted** form already equals what is stored is now the
  success it always was. The comparison must be on the promoted form: the client
  only ever holds the pending key, so `key == stored` can never be true.

The replay stays **below** the status gate — arriving after the salon accepted is
still `invalid_state`, because re-confirming a key on a settled booking is a
different act from retrying a lost reply. And it returns before any delete, so a
replay destroys nothing.

The route suppresses both notifications on a replay: the salon was already told,
and telling it again would have it chase a justificatif it has been looking at
since the first attempt.

## 4. Data model
None new. `appointments.deposit_screenshot_url` now holds a **private object key** (not a public URL). The deposit "intent" is the appointment itself (`depositAmount` + `depositScreenshotUrl` + `pending` status); "receipt confirmed" = the salon's `accept` (`pending → confirmed`) — no separate payment entity (matches FR: no Myweli-side transaction). Screenshots live in a **dedicated private bucket `R2_DEPOSIT_BUCKET`**, kept apart from `R2_KYC_BUCKET` so the two can have independent retention (deposits are transient → can auto-expire; KYC is retained for compliance), credential scoping, and blast-radius isolation. Bucket selection is a typed `StorageBucket { public, kyc, deposit }`.

## 5. Architecture & patterns
- **`StorageService.presignGet({key, ttl})`** → a short-lived **signed GET** URL for a private-bucket object. `R2StorageService`: AWS **SigV4 query-string presign** (GET, `X-Amz-*` params, `SignedHeaders=host`, `UNSIGNED-PAYLOAD`) — in-house with `crypto`. `FakeStorageService`: a deterministic fake URL.
- **`UploadSigningService.sign`** learns `purpose=deposit`: prefix `deposit/{accountId}` where `accountId` is the consumer's `sub` (no provider lookup), `private: true`, image content-types. The `/uploads/sign` route gates role **per purpose** (`deposit` → `user`; `gallery`/`kyc` → `provider`).
- **`DepositService`** (new; `AppointmentRepository` + `ProviderAuthRepository` + `StorageService`):
  - `submit(userId, appointmentId, key)` → `byId`; owner + `pending` + key-prefix (`deposit/{userId}/`) checks → `update(depositScreenshotUrl)`.
  - `screenshotUrl(appointmentId, {sub, role})` → load + authorize (consumer owner **or** owning salon; any other role `forbidden`) → `presignGet(key)` → `{url}` (or `not_found`).
  - `disputeProofUrl(appointmentId)` (F1) → the same last check and presign, for `DisputeService.detail` only (a source guard pins the one caller).
- **`AppointmentRepository.update`** handles a `depositScreenshotUrl` change (in-memory + Postgres `SET deposit_screenshot_url`).
- **Routes** (thin): `routes/appointments/[id]/deposit.dart` (POST) + `routes/appointments/[id]/deposit-screenshot.dart` (GET); `/uploads/sign` extended. DI + middleware provide `DepositService`.
- **App (B2):**
  - Consumer `AppointmentServiceInterface` (+ Api + Mock) gains `uploadDepositScreenshot({source}) → key` (compress → `/uploads/sign?purpose=deposit` on the **consumer** session → multipart POST → key), `submitDeposit({appointmentId, screenshotKey}) → Appointment`, `depositScreenshotUrl({appointmentId}) → url` (signed GET). `AppointmentProvider` exposes thin wrappers + refreshes after submit.
  - Pro service (`ApiProService` + mock) gains `depositScreenshotUrl(appointmentId) → url` (provider session GET) for the accept screen.
  - `deposit_payment_sheet` takes the `appointmentId` of a booking that exists and calls `submitDeposit` (`showDepositSheet`). *Until decision 416 the id was optional, and its absence was a **book mode**; that mode is gone.* Picker gated by `AppConfig.useApiBackend` (real vs mock), like gallery/reviews. Holds `_screenshotKey` + `_localPreviewPath`.
  - `Appointment.depositScreenshotUrl` stays the DTO field but now holds an **opaque key**; the UI uses its **presence** as "proof attached" and never renders it directly — it fetches the signed URL on demand.

## 6. Security & authz (this is money-adjacent PII)
- **No custody** — the server never moves or holds funds; it records the booking + the screenshot key + status. (PRD §6.1.)
- Deposit uploads are **consumer-only, self-scoped** (key prefix `deposit/{sub}`); submit re-checks the key is under the caller's prefix (no foreign key). Screenshots are **private** (no public URL ever); viewing is a **short-TTL signed-GET** restricted to the booking's consumer **or** its salon.
- `depositAmount` stays **server-computed** from the policy (client never sets it). Wave links carry recipient+amount only; the client authorises in their own app.
- **Threat model:** new **T16** (deposit screenshot) — private bucket + unguessable key + signed-GET (owner consumer or owning salon only) + no bytes through the API + no custody; amount server-authoritative.

## 7. Performance
- `presignGet`/`sign` are pure HMAC (sub-ms). Bytes go client → storage directly. Submit = one `byId` + one `update`. View = one `byId` + a sign. No N+1.

## 8. Testing plan
- **Storage:** `R2StorageService.presignGet` structure (host, `X-Amz-Algorithm/Credential/Date/Expires/SignedHeaders`, 64-hex signature, private bucket); Fake returns a usable URL. `purpose=deposit` → private key `deposit/{sub}/…`, no public URL, consumer-scoped.
- **DepositService:** submit (owner + pending + key-prefix; foreign key / non-owner / non-pending → error); `screenshotUrl` authorizes consumer owner + owning salon, rejects a stranger, 404 when no screenshot.
- **Routes:** `/uploads/sign` deposit → consumer 200 / provider 403; `POST …/deposit` → 200 / not-owner 403 / 400 bad key; `GET …/deposit-screenshot` → 200 {url} / stranger 403 / 404 none / 401.
- **App (B2):** Mock appointment service — `uploadDepositScreenshot` → fake key, `submitDeposit` updates + returns the appointment, `depositScreenshotUrl` → placeholder; mock realism (latency/error). `AppointmentProvider` wrappers. Widget/provider tests: sheet book-mode vs submit-mode, picker gated by `useApiBackend`, the detail Acompte card states (à envoyer / en attente / confirmé), pro signed-fetch states (proof / none / error). `flutter analyze` 0; all four UI states.

## 9. Definition of done (per PR)
- [ ] `dart format` clean · `dart analyze` 0 · tests green (incl. DB-gated where relevant).
- [ ] OpenAPI: the deposit upload purpose + `/appointments/{id}/deposit` + `/appointments/{id}/deposit-screenshot`.
- [ ] Threat model **T16**; ROADMAP entry; spec cross-linked; status → Built.
- [ ] No secrets; new `R2_DEPOSIT_BUCKET` (private) via env + `.env.example`. Feature-branch + PRs; CI green; no Claude attribution.

## 10. Decisions (signed off)
1. **Private + signed-GET** for the screenshot (not public). ✓
2. **Pay-later** `POST /appointments/{id}/deposit` (book now, attach proof later); booking-with-key still works. ✓
3. **Two PRs** — B1 backend → B2 app. ✓
4. **Dedicated private bucket** `R2_DEPOSIT_BUCKET`, separate from KYC (independent retention / credential scope / blast radius; R2 has no per-bucket fee). Bucket selection is a typed `StorageBucket` enum. ✓
5. **B2-1:** screenshot **optional at booking** + pay-later (PRD FR-PAY-004), not required-to-book. ✓
6. **B2-2:** pay-later entry on the **consumer appointment-detail** screen only (not the My-bookings list). ✓
7. Carried in (binding): **no custody**; Wave deep-link / copy-number; **opt-in per salon**; refunds salon↔client; **no aggregator** (V1). ✓

## 11. Open questions
_None open._
