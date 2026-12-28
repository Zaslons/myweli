#!/usr/bin/env bash
#
# Build a store artifact with the observability defines and the basemap key,
# WITHOUT anyone ever handling the DSN or the key.
#
#   ./tool/release_build.sh ios consumer
#   ./tool/release_build.sh android pro
#
# ## Why this script exists rather than a documented command
#
# `mobile-store-submission.md` §5 has always carried the right command, with
# `--dart-define=SENTRY_DSN=<the myweli-app DSN>` in it. A placeholder in a
# runbook is a step that gets skipped under pressure, and the failure is silent:
# `error_reporting.dart` treats an absent DSN as "reporting off" ON PURPOSE
# (telemetry that can break the app is worse than no telemetry), so a build
# without it starts, runs, looks perfect and reports nothing. That is precisely
# the state LAUNCH.md §5.2 recorded for weeks — code complete and inert.
#
# So the DSN comes from Secret Manager at build time. Nobody copies it, nobody
# pastes it into a shell history, and a build that cannot read it FAILS here
# rather than shipping blind.
#
# The other two defines are already fatal at runtime (`build_config_guard.dart`
# refuses a release build without them). Sentry deliberately is not — so this
# script is where that gap is closed, at the only moment it can be.
#
# The CARTO basemap key (`CARTO_BASEMAPS_KEY`, the APP key) is the same gap
# again: without it nothing fails, every map just shows « API KEY REQUIRED ».
# Read from Secret Manager the same way, refused when empty, blank-bearing or
# not shaped like a key, and never printed (docs/design/map-basemap-key.md §5.4).
set -euo pipefail

PLATFORM="${1:-}"
FLAVOUR="${2:-}"
PROJECT="${MYWELI_GCP_PROJECT:-myweli}"

case "$PLATFORM" in ios|android) ;; *)
  echo "usage: $0 <ios|android> <consumer|pro>" >&2; exit 1;; esac
case "$FLAVOUR" in consumer|pro) ;; *)
  echo "usage: $0 <ios|android> <consumer|pro>" >&2; exit 1;; esac

# **Only a reviewed commit becomes a store build** (docs/design/hygiene-batch9.md
# §2.2, B9.2). Checked FIRST, before a secret is read: a binary sent to Apple
# from a branch nobody reviewed, or from a tree with a stray edit in it, is the
# one release no later step can tell apart from a real one — the build number
# is a commit count, and an unreviewed commit counts the same. The runbook said
# `git checkout main && git pull && git status` (app-store-forms.md §11.2); a
# runbook line is a step that gets skipped, so the script refuses instead.
REPO="$(cd "$(dirname "$0")/.." && pwd)"
if [[ -n "$(git -C "$REPO" status --porcelain --untracked-files=normal)" ]]; then
  echo "::error:: the working tree is not clean. A store build is a commit, not" >&2
  echo "          a commit plus whatever is lying around:" >&2
  git -C "$REPO" status --short >&2
  exit 1
fi
if ! git -C "$REPO" fetch --quiet origin main; then
  echo "::error:: could not fetch origin/main — refusing to guess what it is." >&2
  exit 1
fi
HEAD_SHA="$(git -C "$REPO" rev-parse HEAD)"
MAIN_SHA="$(git -C "$REPO" rev-parse origin/main)"
if [[ "$HEAD_SHA" != "$MAIN_SHA" ]]; then
  echo "::error:: HEAD is $HEAD_SHA, origin/main is $MAIN_SHA. A store build is" >&2
  echo "          built from origin/main only:" >&2
  echo "            git checkout main && git pull --ff-only" >&2
  exit 1
fi

# **The build number is the identity of a release here, and it was frozen at 1.**
#
# `pubspec.yaml`'s build number is `+1` and nothing overrode it, so every
# artifact this script has ever produced claimed to be build 1. Both stores
# reject a second upload with a build number already used — but the store is the
# least of it. `client-version-gate.md` establishes "build numbers, not semver"
# as the release identity, and three things already key on it: the server-side
# version floor (`GET /client-version`), the Sentry release string, and the
# staged-rollout crash-free signal. All three were wired to a constant.
#
# The commit count is monotonic on main, reproducible from a commit, and needs
# nobody to remember anything.
BUILD_NUMBER="$(git -C "$REPO" rev-list --count HEAD 2>/dev/null || true)"

# Refuse rather than default, exactly as the DSN checks below do. A shallow
# clone silently returns a SMALLER count, which is the one way this could go
# backwards — and a build number that goes backwards is unrecoverable: the store
# will not accept the number again, ever.
if [[ -z "$BUILD_NUMBER" || ! "$BUILD_NUMBER" =~ ^[0-9]+$ || "$BUILD_NUMBER" -lt 1 ]]; then
  echo "::error:: could not derive a build number from the git history." >&2
  echo "          Refusing to build an artifact that would claim build 1 —" >&2
  echo "          the number both stores use to tell releases apart." >&2
  exit 1
fi
if [[ "$(git -C "$REPO" rev-parse --is-shallow-repository)" != "false" ]]; then
  echo "::error:: this is a SHALLOW clone, so the commit count is short and the" >&2
  echo "          build number would go BACKWARDS. Fetch the full history:" >&2
  echo "            git fetch --unshallow" >&2
  exit 1
fi

