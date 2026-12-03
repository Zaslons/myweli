#!/bin/bash
# Installs the NDK the Android build is about to ask for, and survives a
# download that is cut.
#
#   tool/install_android_ndk.sh
#
# CI's `apk-size` job runs it right before `flutter build apk`. The runner image
# does not carry this NDK, so the build downloads it (722 MB) on every run. When
# the connection is cut, sdkmanager takes the short file for the whole one,
# fails to unzip it (« Error reading Zip content from a SeekableByteChannel »)
# and exits 1. Flutter retries some network errors, not this one, so the job
# was lost: twice on 2026-12-03. Once the NDK is here, the build downloads none.
#
# The version is typed nowhere: it is read where the build reads it. The app
# says `ndkVersion = flutter.ndkVersion`, and the Flutter on the PATH defines
# that value. If either stops being readable this script refuses, rather than
# installing an NDK the build will not use.
#
# No cache: over 81 green runs (read on 2026-12-03) the download takes 2.5 s at
# the median, of an install of 20 s. A cache would restore as many bytes and
# unpack them too.
#
# Guarded: backend/test/infra/android_ndk_install_test.dart.
set -euo pipefail

attempts=3

refuse() {
  echo "::error::install_android_ndk: $1" >&2
  exit 1
}

root="$(cd "$(dirname "$0")/.." && pwd)"
app="$root/mobile/android/app/build.gradle.kts"
sdk="${ANDROID_HOME:-}"
[[ -n "$sdk" ]] || refuse "ANDROID_HOME is not set"
flutter="$(command -v flutter)" || refuse "no flutter on the PATH"
extension="$(dirname "$flutter")/../packages/flutter_tools/gradle/src/main/kotlin/FlutterExtension.kt"

configured="$(sed -nE 's/^[[:space:]]*ndkVersion[[:space:]]*=[[:space:]]*//p' "$app")"
[[ "$configured" == "flutter.ndkVersion" ]] ||
  refuse "$app does not say « ndkVersion = flutter.ndkVersion » (found « $configured »): read the version where the build now reads it"

[[ -f "$extension" ]] || refuse "no $extension: where does this Flutter define ndkVersion?"
version="$(sed -nE 's/^[[:space:]]*val ndkVersion(: String)? = "([^"]*)".*$/\2/p' "$extension")"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] ||
  refuse "no NDK version in $extension (found « $version »)"

# The file Flutter and Gradle look for before they download: a folder without
# it is what a cut install leaves.
target="$sdk/ndk/$version"
marker="$target/source.properties"
if [[ -f "$marker" ]]; then
  echo "NDK $version is already installed."
  exit 0
fi

for ((n = 1; n <= attempts; n++)); do
  echo "NDK $version: attempt $n of $attempts"
  rm -rf "$target"
  if "$sdk/cmdline-tools/latest/bin/sdkmanager" --sdk_root="$sdk" \
    --install "ndk;$version" </dev/null && [[ -f "$marker" ]]; then
    echo "NDK $version installed at attempt $n of $attempts, ${SECONDS}s in all."
    exit 0
  fi
  if ((n < attempts)); then
    # Said on the run's page: a retry nobody sees hides a worsening network.
    echo "::warning::NDK $version: attempt $n of $attempts failed, trying again in $((n * 15))s"
    sleep "$((n * 15))"
  fi
done
refuse "NDK $version could not be installed in $attempts attempts"
