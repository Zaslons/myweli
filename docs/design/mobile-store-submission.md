# Store submission — release signing and the prep that precedes it

| | |
|---|---|
| **Module** | release engineering (`mobile/ios`, `mobile/android`) |
| **Status** | Repo side **done**; the account side is a runbook (§5). *2026-09-24: for the Pro app, the form-by-form packet and the upload commands are [app-store-forms.md](app-store-forms.md); §4 is superseded there for Pro.* |
| **Related** | [mobile-ios-first-run.md](mobile-ios-first-run.md) · [mobile-ios-flavours.md](mobile-ios-flavours.md) · [DEPLOYMENT.md](../DEPLOYMENT.md) |

## 1. Three things made submission impossible

Not "not yet done" — **impossible**, each with a failure that arrives late and
reads as something else.

**(a) Android release builds were signed with the DEBUG key.** The Flutter
template's `signingConfig = signingConfigs.getByName("debug")` was still there,
TODO and all. Play rejects a debug-signed bundle at upload. Nothing in the build
says so; you find out after the upload.

**(b) The app had no privacy manifest.** Every third-party SDK in the tree ships
a `PrivacyInfo.xcprivacy` — eighteen of them. The app itself had none. Apple's
enforcement is an email after upload, then a rejection.

**(c) No `ITSAppUsesNonExemptEncryption`.** Every single upload stops to ask
about export compliance, and the answer depends on whoever happens to be doing
the upload rather than on the repo.

## 2. Android signing — and the rule it encodes

`key.properties` is gitignored (it already was; nothing read it). The release
build now uses the upload key when that file is present.

**When it is absent the build is left UNSIGNED, deliberately.** The obvious
alternative — fall back to the debug key so `flutter run --release` keeps
working — is what produced (a): an artifact indistinguishable from a shippable
one that the store rejects. Unsigned fails loudly, at signing time, on the
machine that can still do something about it.

Verified: `flutter build appbundle --flavor consumer --release` succeeds without
`key.properties`, and the resulting `.aab` contains **no** `META-INF/*.RSA` —
unsigned, not debug-signed.

*Corrected 2026-11-11: the paragraph below is wrong, and was from the day it was
written. Flutter's Gradle plugin sets `isMinifyEnabled = true` on release unless
the `shrink` property is false, and nothing here sets it, so release builds go
through R8 (observed on a release APK of 2026-11-11: the full-mode R8 marker in
its dex, and its mapping file).
Decision 112 keeps it, explicitly:
[android-play-release.md](android-play-release.md) §3.3, §6. *2026-11-18: written
in `app/build.gradle.kts`'s release block by the R8 PR (android-play-release
step 3 (e)), and held by `test/infra/android_release_r8_test.dart`.*

**R8 is deliberately still off.** Enabling `isMinifyEnabled` is right for a Play
release and was reverted out of this slice: its failure mode is runtime-only —
R8 strips a reflectively-reached class and push, or a plugin, stops working in
**release builds only** — and no gate in this repo can see that. Its own slice,
with a device run. Note the Firebase and Flutter plugin keeps will be needed.

## 3. The privacy manifest, and why it declares nothing

`ios/Runner/PrivacyInfo.xcprivacy`, wired into the Runner target's **Resources**
build phase by `setup_flavours.rb` — a manifest that is not copied into the
bundle is invisible to review, and that failure is silent.

`NSPrivacyAccessedAPITypes` is **empty**, which was measured rather than copied.
The four categories a Flutter app usually declares:

| Category | Who covers it |
|---|---|
| UserDefaults | `shared_preferences_foundation` ships its own manifest |
| SQLite | `sqflite_darwin` ships its own |
| File timestamp | would be ours (`flutter_cache_manager` is pure Dart, so it compiles into *our* binary) — but it decides freshness from its own sqflite `validTill`, not `File.lastModified()` |
| Disk space | nothing in our Dart or in the cache manager queries it |

Over-declaring is not free: Apple asks for the APIs actually called, and a
declaration no caller can be pointed at is one we cannot defend. **If a future
dependency reaches one of these from Dart, add it with the caller named.**

## 4. Data collection — App Store Connect is the source of truth

