# Myweli — deployment & accounts runbook

The end-to-end guide to take Myweli live. Domain: **`myweli.com`**. Nothing here
needs secrets in git — every key is set in the host's secret manager. Source of
truth for backend keys: [`backend/.env.example`](../backend/.env.example); for web:
[`web/.env.example`](../web/.env.example).

## 0. What runs where
| Component | Tech | Host | Domain |
|---|---|---|---|
| Backend API | dart_frog (Docker) | **Cloud Run** (`europe-west9`, Paris) — `infra/gcp/service.yaml` | `api.myweli.com` (Cloudflare → Worker `myweli-api-front-door` → `run.app` **since 2026-10-07**; the global load balancer and Cloud Armor are retired — [design/infra-cloudflare-front-door.md](design/infra-cloudflare-front-door.md) §9.4) |
| Database | PostgreSQL 16 | **Cloud SQL** `myweli-db` (same region), reached through the Auth Proxy sidecar | internal |
| Web | Next.js | **Vercel** | `myweli.com` + `www` |
| Admin console | Flutter Web | static host (Vercel/CF Pages) | `admin.myweli.com` |
| Mobile | Flutter (consumer + pro) | App Store + Google Play | — |
| Object storage | Cloudflare R2 (3 buckets) | Cloudflare | `cdn.myweli.com` (public bucket) |
| Messaging | **off** — `MESSAGING_PROVIDER=disabled` | (Termii is the intended launch provider; Twilio is test-only at $0.49/segment to CI) | webhook → `api.myweli.com` |
| Push | Firebase Cloud Messaging | Firebase | — |
| DNS/CDN | Cloudflare | Cloudflare | `myweli.com` zone |
| Errors | Sentry — **live on all three surfaces**, plus Cloud Monitoring uptime checks | Sentry / GCP | — |

**Stack — built to scale without re-platforming.** Google Cloud (Cloud Run +
Cloud SQL, Paris) · Vercel (web) · Cloudflare R2 (images) + Pages (admin) ·
Twilio (WhatsApp/SMS) · Firebase FCM (push) · Sentry. What protects you from a
forced migration is **standard interfaces** — Docker, the Postgres wire protocol,
the S3 API, Next.js — not the vendor; each piece is individually swappable.

> **This ran on Render first, and the move is worth remembering.** The original
> choice was Render, for one reason: **GCP billing rejected the prepaid/virtual
> cards common in Côte d'Ivoire**, while Render is Stripe-billed. That constraint
> lifted, and the migration was then forced by a different one — the free Render
> Postgres *appeared* to have expired (every database-backed route answered 500;
> the symptom was observed, the cause inferred), so the database had to be
> re-provisioned regardless. Moving both at once cost nothing extra, because the whole point of
> the interfaces above is that the **same `backend/Dockerfile`** runs in either
> place. Design:
> [design/infra-gcp-migration.md](design/infra-gcp-migration.md).
>
> Cutover was **2026-08-06**, Render was deleted a week later, and `render.yaml`
> is gone from the repo — git history is its archive. Alternatives via the same
> interfaces, if a third move is ever wanted: Railway / DigitalOcean / Fly.io
> (backend), Neon / Supabase (DB), Cloudflare Pages (web), Africa's Talking or
> Termii (cheaper CI SMS). Region: **`europe-west9` (Paris)** — marginally closer
> to Abidjan than Frankfurt, same latency class.

No payment gateway: deposits are **no-custody** (salons use their own Wave/MoMo);
Myweli never holds funds.

---

## Phase A — Accounts to open
Domain ✅ (`myweli.com`). Then: **Google Cloud** ✅ (project `myweli` — backend +
Postgres) · Vercel ✅ · Cloudflare ✅ (R2 + DNS + Pages) · Twilio ✅ · Firebase ✅ ·
Sentry ✅ · Apple Developer ($99/yr) ✅ · Google Play ($25 once) · a Myweli business
WhatsApp number.

**Twilio is opened but is not the launch provider, and its tick used to hide that.**
A $26.60 / 54-segment test bill suspended the account — SMS to Côte d'Ivoire is
~62× the US price. **Termii** is the intended channel at ~21× less, gated on
company registration for a branded sender id, and until then production runs
`MESSAGING_PROVIDER=disabled` by decision rather than by omission. See
[design/messaging-termii.md](design/messaging-termii.md).

## Phase B — Provision services
**B1. Postgres (Cloud SQL) ✅ — `myweli-db`, provisioned.** PostgreSQL 16,
`db-f1-micro`, `europe-west9-b`, 10 GiB auto-resizing SSD. Daily backups with 7
retained and point-in-time recovery on a 7-day transaction-log window;
**deletion protection on** and `sslMode: ENCRYPTED_ONLY`.

The backend does **not** hold a public connection string. `DATABASE_URL` points
at `127.0.0.1:5432` and a **Cloud SQL Auth Proxy sidecar** in the same Cloud Run
instance encrypts the hop — chosen over a unix socket because `createPool` builds
from a `host:port` URL, and over private IP because that needs a VPC on day one.
`database.dart` already treats a local host as "no SSL needed", so this was zero
application change. The proxy must be listening before the app runs migrations,
which is what the `container-dependencies` annotation in `infra/gcp/service.yaml`
guarantees — without it the app can reach migrations first and the revision dies.

A **restore has been rehearsed**, not merely configured: 23 minutes wall-clock
from backup to a queryable instance. See
[design/infra-prod-hardening.md](design/infra-prod-hardening.md).

**B2. Cloudflare R2** (specs: pro-image-upload-pipeline / pro-kyc / consumer-deposit):
- Buckets: `myweli-uploads` (public), `myweli-kyc-private`, `myweli-deposits-private`.
- Bind `cdn.myweli.com` to the public bucket.
- Create an R2 API token (access key + secret).
- **CORS** on the public bucket: allow `PUT,POST` from `https://myweli.com` (the
  pro-web photo upload posts directly to R2).
- Keys → `R2_ACCOUNT_ID`, `R2_BUCKET`, `R2_ACCESS_KEY_ID`, `R2_SECRET_ACCESS_KEY`,
  `R2_PUBLIC_BASE_URL=https://cdn.myweli.com`, `R2_KYC_BUCKET`, `R2_DEPOSIT_BUCKET`.

**B3. Twilio** (spec: messaging-notifications): buy a number; enable WhatsApp;
**submit WhatsApp templates for approval early** (confirmation + 24h/2h reminders).
Keys → `TWILIO_ACCOUNT_SID`, `TWILIO_AUTH_TOKEN`, `TWILIO_SMS_FROM`,
`TWILIO_WHATSAPP_FROM`, `MESSAGING_WEBHOOK_SECRET`.

**B4. Firebase/FCM** — the app code is DONE (real `firebase_messaging`, both
apps); what's left is console work. Specs:
[push-notifications-fcm.md](design/push-notifications-fcm.md) (backend) +
[push-notifications-app.md](design/push-notifications-app.md) (app).

1. **Create the Firebase project.** — **DONE.** Firebase is active on the GCP
   project `myweli`, and all four apps are registered (two Android flavors, two
   iOS flavors). Registration and config download were scripted against the
   Firebase Management API rather than clicked; the app ids are in the
   committed config files.
2. **Register TWO Android apps** — one per flavor, matching the applicationIds:
   `com.myweli.app` (consumer) and `com.myweli.pro` (pro).
   **And TWO iOS apps** on the same identifiers, now that iOS has the matching
   flavor split ([mobile-ios-flavours.md](design/mobile-ios-flavours.md)) —
   download each `GoogleService-Info.plist`. Note **nothing Firebase
   client-side exists yet on any platform**: `mobile/` contains no
   `google-services.json` and no `GoogleService-Info.plist`, so push is unwired
   on the client regardless of the FCM server credentials.
3. **Download the two `google-services.json`** and drop each in its flavor's
   source set — create the dir if missing:
   - `mobile/android/app/src/consumer/google-services.json`
   - `mobile/android/app/src/pro/google-services.json`
   Commit them. They are **public client config** (they ship inside the APK) —
   `.gitleaks.toml` already allowlists these paths. The Gradle plugin applies
   itself as soon as a file is present; without them the repo still builds.

   **DONE.** Note the two Android files are byte-identical: Firebase's config
   endpoint returns *every* Android client in the project, and the Gradle plugin
   picks the one matching the flavor's `applicationId` at build time. The
   duplication is inherent to the API, not a mistake — and per-flavor placement
   is what `app/build.gradle.kts:13` actually probes for.

   **iOS is different and needed real work.** `Firebase.initializeApp()` takes no
   options (`firebase_bootstrap.dart:31`), so it reads
   `GoogleService-Info.plist` **from the app bundle** — and unlike Android there
   is no plugin to put it there. The two flavors need *different* files (separate
   Firebase apps, different bundle ids and API keys). So the plists live in
   `mobile/ios/config/{consumer,pro}/` and a run-script build phase, generated by
   `ios/tool/setup_flavours.rb`, copies the right one keyed off `$CONFIGURATION`.
   A flavorless build matches no directory and is skipped — the same "only when
   present" posture as the Gradle wiring. Verified against the BUILT bundle:
   consumer → `com.myweli.app`, pro → `com.myweli.pro`, flavorless → no plist.
4. **Service account** (Project settings → Service accounts → Generate key) →
   **Secret Manager** (the backend moved to Cloud Run — G1). Only
   `FCM_PRIVATE_KEY` is a secret, and it keeps its `\n` escapes
   (`dependencies.dart:650` converts them); `FCM_PROJECT_ID` and
   `FCM_CLIENT_EMAIL` are not secret and live as plain config in
   `infra/gcp/service.yaml`. Never in the repo.
5. **Reminder cron** — Cloud Scheduler job `myweli-reminders`, `POST
   /internal/cron/reminders` every 15 min, OIDC-authenticated (Phase C step 6).
   Since B0.18's decision 133 the same tick also sends the admin's
   place-change summaries that are due (`placeChangeSummaries` in its answer;
   [design/salon-go-live-approval.md](design/salon-go-live-approval.md) §5.1)
   — no job of its own. They run even when the reminders fail (the tick still
   fails). So does the step that cancels what the client app's review account
   left at real salons (`demoClientBookingsCancelled`, T90;
   [design/client-review-account.md](design/client-review-account.md) §5.6). If the job stops, a salon's next save sends its summary once it is
   30 minutes overdue (`place_notice … outcome=summary_overdue` in the log);
   a salon that saves nothing more waits for the job. **No alert watches the
   summaries yet** (`step=place_change_summaries outcome=failed`,
   `outcome=summary_overdue`): the tick answers 200 whatever they do, and the
   cron alert (`infra/gcp/86-cron-auth-alert.sh`) fires only on a status
   ≥ 400.
6. **Android smoke test — two real devices** (the first true end-to-end run
   **on device** — the backend funnel is proven in CI since Q1, but nothing had
   run on real hardware against a deployed API;
   there is no Android SDK in CI, so this is where the native build is proven):
   ```sh
   cd mobile
   flutter build apk --debug --flavor consumer -t lib/main.dart   # must build
   flutter build apk --debug --flavor pro      -t lib/main_pro_android.dart

   flutter run --flavor consumer -t lib/main.dart \
     --dart-define=USE_API_BACKEND=true --dart-define=API_BASE_URL=https://api.myweli.com
   flutter run --flavor pro -t lib/main_pro_android.dart \
     --dart-define=USE_API_BACKEND=true --dart-define=API_BASE_URL=https://api.myweli.com
   ```
   *2026-11-19:* on Android the Pro app's entry is `lib/main_pro_android.dart`,
   which carries the salon sign-up; `lib/main_pro.dart` is the iOS entry, and
   on Android it shows no sign-up ([pro-android-signup.md](design/pro-android-signup.md)
   §5.6). `mobile/scripts/run_pro.sh <device>` picks the entry by the
   device's platform.
   Then walk the story:
   - Book from the consumer → the **pro** device gets « Nouvelle réservation »
     (named channel « Notifications Myweli », `ic_stat_myweli` in the status
     bar) → tap → the booking opens (**switching salon first** if it belongs to
     another of the account's salons).
   - Accept from the pro → the **consumer** device gets « Réservation acceptée »
     → tap → the booking opens.
   - Repeat with each app **killed** (a cold-start tap is buffered, then opens
     once the session restores) and **foregrounded** (Android draws it locally).
   - The pro bell shows the unread badge; `/pro/notifications` lists the feed;
     « Tout lire » clears it.
   - Turn « Notifications push » OFF in consumer prefs → the next event is
     silent, but the in-app feed row still lands (server-side gate).
   - Deny notifications in the OS → the prefs screen shows « Notifications
     désactivées pour l'appareil » → « Ouvrir les réglages » → re-enable →
     return to the app → the banner disappears.
7. **iOS (deferred — needs the Apple developer account).** The code is
   complete but was never compiled. In Xcode: set `CODE_SIGN_ENTITLEMENTS` to
   `Runner/Runner.entitlements`, add the **Push Notifications** capability,
   realign the bundle IDs (`com.example.*` → `com.myweli.app` / `com.myweli.pro`),
   register the two iOS apps in Firebase, add `GoogleService-Info.plist`, and
   upload the **APNs key** to Firebase. Then re-run the smoke test on an iPhone
   (a simulator never receives push).
   *Superseded 2026-09-24 — most of this is no longer true.* iOS compiles; the
   bundle ids are `com.myweli.app` / `com.myweli.pro`, the entitlements are
   wired per configuration by `mobile/ios/tool/setup_flavours.rb`, both
   `GoogleService-Info.plist` live in `mobile/ios/config/`, and a **signed**
   Pro IPA was produced on 2026-08-29 with production APNs and Sign in with
   Apple baked in (that IPA is superseded by the App Store audit; rebuild per
   [design/app-store-forms.md](design/app-store-forms.md) §11). Still owed:
   confirming the APNs key is in Firebase, and a real push received on a
   TestFlight install (app-store-forms.md §11.6).

## Phase C — Deploy the backend (Cloud Run) ✅ — provisioned, and this is how it works

**There is no dashboard step here, and that is the design.** The whole service —
sidecar, secrets, probes, scaling, ingress — is declared in
`infra/gcp/service.yaml` and applied with `gcloud run services replace`. Never
`gcloud run deploy --set-env-vars` by hand: that creates a revision which
silently diverges from the file, and the reason this is stated so firmly is that
the *previous* platform's cron jobs lived in a dashboard, invisible to review,
which is how the reminder cron came to be switched off without anyone noticing.

1. **Deploy** — run `.github/workflows/deploy-backend.yml` from the Actions tab
   (`workflow_dispatch`, type `deploy` to confirm). **Then approve it:** since
   2026-11-27 the run waits on the environment `backend-production`, which needs
   the owner's approval and accepts `main` only (GitHub → the run → Review
   deployments; [spec](design/infra-production-checks-on-time.md) §4.4). Nothing
   deploys before that. It authenticates by
   **Workload Identity Federation**, so there is no service-account key in this
   repo or in GitHub secrets: a leaked repo leaks no credential. It builds
   `backend/Dockerfile` for `linux/amd64`, pushes to Artifact Registry, and
   substitutes only the image and the release into the service file.
