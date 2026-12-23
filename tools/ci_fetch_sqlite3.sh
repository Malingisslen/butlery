#!/usr/bin/env bash
# Fetches the SQLite binary that the sqlite3 package's build hook would
# otherwise download once, with no retry, in the middle of a test run or build
# (BUT-2658). Run it after `flutter pub get`.
#
# Usage: tools/ci_fetch_sqlite3.sh [--print] [host|android|ios]...
#
# The hook still checks the checksum and only reuses a file that matches, so a
# file this script gets wrong is downloaded again, never used. A failure here is
# therefore a warning, not an error.
set -uo pipefail

print_only=0
targets=()
for arg in "$@"; do
  case "$arg" in
    --print) print_only=1 ;;
    host | android | ios) targets+=("$arg") ;;
    *)
      echo "Unknown argument: $arg" >&2
      exit 2
      ;;
  esac
done
[ ${#targets[@]} -eq 0 ] && targets=(host)

warn() { echo "::warning::sqlite3 prefetch: $*" >&2; }

package=$(grep -oE '"rootUri": *"[^"]*/sqlite3-[0-9][^"/]*/?"' .dart_tool/package_config.json 2>/dev/null |
  head -n1 | sed -E 's/^"rootUri": *"//; s/"$//; s#/$##; s#^file://##; s#^/([A-Za-z]:)#\1#')
hashes="$package/lib/src/hook/asset_hashes.dart"
if [ -z "$package" ] || [ ! -f "$hashes" ]; then
  warn "cannot find the sqlite3 package; run flutter pub get first"
  exit 0
fi
tag=$(sed -nE "s/.*releaseTag = '([^']+)'.*/\1/p" "$hashes")

sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum <"$1" | cut -d' ' -f1
  else
    shasum -a 256 <"$1" | cut -d' ' -f1
  fi
}

# Set when a download is given up: GitHub is then likely down, and retrying the
# remaining files would eat the job's time limit.
gave_up=0

# $1 = file name in the GitHub release, $2 = file name the hook stores it as.
fetch() {
  local asset=$1 hash dir dest attempt
  hash=$(sed -nE "s/^ *'$asset': '([0-9a-f]{64})'.*/\1/p" "$hashes")
  if [ -z "$hash" ]; then
    warn "no checksum for $asset"
    return
  fi
  dir=".dart_tool/hooks_runner/shared/sqlite3/build/download-${hash:0:8}"
  dest="$dir/$2"
  if [ "$print_only" = 1 ]; then
    echo "$dest"
    return
  fi
  [ -f "$dest" ] && [ "$(sha256_of "$dest")" = "$hash" ] && return
  [ "$gave_up" = 1 ] && return
  mkdir -p "$dir"
  for attempt in 1 2 3 4; do
    if curl -fsSL --max-time 30 -o "$dest.prefetch" \
      "https://github.com/simolus3/sqlite3.dart/releases/download/$tag/$asset" &&
      [ "$(sha256_of "$dest.prefetch")" = "$hash" ]; then
      mv "$dest.prefetch" "$dest"
      echo "sqlite3 prefetch: $asset"
      return
    fi
    rm -f "$dest.prefetch"
    echo "sqlite3 prefetch: attempt $attempt failed for $asset" >&2
    [ "$attempt" -lt 4 ] && sleep $((attempt * 5))
  done
  gave_up=1
  warn "gave up on $asset; the build hook will try on its own"
}

for target in "${targets[@]}"; do
  case "$target" in
    android)
      for arch in arm arm64 x64; do
        fetch "libsqlite3mc.$arch.android.so" libsqlite3mc.so
      done
      ;;
    ios) fetch libsqlite3mc.arm64.ios.dylib libsqlite3mc.dylib ;;
    host)
      case "$(uname -s)-$(uname -m)" in
        Linux-x86_64) fetch libsqlite3mc.x64.linux.so libsqlite3mc.so ;;
        Darwin-arm64) fetch libsqlite3mc.arm64.macos.dylib libsqlite3mc.dylib ;;
        Darwin-x86_64) fetch libsqlite3mc.x64.macos.dylib libsqlite3mc.dylib ;;
        MINGW*-x86_64 | MSYS*-x86_64) fetch sqlite3mc.x64.windows.dll sqlite3mc.dll ;;
        *) warn "no prefetch for this host: $(uname -s) $(uname -m)" ;;
      esac
      ;;
  esac
done
exit 0