`NSPrivacyCollectedDataTypes` is **absent by owner decision**. The App Store
Connect questionnaire is the authoritative declaration; a second copy in the
repo that drifts from it is worse than one copy. Draft answers, derived from
what the code actually sends, for §5 step 6:

> **Superseded for the Pro app on 2026-09-24 by
> [app-store-forms.md](app-store-forms.md) §7** — do not fill the Pro label
> from this table. It is one table for two apps and under-declares Pro: no
> physical address, no Mobile Money receiving number (Other Financial Info),
> no KYC documents (Other Data Types), no salon-client records, no push token
> (Device ID), and no Performance Data (Sentry app hangs). It stays as the
> starting point for the **consumer** label, with the location row corrected
> below.

| Data | Collected? | Linked to identity | Used for tracking | Where in the code |
|---|---|---|---|---|
| Email address | Yes | Yes | No | auth (Google/Apple/OTP) |
| Name | Yes | Yes | No | Google/Apple credential |
| Phone number | Yes | Yes | No | mandatory contact phone |
| User ID | Yes | Yes | No | account id |
| Precise location | **Consumer: No** — never sent to MyWeli; the map's tiles come from CARTO, which sees the area shown (policy since B2w: « Les coordonnées d’un client ne nous sont jamais transmises, et nous n’en conservons aucune ») · **Pro: Yes** — the salon pin | Pro: Yes | No | consumer « Près de moi » only centres the map; Pro « Utiliser ma position » sends the salon's latitude/longitude. *Corrected 2026-09-24: this row said « Yes » for both, citing « Près de moi », contradicting [play-store-forms.md](play-store-forms.md) §4.1 and the policy. B2w ([consumer-privacy-truth.md](consumer-privacy-truth.md) P7): the quoted sentence replaced; « No » stays, since Apple counts only data kept beyond serving the request (INFERRED from Apple's definition; B3 re-reads it).* |
| Photos | Yes | Yes | No | salon gallery, review photos, deposit screenshot |
| Purchase history | **No** | — | — | MyWeli holds no funds (PRD OQ-1) |
| Usage / diagnostics — **crash data** | **Yes** | **No** | No | `sentry_flutter` (`main.dart`), only when a mobile DSN is defined |
| Usage / diagnostics — anything else | **No** | — | — | no analytics SDK in the tree |
| Diagnostics — **performance data** *(added 2026-09-24)* | **Yes** | **No** | No | Sentry app-hang events (`enableAppHangTracking = true`, pinned); release-health **sessions are off** (`enableAutoSessionTracking = false`), so no Other Diagnostic Data — [app-store-forms.md](app-store-forms.md) §1.5 |

**Tracking is `false` across the board** and the manifest says so: there is no
ad, analytics or attribution SDK in the tree. Confirm each row before answering
— this table is derived from code, not from a lawyer.

**The crash row was wrong until 2026-08-18** and read "no analytics or crash
SDK". `sentry_flutter` shipped in the app afterwards and nothing brought this
table with it. It is declared **unlinked** because `beforeSend` strips the user,
the breadcrumbs and the query string before the event leaves the device — that
is what makes the "No" in the *linked* column true, so the scrubbing must not be
weakened without changing this row back. Apple treats a privacy answer that
contradicts the binary as a misrepresentation, not a typo. The same drift made
the public privacy policy state the opposite of the truth (LAUNCH.md §4).

## 5. Runbook — the account side (owner only)

These need the Apple/Google accounts. They are not things this repo can do, and
nothing here should be handed credentials.

1. **Android upload key.** `keytool -genkey -v -keystore ~/myweli-upload.jks
   -keyalg RSA -keysize 2048 -validity 10000 -alias upload`. Then create
   `mobile/android/key.properties` with `storeFile`, `storePassword`,
   `keyAlias`, `keyPassword`. **Never commit it** (already gitignored), and back
   the keystore up — losing it means losing the ability to update the listing.
   *(2026-11-11: no longer true since Play App Signing was enrolled
   (2026-08-26). A lost upload key is replaced by Google's upload key reset;
   updates stop until then. See android-play-release.md §11, O1.)*
2. **Play Console** — create both apps (`com.myweli.app`, `com.myweli.pro`),
   enrol in Play App Signing, upload the `.aab`.
3. **Apple certificates and profiles** — Distribution certificate, App Store
   provisioning profiles for both bundle ids, with the **Push Notifications**
   capability enabled (the entitlement is already in the project; the profile
   has to allow it or the signed build fails). *2026-09-24: done for
   `com.myweli.pro` — the Xcode-managed App Store profile embedded in the
   signed IPA 536 grants production APNs and Sign in with Apple (expires
   2027-08-29).*
4. **App Store Connect** — create both app records; the bundle ids must match
   `com.myweli.app` / `com.myweli.pro` exactly. *2026-09-24: whether the Pro
   record exists is unrecorded — [app-store-forms.md](app-store-forms.md) §3.*
5. **Archive and upload** — use **`./tool/release_build.sh <ios|android>
   <consumer|pro>`**, which reads the DSN from Secret Manager so nobody handles
   it, refuses to build if it is missing/malformed/the backend's, selects the
   right Dart entry point, and adds the obfuscation + split-debug-info the
   ROADMAP requires (without which every Sentry stack trace is unreadable
   symbols). It reads **`CARTO_BASEMAPS_KEY`** the same way and refuses to
   build without it — a keyless build shows « API KEY REQUIRED » on every map
   ([map-basemap-key.md](map-basemap-key.md); the key must exist first, §9).

   **Then upload those symbols to Sentry** — the one step the script prints
   but does not run (first done 2026-08-27 for build 530; the exact working
   command with real values is in the script's own closing note, token from
   Secret Manager's `SENTRY_AUTH_TOKEN`, both flavour dirs in one call).
   Verify server-side: `GET /api/0/projects/myweli/myweli-app/files/dsyms/`
   lists the new debug IDs. Skipping this ships a build whose crashes are
   detected but undiagnosable — see
   [observability-error-reporting.md](observability-error-reporting.md)
   §9.5.1.

   > **It did not select the entry point until 2026-08-22, and this step told
   > you to trust it.** `--flavor` chooses the NATIVE configuration — bundle id,
   > icon, Firebase config — and **not** the Dart `main`. Without `--target`,
   > every build compiled `lib/main.dart`, so `release_build.sh <p> pro`
   > produced an artifact wearing the Pro identity and containing the CONSUMER
   > app. It builds, signs, uploads and installs; nothing dispatches on the
   > flavour at runtime, so the first sign is opening it. `mobile/scripts/
   > build_consumer.sh` and `build_pro.sh` had the same defect plus two more
   > (APK instead of AAB, no `--dart-define`s, so the artifact would not boot);
   > they are deleted rather than fixed, because `tool/release_build.sh` is the
   > one path that should exist.
   >
   > And this is why **launching each signed build on a device before
   > uploading** is not optional — the practice `LAUNCH.md` §6.2 tracks as
   > « TestFlight internal build exercised by someone other than the
   > developer ». It is the only check that catches an artifact which is
   > correct in every respect except which app is inside it. No test in this
   > repository can: CI never archives, and the wrong app passes every one of
   > them.

   The raw command, for reference — a placeholder in a runbook is a step that
   gets skipped under pressure, and the failure is silent. **Both values are
   required**: without the DSN the build reports nothing, without
   `CARTO_BASEMAPS_KEY` every map shows « API KEY REQUIRED » — and neither
   fails the build. The key is the **app** key, from Secret Manager
   (`gcloud secrets versions access latest --secret=CARTO_BASEMAPS_KEY
   --project=myweli`), never the web one:

   ```sh
   flutter build ipa --flavor consumer --release \
     --dart-define=USE_API_BACKEND=true \
     --dart-define=API_BASE_URL=https://api.myweli.com \
     --dart-define=SENTRY_DSN=<the myweli-app DSN> \
     --dart-define=SENTRY_ENV=production \
     --dart-define=CARTO_BASEMAPS_KEY=<the app key from Secret Manager>
   ```

   Then upload — **the exact ordered commands (verify the IPA, `xcrun altool
   --validate-app`, `--upload-package … --api-key --api-issuer --wait`,
   `--build-status`, Transporter as the fallback) are in
   [app-store-forms.md](app-store-forms.md) §11** *(2026-09-24; this line said
   « Xcode Organizer or `xcrun altool` », with no command and no credential)*.
   **Never** Product → Archive in Xcode on the `pro` scheme:
   `Flutter/Generated.xcconfig` holds the last `flutter build`'s target and
   flavour, so Xcode would compile the consumer Dart under the Pro identity.
   The first two defines are not
   optional — a release build without them refuses to start
   (`build_config_guard.dart`). `SENTRY_DSN` is optional in the sense that the
   build runs without it; it just runs blind, which for a **staged rollout is
   the same as not being able to do one** (LAUNCH.md §1.4 is watched on the
   crash-free rate).
6. **The privacy questionnaire** — §4's table; for the Pro app,
   [app-store-forms.md](app-store-forms.md) §7 *(2026-09-24)*.
7. **Sign in with Apple** — **the repo half is done (2026-08-18); the account
   half is yours.** `com.apple.developer.applesignin` is now in **both**
   `Runner.entitlements` and `RunnerRelease.entitlements`, and
   `mobile/test/infra/ios_entitlements_test.dart` fails if either loses it.
   Until 2026-08-18 it was in neither, while `FeatureFlags.appleSignIn` had
   defaulted on since 2026-08-07 and three screens rendered the button — the
   same class of defect as the push entitlement documented in
   `Runner.entitlements`, which sat unreferenced for months.

   **The account half was already done** (owner, confirmed 2026-08-18): the
   *Sign in with Apple* capability is enabled on both App IDs. This section
   asserted the opposite for a few hours, which was a guess stated as a fact —
   nothing in this repo can see the Apple Developer portal, so the honest
   marking was UNVERIFIED, not "still owed".

   Worth keeping the reason it matters: an entitlement the App ID does not grant
   is not ignored — **code signing fails**. And editing capabilities invalidates
   existing provisioning profiles, so if any were generated before the
   capability was enabled they need regenerating.

## 6. What this did NOT verify

- **Signed builds.** The archive was produced with `--no-codesign`, so the
  production `aps-environment` is *configured* (Release → `RunnerRelease.entitlements`,
  measured as 3 configurations production / 6 development) but not *baked*. A
  production APNs send to a sandbox token is silently dropped, and that is the
  failure that looks like nothing happening.
  *Update 2026-09-24: a signed build now exists — `MyWeli-pro.ipa`, 1.0.0
  build 536, signed 2026-08-29 (« Cloud Managed Apple Distribution », team
  5VWKJD956A, profile « iOS Team Store Provisioning Profile: com.myweli.pro »),
  with `aps-environment = production`, Sign in with Apple, `get-task-allow =
  false` baked in, read from the bytes by the App Store audit. It is
  **superseded**: the audit found it unsubmittable (DK SDKs without privacy
  manifests, consumer location string, iPad declared, Sentry sessions,
  purchase pointers), fixed in code by `68fc33c` — **a rebuild is required**
  ([app-store-forms.md](app-store-forms.md) §1, §11). A real production push
  is still unobserved.*
- **The upload itself**, and everything App Store Connect / Play Console
  validates on receipt.
- **R8**, per §2.
- **Store assets** — screenshots, descriptions, age rating. Not started.
  *2026-09-24: for the Pro app all of it is pre-derived in
  [app-store-forms.md](app-store-forms.md) §4–§10; the typing and the
  screenshots remain.*

## 7. Verified here

| Claim | Evidence |
|---|---|
| The iOS release archive builds | `Runner.xcarchive`, 217.6 MB — **the first release archive this project has produced** |
| The Android release bundle builds | `app-consumer-release.aab`, 64.0 MB |
| It is not silently debug-signed | no `META-INF/*.RSA` in the `.aab` |
| The privacy manifest reaches the bundle | present in `Runner.app/` inside the archive |
| Export compliance is declared | `ITSAppUsesNonExemptEncryption = false` in the built `Info.plist` |
| Identity is right | `com.myweli.app` / « MyWeli » in the built plist |
| *(2026-09-24)* Pro identity is right in a **signed** build | `com.myweli.pro` / « MyWeli Pro » in the Info.plist of the signed IPA 536 (2026-08-29), whose Dart snapshot is the Pro app — read by the App Store audit; that IPA is superseded (§6) |
