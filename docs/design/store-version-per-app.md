# Each app carries its own version number — design spec

| | |
|---|---|
| **Status** | **Approved by the owner on 2026-12-26 (« Approve as recommended », the four questions of §11 = decisions 462–465), and built the same day on the branch `chore/store-version-per-app`** (§14 says what was built, where it differs from the plan, and which fault each guard was seen red on). **Merged on 2026-12-26** on the owner's « Merge 1036 » (#1036, `f9389e3d`). **The first store build that carries its own number is cut (2026-12-27): MyWeli's build 1007.** Its IPA says 0.0.1; Apple validated it, took its upload and processed it as valid, so a 0.0.1 is accepted for an app whose earlier builds say 0.0.2; its tag is made (§15). **The page is renamed 0.0.1, build 1007 is attached, and the version was submitted to App Review by the owner the same day** ([app-store-forms-client.md](app-store-forms-client.md) §11). Read against the code before the answers by an independent reader: ten findings, none blocking, each checked in the files and taken in (§13). |
| **Owner** | the project owner: the answers of §11, each store build, each upload, each change on a store's page |
| **Last updated** | 2026-12-27 |
| **Apps** | « MyWeli », `com.myweli.app` (never released to the public) · « MyWeli Pro », `com.myweli.pro` (App Store: 0.0.1 public, 0.0.2 approved and waiting; Google Play: 0.0.2 public) |
| **PRD ref / phase** | Store release of the V1 apps · V1 |
| **BACKLOG item** | B0.10 · B3 · decisions 462–465 (asked and answered 2026-12-26) · replaces decision 163 |
| **ROADMAP entry** | [2026-12-26-store-version-per-app.md](../roadmap/entries/2026-12-26-store-version-per-app.md) · the first build with its own number: [2026-12-27-client-build-1007.md](../roadmap/entries/2026-12-27-client-build-1007.md) |
| **Skills checked** | myweli-dev-guardrails · myweli-verification-guardrails |
| **Related** | [consumer-store-packet.md](consumer-store-packet.md) (decision 163) · [app-store-forms-client.md](app-store-forms-client.md) §1 · [app-store-forms.md](app-store-forms.md) §11 (the build's runbook) · [store-build-sentry.md](store-build-sentry.md) · [client-version-gate.md](client-version-gate.md) · [consumer-app-store-screenshots.md](consumer-app-store-screenshots.md) §19.14 |

Each fact below carries a mark:

- **[O]** observed on 2026-12-26, and the sentence says where: a file of `main` at `f20f7d90`, a command's
  answer, a file a build left on this Mac, or a page read that day;
- **[I]** inferred: it follows from what was read, and nobody has seen it happen;
- **[U]** not verifiable from the repository; §12 says who can check it and when.

---

## 0. In one page

**What the owner asked** (2026-12-26, after the client app's build 1005 turned out to say 0.0.2):
« why can't we release the app with the version as 0.0.1 ? », then « if we make changes to one app and
not the other and release it, anyway it will have for example 0.0.3 while the other will be 0.0.2, so
it is not better to make it 0.0.1 so it can have it's own number ? ».

**The answer.** Nothing at Apple or Google asks for 0.0.2. The client app says 0.0.2 because both apps
take their version from one line of one file, and that line was raised for MyWeli Pro's second
release. The owner's point holds: as soon as one app is released without the other, the two numbers
differ in the stores anyway, and a shared line makes the app that waited jump over numbers it never
carried.

**What this plan does.** Each app gets its own number. MyWeli's first release is 0.0.1. MyWeli Pro
stays at 0.0.2 and goes on from there. The two numbers live in one small file that the build script
reads. The script refuses to build without a number for the app it is building, and after the build
it reads the number back from the file that goes to the store.

**Why it has to be now.** After a first release Apple accepts only a higher number [I, §5.1]. 0.0.1 is
possible for MyWeli only before its first release.

**What it costs.** One small pull request (a two-line file, the script, a small reader of the built
file, their tests, the documents). Then a new client build, cut by the owner: build 1005 says 0.0.2
inside and is set aside. The screenshots stay: no frame shows a version number [O, §4].

**What it does not touch.** The build number, the update gate, the server, MyWeli Pro's number, the
screenshots, anything in production.

---

## 1. Goal and scope

**Goal.** A store build of an app carries that app's own version number, and nothing else decides it.

**In scope**

- where the two numbers are written (§3.1);
- `tool/release_build.sh`, the one script that makes a store build (§3.2, §3.3);
- its tests, `mobile/test/infra/release_build_test.dart` (§8);
- the documents that name the version or how to raise it (§9);
- the next client build, and the comparison of its commit with the screenshots' (§9).

**Out of scope**

- the **build number**. It stays the count of commits of `main`, one sequence for both apps;
- the **update gate** and the server: they compare build numbers (§4);
- **MyWeli Pro**: its number does not change, and no Pro build is needed now (§9 says what its next
  one needs);
- the **App Store Connect page**: renaming « 1.0 » and attaching a build belong to the listing's lot
  (B3), each on the owner's word;
- MyWeli's Google Play listing: it holds one old upload, August's (§2), and nothing is sent there in
  this plan;
- the screenshots.

**Fit.** Release tooling only. No file under `mobile/lib`, `mobile/ios`, `mobile/android` or
`backend` changes.

---

## 2. Today, as read

| What | As read on 2026-12-26 |
|---|---|
| The version line | `mobile/pubspec.yaml:4` says `version: 0.0.2+1`, for both apps: one project, two flavours [O] |
| Its history | `1.0.0` → `0.0.1` on 2026-10-13 (#575); `0.0.1` → `0.0.2` on 2026-11-14 (#797), for Pro's second release [O, `git log`] |
| The build script | passes `--build-number` and no version. Flutter then takes the version from the pubspec. The script reads the pubspec once more, at its line 520, to name the Sentry release, `<bundle id>@<version>+<build>` [O] |
| iOS | `mobile/ios/Runner/Info.plist` sets `CFBundleShortVersionString` to `$(FLUTTER_BUILD_NAME)` [O]. The Xcode project also says `MARKETING_VERSION = 1.0`, on its test target only; the app does not carry it: build 1005's IPA says 0.0.2 [O] |
| Android | `mobile/android/app/build.gradle.kts:60` sets `versionName = flutter.versionName`; no flavour and no manifest sets another [O] |
| So, on both | a version handed to `flutter build` with `--build-name` replaces the pubspec's, with no change to either project. The installed Flutter (3.47.9) says so in its own help: « On Android it is used as "versionName". On Xcode builds it is used as "CFBundleShortVersionString". » [O]. Not yet run here on a store build [I] |
| Who reads the version in the app | the « À propos » screen (`about_screen.dart:68`); the user agent the app sets on Android (`app_http_transport.dart`); the update check, which sends it along with the build number (`client_version_gate.dart:136`); Sentry's own release name: the app sets none itself [O] |
| Who acts on it | nobody. The server's check takes the build number only (`client_version_service.dart`, `check({appId, platform, build})`). Its route accepts the version and ignores it: « it rides along for the access log » (`backend/routes/client-version/index.dart`). No file of `backend/lib` or `backend/routes` reads a user agent [O] |
| Who else reads the pubspec's version | no workflow of `.github/workflows` and no other script of `tool/` or `infra/` reads the line [O, searched]. The builds that are not store builds take it without reading it (§4) |
| Sentry | both apps report to one Sentry project, `myweli-app` [O, the commands the script prints] |
| MyWeli Pro in the stores | Google Play: 0.0.2 published on 2026-12-22, build 960 (the project's records). App Store: 0.0.1 released on 2026-11-10 (the records); App Store Connect's list of apps says « MyWeli Pro iOS 0.0.2 Pending Developer Release », approved and waiting for the owner [O, read that day] |
| MyWeli in the stores | never released to the public. App Store Connect: one version, « 1.0 », in preparation [O]. Google Play: one upload, August's, « used for the certificate read » ([consumer-app-release-audit.md](consumer-app-release-audit.md) §3.3), made when the pubspec said `1.0.0+1` [O, `git log`]; which track holds it is [U] |
| MyWeli's builds at Apple | build 978: the tag `store/ios/consumer/978` exists, on `c10966f6`, whose pubspec says 0.0.2 [O]; the owner makes a tag once the store accepted the upload, so Apple holds that build [I]. Build 1005 is cut and says 0.0.2 [O]; whether it is uploaded is [U]. Store tags began on 2026-12-16: an upload before that date left none |
| The decision in force | 163, answered on 2026-12-01: « the client's first release is 0.0.x, like Pro, from the shared pubspec, with its App Store record renamed from « 1.0 » » [O, BACKLOG] |

---

## 3. What changes

### 3.1 One file holds the two numbers

A new file, `mobile/store_versions.yaml`:

```yaml
# The version each app carries in the stores: one number per app, the same on
# the App Store and on Google Play. tool/release_build.sh reads this file and
# refuses to build without it (docs/design/store-version-per-app.md).
#
# A release raises ONE line here, and the listing's document with it. The
# build number is not here: it is the count of commits of main.
# One line per app, « name: X.Y.Z », and nothing after the number.
consumer: 0.0.1
pro: 0.0.2
```

- **One number per app, not per store.** The script already treats a commit shipped on both platforms
  as one Sentry release, under one name ([store-build-sentry.md](store-build-sentry.md) §4.2 point 4,
  guard G15): that needs the same number on both.
- **In the app's folder, next to the pubspec**: where a reader looks for a version.
- **A strict form.** A line is the app's name, a colon, a space, and three whole numbers joined by
  dots, with no zero in front (`0.0.1`, `1.12.0`). Anything else on the line is refused (§3.2).
- It is not an asset: it is not listed in the pubspec's `assets`, so it is in no app.

**The pubspec's line stays as it is**, `version: 0.0.2+1`, with one comment: a store build does not
take its version from this line. *(As built: the comment is at the end of the line itself, not above
it. A line added above would move the version off line 4 and every line after it, and several
documents cite this file by line number.)* A local run or a CI build still takes the line, and shows
« Version 0.0.2 (1) » in « À propos »; build 1 is how one tells it is not a store build. Changing
the value would change a file every build and several tests read, for no gain.

### 3.2 The script reads the number, hands it to the build, and names the release with it

In `tool/release_build.sh`:

1. **Read early, by the repository's path.** Right after the checks on the commit (its lines 50 to
   67) and before any secret is read (line 212), the script reads the app's line in
   `$REPO/mobile/store_versions.yaml`. Not a path relative to the folder it was started from: the
   script only moves into `mobile/` at its line 282, after the secrets [O]. *(As built: the read
   comes just after the build number is counted, so that one progress line can say both numbers;
   still before the store tags are read and before any secret.)*
2. **Refuse, never default.** No file, no line for the app, two lines for it, or a value that is not
   in the form of §3.1: the script stops and says which. It never falls back to the pubspec: a silent
   fallback is how MyWeli would ship as 0.0.2 again without anybody noticing. *(As built: the file
   is judged whole. A build of one app is refused too when the other app's line is missing, doubled
   or malformed, and when any line is neither a comment, nor blank, nor a version line: a file half
   wrong is fixed before a build, not found at the other app's next one.)*
3. **Hand it to the build.** `--build-name "$VERSION"` joins the arguments both platforms share, next
   to `--build-number`.
4. **Name the release with the same variable.** The Sentry release printed at the end,
   `<bundle id>@<version>+<build>`, uses the number that went into the build. The line that reads the
   pubspec for it (line 520) goes. Otherwise the printed commands would name a release the app never
   reports.
5. **Say it.** The progress line and the closing notes show the version beside the build number.

### 3.3 The script reads both numbers back from the file that goes to the store

A flag passed is not a number carried. After the build, and before anything says how to send the
file, the script opens the file itself and reads the version and the build number in it. If either is
not the one it asked for, or cannot be read, the file is renamed `.refused` and nothing after it is
printed, as the script's other checks do.

| Platform | Where the numbers are | Seen on a real build |
|---|---|---|
| iOS | in the IPA, the app's own `Payload/Runner.app/Info.plist`: `CFBundleShortVersionString` and `CFBundleVersion`. Read before Apple is asked to validate the IPA | build 1005's IPA: `0.0.2` and `1005` [O]. The runbook reads this file by hand today ([app-store-forms.md](app-store-forms.md) §11.3) |
| Android | in the bundle, `base/manifest/AndroidManifest.xml`: `versionName` and `versionCode`, each written in clear after its attribute's name. *(As built: the manifest is not text but the Android build tools' compact binary form of it; the reader decodes that form and takes the two attributes of the root `<manifest>` element, in Android's own namespace, and no other's. The build number is there twice, as text and compiled as a whole number: the two must agree, and build 960's do. A bundle that holds two manifests is refused.)* Read after the bundle's existing check of its Flutter engine | MyWeli Pro's build 960's bundle: `0.0.2` and `960` [O] |

The reader is a small Python tool in the manner of `tool/verify_android_tls.py`, which already opens
the bundle: run with `python3 -I`, standard library only, with its own self-test and a way to write
the test files. The tests run it for real, on Linux too. *(As built:
`tool/store_artifact_version.py <file> <version> <build>`. It takes the app's own `Info.plist`, one
level under `Payload/`, never a framework's; a value that is a number where a string is expected, two
apps in one IPA, or a file that is neither an `.ipa` nor an `.aab` are refusals.)*

Why the IPA and not the archive: the IPA is what Apple receives. Flutter's export options say
`manageAppVersionAndBuildNumber: True` [O, the file build 1005 left]; on build 1005 the exported IPA
carries the numbers the build was given [O], and the read-back is what would notice if an export ever
changed them.

### 3.4 What a release becomes

Raising a version is a small pull request: the app's line in `store_versions.yaml`, and the listing's
document that names it (guard V9, for the client app), as #797 did with the pubspec. The runbook
([app-store-forms.md](app-store-forms.md) §11.2) says so.

---

## 4. What does not change, and why

| What | Why it stays |
|---|---|
| The build number | the count of commits of `main`, one sequence for both apps. It is what identifies a release here ([client-version-gate.md](client-version-gate.md): « build numbers, not semver ») |
| The update gate | the app sends its build number and the server compares that one [O, §2] |
| The store tags, `store/<platform>/<app>/<build>` | they carry the build number, not the version |
| The commits each release names in Sentry | the range is read from those tags, not from version names [O, `release_build.sh`] |
| MyWeli Pro | its line of the file is the number it already has |
| The screenshots | none of the six frames shows a version: the reader's record of the shoot holds no text shaped like one [O, `read.json`] |
| The app's code | « À propos » and the user agent read the version from the installed app: they follow the build |
| The builds that are not store builds | the workflows build the admin console (`ci.yml`, `deploy-admin.yml`), an APK to weigh (`ci.yml`) and a simulator build (`ios-build.yml`), all without the script [O]. They keep the pubspec's line, and none goes to a store |

---

## 5. What follows from it, to know before saying yes

### 5.1 Apple, and a 0.0.1 that comes after a 0.0.2

Two client builds at 0.0.2 exist: 978, which Apple holds [I, §2], and 1005. A build at 0.0.1 would
come after them. What Apple refuses, as developers report it, is a version that is not higher than
the one it has **approved**; a version is closed to new builds once it is approved or released [I].
Nothing of MyWeli was ever submitted or approved [O for the page's state; I for what came before
this session]. Apple's own pages do not spell the rule out; the sources are threads of its developer
forums
([133489](https://developer.apple.com/forums/thread/133489),
[39028](https://developer.apple.com/forums/thread/39028),
[729385](https://developer.apple.com/forums/thread/729385),
[759988](https://developer.apple.com/forums/thread/759988)).

**Where it is seen:** the script asks Apple to validate the IPA before it prints the upload command;
if the rule is only applied at the upload, it is seen there [I]. **If Apple refuses 0.0.1:** nothing
is lost at Apple, since no build of the app is replaced and nothing is submitted. It costs a small
pull request that puts the client's line back to 0.0.2, another build and another comparison with the
screenshots' commit. The mechanism of this plan stays useful either way: the two apps no longer share
a line.

### 5.2 TestFlight

Builds 978 and, if uploaded, 1005 sit under « 0.0.2 » in TestFlight. A build at 0.0.1 would show as
another, lower version beside them, and testers would not be moved to it by themselves [I, from how
TestFlight lists builds by version; not checked]. Who tests the client app through TestFlight today
is [U]: the owner knows.

### 5.3 Sentry, and the server's access log

The client app's reports will be named `com.myweli.app@0.0.1+<build>`, after reports named
`com.myweli.app@0.0.2+978`. Sentry compares the versions of releases named this way: its « latest
release » is the one with the highest version number, and « resolved in the next release » follows
the same order ([Naming Releases](https://docs.sentry.io/product/releases/naming-releases/),
[Sorting & Filtering](https://docs.sentry.io/product/releases/usage/sorting-filtering/),
[its note of 2023-08-07](https://sentry.io/changelog/2023-8-7-improvements-to-resolving-issues-in-a-release/))
[I: read in Sentry's pages, not seen on this project]. So:

- the client's 0.0.1 sorts below its own 0.0.2 test builds. An issue of the client app marked
  « resolved in the next release » before the change should be resolved by hand after it. Everything
  the client app sent so far comes from test builds;
- both apps share one Sentry project (§2), so Sentry already orders the releases of two apps
  together. Two numbers make that visible: MyWeli Pro's 0.0.2 sorts above MyWeli's 0.0.1.

The commits of each release are not touched (§4). The server's access log shows the same change in
the update check's address (`version=0.0.1`); nothing reads it there (§2).

### 5.4 The same code under two numbers

From then on, the version no longer says which code an app holds: MyWeli 0.0.1 and MyWeli Pro 0.0.2
can be the same commit. The build number says it, in « À propos », in Sentry and in the tags.

### 5.5 Build 1005

It is set aside: it will not be submitted. If it was uploaded and Apple accepted it, its tag is still
made, as the script printed: a tag records an upload, and the next build's commits are counted from
it.

*2026-12-27: it was not uploaded with the script's tool from this Mac, and no tag is made for it
(§15).*

### 5.6 Google Play

The one client upload Google Play holds says 1.0.0 (§2). Google Play orders uploads by their build
number, the version code, and shows the version name as text [I]. A first MyWeli release at 0.0.1
there would come after a 1.0.0 that was never public.

---

## 6. Security

No secret is involved. The file holds two public numbers. The script reads it before any secret, and
prints nothing more than the number. The reader of §3.3 opens a file the build just wrote, with
`python3 -I`, and prints two numbers. No change to who can do what; no new row for the threat model.

## 7. Performance

Nothing here runs in an app or on the server.

---

## 8. Testing plan

In `mobile/test/infra/release_build_test.dart`, which runs the real script in a copy of a repository
with stand-ins for `flutter`, `gcloud`, `xcrun`, `sentry-cli` and `node`, and reads what each was
given. **Each guard is seen red once, on committed work, before the pull request is opened; the list
goes in the commit message.** *(Done: §14.4.)*

| # | The guard | The fault it must catch |
|---|---|---|
| V1 | the build is handed `--build-name` with the app's number, on iOS and on Android, for each app | the flag removed from the real command; the two lines swapped |
| V2 | the number comes from the copy's versions file: its pubspec says another number, and the real file of this repository says others again | the script reading the pubspec; the script reading a file relative to the folder it was started from |
| V3 | no file: refused before any secret is read, and nothing is built | a fallback to the pubspec |
| V4 | no line for the app, two lines for it, or a malformed value (`0.0`, `0.0.1.2`, `0.0.01`, `v0.0.1`, `0.0.1+3`, empty, a comment after the number, a Windows line ending): refused the same way, and the message names the app | a loose pattern; the first line taken when there are two |
| V5 | the Sentry release in what the script prints carries the file's number | the release named from the pubspec |
| V6 | iOS: an IPA that holds another well-formed version, another build number, or no version at all is refused, renamed, and no upload command is printed | the read-back removed; a value compared with itself; a missing value let through |
| V7 | Android: the same, on the bundle's manifest | the same |
| V8 | the real file, read by the script's own reader: exactly the two apps, each a well-formed number. *(As built: the real file is committed into the copy and the real script is run once per app; each build is handed the number the file gives that app)* | a third line, a missing app |
| V9 | the listing's document names the number of the file for the client app's page: the one cell of [app-store-forms-client.md](app-store-forms-client.md) §1, read by `app_store_forms_client_test.dart` | the file raised and the document left behind |

**How they are written, so that none passes on the fault it names:**

- V1 and V5 read what the stand-in `flutter` was given and what the script printed, never the
  script's text: its closing notes are written inside the script and would match a search of it;
- V3 and V4 assert the version refusal's own sentence. The script's earlier checks refuse a test
  file that is not committed and pushed with the same exit code and no secret read, so an exit code
  proves nothing here; each case commits and pushes its file in the copy first;
- V6 and V7 give the script a valid file that holds a wrong number, not a broken one.

**What changes in the tests that exist** [O, read in the file]:

- the copy of the repository the tests build holds a pubspec at `0.0.1+1` and no versions file, so
  every run of the script there would be refused. It gets a versions file, committed, with two
  numbers that are neither each other's, nor the pubspec's, nor the real file's: a script reading the
  wrong place then gives a wrong answer instead of the right one by luck;
- three tests name a release from that pubspec (`com.myweli.pro@0.0.1+1`, `com.myweli.app@0.0.1+1`,
  `com.myweli.pro@0.0.1+4`): they name the versions file's numbers instead;
- the stand-in `flutter` writes an IPA and a bundle that hold no version. It writes into them the
  `--build-name` and the `--build-number` it was given and, on a switch, other ones: those are V6's
  and V7's faults.

The test « the premise: pubspec still carries the frozen +1 » stays as it is. The reader of §3.3 has
its own self-test, run by a test, as `tool/verify_android_tls.py` has.

**What no test here can see:** what Apple answers to a 0.0.1 (§5.1); that a real `flutter build`
carries the flag into the file, which the read-back of §3.3 checks at each store build; what App
Store Connect's page is renamed to.

---

## 9. Rollout

Each step waits for the one before. Nothing touches production.

1. **The owner answers §11.**
2. **One pull request**, opened and merged on the owner's word: this plan with its answers,
   `mobile/store_versions.yaml`, the script, the reader, the tests of §8, and the documents:
   [consumer-store-packet.md](consumer-store-packet.md) (decision 163 replaced),
   [app-store-forms-client.md](app-store-forms-client.md) §1 (the page is renamed to 0.0.1),
   [app-store-forms.md](app-store-forms.md) §11.2 (how a version is raised),
   [store-build-sentry.md](store-build-sentry.md) (where the release's name comes from),
   [consumer-app-store-screenshots.md](consumer-app-store-screenshots.md) (build 1005 set aside), the
   BACKLOG and the roadmap entry. The plan was written on a branch named for documents; the pull
   request that carries code is opened from a branch named for the change.
3. **The owner cuts the client's iOS build**, from `main`, in the main folder, with the runbook's
   whole sequence. The script reads the IPA back (§3.3) and asks Apple to validate it: §5.1 is seen
   there.
4. **The new build's commit is compared with the screenshots'**, `6dfde615`, as build 1005's was.
   Expected under `mobile/`: the new file, the pubspec's comment, the tests. A frame is shot again
   only if a screen changed.
5. **The owner uploads the build** with the command the script prints, then makes its tag.
6. **The page**, in the listing's lot and on the owner's word: « 1.0 » renamed to 0.0.1, the build
   attached.
7. **The records.**

**Where it stands (2026-12-27).** Steps 1 to 5 are done: the answers and the pull request (§14), then
the build, its comparison, its upload and its tag (§15;
[consumer-app-store-screenshots.md](consumer-app-store-screenshots.md) §19.17). Step 6 was done by
the owner the same day, and read back ([app-store-forms-client.md](app-store-forms-client.md) §11).
Step 7 is §15 and its roadmap entry.

**MyWeli Pro needs no build now.** Its next App Store build needs its line raised to 0.0.3 first:
0.0.2 is approved there, and an approved version takes no new build (§5.1) [I]. That is not new: with
the shared line, the pubspec would have had to be raised the same way, and MyWeli's first release
would then have said 0.0.3.

---

## 10. Definition of done

- [x] The owner's answers to §11, recorded in the BACKLOG (2026-12-26, « Approve as recommended »).
- [x] `mobile/store_versions.yaml`, the script, the reader and the tests of §8; each guard seen red,
      the list in the commit message (§14.4).
- [x] `flutter analyze` at 0, format clean, `flutter test test/infra` green; the backend tests that
      read these files green (§14.6).
- [x] The documents of §9 step 2 updated in the same pull request; this plan's status updated.
- [x] Feature branch and pull request; CI green; no attribution line (#1036: 13 checks of 13 on its
      head `50bf7c2e`; merged on the owner's « Merge 1036 », `f9389e3d`, 2026-12-26 at 21:05 UTC).
- [x] A client build cut by the owner whose IPA says 0.0.1: build 1007, 2026-12-27. Read here with
      the script's reader; Apple's validation seen in the validation tool's own log, and its upload
      taken (§15). What the script itself printed was not read.
- [x] Its commit compared with the screenshots': no frame is shot again
      ([consumer-app-store-screenshots.md](consumer-app-store-screenshots.md) §19.17).

---

## 11. Questions for the owner — answered on 2026-12-26

**The owner's answer, for the four: « Approve as recommended ».** Each is recorded in the BACKLOG as
decisions 462 to 465, and decision 163 is marked replaced there.

462. **MyWeli's first release is 0.0.1, and each app counts its own versions from now on; MyWeli Pro
     stays at 0.0.2 and goes on from there?** It replaces decision 163.
     *Recommended: yes.* It is what you asked for, and by what developers report of Apple's rule it
     is possible only before MyWeli's first release.
463. **The two numbers live in one small file, `mobile/store_versions.yaml`, and the build script
     refuses to build an app whose number is missing or malformed; the pubspec's line stays for local
     builds, with a comment?** *Recommended: yes.* The other places are worse: a number written in the
     script is data inside a guarded file, and a number for one app only beside the pubspec keeps the
     two apps tied.
464. **One number per app on both stores: MyWeli's first release on Google Play is 0.0.1 too?**
     *Recommended: yes.* One app, one number, whatever the store.
465. **Build 1005 is set aside, the next client build is cut after the change is merged, its commit is
     compared with the screenshots' again, and one pull request carries this plan and the change?**
     *Recommended: yes.* If Apple refuses 0.0.1, a small pull request puts the client's line back to
     0.0.2 and the build is cut again (§5.1).

---

## 12. Not verified

| What | Who can check it, and when |
|---|---|
| ~~That Apple accepts a 0.0.1 build for an app that already holds 0.0.2 builds, none approved~~ | **Seen on 2026-12-27, build 1007 (§15):** validated, uploaded and processed as valid [O] |
| That `--build-name` reaches the IPA and the bundle on a store build | **The IPA: seen on build 1007 (§15) [O].** The Android bundle [I]: the script's read-back (§3.3), at the first Android build cut with the flag |
| That an export never changes the numbers the build was given [O on builds 1005 and 1007] | the same read-back |
| That a later Android build tool writes the bundle's manifest the same way [I] | the same read-back: it refuses what it cannot read |
| ~~Whether build 1005 was uploaded~~ | **It was not (2026-12-27):** its day has a validation log and no upload log (§15), and TestFlight's « Build Uploads » lists two uploads for this app, 978 and 1007 [O] |
| ~~Which client builds App Store Connect holds, and at which versions~~ | **Read in TestFlight on 2026-12-27:** 978 (0.0.2) and 1007 (0.0.1), no other [O] |
| Who tests the client app through TestFlight | Two groups, « test » and « test 1 »; build 978 has 2 installs, build 1007 none, read on 2026-12-27 at the submission, before the owner's try of 1007 [O]. Who they are [U]: the owner |
| How Sentry lists and orders a 0.0.1 after a 0.0.2 on this project [I] | Sentry's page, after the first report of the new build |
| Which track of Google Play holds August's client upload, and that Google Play takes a 0.0.1 after it [U, I] | Play Console; MyWeli's first upload there |

---

## 13. The independent reading (2026-12-26)

One reader, given the plan and the code and asked to refute it. **Ten findings, none blocking.** Each
was checked in the files before it was taken in.

| # | The finding | What was checked, and what changed |
|---|---|---|
| 1 | The tests' copy of the repository has no versions file, its pubspec says the client's planned number, and its stand-in build writes no version | read in the test file. §8 now says what changes in the tests that exist |
| 2 | Five guards could pass with their fault present | §8: the refusal's own sentence, valid files with wrong numbers, the one cell, the real file read by the script's reader, more malformed cases |
| 3 | The read-back read the archive; Apple receives the IPA | build 1005's IPA read: `0.0.2`, `1005`. §3.3 reads the IPA, and the build number with it |
| 4 | « No reader » for the Android bundle was overstated | build 960's bundle read: both numbers in clear. §3.3 reads the bundle too (V7) |
| 5 | Google Play already holds a client upload | the audit's line and the pubspec of August read. §1, §2, §5.6, §12 |
| 6 | « One line » to raise a version against the guard on the document; a relative path read before the script changes folder | the script's lines 49, 212, 282 read. §3.2 point 1, §3.4, §5.1, question 465 |
| 7 | MyWeli Pro's next App Store build cannot reuse 0.0.2 | follows from §2 and §5.1. Header, §9 |
| 8 | Several statements stronger than their evidence | marks added in §5.1 and §5.2; Sentry's ordering read in Sentry's pages (§5.3) |
| 9 | Three small facts of §2 (the user agent is Android's only; the Xcode value is the test target's; the console's build takes the pubspec's line) | read in the files. §2, §4 |
| 10 | The roadmap entry said « documents only » where question 465 puts the code in the same pull request | the entry says « at this stage »; §9 step 2 names the branch |

---

## 14. The build (2026-12-26): what was built, where it differs, each guard seen red

Built on the branch `chore/store-version-per-app`, on the owner's « Approve as recommended ». Three
commits after the plan's: the change (`0f9ff515`), two fixes found while checking it (`8065b981`),
and this record.

### 14.1 What was built

| File | What it is |
|---|---|
| `mobile/store_versions.yaml` (new) | `consumer: 0.0.1`, `pro: 0.0.2` |
| `tool/release_build.sh` | reads the file before any secret and refuses a missing or malformed one; `--build-name`; the Sentry release named with the same number; the read-back on both platforms |
| `tool/store_artifact_version.py` (new) | reads the version and the build number in an IPA or an Android bundle; its own self-test, 37 verdicts |
| `mobile/pubspec.yaml` | a comment at the end of the version line; the value does not change |
| `mobile/test/infra/release_build_test.dart` | 34 new tests (guards V1 to V8); the tests' copy of a repository gets its own versions file and a pubspec that says a third number |
| `mobile/test/infra/app_store_forms_client_test.dart` | 1 new test (guard V9) |
| The documents of §9 step 2 | updated in the same pull request |

No file under `mobile/lib`, `mobile/ios`, `mobile/android` or `backend` changed [O, the diff].

### 14.2 Where the build differs from the plan

Each is also noted where the plan says otherwise (« As built »).

1. **The pubspec's comment is at the end of the version line**, not above it: documents cite this
   file by line number (§3.1).
2. **The file is read just after the build number is counted**, so one progress line says both;
   still before any secret (§3.2).
3. **The file is judged whole.** A build of one app is refused when the other app's line is wrong
   too (§3.2).
4. **The Android manifest is not text.** The reader decodes the build tools' binary form of it. The
   build number is there twice, as text and as a compiled whole number, and the reader refuses a
   bundle where the two differ. A bundle with two manifests is refused (§3.3).
5. **V8 runs the real file through the real script**, once per app (§8).
6. **The tests' stand-in `flutter` takes the pubspec's version when it is given none**, as a real
   build does: a script that drops the flag then produces a file with the shared number, and the
   read-back refuses it.
7. **One assertion more than planned:** after a refusal of the built file, nothing more is printed
   (§14.4 says why).

### 14.3 Tried on real files of this Mac, read only

| File | Asked for | Answer |
|---|---|---|
| the client app's IPA, build 1005 | 0.0.2 and 1005 | accepted [O] |
| the same | 0.0.1 and 1005 | refused: « holds version 0.0.2, not 0.0.1 » [O] |
| the same | 0.0.2 and 1006 | refused: « holds build 1005, not 1006 » [O] |
| MyWeli Pro's Android bundle, build 960 | 0.0.2 and 960 | accepted, text and compiled number agree [O] |
| the same | 0.0.3 and 960; 0.0.2 and 96; 0.0.2 and 961 | refused, each [O] |
| MyWeli Pro's IPA, build 960 | 0.0.2 and 960 | accepted [O] |

So the reader reads real store files. What it has not seen is a real build made **with** the new
flag: that is the owner's next client build (§12). *Seen on 2026-12-27: §15.*

### 14.4 Each guard seen red

34 faults, put in one at a time on committed work (`8065b981`), each checked to have changed the
file, the tests run, the file restored, the tree checked clean. **34 of 34 turned red, and each time
the tests written for that fault were among the red ones.** « Tests red » counts every test of the
group that failed: one fault often breaks several.

| # | Guard | The fault put in | Tests red |
|---|---|---|---|
| 1 | V1 | the flag --build-name removed from the real command | 10 |
| 2 | V1 | the flag removed AND the read-back switched off (the flag's own assertion) | 14 |
| 3 | V1 | the other app's line taken (the two lines swapped) | 12 |
| 4 | V2 | the script takes the pubspec's number again | 8 |
| 5 | V2 | the file read relative to the folder the script was started from | 26 |
| 6 | V3 | no file: a fallback to the pubspec's number | 1 |
| 7 | V3, V4 | a secret read before the versions file is judged | 19 |
| 8 | V4 | a loose pattern (no anchors, any run of digits and dots) | 9 |
| 9 | V4 | a line that is not a version line is skipped, not refused | 14 |
| 10 | V4 | two lines for the app: the last one taken | 1 |
| 11 | V4 | two lines for the other app let through | 1 |
| 12 | V4 | no line for the app: the build goes on with no number | 1 |
| 13 | V4 | no line for the other app let through | 1 |
| 14 | V4 (control) | comments and blank lines refused as malformed | 25 |
| 15 | V5 | the Sentry release named from the pubspec | 4 |
| 16 | V6 | iOS: the IPA is not read back | 6 |
| 17 | V7 | Android: the bundle is not read back | 6 |
| 18 | V6, V7 | the reader compares a value with itself | 5 |
| 19 | V6, V7 | the reader lets a missing value through | 5 |
| 20 | V6, V7 | a refused file is not renamed: it stays where an upload finds it | 8 |
| 21 | V6, V7 | a refused file does not stop the script | 8 |
| 22 | V6 | iOS: the IPA is read back only after Apple was asked to validate it | 4 |
| 23 | V8 | a third line in the real versions file | 1 |
| 24 | V8 | an app missing from the real versions file | 1 |
| 25 | V9 | the real file raised, the listing's document left behind | 1 |
| 26 | V9 | the listing's document changed, the file left behind | 1 |
| 27 | V9 | the listing's document no longer says which number to type | 1 |
| 28 | reader | a number field (a resource id) cannot be read | 1 |
| 29 | reader | every length-delimited field of an attribute read as text | 1 |
| 30 | reader | every top-level field taken for a root element | 1 |
| 31 | reader | the compiled versionCode is not compared with the text | 1 |
| 32 | reader | two manifests in a bundle: the last one judged | 1 |
| 33 | reader | two android:versionName: the last one judged | 1 |
| 34 | V3, V4 | the refusal does not name the app being built | 19 |

**The first run found a guard that could not fail.** On the change's first commit (`0f9ff515`), 26
of 27 faults were red. Fault 21 was not: with the script no longer stopping after it refused a built
file, all 34 tests still passed. The script went on, and ended in an error only two steps later,
when another step could not rename a file already renamed. The V6 and V7 tests now check that the
read-back's own line is the last one printed, and that the refusal is the last thing said. Fault 21
then turns 8 tests red.

### 14.5 The second independent reading (2026-12-26, of the code)

One reader, given the committed files and asked to refute them. It rebuilt the tests' copy of a
repository by hand, ran the script under the Mac's own bash 3.2, and put its own faults in.
**No blocking finding**: it found no way for a wrong version to ship, and both real files read
right. Each finding was checked before it was taken in.

| # | The finding | What was done |
|---|---|---|
| 1 | The reader's self-test built Android manifests simpler than a real one: three one-line faults in the decoder left it at 30 of 30 and refused the real bundle with its true numbers | the self-test builds a manifest shaped like build 960's; faults 28 to 30 are those three, now red |
| 2 | The plan cited this section and a list in the commit message before either existed | this section; the list is in this commit's message |
| 3 | The read-back's own stop was held by no test | the same finding as fault 21; fixed as above |
| 4 | The reader judged the build number's text, not its compiled number | it compares the two (fault 31) |
| 5 | A bundle with two manifests was judged on the last one | refused (fault 32) |
| 6 | Small gaps: no self-test for two `versionName`; a refusal of the versions file not checked to name the app; V8 failing on a type error instead of its reason; a wrong call printing one line of help | each fixed (faults 33 and 34 for the first two) |

**Left as they are, with the reason:**

- a versions file that holds a NUL byte is read by bash up to that byte. Guard V8 refuses such a
  file before it can be merged, and a store build is only made from `main`;
- two lines of the V7 tests (Apple not called, no upload command for Apple) cannot fail on Android.
  They are shared with the iOS tests, where they can;
- which of the two forms of the build number Google Play reads is not verified [U]. The reader now
  refuses a bundle where they differ, so the question no longer decides anything.

It also confirmed, on its own: the versions file under bash 3.2 (a BOM, a tab, two spaces, a
Windows line ending, a no-break space are refused; no final line break and trailing blank lines are
accepted); the reader under three Python versions; IPA shapes that hold an extension, a watch app
or a `Symbols/` folder.

### 14.6 Checks

`flutter analyze`: 0. Format: clean. `flutter test test/infra`: 471 pass (436 before, 35 new).
The backend tests that read the pubspec, the script or these documents: 57 pass. `git diff --check`:
clean. The roadmap log builds. Not run here: the other test folders of the app (no file of the app
changed) and CI, which runs on the pull request.

---

## 15. The first build with its own number (2026-12-27): MyWeli's build 1007

Everything here was read on 2026-12-27 on this Mac, without changing a file of the main checkout [O],
unless a line is marked otherwise. The comparison with the screenshots' commit is in
[consumer-app-store-screenshots.md](consumer-app-store-screenshots.md) §19.17.

**The merge.** #1036 was merged on 2026-12-26 at 21:05 UTC, on the owner's « Merge 1036 »
(`f9389e3d`): one squash commit, whose tree is that of the head the checks ran on (`50bf7c2e`, 13 of
13), with no attribution line. `main`'s CI passed on it, ten jobs of ten. Its separate iOS build check
first ended red: its one job waited fifteen minutes for a macOS runner and was cancelled before any
step ran. Run again once, it passed.

**The build,** cut by the owner in the main checkout, in their own Terminal:

| What | Read |
|---|---|
| the checkout | `main` at `f9389e3d`, clean; 1007 commits up to it |
| the IPA's `Info.plist` | `com.myweli.app`, version `0.0.1`, build `1007` |
| the script's reader on that IPA, asked 0.0.1 and 1007 | accepted |
| the same, asked 0.0.2 and 1007 | refused: « the IPA holds version 0.0.1, not 0.0.2 » |
| the same, asked 0.0.1 and 1005 | refused: « the IPA holds build 1007, not 1005 » |
| `mobile/store_versions.yaml` inside the IPA | absent |

So `--build-name` reaches the IPA on a real store build, and the export left both numbers as they
were given (§12). What the script itself printed was not read. It asks Apple to validate an IPA only
after its own read-back of that IPA [O: the script's order], and Apple was asked: the read-back passed
there [I].

**Apple's answers,** the open point of §5.1:

- *the validation:* the validation tool's own log on this Mac ends at 09:08 UTC with « No errors
  validating archive », for `com.myweli.app`, short version 0.0.1, bundle version 1007, with no
  warning;
- *the upload,* by the owner at 09:20 UTC: the end of their Terminal, pasted into the session, and the
  tool's log of that run both say « UPLOAD SUCCEEDED with no errors », `BUILD-STATUS: VALID`,
  `BUNDLE-SHORT-VERSION-STRING: 0.0.1`, `BUNDLE-VERSION: 1007`, `BUILD-AUDIENCE-TYPE:
  APP_STORE_ELIGIBLE` and `IMPORT-STATUS: VALID`.

**Apple accepts a 0.0.1 for an app whose earlier builds say 0.0.2.** The fallback of decision 465,
the client's line put back to 0.0.2, is not needed.

**The tag.** `store/ios/consumer/1007` points at `f9389e3d`: made and pushed on the owner's « Make the
tag », and read back on GitHub. By the script's rule for a commit that is already a store build, a
second iOS client build from this commit is now refused [I: the script was not run again].

**Build 1005** was not uploaded with the script's tool from this Mac: its day has a validation log
and no upload log. No tag is made for it (§5.5).

**Where Apple's answer can be read again.** The validation tool writes one log per run in the user's
`Library/Logs/ContentDelivery/com.apple.itunes.altool/`. A validation that passed ends with « No
errors validating »; an upload that passed holds « UPLOAD SUCCEEDED ». These logs hold the two App
Store Connect identifiers and session tokens: they are read through a filter that hides them, never
printed whole. No log of a refusal exists on this Mac yet, so the passing sentence is what is looked
for, never the absence of an error.

**Still not verified** (§12): the Android bundle on a build cut with the flag; how Sentry orders a
0.0.1 after a 0.0.2; Google Play's answer to a 0.0.1; the build's row in App Store Connect, where no
page was opened. **Still to do,** each on the owner's word: the Sentry commands the script printed;
the version of the listing renamed « 1.0 » → 0.0.1 and the build attached (§9 step 6).

**Done later the same day.** The owner ran the Sentry commands (10:41 to 10:44 UTC). Sentry's server was
read at 10:46 UTC: the obfuscation map and the archive's five debug identifiers are there, and the
release `com.myweli.app@0.0.1+1007` holds 29 commits, the last one `f9389e3d`. The owner renamed the
version and attached the build; both were read back on the page.
