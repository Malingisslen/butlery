#!/usr/bin/env bash
# Fixtures for scripts/staging_gate.sh, with a fake `gh` and a throwaway repo.
# Run: bash scripts/__tests__/staging_gate_test.sh
set -uo pipefail
SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/staging_gate.sh"
# A git hook exports GIT_DIR; without this the fixture would write to the real repo.
while read -r v; do unset "$v"; done < <(env | grep -oE '^GIT_[A-Z_]+' || true)
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
mkdir -p "$dir/bin" "$dir/repo" "$dir/state"
cd "$dir/repo" || exit 1
git init -q .
git config user.email t@example.invalid
git config user.name t
save() {
  git add -A
  git commit -qm x
  git rev-parse HEAD
}
echo a > firestore.rules
OLD=$(save)
echo x > readme
SAME=$(save)
echo b > firestore.rules
NEW=$(save)

# State files: verdict = "<conclusion> <sha>"; busy = lines "<workflow> <status>";
# later/* replaces them on the third verdict read.
cat > "$dir/bin/gh" <<'G'
#!/usr/bin/env bash
S="$FAKE_STATE"; all="$*"
if [ "$1 $2" = "run view" ]; then
  if [ "$3" = 7 ]; then echo "Staging must be green"; cat "$S/deploy_job"; exit 0; fi
  [ ! -e "$S/view_fails" ] || [ "$3" != 1 ] || exit 1
  cut -d' ' -f1 "$S/verdict"
  exit 0
fi
wf=$(sed -E 's/.*--workflow ([^ ]+).*/\1/' <<< "$all")
if [[ "$all" == *"--limit 30"* ]]; then
  echo x >> "$S/reads"
  if [ "$(wc -l < "$S/reads")" -ge 3 ] && [ -d "$S/later" ]; then cp "$S"/later/* "$S/"; fi
  [ -s "$S/verdict" ] || exit 0
  printf '{"databaseId":1,"displayTitle":"Staging verify %s","url":"u"}\n' "$(cut -d' ' -f2 "$S/verdict")"
  # An older green verdict, which the gate must not fall back to.
  [ ! -e "$S/view_fails" ] || printf '{"databaseId":2,"displayTitle":"Staging verify %s","url":"u"}\n' "$(cut -d' ' -f2 "$S/verdict")"
  exit 0
fi
st=$(sed -E 's/.*--status ([^ ]+).*/\1/' <<< "$all")
if [ "$wf" = deploy-firebase.yml ]; then
  if grep -q "^$wf $st\$" "$S/busy"; then echo 7; fi
  exit 0
fi
grep -c "^$wf $st\$" "$S/busy" || true
G
chmod +x "$dir/bin/gh"

fail=0
HEAD_SHA=$SAME
WAIT=1
check() { # name, want exit (0/1), message the output must hold
  local got out rc
  out=$(PATH="$dir/bin:$PATH" FAKE_STATE="$dir/state" GITHUB_REPOSITORY=o/r \
    GITHUB_SHA="$HEAD_SHA" GATE_POLL_SEC=0 GATE_WAIT_MIN="$WAIT" bash "$SCRIPT" 2>&1)
  rc=$?
  got=1
  [ "$rc" -eq 0 ] && got=0
  if [ "$got" != "$2" ] || ! grep -qF -- "$3" <<< "$out"; then
    echo "FAIL $1: want exit $2 with '$3', got $rc:"
    tail -5 <<< "$out"
    fail=1
  fi
}
state() { # verdict line, busy line
  rm -rf "$dir/state"
  mkdir -p "$dir/state"
  echo "$1" > "$dir/state/verdict"
  echo "${2:-}" > "$dir/state/busy"
}
later() {
  mkdir -p "$dir/state/later"
  echo "$1" > "$dir/state/later/verdict"
  : > "$dir/state/later/busy"
}

state "success $OLD"
check "green, same backend" 0 "Gate passed"
state "success $OLD" "cloud-functions-unit.yml in_progress"
check "a newer merge under test does not hold it" 0 "Gate passed"
state "failure $OLD"
check "red and idle fails" 1 "is red"
if [ "$(wc -l < "$dir/state/reads")" -ne 1 ]; then
  echo "FAIL an idle red verdict was polled"
  fail=1
fi
WAIT=0
state "success $OLD" "staging-verify.yml in_progress"
check "busy at the deadline fails" 1 "did not settle"
state "success $OLD" "deploy-firebase.yml queued"
echo "Deploy to staging" > "$dir/state/deploy_job"
check "a staging deploy counts as busy" 1 "did not settle"
WAIT=1
state "success $OLD" "deploy-firebase.yml in_progress"
echo "Deploy to production" > "$dir/state/deploy_job"
check "a production deploy does not" 0 "Gate passed"
state "success $OLD"
touch "$dir/state/view_fails"
check "an unreadable newest verdict closes the gate" 1 "Could not read from GitHub"
state "success $OLD" "staging-verify.yml in_progress"
later "failure $OLD"
check "turns red while waiting" 1 "is red"

HEAD_SHA=$NEW
state "success $OLD"
check "other backend, idle" 1 "Backend code differs"
state "success $OLD" "deploy-staging-rules.yml queued"
later "success $NEW"
check "waits for this revision" 0 "Gate passed"
state "failure $OLD" "firestore-rules.yml in_progress"
later "success $NEW"
check "red, but a fix is on its way" 0 "Gate passed"
state ""
: > "$dir/state/verdict"
check "no verdict yet" 1 "No Staging Verify run"

[ "$fail" -eq 0 ] && echo "staging_gate: all fixtures passed"
exit "$fail"