2. **Secrets** live in **Secret Manager**, mounted by `secretKeyRef` — 16 of
   them, listed in `infra/gcp/service.yaml`. The two OAuth audience allowlists
   used to be here and are now plain values in that file: they are public
   identifiers that ship inside the app binary, and holding them as secrets
   made the one question anyone ever asks of them — *which ids are in it?* —
   answerable only with `gcloud`. `FCM_PROJECT_ID` and
   `FCM_CLIENT_EMAIL` are public identifiers and stay plain config; only
   `FCM_PRIVATE_KEY` is a secret. Migrations run at boot, serialised across
   instances behind a Postgres advisory lock, **before the port binds**.

   **The FCM key: which one production uses, and where its copies are (read
   2026-11-11).**
   - **The key.** `FCM_PRIVATE_KEY` version `3` is the user-managed key
     `7a84161dd6…` of `firebase-adminsdk-fbsvc@myweli`, created 2026-08-06.
     It is the only user-managed key on that account, so **disabling it stops
     push**. Make and deploy a replacement first (« Changing a secret » below).
   - **How that was checked.** The serving revision `myweli-api-00048-9f4`
     (100 %) mounts version `3`, read from the revision itself. The public key
     derived from version `3` equals the one IAM publishes for `7a84…`. The
     control, the account's system-managed key `196493eb29…`, does not match.
   - **To check again without printing a value:** pipe
     `gcloud secrets versions access <N> --secret=FCM_PRIVATE_KEY` through an
     unescape of `\n`, then `openssl pkey -pubout -outform DER | shasum -a 256`.
     Compare the result with the same hash of
     `gcloud beta iam service-accounts keys get-public-key <KEY_ID> --type=pem`.
     That command exists only in `beta`. Print only whether they match, and
     treat the empty-input hash `e3b0c442…` as a failed pipe, not a key.
   - **Copies on the owner's Mac.** The JSON downloaded when the key was made,
     `~/Downloads/myweli-firebase-adminsdk-fbsvc-7a84161dd6.json`, holds the
     same key: its `private_key_id` and its private key both match. **It stays
     there by the owner's decision of 2026-11-11.** Production does not read
     it. A search by key id of Downloads, Desktop, Documents and the repo
     folder found no other copy on that date, no local `.env` sets
     `FCM_PRIVATE_KEY`, and GitHub holds no FCM or GCP secret.
   - **What a copy of that file can do: narrowed on 2026-11-11.** Until then
     the account also held `roles/iam.serviceAccountTokenCreator` at
     **project** level. By that role's definition, the key could mint tokens
     for every service account in `myweli`, including `myweli-run` (secrets,
     database) and `myweli-deployer` (`run.admin`). This was not tried, since
     trying means using the key. That grant is now removed (« Project IAM »
     below). The account keeps `roles/firebase.sdkAdminServiceAgent`: 194
     permissions, none of them `iam.*`, covering FCM send and Firebase Auth,
     Firestore and Cloud Storage admin. A copy of the file is still more than
     a push credential, but it no longer reaches the secrets, the database or
     the deploy.
   - **The other key file, also kept:**
     `~/Downloads/myweli-d7999-firebase-adminsdk-fbsvc-109d5c018b.json`
     (2026-06-28) belongs to `firebase-adminsdk-fbsvc@myweli-d7999`, and that
     account no longer exists. Google's public certificate endpoint
     (`googleapis.com/service_accounts/v1/metadata/x509/<account>`) answers
     `404` for it. The control, the `@myweli` account, answers `200` with
     exactly the two keys IAM lists. The owner's account cannot see the
     project `myweli-d7999` and has no project pending deletion. Nothing in
     this repo or its history names it. It is probably the « retired Firebase
     project » of
     [push-notifications-fcm.md](design/push-notifications-fcm.md#auth-failures-are-loud-added-after-a-months-long-silent-outage),
     but the version that held that key was destroyed on 2026-08-06, so this
     is UNVERIFIED.

   **Project IAM: two broad default grants removed (2026-11-11, on the
   owner's yes).** Google automation added both on 2026-08-05, and neither
   was in use.
   - **`roles/iam.serviceAccountTokenCreator` on `firebase-adminsdk-fbsvc`.**
     Firebase's own service agent added it when the project joined Firebase.
     Push never used it: `access_token_source.dart` signs a JWT with the key
     and exchanges it at `oauth2.googleapis.com/token`, with no IAM
     Credentials call. Measured with Monitoring's
     `serviceruntime.googleapis.com/api/request_count` by credential: **0** IAM
     Credentials calls by this account in 42 days. The control: the same
     metric shows the calls that `myweli-checks` and `myweli-deployer` make,
     so it does see that API. It does not see FCM at all, so it says nothing
     about push.
   - **`roles/editor` on `731308991240-compute@developer`.** Added by
     `service-agent-manager` when the Compute API was enabled. Google's IAM
     insight, refreshed 2026-10-28: **0 of 12 266** permissions used in the
     83 days since. The same metric shows no call by this account in 42 days.
     Nothing runs as it. The API runs as `myweli-run` and the three Scheduler
     jobs as `myweli-scheduler`. There is no VM, App Engine app, Cloud
     Function, Run job or bucket. Editor carried `actAs` and
     `run.services.update`, enough to redeploy the API as `myweli-run`. The
     account stays enabled, with no project role.
   - **Applied** with `gcloud projects remove-iam-policy-binding`, one binding
     each. The audit log shows the removals at 20:32:50Z and 20:32:58Z, by the
     owner's account. Re-read afterwards: exactly those two role–member pairs
     are gone and the other 19 are unchanged. Asset inventory found no other
     binding naming either account, on a service account or on any other
     resource.
   - **Push afterwards: seen arriving on a device.** With no live salon,
     nothing in the product sends a push. So, on the owner's yes,
     production's own push code (`FcmV1PushProvider` with
     `ServiceAccountTokenSource`, exactly as `dependencies.dart` builds it)
     ran once from the owner's Mac at 20:40:43Z. It used `FCM_PRIVATE_KEY` v3,
     read from Secret Manager into memory only. It sent to the single device
     the owner had just signed in to MyWeli Pro (registered at 20:39:45Z, and
     found by a read-only query through the Cloud SQL Auth Proxy that printed
     no token). FCM answered `sent=1`, and **the owner saw the notification on
     the iPhone**. `myweli-api` logged no `push_auth_failed` or
     `push_send_failed` after the change. Read again at 20:41Z, the policy
     still listed only the owner under these three roles, and no
     `SetIamPolicy` had followed.
   - **What could break, and where it would show.**
     - **Cloud Build's default service account is the compute account**
       (`gcloud builds get-default-service-account`). No build has ever run in
       this project, because deploys build on the GitHub runner. A
       `gcloud builds submit` or `gcloud run deploy --source` would now fail
       on permissions. Give such a build its own service account; do not give
       Editor back.
     - Firebase features that sign through IAM without a key (Admin SDK
       custom tokens, some Extensions) need Token Creator. We use none. If one
       is ever added, grant the role on the account itself
       (`gcloud iam service-accounts add-iam-policy-binding`), never on the
       project.
     - Broken push auth logs `push_auth_failed`, and a refused send logs
       `push_send_failed`, in `myweli-api`'s log.
   - **Undo**, if something does need one of them back:
     `gcloud projects add-iam-policy-binding myweli --member=<member> --role=<role> --condition=None`.
   - **Re-checked every morning by `production-checks.yml`** (first run
     against the live policy on 2026-11-11). Google automation added both
     grants, so a Firebase console change or an API enablement can add them
     back. The `iam` job of `production-checks.yml` runs
     `infra/gcp/43-verify-project-iam.sh` every morning as `myweli-checks`,
     and fails when the policy grants `roles/owner` or `roles/editor` to
     anyone but the owner, or `roles/iam.serviceAccountTokenCreator` or
     `roles/iam.serviceAccountUser` on the whole project. A conditional
     binding counts. A failure mentions the owner on the tracking issue, and
     the job log names the member and the role. It cannot see a grant made on
     one service account rather than the project, or a role it does not name:
     [infra-iam-drift-check.md](design/infra-iam-drift-check.md) §8.
     - **Its identity** reads the policy through `projectIamPolicyReader`,
       one permission (`resourcemanager.projects.getIamPolicy`), from
       `infra/gcp/41-iam-checks-sa.sh`. Before reading, the job asks Google
       (`testIamPermissions`, which changes nothing) whether that identity
       holds `setIamPolicy` or `iam.roles.update`, and fails if it does.
     - **To read it by hand**, as the owner, without waiting for the morning:
       `bash infra/gcp/43-verify-project-iam.sh`.
     - **To rehearse a red**, without touching the policy: save it with
       `gcloud projects get-iam-policy myweli --format=json`, add a binding
       to the file, and run the script with `PROJECT_IAM_POLICY_FILE=<file>`.

   **Every mount is pinned to a version number — never `latest`.** Cloud Run
   resolves a secret reference when the container starts, and production runs
   `minScale: '1'`; the logs show exactly one container start per revision,
   ever. So `latest` meant the running process kept whatever it read at boot,
   indefinitely, while `gcloud secrets versions add` appeared to have applied.
   Under `maxScale: 4` it was worse than stale and not even uniform: an instance
   started after the change held the new value while the pinned one held the
   old. On `JWT_SECRET` that is some instances signing with a key the others
   reject, with nothing in the logs saying why.

   **Sign in with Apple's keys — deployed 2026-11-10 (B6.7, B0.12) and
   tested the same day with real sign-ins and a real revocation (step 6).**
   Account deletion revokes the person's Apple authorization (App Store
   5.1.1(v)) only once keys exist; without them the server keeps and revokes
   nothing and says so at each boot (`NOTICE: no Sign in with Apple key …`) —
   production printed that until `myweli-api-00048-9f4`, whose boot does
   not. **MyWeli and MyWeli Pro are separate Sign in with Apple
   primaries** (read through the App Store Connect API, 2026-10-27), and Apple
   associates a key with one primary — so **one key per app**, the server
   choosing it by the token's client
   ([apple-signin-keys.md](design/apple-signin-keys.md)). To turn it on — **the
   owner's steps**, a cloud mutation each, asked for before:
   1. Apple Developer → *Identifiers* → *Services IDs* → `com.myweli.signin` →
      Sign In with Apple → *Configure*: note its **Primary App ID** (read only).
   2. *Keys* → **+** → « MyWeli — Sign in with Apple », tick **Sign in with
      Apple** → *Configure* → Primary App ID `com.myweli.app` → Register →
      download `AuthKey_<KEY_ID>.p8` (Apple offers it **once**), note the Key
      ID. Again for « MyWeli Pro — Sign in with Apple » on `com.myweli.pro`.
   3. **No key can be tested before a real sign-in** — Apple answers a fake
      code with `invalid_grant` and a fake revocation with `200` whatever
      the key (measured with controls, 2026-10-27,
      [apple-signin-keys.md](design/apple-signin-keys.md) §5). The test is
      step 6. **Never attach a `.p8` to a chat**: name its folder.
   4. `gcloud secrets create APPLE_APP_PRIVATE_KEY --data-file=<the MyWeli
      .p8>` and the same for `APPLE_PRO_PRIVATE_KEY`; grant the runtime service
      account `secretAccessor` on both. Keep an offline copy in a password
      manager, then delete the downloads. *Done 2026-10-27, version `1` each,
      read back.*
   5. A PR adds to `infra/gcp/service.yaml`: `APPLE_TEAM_ID`,
      `APPLE_APP_KEY_ID`, `APPLE_APP_KEY_CLIENTS`, `APPLE_PRO_KEY_ID` and
      `APPLE_PRO_KEY_CLIENTS` as plain values (identifiers, not secrets), and
      the two private keys by `secretKeyRef`, **pinned** to version `'1'` (the
      pins test refuses `latest`). A slot is all three of its variables or
      none, every listed client must be in `APPLE_CLIENT_IDS`, and none may be
      in both slots — or the server refuses to boot.
   6. Deploy — after Apple's decision on 0.0.1 (BACKLOG decision 47); the boot
      `NOTICE` is gone. **Then one real Apple sign-in per client** (the Pro
      app, myweli.com, the MyWeli app once it ships): each adds a row to
      `apple_tokens` and logs no `apple_token FAILED`; `error=invalid_client`
      means that client's key does not cover it. Sign-ins from then on keep a
      token; accounts that signed in before have none to revoke until their
      next Apple sign-in. *Deployed 2026-11-10 at 00:55 UTC, after the
      owner released 0.0.1 and on their go: run `42731941335`,
      `image_tag=4e78e48`, revision `myweli-api-00048-9f4` at 100 %, no
      Apple `NOTICE` at its boot, read back
      ([apple-signin-keys.md](design/apple-signin-keys.md) §9 steps 6–7).
      Tested the same day with the owner's Apple ID: a real sign-in on
      myweli.com and in the Pro app each kept a token, and deleting the
      account revoked both — the apps left the owner's Apple ID list. The
      MyWeli app's own client is untested until that app ships.*

   **Changing a secret, in order:**

   1. `printf '%s' "$NEW" | gcloud secrets versions add <NAME> --data-file=-`
      — `printf`, not `echo`: Dart trims the trailing newline, nothing outside
      Dart does.
   2. Note the version number it prints.
   3. Set that number as `key:` in `infra/gcp/service.yaml`, and in
      `service-staging.yaml` too if the secret is shared (`SENTRY_DSN`,
      `R2_ACCOUNT_ID` — the manifest test fails if the two disagree).
   4. Open a PR and merge it. **The manifest edit is what forces a new
      revision** — see step 6.
   5. Run the deploy workflow.
   6. Confirm the serving revision name **changed**. A deploy at an unchanged
      commit renders a byte-identical template, creates no revision, and
      re-resolves nothing; the workflow now prints a `::notice::` saying exactly
      that, because it is otherwise indistinguishable from a deploy that worked.
   7. **Only now** disable the superseded version. Never disable a version any
      live manifest still pins: the running instance survives on it, so the
      failure surfaces at the next scale-up or rollback rather than at your
      keyboard.

   This bit us before the pins existed. `ADMIN_PASSWORD` v2 was added on
   2026-08-21 and the instance ran two more days on v1, which by then was
   disabled — a value matching no enabled version at all. Harmless only because
   the admin seeder is insert-only, which is luck rather than a control.

   **Rotating `ORIGIN_AUTH_SECRET` is the one rotation with a second holder.**
   The Worker and the origin must agree, and the origin accepts exactly one
   value, so: set `ORIGIN_AUTH_MODE: log` in `service.yaml` and deploy (the
   origin now lets a missing or stale header through, counted); `versions add`
   v2 and pin `key: '2'`; `gcloud secrets versions access 2 --secret=ORIGIN_AUTH_SECRET | npx --yes wrangler@4 secret put ORIGIN_AUTH_SECRET`
   from `infra/cloudflare/worker/api-front-door/`; deploy; check
   `origin_auth_missing` is silent on the Worker path; set `enforce` and deploy;
   only then disable v1. Skipping the `log` step is an outage of exactly the
   deploy's length — every request through the Worker is refused until the
   origin has the new value.
3. **A revision missing a required value never serves.** Every `guardsOn`
   fail-fast fires during startup rather than on first use, so a deploy missing a
   secret fails loudly instead of going green and 500-ing per feature later.
   **Note the narrowness — it is "missing", not "misconfigured".** The guards
   test whether a value is *absent*; a value that is present and wrong passes
   every one of them and serves. This sentence used to say "misconfigured", which
   claimed a great deal more than the mechanism delivers
   ([BACKEND.md §3.2.2](BACKEND.md)). The workflow's verify step then asserts the
   serving image is the one just built, that `/health` and a database-backed
   route answer, and that the service **reports the environment it was asked to
   deploy**.
