#!/usr/bin/env bash
# Pins the weekly/full split of the cross-os matrix (BUT-2511): macOS unit and
# widget must stay out of the scheduled leg.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
plan="$here/../cross_os_matrix.sh"

count() { # event jq-filter
  bash "$plan" "$1" | sed 's/^matrix=//' | jq "[.[] | select($2)] | length"
}
expect() { # label want got
  if [ "$2" != "$3" ]; then echo "FAIL $1: want $2, got $3"; exit 1; fi
}

mac_heavy='.os=="macos-latest" and (.suite=="unit" or .suite=="widget")'
expect "weekly has no macOS unit/widget" 0 "$(count schedule "$mac_heavy")"
expect "weekly keeps macOS views+golden" 2 "$(count schedule '.os=="macos-latest"')"
expect "weekly keeps all Windows cells" 25 "$(count schedule '.os=="windows-latest"')"
expect "manual dispatch is the full leg" 32 "$(count workflow_dispatch "$mac_heavy")"
expect "no Windows golden" 0 "$(count schedule '.os=="windows-latest" and .suite=="golden"')"
echo "cross_os_matrix_test: ok"
