#!/usr/bin/env bash
# Builds an Android APK from a React Native or Expo project and copies it to the Downloads folder.
#
# usage: build-apk.sh [project-dir] [options]
#
#   project-dir     the app, or a monorepo that contains exactly one (default: the current directory)
#   --debug         build the debug variant (default: release)
#   --variant NAME  build another variant or flavour, e.g. stagingRelease
#   --all-abis      build for every CPU architecture (default: arm64-v8a only, which covers modern phones)
#   --install       install on the phone attached over USB once built
#   --out DIR       copy the APK here (default: the Downloads folder)
#   --clean         run `gradlew clean` first
#
# Exit codes: 0 built, 1 build failed, 2 nothing to build or the environment is not ready.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
. "$HERE/lib.sh"

project=""
variant="release"
all_abis=0
install=0
clean=0
out=""
while [ $# -gt 0 ]; do
  case "$1" in
    --debug) variant="debug" ;;
    --variant) shift; variant="${1:-}"; [ -n "$variant" ] || die "--variant needs a name" ;;
    --all-abis) all_abis=1 ;;
    --install) install=1 ;;
    --clean) clean=1 ;;
    --out) shift; out="${1:-}"; [ -n "$out" ] || die "--out needs a directory" ;;
    -h|--help) sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*) die "unknown option: $1" ;;
    *) [ -z "$project" ] || die "more than one project directory given"; project="$1" ;;
  esac
  shift
done

command -v node >/dev/null 2>&1 || { echo "error: Node.js is not installed." >&2; exit 2; }

# --- find the app ---------------------------------------------------------------------------------
is_app() {
  [ -f "$1/package.json" ] && node -e '
    const p = require(process.argv[1]);
    process.exit({ ...p.dependencies, ...p.devDependencies }["react-native"] ? 0 : 1);
  ' "$1/package.json" 2>/dev/null
}

root="$(cd "${project:-.}" 2>/dev/null && pwd)" || { echo "error: no such directory: $project" >&2; exit 2; }
if is_app "$root"; then
  app="$root"
else
  # A monorepo: look a few levels down for the package that depends on react-native.
  found=()
  while IFS= read -r manifest; do
    dir="$(dirname "$manifest")"
    if is_app "$dir"; then found+=("$dir"); fi
  done < <(find "$root" -maxdepth 4 -name package.json -not -path '*/node_modules/*' -not -path '*/android/*' -not -path '*/ios/*' 2>/dev/null | sort)
  if [ "${#found[@]}" -eq 0 ]; then
    echo "error: no React Native app found in $root (no package.json depends on react-native)." >&2
    exit 2
  elif [ "${#found[@]}" -gt 1 ]; then
    echo "error: more than one React Native app here. Pass the one to build:" >&2
    printf '  %s\n' "${found[@]}" >&2
    exit 2
  fi
  app="${found[0]}"
fi

# --- environment ----------------------------------------------------------------------------------
sdk="$(find_sdk)"
if [ -z "$sdk" ]; then
  echo "error: the Android SDK was not found. Run doctor.sh, then setup-android.sh." >&2
  exit 2
fi
if [ ! -d "$sdk/licenses" ] || [ -z "$(ls -A "$sdk/licenses" 2>/dev/null)" ]; then
  echo "error: the Android SDK licences are not accepted. Run setup-android.sh --accept-licenses." >&2
  exit 2
fi
find_java >/dev/null || { echo "error: no JDK found. Install JDK 17 or 21." >&2; exit 2; }
export ANDROID_HOME="$sdk"
export ANDROID_SDK_ROOT="$sdk"

# --- dependencies and the native project ------------------------------------------------------------
# The package manager is whichever lockfile sits closest above the app.
runner="npx"; installer="npm install"
dir="$app"
while :; do
  if [ -f "$dir/bun.lock" ] || [ -f "$dir/bun.lockb" ]; then runner="bunx"; installer="bun install"; break; fi
  if [ -f "$dir/pnpm-lock.yaml" ]; then runner="pnpm exec"; installer="pnpm install"; break; fi
  if [ -f "$dir/yarn.lock" ]; then runner="yarn"; installer="yarn install"; break; fi
  if [ -f "$dir/package-lock.json" ]; then break; fi
  [ "$dir" = "/" ] && break
  dir="$(dirname "$dir")"
done

if ! (cd "$app" && node -e 'require.resolve("react-native/package.json")' >/dev/null 2>&1); then
  echo "error: dependencies are not installed. Run '$installer' in the project first." >&2
  exit 2
fi

uses_expo=0
if node -e '
  const p = require(process.argv[1]);
  process.exit({ ...p.dependencies, ...p.devDependencies }.expo ? 0 : 1);
' "$app/package.json" 2>/dev/null; then uses_expo=1; fi

if [ ! -f "$app/android/gradlew" ]; then
  if [ "$uses_expo" = 1 ]; then
    echo "Generating the Android project (expo prebuild)..."
    (cd "$app" && CI=1 $runner expo prebuild --platform android) \
      || die "expo prebuild failed. Fix the error above and rerun."
  else
    echo "error: $app has no android/ project and does not use Expo, so there is nothing to build." >&2
    exit 2
  fi
fi
chmod +x "$app/android/gradlew"

# Gradle needs the SDK path even when ANDROID_HOME is set in this shell only.
[ -f "$app/android/local.properties" ] || printf 'sdk.dir=%s\n' "$sdk" > "$app/android/local.properties"

