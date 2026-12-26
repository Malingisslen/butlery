#!/usr/bin/env bash
# Mutation probe: plants one small fault at a time in code in the areas where an
# untested fault costs most, runs the unit tests for that file, and reports
# every fault they did NOT catch.
#
# Coverage says a line ran; this says whether a test would notice the line
# being wrong. A surviving mutant is a test that looks like protection and is
# not. The nightly run is report-only: it names files for a person or a session
# to strengthen. The pull request run (--range) can block. It runs each file's
# mirror unit test plus the unit tests that import the file (at most
# MAX_TESTS), never the suite: three mutants of rate_limiter.dart took 30 s
# locally on 2026-10-10, where a suite run per mutant pays the ~12 min compile
# test.yml describes.
#
# A mutant that no test could run (it did not compile) is listed by itself: it
# is neither caught nor surviving.
#
# Usage:
#   mutation_probe.sh [--since <git-date>] [--max <n>] [--report <file>] [files...]
#   mutation_probe.sh --range <base> <head> [--budget <seconds>] [--fail-on-survivor]
#                     [--report <file>]
#   mutation_probe.sh --plan --range <base> <head>
#   mutation_probe.sh --replay <file> [--budget <seconds>] [--fail-on-survivor]
#   mutation_probe.sh --self-test
# With no files and no --range, takes lib/ files under SENSITIVE_RE changed
# since --since (default "1 day ago") on the current branch.
#
# --range plants faults only on lines the change touched, in lib/ and
# functions/src/ files under the sensitive paths, in the checkout (which must
# hold <head> for those files). With --fail-on-survivor it exits 1 on a
# surviving fault or a file with no test, unless a message in the range has a
# `Mutant-survivor-ok: <reason>` line.
#
# --replay takes `path:line<TAB>from→to` lines, as the nightly issue lists them,
# and reports which of those faults still survive.

set -uo pipefail

SENSITIVE_RE='^lib/(services/auth|repositories/|core/rate_limiting/|services/tagging/|services/(gdpr|account_deletion|data_export))'
TS_SENSITIVE_RE='^functions/src/(account/|exports/|middleware/rate_limiter|shared/(require-admin|caller-eligibility)|.*(auth|gdpr|account[-_]deletion|rate[-_]?limit|export))'
TRAILER_RE='^Mutant-survivor-ok:[[:space:]]*.{10,}'
VERDICT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/test_run_verdict.mjs"
SINCE="1 day ago"
MAX_TOTAL=30
MAX_PER_FILE=5
MAX_TESTS=5
REPORT=""
TEST_TIMEOUT=600
TEST_MEMORY_KB=8388608

# Each entry: a literal "from@to" pair, applied to one line at a time.
MUTATIONS=(
  ' == @ != '
  ' != @ == '
  ' && @ || '
  ' || @ && '
  ' >= @ > '
  ' <= @ < '
  ' > @ >= '
  ' < @ <= '
  'return true;@return false;'
  'return false;@return true;'
  ' === @ !== '
  ' !== @ === '
)

# Line numbers of code (not comments, imports or asserts) where a mutation applies.
candidates_for() { # <file> <index>
  grep -nF -- "${MUTATIONS[$2]%%@*}" "$1" \
    | grep -vE '^[0-9]+:[[:space:]]*(//|\*|/\*|import |export (\*|\{|'\'')|part |assert\()' \
    | cut -d: -f1
}

# Prints "<line>\t<index>" candidates for a file, one per line number.
candidates() {
  local i
  for i in "${!MUTATIONS[@]}"; do
    candidates_for "$1" "$i" | sed "s/\$/\t$i/"
  done | sort -n -u -k1,1
}

# Picks up to MAX_PER_FILE candidates spread across the file.
pick() {
  local all n step
  all=$(cat)
  n=$(printf '%s\n' "$all" | grep -c . || true)
  [ "$n" -eq 0 ] && return
  step=$(( (n + MAX_PER_FILE - 1) / MAX_PER_FILE ))
  printf '%s\n' "$all" | awk -v s="$step" 'NF && (NR-1) % s == 0'
}