# **Each app carries its own version in the stores**
# (docs/design/store-version-per-app.md). Both apps are one Flutter project, so
# `pubspec.yaml` has one `version:` line for the two: raised to 0.0.2 for
# MyWeli Pro's second release, it made MyWeli's first builds say 0.0.2 as well
# (978, 1005). The number a store build carries is read HERE, one line per app,
# and nowhere else: never from the pubspec, whose line stays for local and CI
# builds. Read by the repository's path, not the caller's folder (this script
# only enters mobile/ further down), and before any secret.
#
# The file is judged whole: comments, blank lines, and exactly one
# `<app>: X.Y.Z` line for each app. Anything else is a refusal, not a guess: a
# version read wrong is one a store keeps for ever.
VERSIONS_FILE="$REPO/mobile/store_versions.yaml"
OTHER_APP=pro
[[ "$FLAVOUR" == pro ]] && OTHER_APP=consumer
refuse_versions() {
  echo "::error:: mobile/store_versions.yaml $1" >&2
  echo "          Refusing to build $FLAVOUR: the version an app carries in the" >&2
  echo "          stores is read there and nowhere else, one line per app," >&2
  echo "          « consumer: 1.2.3 » and « pro: 1.2.3 », nothing after the number" >&2
  echo "          (docs/design/store-version-per-app.md)." >&2
  exit 1
}
[[ -f "$VERSIONS_FILE" ]] || refuse_versions "is missing."
VERSION_LINE='^(consumer|pro): ((0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*))$'
VERSION=''
OTHER_VERSION=''
LINE_NUMBER=0
while IFS= read -r line || [[ -n "$line" ]]; do
  LINE_NUMBER=$((LINE_NUMBER + 1))
  [[ -z "$line" || "$line" == '#'* ]] && continue
  if [[ ! "$line" =~ $VERSION_LINE ]]; then
    refuse_versions "line $LINE_NUMBER is not a version line."
  fi
  if [[ "${BASH_REMATCH[1]}" == "$FLAVOUR" ]]; then
    [[ -z "$VERSION" ]] || refuse_versions "holds two lines for $FLAVOUR."
    VERSION="${BASH_REMATCH[2]}"
  else
    [[ -z "$OTHER_VERSION" ]] || refuse_versions "holds two lines for $OTHER_APP."
    OTHER_VERSION="${BASH_REMATCH[2]}"
  fi
done < "$VERSIONS_FILE"
[[ -n "$VERSION" ]] || refuse_versions "holds no line for $FLAVOUR."
[[ -n "$OTHER_VERSION" ]] || refuse_versions "holds no line for $OTHER_APP."
echo "→ $FLAVOUR carries version $VERSION in the stores (mobile/store_versions.yaml), build $BUILD_NUMBER"

# **Each release names its own commits: those since the previous store build
# of the same app on the same platform** (docs/design/store-build-sentry.md
# §4). Given ONE commit, Sentry starts the range at the newest release of ANY
# app in the project, Pro or consumer, iOS or Android, so build 956 carried 0
# commits instead of 162. Each upload a store accepted is recorded as a tag,
# store/<platform>/<flavour>/<build>, whose commands this script prints last.
# Fetched without `+`: a store tag never moves, so on a machine that already
# holds it, one that moved on origin fails the fetch instead of shifting a
# range (git names it above). A fresh clone has nothing to compare with: there
# the count check below is the guard. Never pruned, whatever fetch.prune says:
# a tag recorded here and not yet pushed stays.
if ! git -C "$REPO" fetch --no-tags --no-prune origin 'refs/tags/store/*:refs/tags/store/*'; then
  echo "::error:: could not fetch the store tags (above). A tag that moved on" >&2
  echo "          origin is refused, not followed: a store build never moves." >&2
  exit 1
fi

# Every store build of $1 (store/<platform>/<flavour>) that HEAD contains, one
# `<build> <commit>` per entry of STORE_BUILDS. A tag's number must be its
# commit's count, the build number this script gave that commit; a tag that
# says otherwise is refused, since it would shift the range without a word.
store_builds() {
  STORE_BUILDS=()
  local tag n sha
  while IFS= read -r tag; do
    n="${tag#"$1"/}"  # all of it: `*` matches across `/`, and tmp/3 is no build
    sha="$(git -C "$REPO" rev-parse --verify --quiet "$tag^{commit}" || true)"
    if [[ ! "$n" =~ ^[1-9][0-9]*$ || -z "$sha" ||
          "$(git -C "$REPO" rev-list --count "$sha")" != "$n" ]]; then
      echo "::error:: the tag $tag does not name a store build: its number must" >&2
      echo "          be the commit count of the commit it points at." >&2
      exit 1
    fi
    STORE_BUILDS+=("$n $sha")
  done < <(git -C "$REPO" tag --list "$1/*" --merged HEAD)
}

# The previous store build of this app on this platform. This commit must not
# be one already: the store would refuse its build number again, after a
# ten-minute build.
PREVIOUS=''
store_builds "store/$PLATFORM/$FLAVOUR"
for b in ${STORE_BUILDS[@]+"${STORE_BUILDS[@]}"}; do
  if [[ "${b#* }" == "$HEAD_SHA" ]]; then
    echo "::error:: this commit is already store build ${b%% *} of $FLAVOUR on $PLATFORM" >&2
    echo "          (store/$PLATFORM/$FLAVOUR/${b%% *}). The store refuses a build number" >&2
    echo "          it has seen: merge something new to main first." >&2
    exit 1
  fi
  if [[ -z "$PREVIOUS" || "${b%% *}" -gt "${PREVIOUS%% *}" ]]; then
    PREVIOUS="$b"
  fi