# --- name and version, for the file name ------------------------------------------------------------
read -r app_name app_version < <(cd "$app" && node -e '
  const fs = require("fs");
  const read = (file) => { try { return JSON.parse(fs.readFileSync(file, "utf8")); } catch { return {}; } };
  const pkg = read("package.json"), conf = read("app.json"), expo = conf.expo ?? {};
  let version = expo.version ?? conf.version ?? "";
  if (!version) {
    try { version = /versionName\s+["\x27]([^"\x27]+)/.exec(fs.readFileSync("android/app/build.gradle", "utf8"))?.[1] ?? ""; } catch {}
  }
  const name = (expo.name ?? conf.displayName ?? conf.name ?? pkg.name ?? "app").replace(/^@[^/]+\//, "").replace(/[^A-Za-z0-9._-]+/g, "-").replace(/^-+|-+$/g, "");
  console.log(name || "app", version || pkg.version || "0.0.0");
')

# --- build --------------------------------------------------------------------------------------------
task="assemble$(printf '%s' "${variant:0:1}" | tr '[:lower:]' '[:upper:]')${variant:1}"

# The default 512 MB of metaspace is too little for R8 on a current React Native app.
ram="$(ram_gb)"; ram="${ram:-8}"
heap=$((ram * 1024 / 4)); [ "$heap" -lt 2048 ] && heap=2048; [ "$heap" -gt 4096 ] && heap=4096
args=(":app:$task" --console=plain
  "-Dorg.gradle.jvmargs=-Xmx${heap}m -XX:MaxMetaspaceSize=1280m -Dfile.encoding=UTF-8"
  -Dorg.gradle.internal.http.socketTimeout=180000
  -Dorg.gradle.internal.http.connectionTimeout=180000)
[ "$all_abis" = 1 ] || args+=(-PreactNativeArchitectures=arm64-v8a)

log="$(mktemp "${TMPDIR:-/tmp}/build-apk.XXXXXX.log")"

echo "App:      $app_name $app_version  ($app)"
echo "Variant:  $variant$([ "$all_abis" = 1 ] && echo ', all ABIs' || echo ', arm64-v8a')"
echo "SDK:      $sdk"
echo "Log:      $log"
echo

cd "$app/android"
if [ "$clean" = 1 ]; then ./gradlew clean --console=plain >> "$log" 2>&1 || true; fi

attempt=1
while :; do
  echo "Building (attempt $attempt)... a first build takes 15 to 40 minutes; later ones a minute or two."
  if ./gradlew "${args[@]}" >> "$log" 2>&1; then break; fi
  # A dropped download is the usual first-build failure, and everything fetched so far is kept.
  if [ "$attempt" -lt 3 ] && grep -qE 'timed out|Could not (GET|HEAD)|Connection reset|Connection refused|No route to host|UnknownHostException' "$log"; then
    attempt=$((attempt + 1))
    echo "A download failed; retrying."
    : > "$log"
    continue
  fi
  echo
  echo "BUILD FAILED. The cause, from $log:"
  sed -n '/\* What went wrong:/,/\* Try:/p' "$log" | sed '$d' | head -40
  exit 1
done

# --- collect ----------------------------------------------------------------------------------------
# Newest first. A flavoured or split build leaves several; take the one for this variant, preferring arm64.
apk=""
while IFS= read -r candidate; do
  [ -n "$candidate" ] || continue
  case "$candidate" in
    *arm64-v8a*|*universal*) apk="$candidate"; break ;;
    *) [ -n "$apk" ] || apk="$candidate" ;;
  esac
done < <(find app/build/outputs/apk -name '*.apk' -print0 2>/dev/null | xargs -0 ls -t 2>/dev/null | grep -i -- "$variant" || true)
[ -n "$apk" ] || die "Gradle succeeded but no APK for '$variant' was found under android/app/build/outputs/apk."

[ -n "$out" ] || out="$(downloads_dir)"
mkdir -p "$out"
suffix="$variant"; [ "$all_abis" = 1 ] || suffix="$suffix-arm64"
target="$out/$app_name-$app_version-$suffix.apk"
count=2
while [ -e "$target" ]; do target="$out/$app_name-$app_version-$suffix-$count.apk"; count=$((count + 1)); done
cp "$apk" "$target"

size="$(du -h "$target" | awk '{ print $1 }')"
if command -v sha256sum >/dev/null 2>&1; then sum="$(sha256sum "$target" | awk '{ print $1 }')"
else sum="$(shasum -a 256 "$target" | awk '{ print $1 }')"; fi

echo
echo "APK:      $target"
echo "Size:     $size"
echo "SHA-256:  $sum"

# React Native's template signs release builds with the debug key until the project sets up its own.
if [ "$variant" != debug ] && grep -qE 'signingConfig[[:space:]]+signingConfigs\.debug' app/build.gradle 2>/dev/null; then
  echo "Signing:  debug key unless the project overrides it. Fine for testing on a phone; the Play Store needs a release key."
fi

if [ "$install" = 1 ]; then
  adb="$sdk/platform-tools/adb"
  [ -x "$adb" ] || die "adb is not installed (run setup-android.sh)."
  devices="$("$adb" devices | awk 'NR > 1 && $2 == "device" { print $1 }')"
  if [ -z "$devices" ]; then
    echo "Install:  no phone attached. Enable USB debugging, connect it, and rerun with --install, or copy the APK across."
  elif [ "$(printf '%s\n' "$devices" | wc -l)" -gt 1 ]; then
    echo "Install:  more than one device attached; install by hand with: adb -s <serial> install -r \"$target\""
  else
    echo "Install:  installing on $devices..."
    "$adb" install -r "$target" || echo "Install failed. If the phone has a copy signed with another key, uninstall it first."
  fi
fi
