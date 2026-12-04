#!/bin/bash
# The app asks Android for the permissions we list here, and for no other.
#
#   tool/verify_android_permissions.sh <app.apk>
#   tool/verify_android_permissions.sh --badging <file>
#
# The second form reads a saved `aapt2 dump badging`; the tests use it to run
# the refusal paths on every PR (backend/test/infra/android_permissions_test.dart).
#
# A library can add a permission to our app without a line of ours changing:
# USE_BIOMETRIC and USE_FINGERPRINT came with Google sign-in (androidx.credentials
# brings androidx.biometric) and sat in both apps' manifests, unused, until
# 2026-12-04 (consumer-store-packet.md §10 F5, decision 305). Play shows a
# permission to the user and asks us about some of them, so this reads the MERGED
# manifest of the built APK and compares it with the list below, both ways: a new
# one is refused, and so is a missing one.
#
# To add one on purpose: add it here with its reason, and to the store answers
# (docs/design/play-store-forms.md). To refuse one a library brings: remove it in
# android/app/src/main/AndroidManifest.xml with tools:node="remove", after
# checking that nothing in the built app needs it.
#
# Exit 1 = refused; exit 2 = nothing to judge.
set -euo pipefail

usage='usage: verify_android_permissions.sh <app.apk> | --badging <file>'

if [[ "${1:-}" == "--badging" ]]; then
  badging="$(cat "${2:?$usage}")"
else
  apk="${1:?$usage}"
  sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
  aapt2=""
  if [[ -n "$sdk" ]]; then
    aapt2="$(ls -d "$sdk"/build-tools/*/aapt2 2>/dev/null | sort -V | tail -1 || true)"
  fi
  if [[ -z "$aapt2" || ! -x "$aapt2" ]]; then
    echo "verify_android_permissions: no aapt2 under \$ANDROID_HOME/build-tools" >&2
    exit 2
  fi
  if ! badging="$("$aapt2" dump badging "$apk")"; then
    echo "verify_android_permissions: aapt2 could not read $apk" >&2
    exit 2
  fi
fi

package="$(sed -n "s/^package: name='\([^']*\)'.*/\1/p" <<<"$badging")"

expected=(
  android.permission.INTERNET                # ours: the API
  android.permission.ACCESS_COARSE_LOCATION  # ours: the map, « Près de moi »
  android.permission.POST_NOTIFICATIONS      # ours: the Android 13 question
  android.permission.ACCESS_NETWORK_STATE    # Firebase Messaging
  android.permission.WAKE_LOCK               # Firebase Messaging
  android.permission.VIBRATE                 # flutter_local_notifications
  com.google.android.c2dm.permission.RECEIVE # Firebase Messaging
  "$package.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION" # androidx.core, the app's own
)
case "$package" in
  com.myweli.app) ;;
  # Pro's alone: the salon's published pin (src/pro/AndroidManifest.xml).
  com.myweli.pro) expected+=(android.permission.ACCESS_FINE_LOCATION) ;;
  *)
    echo "verify_android_permissions: not a MyWeli badging (package « $package »)" >&2
    exit 2
    ;;
esac

# Every form: `uses-permission`, `uses-permission-sdk-23`, with or without a
# maxSdkVersion.
found="$(sed -nE "s/^uses-permission(-sdk-[0-9]+)?: name='([^']*)'.*/\2/p" <<<"$badging" | LC_ALL=C sort -u)"
wanted="$(printf '%s\n' "${expected[@]}" | LC_ALL=C sort -u)"

extra="$(LC_ALL=C comm -23 <(printf '%s\n' "$found") <(printf '%s\n' "$wanted") | sed '/^$/d')"
missing="$(LC_ALL=C comm -13 <(printf '%s\n' "$found") <(printf '%s\n' "$wanted") | sed '/^$/d')"

echo "$package asks for:"
printf '  %s\n' $found

if [[ -n "$extra" ]]; then
  echo "::error::$package asks for a permission nobody decided on: $(tr '\n' ' ' <<<"$extra")" >&2
fi
if [[ -n "$missing" ]]; then
  echo "::error::$package no longer asks for: $(tr '\n' ' ' <<<"$missing")" >&2
fi
[[ -z "$extra" && -z "$missing" ]] || exit 1
echo "OK: these permissions and no other."
