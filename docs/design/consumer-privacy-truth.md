# B2 — the privacy policy and the deletion page say what MyWeli does with a client's data

| | |
|---|---|
| **Module** | web: the text of `web/app/politique-confidentialite/page.tsx` and `web/app/suppression-compte/page.tsx`, the shared date (`web/lib/legal.ts`, `infra/legal/registration-manifest.json`). Backend: three small changes so the text can be short and true (§3): the message log, a replaced profile photo, expired sign-in codes |
| **Status** | **Approved 2026-11-30: the owner answered Q1–Q5 « Approve as recommended », decisions 291–295 (§11)**, and merged the same day (#934, `605962a5`). Written on the owner's « Yes, start B2 » (audit §7, Track B). Read once by an independent reviewer told to refute it: 1 blocker, 12 should-fix and 5 nits, all taken in (§13). **B2-api built 2026-11-30** on the owner's « Yes, build B2-api » (§14). **§8 step 3's read-only count read 2026-11-30 15:08 UTC** on the owner's « Yes, run the count » (§14.2): 40 unsent message rows, none ever sent; 61 expired e-mail codes. **B2-api merged** (#939, `27d37ecf`) **and deployed 2026-11-30** (`myweli-api-00068-h28`), **read back after the deploy and after the first night** (§14.3): 0 message rows, 0 sign-in codes left. **B2w built 2026-12-01** on the owner's « Yes, build B2w » (§15), three wordings changed on the owner's answer (decision 296), **merged** on « Merge, none in review » (#943, `82c5cc74`) **and live on `myweli.com` since 13:10 UTC, read back** (§15.1). **B2 is done;** this spec's last step is its records PR |
| **Owner** | the project owner: the answers, each merge (the web one deploys `myweli.com`), the backend deploy, and the read-only production reads |
| **Last updated** | 2026-12-01 |
| **PRD ref / phase** | FR-AUTH-005 [V1] (account deletion), FR-NOTIF-001 (the message log) · V1 |
| **BACKLOG item** | B0.10 (MyWeli, client), audit [consumer-app-release-audit.md](consumer-app-release-audit.md) §7 row B2, gap 5 |
| **ROADMAP entry** | [2026-11-30-consumer-privacy-truth-spec.md](../roadmap/entries/2026-11-30-consumer-privacy-truth-spec.md) |
| **Skills checked** | myweli-web-guardrails, myweli-backend-guardrails, myweli-verification-guardrails · [WEB.md](../WEB.md) · [WEB-SYSTEM.md](WEB-SYSTEM.md) §15 · [BACKEND.md](../BACKEND.md) §3 · decision 73 (the five store-linked pages) |
| **Related** | [legal-l1.md](legal-l1.md) (the pages' origin) · [web-privacy-pro-deletion.md](web-privacy-pro-deletion.md) (B0.23, the last policy change, the model for §6–§8) · [deleted-owner-salon-purge.md](deleted-owner-salon-purge.md) §10 step 6 (B0.24's text PRs, which share the policy, §5) · [account-deletion-erasure.md](account-deletion-erasure.md) §4 · [consumer-avatar-upload.md](consumer-avatar-upload.md) · [messaging-termii.md](messaging-termii.md) §2 (the `disabled` provider) |

OBSERVED = read in the code at `main` `7bc784af` (2026-11-30). INFERRED = reasoned from it. UNVERIFIED =
not checkable from the repository; §9 says who can check. Line numbers are `page.tsx`'s unless named.

## 0. In one paragraph

The audit (2026-11-23) found four things wrong on these two pages: the client's own profile photo,
not named; the deletion page's missing photo and missing durations; « Nos messages » in the present
tense. Re-reading every client claim on both pages against today's code found more, and two of them
are not text problems. **The server writes a message to its log for every booking event, with the
client's number and the full text, although nothing is sent, and keeps it forever.** **A replaced
profile photo is never erased, even when the account is deleted.** The policy's own rule is to fix the
software rather than the sentence (`page.tsx:270-276`, « Nous l’avons corrigé dans le logiciel plutôt
que dans cette page »). So B2 is two PRs: **B2-api**, three small server changes, deployed and read back;
then **B2w**, the text, which describes what the server then does.

## 1. Goal & scope

**Goal:** every sentence a client reads on `/politique-confidentialite` and `/suppression-compte`
about their own data is true of the deployed code, and says how long kept data stays.

**In:**
- B2-api (§3): no message logged while sending is off, 90 days once on, the existing rows deleted; the
  old profile photo erased when replaced, and every photo of the account at its deletion; expired
  sign-in codes deleted nightly.
- B2w (§4): seven policy sentences and five deletion-page changes; the shared date (§6).
- The B0.24 client sentence on `/suppression-compte`, as its session agreed (§5).

**Out, each with its reason:**
- **The policy's « Conservation » section, `/pro/suppression-compte`, play-store-forms §4:** B0.24's
  text PRs (§5).
- **The database backups** (7 days): B0.28, which first needs a read-only Cloud SQL describe.
- **The store labels** (App Store privacy label, Play's Data safety for the client app): B3, which
  derives them from the binary. §10 lists what B2 changes for B3.
- **The CGU and the mentions légales:** nothing in them is wrong about a client's data (read here).
- **The public review data's technical ids** and **Vercel's own request logs:** follow-ups (§10).

## 2. What the code does today (each re-read here)

| # | The page says | The code does | Evidence |
|---|---|---|---|
| F1 | « la photo de profil transmise par Google » (`:119-120`) | the app uploads the client's **own** photo, to the **public** bucket under `avatar/{userId}/`; for Google, only the link is kept (Apple sends no photo). Only `/me` and our admin console return it: no salon, review or other client sees it | `mobile/lib/screens/profile/edit_profile_screen.dart:95-109`; `backend/lib/src/upload_signing_service.dart:94-97,140-149`; `backend/routes/me/index.dart:88-102`; `backend/lib/src/auth/id_token_verifier.dart:154`; `avatar_url` appears in no other client-facing DTO (grep); the admin console's user list and detail return it (`backend/lib/src/admin/admin_user_service.dart:34,50`). **A Pro has no profile photo:** `provider_users` has no avatar column and the Pro sign-in keeps no Google picture |
| F2 | (nothing) | a **replaced** photo is never deleted: `PATCH /me` promotes the new one and leaves the old object; deletion erases only the **current** url | `backend/routes/me/index.dart:88-110`; `backend/lib/src/privacy/user_erasure_service.dart:179-183` |
| F3 | « le contenu des SMS et messages WhatsApp transactionnels que nous envoyons, comme preuve d’envoi » (`:157-159`) | nothing is sent (`MESSAGING_PROVIDER=disabled`), but every booking event (accept, reject, cancel, reschedule, deposit, reminder) **writes a row** with the client's number, the template's parameters and the full text, status `failed`. **No code deletes from that table.** This was chosen on purpose in G1, to keep « an honest, queryable record of what was never sent » | `backend/lib/src/messaging/messaging_service.dart:39-66`; `booking_notifier.dart:52-58,132-138`; `messaging_provider.dart:22-47`; table `outbound_messages` (`backend/lib/src/db/migrations.dart:390-404`), used only by `postgres_messaging_outbox_repository.dart` (insert, update, list); [messaging-termii.md](messaging-termii.md) §2 |
| F4 | « les codes à usage unique — conservés sous forme d’empreinte … valables cinq minutes » (`:125-126`) | the hash is true and so are the 5 minutes, but **the row stays forever**, with the address or number in clear: no code deletes an expired code. Deletion removes the rows of the account's phone and **current** e-mail only, so an e-mail-change code sent to a new address survives it | `backend/lib/src/db/migrations.dart:32-38,535-541,569-575`; `postgres_auth_repository.dart:20,568-588`; `backend/lib/src/auth/email_change_service.dart:80`; the maintenance tick prunes only throttles, rate limits and kept answers (`backend/lib/src/maintenance/maintenance_tick.dart:55-63`) |
| F5 | « Votre position … Elle ne quitte jamais votre appareil » (`:183`) | no coordinate reaches our API (true), but the map centred on you asks CARTO for **the tiles of that area**, so CARTO sees the area with the IP (INFERRED from how tiles are addressed) | `mobile/lib/services/api/api_provider_service.dart:63-73,144-150`; `web/components/discovery/ResultsMap.tsx:175-176`; `mobile/lib/core/map/carto_basemap.dart:34` |
| F6 | « l’adresse de la page demandée » kept 30 days (`:89-95`) | true, and that address **contains the typed search text**: a client's salon search (`?q=`), and a salon's search in its client list (`?query=`), which can be a client's name or number. The page does not say so; the store labels must (gap 5, decision 144) | `api_provider_service.dart:67`; `web/lib/api/providers.ts:120,188`; `backend/routes/providers/[id]/clients/index.dart:11,42` |
| F7 | « Vos notifications … Si vous autorisez les notifications dans votre navigateur … » (`:150-155`) | only the **Pro** site offers browser notifications; the client site never asks. The app keeps a **history** of booking notifications (the text of each), which the page does not name | `web/lib/pro/browser-push.ts`; `web/app/api/pro/devices/route.ts`; `booking_notifier.dart:61-64` |
| F8 | « Vos avis — votre nom d’affichage, votre note, votre texte et vos photos » (`:141-142`) | the salon page also shows the date, « avec {la personne} » and « Réservation vérifiée » (every review: `verified: true`, `backend/lib/src/reviews_service.dart:200`); the **service** is not shown, but is in the public API's data (`postgres_reviews_repository.dart:166`). A report keeps its optional reason and the reporter's id until the account is deleted | `web/components/provider/ReviewList.tsx:176-184,268-311` (no `serviceName`, grep; nor the app's review tile); `backend/routes/reviews/[id]/report.dart:25-31`; table `review_reports` (`migrations.dart:330-340`) |
| F9 | `/suppression-compte` « Ce qui est supprimé » (`:107-130`) | also done by the code and not named: the profile photo (best effort, F2's limit), the request to Apple to revoke « Continuer avec Apple », sent only when an Apple token was kept (tokens are kept since B0.12, 2026-11-10; the policy never says so) | `user_erasure_service.dart:179-190`; `backend/lib/src/auth/apple_tokens.dart:383`; `migrations.dart:1137-1155` |
| F10 | « Ce qui est conservé » (`:155-174`): three items, no duration | the message log: F3. The salon's tags and notes: kept until the salon deletes them, or until B0.24 purges the salon. **Not named:** a suspension decided by our team, or an erasure it ran on request (`user.erase`), stays in the admin log with the written reason the admin typed; no duration. BACKEND.md's T59 row says that row holds no personal data, which the free-text reason contradicts | `postgres_clients_repository.dart:361-376`; `admin_user_service.dart:77-95`; `backend/lib/src/db/postgres_salon_purge_repository.dart:402-406`; `backend/lib/src/admin/admin_user_service.dart:94-95` |

**Checked and true** (no change): no client coordinate reaches the API; no SMS or WhatsApp leaves
(`infra/gcp/service.yaml:132-133`, `backend/lib/src/dependencies.dart:1236`); the app and web paths
the pages name, « SUPPRIMER » included (`mobile/lib/screens/profile/profile_screen.dart:135,140,236`,
`web/components/account/AccountClient.tsx:650`, `web/app/mon-compte/donnees/page.tsx`); the 409
while a booking is ahead (`user_erasure_service.dart:108-116`); favourites, notification history,
device ids, reports, sessions, review photos and deposit proofs erased (`:120-127,166-167`;
`postgres_reviews_repository.dart:358`); reviews, bookings and client cards anonymised
(`postgres_reviews_repository.dart:337-345`, `postgres_appointment_repository.dart:516-519`,
`postgres_clients_repository.dart:369-376`); the deposit proof's three readers
(`backend/routes/appointments/[id]/deposit-screenshot.dart:8-11`).

**One audit sentence corrected.** The audit said Google's deletion-URL requirement asks how long kept
data stays (INFERRED there). Google's page (answer 13327111, read 2026-11-30) does not: it asks to
« clearly inform users about your data retention practices, for example, within your privacy
policy ». B2 still gives the durations on `/suppression-compte`, because that is where a client reads
what is kept.

## 3. B2-api — three server changes (one backend PR, one deploy)

Each change makes a sentence of §4 short and true. None adds an endpoint or changes a client DTO;
the contract's two small moves are in §3.4.

### 3.1 The message log (Q1)

1. **No row while sending is off.** In `MessagingService.sendTemplate`, a result whose error is
   `messaging_disabled` (`messaging_provider.dart:46`) writes nothing and returns `null`. A real
   provider's failure still writes its `failed` row: that is a message we tried to send. (Nothing else
   reads `outbound_messages`: no admin screen, export, demo reset or monitor; the status webhook
   tolerates a missing row. Checked by the review, §13.)
2. **90 days, nightly.** The maintenance tick gains `pruneOutboundMessages`: `DELETE FROM
   outbound_messages WHERE created_at < now() - interval '90 days'`. It runs **with the three prunes,
   before the demo reset and the salon purge**, which throw on purpose (`maintenance_tick.dart:36-64`),
   so a night that trips them still prunes. Its count joins the tick's answer, `null` on failure with
   one `*_prune_failed` log line, as the three before it.
3. **The rows already written:** the next migration (`0053_outbound_messages_unsent` today; `0052` is
   taken), `DELETE FROM outbound_messages WHERE status = 'failed'`. In production every such row comes
   from the `disabled` provider (INFERRED: no real provider has been configured in production since
   G1; the count below checks it). A `DELETE` does not stop an older image from running, so it is not
   rollback-unsafe in the schema's sense (`migration_reversibility_test.dart:15-20`); the rollback risk
   is the old code writing `failed` rows again (§8).
4. **A read-only count before B2-api is merged**, on the owner's yes: rows by `status`, the oldest
   `created_at` of each. Once the migration is on `main`, **any** session's backend deploy runs it (the
   first B0.24 execute night ran on another session's deploy), so the count cannot wait for B2-api's
   own deploy. If any row is `sent` or `delivered`, the rule is put to the owner again before the merge.
   The PR's description says that `main` then carries a migration that deletes rows.
5. The comments that state G1's intent change with the code: [messaging-termii.md](messaging-termii.md)
   §2 (« leaves an honest, queryable record of what was never sent »), `messaging_provider.dart:32-35`,
   `test/messaging/disabled_messaging_provider_test.dart:5-22,34` and `dependencies.dart:1218-1239`,
   each citing this spec and decision 291.

### 3.2 The profile photo (Q2)

1. **Replaced:** after a successful `PATCH /me`, if the stored avatar **after promotion** differs from
   the one before, the old url is erased with the helper erasure uses (`user_erasure_service.dart:169-183`:
   an own-prefix filter `avatar/{userId}/`, so a Google `picture` url or a planted foreign key is
   skipped). The comparison uses the promoted value, never the request's: the app re-sends the current
   url on every save, and may send the `pending/` url of a photo already promoted
   (`docs/api/openapi.yaml:505-512`, `upload_verification_service.dart:240-263`). `''` clears the photo
   and erases the old one. Best effort: a storage failure logs one line and never fails the request.
2. **Deleted account:** erasure lists `avatar/{userId}/` in the public bucket (`StorageService.listKeys`,
   `backend/lib/src/storage/storage_service.dart:122`, which B0.24 already uses) and deletes every key,
   instead of the current url alone. The trailing `/` keeps one id from matching another that starts
   with it. Still best effort, as the page says.

### 3.3 Expired sign-in codes (Q3)

The maintenance tick gains `pruneExpiredCodes`, with the other prunes (before the demo reset):
`DELETE … WHERE expires_at < now() - interval '1 day'` on `otp_codes`, `email_otp_codes` and
`provider_email_otp_codes`, one count in the answer, summed over the three (as built, §14).
- **Safe for the limits:** the resend budget treats an expired row as absent
  (`postgres_auth_repository.dart:72-79`), the refund only touches an unexpired row (`:53-63`), the
  Pro twin does the same, and the e-mail send budget never reads the code tables (checked by the
  review, §13).
- **Why a day of grace:** the first code typed after it expires still answers « code expiré » rather
  than « no code » (`:217`; that answer deletes the row itself).
- So a code row lasts at most about two days (a day of grace, then the next night), and the sentence
  in §4 says « au plus tard deux jours ».

### 3.4 What else moves with B2-api

**The contract moves**, slightly:
- `docs/api/openapi.yaml:214` pins the maintenance answer's `required` keys: they gain
  `outboundMessagesPruned` and the code counts, and `web/lib/api/schema.ts` is regenerated;
- the `/me` `delete:` description (`openapi.yaml:574`), « the contract three surfaces paraphrase »,
  says the message log keeps a message 90 days and writes nothing while sending is off.

**The docs that state the old behaviour:** [account-deletion-erasure.md](account-deletion-erasure.md)
`:41,323` (the log retained, no limit); BACKEND.md's T59 row (« wants a retention TTL », and the
`user.erase` row said to hold no personal data, while its reason is free text).

### 3.5 Tests (each watched red on the committed code by its mutation)

| Test | Mutation that turns it red |
|---|---|
| `disabled` provider: `sendTemplate` writes no row and returns `null` | append on `messaging_disabled` again |
| a real provider's failure still writes one `failed` row | skip every failed append |
| the prune deletes a row of 91 days and keeps one of 89 | `90` → `9000`; drop the `WHERE` (keeps nothing) |
| the tick's answer carries `outboundMessagesPruned` and the code counts, `null` on failure | drop a key |
| the new prunes have run when the demo reset throws | move them after the demo reset |
| the migration on Postgres: `failed` rows gone, `sent` kept | `status = 'failed'` → `true` |
| `PATCH /me` with a new photo deletes the old key; a Google url is never deleted; a foreign key is never deleted | skip the delete; drop the prefix filter |
| `PATCH /me` re-sending the **current** url, or the `pending/` url of the photo already promoted, deletes nothing; `''` deletes the old one. These run with a storage whose `publicBaseUrl` is set (the fake's is `null`, `storage_service.dart:229`, so route tests never promote by default) | compare the request's url instead of the promoted one |
| a storage failure on that delete still answers 200 | rethrow |
| erasure deletes every key under `avatar/{id}/`, and none of another user's whose id starts with the same characters. The fake's `copyObject` never adds to `listable`, so the test seeds the old keys itself, or the « current url only » mutation stays green; erasure deletes through the HTTP client, so the test counts there, not on `deleteObject` | erase the current url only; widen the prefix to `avatar/`; drop the trailing `/` |
| codes: a row expired 25 h ago goes, one expired 23 h ago stays, an unexpired one stays, on all three tables | `1 day` → `0`; drop one table |

§3.3's safety (a resend after the prune starts a fresh budget, as for an expired row) is read in the
code, not tested: the resend path already treats an expired row as absent, so a test of it would pass
with or without the prune and prove nothing about B2.

`dart analyze --fatal-infos --fatal-warnings` = 0, format clean, the full suite with Postgres. The threat
model (BACKEND.md §7) gains nothing: no endpoint, no trust boundary.

## 4. B2w — the sentences, before → after

JSX as the pages write it: `’`, `&nbsp;` before `; : ? !` and inside « », `{' '}` before a `<strong>` or
`<A>` that starts a line, the shared `P`/`Li` (the glued-word scan and the bodyLarge check,
`web/tests/legal.test.tsx:80,299-342`). Every sentence below assumes the recommended answers (§11); a
different answer changes the sentence named with it.

### 4.1 `/politique-confidentialite`

**P1. « Journaux de requêtes »** — a sentence after « … est celle de Cloudflare, pas la vôtre. » (`:93`) (F6)
> Après : « Quand vous faites une recherche, ou qu’un salon cherche dans sa liste de clients, l’adresse demandée contient le texte saisi, qui peut être un nom ou un numéro de téléphone. »

*Changed by decision 296 (2026-12-01, B2w's review):* « Quand vous faites une recherche, qu’un salon cherche dans sa liste de clients ou que notre équipe cherche un compte, l’adresse demandée contient le texte saisi, qui peut être un nom, un numéro de téléphone ou une adresse e-mail. » Our admin console's `GET /admin/users?q=` matches a name, a phone or an e-mail (`postgres_auth_repository.dart:695-696`).

**P2. « Votre identité »** (`:118-121`, replaced whole) (F1, F2; Q2)
> Avant : « Votre identité — nom, téléphone, adresse e-mail, et la photo de profil transmise par Google si vous vous connectez ainsi. Elles servent à créer et sécuriser votre compte. »
>
> Après : « **Votre identité** — nom, téléphone et adresse e-mail. Un compte client peut aussi avoir une photo de profil&nbsp;: celle que vous ajoutez dans l’application ou, si vous vous connectez avec Google, celle de votre compte Google, dont nous gardons seulement le lien. Une photo que vous ajoutez est enregistrée à une adresse web publique mais difficile à deviner&nbsp;; aucun salon ni aucun autre client ne la voit. Si vous la changez, nous effaçons l’ancienne, au mieux&nbsp;: si notre stockage est indisponible à cet instant, elle peut subsister jusqu’à la suppression de votre compte. Ces informations servent à créer et sécuriser votre compte. »

A Pro has no profile photo (F1), hence « Un compte client »; « aucun salon ni aucun autre client » leaves our admin console out of the denial, since it shows the photo.

*Under Q2 (b):* « … ne la voit. Une photo que vous remplacez n’est pas effacée&nbsp;: elle reste à son adresse, même après la suppression de votre compte. »

**P3. « Votre connexion »** (`:124-126`) (F4, F9; Q3)
> Avant : « … conservés sous forme d’empreinte irréversible, jamais en clair, et valables cinq minutes. »
>
> Après : « … conservés sous forme d’empreinte irréversible, jamais en clair, et valables cinq minutes. Chaque code est ensuite effacé au plus tard deux jours après, avec l’adresse e-mail ou le numéro auquel il a été envoyé. Si vous vous connectez avec Apple, nous gardons aussi le jeton qu’Apple nous remet, pour lui demander de révoquer votre autorisation quand vous supprimez votre compte. »
*Changed by decision 296:* « … nous pouvons aussi garder le jeton qu’Apple nous remet, … » — a token is kept only when Apple's exchange gives one (`apple_tokens.dart`), and only since B0.12; D1 already says « si nous en avons gardé le jeton ».

**P4. « Vos avis »** (`:141-142`) (F8) — « publiés » rather than « sur la page du salon »: the page does not show the service, the public data does
> Après : « **Vos avis** — votre nom d’affichage, votre note, votre texte et vos photos, publiés avec leur date, la prestation, la personne qui s’est occupée de vous et la mention «&nbsp;Réservation vérifiée&nbsp;». Si vous signalez un avis, nous gardons votre signalement, avec le motif que vous indiquez, pour l’examiner. »

**P5. « Vos notifications »** (`:150-155`) (F7)
> Après : « **Vos notifications** — l’identifiant technique de votre appareil, vos préférences, et l’historique des notifications sur vos rendez-vous, que vous retrouvez dans MyWeli. Si vous êtes professionnel et autorisez les notifications dans votre navigateur, il reçoit un identifiant de notification (Firebase Cloud Messaging), supprimé quand vous les coupez ou vous déconnectez. »

**P6. « Nos messages »** (`:157-159`) (F3; Q1)
> Avant : « Nos messages — le numéro destinataire et le contenu des SMS et messages WhatsApp transactionnels que nous envoyons, comme preuve d’envoi et pour le support. »
>
> Après : « **Nos messages** — aucun SMS ni message WhatsApp n’est envoyé aujourd’hui (voir plus bas), et nous n’enregistrons rien tant que l’envoi est désactivé. Quand il sera activé, nous garderons, pour chaque message transactionnel que nous tentons d’envoyer, le numéro destinataire et son contenu, pendant 90&nbsp;jours, comme preuve d’envoi et pour le support. »

*Under Q1 (c):* « **Nos messages** — aucun SMS ni message WhatsApp n’est envoyé aujourd’hui (voir plus bas). Nous gardons pourtant, pour chaque message qui aurait été envoyé, le numéro destinataire et son contenu, pour savoir ce qui n’a pas pu partir. Aucune durée de conservation n’est fixée à ce jour. »

**P7. « Votre position »** (`:183-184`) (F5) — « d’un client » stays: the same paragraph says a Pro sends the salon's position (`web/components/pro/LocationPicker.tsx:34`)
> Avant : « Elle ne quitte jamais votre appareil&nbsp;: aucune coordonnée de client ne nous est transmise ni conservée. »
>
> Après : « Les coordonnées d’un client ne nous sont jamais transmises, et nous n’en conservons aucune. Pour dessiner la carte autour de vous, votre appareil demande à CARTO les images de ce quartier&nbsp;: CARTO voit donc la zone affichée, avec votre adresse IP. »

*Since 2026-12-04 (decision 300), two more sentences between these: the commune « Près de moi » finds, in the logged
address of the searches ([consumer-store-packet.md](consumer-store-packet.md) §7).*

[mobile-store-submission.md](mobile-store-submission.md):100 quotes the old sentence; it gets the new
one in the same PR (its « Precise location: No » stays: Apple counts as collected only data kept
beyond serving the request, INFERRED from Apple's definition, which B3 re-reads).

### 4.2 `/suppression-compte`

**D1. « Ce qui est supprimé »** (`:108-130`) (F2, F9) — two items, and the caveat counts three kinds of file
- after « votre profil et vos identifiants de connexion » :
  > « votre autorisation «&nbsp;Continuer avec Apple&nbsp;», si vous l’utilisiez&nbsp;: si nous en avons gardé le jeton, nous demandons à Apple de la révoquer&nbsp;; »
- before « les photos que vous aviez jointes à vos avis » :
  > « votre photo de profil, et celles que vous aviez ajoutées avant elle&nbsp;; »
- the caveat (`:125-128`): « Ces deux effacements de fichiers sont effectués **au mieux** » → « Ces trois effacements de fichiers sont effectués **au mieux** », the rest unchanged.

« nous demandons à Apple de la révoquer » says what the server does, not that MyWeli leaves the Apple ID
list: that outcome is proven for MyWeli Pro and the website (B0.12), not yet for `com.myweli.app` (audit §9).

**D2. « Ce qui est anonymisé »** — a closing `<P>` after the list (`:153`) (B0.24, §5)
> « Ces traces restent tant que le salon existe&nbsp;: si un salon est supprimé, vos rendez-vous, vos avis et votre fiche chez lui le sont avec lui. »

No number of days: a salon goes 90 days after its owner's deletion **or** once an open dispute on one of
its bookings is closed (B0.24's session, 2026-11-30). « votre fiche » is added to B0.24's sentence
because its purge deletes the client cards too (`backend/lib/src/db/postgres_salon_purge_repository.dart:402-406`). B0.24 is told of the addition.

**D3. « Ce qui est conservé », the message log** (`:157-162`) (F3; Q1)
> Après : « **Le journal d’envoi** de nos SMS et messages WhatsApp transactionnels. Tant que l’envoi est désactivé, comme aujourd’hui, rien n’y est inscrit. Une fois activé, chaque message que nous tentons d’envoyer y restera 90&nbsp;jours, même après la suppression de votre compte&nbsp;: le journal est indexé par numéro de téléphone et non par compte, et les numéros étant réattribués, l’effacer par compte reviendrait à effacer l’historique de quelqu’un d’autre. »

The sentence states the behaviour, not a moment: during the switch the old revision may still write a row, and a rollback writes them again (§8). B2w merges only after §8 step 4's read finds the migration ran and no row was written after the new revision took the traffic.

**D4. « Ce qui est conservé », the salon's notes** (`:169-173`) (F10)
> Après : « … et restent attachées à une fiche désormais anonyme, sans votre nom ni votre téléphone, jusqu’à ce que le salon les efface ou que le salon lui-même soit supprimé. »

**D5. « Ce qui est conservé », a fourth item** (F10; Q5)
> « **Si notre équipe a suspendu votre compte, ou l’a supprimé à votre demande**, la trace de cette décision et le motif écrit qu’elle a pu y joindre, dans notre journal interne. Aucune durée de conservation n’est fixée à ce jour. »
*Changed by decision 296:* « **Si notre équipe a suspendu ou supprimé votre compte, ou masqué l’un de vos avis**, la trace de cette décision … » — an admin erase needs no request (`admin_user_service.dart` `erase`), and `review.hide` keeps its reason in the same log (`moderation_service.dart`).

The FAQ, the callouts and the professional paragraph do not change. The FAQ's « sans vous identifier »
(`:50`) stays: the booking keeps an account id whose account no longer exists (INFERRED harmless; B3
re-reads it for the labels).

### 4.3 The five pages' constraints (decision 73)

The new words carry no `/pro` link and none of `Espace pro`, `Inscrire mon salon`, `MyWeli Pro pour les
salons`, `Connexion Espace`, `/abonnement|facturation|\boffres?\b|\btarifs?\b|FCFA/i`
(`web/tests/store-linked-pages.test.tsx:213-245`; the raw HTML in
`web/tests/e2e/store-linked-pages.spec.ts:51-90`). « professionnel » (P5) is already on the page. No
`immatricul|RCCM` text is added (`web/tests/registration-claim.test.ts`).

## 5. The split with B0.24 (agreed 2026-11-30)

The B0.24 session ([deleted-owner-salon-purge.md](deleted-owner-salon-purge.md) §10 step 6) owns the
policy's « Conservation » section, `/pro/suppression-compte` (its own date) and play-store-forms §4. B2
touches none of them, and B0.24 touches nothing in §4 above. Neither PR exists yet; whichever merges
second merges `main` in and bumps `LEGAL_UPDATED_AT` again. « Conservation »'s mention of the message log
(`:322-323`, « survivent volontairement à sa suppression ») stays true under Q1 (a): a sent message
outlives the account.

Two points went to B0.24's session on 2026-11-30:
- its planned « Conservation » sentence (`deleted-owner-salon-purge.md:1105-1106`) said « vos rendez-vous
  et vos avis »; D2 adds « votre fiche », because the purge deletes the client cards too. **Settled:** its
  policy PR, #936 (opened 2026-11-30), says « vos rendez-vous, vos avis et votre fiche chez lui », as D2;
- « Conservation » ends its list of three with « La page ci-dessus les énumère »; after D5 that page
  lists four kept items. Left to B0.24 (« énumère » stays true of a longer list).

B0.24's three PRs are #935 (`/pro/suppression-compte`), #936 (« Conservation », the shared date set to
2026-11-30) and #937 (play-store-forms §4). #936 and B2w both edit `web/tests/legal.test.tsx`, #936 in
the B0.23 block only; B2w merges `main` in after it and sets the date again (§6).

## 6. `LEGAL_UPDATED_AT`

B2w is substantive, so the shared date moves to its merge day, with its « Bumped » note in
`web/lib/legal.ts`, and the manifest's `legalUpdatedAtWhenPending` with it, in the **last commit before
the merge** (B0.23's rule, [web-privacy-pro-deletion.md](web-privacy-pro-deletion.md) §4). The four
`LegalPage`s show the new date; `/support` and the footer do not change.

## 7. B2w's tests (each watched red on the committed code)

| Test (`web/tests/legal.test.tsx`, new describe « B2 ») | Mutation that turns it red |
|---|---|
| the logs: « ou qu’un salon cherche dans sa liste de clients », « qui peut être un nom ou un numéro de téléphone » | drop P1 |
| « Votre identité »: « Un compte client peut aussi avoir une photo de profil », « dont nous gardons seulement le lien », « aucun salon ni aucun autre client ne la voit », « nous effaçons l’ancienne »; not `/transmise par Google si vous vous connectez ainsi/` | restore the old sentence |
| « Votre connexion »: « au plus tard deux jours après », « le jeton qu’Apple nous remet » | drop the Apple sentence |
| « Vos avis »: « publiés avec leur date, la prestation », « Réservation vérifiée », « votre signalement » | drop the second sentence |
| « Vos notifications »: « Si vous êtes professionnel et autorisez », « l’historique des notifications » | restore « Si vous autorisez » |
| « Nos messages »: « nous n’enregistrons rien tant que l’envoi est désactivé », « que nous tentons d’envoyer », « 90 jours »; not `/que nous envoyons, comme preuve/` | restore the old sentence |
| « Votre position »: « Les coordonnées d’un client ne nous sont jamais transmises », « CARTO voit donc la zone affichée »; not `/ne quitte jamais votre appareil/` | restore the old sentence |
| `/suppression-compte` « Ce qui est supprimé »: « votre photo de profil, et celles que vous aviez ajoutées avant elle », « Continuer avec Apple », « si nous en avons gardé le jeton », « Ces trois effacements » | « trois » → « deux » |
| « Ce qui est anonymisé »: « si un salon est supprimé, vos rendez-vous, vos avis et votre fiche » | drop the closing `<P>` |
| « Ce qui est conservé »: « rien n’y est inscrit », « 90 jours », « jusqu’à ce que le salon les efface », « ou l’a supprimé à votre demande » | drop D5 |
| a floor: `LEGAL_UPDATED_AT.iso >= '<B2w's date>'` | revert the bump |

Unchanged and re-run on the new text: the glued-word scan, the bodyLarge check, the « does not deny what
we ship » list (`:106-224`), B0.4 and B0.23's pins, the deleted-owner pin on both pages (`:344-368`), the
store-linked bans, the registration scan, `registration-claim.test.ts:492-499`, the e2e `legal` and
`store-linked-pages` specs, axe. `next build`, typecheck and lint clean.

## 8. Rollout — each step on the owner's word

1. This spec merged (docs only).
2. **B2-api** built and reviewed by an independent reader told to refute it. **Merged 2026-11-30 (#939,
   `27d37ecf`), after step 3.**
3. **A read-only production count, before the merge** (§3.1 step 4): `outbound_messages` by status and
   the oldest `created_at` of each; the code tables' rows expired more than a day (counts only, never a
   value). Once B2-api is on `main`, any session's deploy runs its migration, so this read cannot wait.
   **Read 2026-11-30 15:08 UTC (§14.2).**
4. **The merge**, its description saying that `main` now carries a migration that deletes rows; then
   **the deploy** (it waits on `backend-production`'s review). After the deploy, and again after the next
   03:30 UTC tick, the same counts: `outbound_messages` = 0 rows created after the new revision took the
   traffic (a row the old revision wrote during the switch is counted and named, INFERRED possible), no
   code row expired more than a day. These are database counts: the tick's answer is not kept anywhere
   (Cloud Scheduler keeps only the status, [deleted-owner-salon-purge.md](deleted-owner-salon-purge.md)
   §6.9), and only a failed prune logs a line.
   **Rollback:** going back to the previous revision brings back its `failed` rows, and the migration
   does not run again. After any rollback, one more count, and the owner decides what to do with the rows.
   **Done: merged and deployed 2026-11-30, read after the deploy and after the 2026-12-01 tick (§14.3).**
5. **B2w** built, reviewed, merged **outside any Apple review** (the five store-linked pages are frozen
   during one, [web-privacy-pro-deletion.md](web-privacy-pro-deletion.md) §7 item 5) **and any Google
   review** of an app whose listing links them (decision 140's rule for B0.24's pages); UNVERIFIED today,
   checked in App Store Connect and the Play Console at that moment, and after or alongside B0.24's
   policy PR per §5. It should also land **before the client app's first submission** (Track C step 4):
   a review that starts first freezes the pages with P7's and the message log's old sentences. The merge
   deploys `myweli.com`. **Merged 2026-12-01 13:06 UTC (#943, `82c5cc74`), on the owner's « Merge,
   none in review ».**
6. **The live read:** both pages fetched raw carry the new sentences and the new date, no `/pro`
   href, no salon words; the production monitor's next run green. **Done 2026-12-01 (§15.1).**

## 9. Not verified — and how each would be checked

| Item | How |
|---|---|
| ~~No real provider ever sent from production (§3.1 step 3)~~ **OBSERVED 2026-11-30 (§14.2):** 40 rows, all `failed`, none `sent` | §8 step 3's count by status |
| ~~Whether the old revision writes a row during the switch (§8 step 4)~~ **OBSERVED 2026-11-30 (§14.3):** 0 rows, none since the new revision started | the count after the deploy, by `created_at` against the revision's start |
| **Residual: a prune that fails every night is seen by nobody** (B2-api's review). A failure is `null` in the tick's answer, which is not kept, and one `*_prune_failed` log line no alert watches, so « 90 jours » or « deux jours » could break silently. The three existing prunes share this posture | a log-based alert on `*_prune_failed` (as `84-demo-reset-alert.sh`), filed as a follow-up (§10) |
| Uploads under `pending/avatar/{id}/` are not swept at the account's deletion | public until the `pending/` lifecycle rule deletes them, about a day (T61); accepted |
| Google Cloud's request logs are kept 30 days | already in the policy; B0.28's manifest pattern |
| CARTO sees the tile area (P7) | INFERRED from tile addressing (`z/x/y`); a request log in the browser's network panel |
| `com.myweli.app`'s Apple revocation works | the first consumer build's device pass (audit §7 Track C) |
| No Apple or Google review is pending at B2w's merge | App Store Connect and the Play Console, read at that moment |

## 10. Follow-ups (not B2)

- **Public review ids.** The public review list returns each review's `userId` and `appointmentId`
  (`postgres_reviews_repository.dart:155-159`). No client reads them (grep), but the app's `Review`
  model requires `userId` (`mobile/lib/models/review.dart:28`), so dropping it needs the app to accept
  its absence first, then a server change. The review photo urls carry the same id
  (`review/{userId}/…`), so it only half unlinks. Worth its own small spec.
- **Vercel's request logs.** The policy describes the API's logs, not the website's own (`/recherche?q=`
  reaches Vercel). Their retention is in Vercel's console, which this repository cannot read
  (UNVERIFIED). One read by the owner, then a sentence if needed.
- **People with no account.** A salon can create a client card with no account (`salon_clients` with no
  `user_id`) and enter a booking with a phone number (`clientPhone`). That person has no deletion path on
  either page, nor in the code; only the salon can delete the card. Worth its own question: a sentence
  on `/suppression-compte` pointing them to « Aide & Support », and the procedure behind it.
- **An alert on a failed prune** (§9's residual): one log-based alert on `*_prune_failed`, which would
  cover the five prunes, not only B2's two.
- **For B3**, from this spec: the client's own photo (Photos, F1), the search text (Search History,
  F6), the notification history (F7), and, under Q1 (a), no message data while sending is off.

## 11. Open questions for the owner

Each has a recommendation; « Approve as recommended » answers all five.

**Answered 2026-11-30: « Approve as recommended », all five** (BACKLOG §2): Q1 → decision 291, Q2 → 292,
Q3 → 293, Q4 → 294, Q5 → 295. The « Under Q1 (c) » and « Under Q2 (b) » sentences in §4 are the options
not taken.

| # | Question | Options | Recommended |
|---|---|---|---|
| **Q1** (291) | The message log (F3): today it records, for every booking event, the client's number and the full text of a message that is never sent, and keeps it forever | (a) no row while sending is off; once on, 90 days; the rows written so far deleted (after a read-only count, before the merge) · (b) as (a) but keep the rows written so far until they are 90 days old · (c) keep today's behaviour and say it on the pages | **(a)**. A message that was never sent proves nothing and helps no client; G1's « what was missed » can be answered from the bookings themselves the day sending starts |
| **Q2** (292) | A replaced profile photo (F2) | (a) erase it when replaced, and every photo of the account at its deletion · (b) say on the pages that it stays | **(a)**. The client app is not released yet, so few or no clients are affected today (UNVERIFIED) |
| **Q3** (293) | Expired sign-in codes (F4), whose rows keep the address or number forever | (a) deleted nightly a day after they expire, for clients and Pros · (b) say on the pages that they stay | **(a)** |
| **Q4** (294) | The order | (a) B2-api deployed and read back, then B2w describes it · (b) B2w now, describing today's code, then again after B2-api | **(a)**: one text change, and no page describing a log the server is about to empty |
| **Q5** (295) | A client suspended by our team, then deleted (F10): the decision and its written reason stay in the admin log | (a) say it on `/suppression-compte`, no duration (D5) · (b) erase the written reason 90 days after the deletion, as decision 158 does for a deleted Pro's salons (a backend change, needs a stamp the deletion does not leave today) | **(a)** for B2; (b) can follow if suspensions happen |

## 12. Definition of done

- [x] Questions answered and recorded (BACKLOG §2, decisions 291–295); this spec → Approved (2026-11-30).
- [x] B2-api: §3.5's tests green and each watched red; analyze 0; format clean; the full suite with
      Postgres; §3.4's contract and docs; messaging-termii.md §2 and the comments of §3.1 step 5; reviewed;
      merged on the owner's word **after** §8 step 3's count (#939, `27d37ecf`, 2026-11-30).
- [x] §8 steps 3–4: the count before the merge, the deploy, the counts after it and after the next
      tick: no `outbound_messages` row created after the new revision took the traffic (§14.2, §14.3).
- [x] B2w: §7's tests green and each watched red; the five pages' bans; typecheck, lint, `next build`;
      e2e `legal` and `store-linked-pages`; axe; the date in the last commit; reviewed; merged on the
      owner's word, outside the review windows (§15; #943, `82c5cc74`, 2026-12-01).
- [x] The live read (§8 step 6, §15.1); a records PR (B2w's records); the audit's B2 row and gap 5's
      policy half closed.
- [x] Feature branches and PRs; CI green; no attribution line.

## 13. Independent review (2026-11-30)

One reader, told to refute the draft, checked every claim in the code at `7bc784af`: **1 blocker, 12
should-fix, 5 nits**, all taken in.
- **The blocker:** the draft merged B2-api before counting the rows its migration deletes, while any
  session's deploy would ship that migration (§8 steps 3–4 now count first).
- **Wrong sentences:**
  - P2 was false for Pros, who have no photo, and denied that anyone else sees the photo, while the
    admin console does;
  - P7 dropped « d’un client » and contradicted its own paragraph;
  - P4 named the service « on the salon page », which does not show it;
  - P6 and D3 stated a moment (« vide », « aucune trace ») instead of a behaviour.
- **Missing:** a salon's client-list search in the logs (P1); `user.erase`'s free-text reason (D5);
  the Apple token, kept since B0.12 and never named (P3, D1, « Continuer avec Apple »).
- **The design:**
  - no summary log line exists for the tick (§8 reads the database instead);
  - the contract moves (§3.4);
  - the new prunes run before the demo reset, which can throw;
  - `PATCH /me` must compare the promoted url, with the tests and fakes that make it observable (§3.5).
- **Checked and correct:** nothing else reads `outbound_messages`; no limit depends on an expired code
  row; no new word breaks decision 73's bans; no existing test pins a replaced sentence; no §4
  sentence lands in « Conservation ».

## 14. As built — B2-api (2026-11-30)

Branch `feat/b2-api-privacy-retention`, from `main` `605962a5`, on the owner's « Yes, build B2-api ». Merged
after §8 step 3's count, then deployed and read back (§14.3).

**What differs from §3, each on purpose:**
- `expiredCodesPruned` is one count summed over the three tables, not three keys: one failure makes it
  `null`, and the per-table split never changes what anyone does next.
- `_eraseObjects` now dedupes its keys and answers how many deletes failed (a throw, a non-2xx, or a
  timeout). Erasure still tolerates them; only the replaced-photo path logs one line.
- **Every storage call of an erasure is bounded to 5 s** (`kStorageEraseTimeout`), because `PATCH /me`
  awaits the replaced photo's erase before it answers (the review, below).
- **`updateUser` writes the photo only when a save names one** (`avatar_url = COALESCE(@a, avatar_url)`).
  It used to write back the value it had read, so a name save racing a photo change could store the
  replaced url, now an erased object. The race cannot be scheduled by a test; the statement is pinned
  (`b2_avatar_write_test.dart`), and a Postgres test pins the write's three cases.

**Tested:**
- `dart analyze --fatal-infos --fatal-warnings` = 0, format clean.
- The full suite with Postgres 16, on a throwaway database: 3438 passed, 3 skipped (the real-R2
  tests); re-run on the review's fixes (`b131fe18`): **3442 passed**, the same 3 skipped.
- The website's typecheck passes on the regenerated types.
- The Postgres file runs on a database of its own, created and dropped by the file.

**Mutations,** each applied to the committed code, its test run, the file restored on a clean tree:
- **18 of the first 19 went red.** The 19th, M8, passed the request's `avatarUrl` instead of the
  stored value. It is equivalent: the route reassigns `avatarUrl` to the promoted url before the
  write, and the write stores it as given.
- **The real risk, mutated instead, went red:** comparing the url **as the request sent it**,
  captured before promotion, failed « re-sending … the pending url … erases nothing ».
- The prefix mutations (widened to `avatar/`, the trailing `/` dropped) changed **both** places that
  check the prefix, the listing and the erase filter. Either one alone is caught by the other: that is
  defence in depth, and it is why neither was mutated alone.
- **After the review:** the timeout (dropped) and the `COALESCE` (reverted) each went red too (§14.1).

### 14.1 Independent review of B2-api

One reader, told to refute the change, checked the code: **no blocker, 4 should-fix, 7 nits**. The
should-fix items were all fixed, and so were the nits that are code; the other nits are noted.
- **The Postgres test would flake in CI.** It wrote `otp_codes` rows while `postgres_repositories_test`
  TRUNCATEs that table before each test, on the same database, in parallel. It now has a database of
  its own.
- **A hung storage call would hold `PATCH /me` open:** the 5 s bound, with a test of a delete that never
  answers.
- **The photo-write race:** the `COALESCE`, above.
- **A prune that fails every night alerts nobody:** declared as a residual (§9), with an alert filed
  as a follow-up (§10).
- **The nits:**
  - `PATCH /me`'s `avatarUrl` contract now says a replaced photo's file is deleted;
  - T59 says the prefix listing and the replace-time erase;
  - the 0053 comment no longer claims a status can tell a real failure from a refusal;
  - the retention constant's comment says the pages *will* say « 90 jours »;
  - the grace comment says the *first* late code;
  - the test phone keys lost a no-op modulo;
  - two long comment lines reflowed;
  - a save refused for its e-mail (409) or its url (400) is now pinned to erase nothing.
  - Noted, not changed: the `pending/avatar/` uploads (§9); a batched prune that fails partway reports
    `null` though some rows went (the idempotency prune's posture).
- **Checked and correct:**
  - only the switched-off provider answers `messaging_disabled`, Termii and Twilio never do;
  - nothing reads the message rows;
  - no code limit depends on an expired row;
  - the `ctid` batching matches the idempotency store's;
  - 0053 runs under the boot timeouts, and no open branch uses its id;
  - R2's listing pages and returns full keys;
  - `PATCH /me` reads the old photo only when the save names one, after the e-mail gate.

### 14.2 The read-only count before the merge (§8 step 3, 2026-11-30 15:08 UTC)

On the owner's « Yes, run the count », with B2-api at `69580a2a` (unmerged).
- **How:**
  - the Cloud SQL Auth Proxy 2.26.0 on the owner's gcloud login, stopped afterwards;
  - the connection string read from Secret Manager (`DATABASE_URL`, version 1, the one `service.yaml`
    pins) into memory, never printed;
  - a session with `default_transaction_read_only=on`, the reads inside `BEGIN READ ONLY … ROLLBACK`;
  - counts and dates only, never a number, an address or a message.
- **The control:** a `CREATE TEMP TABLE` in the same session was refused (« cannot execute CREATE
  TABLE in a read-only transaction »). The same statement went through on the local throwaway database
  without the setting, and was refused there with it.
- **What was read:**
  - **`outbound_messages`: 40 rows, all `failed`**, the oldest 2026-09-04 11:00 UTC, the newest
    2026-11-25 14:00 UTC.
    - **No `sent` row:** no real provider ever sent from production (§9's first row, now OBSERVED).
    - Migration `0053` deletes all 40. The 90-day prune alone would have found none: the oldest was 87
      days old.
  - **The sign-in codes:**
    - `otp_codes`: 0;
    - `email_otp_codes`: **45, all expired more than a day ago**;
    - `provider_email_otp_codes`: **16, all expired more than a day ago**.

    The first 03:30 UTC tick after the deploy deletes the 61.
  - **The last migration applied:** `0052_appointment_revenue_facts` (2026-11-26), so `0053` is the
    next one a deploy runs.
- **What the after-deploy read expects (§8 step 4):**
  - `schema_migrations` carries `0053_outbound_messages_unsent`;
  - `outbound_messages` holds 0 rows, unless the old revision wrote one during the switch (counted
    and named);
  - after the next 03:30 UTC tick, no code row expired more than a day.

### 14.3 Merged, deployed and read back (§8 step 4, 2026-11-30 → 2026-12-01)

- **The merge:** #939, squashed as `27d37ecf` at 2026-11-30 15:33:57 UTC, on the owner's « Yes, merge
  #939 ».
  - Its tree is the tested head's (`305ef9be`, tree `b392ef53`), with no attribution line.
  - `main`'s CI passed on it. The push run built image `27d37ec` and deployed nothing (staging is
    absent).
- **The deploy:** run 46474894862, on the owner's « Deploy it now », with `image_tag=27d37ec`. It was
  dispatched from `main` `3a1d67ab`; only docs (#941) differ from `27d37ecf`.
  - It waited on `backend-production`'s review, approved through the API about 17:38 UTC on the owner's
    « Yes, approve it ». The run succeeded, and its log reads `IMAGE_TAG: 27d37ec`.
  - The digests agree: the run checked the image index (`d9878fd…`), and the revision shows its amd64
    manifest (`141bb4e…`). The run's log maps the one to the other.
  - The revision went from `myweli-api-00067-ffv` to **`myweli-api-00068-h28`**, created 17:36:58 UTC,
    with 100 % of the traffic. **Rollback:** `00067-ffv` (image `3f71719`); see §8 step 4 for what a
    rollback brings back.
  - `/health` answered 200 with `env=prod`. The boot was clean, with no ERROR line in its first minutes
    (the later ones are below).
  - Sentry was not read from here: UNVERIFIED.
- **After the deploy** (17:39:56 UTC), read-only as in §14.2, with the control write refused:
  - `0053_outbound_messages_unsent` applied at 17:37:09 UTC;
  - `outbound_messages`: **0 rows**, none since the new revision started (§9's second row, now
    OBSERVED);
  - the codes unchanged, as expected before a tick: `otp_codes` 0, `email_otp_codes` 45 and
    `provider_email_otp_codes` 16, each of them expired more than a day.
- **After the first tick** (2026-12-01 03:30 UTC), read 11:10–11:12 UTC on the owner's « Yes, after
  03:30 »:
  - **The tick:** Cloud Scheduler's `myweli-maintenance` last attempted at 03:30:01 UTC, status OK. The
    request answered 200 in 2.3 s on `myweli-api-00068-h28`.
  - **The logs:** no `prune_failed` line, and no 5xx answer on the revision since the deploy.
    - Four ERROR lines at 07:01 UTC are the Cloud SQL connector's « connection reset by peer ». No
      request failed (13 × 200 from 07:00 to 07:05).
    - The same line appears on earlier revisions (00052 to 00063, 2026-11-20 → 11-27), so B2-api did
      not bring it.
  - **The count** (11:11:46 UTC, read-only, the control write refused):
    - last migration still `0053`;
    - `outbound_messages` 0 rows;
    - `otp_codes`, `email_otp_codes` and `provider_email_otp_codes` **0 rows each**. The 61 rows that
      had expired more than a day are gone.
  - **What is INFERRED:** that the tick deleted the 61. Its answer (`expiredCodesPruned`) is neither
    kept nor logged (§8 step 4), so the read shows 61 → 0, not the tick's own count. Nothing else
    deletes an expired code.
- **What is not changed:** a nightly prune failure is still seen by nobody (§9's residual row, §10).
  B2w is next, on the owner's word, outside any Apple or Google review (§8 step 5).

## 15. As built — B2w (2026-12-01)

Branch `feat/b2w-privacy-text`, from `main` `60048331`, on the owner's « Yes, build B2w ». Merged and read
back on `myweli.com` (§15.1).

**What ships:**
- the policy's P1–P7 and `/suppression-compte`'s D1–D5 as §4 says, with decision 296's three changes
  (P1, P3, D5);
- `LEGAL_UPDATED_AT` and the manifest's `legalUpdatedAtWhenPending` at 2026-12-01, « 1er décembre
  2026 », in the last commit (§6), with its « Bumped » note;
- notes in [mobile-store-submission.md](mobile-store-submission.md) (the quoted location sentence) and
  [consumer-location.md](consumer-location.md) (« never leaves the phone » holds for MyWeli only).

**The tests** (`web/tests/legal.test.tsx`, describe « B2 »):
- each sentence is pinned **whole**, as approved. The review showed that a fragment stays green with a
  dropped or negated middle, so a wording change now turns the test red on purpose.
- « 90 jours » is read from `kOutboundMessageRetention`.
- « au plus tard deux jours » is tied to three things:
  - `kExpiredCodeGrace` (1 day);
  - the daily `30 3 * * *` job in `infra/gcp/99-scheduler-jobs.sh`;
  - every code table the migrations leave standing being in `kSignInCodeTables`.
- « aucun salon ni aucun autre client ne la voit » is pinned two ways:
  - to the eight backend files that touch the photo;
  - to the contract's readers of `User` (`/me`, `/me/email/otp/verify`, `/admin/users`, `AuthSession`).

  **Blind spot:** a salon-facing route that returns one of those files' whole user DTO adds no file.
- the date's label must be its iso in French, and the date has a floor at 2026-12-01.

**Watched red:** 41 mutations, each turning its own test red, on committed code with a clean tree
after each:
- each of P1–P7 and D1–D5 dropped, restored or negated (among them P1 negated, « au mieux » dropped,
  « la personne qui s’est occupée de vous » dropped, « avec votre adresse IP » dropped, a space
  before D5's comma, D4's end dropped, the profile-photo item dropped);
- « aujourd’hui » moved above « Nos messages »;
- a ninth backend file reading `avatar_url`;
- `User` returned under a Pro path;
- the grace at 2 days;
- a code table left out of the prune;
- a weekly tick;
- a new code table;
- the retention at 30;
- `iso` moved without its label;
- the date reverted;
- decision 296's three sentences put back as first approved, and P1's e-mail dropped. Each ran
  beside an unmutated control that stayed green: a first run had used an unbalanced `-t` pattern,
  so vitest exited with an error and printed no test line, and those « reds » were discarded.

**Checks** (on the final text):
- typecheck 0 and lint clean;
- the full web unit suite, 3717 passed and 1 skipped;
- `next build`, inside the e2e run;
- e2e `legal` and `store-linked-pages`, 45 of 45;
- axe on every public route.

**Independent review** (told to refute it): no blocker, 5 should-fix, and nits.
- **Taken:**
  - the whole-sentence pins;
  - the label test;
  - the photo-reader and contract pins;
  - the prune's schedule and tables;
  - the mutation record (here);
  - the two doc notes;
  - three wordings, on the owner's answer (decision 296).
- **Not taken, each recorded:**
  - **P4 and the public review ids:** the public review list returns `userId` and `appointmentId`. That
    is §10's « Public review ids » follow-up, its own small spec; P4 lists what a review shows.
  - **The 30-day request logs on `/suppression-compte`:** decision 296; the policy says it.
  - **Photos replaced before B2-api's deploy:** they were never erased, and stay until the account's
    deletion. Q2 said few or none, and the count is UNVERIFIED.
  - **« Près de moi »:** it sends the nearest commune's name in `?commune=`, so into the 30-day logs.
    For B3's labels (consumer-location.md now says so).
  - **A message row can live about 91 days:** the prune runs nightly, so « 90 jours » is the rule, not
    the hour.
  - **Resend's retention of an e-mail code:** UNVERIFIED. The policy names Resend among the recipients.

**Then:** the merge, on the owner's word, outside any Apple review and any Google review of an app whose
listing links these pages (§8 step 5). Merging deploys `myweli.com`. Then the live read (§8 step 6) and
a records PR. All three done on 2026-12-01 (§15.1).

### 15.1 Merged and read back on `myweli.com` (§8 steps 5–6, 2026-12-01)

- **The merge:** #943, squashed as `82c5cc74` at 13:06:30 UTC on the owner's « Merge, none in review ».
  - Its tree is the tested head's (`41095ef7`, tree `a5486ce1`). Its parent is `60048331`, the `main`
    it was tested on. There is no attribution line, and 12 of 12 checks passed before the merge.
  - The owner said no Apple or Google review was pending: that read is the owner's, from App Store
    Connect and the Play Console, which this repository cannot see.
  - The merge day is the date set in the PR (2026-12-01), so the date did not move again.
- **The deploy:** `myweli.com` served « 1er décembre 2026 » from 13:10:16 UTC.
- **The read, before and after:** both pages fetched raw with the same checks, the first time at
  13:05 UTC as the control.
  - **Before:** the old P7 sentence, « 30 novembre 2026 » and « Ces deux effacements » were present,
    and every new sentence absent.
  - **After:**
    - P1, P2, P3, P6 and P7 on the policy and D1, D2 and D5 on `/suppression-compte`: present;
    - the old sentences: gone;
    - `dateModified` 2026-12-01 and « 1er décembre 2026 » on both pages;
    - no `/pro` href, none of §4.3's phrases or patterns.
  - **D5** renders « de vos avis, la trace » (raw `avis</strong>, la trace`). A first check stripped
    the tags with a space and reported it absent; the raw page showed that was the checker's error.
- **The production monitor** (run 46653629613, dispatched on `82c5cc74`) passed:
  - the published registration claim matches the manifest;
  - the privacy promises against `myweli.com`, 10 of 10.

  `main`'s CI on the merge passed as well.
- **The audit:** the B2 row is done, and gap 5's policy half is closed. The label half (the App Store
  privacy label and Play's Data safety) stays with B3.