4. **`api.myweli.com` is Cloudflare → a Worker → Cloud Run, live since
   2026-10-07** — it was a global HTTPS load balancer until that day
   ([design/infra-cloudflare-front-door.md](design/infra-cloudflare-front-door.md),
   built 2026-09-09, rolled out per §9 of that spec, as run in §9.4). Cloud Run domain mappings are
   still unimplemented in `europe-west9`, so the Worker `myweli-api-front-door`
   forwards every request to the `*.run.app` hostname with a secret
   `X-Myweli-Origin-Auth` header. The service then runs `ingress: all` — it
   has to be — and the **origin gate** in the backend answers
   `403 origin_required` to anything that did not come through the Worker,
   except `/health` (the liveness probe carries no header). Built by
   `infra/cloudflare/96-api-front-door.sh`; proven by
   `infra/gcp/72-verify-front-door.sh`; the load balancer was retired by
   `infra/gcp/71-retire-load-balancer.sh`; `70`/`87`/`89`/`91` stay as the
   re-application path LAUNCH.md §6.5 names.

   **Cutover status** (ticked as each spec §9 step ran, all 2026-10-07 UTC,
   the owner's word given before each production step; the full record is
   spec §9.4):
   - [x] Secrets `ORIGIN_AUTH_SECRET` (v1, accessor `myweli-run@`) and
         `CLOUDFLARE_FRONT_DOOR_TOKEN` exist — **before the merge**, or the
         staging deploy's `98-verify-secret-pins.sh` gate goes red.
         *`ORIGIN_AUTH_SECRET` v1 created 2026-09-10 08:57Z, before #547
         merged (09:08Z), accessor `myweli-run@` only, and mounted by the
         serving revisions. `CLOUDFLARE_FRONT_DOOR_TOKEN` came later — v1
         stored 2026-10-07 01:01:13Z, custom token `myweli-front-door`, the
         spec §6.3 scopes, zone `myweli.com` only; `98` never checks it, as it
         is not a manifest pin, so « before the merge » held for the one
         secret it binds.*
   - [x] Production phase A deployed (`ingress: all`, secret, `log`). **In
         `log` mode the direct `run.app` door has no per-IP limit at all**
         (the limiter runs only behind the gate) and its hostname is public:
         close the window the same day. `service.yaml` carries
         `# log-mode-until:`; past it, CI is red until `enforce` lands.
         *01:02:08Z, run 37555060998, revision `myweli-api-00034-76l`; nine
         probes 200 (both `run.app` aliases + `api.myweli.com` ×
         `/health`, `/providers`, `/localities`). `log` lasted ~20 minutes.*
   - [x] `96-api-front-door.sh` run; **Worker route fail mode set to « Fail
         closed »** in the dashboard on: *not needed — already the default,
         read 2026-10-07* (the docs give no default; re-read at launch).
         *Two runs from 01:04Z — the first stopped on its own `cf-ray`
         read-back because this machine's resolver still cached the LB
         address (TTL 300 s); a `--resolve` probe to Cloudflare already
         answered 200 + `cf-ray`; the second run was green, edge rule
         `f2c675369a854c65bbdaac5b30d5a23c` read back. Fail mode: **« Fail
         closed (block) » was already selected, labelled « Default » by
         Cloudflare** — nothing changed. `workers.dev` URLs off.*
   - [x] Log window measured (no `origin_auth_missing` on the Worker path).
         *Paired probe `5eff438e4cc8`: only the direct-door twin was logged;
         `myweli-reminders` at 01:15:02Z → 200 through the Worker.*
   - [x] Production phase B deployed (`enforce`); direct door answers 403.
         *01:22:43Z, run 37556790138, `myweli-api-00035-r8x`: `/providers` →
         403 `origin_required` on both aliases, `/health` 200.*
   - [x] `72-verify-front-door.sh` green; `71-retire-load-balancer.sh` run;
         DNS placeholder set. *`72` ~01:26Z with `RUN_CRON=1`, 14 checks.
         `71` twice: the backend-service delete outlived gcloud's 1800 s
         client wait (DONE server-side at 02:04:56Z), the re-run deleted the
         rest, and a read-only listing shows no LB resource left. A record →
         `192.0.2.0`; `api.myweli.com` still 200 + `cf-ray`.*
   - [ ] Billing rows gone the next day — Billing → Reports by SKU, a
         **settled** day after the deletion: no `Cloud Load Balancer
         Forwarding Rule Minimum Global`, no Cloud Armor rows (below).
5. **Twilio webhook — not applicable yet**, listed so it is not forgotten when
   messaging turns on. Production runs `MESSAGING_PROVIDER=disabled` and mounts
   no Twilio credentials, so nothing calls this route today. When a provider is
   configured, the status callback is
   `https://api.myweli.com/webhooks/messaging/status` — **no query string.**
   Twilio authenticates its own callbacks with `X-Twilio-Signature`, verified
   against `TWILIO_AUTH_TOKEN`, so there is no secret to append. Appending one
   would also *break* verification: Twilio signs the URL as configured, query
   string included, so a callback registered with `?secret=…` would fail every
   signature check. Turning Twilio on therefore needs **`PUBLIC_BASE_URL` set as
   well** — without it there is no URL to reconstruct and the webhook 404s
   (BACKEND.md §7 T19).
6. **Crons are Cloud Scheduler jobs**, not dashboard entries: `myweli-reminders`
   every 15 min (the 24 h / 2 h reminders, then the admin's place-change
   summaries — decision 133), `myweli-subscriptions` daily at 03:00 UTC (the offers walk) and
   `myweli-maintenance` daily at 03:30 UTC (the prunes and the demo reset —
   [design/infra-cron-maintenance.md](design/infra-cron-maintenance.md)), all
   authenticated with a Google-signed OIDC token (`myweli-scheduler@`), **all
   three declared in `infra/gcp/99-scheduler-jobs.sh`** — read-only by default
   (it reads each job back and reports drift), `APPLY=1` to create a missing
   one; force a run after a create and read its 200 in the service's log.
   **Check a cron route by forcing its job, never by calling it without a
   token**: the anonymous 403 is the right answer, and it pages « A cron call
   was REFUSED » all the same (it did, 2026-10-21). A run's counts are in its
   HTTP answer, which Scheduler does not keep — the log shows the status, and a
   failed prune its `*_prune_failed` line. A transitional
   `X-Cron-Secret` header is still accepted and was to be retired once real runs
   were seen on the OIDC path. **That condition is now met, twice over
   (2026-08-17)** — see
   [design/infra-cron-oidc-evidence.md](design/infra-cron-oidc-evidence.md):
   staging's jobs carry **no** shared secret and answer 200 (while anonymous
   callers get 403), and production has run **251 consecutive cron requests on
   revision `-00017-p4j` with zero `cron_auth_legacy`** log lines. **The header was retired on 2026-08-18** — both
   jobs stripped one at a time (each forced afterwards: 200, no fallback), then
   the code, then `CRON_SECRET` out of every manifest. OIDC is now the only cron
   auth, so a broken audience fails closed; the alert moved with it, from
   `cron_auth_legacy` to any non-2xx on `/internal/cron/*`.
7. **Monitoring** is committed too — `infra/gcp/80-uptime-checks.sh` creates
   uptime checks on `/health` *and* on a database-backed route, because `/health`
   never touches Postgres and reported `ok` throughout an outage. Alerts require
   two failing locations sustained for five minutes.
8. **Staging deploys itself on merge to `main`** (touching `backend/**`, either
   service file or `infra/gcp/staging.state`). Production stays `workflow_dispatch` with the typed `deploy`,
   and a push cannot reach it. **While `infra/gcp/staging.state` reads
   `absent`** — staging retired for cost, below — the merge still builds and
   pushes the image and runs the pin and emitter checks, deploys nothing, and
   prints `promote with image_tag=<sha>`.

