#!/usr/bin/env bash
# Reports whether this machine can build an Android APK. Changes nothing.
# usage: doctor.sh
# Prints one line per requirement (ok / MISSING / warn) and exits 0 when a build can start, 1 when it cannot.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
. "$HERE/lib.sh"

problems=0
ok()      { printf 'ok       %-14s %s\n' "$1" "$2"; }
missing() { printf 'MISSING  %-14s %s\n' "$1" "$2"; problems=$((problems + 1)); }
warn()    { printf 'warn     %-14s %s\n' "$1" "$2"; }

# Node runs the JavaScript bundler and reads the project's JSON files.
if command -v node >/dev/null 2>&1; then ok node "$(node --version)"
else missing node "install Node.js 20 or newer (https://nodejs.org)"; fi

# The Android Gradle Plugin needs a full JDK. 17 and 21 are the versions React Native supports.
if java_bin="$(find_java)"; then
  major="$("$java_bin" -version 2>&1 | sed -n 's/.*version "\([0-9]*\).*/\1/p' | head -1)"
  if [ "${major:-0}" -ge 17 ] 2>/dev/null; then ok java "JDK $major ($java_bin)"
  else missing java "found JDK ${major:-unknown}; React Native needs JDK 17 or 21"; fi
else
  missing java "no JDK found; install JDK 17 or 21"
fi

sdk="$(find_sdk)"
if [ -n "$sdk" ] && [ -d "$sdk" ]; then
  ok android-sdk "$sdk"
  if [ -x "$sdk/cmdline-tools/latest/bin/sdkmanager" ]; then ok sdkmanager "present"
  else warn sdkmanager "command-line tools missing; Gradle cannot fetch SDK packages by itself (run setup-android.sh)"; fi
  if [ -d "$sdk/licenses" ] && [ -n "$(ls -A "$sdk/licenses" 2>/dev/null)" ]; then ok licenses "accepted"
  else missing licenses "SDK licences not accepted (run setup-android.sh --accept-licenses)"; fi
  if [ -x "$sdk/platform-tools/adb" ]; then ok adb "present"
  else warn adb "platform-tools missing; needed only to install over USB"; fi
else
  missing android-sdk "not found. Set ANDROID_HOME or run setup-android.sh"
fi

# A release build compiles native code and shrinks it; both are memory-hungry.
free_gb="$(disk_free_gb "${sdk:-$HOME}")"
if [ -n "$free_gb" ]; then
  if [ "$free_gb" -lt 10 ]; then warn disk "${free_gb} GB free; a first build needs about 10 GB for the SDK, NDK and Gradle caches"
  else ok disk "${free_gb} GB free"; fi
fi
ram="$(ram_gb)"
if [ -n "$ram" ]; then
  if [ "$ram" -lt 8 ]; then warn memory "${ram} GB RAM; builds may be slow or run out of memory"
  else ok memory "${ram} GB RAM"; fi
fi

if [ "$problems" -gt 0 ]; then
  echo
  echo "$problems requirement(s) missing. See 'Setting up the environment' in SKILL.md."
  exit 1
fi
echo
echo "Ready to build."
