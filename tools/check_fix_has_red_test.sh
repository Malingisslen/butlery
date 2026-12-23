#!/usr/bin/env bash
# A bug-fix change must bring a test that goes RED without the fix: the tests it
# adds or changes are run against the old code, and at least one has to fail
# there and pass with the fix. A test that stays green on the old code cannot
# catch the bug coming back.
#
# Applies when the title starts with `fix`, Rätta, Laga or Fixa, or a commit
# subject starts with `fix`, AND non-test code in lib/ or functions/src/ was
# modified or deleted. A `No-red-test: <reason>` line in a commit message
# lifts it.
#
# The old code is put back in a temporary git worktree; the checkout is never
# touched. Newly added source files are kept.
#
# Usage:
#   check_fix_has_red_test.sh --range <base> <head> [--title <t>]
#   check_fix_has_red_test.sh --plan --range <base> <head> [--title <t>]
#   check_fix_has_red_test.sh --self-test

set -uo pipefail

SELF_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
VERDICT="$SELF_DIR/test_run_verdict.mjs"
TRAILER_RE='^No-red-test:[[:space:]]*.{10,}'
FIX_RE='^([Ff][Ii][Xx](\(|!|:| |$)|(Rätta|Laga|Fixa|rätta|laga|fixa)([ :]|$))'
COMMIT_FIX_RE='^[Ff][Ii][Xx](\(|!|:| |$)'
TEST_TIMEOUT=900

is_source() { # non-test code whose change can be a fix
  [[ "$1" =~ ^(lib/.*\.dart|functions/src/.*\.ts)$ ]] \
    && ! [[ "$1" =~ (\.g\.dart|\.freezed\.dart|\.test\.ts)$|^lib/l10n/|^functions/src/__tests__/ ]]
}

# Tests that can run without an emulator, a device or a golden image.
is_dart_test() {
  [[ "$1" =~ ^test/.*_test\.dart$ ]] \
    && ! [[ "$1" =~ _golden_test\.dart$|^test/golden/|/golden(_linux)?/ ]]
}
is_ts_test() {
  [[ "$1" =~ ^functions/src/.*\.test\.ts$ ]] \
    && ! [[ "$1" =~ (rules|\.integration)\.test\.ts$ ]]
}

# Sets APPLIES, WHY, MB, DART_TESTS, TS_TESTS.
plan() { # <base> <head> <title>
  local base="$1" head="$2" title="$3" status f source_changed=0
  APPLIES=0 WHY="" DART_TESTS=() TS_TESTS=()
  MB=$(git merge-base "$base" "$head") || return 2

  if ! [[ "$title" =~ $FIX_RE ]] \
    && ! git log --no-merges --format=%s "$MB..$head" | grep -E "$COMMIT_FIX_RE" >/dev/null; then
    WHY="not a bug fix (neither the title nor a commit subject says fix)"
    return 0
  fi

  while IFS=$'\t' read -r status f; do
    if [ "$status" != A ] && is_source "$f"; then source_changed=1; fi
    if [ "$status" != D ]; then
      is_dart_test "$f" && DART_TESTS+=("$f")
      is_ts_test "$f" && TS_TESTS+=("$f")
    fi
  done < <(git -c core.quotePath=false diff --no-renames --name-status "$MB" "$head")

  if [ $source_changed -eq 0 ]; then
    WHY="a fix, but no existing non-test code in lib/ or functions/src/ was changed"
    return 0
  fi
  if git log --format=%B "$MB..$head" | grep -E "$TRAILER_RE" >/dev/null; then
    WHY="lifted: $(git log --format=%B "$MB..$head" | grep -E "$TRAILER_RE" | head -1)"
    return 0
  fi
  APPLIES=1
  WHY="a fix that changes existing code: a changed test must fail without it"
}

instructions() {
  cat <<'EOF'
Add or change a test (test/**/*_test.dart or functions/src/**/*.test.ts) that
fails on the old code and passes with the fix. Emulator rules tests,
integration_test/ and golden tests do not count: they are not run here.
If no such test can exist, say why in a commit message, at column 0:
  No-red-test: <reason, at least 10 characters>
EOF
}