apply_mutation() { # <file> <line> <index>
  local file="$1" line="$2" from to
  from="${MUTATIONS[$3]%%@*}"
  to="${MUTATIONS[$3]#*@}"
  local pat rep
  pat=$(printf '%s' "$from" | sed 's/[][\.*^$/]/\\&/g')
  rep=$(printf '%s' "$to" | sed 's/[\/&]/\\&/g')
  sed -i "${line}s/${pat}/${rep}/" "$file"
}

mirror_test() { # lib/a/b.dart or functions/src/a/b.ts -> its mirror test
  local rel t
  if [[ "$1" == *.ts ]]; then
    rel=$(basename "$1" .ts)
    t="functions/src/__tests__/$rel.test.ts"
  else
    rel="${1#lib/}"
    t="test/unit/${rel%.dart}_test.dart"
  fi
  [ -f "$t" ] && ! needs_emulator "$t" && echo "$t"
}

# A functions test that only runs against the emulator; probing with it would
# read as "not green before any fault".
needs_emulator() {
  [[ "$1" == *.ts ]] || return 1
  [[ "$1" =~ (rules|\.integration)\.test\.ts$ ]] \
    || grep -qE 'initializeTestEnvironment\(|FIRESTORE_EMULATOR_HOST[[:space:]]*\?\?' "$1"
}

importing_tests() { # unit tests that import the file
  local rel
  if [[ "$1" == *.ts ]]; then
    rel="${1#functions/src/}"
    grep -rlE "[\"']\\.\\./${rel%.ts}[\"']" functions/src/__tests__ --include='*.test.ts' 2>/dev/null \
      | while read -r t; do needs_emulator "$t" || echo "$t"; done
  else
    grep -rlF -e "package:butlery/${1#lib/}'" -e "package:butlery/${1#lib/}\"" test/unit \
      --include='*_test.dart' 2>/dev/null
  fi | sort
}

emulator_covered() {
  [[ "$1" == *.ts ]] || return 1
  local rel="${1#functions/src/}" base
  base=$(basename "$1" .ts)
  compgen -G "functions/src/__tests__/$base.*test.ts" >/dev/null \
    || compgen -G "functions/src/__tests__/$base-rules.test.ts" >/dev/null \
    || grep -rqE "[\"']\\.\\./${rel%.ts}[\"']" functions/src/__tests__ --include='*.test.ts' 2>/dev/null
}

select_tests() { # mirror first, then importers, at most MAX_TESTS
  { mirror_test "$1"; importing_tests "$1"; } \
    | awk -v max="$MAX_TESTS" 'NF && !seen[$0]++ && ++n <= max'
}

# Prints the line numbers a change added or rewrote.
changed_lines() { # <base> <head> <file>
  git diff -U0 --no-renames "$1" "$2" -- "$3" | awk '/^@@ /{
    split($3, a, ",")
    start = substr(a[1], 2) + 0
    count = (a[2] == "") ? 1 : a[2] + 0
    for (i = 0; i < count; i++) print start + i
  }'
}

# Keeps the "<line>\t<index>" candidates whose line is in the list file.
on_lines() { awk -F'\t' 'NR == FNR { want[$1] = 1; next } $1 in want' "$1" -; }

# green, red or load for the given test files.
run_tests() { # <tests...>
  local t rc load=0
  if [[ "$1" == *.ts ]]; then
    for t in "$@"; do
      (cd functions && timeout "$TEST_TIMEOUT" npx --no-install ts-node "${t#functions/}") >"$WORK/run.log" 2>&1
      rc=$?
      [ $rc -eq 124 ] && { echo red; return; }
      case "$(node "$VERDICT" ts "$WORK/run.log" "$rc" | head -1 | cut -f2)" in
        red) echo red; return ;;
        load) load=1 ;;
      esac
    done
    if [ $load -eq 1 ]; then echo load; else echo green; fi
  else
    # After rapid file swaps flutter test can serve a stale kernel and report
    # a live mutant green (lessons-digest-testing, BUT-1971).
    rm -rf .dart_tool/flutter_build
    # A mutant that fills a list without end takes the whole runner down with it.
    (
      ulimit -v "$TEST_MEMORY_KB" 2>/dev/null
      exec timeout "$TEST_TIMEOUT" flutter test --reporter json "$@"
    ) >"$WORK/run.log" 2>&1
    # A mutant that hangs the tests is noticed.
    [ $? -eq 124 ] && { echo red; return; }
    node "$VERDICT" flutter "$WORK/run.log" | head -1 | cut -f2
  fi
}

