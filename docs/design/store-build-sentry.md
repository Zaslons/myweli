# Store builds and Sentry: readable Dart type names, and each release's own commits — design spec

| | |
|---|---|
| **Status** | **Approved 2026-12-15**, the owner's « Approve as recommended » on §10 (decisions 333–338, [BACKLOG](../BACKLOG.md)). **Built** the same day on `fix/store-build-sentry`, **merged** that night in [#985](https://github.com/Zaslons/myweli/pull/985) (`c6274a2a`); the first tags pushed on 2026-12-16 (§12); first real builds, 960 on both platforms, on 2026-12-18 (§13) |
| **Owner** | Sadreddine |
| **Last updated** | 2026-12-22 (§13: the first real builds; the 100 commits Sentry keeps; G17) |
| **PRD ref / phase** | Observability, release tooling ([observability-error-reporting.md](observability-error-reporting.md) §9.5, B9.2/B9.4) · V1 |
| **ROADMAP entry** | `docs/roadmap/entries/2026-12-15-store-build-sentry.md` (added with the build) |
| **Skills checked** | myweli-dev-guardrails ✓ · myweli-verification-guardrails ✓ |

## 1. Goal & scope

`tool/release_build.sh` builds every store artifact. Its last section prints the
`sentry-cli` commands for the operator: it never runs them, because it never holds the
Sentry token. Two defects were found in that section.

| # | Observed | Cause, and how it was checked |
|---|---|---|
| 1 | **Dart type names are obfuscated in Sentry (2026-12-15).** One handled error, a `PlatformException` « [firebase_messaging/unknown] java.io.IOException: FCM Registration failed! » from Google's test emulator, is issue MYWELI-APP-F titled « YJ » for builds 788 and 794. For build 956 it is a new issue, MYWELI-APP-G, titled « eK ». The titles cannot be read, and each build that renames the class splits the error into a new issue. | `--obfuscate` renames Dart classes, and Sentry titles an issue with the exception's `runtimeType`. Stack frames are readable, because the debug files are uploaded. A type name needs a different file: the build's **obfuscation map**. No build has ever written one. Checked in Sentry's server code (§2.1). |
| 2 | **Build 956's release `com.myweli.pro@0.0.2+956` had 0 commits.** The printed `set-commits --commit "Zaslons/myweli@<sha>"` named one commit. Done again by hand with `c4bf8c63…..f11276df…`, Sentry then stored the commits. | Given one commit, Sentry starts the range at the head commit of the **newest release of any app in the same project**. That project, `myweli-app`, holds both apps on both platforms (and per the session that fixed it, Vercel's per-commit releases). Read in Sentry's code (§2.2); the Vercel part is reported, not re-checked here. |

**In scope:** the script's build flags (one option added), new checks after the build,
its printed Sentry commands, its tests (`mobile/test/infra/release_build_test.dart`), and
the docs that describe the step: [DEPLOYMENT.md](../DEPLOYMENT.md) Phase F step 4,
[android-play-release.md](android-play-release.md) §4 step 5,
[app-store-forms.md](app-store-forms.md) §11.5, and
[observability-error-reporting.md](observability-error-reporting.md) §9.5.

**Out of scope:**
- Running anything against Sentry, a store or a console.
- Retitling MYWELI-APP-F and G: their builds never wrote a map (Q6).
- The Sentry Dart plugin (§3.6).

## 2. What Sentry needs: read on 2026-12-15, with an experiment

### 2.1 Type names

- **The flag.** `--extra-gen-snapshot-options=--save-obfuscation-map=<file>` is Flutter's
  documented flag. Sentry's Flutter docs require it for « Symbolicated Issue Title », on
  iOS and Android only.
- **The upload.** sentry-cli 3.8.0 (installed here) has
  `sentry-cli dart-symbol-map upload <map> <debug file>`. The map must be a JSON array of
  strings of even length, and the debug file must hold exactly one debug ID. Source: its
  `upload.rs` at tag 3.8.0.
- **What the server does with it** (`sentry/lang/dart/utils.py`, `event_preprocessors.py`).
  Before grouping, it looks the map up by the debug IDs in the event's `debug_meta`. It
  then rewrites `exception.type` (the raw value is kept as `raw_type`) and every
  « Instance of 'xY' » in the message. Because this happens before grouping, one error
  keeps one issue across builds that each carry a map.
