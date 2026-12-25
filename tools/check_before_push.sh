#!/usr/bin/env bash
# One command for what has to pass before a push. Prints a PASS/FAIL/SKIP line
# per check and exits non-zero if any failed.
#
#   bash tools/check_before_push.sh [<base-ref>]     (default origin/main)
#
# The file checks cover everything that differs from the merge base, committed
# or not. The two commit-range checks (test weakening, red test for a fix) see
# commits only, so commit first. For trying the change in the running app, see
# docs/ops/verify-app.md.

set -uo pipefail

cd "$(git rev-parse --show-toplevel)" || exit 2
BASE="${1:-origin/main}"
MB=$(git merge-base "$BASE" HEAD) || exit 2
LOGS=$(mktemp -d)
summary=()
failed=0

run() { # <name> <command...>
  local name="$1" log start=$SECONDS
  shift
  log="$LOGS/$(printf '%s' "$name" | tr -c 'a-zA-Z0-9' _).log"
  echo "== $name"
  if "$@" >"$log" 2>&1; then
    summary+=("PASS  $name ($((SECONDS - start))s)")
  else
    summary+=("FAIL  $name ($((SECONDS - start))s)  log: $log")
    failed=1
    tail -20 "$log"
  fi
}
skip() { summary+=("SKIP  $1: $2"); }

mapfile -t CHANGED < <({
  git -c core.quotePath=false diff --name-only --diff-filter=AMR "$MB"
  git -c core.quotePath=false ls-files --others --exclude-standard
} | sort -u)

dart_files=() tests=() functions_changed=0
for f in "${CHANGED[@]+"${CHANGED[@]}"}"; do
  [ -f "$f" ] || continue
  [[ "$f" == functions/* ]] && functions_changed=1
  [[ "$f" == *.dart ]] || continue
  [[ "$f" =~ \.(g|freezed)\.dart$|^lib/l10n/ ]] || dart_files+=("$f")
  if [[ "$f" =~ ^test/.*_test\.dart$ ]]; then
    tests+=("$f")
  elif [[ "$f" == lib/* ]]; then
    mirror="test/unit/${f#lib/}"
    mirror="${mirror%.dart}_test.dart"
    [ -f "$mirror" ] && tests+=("$mirror")
  fi
done

if [ ${#dart_files[@]} -gt 0 ]; then
  run "dart format" dart format --output=none --set-exit-if-changed "${dart_files[@]}"
  run "dart analyze" dart analyze --fatal-infos "${dart_files[@]}"
else
  skip "dart format and analyze" "no changed Dart files"
fi

# test/architecture reads the whole tree, so it runs whatever changed.
mapfile -t tests < <(printf '%s\n' "${tests[@]+"${tests[@]}"}" \
  | grep -v '^test/architecture/' | grep . | sort -u)
run "flutter test (changed, mirrors, architecture)" \
  flutter test "${tests[@]+"${tests[@]}"}" test/architecture

run "promise ledgers" node tools/check_loften.mjs
run "copied blocks" node tools/code_hygiene.mjs --check
run "test weakening" bash tools/check_test_weakening.sh --range "$BASE" HEAD
run "fix has a red test" bash tools/check_fix_has_red_test.sh --range "$BASE" HEAD

if [ $functions_changed -eq 1 ]; then
  # functions has no linter; the TypeScript build is the static check.
  run "functions build" npm --prefix functions run build
  run "functions tests" npm --prefix functions test
else
  skip "functions build and tests" "functions/ unchanged"
fi

[ -z "$(git status --porcelain)" ] \
  || summary+=("NOTE  uncommitted changes: the two commit-range checks did not see them")

echo
printf '%s\n' "${summary[@]}"
exit $failed