# Whether the unmutated tests are green; a red one would "catch" every fault.
declare -A BASELINE=()
baseline_green() { # <tests...>
  local key="$*"
  [ -n "${BASELINE[$key]:-}" ] || BASELINE[$key]=$(run_tests "$@")
  [ "${BASELINE[$key]}" = green ]
}

# Plants one fault, runs the tests, restores. Sets RESULT to red|green|load,
# or "none" when the line did not change.
probe() { # <file> <line> <index> <tests...>
  local file="$1" line="$2" idx="$3"
  shift 3
  cp "$file" "$file.probe-orig"
  PROBING="$file"
  apply_mutation "$file" "$line" "$idx"
  if cmp -s "$file" "$file.probe-orig"; then RESULT=none; else RESULT=$(run_tests "$@"); fi
  mv "$file.probe-orig" "$file"
  PROBING=""
}

trim() {
  local v="$1"
  v="${v#"${v%%[![:space:]]*}"}"
  printf '%s' "${v%"${v##*[![:space:]]}"}"
}

# "from→to" -> mutation index.
mutation_index() {
  local i want_from want_to
  want_from=$(trim "${1%%→*}") want_to=$(trim "${1#*→}")
  for i in "${!MUTATIONS[@]}"; do
    if [ "$(trim "${MUTATIONS[$i]%%@*}")" = "$want_from" ] \
      && [ "$(trim "${MUTATIONS[$i]#*@}")" = "$want_to" ]; then
      echo "$i"
      return 0
    fi
  done
  return 1
}

# The line within 15 of the listed one, nearest first, that holds the operator.
nearest_line() { # <file> <line> <index>
  candidates_for "$1" "$3" | awk -v want="$2" '
    { d = $1 - want; if (d < 0) d = -d; if (d <= 15 && (best == "" || d < bd)) { best = $1; bd = d } }
    END { if (best != "") print best }'
}

self_test() {
  local dir f fails=0
  dir=$(mktemp -d)
  trap 'rm -rf "$dir"' RETURN
  f="$dir/x.dart"
  cat > "$f" <<'EOF'
import 'a.dart';
// if (a == b) comment
bool ok(int a, int b) {
  if (a == b && b > 0) return true;
  return false;
}
EOF
  local got
  got=$(candidates "$f" | cut -f1 | sort -u | tr '\n' ' ')
  [ "$got" = "4 5 " ] || { echo "FAIL candidates: got '$got', want '4 5 '"; fails=1; }

  cp "$f" "$f.orig"
  apply_mutation "$f" 4 0
  grep -q 'if (a != b && b > 0)' "$f" || { echo "FAIL == mutation: $(sed -n 4p "$f")"; fails=1; }
  cp "$f.orig" "$f"
  apply_mutation "$f" 4 2
  grep -q 'if (a == b || b > 0)' "$f" || { echo "FAIL && mutation: $(sed -n 4p "$f")"; fails=1; }
  cp "$f.orig" "$f"
  apply_mutation "$f" 5 9
  grep -q 'return true;' <(sed -n 5p "$f") || { echo "FAIL return mutation: $(sed -n 5p "$f")"; fails=1; }
  cmp -s <(sed '5d' "$f") <(sed '5d' "$f.orig") || { echo "FAIL mutation touched other lines"; fails=1; }

  got=$(candidates "$f.orig" | on_lines <(echo 5) | cut -f1 | tr '\n' ' ')
  [ "$got" = "5 " ] || { echo "FAIL changed-line filter: got '$got', want '5 '"; fails=1; }
  got=$(mutation_index ' == → != '):$(mutation_index 'return false;→return true;'):$(mutation_index '!==→===')
  [ "$got" = "0:9:11" ] || { echo "FAIL replay parse: got '$got'"; fails=1; }
  got=$(nearest_line "$f.orig" 12 0)
  [ "$got" = "4" ] || { echo "FAIL drifted line: got '$got', want '4'"; fails=1; }
  got=$(nearest_line "$f.orig" 40 0)
  [ -z "$got" ] || { echo "FAIL drift limit: got '$got', want nothing"; fails=1; }

  got=$(
    { cd "$dir" && mkdir -p lib/a test/unit/a test/unit/b; } || exit 1
    touch lib/a/c.dart test/unit/a/c_test.dart
    echo "import 'package:butlery/a/c.dart';" >test/unit/b/other_test.dart
    select_tests lib/a/c.dart | tr '\n' ' '
  )
  [ "$got" = "test/unit/a/c_test.dart test/unit/b/other_test.dart " ] \
    || { echo "FAIL test selection: got '$got'"; fails=1; }

  [ $fails -eq 0 ] && echo "mutation_probe self-test: all cases pass"
  return $fails
}

if [ "${1:-}" = "--self-test" ]; then
  self_test
  exit $?
fi

FILES=()
RANGE_BASE="" RANGE_HEAD="" REPLAY="" PLAN=0 FAIL_ON_SURVIVOR=0 BUDGET=""
while [ $# -gt 0 ]; do
  case "$1" in
    --since) SINCE="$2"; shift 2 ;;
    --max) MAX_TOTAL="$2"; shift 2 ;;
    --report) REPORT="$2"; shift 2 ;;
    --range) RANGE_BASE="${2:?base required}" RANGE_HEAD="${3:?head required}"; shift 3 ;;
    --replay) REPLAY="${2:?file required}"; shift 2 ;;
    --budget) BUDGET="$2"; shift 2 ;;
    --plan) PLAN=1; shift ;;
    --fail-on-survivor) FAIL_ON_SURVIVOR=1; shift ;;
    -*) echo "unknown argument: $1" >&2; exit 2 ;;
    *) FILES+=("$1"); shift ;;
  esac