- **One upload per debug file, each a different file.** Sentry's own Dart plugin (3.7.0,
  `symbol_maps/`) uploads the map once per debug file:
  - Android: each `app.android-*.symbols`.
  - iOS: `App.framework.dSYM/Contents/Resources/DWARF/App`.

  Before each upload it puts `["SENTRY_DEBUG_ID_MARKER", "<debug id>"]` at the head of the
  map. The reason is that the server dedupes maps by checksum: a second, identical map
  gets « ok » back, but it stays attached to the **first** debug ID, and sentry-cli exits
  0. That is sentry-dart-plugin#401, where about 85 % of arm64 maps were missing in one
  user's CI. The marker is a harmless pair: a UUID never matches a Dart name.
- **A real dry-run needs no token.** Without a token, the upload reads the debug ID and
  validates the map, then stops at « Auth token is required ». As a control, an odd-length
  map fails with « expected an even number of entries », and `{}` fails with « expected a
  JSON array of strings ». Both observed.

**The experiment.** A `flutter create` template app, Flutter 3.47.9, in a scratch folder;
nothing was signed or uploaded. Each Android build had three ABIs; iOS was
`flutter build ipa --no-codesign`.

| Question | Observed |
|---|---|
| Does the flag change the obfuscation? | **No.** Every `libapp.so` (armeabi-v7a, arm64-v8a, x86_64) and the iOS `App` are byte-identical with and without the flag, and `App` keeps the same UUID. |
| Does the map end up in the artifact? | **No.** The AAB has 83 entries either way, and `Runner.app` 49 files either way. Neither holds an entry named like the map or a byte-identical copy of it. **A trap for the guard:** every AAB holds R8's `BUNDLE-METADATA/com.android.tools.build.obfuscation/proguard.map`, so a guard that refuses on the word « obfuscation » would refuse every real build. |
| What if the map's folder is missing? | **The build fails** on both platforms: « Unable to write file », gen_snapshot exit 255. The script must create the folder. |
| A path with a space (the checkout is « beauty app »)? | Works on both platforms. |
| One map for three ABIs? | One file, written by each ABI's gen_snapshot, and the last writer wins. Built per ABI, arm64 and x64 give the same map. arm differs only in **453 library paths**: 0 of 17,303 type and member names differ. Type names are what Sentry reads, so one map paired with each ABI's debug file is right, as Sentry's plugin assumes. Measured on the template app, INFERRED for MyWeli. |
| Which iOS debug file? | `app.ios-arm64.symbols` and the archive's `App.framework.dSYM/…/App` carry the same debug ID. The design follows the plugin and uses the dSYM. |

Build 956's own symbols, read locally with no token, hold one debug ID each: arm
`e3c8b3ee…`, arm64 `457fae7e…`, x64 `fbd1246b…`. The full record is in the session notes,
`store-build-sentry-findings.md`.

### 2.2 Commits

`Release.set_refs` hands the refs to `fetch_commits`, where `get_start_sha_for_ref` uses
`previousCommit` (sent for `PREV..SHA`) when it is given. Otherwise it starts at the head
commit of `get_previous_release()`, the newest release by date sharing a project with this
one, whatever its app or platform (`models/release.py`, `tasks/commits.py`).