# Runs the tests in $WT and writes the verdict rows to $1.
run_dart() { # <out> <files...>
  local out="$1"
  shift
  rm -rf "$WT/.dart_tool/flutter_build" "$WT/build"
  (cd "$WT" && timeout "$TEST_TIMEOUT" flutter test --reporter json "$@") >"$out.log" 2>"$out.err"
  node "$VERDICT" flutter "$out.log" >"$out"
  if [ "$(head -1 "$out")" = $'VERDICT\tload' ]; then
    grep -hE '^[^{ ][^ ]*\.dart:[0-9]+:[0-9]+: Error:' "$out.err" "$out.log" | head -5 | cut -c1-300 | sed 's/^/LOAD\t/' >>"$out"
  fi
}

run_ts() { # <out> <file>
  (cd "$WT/functions" && timeout "$TEST_TIMEOUT" npx --no-install ts-node "${2#functions/}") >"$1.log" 2>&1
  node "$VERDICT" ts "$1.log" "$?" >"$1"
}

verdict_of() { head -1 "$1" | cut -f2; }

check() { # <head>
  local head="$1" status f out t real=0 red_files=() load_notes="" green=""
  TMP=$(mktemp -d)
  WT="$TMP/wt"
  trap 'git worktree remove --force "$WT" >/dev/null 2>&1; rm -rf "$TMP"' EXIT
  git worktree add --detach --quiet "$WT" "$head" || return 2

  if [ ${#DART_TESTS[@]} -gt 0 ]; then
    (cd "$WT" && { flutter pub get --offline || flutter pub get; }) >"$TMP/pub.log" 2>&1 \
      || { echo "flutter pub get failed:"; tail -20 "$TMP/pub.log"; return 2; }
    # The worktree has its own .dart_tool, so the SQLite download happens again
    # there (BUT-2658).
    local fetch="${VERDICT%/*}/ci_fetch_sqlite3.sh"
    [ -f "$fetch" ] && (cd "$WT" && bash "$fetch")
  fi
  if [ ${#TS_TESTS[@]} -gt 0 ]; then
    if [ -d functions/node_modules ]; then
      ln -s "$PWD/functions/node_modules" "$WT/functions/node_modules"
    else
      (cd "$WT/functions" && npm ci --no-audit --no-fund) >"$TMP/npm.log" 2>&1 \
        || { echo "npm ci failed:"; tail -20 "$TMP/npm.log"; return 2; }
    fi
  fi

  # Old code back.
  while IFS=$'\t' read -r status f; do
    [ "$status" = A ] && continue
    [[ "$f" =~ \.test\.ts$|^functions/src/__tests__/ ]] && continue
    git -C "$WT" checkout --quiet "$MB" -- "$f" || return 2
  done < <(git -c core.quotePath=false diff --no-renames --name-status "$MB" "$head" -- lib functions/src)

  if [ ${#DART_TESTS[@]} -gt 0 ]; then
    run_dart "$TMP/old.dart" "${DART_TESTS[@]}"
    grep '^LOAD' "$TMP/old.dart" >"$TMP/load" && load_notes+=$(cut -f2- "$TMP/load")$'\n'
  fi
  local i=0
  for t in "${TS_TESTS[@]+"${TS_TESTS[@]}"}"; do
    i=$((i + 1))
    run_ts "$TMP/old.ts$i" "$t"
    case "$(verdict_of "$TMP/old.ts$i")" in
      red) red_files+=("$t") ;;
      load) load_notes+="$t: $(grep '^LOAD' "$TMP/old.ts$i" | head -1 | cut -f2-)"$'\n' ;;
    esac
  done

  # A failure only counts if the same test passes with the fix in place, so a
  # test that is broken everywhere does not satisfy the check.
  # reset, not checkout: files the change deleted must be gone again.
  git -C "$WT" reset --quiet --hard "$head" || return 2
  if [ -f "$TMP/old.dart" ] && grep -q '^FAIL' "$TMP/old.dart"; then
    local files=()
    mapfile -t files < <(grep '^FAIL' "$TMP/old.dart" | cut -f2 | sort -u)
    run_dart "$TMP/new.dart" "${files[@]}"
    while IFS=$'\t' read -r _ f t; do
      if grep -qxF -- $'PASS\t'"$f"$'\t'"$t" "$TMP/new.dart"; then
        real=$((real + 1))
        green+="  ${f#"$WT"/}: $t"$'\n'
      fi
    done < <(grep '^FAIL' "$TMP/old.dart")
  fi
  i=0
  for t in "${red_files[@]+"${red_files[@]}"}"; do
    i=$((i + 1))
    run_ts "$TMP/new.ts$i" "$t"
    if [ "$(verdict_of "$TMP/new.ts$i")" = green ]; then
      real=$((real + 1))
      green+="  $t"$'\n'
    fi
  done

  if [ $real -gt 0 ]; then
    echo "PASS: $real failure(s) without the fix that pass with it:"
    printf '%s' "$green" | head -10
    return 0
  fi
  if { [ -f "$TMP/old.dart" ] && grep -q '^FAIL' "$TMP/old.dart"; } || [ ${#red_files[@]} -gt 0 ]; then
    echo "FAIL: tests failed without the fix but fail with it too, so they prove nothing:"
    grep -h '^FAIL' "$TMP"/old.dart 2>/dev/null | cut -f3 | head -5 | sed 's/^/  /'
    printf '  %s\n' "${red_files[@]+"${red_files[@]}"}"
  elif [ -n "$load_notes" ]; then
    echo "FAIL: no test went red. Some did not compile or load against the old code,"
    echo "which is not a red test (it shows the test uses new code, not that it"
    echo "catches the bug):"
    printf '%s' "${load_notes//"$WT"\//}" | head -15 | sed 's/^/  /'
    echo "Test the behaviour through an API that exists before the fix."
  else
    echo "FAIL: every changed test passes without the fix:"
    printf '  %s\n' "${DART_TESTS[@]+"${DART_TESTS[@]}"}" "${TS_TESTS[@]+"${TS_TESTS[@]}"}" | grep -v '^  $'
  fi
  echo
  instructions
  return 1
}

self_test() {
  local dir fails=0
  dir=$(mktemp -d)
  trap 'rm -rf "$dir"' RETURN
  (
    cd "$dir" || exit 1
    git init -q -b main && git config user.email t@t && git config user.name t
    mkdir -p lib test functions/src/__tests__ docs
    echo a >lib/a.dart
    echo a >functions/src/a.ts
    touch docs/.keep test/.keep functions/src/__tests__/.keep
    git add -A && git commit -qm base && git tag base
  ) || return 1

  plan_case() { # <name> <applies> <title> <commit-msg> <setup> [dart-tests] [ts-tests]
    local name="$1" want="$2" title="$3" msg="$4" setup="$5" got
    got=$(cd "$dir" && git reset -q --hard base && git clean -qfd && eval "$setup" \
      && git add -A && git commit -qm "$msg" \
      && plan base HEAD "$title" && echo "$APPLIES ${#DART_TESTS[@]} ${#TS_TESTS[@]}")
    if [ "$got" != "$want ${6:-0} ${7:-0}" ]; then
      echo "FAIL $name: got '$got', want '$want ${6:-0} ${7:-0}'"
      fails=1
    else
      echo "ok   $name"
    fi
  }

  local edit='echo b >lib/a.dart'
  plan_case "fix title applies" 1 "fix(auth): x" "work" "$edit"
  plan_case "Swedish title applies" 1 "Rätta datumet" "work" "$edit"
  plan_case "fix commit subject applies" 1 "Bygg x" "fix: y" "$edit"
  plan_case "feature does not apply" 0 "Bygg x" "feat: y" "$edit"
  plan_case "prefix word is not a fix" 0 "Fixtures for x" "fixtures: y" "$edit"
  plan_case "docs-only fix does not apply" 0 "fix: x" "fix: x" 'echo b >docs/x.md'
  plan_case "test-only fix does not apply" 0 "fix: x" "fix: x" 'echo b >test/a_test.dart' 1
  plan_case "new file only does not apply" 0 "fix: x" "fix: x" 'echo b >lib/new.dart'
  plan_case "deleted code applies" 1 "fix: x" "fix: x" 'git rm -q lib/a.dart'
  plan_case "trailer lifts" 0 "fix: x" $'fix: x\n\nNo-red-test: only a log line changed' "$edit"
  plan_case "short trailer does not" 1 "fix: x" $'fix: x\n\nNo-red-test: nope' "$edit"
  plan_case "dart and ts tests are picked" 1 "fix: x" "fix: x" \
    "$edit; echo t >test/a_test.dart; echo t >functions/src/__tests__/a.test.ts" 1 1
  plan_case "emulator and golden tests are not" 1 "fix: x" "fix: x" \
    "$edit; mkdir -p test/golden; echo t >test/golden/g_test.dart; echo t >test/x_golden_test.dart; echo t >functions/src/__tests__/a-rules.test.ts; echo t >functions/src/__tests__/a.integration.test.ts"

  classify_case() { # <name> <want> <kind> <content> [exit]
    printf '%s\n' "$4" >"$dir/log"
    local got
    got=$(node "$VERDICT" "$3" "$dir/log" "${5:-}" | head -1 | cut -f2)
    if [ "$got" = "$2" ]; then echo "ok   $1"; else echo "FAIL $1: got '$got', want '$2'"; fails=1; fi
  }

  local start='{"type":"testStart","test":{"id":1,"name":"adds","suiteID":0}}'
  local load='{"type":"testStart","test":{"id":1,"name":"loading test/a_test.dart","suiteID":0}}'
  classify_case "failing test is red" red flutter \
    "$start"$'\n''{"type":"testDone","testID":1,"result":"failure","hidden":false}'
  classify_case "passing test is green" green flutter \
    "$start"$'\n''{"type":"testDone","testID":1,"result":"success","hidden":false}'$'\n''{"type":"done","success":true}'
  classify_case "a group named loading is red" red flutter \
    '{"type":"testStart","test":{"id":1,"name":"loading state shows","suiteID":0,"groupIDs":[2]}}'$'\n''{"type":"testDone","testID":1,"result":"failure","hidden":false}'
  classify_case "only skipped tests is not green" load flutter \
    "$start"$'\n''{"type":"testDone","testID":1,"result":"success","skipped":true,"hidden":false}'$'\n''{"type":"done","success":true}'
  classify_case "load failure is not red" load flutter \
    "$load"$'\n''{"type":"testDone","testID":1,"result":"error","hidden":false}'$'\n''{"type":"done","success":false}'
  classify_case "empty run is not green" load flutter ""
  classify_case "ts assertion failure is red" red ts "FAIL adds" 1
  classify_case "ts compile error is not red" load ts "TSError: Unable to compile TypeScript" 1
  classify_case "ts exit 0 is green" green ts "ok" 0

  [ $fails -eq 0 ] && echo "check_fix_has_red_test self-test: all cases pass"
  return $fails
}

mode=check base="" head="" title=""
while [ $# -gt 0 ]; do
  case "$1" in
    --self-test) mode=self; shift ;;
    --plan) mode=plan; shift ;;
    --range) base="${2:?base required}" head="${3:?head required}"; shift 3 ;;
    --title) title="${2-}"; shift 2 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done

# A git hook exports GIT_DIR and GIT_INDEX_FILE, which would aim the fixture
# repositories and the worktree at the real index.
unset GIT_DIR GIT_INDEX_FILE GIT_WORK_TREE

if [ "$mode" = self ]; then
  self_test
  exit $?
fi
[ -n "$base" ] || { echo "usage: $0 [--plan] --range <base> <head> [--title <t>] | --self-test" >&2; exit 2; }
cd "$(git rev-parse --show-toplevel)" || exit 2
plan "$base" "$head" "$title" || exit 2

if [ "$mode" = plan ]; then
  flutter=false node=false applies=false
  if [ $APPLIES -eq 1 ]; then
    applies=true
    [ ${#DART_TESTS[@]} -gt 0 ] && flutter=true
    [ ${#TS_TESTS[@]} -gt 0 ] && node=true
  fi
  printf 'applies=%s\nflutter=%s\nnode=%s\n' $applies $flutter $node | tee -a "${GITHUB_OUTPUT:-/dev/null}"
  echo "$WHY"
  exit 0
fi

if [ $APPLIES -eq 0 ]; then
  echo "PASS: $WHY."
  exit 0
fi
echo "$WHY."
if [ $((${#DART_TESTS[@]} + ${#TS_TESTS[@]})) -eq 0 ]; then
  echo "FAIL: this fix adds or changes no runnable test."
  echo
  instructions
  exit 1
fi
check "$head"