done

# A pull request gets 15 minutes; the nightly stops itself before its 60 minute
# job limit would.
if [ -z "$BUDGET" ]; then
  if [ -n "$RANGE_BASE$REPLAY" ]; then BUDGET=900; else BUDGET=2700; fi
fi

WORK=$(mktemp -d)
# A probe writes to the source file; an interrupted run must not leave a mutant behind.
PROBING=""
restore() { [ -n "$PROBING" ] && [ -f "$PROBING.probe-orig" ] && mv "$PROBING.probe-orig" "$PROBING"; }
cleanup() { restore; rm -rf "$WORK"; }
trap 'cleanup; exit 130' INT TERM HUP
trap cleanup EXIT

if [ -n "$RANGE_BASE" ]; then
  MB=$(git merge-base "$RANGE_BASE" "$RANGE_HEAD") || exit 2
  while read -r f; do
    if { [[ "$f" =~ $SENSITIVE_RE ]] && [[ "$f" == *.dart ]] && ! [[ "$f" =~ \.(g|freezed)\.dart$ ]]; } \
      || { [[ "$f" =~ $TS_SENSITIVE_RE ]] && [[ "$f" == *.ts ]] && ! [[ "$f" =~ /__tests__/|\.test\.ts$ ]]; }; then
      FILES+=("$f")
    fi
  done < <(git -c core.quotePath=false diff --no-renames --name-only --diff-filter=AM "$MB" "$RANGE_HEAD")
