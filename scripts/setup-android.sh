#!/usr/bin/env bash
# Installs the Android SDK command-line tools so Gradle can build an APK. It does not install a JDK.
#
# usage: setup-android.sh --accept-licenses [--sdk <dir>]
#
# --accept-licenses is required: this script accepts Google's Android SDK licence agreements on the
# user's behalf, so the person at the keyboard must have agreed to that first. Without the flag it only
# prints what it would do.
#
# What it downloads: the command-line tools (about 170 MB) and platform-tools (about 15 MB) from
# dl.google.com. The platform, build-tools, NDK and CMake that a project needs (another 2 to 4 GB) are
# fetched by Gradle itself during the first build, once the licences are accepted.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
. "$HERE/lib.sh"

# The command-line tools build to fetch. Newer ones are listed at https://developer.android.com/studio#command-line-tools-only
TOOLS_BUILD="${ANDROID_CMDLINE_TOOLS_BUILD:-14742923}"

accept=0
sdk=""
while [ $# -gt 0 ]; do
  case "$1" in
    --accept-licenses) accept=1 ;;
    --sdk) shift; sdk="${1:-}" ;;
    -h|--help) sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) die "unknown option: $1" ;;
  esac
  shift
done

[ -n "$sdk" ] || sdk="$(find_sdk)"
[ -n "$sdk" ] || sdk="$(default_sdk)"

case "$(uname -s)" in
  Linux)  platform=linux ;;
  Darwin) platform=mac ;;
  *) die "this script supports Linux and macOS. On Windows, install Android Studio or use WSL." ;;
esac
url="https://dl.google.com/android/repository/commandlinetools-${platform}-${TOOLS_BUILD}_latest.zip"

if [ "$accept" != 1 ]; then
  cat <<EOF
This would:
  1. download the Android command-line tools (about 170 MB) from
     $url
  2. unpack them into $sdk/cmdline-tools/latest
  3. accept the Android SDK licence agreements
  4. install platform-tools (adb)

Nothing has been changed. Rerun with --accept-licenses once the user has agreed to the licences.
EOF
  exit 2
fi

find_java >/dev/null || die "no JDK found. Install JDK 17 or 21 first; sdkmanager needs it."
for tool in curl unzip; do command -v "$tool" >/dev/null 2>&1 || die "missing: $tool"; done

manager="$sdk/cmdline-tools/latest/bin/sdkmanager"
if [ ! -x "$manager" ]; then
  echo "Downloading the Android command-line tools..."
  mkdir -p "$sdk/cmdline-tools"
  archive="$(mktemp "${TMPDIR:-/tmp}/cmdline-tools.XXXXXX.zip")"
  staging="$(mktemp -d "${TMPDIR:-/tmp}/cmdline-tools.XXXXXX")"
  trap 'rm -rf "$archive" "$staging"' EXIT
  curl --fail --location --retry 3 --progress-bar -o "$archive" "$url" \
    || die "download failed. Check the connection, or set ANDROID_CMDLINE_TOOLS_BUILD to a current build number."
  unzip -q "$archive" -d "$staging"
  rm -rf "$sdk/cmdline-tools/latest"
  mv "$staging/cmdline-tools" "$sdk/cmdline-tools/latest"
fi

echo "Accepting SDK licences..."
# sdkmanager closes its input when it has no more questions; that is not a failure of `yes`.
set +o pipefail
yes | "$manager" --sdk_root="$sdk" --licenses >/dev/null
set -o pipefail

echo "Installing platform-tools..."
"$manager" --sdk_root="$sdk" "platform-tools" >/dev/null

cat <<EOF

Android SDK ready at $sdk

To make it permanent, add this to your shell profile:
  export ANDROID_HOME="$sdk"
  export PATH="\$PATH:\$ANDROID_HOME/platform-tools"

The build script finds this location by itself, so the profile change is optional.
EOF