done
START=''
[[ -n "$PREVIOUS" ]] && START="$PREVIOUS store/$PLATFORM/$FLAVOUR/${PREVIOUS%% *}"

# **A commit shipped on both platforms is ONE Sentry release**: its name is
# <bundle>@<version>+<build>, and the bundle ids are the same on both. If the
# other platform already shipped this commit, the range starts at the OLDER of
# the two previous builds, so each platform's users see every commit new to
# them. `set-commits` replaces, so the second build's range is the one that
# stays.
OTHER=ios
[[ "$PLATFORM" == ios ]] && OTHER=android
SHARED=''
OTHER_PREVIOUS=''
store_builds "store/$OTHER/$FLAVOUR"
for b in ${STORE_BUILDS[@]+"${STORE_BUILDS[@]}"}; do
  if [[ "${b#* }" == "$HEAD_SHA" ]]; then
    SHARED="store/$OTHER/$FLAVOUR/${b%% *}"
  elif [[ -z "$OTHER_PREVIOUS" || "${b%% *}" -gt "${OTHER_PREVIOUS%% *}" ]]; then
    OTHER_PREVIOUS="$b"
  fi
done
if [[ -n "$SHARED" && -n "$OTHER_PREVIOUS" ]] &&
   [[ -z "$START" || "${OTHER_PREVIOUS%% *}" -lt "${START%% *}" ]]; then
  START="$OTHER_PREVIOUS store/$OTHER/$FLAVOUR/${OTHER_PREVIOUS%% *}"
fi
# START is `<build> <commit> <tag>`, or empty when no earlier store build of
# this app exists on this platform (nor, for a shared release, on the other).

# **An iOS IPA is validated before anything prints how to upload it**, and the
# validation needs the App Store Connect API key (app-store-forms.md §11.4).
# Asked for now rather than after a ten-minute build: build 587's separate
# validation step never ran (§11.5) — a broken command chain, unnoticed.
if [[ "$PLATFORM" == ios ]]; then
  if [[ -z "${ASC_KEY_ID:-}" || -z "${ASC_ISSUER_ID:-}" ]]; then
    echo "::error:: set ASC_KEY_ID and ASC_ISSUER_ID (the App Store Connect API key," >&2
    echo "          app-store-forms.md §11.4): the IPA is validated before the" >&2
    echo "          upload command is printed." >&2
    exit 1
  fi
fi

# **The obfuscation map is paired with each debug file by its debug ID**, read
# with Sentry's own tool (docs/design/store-build-sentry.md §3.3): a local
# read, no token, so this script still never holds one. Checked now rather
# than after a ten-minute build, and its error is shown, not hidden. Not on
# PATH on the release Mac: SENTRY_CLI names it.
SENTRY_CLI="${SENTRY_CLI:-sentry-cli}"
export SENTRY_DISABLE_UPDATE_CHECK=true
if ! "$SENTRY_CLI" dart-symbol-map upload --help >/dev/null; then
  echo "::error:: no usable sentry-cli at \"$SENTRY_CLI\" (above): it reads each debug" >&2
  echo "          file's ID for the obfuscation map. On the release Mac:" >&2
  echo "            SENTRY_CLI=~/.local/sentry-cli/node_modules/@sentry/cli-darwin/bin/sentry-cli" >&2
  exit 1