elif [ -z "$REPLAY" ] && [ ${#FILES[@]} -eq 0 ]; then
  mapfile -t FILES < <(git log --since="$SINCE" --name-only --format= -- lib \
    | sort -u | grep -E "$SENSITIVE_RE" | grep -E '\.dart$' \
    | grep -vE '\.(g|freezed)\.dart$' | while read -r f; do [ -f "$f" ] && echo "$f"; done)
fi

# Candidate rows for a file: the changed lines with --range, else a spread.
file_candidates() { # <file>
  if [ -n "$RANGE_BASE" ]; then
    candidates "$1" | on_lines <(changed_lines "$MB" "$RANGE_HEAD" "$1")
  else
    candidates "$1" | pick
  fi
}

if [ $PLAN -eq 1 ]; then
  applies=false flutter=false node=false
  for f in "${FILES[@]+"${FILES[@]}"}"; do
    [ -n "$(file_candidates "$f")" ] || continue
    applies=true
    if [[ "$f" == *.ts ]]; then node=true; else flutter=true; fi
  done
  printf 'applies=%s\nflutter=%s\nnode=%s\n' $applies $flutter $node | tee -a "${GITHUB_OUTPUT:-/dev/null}"
  exit 0
fi

out() { if [ -n "$REPORT" ]; then echo "$*" >> "$REPORT"; else echo "$*"; fi; }
[ -n "$REPORT" ] && : > "$REPORT"

total=0 killed=0 survived=0 nocompile=0 skipped=0
rows=() broken_rows=() untested=() emulator_only=() red_baseline=() notes=()

# One planted fault.
plant() { # <file> <line> <index> <tests...>
  local file="$1" line="$2" idx="$3" desc
  shift 3
  if [ "$SECONDS" -ge "$BUDGET" ]; then skipped=$((skipped + 1)); return; fi
  if [ -e "$file.probe-orig" ]; then
    echo "$file.probe-orig is left from a killed run: it holds the original of $file. Put it back first." >&2
    exit 2
  fi
  if ! baseline_green "$@"; then
    [[ " ${red_baseline[*]-} " == *" $file "* ]] || red_baseline+=("$file")
    return
  fi
  probe "$file" "$line" "$idx" "$@"
  [ "$RESULT" = none ] && return
  local used="$*"
  # Before calling it a survivor, try the importing tests the cap left out.
  if [ "$RESULT" = green ]; then
    local rest=() i
    mapfile -t rest < <(importing_tests "$file" | grep -vxF -f <(printf '%s\n' "$@"))
    for ((i = 0; i < ${#rest[@]}; i += MAX_TESTS)); do
      if [ "$SECONDS" -ge "$BUDGET" ]; then
        used+=" (${#rest[@]} more importing tests, not all run: time budget)"
        break
      fi
      local batch=("${rest[@]:i:MAX_TESTS}")
      baseline_green "${batch[@]}" || continue
      probe "$file" "$line" "$idx" "${batch[@]}"
      if [ "$RESULT" = red ]; then break; fi
      RESULT=green
    done
  fi
  desc="${MUTATIONS[$idx]//@/→}"
  desc="${desc//|/\\|}"
  total=$((total + 1))
  case "$RESULT" in
    green) survived=$((survived + 1)); rows+=("| \`$file:$line\` | \`$desc\` | \`$used\` |") ;;
    load) nocompile=$((nocompile + 1)); broken_rows+=("- \`$file:$line\` \`$desc\`") ;;
    *) killed=$((killed + 1)) ;;
  esac
}

out "## Mutation probe"
out ""

if [ -n "$REPLAY" ]; then
  [ -r "$REPLAY" ] || { echo "cannot read $REPLAY" >&2; exit 2; }
  while IFS=$'\t' read -r where change <&3 || [ -n "$where" ]; do
    [ -n "$where" ] || continue
    file="${where%:*}" line="${where##*:}"
    if ! [[ "$line" =~ ^[0-9]+$ ]] || [ ! -f "$file" ]; then notes+=("$where: no such file or line"); continue; fi
    if ! idx=$(mutation_index "$change"); then notes+=("$where: unknown change $change"); continue; fi
    at=$(nearest_line "$file" "$line" "$idx")
    if [ -z "$at" ]; then notes+=("$where: the operator is not within 15 lines any more"); continue; fi
    mapfile -t tests < <(select_tests "$file")
    if [ ${#tests[@]} -eq 0 ]; then
      if emulator_covered "$file"; then emulator_only+=("$file:$at"); else untested+=("$file:$at"); fi
      continue
    fi
    plant "$file" "$at" "$idx" "${tests[@]}"
  done 3<"$REPLAY"
elif [ ${#FILES[@]} -eq 0 ]; then
  if [ -n "$RANGE_BASE" ]; then
    out "No changed files in the probed areas."
  else
    out "No changed files in the probed areas since $SINCE."
  fi
  exit 0
else
  if [ -n "$RANGE_BASE" ] && ! git diff --quiet "$RANGE_HEAD" -- "${FILES[@]}"; then
    echo "The checkout differs from $RANGE_HEAD in a file to be probed; check it out first." >&2
    exit 2
  fi
  # One candidate per file in turn, so a budget that runs out has still
  # touched every file.
  : >"$WORK/queue"
  n=0
  for f in "${FILES[@]}"; do
    file_candidates "$f" >"$WORK/c"
    [ -s "$WORK/c" ] || continue
    if [ -z "$(select_tests "$f")" ]; then
      if emulator_covered "$f"; then emulator_only+=("$f"); else untested+=("$f"); fi
      continue
    fi
    n=$((n + 1))
    awk -v f="$f" -v n="$n" 'BEGIN { FS = OFS = "\t" } { print NR, n, f, $1, $2 }' "$WORK/c" >>"$WORK/queue"
  done
  while IFS=$'\t' read -r _ _ file line idx <&3; do
    [ -z "$RANGE_BASE" ] && [ "$total" -ge "$MAX_TOTAL" ] && break
    mapfile -t tests < <(select_tests "$file")
    plant "$file" "$line" "$idx" "${tests[@]}"
  done 3< <(sort -t$'\t' -k1,1n -k2,2n "$WORK/queue")
fi

out "$total faults planted, $killed caught, $survived not caught, $nocompile did not compile."
[ $skipped -gt 0 ] && out "Time budget ($BUDGET s) used up: $skipped candidate(s) skipped."
out ""
if [ ${#rows[@]} -gt 0 ]; then
  out "Faults the tests did not catch (strengthen the named test so it fails on this change):"
  out ""
  out "| Where | Change | Test that stayed green |"
  out "| --- | --- | --- |"
  for r in "${rows[@]}"; do out "$r"; done
  out ""
fi
list() { # <heading> <items...>
  [ $# -gt 1 ] || return 0
  out "$1"
  shift
  local i
  for i in "$@"; do out "- \`$i\`"; done
  out ""
}
if [ ${#broken_rows[@]} -gt 0 ]; then
  out "Did not compile (neither caught nor surviving):"
  for r in "${broken_rows[@]}"; do out "$r"; done
  out ""
fi
list "No unit test mirrors or imports these (not caught):" "${untested[@]+"${untested[@]}"}"
list "Only emulator tests cover these (not probed, does not block):" "${emulator_only[@]+"${emulator_only[@]}"}"
list "Tests not green before any fault was planted (not probed):" "${red_baseline[@]+"${red_baseline[@]}"}"
list "Replay lines that could not be applied:" "${notes[@]+"${notes[@]}"}"

[ $FAIL_ON_SURVIVOR -eq 1 ] || exit 0
[ $((survived + ${#untested[@]} + ${#red_baseline[@]})) -gt 0 ] || exit 0
if [ -n "$RANGE_BASE" ]; then
  allowed=$(git log --format=%B "$MB..$RANGE_HEAD" | grep -E "$TRAILER_RE" | head -1)
  if [ -n "$allowed" ]; then
    echo "::warning::faults not caught, allowed by: $allowed"
    exit 0
  fi
fi
echo "Faults went uncaught. Strengthen the tests, or add to a commit message:"
echo "  Mutant-survivor-ok: <reason, at least 10 characters>"
exit 1