On main, each recorded store build's commit count is its build number: 29daa5ed = 781,
e8ec333c = 788, c4bf8c63 = 794, f11276df = 956. But main has one merge commit (#286), so
a build number cannot be turned back into a SHA by position. The repository has no tags,
no rulesets, and no workflow triggered by a tag.

## 3. Design: Defect 1, the type names

### 3.1 The build writes a map, and only adds that

After `cd mobile`, the map's folder is set to
`$PWD/build/obfuscation/<platform>-<flavour>/`. This is an absolute path, it is
git-ignored through `mobile/build/`, and it sits outside `build/symbols/` so the debug-files
upload never scans it. The folder is removed and created again before the build, so the
build cannot fail on a missing folder and no earlier run's map can be read as this one's.

`COMMON` gains `--extra-gen-snapshot-options=--save-obfuscation-map=<folder>/obfuscation.map.json`.
`--obfuscate` and `--split-debug-info=build/symbols/<flavour>` stay as they are.

### 3.2 After the build, before anything is printed

The new checks run in the same place as today's refusals:
- **Android:** after the TLS gate and the R8 mapping check.
- **iOS:** after the archive is parked and before App Store Connect validation, so that a
  refused IPA is never sent to Apple.

A refusal stops everything and prints nothing after it. The artifact is renamed `.refused`
on Android, as today, and on iOS too, so it cannot be uploaded by mistake. The checks are
done by a new `tool/dart_symbol_map.py`, run as `python3 -I`, like the TLS verifier:

1. **The map is real.** It exists, starts with `[`, is a JSON array of strings, and has an
   even, non-zero length. If two ABIs ever overlapped their writes, the result fails here.
2. **It is not inside the artifact.** No entry of the AAB or IPA zip has the map's
   basename, and no entry is byte-identical to it (entries are compared by size first).
   This guard cannot see the map's content embedded inside another file; nothing in the
   build does that today.
3. **The debug files are this build's own.**
   - Android: the `build/symbols/<flavour>/app.android-*.symbols` newer than a marker made
     just before `flutter build`, the same method that finds the IPA. Older files from an
     earlier build stay in place and are never paired.
   - iOS: `<parked archive>/dSYMs/App.framework.dSYM/Contents/Resources/DWARF/App`.
   - None found: refused.
4. **One debug ID each.** It is read with Sentry's own tool:
   `"$SENTRY_CLI" debug-files check --json <file>`, a local read with no token, with
   `SENTRY_DISABLE_UPDATE_CHECK=true`. Zero IDs, or more than one, is refused.
5. **One marked copy per debug file:** `<folder>/<debug id>.json`, which is
   `["SENTRY_DEBUG_ID_MARKER", "<debug id>", …the map]`. Each copy differs from the others,
   so the server's dedupe cannot move one onto another debug ID. This holds even when two
   builds, or the two platforms of one app, write the same map.

### 3.3 sentry-cli at build time

The script now runs `sentry-cli` for the step 4 read only. It finds the binary in
`SENTRY_CLI`, defaulting to `sentry-cli` on `PATH`. On this Mac it is not on `PATH`, so the
call is:

```bash
SENTRY_CLI=~/.local/sentry-cli/node_modules/@sentry/cli-darwin/bin/sentry-cli \
  ./tool/release_build.sh android pro
```

It is checked **before any secret is read**, like the App Store Connect key: if
`"$SENTRY_CLI" dart-symbol-map upload --help` fails, the build is refused and the error is
printed, not hidden. The script still never holds the token.

### 3.4 What is printed

After today's `debug-files upload`, one command per pair:

```text
  sentry-cli dart-symbol-map upload -o myweli -p myweli-app \
      mobile/build/obfuscation/android-pro/457fae7e-fcd2-3578-b5fd-bf2e8b893286.json \
      mobile/build/symbols/pro/app.android-arm64.symbols
```

Then the server read, because sentry-cli's exit 0 proves nothing (§2.1):
`GET /api/0/projects/myweli/myweli-app/files/dsyms/` must list, **for each of these debug
IDs** (printed), one entry with `symbolType` `dartsymbolmap`. Read the list, not
`?query=`, which answers empty (app-store-forms §12).

### 3.5 What it does not fix

Builds 788, 794 and 956 have no map, so their events keep « YJ » and « eK ». The first
build with a map will most likely open one new issue per error, titled with its real
type, and then keep it across builds (INFERRED from the grouping order in §2.1).

### 3.6 Rejected alternatives

- **The Sentry Dart plugin** (`sentry_dart_plugin`). It uploads by itself, so the token
  would live in the build. It is a new dependency in `mobile/pubspec.yaml`, its uploads
  overlap the printed ones, and it dropped exactly these uploads silently until
  2026-05-28 (#401, #403). The script copies its pairing and its marker instead.
- **Reading debug IDs in Python.** This would rebuild Sentry's ELF and Mach-O ID rules,
  including the byte swap seen above (`code_id` `eeb3c8e3…` → `e3c8b3ee…`). sentry-cli is
  the reference implementation, and the operator needs it anyway.

## 4. Design: Defect 2, each release's own commits

### 4.1 The record: one git tag per store build

The record is a git tag, `store/<platform>/<flavour>/<build>`, for example
`store/android/pro/956`. It points at the build's commit and is pushed to `origin` once
the store has **accepted** the upload:
- iOS: `altool --upload-package` succeeded.
- Android: the AAB is saved in a Play release.

The script prints the two commands at the end, to be run on the owner's yes:

```text
  git tag store/android/pro/957 <HEAD sha>
  git push origin refs/tags/store/android/pro/957
```

Tags are shared, they survive `flutter clean` and a re-clone, and they mark exactly what
reached a store. A build that was made and never uploaded never moves the start of the
next range.

### 4.2 How the script finds the start

These steps run right after the existing `origin/main` check, before any secret is read:

1. **Fetch the tags:** `git fetch --quiet --no-tags origin 'refs/tags/store/*:refs/tags/store/*'`,
   with no `+`. A tag that moved on `origin` makes the fetch fail, and the build is
   refused. A store tag never moves.
2. **List the candidates:** `git tag --list "store/<platform>/<flavour>/*" --merged HEAD`,
   then take the highest build number.
3. **Checks, each a refusal:**
   - The tag's name ends in digits.
   - Those digits equal `git rev-list --count` of the tag's commit, so a mislabelled tag
     cannot shift the range.
   - **HEAD itself is not tagged** for this platform and flavour. If it were, this commit
     has already been accepted with this build number, and the store would refuse it
     again after a ten-minute build.
4. **A build shipped on both platforms.** The release name is
   `<bundle>@<version>+<build>` and the bundle ids are the same on both platforms, so
   such a build shares **one** Sentry release. *(2026-12-26:)* the version in that name is
   the app's own line of `mobile/store_versions.yaml`, the same on both platforms, and no
   longer the pubspec's ([store-version-per-app.md](store-version-per-app.md) §3.2). If the other platform already has a tag at
   HEAD, the start is the **older** of the two platforms' previous builds (the union). Each
   platform's users then see every commit that is new to them. `set-commits` replaces, so
   the second build's printed range is the one that stays. *(Built 2026-12-15:)* when only
   one of the two platforms has a previous build, the range starts there; when neither has
   one, no `set-commits` is printed (§4.3). The other platform's build is seen **only
   through its tag**: two builds of one commit made before either tag is recorded each
   name their own range, and the last `set-commits` wins. So the record text asks for
   the tag before the other platform is built from the same commit (found by the
   independent audit, §11).

### 4.3 What is printed

```text
  sentry-cli releases -o myweli -p myweli-app new "com.myweli.pro@0.0.2+957"
  sentry-cli releases -o myweli set-commits "com.myweli.pro@0.0.2+957" \
      --commit "Zaslons/myweli@<previous sha>..<HEAD sha>"
```

It then names its own check: from `store/android/pro/956`, `git rev-list --count` gives
**N commits**. Read the release on the server: its `commitCount` must be N. A smaller
number means the range was truncated (Sentry caps long ranges with a server setting whose
value is not known here) or the fetch failed. For build 956, this read would have shown
0 against 162.

*Corrected 2026-12-22:* the value is known now, by measuring: **100**. Past that, N is not
what the server shows, so the script prints 100, with N beside it (§13).

**With no earlier store build of that app and platform** (for example the consumer app's
first build), `releases new` is printed, but `set-commits` is not. A sentence says why: with
one commit, Sentry would pick the start itself, which is how 956 got 0. A first release has
no earlier build to compare with.

### 4.4 Rejected alternatives

- **A committed list of store builds.** It is correct only after a records PR merges. A
  build made before that merge silently gets a range that is too long.
- **A state file under `mobile/build/`.** It is lost by `flutter clean`, and it moves even
  when a build is never uploaded.
- **The operator types the previous SHA.** That is the placeholder-in-a-runbook failure
  this script exists to remove (its own header).
- **Ask Sentry.** That needs the token, which the script never holds.
- **Build number → SHA by position.** Not safe, because main has a merge commit (§2.2).

## 5. Security

- **No new secret.** Nothing new is read, held or printed. `debug-files check` is a local
  parse: its debug log shows no request.
- **The map is the key to the obfuscation**, since it holds the original names. It stays
  under the git-ignored `mobile/build/`, is checked to be outside the artifact (§3.2), and
  goes only to Sentry, where the debug files already go.
- **A tag push writes to GitHub.** Each one is printed, never run, and done on the owner's
  yes. A tag moved on `origin` refuses the next build (§4.2).

## 6. Testing: every guard, and the mutation that must turn it red

All of these run in `release_build_test.dart`'s throwaway repository. The stub `flutter`
**fails like gen_snapshot** when the map's folder is missing, and otherwise writes a map,
fresh `.symbols` files, a dSYM, and a zip IPA in place of today's text file. A stub
`sentry-cli` answers `debug-files check --json` with one debug ID, the first line of the
file, or zero or two IDs on demand. Tags are pushed to the throwaway `origin` only.

| # | Guard | Mutation that must go red |
|---|---|---|
| G1 | The build call carries `--obfuscate`, `--split-debug-info=` and the map option, with a map path per platform and flavour | each of the three removed; the same path for `android pro` and `ios pro` |
| G2 | The map's folder exists before the build | the `mkdir` removed: the stub fails the build |
| G3 | A map left by an earlier run is never read | the removal before the build skipped |
| G4 | A missing or malformed map (odd length, not an array, empty, leading space) is refused, `.refused`, with nothing printed; on iOS before App Store Connect validation | each validation removed; the refusal's `exit` or its rename removed; the iOS check moved after validation |
| G5 | A map copied into the AAB or IPA, under its own name or another name, is refused; R8's `proguard.map` is **not** (control) | the check removed; a substring « obfusc » match (the control goes red) |
| G6 | Android pairs only the `.symbols` this build wrote; a stale one is left unpaired | `-newer` removed |
| G7 | iOS pairs the parked archive's `App` dSYM; none means refused | the existence check removed |
| G8 | Zero or two debug IDs are refused. Each printed upload names its own copy and its own debug file; the copies start with the marker and differ | the marker dropped (copies identical); the pairing swapped |
| G9 | No usable `sentry-cli` means refused **before any secret is read** | the check removed or moved after the secrets |
| G10 | The range starts at the highest earlier store build of **this** platform and flavour; other flavours' and platforms' tags are ignored | wrong glob; lowest instead of highest |
| G11 | A tag that exists on `origin` only is still found; a tag that moved on `origin` is refused before secrets | the tag fetch removed; `+` added to its refspec |
| G12 | HEAD already tagged means refused, before secrets | the check removed |
| G13 | A tag whose number is not its commit's count means refused | the check removed |
| G14 | No earlier store build: `releases new` is printed and `set-commits` is not, and the single-SHA form appears nowhere | a fallback to `@<sha>` |
| G15 | A shared release takes the older start | the union removed |
| G16 | The printed tag commands name this platform, flavour, build and HEAD; the expected commit count is printed | each part altered |
| G17 | *Added 2026-12-22.* Past 100 commits the printed count is 100, the real one is named, and the range is not shortened; at exactly 100 it is the range's own | the cap never applied; `>` made `>=`; the cap at 99; the range cut to the cap; the real count hidden |

`tool/dart_symbol_map.py` also gets direct tests (each check given a bad input). The
dry-run (§8, step 2) runs the real `sentry-cli`. *(Built 2026-12-15: the mutations
actually run, each checked to have changed the file, are listed in the commit message.)*

## 7. Docs

The four files of §1 change, each with a dated note rather than a rewrite. History in
[hygiene-batch9.md](hygiene-batch9.md) stays as it was.

## 8. Rollout

1. **This spec, approved.** The build follows in **one PR**: the script, the helper, the
   tests, the docs and one French roadmap entry. CI must be green, and every mutation of
   §6 watched red, with the list in the commit message.
2. **The dry-run, in the PR.** The real script runs on a clone of this repository, with
   tags only in a throwaway `origin` and stubs for the build tools. The stub `flutter`
   copies in the experiment's real maps, `.symbols` and dSYM; the **real** `sentry-cli`
   reads the debug IDs. Then each printed `dart-symbol-map upload` and `set-commits` is
   run **without a token**: each must stop at « Auth token is required » after its local
   checks. Nothing reaches Sentry.
3. **The owner merges.** *Done 2026-12-15 (§12).*
4. **Bootstrap tags, on the owner's yes (Q4).** `store/android/pro/956` → `f11276df`,
   `store/ios/pro/781` → `29daa5ed`, each read back with `git ls-remote --tags origin`.
   *Done 2026-12-16 (§12).*
5. **The next store build** is the first real test.
   - The server lists one `dartsymbolmap` per printed debug ID.
   - The release's `commitCount` equals the printed N.
   - The first event from that build has a readable title. That is read by the owner, or
     in a browser they signed in, because the token cannot read events. Until then,
     **UNVERIFIED**.
   - *2026-12-18: the first two done for build 960, on both platforms (§13). The title is
     still unread.*

## 9. Definition of done

- [x] `flutter analyze` 0 · `flutter test test/infra/` green · CI green. *(2026-12-15: analyze 0 and
      `test/infra/` 388 green, locally; CI 13/13 on [#985](https://github.com/Zaslons/myweli/pull/985)'s head, then on `main`, §12.)*
- [x] Every guard in §6 watched red, recorded in the commit message (51 mutations, §11).
- [x] The dry-run of §8, step 2, recorded in the PR (on the final tree, §11).
- [x] The four docs updated; this spec's status updated; listed in [README.md](README.md).
- [x] Feature branch and PR; commits authored by the owner, with no Claude attribution;
      merged on the owner's word (« Merge it », §12).

## 10. Open questions: one answer each, recommendation first

*All six answered on 2026-12-15, « Approve as recommended »: decisions 333–338 in
[BACKLOG](../BACKLOG.md), in this order.*

- **Q1.** A missing, malformed or leaked map, or one with no debug file to pair, **refuses
  the build**, as a missing R8 mapping does. *Recommended.* The alternative is to print a
  warning and go on.
- **Q2.** The script runs `sentry-cli` for a local debug-ID read (`SENTRY_CLI`), checked
  before any secret. *Recommended.* The alternative is reading the IDs in Python (§3.6).
- **Q3.** Store builds are recorded as pushed git tags, `store/<platform>/<flavour>/<build>`,
  one per accepted upload, each pushed on the owner's yes. *Recommended.*
- **Q4.** Bootstrap with `store/android/pro/956` (`f11276df`) and `store/ios/pro/781`
  (`29daa5ed`), and no consumer tag. *Recommended*, if 781 is the last iOS Pro upload. No
  record here shows a later one: **please confirm**. *(Answered « as recommended »; the
  781 fact is asked again at the tag push, after the merge, §8 step 4.)*
- **Q5.** A build shipped on both platforms gets the union range (§4.2, step 4).
  *Recommended.*
- **Q6.** Build 956's map: **leave it.** *Recommended.* The experiment shows builds are
  byte-reproducible, so rebuilding `f11276df` with the flag would most likely give 956's
  debug IDs back and let its map be uploaded. But that is a store-class build with the
  store secrets, and the next AAB, which carries #982, supersedes 956 on the way to
  production.

## 11. Build record (2026-12-15)

- **Tests:** `release_build_test.dart` runs the real script in a throwaway repository
  for every guard of §6, and calls the helper directly with each bad input.
- **Mutations:** 44 for §6's guards, then 7 for the audit's fixes below, each checked
  to have changed its file and to parse. All went red; the list is in the commit message.
- **Dry-run (§8, step 2):** done as written. Every printed `sentry-cli` command,
  run without a token, stopped at « Auth token is required ». Then Android, the
  printed tag, iOS taking the union start, and Android again refused. The PR has the
  record.
- **Independent audit, told to refute.** No high-severity finding. Each point was
  checked against the code before any change:
  - *A rebuild of the same commit writes no map* (guessed for iOS): **measured, not
    so.** iOS recompiles every time. An identical Android rebuild writes neither map
    nor `.symbols`, and clearing Flutter's cache does not help (Gradle skips the
    task). But the script's Android build passes a new R8 mapping UUID define each
    run, and with one the rebuild wrote both. Recorded in the script's comment; no
    code change.
  - *The union depends on the tag order*: true. The record text now asks for the tag
    before the other platform is built from the same commit (§4.2).
  - Fixed, each with a test watched red:
    - git's reason for a moved tag is shown;
    - the tag fetch never prunes;
    - `store/android/pro/tmp/3` is no build 3;
    - the shared-release wording is right when the other platform has no earlier
      build;
    - a debug ID with a trailing newline is refused;
    - the « no archive » refusal renames the IPA, which it did not before this change.
  - Fixed without a red: the `.symbols` are sorted with `LC_ALL=C`. No locale on the
    Mac reorders them, so this could not be watched failing. Two comments were
    corrected: the helper's claim about where a leading `[` is required, and §6's
    stub description.

## 12. Merge and the first tags (2026-12-15 and 16)

- **Merged** on the owner's « Merge it », 2026-12-15 at 22:35 UTC: [#985](https://github.com/Zaslons/myweli/pull/985)
  squashed into `main` as `c6274a2a`. Its tree is the tested head's (`8ec82a79`), and its
  message carries no attribution. On `main`, CI passed. The iOS build's first attempt was
  cancelled after 15 minutes with no macOS runner, before any step ran; re-run under the
  owner's standing word on infrastructure failures, it passed.
- **Q4 checked before the tags.** The owner did not remember whether 781 was the last
  iOS Pro upload, so it was read from what the repo and the release Mac hold:
  - the Mac's App Store upload logs (`~/Library/Logs/ContentDelivery`): the last is build
    781 of `MyWeli-pro`, on 2026-11-17 at 23:03 UTC, « UPLOAD SUCCEEDED ». None is newer,
    and the Mac holds no iOS archive or IPA;
  - no workflow in `.github/` uploads to Apple;
  - [app-store-forms.md](app-store-forms.md) records 781 as built from `29daa5ed`, and
    `git rev-list --count` gives 781 for `29daa5ed` and 956 for `f11276df`.

  App Store Connect itself was not read: an upload from another machine would not show
  here.
- **Pushed** on the owner's « Yes, push both », 2026-12-16, the way the script prints
  them: lightweight tags on the full commits. Read back with `git ls-remote --tags origin`:
  `f11276dfc2f86456e959d31da12c5da63c35d6e1 refs/tags/store/android/pro/956` and
  `29daa5edc79f518f34f42980b470037e2a35e16d refs/tags/store/ios/pro/781`. A fresh clone
  that fetches them the script's way finds both merged into `main`, each one's commit
  count equal to its number. From `c6274a2a`, the next Android Pro build names 2 commits
  (#984, #985) and the next iOS Pro build 177.
- **Still §8 step 5:** the next store build is the first real test. Until then, the titles
  and commit counts in Sentry are **UNVERIFIED**. *(2026-12-18: the counts and the maps are
  read, the titles are not: §13.)*

## 13. The first real builds: 960, on both platforms (2026-12-18)

- **Built** from `c3b7d1c3` on the owner's « do ios and android », Android first. No
  refusal: one map per platform, one `.symbols` per ABI, one dSYM.
- **The maps:** the server lists a `dartsymbolmap` for each printed debug ID, three for
  Android and one for iOS.
- **The commits, Android:** `f11276df..c3b7d1c3`, 4 in git, 4 on the server. The count read
  **0 at first and 4 about three minutes later**, so one early read proves nothing. The
  script says so now.
- **The commits, iOS:** the script saw `store/android/pro/960` and took the union start
  (§4.2, step 4): `29daa5ed..c3b7d1c3`, 179 in git, **100 on the server**. The 100 are the
  newest, with no gap. Build 956 had shown the same ceiling, 100 of 162
  ([android-play-release.md](android-play-release.md) §11).
- **So the printed check was wrong past 100:** it asked for 179, and a correct upload would
  have read as a failure. Fixed 2026-12-22 in `release_build.sh`, with G17; the five
  mutations of its row were each watched red. What the ceiling costs: a problem caused by an
  older commit of a long range shows no suspect commit. Shipping more often keeps ranges
  short; nothing else is planned.
- **The tags:** `store/android/pro/960` and `store/ios/pro/960`, each pushed after its store
  had the build, on the owner's yes, and read back.
- **UNVERIFIED still: a readable title.** 960 has one issue, of 2026-12-18 at 15:11 UTC, and
  nobody has read its title: the token cannot, and the website could not be opened. It
  should start with « PlatformException », not with letters like « eK ».