fi
# Absolute, since the build runs from mobile/.
SENTRY_CLI="$(command -v "$SENTRY_CLI")"
[[ "$SENTRY_CLI" == /* ]] || SENTRY_CLI="$PWD/$SENTRY_CLI"

echo "→ reading MOBILE_SENTRY_DSN from Secret Manager (never printed)…"
DSN="$(gcloud secrets versions access latest --secret=MOBILE_SENTRY_DSN --project="$PROJECT")"
if [[ -z "$DSN" ]]; then
  echo "::error:: MOBILE_SENTRY_DSN is empty or unreadable. Refusing to build a" >&2
  echo "          release that would report nothing — see LAUNCH.md §5.2." >&2
  exit 1
fi
# Shape, not value. A DSN that is merely non-empty can still be a placeholder,
# and the whole point is that a blind build must not be possible from here.
if [[ ! "$DSN" =~ ^https://[0-9a-f]+@o[0-9]+\.ingest\.[a-z0-9.-]+\.sentry\.io/[0-9]+$ ]]; then
  echo "::error:: MOBILE_SENTRY_DSN does not look like a Sentry DSN." >&2
  exit 1
fi

# The mobile project, NOT the backend's. They are three separate projects, and
# pointing the app at the backend's would put phone crashes in the API's release
# health — where nobody would look for them.
if [[ "$DSN" == "$(gcloud secrets versions access latest --secret=SENTRY_DSN --project="$PROJECT" 2>/dev/null || true)" ]]; then
  echo "::error:: MOBILE_SENTRY_DSN is the BACKEND's DSN. The app needs its own" >&2
  echo "          project, or phone crashes land in the API's release health." >&2
  exit 1
fi

# **The basemap key, read the same way and refused the same way.** Since
# 2026-09-25 CARTO serves no raster tile without a usable key: every map in a
# keyless build shows « API KEY REQUIRED » instead of streets — which is
# exactly what builds up to 555 ship. `AppConfig.cartoBasemapsKey` defaults to
# empty so debug runs and CI show that watermark on purpose; a STORE build
# without the key would be the defect again, so it cannot be made from here.
# It is the APP key (restricted to our bundle ids / packages) — the web has its
# own. Public once shipped (it is in the binary); kept out of git and shell
# history all the same. docs/design/map-basemap-key.md §9.
echo "→ reading CARTO_BASEMAPS_KEY from Secret Manager (never printed)…"
CARTO_KEY="$(gcloud secrets versions access latest --secret=CARTO_BASEMAPS_KEY --project="$PROJECT")"
if [[ -z "$CARTO_KEY" ]]; then
  echo "::error:: CARTO_BASEMAPS_KEY is empty or unreadable. Refusing to build a" >&2
  echo "          release whose maps would show « API KEY REQUIRED »." >&2
  exit 1
fi
if [[ "$CARTO_KEY" =~ [[:space:]] ]]; then
  echo "::error:: CARTO_BASEMAPS_KEY contains whitespace — a paste went wrong." >&2
  exit 1
fi
# Shape, not value — as for the DSN. Non-empty and blank-free still lets a
# placeholder through (`TODO`, a truncated paste), and CARTO answers a key it
# does not know with the watermark, exactly as if there were none. A CARTO key
# is letters, digits, `_` and `-`, and long; the message never echoes it.
if [[ ! "$CARTO_KEY" =~ ^[A-Za-z0-9_-]{20,}$ ]]; then
  echo "::error:: CARTO_BASEMAPS_KEY does not look like a CARTO key (letters," >&2
  echo "          digits, _ or -, at least 20 of them). Value not shown." >&2
  exit 1
fi

# **The two ways a store build fails Google sign-in without saying so**, both
# real on 2026-08-22, both invisible to the whole test suite:
#
#   the signing key — Google matches an Android sign-in by (package, cert
#   SHA-1), and the only fingerprint registered is a development keystore. Every
#   build tested here works; the Play-signed build fails for everyone.
#
#   the audience — the backend accepts only the client ids in GOOGLE_CLIENT_IDS.
#   Giving the Pro app its own OAuth clients fixed the client side and moved the
#   rejection downstream, where it looks like the user's fault.
#
# This is the only moment both halves are visible at once: the repository knows
# which client the build will present, Secret Manager knows which the backend
# will accept. A test can see the first, a monitor the second, neither both.
echo "→ verifying $FLAVOUR/$PLATFORM can actually sign in with Google…"
node "$(dirname "$0")/../infra/mobile/96-verify-google-identity.mjs" \
  --platform "$PLATFORM" --flavour "$FLAVOUR"

cd "$(dirname "$0")/../mobile"

# **`--flavor` chooses the NATIVE config; `--target` chooses the APP.** Without
# the target, every build compiles `lib/main.dart` — so `release_build.sh <p> pro`
# produced an artifact with the Pro bundle id, the Pro icon and the Pro Firebase
# config, containing the CONSUMER app. It builds, signs, uploads and installs;
# you find out when you open it. `main.dart` mounts `AppRouter`, `main_pro.dart`
# mounts `ProRouter`, and nothing branches on the flavour at runtime, so there is
# no later chance to notice.
#
# **And for Pro, the PLATFORM picks the app** (B0.17,
# docs/design/pro-android-signup.md §5.1). Android's Pro app may sign salons
# up; the iOS one must not even carry it (App Store 3.1.1 refused 0.0.1 for
# it). So two entries: main_pro_android.dart, the only file outside
# lib/screens/provider/android/ that imports it, and main_pro.dart, which
# never reaches it. An `ios pro` built from the Android entry would ship what
# Apple refused; an `android pro` from the iOS one, no sign-up.
case "$FLAVOUR/$PLATFORM" in
  pro/android) ENTRY="lib/main_pro_android.dart" ;;
  pro/ios) ENTRY="lib/main_pro.dart" ;;
  *) ENTRY="lib/main.dart" ;;
esac

# **The obfuscation map: Dart's type names, for Sentry**
# (docs/design/store-build-sentry.md §3). `--obfuscate` renames Dart classes,
# and Sentry titles an issue with the exception's type: one PlatformException
# reached it as « YJ » from builds 788 and 794, then as « eK » from 956, two
# unreadable issues for one error. Sentry reads the names back only with the
# map of the build. The option adds that file and changes nothing in the
# binary (measured on a template app: every libapp.so and the iOS App
# byte-identical with and without it). gen_snapshot does not create the
# folder, and the build fails without it (measured too); emptied first, so no
# earlier run's map is read as this one's. A rebuild of the same commit
# writes it again (measured on a template app, 2026-12-15): iOS recompiles
# every time; Android does only because the R8 mapping UUID below is a new
# define each run. Without one, Gradle skips Dart's compile, writes neither
# map nor .symbols, and the check below refuses the bundle.
# Absolute, so the path does not depend on where gen_snapshot runs. Under the
# git-ignored build/, outside build/symbols/ so the debug-files upload never
# scans it.
OBF_DIR="$PWD/build/obfuscation/$PLATFORM-$FLAVOUR"
OBF_MAP="$OBF_DIR/obfuscation.map.json"
rm -rf "$OBF_DIR"
mkdir -p "$OBF_DIR"

# **The map is checked before anything says how to ship the artifact** (§3.2):
# a real map, not inside the artifact (it holds the original names, the key to
# the obfuscation), and one marked copy per debug file of this build. A
# refusal renames the artifact, as the TLS gate does, and prints nothing after
# it. $1 is the artifact, the rest the debug files; the pairs land in PAIRS.
pair_symbol_map() {
  local artifact="$1"
  shift
  echo "→ python3 -I tool/dart_symbol_map.py (mobile/build/obfuscation/$PLATFORM-$FLAVOUR, $# debug file(s))"
  if ! PAIRS="$(python3 -I "$REPO/tool/dart_symbol_map.py" --map "$OBF_MAP" \
      --artifact "$artifact" --sentry-cli "$SENTRY_CLI" "$@")"; then
    mv "$artifact" "$artifact.refused"
    echo "::error:: the obfuscation map was refused (above). Renamed to" >&2
    echo "          mobile/$artifact.refused." >&2
    exit 1
  fi
}

# **The numbers are read back from the file that goes to the store**
# (docs/design/store-version-per-app.md §3.3). `--build-name` and
# `--build-number` are flags handed to a build; what a store reads is inside
# the IPA or the bundle. A refusal renames the artifact, as the TLS gate does,
# and prints nothing after it. $1 is the artifact.
read_back_numbers() {
  echo "→ python3 -I tool/store_artifact_version.py mobile/$1 $VERSION $BUILD_NUMBER"
  if ! python3 -I "$REPO/tool/store_artifact_version.py" "$1" "$VERSION" "$BUILD_NUMBER"; then
    mv "$1" "$1.refused"
    echo "::error:: this file does not carry version $VERSION and build $BUILD_NUMBER" >&2
    echo "          (above). Renamed to mobile/$1.refused." >&2
    exit 1
  fi
}

COMMON=(
  --release
  --flavor "$FLAVOUR"
  --target "$ENTRY"
  --dart-define=USE_API_BACKEND=true
  --dart-define=API_BASE_URL=https://api.myweli.com
  --dart-define=SENTRY_DSN="$DSN"
  --dart-define=SENTRY_ENV=production
  --dart-define=CARTO_BASEMAPS_KEY="$CARTO_KEY"
  --build-number "$BUILD_NUMBER"
  # The app's own version (store_versions.yaml, above). Without the flag,
  # Flutter takes pubspec.yaml's line, the one both apps share.
  --build-name "$VERSION"
  # Release builds are obfuscated (ROADMAP Part 5). Without the split debug
  # info, every Sentry stack trace is unreadable symbols — the report arrives
  # and tells you nothing, which is its own kind of blind.
  --obfuscate
  --split-debug-info=build/symbols/"$FLAVOUR"
  # The names `--obfuscate` took away, for Sentry's issue titles (above).
  --extra-gen-snapshot-options=--save-obfuscation-map="$OBF_MAP"
)

if [[ "$PLATFORM" == ios ]]; then
  echo "→ flutter build ipa --flavor $FLAVOUR --target $ENTRY --build-name $VERSION --build-number $BUILD_NUMBER (DSN + basemap key injected, not shown)"
  # Everything this run exports is newer than this marker (see below).
  BUILD_MARK="$(mktemp)"
  flutter build ipa "${COMMON[@]}"
  # **Park the IPA under the flavour's own name.** `flutter build ipa` exported
  # every flavour to the same build/ios/ipa/MyWeli.ipa — measured
  # 2026-08-29, when `ios pro` silently overwrote the consumer IPA and only a
  # bytes-level entitlement check caught it. Android never had this problem
  # (bundle paths are flavour-specific); iOS now matches. Refuse loudly if
  # the expected file is absent rather than "succeeding" with nothing.
  #
  # **Find the IPA by recency, not by name.** Xcode names the export after
  # CFBundleName, which is per flavour since the App Store audit (#550):
  # « MyWeli Pro.ipa » for pro, « MyWeli.ipa » for consumer. The fixed name
  # this used to expect refused a good pro build on 2026-10-07 (build 551).
  # Exactly one IPA newer than the marker, and not an already-parked
  # MyWeli-<flavour>.ipa, or nothing moves.
  IPA_DIR="build/ios/ipa"
  FRESH=()
  while IFS= read -r -d '' f; do
    FRESH+=("$f")
  done < <(find "$IPA_DIR" -maxdepth 1 -name '*.ipa' ! -name 'MyWeli-*.ipa' -newer "$BUILD_MARK" -print0 2>/dev/null)
  rm -f "$BUILD_MARK"
  if [[ ${#FRESH[@]} -ne 1 ]]; then
    echo "::error:: expected exactly one IPA exported by this build in $IPA_DIR — found ${#FRESH[@]}." >&2
    exit 1
  fi
  mv "${FRESH[0]}" "$IPA_DIR/MyWeli-$FLAVOUR.ipa"
  [[ -f "$IPA_DIR/DistributionSummary.plist" ]] && \
    mv "$IPA_DIR/DistributionSummary.plist" "$IPA_DIR/DistributionSummary-$FLAVOUR.plist"
  echo "→ IPA: mobile/$IPA_DIR/MyWeli-$FLAVOUR.ipa"
  # The IPA, not the archive: it is what Apple receives, and the export is
  # allowed to manage the two numbers (`manageAppVersionAndBuildNumber`).
  read_back_numbers "$IPA_DIR/MyWeli-$FLAVOUR.ipa"

  # **Park the archive under its flavour AND build** (B9.2), like the IPA.
  # `flutter build ipa` writes build/ios/archive/Runner.xcarchive for every
  # flavour, so the next build overwrote it — and the archive holds the dSYMs
  # Sentry needs to read a native crash. It was copied by hand (§11.2).
  ARCHIVE_DIR="build/ios/archive"
  if [[ ! -d "$ARCHIVE_DIR/Runner.xcarchive" ]]; then
    mv "$IPA_DIR/MyWeli-$FLAVOUR.ipa" "$IPA_DIR/MyWeli-$FLAVOUR.ipa.refused"
    echo "::error:: this build left no $ARCHIVE_DIR/Runner.xcarchive — nothing to keep." >&2
    echo "          Without it, Sentry cannot read this build. Renamed to" >&2
    echo "          mobile/$IPA_DIR/MyWeli-$FLAVOUR.ipa.refused." >&2
    exit 1
  fi
  ARCHIVE="$ARCHIVE_DIR/Runner-$FLAVOUR-$BUILD_NUMBER.xcarchive"
  rm -rf "$ARCHIVE"
  mv "$ARCHIVE_DIR/Runner.xcarchive" "$ARCHIVE"
  echo "→ archive: mobile/$ARCHIVE"

  # **The map pairs with the app's dSYM**, as Sentry's Dart plugin pairs it
  # on iOS: its debug ID is the App binary's UUID (measured on a template app:
  # the same ID as build/symbols/<flavour>/app.ios-arm64.symbols). Checked
  # before App Store Connect sees the IPA, so a refused IPA never reaches
  # Apple.
  DSYM_APP="$ARCHIVE/dSYMs/App.framework.dSYM/Contents/Resources/DWARF/App"
  if [[ ! -f "$DSYM_APP" ]]; then
    mv "$IPA_DIR/MyWeli-$FLAVOUR.ipa" "$IPA_DIR/MyWeli-$FLAVOUR.ipa.refused"
    echo "::error:: the archive holds no App dSYM, mobile/$DSYM_APP:" >&2
    echo "          the obfuscation map has no debug file to pair with. Renamed" >&2
    echo "          to mobile/$IPA_DIR/MyWeli-$FLAVOUR.ipa.refused." >&2
    exit 1
  fi
  pair_symbol_map "$IPA_DIR/MyWeli-$FLAVOUR.ipa" "$DSYM_APP"

  # **Validate before anything says « upload »** (B9.2). A refusal here stops
  # everything: no upload command, no symbol command — an IPA Apple will not
  # take is not a release.
  echo "→ xcrun altool --validate-app mobile/$IPA_DIR/MyWeli-$FLAVOUR.ipa"
  if ! xcrun altool --validate-app "$IPA_DIR/MyWeli-$FLAVOUR.ipa" \
      --api-key "$ASC_KEY_ID" --api-issuer "$ASC_ISSUER_ID"; then
    echo "::error:: App Store Connect refused the IPA (above). Not printing the" >&2
    echo "          upload command: fix the build, then run this again." >&2
    exit 1
  fi
else
  # **Each bundle names its R8 mapping** (docs/design/android-play-release.md
  # §6, decision 135). R8 renames the Java and Kotlin classes of a release
  # build, so a crash in a plugin or the engine's Java side reaches Sentry as
  # `a.b.c`. Sentry reads it back with this build's mapping.txt — only if the
  # app says which mapping it was built with: `proguardUuid`, which
  # error_reporting.dart sets from this define and sentry_flutter hands to the
  # Android SDK. One UUID per build, for this platform only: never in COMMON,
  # which iOS shares and has no mapping. Generated by python3, which the TLS
  # gate below already needs (`uuidgen` is not on every Linux runner).
  PROGUARD_UUID="$(python3 -I -c 'import uuid; print(uuid.uuid4())')"
  MAPPING="build/app/outputs/mapping/${FLAVOUR}Release/mapping.txt"
  echo "→ flutter build appbundle --flavor $FLAVOUR --target $ENTRY --build-name $VERSION --build-number $BUILD_NUMBER (DSN + basemap key injected, not shown; R8 mapping UUID $PROGUARD_UUID)"
  AAB="build/app/outputs/bundle/${FLAVOUR}Release/app-$FLAVOUR-release.aab"
  # Removed first, so the bundle read below can only be the one THIS run wrote
  # — and the mapping too: one left by an earlier build would be filed under
  # this build's UUID and read the wrong classes back.
  rm -f "$AAB" "$AAB.refused" "$MAPPING"
  # This build's Dart debug files are the ones newer than this marker (below).
  SYMBOLS_MARK="$(mktemp)"
  flutter build appbundle "${COMMON[@]}" \
    --dart-define=SENTRY_PROGUARD_UUID="$PROGUARD_UUID"
  if [[ ! -f "$AAB" ]]; then
    echo "::error:: flutter build appbundle left no mobile/$AAB." >&2
    exit 1
  fi
  # **The AAB is read before anything says how to ship it** (GHSA-frr6-h895-5pxp,
  # docs/design/android-tls-artifact-gate.md). On Android, `dart:io` verifies
  # TLS with the BoringSSL inside libflutter.so: an engine older than Flutter
  # 3.47.8 trusts eight compromised eMudhra CAs on every API call this app
  # makes. Configuration says which Flutter SHOULD have built it; this reads
  # which one did — every ABI's libflutter.so must carry Dart >= 3.13.7 and
  # the blocklist. A refused bundle is renamed so it cannot be uploaded by
  # mistake, and nothing after this point is printed.
  echo "→ python3 -I tool/verify_android_tls.py mobile/$AAB"
  if ! python3 -I "$REPO/tool/verify_android_tls.py" "$AAB"; then
    mv "$AAB" "$AAB.refused"
    echo "::error:: the AAB's Flutter engine does not block the eMudhra CAs (above)." >&2
    echo "          Renamed to mobile/$AAB.refused. Build again on Flutter >= 3.47.8." >&2
    exit 1
  fi
  read_back_numbers "$AAB"
  # **Android copies neither app's data** (docs/design/android-backup-off.md §6,
  # decision 488). Read in the bundle, where a library's manifest or this
  # flavour's own could switch the copy back on. CI builds the client only, so
  # this is the one automatic check that reads MyWeli Pro. No verdict (exit 2)
  # is a refusal too.
  echo "→ python3 -I tool/verify_android_backup.py mobile/$AAB"
  if ! python3 -I "$REPO/tool/verify_android_backup.py" "$AAB"; then
    mv "$AAB" "$AAB.refused"
    echo "::error:: Android may copy this app's data, or the bundle could not be" >&2
    echo "          read (above). Renamed to mobile/$AAB.refused." >&2
    exit 1
  fi
  # **No mapping, no release.** The one sign inside this script that R8 ran:
  # AGP writes mapping.txt whenever it minifies. A bundle without one was
  # built unshrunk (a `--no-shrink`, a plugin that stopped turning R8 on) —
  # not the artifact the device pass and Play's size were measured on — and
  # its UUID would name nothing in Sentry. Renamed like a refused engine, so
  # it cannot be uploaded by mistake.
  if [[ ! -f "$MAPPING" ]]; then
    mv "$AAB" "$AAB.refused"
    echo "::error:: this build left no R8 mapping at mobile/$MAPPING — R8 did not" >&2
    echo "          run. Renamed to mobile/$AAB.refused. app/build.gradle.kts must" >&2
    echo "          keep isMinifyEnabled = true for release." >&2
    exit 1
  fi
  # **The map pairs with each ABI's debug file, the ones THIS build wrote**:
  # build/symbols/<flavour>/ keeps every earlier build's files too, and a map
  # filed under an old debug ID names nothing a phone sends. One map serves
  # the three ABIs, as Sentry's Dart plugin pairs it: built per ABI, their
  # maps differ only in library paths, never in a type name (measured on a
  # template app).
  DEBUG_FILES=()
  while IFS= read -r -d '' f; do
    DEBUG_FILES+=("$f")
  done < <(find "build/symbols/$FLAVOUR" -maxdepth 1 -name 'app.android-*.symbols' \
      -newer "$SYMBOLS_MARK" -print0 2>/dev/null | LC_ALL=C sort -z)
  rm -f "$SYMBOLS_MARK"
  if [[ ${#DEBUG_FILES[@]} -eq 0 ]]; then
    mv "$AAB" "$AAB.refused"
    echo "::error:: this build wrote no mobile/build/symbols/$FLAVOUR/app.android-*.symbols:" >&2
    echo "          the obfuscation map has no debug file to pair with. Renamed to" >&2
    echo "          mobile/$AAB.refused." >&2
    exit 1
  fi
  pair_symbol_map "$AAB" "${DEBUG_FILES[@]}"
fi

# **What is left for the operator**, for THIS build — its symbols, its release,
# its commits. Printed, not run: they need the Sentry token, which this script
# deliberately never holds.
BUNDLE="com.myweli.app"
[[ "$FLAVOUR" == pro ]] && BUNDLE="com.myweli.pro"
# The release the app reports: SentryFlutter's `package@version+build`
# (error_reporting.dart — `release` is deliberately not set by hand). The
# version is the one handed to the build and read back in the artifact, never
# pubspec.yaml's: a release named from another number is one no phone reports.
RELEASE="$BUNDLE@$VERSION+$BUILD_NUMBER"
SYMBOLS="mobile/build/symbols/$FLAVOUR"
# The archive's dSYMs: without them a NATIVE crash (a plugin, the engine) stays
# unreadable — the Dart symbols cover only Dart frames (B9.2).
[[ "$PLATFORM" == ios ]] && SYMBOLS="$SYMBOLS mobile/$ARCHIVE/dSYMs"

# One upload per pair: each debug file with its own marked copy of the map.
MAP_UPLOADS=''
MAP_IDS=''
while IFS=$'\t' read -r id file; do
  MAP_UPLOADS+="  sentry-cli dart-symbol-map upload -o myweli -p myweli-app \\
      mobile/build/obfuscation/$PLATFORM-$FLAVOUR/$id.json \\
      mobile/$file
"
  MAP_IDS+="  $id
"
done <<< "$PAIRS"

cat <<NOTE

This build's symbols: $SYMBOLS.

**Upload them to Sentry before releasing**, or every stack trace stays
obfuscated. That step needs a Sentry auth token and is the one thing this
script deliberately does not do for you — token from Secret Manager, never
pasted; no --url needed (the org token embeds its own API address, measured —
the CLI ignores a manual one with a warning). From the repository root:

  export SENTRY_AUTH_TOKEN="\$(gcloud secrets versions access latest \\
      --secret=SENTRY_AUTH_TOKEN --project=myweli)"
  sentry-cli debug-files upload --include-sources -o myweli -p myweli-app \\
      $SYMBOLS

**Then the obfuscation map, once per debug file**, or every Dart type name
stays renamed in Sentry's issue titles (« YJ », « eK »). Each copy starts
with its own debug ID, so the server cannot file one under another
(docs/design/store-build-sentry.md §3):

${MAP_UPLOADS}
Verify against the SERVER, not the upload logs: sentry-cli says « ok » and
exits 0 even for a map the server filed under another debug ID.
GET /api/0/projects/myweli/myweli-app/files/dsyms/ must list the new debug
IDs, and for each of these, an entry with symbolType « dartsymbolmap »:
${MAP_IDS}
Read the list, not ?query=, which answers empty even for a file that is there
(app-store-forms.md §12). Debug files are matched by debug ID, not by
release: uploading one again is a no-op.
NOTE

# **The commits this release carries: since the previous store build of this
# app on this platform**, never a single commit (see the tags above).
if [[ -n "$START" ]]; then
  read -r START_BUILD START_SHA START_TAG <<< "$START"
  COMMITS="$(git -C "$REPO" rev-list --count "$START_SHA..$HEAD_SHA")"
  FROM="the previous store build of this app on this platform"
  if [[ -n "$SHARED" && -n "$OTHER_PREVIOUS" ]]; then
    FROM="the older of the two platforms' previous builds: this
commit also shipped as $SHARED, the same Sentry release, and
set-commits replaces"
  elif [[ -n "$SHARED" ]]; then
    FROM="this platform's previous build: this commit also shipped
as $SHARED, the same Sentry release and that platform's first store build"
  fi
  # Sentry keeps the newest 100 commits of a release and drops the older ones,
  # silently: read on the server, 100 of 162 for build 956 and 100 of 179 for
  # build 960 (docs/design/store-build-sentry.md §13).
  SENTRY_KEEPS=100
  if (( COMMITS > SENTRY_KEEPS )); then
    EXPECTED="must be $SENTRY_KEEPS, not $COMMITS.
git rev-list --count $START_SHA..$HEAD_SHA counts $COMMITS commits, and
Sentry keeps the newest $SENTRY_KEEPS of a release (build 956 read 100 of 162,
build 960 100 of 179). A problem caused by an older one shows no suspect commit."
  else
    EXPECTED="must be $COMMITS, the
count of git rev-list --count $START_SHA..$HEAD_SHA."
  fi
  cat <<COMMITS

**Name the commits this release carries**, so a new issue in it shows its
suspect commits (B9.4). The release is the app's own: $RELEASE.
The commits start after $START_TAG (build $START_BUILD),
$FROM:

  sentry-cli releases -o myweli -p myweli-app new "$RELEASE"
  sentry-cli releases -o myweli set-commits "$RELEASE" \\
      --commit "Zaslons/myweli@$START_SHA..$HEAD_SHA"

Verify against the SERVER: the release's commitCount $EXPECTED
Read it again after a few minutes before judging: build 960 read 0 for about
three. Fewer then means the range was cut short or not fetched; build 956,
sent one commit, read 0 against 162.
COMMITS
else
  cat <<FIRST

**Create this release**, the app's own, $RELEASE:

  sentry-cli releases -o myweli -p myweli-app new "$RELEASE"

No set-commits: no earlier store build of this app on this platform is
recorded (no store/$PLATFORM/$FLAVOUR/* tag in this commit's history). Given
a single commit, Sentry picks the start itself, from the newest release of
ANY app in the project; that is how build 956 got 0 commits. A first release
has no earlier build to compare with.
FIRST
fi

if [[ "$PLATFORM" == android ]]; then
  cat <<PROGUARD

**Upload the R8 mapping too**, or every Java and Kotlin frame (a plugin, the
engine's Java side) stays renamed. This build was compiled with the mapping
UUID $PROGUARD_UUID; the upload files its mapping under that same UUID
(docs/design/android-play-release.md §6). Same token as above:

  sentry-cli upload-proguard -o myweli -p myweli-app --uuid $PROGUARD_UUID \\
      mobile/$MAPPING

Verify against the SERVER: GET /api/0/projects/myweli/myweli-app/files/dsyms/
must list $PROGUARD_UUID — read the list, not ?query=, which answers empty even
for a file that is there (app-store-forms.md §12). sentry-cli 3.8.0 calls
--uuid deprecated; if the list never shows this UUID, the fallback is the
Sentry Gradle plugin (§6, O7). Play reads the same mapping from the bundle
(BUNDLE-METADATA/…/proguard.map), checked at step 5.
PROGUARD
fi

if [[ "$PLATFORM" == ios ]]; then
  cat <<UPLOAD

**Validated by App Store Connect.** Upload it (app-store-forms.md §11.5):

  xcrun altool --upload-package mobile/build/ios/ipa/MyWeli-$FLAVOUR.ipa \\
      --api-key "\$ASC_KEY_ID" --api-issuer "\$ASC_ISSUER_ID" --wait --show-progress
UPLOAD
fi

# **The record the next build's range starts from** (store-build-sentry.md §4):
# printed, never run. A tag is pushed to GitHub, so only on the owner's yes,
# and only once the store has the build: one that was made and never shipped
# must not move the start of the next range.
STORE_TAG="store/$PLATFORM/$FLAVOUR/$BUILD_NUMBER"
cat <<RECORD

**Once the store has ACCEPTED this upload** (iOS: the upload above finished;
Android: the bundle is saved in a Play release), record it, on the owner's
yes. The next build of this app on this platform starts its commits here:

  git tag $STORE_TAG $HEAD_SHA
  git push origin refs/tags/$STORE_TAG

Read it back: git ls-remote --tags origin refs/tags/$STORE_TAG

Record it BEFORE building $OTHER from this same commit: both builds are one
Sentry release, and the $OTHER build names both platforms' commits only if it
sees this tag. Without it, its set-commits replaces this one's with its own.
RECORD