9. **The salon purge (B0.24) is switched in the manifest, never by hand.**
   `SALON_PURGE_MODE` in `infra/gcp/service.yaml`:
   - **`rehearse`** (2026-11-21 to 2026-11-29) runs every purge statement nightly, in a transaction that
     is always rolled back. The staging manifest keeps it;
   - **`execute`** purges for real. Production has run it since 2026-11-29 (#926), with
     `SALON_PURGE_MAX_PER_RUN: '1'`: one salon a night at most. Every deploy of `main` keeps it, since the
     manifest says so. The limit must be declared and quoted: the code reads an unparseable value as 10,
     and `salon_purge_wiring_test.dart` refuses it. Raising it is a PR that says so;
   - **`off`** stops it.

   Each switch is a PR and a deploy, on the owner's yes, after the rehearsals are read
   ([design/deleted-owner-salon-purge.md](design/deleted-owner-salon-purge.md) §6.6). A value the code
   does not read runs as `rehearse` and is logged at boot; `salon_purge_wiring_test.dart` refuses it in
   the PR.

   **Reading a night** (a production read, so on the owner's yes): every finished run logs one line, its
   answer as JSON, in every mode (`off` too). A night with no line is a run that did not finish (the spec's §6.9):

   `gcloud logging read 'resource.type="cloud_run_revision" AND resource.labels.service_name="myweli-api" AND textPayload:"salon_purge summary "' --freshness=8d --format='value(timestamp,textPayload)'`

   **Proving a night changed nothing it should not** (also a production read, on the owner's yes): take
   `python3 -I backend/tool/salon_purge_fingerprint.py production before.txt` before a 03:30 run and the
   same into `after.txt` after it, then `python3 -I backend/tool/salon_purge_fingerprint_compare.py
   before.txt after.txt`. Read-only, it prints hashes and salon keys only. It answers PASS, FAIL (something
   the purge reaches changed) or INVALID (the read was not read-only, or a table escaped it). It is also
   the first real purge's read-back (the spec's §6.6 step 5).

### Staging retired for cost (2026-10-07) — the switch, and the way back

**Owner decision, 2026-10-07:** delete staging while there are no users
(≈ $11.7/month), and bring it back **before the launch rehearsals and the
first real salon** (LAUNCH.md §6.5, last box). The design, the deletion order
and the full runbook are in
[design/infra-staging.md](design/infra-staging.md) §9. **The deletions there
are planned, not done** — each waits for the owner's go-ahead, after this
switch's own merge run is green.

- **The switch is one committed word**, `infra/gcp/staging.state`:
  `present` or `absent`. The deploy workflow (staging runs only),
  `98-verify-secret-pins.sh` and `95-emitter-lag.sh` read it; anything else in
  it fails all three. The resolver's production branch never reads it, so it
  cannot skip a production deploy — **but 98 and 95 read it on production runs
  too**: a bad value, or `present` before `90-staging.sh` has recreated the
  `STAGING_*` secrets, fails 98 and blocks every production dispatch. That is
  why the test pins its content and the recreate flips it last.
- **While absent:** a merge builds and pushes the image and deploys nothing;
  98 checks `service.yaml` alone (18 pins); 95 reports staging ABSENT and
  still checks production. `service-staging.yaml` and `90-staging.sh` stay —
  a secret shared with production is still bumped in both manifests.
- **Releasing while absent — merge builds, promote by tag.** Take the tag from
  the merge run's notice (or from a refused production dispatch, which lists
  the five newest images whenever it cannot derive a verified tag from
  staging) and dispatch production with `image_tag=<sha>`. Nothing has rehearsed it; CI's boot smoke and the
  deploy's verify step are what run before production.
- **The way back**, in short (§9.3 has every command): confirm
  `STAGING_DATABASE_URL` does not exist → R2 buckets + a **new** bucket-scoped
  token → `bash infra/gcp/90-staging.sh` with the seven values exported (it
  creates PITR at one day, and refuses a database secret that outlived its
  instance) → read `status.url` back against `CRON_OIDC_AUDIENCE` → a PR
  flipping `staging.state` to `present`, whose merge is the first deploy →
  resume the two crons → acceptance (funnel smoke, 98 and 95 green, a preview
  reaching staging, the next daily check green).

### The staging database runs 24/7 — and why sleeping it was reversed (2026-09-04)

Tried on 2026-09-02 as part of the pre-launch economy: `activation-policy
NEVER` between rehearsals, its two scheduler jobs paused. **Reversed two
days later on a measured fact**, not a preference: Google bills a public
IPv4 on a STOPPED instance at $0.01/h (~$7.30/mo, Cloud SQL pricing →
Network → "IPv4 addresses while idle"), and an instance cannot exist with
no IP at all (`--no-assign-ip` on the stopped instance → 400 "At least one
of Public IP or Private IP or PSC connectivity must be enabled"). Private
IP would need a VPC path whose connector costs more than it saves. So a
sleeping staging costs ~$9.3/mo against ~$10.9/mo awake — **$1.60 of
saving** *(at the rate actually billed: asleep ≈ $10.5, so ~$0.44 of
saving — corrected below, 2026-10-07)* for a start-before-every-rehearsal step and previews without real
data. Not worth it. Staging stays awake; the economy that mattered is the
production `minScale: 0` (LAUNCH.md §6.5).

If it is ever slept again anyway, remember the two crons
(`gcloud scheduler jobs pause/resume myweli-reminders-staging
myweli-subscriptions-staging --location europe-west9`) and that a staging
deploy's boot smoke fails against a stopped database.

The `$0.01/h` above is the pricing page's headline; the SKU that actually
billed during those two days reads **`Cloud SQL for PostgreSQL: Zonal - IP
address reservation in Paris` at $0.0116/h**. It billed **64.58 hours** —
the sleep window to the minute — and had never appeared on this account
before. That is the measurement the reversal was decided on, arriving after
the decision and agreeing with it.

**Corrected 2026-10-07 (from the 2026-10-06 cost audit): the saving was
~$0.44/mo, not $1.60.** The $1.60 above priced the idle IP at the $0.01/h
headline; at the billed $0.0116/h it is ~$8.47/mo, against the instance's
$0.0122/h (~$8.91/mo) — a difference of $0.0006/h. Storage bills either way.
Sleeping staging saved almost nothing; deleting it (≈ $10.98/mo) is the only
staging lever, and that stays an owner decision. *Decided 2026-10-07: retire
it until the launch rehearsals — see « Staging retired for cost » above.*

### What the project actually costs — measured 2026-09-09, not projected

Read from **Billing → Reports, grouped by SKU**. Use **three fully settled
days** rather than a month-to-date window: the current month's last day or
two are still filling in, and reading them early is how a correct figure
gets "corrected" into a wrong one. **September 5–7, 2026 — $4.95**, three
days with both databases awake, prod at `minScale: 0`, and no staging sleep
in the window:

| SKU | 3 days | /month |
|---|---|---|
| Cloud Load Balancer Forwarding Rule Minimum Global (72 h) — *retired 2026-10-07* | $1.80 | **$18.26** |
| Cloud SQL for PostgreSQL: Zonal - Micro instance in Paris (144 h = 2×24×3) | $1.76 | $17.86 |
| Networking Cloud Armor Policy — *retired 2026-10-07* | $0.50 | **$5.07** |
| Cloud SQL for PostgreSQL: Zonal - Standard storage in Paris (2×10 GiB) | $0.39 | $3.96 |
| Networking Cloud Armor Rule (0.3 rule-months = **3 rules**) — *retired 2026-10-07* | $0.30 | **$3.04** |
| Secret Manager: Secret version replica storage | $0.19 | $1.93 |
| Networking Cloud Armor Requests (18,461) — *retired 2026-10-07* | $0.01 | $0.10 |
| **Total** | **$4.95** | **≈$50** |

Those seven rows sum to $4.95 to the cent, so **the other 21 SKU rows are
$0.00**: Cloud Run ($0.16 gross, fully covered by the free-tier credit and
therefore absent from the list), backups, ALB data processing, logging
(0.099 GiB against 50 free), uptime checks, Artifact Registry (337 MB
against 0.5 GiB), and `Network Internet Data Transfer Out from Paris` —
confirming the Cloud SQL WAL stream is not billed as egress.

**Two flat network charges — $26.5/mo — are 53% of the bill and were in no
projection.** They do not move with traffic, with `minScale`, or with the
staging database, which is why the (real) −99% drop in billable instance
time barely moved the total. The load balancer exists because Cloud Run
domain mappings return **501 UNIMPLEMENTED** in europe-west9 and a
Cloudflare CNAME to `*.run.app` 404s on the Host header
(design/infra-gcp-migration.md, priced there at $18–25/mo and approved
before creation on 2026-08-06); prod ingress is then locked to
`internal-and-cloud-load-balancing`, which is why Cloud Armor's per-IP rate
limiting lives on the backend service rather than only in the app. Cloud
Armor bills its **non-deletable default rule** too: three rule-months, not
two.

**What it becomes at launch: ~$70/mo.** LAUNCH.md §6.5 flips `minScale`
back to `'1'` before announcing, and that configuration has already been
measured — **2026-08-30 and 08-31 both billed $2.29/day** with Cloud Armor
already in place, against $1.65/day now. The always-on pod is $0.64/day
($19.6/mo); everything else is unchanged. Budget for **~$70/mo from launch
week**, not $50, and not the $25 this repo carried until 2026-09-09.

**There is no Cloud Billing budget on this account.** `85-db-capacity-alert.sh`
and `88-email-budget-alert.sh` are about Postgres connections and email
sends, not money. Until a budget with threshold alerts exists, the only
thing standing between a cost regression and the invoice is someone opening
this page.

**Re-checked 2026-09-09, because the whole case for spending it rests on
this:** `run/docs/mapping-custom-domains` still lists ten regions for
domain mappings — `asia-east1`, `asia-northeast1`, `asia-southeast1`,
`europe-north1`, `europe-west1`, `europe-west4`, `us-central1`, `us-east1`,
`us-east4`, `us-west1` — and **europe-west9 is not among them**. Google's
own recommended alternative for the other regions is *"a global external
Application Load Balancer"*. So this line is not an over-build to be
regretted; it is the documented way to put a custom domain in front of
Cloud Run in Paris, and $18.25/mo is its price. The only cheaper path is a
Cloudflare Worker rewriting the `Host` header, which requires reopening
prod ingress from `internal-and-cloud-load-balancing` to `all` — the
`run.app` URL becomes reachable again and the edge rate limit becomes
bypassable unless origin authentication replaces it. **That is now the
design** ([design/infra-cloudflare-front-door.md](design/infra-cloudflare-front-door.md),
approved 2026-09-09): origin authentication replaces it. Steady state with
the front door: ≈$24/month with staging, ≈$13 without; launch week ≈$44.

**2026-10-07 — the resources behind the four rows marked retired are deleted.** The
load balancer (forwarding rules, proxies, URL maps, backend service, NEG,
certificate, address `8.232.126.191`) and the Cloud Armor policy were deleted
between 01:27Z and 02:07Z (compute operation log: the first forwarding
rule at 01:27:31Z, the Cloud Armor policy last at 02:06:46Z); a read-only
listing afterwards shows none of them
([spec §9.4](design/infra-cloudflare-front-door.md)). The expected run-rate is
**≈ $24/month** (≈ $50 − $26.5) — **projected, not yet read**. The check:
Billing → Reports by SKU for the first **whole** day after the deletion,
read once it has settled — never a day still filling in (mind the report's
day boundary: the last deletion landed at ~02:07 UTC): no
`Cloud Load Balancer Forwarding Rule Minimum Global` row, no Cloud Armor rows.
If either still bills, re-run `71-retire-load-balancer.sh`; it reports what
is left. Until that read, ≈ $24 is a projection like the ones this section
was written to correct.

### Rolling back

Full procedure — including the two things it cannot undo — is
**[design/infra-rollback.md](design/infra-rollback.md)**. The tourniquet, when
production is serving something bad and you do not want to wait for a build:

```bash
gcloud run services update-traffic myweli-api --region europe-west9 --to-revisions <previous-revision>=100
```

Six things about that command are worth knowing *before* you need it:

- **It does not move ingress, and since 2026-10-07 that matters.** Ingress is
  a *service*-level annotation in `service.yaml`, not part of a revision, so
  a traffic pin keeps `ingress: all`. The origin gate is what closes the
  direct `run.app` door: `myweli-api-00035-r8x` was the first revision to
  enforce it, `00034` runs it in `log`, and nothing older has it at all. Pin
  to a revision older than `00035` and the direct door is **open** — no
  gate, no per-IP limit — while `api.myweli.com` keeps working through the
  Worker, so nothing looks wrong. With the load balancer gone there is no
  ingress value that closes it again (`internal-and-cloud-load-balancing`
  would shut the Worker out too): pin no further back than `00035`, and fix
  anything older forward
  ([spec §9](design/infra-cloudflare-front-door.md), the 2026-10-07
  rollback correction).

- **It undoes itself.** Both service files commit `traffic: latestRevision:
  true`, and the next `replace` writes that back — so the pin silently stops
  holding at the next deploy. It buys minutes; the fix is a `git revert`. The
  deploy workflow now refuses to lift a pin unless the run says `unpin: yes`.
- **Only `status.traffic[].revisionName` tells you what is serving.** After a
  pin, both `spec.template…image` and `status.latestReadyRevisionName` name the
  revision you rolled *away from*, and they agree with each other.
- **It does not touch the database.** Migrations are forward-only. Rollback is
  safe today, but not because everything is additive — six constraints NARROW
  what the schema accepts (`0009`, `0022`, `0023`, both halves of `0026`, and
  `0049`), and an older image writes rows the database will now reject. Each
  says so on itself: `grep 'rollback-unsafe:'
  backend/lib/src/db/migrations.dart` is the 2am answer. **`0049` is the one
  to watch** — the most recent, and the failure lands on the booking path:
  once it is live, `appointments.currency` is NOT NULL, and an image older
  than `0047` omits it, so **pin no further back than
  `myweli-api-00055-jv2`** (image `d80b430`, the first that writes it) or
  every booking fails with 23502
  ([appointment-currency-stamp.md](design/appointment-currency-stamp.md)
  §3.7).
- **It brings back the publish that skips MyWeli's validation (B0.18).** An
  image older than the validation flips a salon live on the owner's tap, and
  ignores the validation tables. After rolling FORWARD again, run by hand (Cloud
  SQL Studio) `kSalonValidationRollForwardList` from
  `backend/lib/src/db/migrations.dart` — the `active` salons with no
  validated-and-live row — then `kSalonValidationRollForward`, which puts
  those with no row or a refusal in « Salons à valider ». Each is then
  validated or refused in the console (refusing hides it; validating hands
  it back to `draft`, then takes it live); an `approved` one never live is
  finished by « Validation à terminer ». Never a boot step: the decisions
  are the admin's ([salon-go-live-approval.md](design/salon-go-live-approval.md) §9.3).
- **It brings back a profile save that leaves a salon's category column
  behind (B16.1).** An image older than `0050` writes a changed category to
  the document only, so discovery's filter keeps listing that salon under the
  old one; `0050` will not run again after the roll-forward, its id being
  recorded. After rolling FORWARD again, run the read of
  [provider-category-column.md](design/provider-category-column.md) §2.4
  (read-only, salons whose column differs from their document); if one does,
  run `kProviderCategoryFromDocument` from
  `backend/lib/src/db/migrations.dart` by hand (Cloud SQL Studio), on the
  owner's word.
- **It rolls secrets back too, which is usually right and occasionally
  blocking.** The old revision starts a new container and re-resolves *its own*
  pinned versions — the ones it was deployed with, not today's. So a rollback
  undoes a secret change along with the code, which is what you almost always
  want. The exception: if one of those versions has since been **disabled**, the
  old revision cannot start at all, and the rollback fails when you least want
  it to. That is the reason step 7 above is ordered the way it is.

## Phase D — Deploy the web (Vercel)
Project root = `web/`. Env: `API_BASE_URL=https://api.myweli.com` (server-side BFF)
· `NEXT_PUBLIC_API_BASE_URL=https://api.myweli.com` · `NEXT_PUBLIC_SITE_URL=https://myweli.com`
· `NEXT_PUBLIC_MYWELI_WHATSAPP=225…` · `NEXT_PUBLIC_IOS_APP_URL` /
`NEXT_PUBLIC_ANDROID_APP_URL` (after the apps ship). Every variable an operator
sets is listed in `web/.env.example`; the platform- and build-set ones
(`VERCEL_ENV`, `VERCEL_GIT_COMMIT_SHA`, `SENTRY_AUTH_TOKEN`) appear there
commented.

**`NEXT_PUBLIC_CARTO_BASEMAPS_KEY` — NOT set, on purpose, until CARTO requires
keys on vector.** It is the **web** CARTO key (restricted to `myweli.com`,
`www.myweli.com`); its value lives in Secret Manager as
`CARTO_BASEMAPS_WEB_KEY` (project `myweli`, the record). Set, it keys the style
and every CARTO request the maps make — and spends the free tier all keys share
(1 M requests a month) on vector tiles CARTO still serves free keyless, from
every salon page ([map-basemap-key.md](design/map-basemap-key.md) §7). The day
CARTO changes, the `basemap` job of `production-checks.yml` goes red and the
tracking issue names this step: set it in Vercel for **Production only** (a
preview host is not on the key → `403`), from
`gcloud secrets versions access latest --secret=CARTO_BASEMAPS_WEB_KEY --project=myweli`,
then **redeploy** — Next inlines it at build time, so nothing changes until a
new build (spec §9 step 3).

Point `myweli.com` DNS →
Vercel; confirm `WEB_ORIGINS` matches. Verify `/sitemap.xml`, `/robots.txt`,
`/llms.txt`, JSON-LD, `/opengraph-image`, `/logo.svg` (a real raster `logo.png` +
designed OG art can replace the generated ones later).

## Phase E — Deploy the admin (Cloudflare Pages, via GitHub Actions)
The admin is a Flutter-Web SPA that calls `api.myweli.com` **directly** (CORS), so
`WEB_ORIGINS` must include `https://admin.myweli.com` (set in
`infra/gcp/service.yaml`; it is a boot fail-fast, so a deploy that drops it never
serves rather than failing silently in the browser).
- **Build + deploy:** `.github/workflows/deploy-admin.yml` builds
  `lib/main_admin.dart` (`--dart-define=API_BASE_URL=https://api.myweli.com`) and
  deploys to the **Cloudflare Pages** project `myweli-admin`. The run waits for the
  owner's approval on the environment `admin-production`, `main` only. Its two
  secrets, `CLOUDFLARE_API_TOKEN` (Pages:Edit) and `CLOUDFLARE_ACCOUNT_ID`, live
  in that environment and no longer in the repository (2026-12-20).
- **Domain:** in the Pages project → Custom domains → add `admin.myweli.com`
  (Cloudflare auto-creates the DNS record since the zone is on Cloudflare).
- **Restrict:** put **Cloudflare Access** (Zero Trust) in front of the Pages site —
  email-allowlist to your address(es). **All three hostnames, not only the custom
  domain:** the Access application « Myweli Admin » (policy « Admins ») covers
  `admin.myweli.com`, `myweli-admin.pages.dev` and `*.myweli-admin.pages.dev`
  (every deploy's preview address). Until 2026-11-13 it covered the first only,
  and an anonymous `GET https://myweli-admin.pages.dev/main.dart.js` answered
  `200` with the whole console. The API never trusted that origin (its
  preflight answers without `Access-Control-Allow-Origin`), so nothing could
  sign in from there, but the code and its admin routes were public.
  **Re-checked every morning** by the `access` job of
  `.github/workflows/production-checks.yml`, which runs
  `infra/cloudflare/98-verify-console-access.sh`: each hostname at `/` and at
  `/main.dart.js` (the wildcard through the made-up
  `zz-access-probe.myweli-admin.pages.dev`) must redirect an anonymous visitor
  to `https://blue-base-1ad1.cloudflareaccess.com/cdn-cgi/access/login/<that
  host>`. Red opens the alarm issue and names the address, what came back and
  what to do. A `200` means the console is public there: add that hostname
  back to « Myweli Admin » here. For the probe, the hostname to add back is
  the wildcard `*.myweli-admin.pages.dev`, never
  `zz-access-probe.myweli-admin.pages.dev` itself: that name would turn the
  check green with every preview address still public. A `403`, a `5xx` or a
  `404` on another address shows nothing public: look by hand before editing
  Access (a `403` marked `cf-mitigated` is Cloudflare challenging GitHub's
  runner). If the Zero Trust team domain is ever renamed, the script's
  `TEAM_HOST_DEFAULT` needs the new one
  ([design/infra-console-access-check.md](design/infra-console-access-check.md) §5).
  The backend also enforces admin authz +
  the seeded `ADMIN_EMAIL`/`ADMIN_PASSWORD` login, but Access keeps the console
  unreachable to the public.
- **Rotating the admin password is NOT done by changing the secret.**
  `ADMIN_PASSWORD` is **bootstrap only**: `ensureSeedAdmin` is insert-only, so on
  any database that already holds the admin the mounted value is read and
  **discarded**. Changing the secret and redeploying looks like a rotation and
  changes nothing; the boot log prints a `NOTICE` saying so. Rotate with
  `POST /admin/auth/password` (current + new password, ≥12 chars), which also
  revokes every admin refresh token
  ([backend-admin-password-change.md](design/backend-admin-password-change.md)).
  Update the secret afterwards too, so a database bootstrapped from scratch
  later does not come up holding the old password.

### Web rebuild hook (configured 2026-08-21)

The web's `/[slug]` route sets `dynamicParams = false` — the only mechanism that
makes Next serve a real 404 in the served HTML rather than a 44-character blank
shell. Its slug set is therefore fixed at **build** time, so a salon that becomes
publicly listable after the last build would 404 until the next one.

The backend asks Vercel to rebuild on the five status transitions that change
the listable set — publish, republish-on-payment, billing unpublish, account
erasure, admin suspend/restore. (Until 2026-08-25 this read "salon created /
suspended / restored": creation makes a `draft`, which the set excludes, and
the transition that actually grows it — publish — fired nothing.) In-window
events coalesce into one trailing fire per 60 s cooldown, never dropped.
Configuration, all done:

1. Vercel → `myweli` → Settings → Git → **Deploy Hooks**, on the production
   branch.
2. `WEB_DEPLOY_HOOK_URL` in Secret Manager, with
   `roles/secretmanager.secretAccessor` for `myweli-run@`. **Treat it as a
   credential** — anyone holding it can trigger unlimited (paid) builds.
3. Mounted in `infra/gcp/service.yaml`. **Production only**: staging is where
   salons are created and suspended while testing, and a staging event would
   trigger a *production* build. `service_files_test.dart` pins that asymmetry
   and pins that the value comes from Secret Manager rather than a literal.

**Confirmed live, 2026-08-21 — and precisely how far.** POSTing the hook URL
returned `HTTP 201` with a `PENDING` job and Vercel started a production
deployment, so the URL is real and the status matches what the backend logs
(`status=201`). It is mounted on revision `myweli-api-00028-zhs`, and the boot
log carries **no** `WEB_DEPLOY_HOOK_URL` warning — which is what distinguishes
the HTTP notifier from the silent no-op.

**One hop is still unexercised, and saying so is the point.** Nothing has proven
that *Cloud Run reaches Vercel* on a real salon change: production holds zero
salons, so there is nothing to create, suspend or restore. The first real salon
exercises it when **MyWeli validates it** in the admin console (B0.18 —
[salon-go-live-approval.md](design/salon-go-live-approval.md); the owner's
« Demander la mise en ligne » is a request and fires nothing) — success logs
`site_rebuild sent reason=salon.approved status=201`,
and a blocked egress would log `site_rebuild FAILED` while the salon is still
live, because the notifier fails open. A salon validated and once live that
comes back from `draft` — « Marquer payé », or its owner's « Remettre en
ligne » — logs `site_rebuild sent reason=salon.republished status=201`.
`salon.published` is retired: no build since B0.18 emits it, so a log line
carrying it comes from an older image. Two narrow reasons belong to a
rollback's aftermath only: `salon.refused` (MyWeli refused a salon an older
image left live) and `salon.handed_back` (a validation handed such a salon
back to `draft` and could not finish).

**Confirming that last hop:** suspend a salon in the admin console and a deployment
starts in Vercel within seconds; the backend logs
`site_rebuild sent reason=provider.suspend status=201` — reason and status only,
never the URL. **Since B21.2** (network-time-limits.md §13) the server waits 2 s
at most for Vercel, which takes about 8: the usual line is `status=unanswered`,
and `site_rebuild answered … status=201` may follow. A hook Vercel refuses (4xx)
is now `FAILED`, where it read `sent`. An unparseable URL prints a `WARNING` at boot, so a quiet boot log
means it resolved.

Two deliberate behaviours: a **60s per-process cooldown** (rapid changes trigger
one build; a dropped event is safe because the next build reads the current set)
and it **fails open** — an unreachable hook is logged, never propagated, because
the write that triggered it already succeeded. Design:
[backend-web-rebuild-hook.md](design/backend-web-rebuild-hook.md).

## Phase F — Mobile apps
1. **Android — scaffolded ✅ (#3).** Two Gradle flavors: `consumer`
   (`com.myweli.app`, "Myweli") + `pro` (`com.myweli.pro`, "Myweli Pro"). Realign
   the **iOS** bundle ids to match (`com.myweli.app` / `com.myweli.pro`).

   ⚠️ **Measured 2026-07-28 by building both entrypoints, and it is more than a
   rename.** iOS has **no flavour mechanism at all**: one scheme (`Runner`), and
   `PRODUCT_BUNDLE_IDENTIFIER` is **`com.sadreddine.myweli.pro` in all three
   configurations**. So `flutter build ios --target lib/main.dart` — the
   **consumer** app — reports *"Building com.sadreddine.myweli.pro"*, the two
   apps cannot be installed side by side on one device, and the consumer app
   would ship under a `.pro` identifier. Android solves this with
   `productFlavors`; iOS needs the equivalent (a scheme + xcconfig per flavour),
   not a find-and-replace. The test target also still carries Flutter's default
   `com.example.myweli.RunnerTests`. Two App Store listings need two distinct
   ids, so this blocks the iOS half of launch.
2. **Push — real FCM ✅ (2026-07-14).** The `firebase_messaging` adapter,
   foreground display, tap→deep-link (with the pro salon switch), the OS-denied
   re-enable path and the pro notification centre all ship. What remains is
   console work: **§B4** (the two `google-services.json`, the service account,
   the cron, the device smoke test) — and, for iOS, the Apple developer account.
3. Real launcher icons/splash (per flavor); iOS signing (Apple Dev); Android
   signing keystore (`key.properties`, gitignored).
4. Build prod (per flavor). **For a store artifact, never the bare command** —
   it carries neither the Sentry DSN nor the CARTO key, so it builds, ships
   and shows « API KEY REQUIRED » on every map. For a local check or reference
   only: `flutter build appbundle --flavor consumer -t lib/main.dart
   --dart-define=USE_API_BACKEND=true --dart-define=API_BASE_URL=https://api.myweli.com`
   (and `--flavor pro -t lib/main_pro_android.dart`, the Pro app's Android
   entry; `lib/main_pro.dart` for iOS).
   Store artifacts are built by **`tool/release_build.sh <ios|android>
   <consumer|pro>`**, which reads its secrets from Secret Manager (project
   `myweli`, never printed) and refuses to build without them:
   `MOBILE_SENTRY_DSN` and **`CARTO_BASEMAPS_KEY`** — the **app** CARTO key,
   restricted to the two bundle ids / packages (+ release certs); without it
   every map shows « API KEY REQUIRED »
   ([map-basemap-key.md](design/map-basemap-key.md) §9). It exists since
   2026-10-11 and passed the real-key check (spec §10 A). To recreate it, from
   the clipboard, so it never reaches shell history (the script refuses a key
   with a space or tab in it, or not shaped like a CARTO key — letters,
   digits, `_`, `-`, at least 20): `pbpaste | gcloud secrets create
   CARTO_BASEMAPS_KEY --project=myweli --replication-policy=automatic
   --data-file=-`.

   **Since 2026-12-15, Sentry gets the Dart type names and each release's own
   commits** ([store-build-sentry.md](design/store-build-sentry.md)).
   - **`sentry-cli` at build time.** The script now reads each debug file's ID
     with `sentry-cli debug-files check`, a local read with no token. It is not
     on `PATH` on the release Mac, so run the script as
     `SENTRY_CLI=~/.local/sentry-cli/node_modules/@sentry/cli-darwin/bin/sentry-cli
     ./tool/release_build.sh android pro`. Without a usable one, the build is
     refused before any secret is read.
   - **The obfuscation map.** The build writes it to
     `mobile/build/obfuscation/<platform>-<flavour>/`. A missing or malformed
     map, a map found inside the AAB or IPA, or no debug file to pair it with
     refuses the build, and the artifact is renamed `.refused`. The script
     prints one `sentry-cli dart-symbol-map upload` per debug file, and the
     debug IDs the server list must show as `dartsymbolmap`.
   - **The commits.** Each upload a store accepted is recorded as a git tag,
     `store/<platform>/<flavour>/<build>`, pushed on the owner's yes. The
     script prints the two commands at the end. The next build's
     `set-commits` names the range from the previous tag of the same app and
     platform, plus the `commitCount` the server must show (100 at most:
     Sentry keeps the newest 100). With no earlier
     tag, it prints no `set-commits`, because a single commit is what gave
     build 956 0 commits. A commit already tagged for that app and platform
     is refused.
5. Store listings + privacy policy; submit to App Store + Play.
6. Set `NEXT_PUBLIC_IOS_APP_URL` / `NEXT_PUBLIC_ANDROID_APP_URL` on the web.

## Phase G — Go-live checklist

> **What CI now proves for free, and what still needs the paid pass (Q1).**
> The first four links of the chain below — discovery → provider page → booking
> → pro accepts — are asserted on **every PR** by the funnel e2e, against the
> AOT binary on real Postgres (`backend/tool/smoke/funnel_smoke_test.dart`). So
> arriving here, those are regressions rather than unknowns.
> **Still manual and still paid, every one of them because it needs an account:**
> real OTP **SMS**, **WhatsApp** confirmation, the **reminder cron**, **R2**
> photo upload, and **push**. Q1 deliberately touches none of them — no SMS is
> ever sent, at $0.49/segment.

End-to-end on prod: discovery → provider page → booking + **real OTP SMS** → pro
accepts → **WhatsApp confirmation** → **reminder cron** → **R2 photo upload** →
**push**. Plus: Postgres backups, monitoring/logs/uptime alerts (Sentry), DNS/SSL,
verify the API's rate-limits + security headers, and **make the GitHub repo private
again** with a small Actions spending limit (or accept the monthly quota).

---

## Effacer un compte Pro sur demande au support (B0.25, decision 148)

> **Approved by the owner as written on 2026-11-14 (decision 148)**, after the two admin routes were
> deployed (`d3d47c0`, revision `myweli-api-00052-94d`) and read back signed in. Copied byte for byte from
> [admin-pro-account-erase.md](design/admin-pro-account-erase.md) §10, which keeps the approved text as its
> record. **This copy is the one to follow, and the one to change**, on the owner's yes. « §10.1 », « §10.2 »
> and « §10.3 » below are this section's parts; every other « § » is that spec's. The French replies
> (10.3) are copied from here, never retyped. The two « Once » checks of 10.1 are done (2026-11-15 to
> 2026-11-17). **Changed on 2026-11-17, in the records PR the owner asked for:** the « Sent from » rule
> and the support mailbox (10.1, step 1), the proof's (c) now required, the case record's header line.
> **Changed on 2026-12-21, on the owner's yes (decision 349):** step 3 of 10.2 says the salon list also
> carries each owner's address and phone. Its commands do not change.
> **Changed on 2026-12-22, with B20.3:** step 8 (c) says what the salon's read still carries. Its command does
> not change. **A client account has its own procedure, the next section**; the two never share a case.

### 10.1 Rules
- **Who.** The owner, the only admin. Claude may draft a reply or a case summary **from the account id
  and the outcome only**; nobody pastes the person's address, name or messages into a Claude session.
- **Where.** Steps 2–8 in a separate terminal app (Terminal or iTerm), **not** the Claude app's terminal
  panel, which a Claude session can read. Clear its scrollback after each lookup (steps 3 and 5) and at
  the end.
- **Nothing in a command's arguments.** A separate terminal hides the screen, not the processes: while a
  command runs, `ps -axww` shows its arguments to every process of the same macOS user, a Claude session
  on the same Mac included. So the token and the person's address are never in one. The token goes as a
  header that curl reads from a builtin through process substitution (`adm`, step 2:
  `-H @<(printf …)`, curl ≥ 7.55); the address goes into `jq` through a pipe
  (`printf '%s' "$EM" | jq -Rs …`); every authenticated call goes through `adm`, never a hand-typed
  `-H "authorization: Bearer $TOKEN"`. None of the values is exported, since `ps -E` shows a process's
  environment too. Checked on this Mac on 2026-11-14 against a local listener with dummy values: the old
  form's token was in `curl`'s arguments and the address in `jq`'s, and the forms below show neither and
  send the same request.
- **Escalate** (used below): the case leaves these steps; the owner decides it by hand and writes the
  decision, and why, in the case record. Nothing is erased on an escalated case without that line, and
  T0's « au plus tard dans 14 jours » still holds.
- **Two values per case.** `CASE` (`MWP-` + 6 random characters, not secret, in every subject) and `CODE`
  (8 random characters, fresh per case, never derived from `CASE`, written only in T1 and the case
  record), each made in that terminal, never typed by hand:
  ```zsh
  echo "MWP-$(LC_ALL=C tr -dc 'A-HJ-NP-Z2-9' </dev/urandom | head -c 6)"   # CASE
  LC_ALL=C tr -dc 'A-HJ-NP-Z2-9' </dev/urandom | head -c 8; echo            # CODE
  ```
- **Who receives what.** Every message is a **new** message, never « Répondre », so a `Reply-To:` is never
  used. The challenge (T1) goes only to the address **stored on the account**, read from the lookup, never
  to the sender's. The acknowledgement (T0) and a « could not verify » (T4) or « no account » (T5) answer
  go to the sender's address, as new messages; T2 and T3 go to the stored address.
- **Sent from.** Every message, T0 to T5, leaves from the « MyWeli Support » mailbox as
  `support@myweli.com`, never from the owner's own address: check the **From** line before sending. The
  case's thread, its « Suppressions Pro » folder and the sent copies stay in that mailbox. Since
  2026-11-17 `support@myweli.com` is a Microsoft 365 shared mailbox, which the owner opens as a member
  (Full Access and Send As); until then it was an extra address on the owner's own mailbox, so answers
  left from the owner's address.
- **No account oracle.** Steps 1–4 run the same day. When the sender's own address is the only thing
  given: T1 to it if it holds an account, else T5. When the person names another address, or a salon:
  T1 goes to the stored address if an account is found, and nothing goes anywhere if none is; either way
  the sender's next message is T4, 14 days after the request that named it (T0's day when it was the
  first), unless the stored address has confirmed by then (T2 then closes the case). Neither the reply
  nor its timing tells the sender whether an account, or a hidden salon, exists.
- **The proof** needs all three: (a) the reply's `From:` is the lookup's `email`, compared
  case-insensitively; (b) it is in T1's thread and carries `CODE` and CONFIRMER, within 14 days of T1;
  (c) its `Authentication-Results` header, readable in Outlook since 2026-11-17 (« Once », below), shows
  `dmarc=pass` or `compauth=pass` **for that address's domain**. (b) alone says nothing about the sender: Outlook groups
  messages by subject, and `CASE`, in T0's subject, reached the sender. A reply that misses (a) or (b) is
  not a proof, and the window keeps running. Header results: `fail` → the case is marked forged, nothing
  is erased, and the sender gets T4 when the window closes; `none`, `softfail`, `bestguesspass`, or no
  result for that domain → escalate. **No phone callback.** A person who lost the stored mailbox gets
  T4, and nothing is erased. **Accepted:** whoever can read the stored mailbox (for example a salon inbox
  shared with staff) can confirm.
- **Delays** (the owner's call; no legal deadline claimed): a first reply (T0) within 2 business days;
  every sender hears from us within 14 days of T0, as T0 says; the deletion done within 30 days of the
  confirmation, or, on T3's suspension path, within 30 days of the last appointment.
- **The case record.** Kept by the owner outside the mailbox, **never in git**, with no name and no address:
  `CASE`, dates, the account id, the path (no sign-in / access removed), the proof (« CODE confirmé dans le
  fil de T1 le …, depuis l’adresse enregistrée — en-tête : pass »), the owner's yes, the
  outcome, the audit row's time. How long the mailbox thread is kept stays the owner's to decide; T1 and
  T2 tell the person that the thread stays.
- **Once, before the first case — done, 2026-11-15 to 2026-11-17** (owner-reported: Apple's developer
  account and Outlook are not readable from here):
  - **Apple's relay.** In Certificates, Identifiers & Profiles → Services → Sign in with Apple for Email
    Communication, the Email Sources are the domains `myweli.com` (Microsoft 365: `support@` and every
    other `@myweli.com` mailbox) and `send.myweli.com` (Resend's return address for the backend's
    `no-reply@myweli.com`), and no single address. Both passed Apple's SPF check on 2026-11-15. On
    2026-11-17 a new message from `support@myweli.com` reached the owner's own MyWeli hidden address,
    once before the shared mailbox existed and once from it. Apple's rule: the return address's domain
    is registered and passes SPF, or the DKIM domain equals the `From:` domain and is registered
    ([Apple's help](https://developer.apple.com/help/account/capabilities/configure-private-email-relay-service/)).
    Read in public DNS on 2026-11-17: `myweli.com`'s SPF reaches Microsoft through
    `include:secureserver.net`, `send.myweli.com`'s is `include:amazonses.com`, and Resend signs as
    `myweli.com` (`resend._domainkey`). **A new sending service or sending domain is registered there
    before its first message**, or Apple bounces what it sends to hidden addresses; leave Apple's bounce
    notices on (that page's Settings).
  - **The header.** `Authentication-Results` is readable in Outlook: a message from an outside address
    showed a pass (2026-11-17). UNVERIFIED: a reply that comes back through Apple's relay; if its header
    shows no pass for the relay's domain, the case escalates, and nothing is erased.
  - **The mailbox.** Mail to `support@myweli.com` lands in « MyWeli Support » and no longer in the
    owner's mailbox; a new message and a reply both left as `support@myweli.com`, and their copies are
    in its Sent Items (2026-11-17).

### 10.2 Steps
1. **Receive.** Open a case and make `CASE` (§10.1). Move the thread into the « Suppressions Pro » folder
   of the « MyWeli Support » mailbox (created there the first time).
   Within 2 business days, send **T0** to the sender's address, as a new message. It never says whether
   an account exists. Steps 2–4 follow the same day.
2. **Sign in as admin** (zsh; nothing echoed, nothing in the history; the password never in a command's
   arguments: `printf` is a builtin, so it reaches `jq` through a pipe; stop unless « OK: signed in »;
   the token lasts about 15 minutes; `adm` is `curl` with the token as a header it reads from a builtin,
   so the token is never in an argument either, §10.1):
   ```zsh
   API=https://api.myweli.com
   read -r 'AE?Admin e-mail: '; read -rs 'AP?Admin password: '; echo
   TOKEN=$(printf '%s' "$AP" | jq -Rs --arg e "$AE" '{email:$e,password:.}' \
     | curl -sS -X POST "$API/admin/auth/login" -H 'content-type: application/json' --data @- \
     | jq -r '.accessToken // empty'); unset AP
   [[ -n $TOKEN ]] && echo 'OK: signed in' || echo 'STOP: sign-in failed'
   adm() { curl -sS -H @<(printf 'authorization: Bearer %s\n' "$TOKEN") "$@"; }
   ```
3. **Locate** by the sender's address, or one the person names:
   ```zsh
   read -r 'EM?Address to look up: '
   printf '%s' "$EM" | jq -Rs '{email:.}' | adm -X POST "$API/admin/provider-accounts/lookup" \
     -H 'content-type: application/json' --data @- | jq .
   ```
   By a salon name, each read through `adm` and filtered, never printed whole (the validation view carries
   the owner's name, phone, contact and KYC status, and the salon's address, phone and pin,
   `backend/lib/src/validation/salon_validation_service.dart:370-437`; the list also carries each owner's
   address and phone, since B20.1):
   `adm "$API/admin/providers?q=…" | jq '.items[] | {id, name, status}'` → the salon →
   `adm "$API/admin/salons/<id>/validation" | jq '.owner | {accountId, email}'` → this lookup on that
   `email`. The case record takes what it needs; then clear the scrollback.
   **Stop:**
   - the sender's own address is the only thing given, and it holds no account → T5;
   - another address or a salon named → §10.1's « no account oracle »: T1 only if an account is found,
     and T4 to the sender on day 14 whatever was found, a salon name matching nothing included;
   - by a salon name: the validation view shows one active owner only (`activeOwnersOf`, the earliest
     invited, `backend/lib/src/access/membership_repository.dart:125-129`), so a requester who says they
     are not that owner (a member, or one of several owners) → escalate, and no T1 to the owner shown;
   - `revue@myweli.test`, an account with no e-mail, or a member asking for the salon's own data → escalate.
4. **Challenge.** Make `CODE` (§10.1); send **T1** as a new message to the lookup's `email`. Only §10.1's
   proof counts. No proof within 14 days → T4 to the sender, close; a `fail` header → marked forged, T4
   when the window closes; `none`, `softfail` or `bestguesspass` → escalate.
5. **The owner's yes,** right before step 6: sign in again (step 2) and look the stored address up again
   (step 3), since the token lasts minutes and the owned salons may have changed since the challenge.
   The case record lists the owned salons and their status from **this** lookup (then clear the
   scrollback), and gains « Oui — <date> — <accountId> — CODE confirmé dans le fil de T1 le <date>, depuis
   l’adresse enregistrée — en-tête : pass | non lisible ». Without it, no step 6.
6. **Run:**
   ```zsh
   read -r 'ID?Account id: '; read -r 'RS?Reason (support_no_sign_in | support_access_removed): '
   read -r 'CR?Case reference (MWP-XXXXXX): '
   if [[ -z $TOKEN || -z $ID || -z $EM || -z $RS || -z $CR ]]; then echo 'STOP: a value is empty'; else
     printf '%s' "$EM" | jq -Rs --arg r "$RS" --arg c "$CR" '{confirmEmail:., reason:$r, caseRef:$c}' \
       | adm -o /dev/stderr -w '%{http_code}\n' -X DELETE "$API/admin/provider-accounts/$ID/erase" \
         -H 'content-type: application/json' --data @-
   fi
   ```
   **204** → step 8. **401** → the token expired: step 2, then step 6 again. **409 `future_bookings`** →
   T3; on the owner's yes, the admin suspension (`provider.suspend`, no free-text reason) hides the salon
   from discovery, refuses new bookings and starts the website rebuild
   (`backend/lib/src/admin/admin_provider_service.dart:100-110`); run again after the last appointment,
   within 30 days of it. **409 `confirmation_mismatch`** → back to step 3. **403 `demo_account_locked`** →
   stop. **404** → gone already, or a wrong id: look up again. **400** → fix the value. **5xx** → step 7.
7. **After a 5xx,** run the lookup. Still there → retry later (the method converges). 404 → erased **with no
   audit row**: the case record says « effacé ; 5xx à HH:MM ; aucune ligne d’audit ». A retry cannot
   re-fire the website rebuild once the salons read `draft` (`:144-148`); step 8 (f) checks the page.
8. **Read back:** (a) the same DELETE → 404; (b) the lookup → 404; (c) each owned salon,
   `adm "$API/admin/providers/<id>" | jq '{slug, status, phoneNumber, address, whatsapp, latitude, longitude, depositRequired}'`
   (never unfiltered: it carries the names of the salon's clients, in `bookings` and in `recentAppointments`;
   their phone numbers too on a server older than B20.3,
   [admin-clients-page-erase.md](design/admin-clients-page-erase.md) §3.8) → `draft`, phone and address empty, the pin
   null once B0.22 is live, deposit off, and the `slug` (f) needs: the salon row and its slug outlive the
   erase, and no other read in these steps gives it; (d)
   `adm "$API/admin/audit?action=provider_account.erase&pageSize=5"`
   → one row with that id, code and `caseRef`, no e-mail (none in step 7's case); (e) public
   `GET $API/providers/<id>` → 404; (f) after about 5 minutes, `https://myweli.com/<slug>`, with (c)'s
   `slug` → 404 (prebuilt pages, `revalidate = 300`, `web/app/[slug]/page.tsx:33`; still there after 10
   minutes → record it, check after the next build). Not observable here: the KYC objects, the Apple
   revoke, the device tokens. Then `unset TOKEN EM ID RS CR AE; unfunction adm` and clear the scrollback.
9. **Reply** with **T2**, a new message to the stored address, once (f) has passed for each owned salon,
   or with T2's « sous peu » sentence for a salon still served (§10.3). **Close** the case record. In the
   repo, only a dated count (« n effacements Pro sur demande au support le … »), no name, no address.

### 10.3 The replies — approved as written 2026-11-14 (decision 147)

French, vouvoiement. The sendable text (the `>` lines) already holds a non-breaking space (U+00A0,
invisible here) before `: ; ? !` and inside « », as the five pages write it: copy it from this file,
never retype it. `{…}` marks a value or a paragraph to fill; the notes under a template are for the owner
and are never sent. `{CASE}` may appear anywhere, `{CODE}` only in T1. The pin sentence holds once B0.22
is live and its O1 settled, which §9 precedes.

**T0 — Accusé de réception** (approved 2026-11-14, decision 147; to the sender's address)
> Objet : Votre demande de suppression de compte MyWeli Pro — réf. {CASE}
>
> Bonjour,
>
> Nous avons bien reçu votre demande de suppression de compte MyWeli Pro. Pour protéger les comptes de nos utilisateurs, nous vérifions d’abord qu’elle vient bien du titulaire du compte. Vous aurez une réponse de notre part au plus tard dans 14 jours. Rien n’est supprimé sans cette vérification.
>
> L’équipe MyWeli

**T1 — Confirmation, à l’adresse enregistrée sur le compte** (approved 2026-11-14, decision 147)
> Objet : Confirmez la suppression de votre compte MyWeli Pro — réf. {CASE}
>
> Bonjour,
>
> Nous avons reçu une demande de suppression du compte MyWeli Pro associé à cette adresse e-mail. Si elle vient de vous, répondez à ce message depuis cette adresse, en y recopiant le code de confirmation {CODE} et le mot CONFIRMER. Ce code n’est envoyé qu’à cette adresse. Ne le communiquez à personne d’autre, pas même à quelqu’un qui dirait travailler pour MyWeli : recopiez-le seulement dans votre réponse à ce message. Sans réponse de votre part dans les 14 jours, la demande est close et rien n’est supprimé.
>
> La suppression est définitive. Votre compte (votre nom, votre adresse e-mail, le lien avec votre compte Google ou Apple), vos sessions, votre place dans chaque équipe et les identifiants de vos appareils sont supprimés. Si vous êtes propriétaire d’un salon, il est retiré du public ; ses numéros de téléphone, WhatsApp et Mobile Money, son adresse et son point sur la carte sont effacés. Tant qu’un rendez-vous confirmé ou en attente est à venir dans ce salon, la suppression est refusée. Après votre confirmation, nous supprimons votre compte au plus tard sous 30 jours, si aucun rendez-vous n’est alors à venir dans un salon dont vous êtes propriétaire. Nos échanges au sujet de cette demande restent dans notre messagerie.
>
> {LIEN}
>
> Si vous n’avez rien demandé, ignorez ce message : votre compte reste tel quel.
>
> L’équipe MyWeli

*Notes, not sent.* `{LIEN}`, once S1 is live (check its date before sending):
> Ce qui est supprimé et ce qui est conservé est décrit ici : https://myweli.com/pro/suppression-compte

Before S1, only once B0.23 has merged:
> Ce qui est supprimé et ce qui est conservé est décrit ici : https://myweli.com/politique-confidentialite

Before both, that paragraph is left out.

**T2 — Suppression faite** (approved 2026-11-14, decision 147; to the stored address)
> Objet : Votre compte MyWeli Pro est supprimé — réf. {CASE}
>
> Bonjour,
>
> Comme vous l’avez demandé et confirmé, nous avons supprimé votre compte MyWeli Pro le {date}. Toutes vos sessions sont fermées, dans l’application comme sur le web. {SALON}
>
> Nos échanges au sujet de cette demande restent dans notre messagerie.
>
> {LIEN}
>
> Ce message clôt votre demande.
>
> L’équipe MyWeli

*Notes, not sent.* `{SALON}`, one sentence per owned salon, nothing for an account that owned none; once
step 8 (f) has passed for it:
> Le salon {nom du salon} est retiré du public.

while step 8 (f) still finds its page:
> Le salon {nom du salon} sera retiré du public sous peu.

`{LIEN}`, under T1's conditions, with T1's link; left out before both:
> Ce que nous conservons, et combien de temps, est décrit ici : {le même lien que T1}

**T3 — Refus : rendez-vous à venir** (approved 2026-11-14, decision 147; to the stored address)
> Objet : Votre demande de suppression — rendez-vous à venir — réf. {CASE}
>
> Bonjour,
>
> Nous n’avons pas pu supprimer votre compte : un rendez-vous confirmé ou en attente est encore à venir dans un salon dont vous êtes propriétaire. Nous ne voulons pas annuler d’office les réservations de vos clients. Terminez ou annulez ces rendez-vous, puis répondez à ce message : nous ferons alors la suppression.
>
> {SUSPENDRE}
>
> L’équipe MyWeli

*Notes, not sent.* `{SUSPENDRE}`, only if the person cannot open their agenda; otherwise left out:
> Nous pouvons suspendre le salon : il est retiré du public et ne reçoit plus de nouvelles réservations. Nous ferons ensuite la suppression après le dernier rendez-vous prévu, le {date}, au plus tard 30 jours après cette date. Répondez « SUSPENDRE » si vous le souhaitez.

**T4 — Vérification impossible** (approved 2026-11-14, decision 147; to the sender's address; never says whether an account exists)
> Objet : Votre demande de suppression de compte MyWeli Pro — réf. {CASE}
>
> Bonjour,
>
> Nous n’avons pas pu vérifier que cette demande vient du titulaire du compte. Pour protéger les comptes de nos utilisateurs, nous ne supprimons aucun compte sans cette vérification.
>
> {SUITE}
>
> L’équipe MyWeli

*Notes, not sent.* `{SUITE}` follows what the person wrote, never what the lookup found. (a) They say
their access to a salon's team was removed:
> Si vous retrouvez l’accès à l’adresse e-mail de votre compte, écrivez-nous depuis cette adresse : nous vous répondrons pour confirmer la suppression.

(b) Every other case:
> Si vous retrouvez l’accès à l’adresse e-mail de votre compte, vous pouvez le supprimer vous-même : sur myweli.com, connectez-vous à l’Espace Pro avec « Continuer avec e-mail » (nous envoyons un code à 6 chiffres à cette adresse), puis ouvrez Profil et choisissez « Supprimer mon compte ».

and, after (b), only once S1 is live (check its date before sending):
> Le détail : https://myweli.com/pro/suppression-compte

**T5 — Aucun compte Pro à cette adresse** (approved 2026-11-14, decision 147; to the sender's address; only when the sender's own address is the only thing given, §10.1)
> Objet : Votre demande de suppression de compte MyWeli Pro — réf. {CASE}
>
> Bonjour,
>
> Aucun compte MyWeli Pro n’est associé à l’adresse depuis laquelle vous nous écrivez. Si votre compte utilise une autre adresse, écrivez-nous depuis celle-ci. Si vous vous étiez connecté avec Apple en masquant votre adresse, votre compte utilise une adresse fournie par Apple, depuis laquelle vous ne pouvez pas nous écrire : connectez-vous avec Apple dans l’application MyWeli Pro ou sur myweli.com, puis supprimez votre compte depuis Profil ; si vous n’y parvenez pas, répondez à ce message en indiquant le nom du salon. Si vous avez un compte client MyWeli, il se supprime depuis une autre page : https://myweli.com/suppression-compte
>
> L’équipe MyWeli

---

## Effacer un compte client sur demande au support (B20.3, decision 413)

> **Approved by the owner on 2026-12-22 (decision 413).** Copied by script from
> [admin-clients-page-erase.md](design/admin-clients-page-erase.md) §10, which keeps the approved text as its
> record and says in its §10.5 what differs from the Pro procedure. **This copy is the one to follow, and the one
> to change**, on the owner's yes. « spec § » below is that document. The replies are copied from here, never
> retyped. « Client: rules » to « Client: a test account of ours » keep the Pro section's step numbers and reply
> names, so that one habit serves both.
>
> **When it can start.** The button needs B20.3's console and B20.3's server, both live and read back (spec §9).
> **Neither was deployed when this was copied.** Until both are, a request that arrives gets T0 and T1 as usual,
> and waits: the 30 days leave room for it.
>
> **Two words.** The console and this procedure say **erase** (« Effacer »). The replies say « suppression »,
> because the site and the app say « Supprimer mon compte » to the person.

### Client: rules

- **Who.** The owner, the only admin. Claude may draft a reply or a case summary **from the account
  id and the outcome only**. Nobody pastes the person's address, name, number or messages into a
  Claude session, and no picture of a client's page goes into one.
- **Where.** The console, `admin.myweli.com`, in a browser window where no Claude session acts:
  **not** the Claude app's own browser pane, **not** a tab open to Claude in Chrome, and not while a
  session controls the screen. All three can read what the page shows. A separate terminal app is
  used for one thing, making the two values below; it never sees an address.
- **The clipboard.** « Copier l’e-mail » puts the address where any program of the same macOS user
  can read it, a Claude session on that Mac included. Copy it when the message is ready to receive
  it, then copy something else.
- **Never by hand.** The erase is the console's button. It is never a command typed in a terminal,
  because the route now takes the admin's password, and never SQL. If the console is down, the case
  waits.
- **Escalate** (used below): the case leaves these steps. The owner decides it by hand and writes the
  decision, and why, in the case record. Nothing is erased on an escalated case without that line,
  and T0's « au plus tard dans 14 jours » still holds. Escalating never opens a way around the
  server's refusals: it has none.
- **Two values per case.** `CASE` (`MWC-` + 6 random characters, not secret, in every subject) and
  `CODE` (8 random characters, fresh per case, never derived from `CASE`, written only in T1 and the
  case record), each made in that terminal, never typed by hand:
  ```zsh
  echo "MWC-$(LC_ALL=C tr -dc 'A-HJ-NP-Z2-9' </dev/urandom | head -c 6)"   # CASE
  LC_ALL=C tr -dc 'A-HJ-NP-Z2-9' </dev/urandom | head -c 8; echo           # CODE
  ```
  `MWP-` stays the Pro procedure's prefix. The server refuses an `MWP-` number on a client's erase,
  and the other way round.
- **Who receives what.** Every message is a **new** message, never « Répondre », so a `Reply-To:` is
  never used. The challenge (T1) goes only to the address **stored on the account**, read from the
  lookup, never to the sender's. The acknowledgement (T0) and a « could not verify » (T4) or « no
  account » (T5) answer go to the sender's address, as new messages; T2 and T3 go to the stored
  address.
- **Sent from.** Every message, T0 to T5, leaves from the « MyWeli Support » mailbox as
  `support@myweli.com`, never from the owner's own address: check the **From** line before sending.
  The case's thread, its « Suppressions clients » folder and the sent copies stay in that mailbox.
- **What locates an account.** An exact e-mail address, and nothing else. A name, a phone number, a
  salon or a booking date given by the sender is never looked up to find an account: an account's
  number is not proven, and a name fits several people. It also changes no reply. **Never type the person's
  name or number in « Clients »'s search, before or after the erase:** the host's request log keeps what is
  searched there for 30 days (spec §6.6).
- **No account oracle.** Steps 1 to 4 run the same day. When the sender's own address is the only
  address given, the answer goes to it the same day: T1 if an account holds it proven, T4's second text
  if one holds it unproven, else T5. When the person names another address: T1
  goes to the stored address if an account is found and that address is proven, and nothing goes anywhere
  otherwise; either way the sender's next message is T4's first text, 14 days after the request that named it (T0's day when it was the
  first), unless the stored address has confirmed by then (T2 then closes the case). When another
  address is named, neither the reply nor its timing tells the sender whether an account exists, is
  suspended, or has a dispute. **Accepted:** the answer to the sender's own address does say whether an
  account carries it. It goes to that mailbox alone, so only someone who already reads it learns that; it
  says nothing else about the account.
- **The proof** needs all three: (a) the reply's `From:` is the address the lookup shows, compared
  without regard to case; (b) it is in T1's thread and carries `CODE` and CONFIRMER, within 14 days
  of T1; (c) its `Authentication-Results` header shows `dmarc=pass` or `compauth=pass` **for that
  address's domain**. (b) alone says nothing about the sender: Outlook groups messages by subject,
  and `CASE`, in T0's subject, reached the sender. A reply that misses (a) or (b) is not a proof, and
  the window keeps running. Header results: `fail` → the case is marked forged, nothing is erased,
  and the sender gets T4 when the window closes; `none`, `softfail`, `bestguesspass`, or no result
  for that domain → escalate. **No phone callback.** A person who lost the stored mailbox gets T4,
  and nothing is erased. **Accepted:** whoever can read the stored mailbox, a relative for example,
  can confirm.
- **An address that was never proven proves nothing.** The lookup and the client's page say
  « Adresse non vérifiée » when the account holds an address nobody confirmed. Its holder may be a
  stranger to the account. No T1 goes to it, and the server refuses the erase for a request. The sender
  gets T4: its second text the same day when that address is the sender's own and the only one given, its
  first text on day 14 when another address was named. **The second text never offers the e-mail code**:
  signing in with a code at such an address does not open the account. It takes the address off it and
  opens a new, empty one (`backend/lib/src/db/postgres_auth_repository.dart:165-182`, `:204-216`). The person
  would delete the empty one, believe it done, and leave the real account alive with no address, which the
  console can then never erase. The first text cannot say so without telling that an account was found, so
  it asks everyone to check, before deleting, that they are in the right account.
- **Delays** (the owner's call; no legal deadline claimed): a first reply (T0) within 2 business
  days; every sender hears from us within 14 days of T0, as T0 says; the deletion done within 30 days
  of the confirmation. When T3 was sent, within 30 days of what it waited for: the person's answer
  that the bookings are cancelled, the last booking's date, or the dispute's resolution; of the last of
  them when it waited for both.
- **A dispute is judged for itself.** It is never resolved early to let an erase through, and never
  kept open to delay one.
- **The case record.** Kept by the owner outside the mailbox, **never in git**, with no name, no
  address and no number: `CASE`, dates, the account id, why the person writes (cannot sign in / other),
  the proof (« CODE confirmé dans le fil de T1 le …, depuis l’adresse enregistrée — en-tête : pass »),
  the owner's yes, the outcome, the time of the line in « Journal ». How long the mailbox thread is
  kept stays the owner's to decide; T1 and T2 tell the person that the thread stays.
- **Once, before the first case:**
  - the « Suppressions clients » folder exists in the « MyWeli Support » mailbox;
  - the backend, then the console, are live and read back (spec §9);
  - the published text says that an open dispute makes a deletion wait (spec §11, question 411). Until it
    does, a request that meets an open dispute is escalated and neither of T3's two variants that name a
    « réclamation » is sent;
  - nothing to redo for Apple's relay, the readable header and the mailbox itself: the three checks
    were done for the Pro procedure from 2026-11-15 to 2026-11-17 on the same mailbox and the same
    domains (the Pro section's 10.1, « Once »). What they left open stays open here: nobody has seen
    the header of a reply that comes back **through** Apple's relay. If it shows no pass for the
    relay's domain, the case escalates.

### Client: steps

1. **Receive.** Open a case and make `CASE`. Move the thread into the « Suppressions clients » folder.
   Within 2 business days, send **T0** to the sender's address, as a new message. It never says
   whether an account exists. Steps 2 to 4 follow the same day.

   **Which account?** « Mon compte » can mean a client account, a Pro account, or both. A request that
   speaks of a salon the person runs, or of MyWeli Pro, follows the Pro procedure. One that does not
   say is a client case; if « Trouver par e-mail » on « Salons » also finds a Pro account at that
   address, open a second case under the Pro procedure, with its own `MWP-` number, its own code and
   its own T1. One confirmation never erases two accounts.
2. **Open the console** in a window that respects « Where », and sign in. The session ends after 30
   minutes without use and after 12 hours in any case
   (`backend/lib/src/auth/auth_repository.dart:120-124`).
3. **Locate.** « Clients » → « Trouver par e-mail » → the sender's address, or the one the person
   names. The result shows the stored address, whether it is verified, the account's date and its
   marks; it shows no name. « Ouvrir la fiche » opens the client's page: write its account id, the
   last part of the page's web address, in the case record.

   **Stop:**
   - the sender's own address is the only address given, and it holds no account → **T5**, close;
   - another address is named → « No account oracle »: T1 only if an account is found, and T4 to the
     sender on day 14 whatever was found;
   - « Adresse non vérifiée » → no T1. The sender's own address, and the only one given: **T4**, second
     text, the same day, close. Another address named: T4, first text, on day 14;
   - « Compte de revue » → stop and escalate. Nobody writes from that address: it receives no mail;
   - the writer says they are not the holder (a parent for a child, a relative of someone who died, a
     salon about its client) → escalate, and no T1;
   - the person asks to remove what a salon entered itself (a booking taken at the counter, a card
     with their name) → this is not their account. `/suppression-compte` sends them to support for it
     (`web/app/suppression-compte/page.tsx:192-197`) and no button does it → escalate;
   - the person asks for a copy of their data first → escalate. This procedure gives none, no data leaves
     before « The proof », and no message is written for it here: the owner words the answer when the case
     comes. Someone who can sign in finds the export on the page that T1 and T4 link to
     (`web/app/suppression-compte/page.tsx:100-104`).
4. **Challenge.** Make `CODE`. Send **T1** as a new message to the address the lookup shows. Only
   « The proof » counts. No proof within 14 days → **T4** to the sender, close. A `fail` header →
   marked forged, T4 when the window closes. `none`, `softfail` or `bestguesspass` → escalate.
5. **The owner's yes,** right before step 6. Find the account again with « Trouver par e-mail » and
   open its page: the bookings, the disputes and the address may have changed since the challenge.
   Check, in this order:
   - the account id is the one of the case record, and the stored address is still the one T1 went to.
     Another address, or no account → escalate;
   - « À venir » lists a booking **and** « Litiges en cours » is there → no erase now: send **T3**, third
     variant;
   - « À venir » alone → no erase now: send **T3**, bookings variant;
   - « Litiges en cours » alone → no erase now: send **T3**, dispute variant;
   - a booking carries « Litige résolu » → **the erase goes on.** Its deposit proof is destroyed and the
     dispute's texts stay (spec §6.5); note it in the case record. It is never a reason to wait: T1 gave the person
     two, a booking to come and an open « réclamation », and decision 394 has no third. The page marks only the
     bookings it shows, 20 a section; an older resolved dispute is not seen from here (spec §12).

   The case record gains « Oui — <date> — <account id> — CODE confirmé dans le fil de T1 le <date>,
   depuis l’adresse enregistrée — en-tête : pass ». Without it, no step 6.
6. **Run.** On the page, « Effacer le compte ». Choose « Demande vérifiée du client », type the case
   number, type the account's address in full, type the admin password, press « Effacer
   définitivement ». Once. What the console says, and what to do:

   | The console says | Then |
   |---|---|
   | « Compte effacé » | step 8 |
   | « Ce compte n’existe plus : il est effacé. » | step 8. No line of this case in « Journal » means that the person deleted the account in the meantime |
   | an upcoming booking blocks it | T3, bookings variant; the third variant when « Litiges en cours » is on the page too: the server names the bookings first, and only them |
   | an open dispute blocks it | T3, dispute variant |
   | « Ce n’est pas l’adresse de ce compte. » | read the page again. A slip: type it again. Another address than T1's: stop, back to step 5 |
   | the address is not verified | stop: no T1 should have left. Escalate |
   | « Mot de passe incorrect. … » | type it again. The fifth error in a row blocks **the sign-in too** for 15 minutes (`backend/lib/src/auth/login_throttle.dart:25-26`) |
   | « Trop de tentatives. Réessayez plus tard. » | wait 15 minutes, then step 5 |
   | « Service momentanément indisponible. Réessayez dans un instant. » | nothing was erased: the password could not be checked. Wait a moment, type the password again and confirm |
   | « Pas de connexion. Réessayez. » or « Une erreur est survenue. Réessayez. » | nothing was erased: the session could not be renewed, and the erase never started. Check the connection, type the password again and confirm |
   | « Données invalides. » | nothing was erased. Read the four fields again; the same answer twice → stop, and give Claude the sentence, nothing else |
   | « Pas de réponse, et le compte existe encore. … » or « Pas de réponse. Le compte est peut-être effacé. … » | step 7 |
   | the sign-in page: the session ended during the erase | sign in again. A bar says how it ended (spec §2.16, S83); then step 7 |
   | a bar about « la fiche que vous avez quittée » | the page was left during the erase. « a abouti » → step 8; « n’a pas abouti » → step 5; « sans réponse » → step 7 |
   | « Effacer le compte » is disabled | the line above the button says why (spec §2.10). No address on the account, or the review account → escalate |
7. **After no answer,** a server error included: the console says both the same way. Wait one minute: the
   server may still be working. Then look the address up again.
   - **Still there** → it may be half done: bookings, favourites and devices already cleared, the
     account still open. Never write to the person that nothing changed. Start step 5 again; the
     erase picks up what is left. Twice in a row → stop, and give Claude the account id and the time,
     nothing else.
   - **« Aucun compte client à cette adresse. »** → it is done. « Journal » holds its line: the
     identity and that line are written together, so one never exists without the other. No line means
     that the person deleted the account themselves; the record says so.
   - **An account with a newer « Compte créé le »** → the erase was done and the person signed up
     again. Do not erase that account: this case does not cover it.
8. **Read back,** in the console: (a) « Trouver par e-mail » on the address → « Aucun compte client à
   cette adresse. »; (b) « Journal », filtered on « Compte client effacé » → one line with this case
   number, and its time goes into the case record. A third proof, if one is wanted: open the page's address
   again with the account id of the case record → « Client introuvable ». **Do not search the person's name:**
   it would put it in the request log for 30 days, just after erasing it, and a namesake would prove nothing.
   There is no salon to hide and no public page to check. Not visible from here: the files in storage,
   Apple's answer to the revocation, the device identifiers.
9. **Reply** with **T2**, a new message to the stored address. The page is gone by then: take the
   address from T1's sent copy. **Close** the case record. In the repository, only a dated count
   (« n effacements de comptes clients sur demande au support le … »): no name, no address, no account
   id.

### Client: replies

French, vouvoiement. The sendable text (the `>` lines) already holds a non-breaking space (U+00A0,
invisible here) before `: ; ? !` and inside « », as the site's pages and the Pro replies write it: copy
it from this file, never retype it. The console's own strings use plain spaces (spec §2.16); the two are not
mixed. `{…}` marks a value or a paragraph to fill; the notes under a template are for the owner and are
never sent. `{CASE}` may appear anywhere, `{CODE}` only in T1.

**T0 — Accusé de réception** (to the sender's address)
> Objet : Votre demande de suppression de compte MyWeli — réf. {CASE}
>
> Bonjour,
>
> Nous avons bien reçu votre demande de suppression de compte MyWeli. Pour protéger les comptes de nos utilisateurs, nous vérifions d’abord qu’elle vient bien du titulaire du compte. Vous aurez une réponse de notre part au plus tard dans 14 jours. Rien n’est supprimé sans cette vérification.
>
> L’équipe MyWeli

**T1 — Confirmation, à l’adresse enregistrée sur le compte**
> Objet : Confirmez la suppression de votre compte MyWeli — réf. {CASE}
>
> Bonjour,
>
> Nous avons reçu une demande de suppression du compte client MyWeli associé à cette adresse e-mail. Si elle vient de vous, répondez à ce message depuis cette adresse, en y recopiant le code de confirmation {CODE} et le mot CONFIRMER. Ce code n’est envoyé qu’à cette adresse. Ne le communiquez à personne d’autre, pas même à quelqu’un qui dirait travailler pour MyWeli : recopiez-le seulement dans votre réponse à ce message. Sans réponse de votre part dans les 14 jours, la demande est close et rien n’est supprimé.
>
> La suppression est définitive. Votre profil (votre nom, votre adresse e-mail, votre numéro, votre photo, le lien avec votre compte Google ou Apple), vos sessions, vos favoris, vos notifications, les identifiants de vos appareils, les photos jointes à vos avis et vos captures d’acompte sont supprimés. Si notre stockage est indisponible à cet instant, un fichier peut subsister. Vos rendez-vous et vos avis restent, sans votre nom. Si une réclamation a été ouverte à propos de l’un de vos rendez-vous, sa trace écrite reste dans nos dossiers internes. Un compte MyWeli Pro, si vous en avez un, n’est pas concerné.
>
> Tant qu’un rendez-vous confirmé ou en attente est à venir, ou qu’une réclamation est en cours à propos de l’un de vos rendez-vous, la suppression attend. Sinon, nous supprimons votre compte au plus tard 30 jours après votre confirmation. Nos échanges au sujet de cette demande restent dans notre messagerie.
>
> Ce qui est supprimé et ce qui est conservé est décrit ici : https://myweli.com/suppression-compte
>
> Si vous n’avez rien demandé, ignorez ce message : votre compte reste tel quel.
>
> L’équipe MyWeli

*Notes, not sent.* Every T1 carries the two sentences on a « réclamation », whatever the account holds:
said only to some, they would tell whoever reads the mailbox that a dispute exists.

**T2 — Suppression faite** (to the stored address)
> Objet : Votre compte MyWeli est supprimé — réf. {CASE}
>
> Bonjour,
>
> Comme vous l’avez demandé et confirmé, nous avons supprimé votre compte client MyWeli le {date}. Toutes vos sessions sont fermées, dans l’application comme sur le web.
>
> Nos échanges au sujet de cette demande restent dans notre messagerie.
>
> Ce que nous conservons, et pourquoi, est décrit ici : https://myweli.com/suppression-compte
>
> Ce message clôt votre demande.
>
> L’équipe MyWeli

*Notes, not sent.* When the stored address is one of Apple's hidden addresses, T2 may come back
undelivered: the erase has just asked Apple to end the person's « Continuer avec Apple », and whether
Apple still forwards mail after that is **UNVERIFIED**. The record then says « T2 non remis », and the
case is closed all the same. Do not send T2 before the erase to avoid it: it would announce what has
not happened. If the person deleted the account themselves in the meantime, T2 is not sent as it
stands: « nous avons supprimé » would be false. The case closes with no further message.

**T3 — Refus pour l’instant** (to the stored address; three variants: bookings, dispute, both)

*Bookings variant,* when no dispute is open.
> Objet : Votre demande de suppression — rendez-vous à venir — réf. {CASE}
>
> Bonjour,
>
> Nous n’avons pas pu supprimer votre compte : un rendez-vous confirmé ou en attente est encore à venir. Un salon vous garde ce créneau, et nous n’annulons pas de rendez-vous à votre place.
>
> {ANNULER}
>
> L’équipe MyWeli

*Notes, not sent.* `{ANNULER}` is one of three. (a) The account is not suspended:
> Annulez vous-même vos rendez-vous à venir : dans l’application MyWeli ou sur myweli.com, connectez-vous (avec « Continuer avec e-mail », nous envoyons un code à 6 chiffres à cette adresse), puis ouvrez « Mes rendez-vous », dans « Mon compte » sur le site. Vous pourrez ensuite supprimer votre compte vous-même, ou répondre à ce message : nous ferons alors la suppression au plus tard sous 30 jours.

(b) The account is suspended and the owner, by their own decision, has **already** reactivated it on the
client's page:
> Votre compte était suspendu. Nous l’avons réactivé pour que vous puissiez annuler vos rendez-vous à venir : dans l’application MyWeli ou sur myweli.com, connectez-vous (avec « Continuer avec e-mail », nous envoyons un code à 6 chiffres à cette adresse), puis ouvrez « Mes rendez-vous », dans « Mon compte » sur le site. Répondez ensuite à ce message : nous ferons alors la suppression au plus tard sous 30 jours.

(c) The account is suspended and stays so:
> Votre compte est suspendu : vous ne pouvez donc pas annuler vos rendez-vous vous-même. Nous ferons la suppression après le dernier rendez-vous prévu, le {date}, au plus tard 30 jours après cette date. Vous n’avez rien d’autre à nous écrire. Si vous ne comptez pas venir à un rendez-vous, prévenez le salon.

After (b), here and in the third variant, a reactivated person can also book again: read the page again at
step 5. Never ask a salon to
mark a future booking « Terminé » or « Non présenté » to unblock an erase: it would record a visit, or an
absence, that did not happen.

*Dispute variant,* when no booking is to come.
> Objet : Votre demande de suppression — réclamation en cours — réf. {CASE}
>
> Bonjour,
>
> Nous n’avons pas encore supprimé votre compte : une réclamation est en cours à propos de l’un de vos rendez-vous, et la suppression effacerait des éléments qui servent à l’examiner. Dès qu’elle sera close, nous supprimerons votre compte, au plus tard 30 jours après. Vous n’avez rien d’autre à nous écrire. Nous vous écrirons au plus tard le {date} pour vous dire où elle en est.
>
> L’équipe MyWeli

*Notes, not sent.* `{date}` is at most 30 days away, and goes into the case record with a reminder. If the
dispute is still open that day, send this variant again with a new date. Never say who complained, about
what, or which booking.

*Third variant: a booking to come and an open dispute.*
> Objet : Votre demande de suppression — rendez-vous à venir et réclamation en cours — réf. {CASE}
>
> Bonjour,
>
> Nous n’avons pas pu supprimer votre compte, pour deux raisons. Un rendez-vous confirmé ou en attente est encore à venir : un salon vous garde ce créneau, et nous n’annulons pas de rendez-vous à votre place. Et une réclamation est en cours à propos de l’un de vos rendez-vous : la suppression effacerait des éléments qui servent à l’examiner.
>
> {ANNULER, AVEC RÉCLAMATION}
>
> Nous supprimerons votre compte quand il n’y aura plus ni rendez-vous à venir ni réclamation en cours, au plus tard 30 jours après. Nous vous écrirons au plus tard le {date} pour vous dire où en est la réclamation.
>
> L’équipe MyWeli

*Notes, not sent.* `{ANNULER, AVEC RÉCLAMATION}` is one of three, whole, for the same three cases. (a) The
account is not suspended:
> Vous pouvez annuler dès maintenant vos rendez-vous à venir : dans l’application MyWeli ou sur myweli.com, connectez-vous (avec « Continuer avec e-mail », nous envoyons un code à 6 chiffres à cette adresse), puis ouvrez « Mes rendez-vous », dans « Mon compte » sur le site. Répondez ensuite à ce message pour nous le dire.

(b) The account is suspended and the owner has **already** reactivated it:
> Votre compte était suspendu. Nous l’avons réactivé pour que vous puissiez annuler vos rendez-vous à venir : dans l’application MyWeli ou sur myweli.com, connectez-vous (avec « Continuer avec e-mail », nous envoyons un code à 6 chiffres à cette adresse), puis ouvrez « Mes rendez-vous », dans « Mon compte » sur le site. Répondez ensuite à ce message pour nous le dire.

(c) The account is suspended and stays so:
> Votre compte est suspendu : vous ne pouvez donc pas annuler vos rendez-vous vous-même. Si vous ne comptez pas venir à un rendez-vous, prévenez le salon. Vous n’avez rien d’autre à nous écrire.

`{date}` is the dispute variant's. No paragraph of this variant says « supprimer votre compte vous-même » or
gives 30 days from the cancellation alone: the person's own deletion does not wait for a dispute today
(spec §12), so the first would invite them to destroy the proof the console protects, and the second could not be
kept. When one of the two ends first, nothing is sent until the other does, or until `{date}`.

**T4 — Vérification impossible** (to the sender's address; two texts)

*First text: every case but the one below.* It never says whether an account exists.
> Objet : Votre demande de suppression de compte MyWeli — réf. {CASE}
>
> Bonjour,
>
> Nous n’avons pas pu vérifier que cette demande vient du titulaire du compte. Pour protéger les comptes de nos utilisateurs, nous ne supprimons aucun compte sans cette vérification.
>
> Si vous pouvez encore vous connecter avec Google ou Apple, ou si vous retrouvez l’accès à l’adresse e-mail de votre compte, vous pouvez le supprimer vous-même. Dans l’application MyWeli ou sur myweli.com, connectez-vous ; avec « Continuer avec e-mail », nous envoyons un code à 6 chiffres à cette adresse. Choisissez ensuite « Supprimer mon compte », dans « Profil » pour l’application, en bas de « Mon compte » sur le site.
>
> Avant de supprimer, vérifiez que vous êtes dans le bon compte : votre nom et vos rendez-vous doivent y figurer. S’ils n’y sont pas, ce n’est pas celui que vous cherchez : reconnectez-vous avec Google ou Apple, si vous les utilisiez.
>
> Le détail : https://myweli.com/suppression-compte
>
> L’équipe MyWeli

*Second text: the sender's own address is the only one given, and the account holds it unproven.*
> Objet : Votre demande de suppression de compte MyWeli — réf. {CASE}
>
> Bonjour,
>
> Nous n’avons pas pu vérifier que cette demande vient du titulaire du compte : cette adresse e-mail n’a jamais été confirmée. Pour protéger les comptes de nos utilisateurs, nous ne supprimons aucun compte sans cette vérification.
>
> Si vous vous connectez à MyWeli avec Google ou Apple, vous pouvez supprimer votre compte vous-même. Dans l’application MyWeli ou sur myweli.com, connectez-vous de la même façon que d’habitude, puis choisissez « Supprimer mon compte », dans « Profil » pour l’application, en bas de « Mon compte » sur le site. N’utilisez pas « Continuer avec e-mail » : cela ouvrirait un nouveau compte, vide, et l’ancien resterait.
>
> Le détail : https://myweli.com/suppression-compte
>
> L’équipe MyWeli

*Notes, not sent.* Sent the same day, and it closes the case: nothing is awaited. Never send it when another
address was named: it would tell the sender that an account was found.

**T5 — Aucun compte client à cette adresse** (to the sender's address; only when the sender's own address
is the only address given)
> Objet : Votre demande de suppression de compte MyWeli — réf. {CASE}
>
> Bonjour,
>
> Aucun compte client MyWeli n’est associé à l’adresse depuis laquelle vous nous écrivez. Si votre compte utilise une autre adresse, écrivez-nous depuis celle-ci. Si vous vous étiez connecté avec Apple en masquant votre adresse, votre compte utilise une adresse fournie par Apple, depuis laquelle vous ne pouvez pas nous écrire : connectez-vous avec Apple dans l’application MyWeli ou sur myweli.com, puis choisissez « Supprimer mon compte », dans « Profil » pour l’application, en bas de « Mon compte » sur le site. Si vous n’y parvenez pas, répondez à ce message en nous donnant l’adresse masquée qu’Apple a créée pour MyWeli. Si vous avez un compte MyWeli Pro, il se supprime depuis une autre page : https://myweli.com/pro/suppression-compte
>
> L’équipe MyWeli

*Notes, not sent.* The hidden address given in answer is « another address named »: step 3, then T1 to it,
which Apple forwards to the person, and T4 on day 14 if nothing is found. It is shown in the iPhone's
settings, under the person's name, in « Se connecter avec Apple » (from general knowledge, **UNVERIFIED**
on a device).

### Client: a test account of ours

No request, no case number, no T0 to T5. It exists because our own tests leave accounts in production.
Three were erased that way on 2026-08-18, and the first list held five: the two others were the owner's
own sign-ins (`docs/LAUNCH.md:302-316`). So the risk here is not a forged request. It is a wrong list.

- **What counts.** An account that the owner, or a test run of ours, created, and that the owner can place:
  which test, about which day. An empty profile, a strange name or an unknown address is **not** a test
  account: it is somebody. A paid or invited tester's account belongs to that person, who deletes it
  themselves or asks by the first path. The stores' review account is never erased from the console.
- **Its owner says so.** « It is a test account » from anyone else, by any channel, is a request: first path.

1. **List first.** Write the addresses down from the test's own record, before opening « Clients ». Never
   build the list from what looks like a test on the screen.
2. **Read each page.** « Trouver par e-mail », « Ouvrir la fiche ». The creation date and the bookings must
   match the test. One surprise (a booking nobody remembers, a date that does not fit, a real phone number)
   → stop, leave that account.
3. **Free its bookings and its disputes.** An upcoming booking blocks the erase here too, with no exception. Sign in as the
   test account and cancel it, so that the salon is told. If nobody can sign in to it any more, wait until the
   booking's date has passed. **An open dispute blocks it too, with no exception.** If the test opened it, resolve
   it, saying in the resolution that it was a test, then erase: nobody waits for that decision, so the rule « A
   dispute is judged for itself » is kept. If a real salon or a real client is concerned, leave the account.
4. **Erase.** « Effacer le compte » → « Compte de test de MyWeli » → the address in full → the admin
   password. The case-number field is not shown. One account at a time, reading the page again before each.
5. **Read back.** The lookup says « Aucun compte client à cette adresse. »; « Journal » shows one line,
   « Compte de test ».
6. **Record,** in the owner's own notes: the date, the account id, the test it came from. In the repository,
   only a dated count.

An unproven address is accepted on this path: the proof is that the account is ours, not a mailbox. An
account with **no** address on file cannot be erased from the console by either path. Sign in to it as the
test did and use « Supprimer mon compte ».

---

## Remaining code work (no accounts needed — makes deploy turnkey)
- ✅ `backend/Dockerfile` + `.dockerignore`.
- ✅ App push seam + permission UX (#2) — token → `/me/devices`.
- ✅ **Real FCM (2026-07-14)** — `firebase_messaging` adapter, foreground
  display, tap→deep-link + pro salon switch, OS-denied re-enable path, the pro
  notification centre, Android/iOS scaffolding. Only the Firebase console steps
  remain (§B4); iOS is code-complete but needs the Apple account to build.
- ✅ Android project scaffolded (#3) — flavors `consumer` (`com.myweli.app`) +
  `pro` (`com.myweli.pro`); real launcher icons + `google-services.json` later.
- ✅ Pro-app push wiring (#2b) — provider-session registration + first-dashboard-visit prompt.
- ✅ Web `next/image` + CDN allowlist (`cdn.myweli.com`) + OG image
  (`app/opengraph-image.tsx`) + favicon + `logo.svg` (#4). Real raster `logo.png`
  / designed OG art = optional later polish.
- ✅ Infrastructure-as-code for the backend — originally the Render Blueprint
  (`render.yaml`), now `infra/gcp/service.yaml` + `deploy-backend.yml`. The
  Blueprint did its job and is deleted; what carried over is the property that
  made it worth having — **the infrastructure is in the repo and reviewable.**

**→ The no-account deployment-readiness track (#1–#4 + #2b) is complete.**
Everything remaining is the accounts phase (provision services + supply keys).
