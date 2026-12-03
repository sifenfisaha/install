#!/usr/bin/env bash
# Shared helpers for the install skill's scripts. Sourced, never run.

# Where the Android SDK is, or would be put. Prints nothing if it cannot be decided.
find_sdk() {
  local candidate
  for candidate in "${ANDROID_HOME:-}" "${ANDROID_SDK_ROOT:-}" "$HOME/Android/Sdk" "$HOME/Library/Android/sdk"; do
    if [ -n "$candidate" ] && [ -d "$candidate" ]; then printf '%s\n' "$candidate"; return 0; fi
  done
  return 0
}

# The conventional SDK location for this operating system, used when none exists yet.
default_sdk() {
  case "$(uname -s)" in
    Darwin) printf '%s\n' "$HOME/Library/Android/sdk" ;;
    *)      printf '%s\n' "$HOME/Android/Sdk" ;;
  esac
}

# A java binary: JAVA_HOME first, then PATH.
find_java() {
  if [ -n "${JAVA_HOME:-}" ] && [ -x "$JAVA_HOME/bin/java" ]; then printf '%s\n' "$JAVA_HOME/bin/java"; return 0; fi
  command -v java 2>/dev/null
}

disk_free_gb() {
  df -Pk "$1" 2>/dev/null | awk 'NR==2 { printf "%d\n", $4 / 1024 / 1024 }'
}

ram_gb() {
  case "$(uname -s)" in
    Darwin) sysctl -n hw.memsize 2>/dev/null | awk '{ printf "%d\n", $1 / 1024 / 1024 / 1024 }' ;;
    *)      awk '/MemTotal/ { printf "%d\n", $2 / 1024 / 1024 }' /proc/meminfo 2>/dev/null ;;
  esac
}

# The user's Downloads folder, honouring a relocated one on Linux.
downloads_dir() {
  local dir=""
  if command -v xdg-user-dir >/dev/null 2>&1; then dir="$(xdg-user-dir DOWNLOAD 2>/dev/null || true)"; fi
  if [ -z "$dir" ] || [ "$dir" = "$HOME" ]; then dir="$HOME/Downloads"; fi
  printf '%s\n' "$dir"
}

die() { echo "error: $*" >&2; exit 1; }
