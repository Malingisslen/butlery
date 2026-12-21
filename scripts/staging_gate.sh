#!/usr/bin/env bash
# The production deploy's staging gate (BUT-2425). Exits 0 only when the latest
# Staging Verify verdict is green, nothing is on its way into staging, and the
# backend code is identical to what that verdict covered.
#
# It waits while staging is still settling, so a deploy started right after a
# merge does not have to be started again by hand. It fails at once on a red
# verdict with nothing running, and at the deadline.
#
# Env: GITHUB_REPOSITORY, GITHUB_SHA, GH_TOKEN. For fixtures: GATE_WAIT_MIN,
# GATE_POLL_SEC.
set -euo pipefail
# Without this, `$(...)` drops `set -e`: a failed read of the newest verdict
# would be skipped, and an older green one could open the gate.
shopt -s inherit_errexit

wait_min="${GATE_WAIT_MIN:-45}"
poll="${GATE_POLL_SEC:-30}"
# The chain has gaps of seconds between its links, where nothing is running.
# This many idle polls in a row mean that nothing more is coming.
idle_limit=6

paths=(functions/src functions/package.json functions/package-lock.json
       firestore.rules firestore.indexes.json storage.rules)
# What changes staging or judges it, besides Deploy Firebase itself
# (active_staging_deploys).
staging_workflows=(deploy-staging-rules.yml staging-verify.yml)
# What starts those after a merge. Waited for only while the verdict is not
# good enough: a newer merge under test must not hold back verified code.
upstream_workflows=(firestore-rules.yml cloud-functions-unit.yml deploy-staging-functions.yml)

fail() { echo "::error::$1" >&2; exit 1; }

# A `gh` read, tried three times: one lost request must not end a long wait.
read_gh() {
  local try
  for try in 1 2 3; do
    if gh "$@" < /dev/null; then return 0; fi
    [ "$try" = 3 ] || sleep "$poll"
  done
  echo "::error::Could not read from GitHub: gh $1 $2" >&2
  return 1
}

# Prints the queued and running runs of the named workflows, or nothing.
active_runs() {
  local wf st n
  for wf in "$@"; do
    for st in queued in_progress; do
      n=$(read_gh run list --repo "$GITHUB_REPOSITORY" --workflow "$wf" --branch main \
        --status "$st" --json databaseId --jq 'length')
      [ "$n" = "0" ] || echo "$wf ($n $st)"
    done
  done
}

# This run and other production runs belong to the same workflow, so a staging
# run is known by its job name. One still held back by the workflow's
# concurrency group has no jobs yet; the run it waits for is counted instead.
active_staging_deploys() {
  local st ids id jobs
  for st in queued in_progress; do
    ids=$(read_gh run list --repo "$GITHUB_REPOSITORY" --workflow deploy-firebase.yml \
      --status "$st" --json databaseId --jq '.[].databaseId')
    for id in $ids; do
      jobs=$(read_gh run view "$id" --repo "$GITHUB_REPOSITORY" --json jobs --jq '.jobs[].name')
      if grep -qx "Deploy to staging" <<< "$jobs"; then echo "deploy-firebase.yml to staging ($st)"; fi
    done
  done
}

# Prints {conclusion, url, displayTitle} of the newest run whose smoke job
# really ran. A run for a production deploy leaves that job skipped while the
# run itself reads "success".
latest_verdict() {
  local rows row id jobc
  rows=$(read_gh run list --repo "$GITHUB_REPOSITORY" --workflow staging-verify.yml --limit 30 \
    --json databaseId,displayTitle,url \
    --jq '.[] | select(.displayTitle | startswith("Staging verify ")) | @json')
  while read -r row; do
    [ -n "$row" ] || continue
    id=$(jq -r .databaseId <<< "$row")
    jobc=$(read_gh run view "$id" --repo "$GITHUB_REPOSITORY" --json jobs \
      --jq '.jobs[] | select(.name == "Smoke-test staging") | .conclusion')
    if [ "$jobc" = "success" ] || [ "$jobc" = "failure" ]; then
      jq -c --arg c "$jobc" '.conclusion = $c' <<< "$row"
      return
    fi
  done <<< "$rows"
}

# Prints "ok", or why the gate is still closed.
judge() {
  local latest sha
  latest=$(latest_verdict)
  [ -n "$latest" ] || { echo "No Staging Verify run has finished yet. Deploy to staging first."; return; }
  if [ "$(jq -r .conclusion <<< "$latest")" != "success" ]; then
    echo "The latest Staging Verify run is red: $(jq -r .url <<< "$latest")"
    return
  fi
  sha=$(jq -r '.displayTitle | capture("(?<s>[0-9a-f]{40})").s' <<< "$latest")
  # A verdict that arrived while waiting can be for a newer main.
  git cat-file -e "$sha^{commit}" 2>/dev/null || git fetch --quiet origin main || true
  git cat-file -e "$sha^{commit}" 2>/dev/null || { echo "Verified revision $sha is not in this checkout."; return; }
  # Only the backend the staging project runs counts. A difference in either
  # direction means staging was not tested with this code.
  if ! git diff --quiet "$sha" "$GITHUB_SHA" -- "${paths[@]}"; then
    echo "Backend code differs from what staging was verified with ($sha). Let staging deploy and verify this revision first."
    return
  fi
  echo ok
}

deadline=$((SECONDS + wait_min * 60))
idle=0
while :; do
  active=$(active_runs "${staging_workflows[@]}"; active_staging_deploys)
  verdict=$(judge)
  if [ "$verdict" != "ok" ] && [ -z "$active" ]; then
    active=$(active_runs "${upstream_workflows[@]}")
  fi
  if [ -z "$active" ]; then
    if [ "$verdict" = "ok" ]; then
      echo "Staging was verified green with the same backend code. Gate passed."
      exit 0
    fi
    case "$verdict" in "The latest Staging Verify run is red"*) fail "$verdict" ;; esac
    idle=$((idle + 1))
    [ "$idle" -lt "$idle_limit" ] || fail "$verdict"
    echo "Nothing is running towards staging: $verdict"
  else
    idle=0
    echo "Waiting for staging: $(tr '\n' ',' <<< "$active")"
  fi
  [ "$SECONDS" -lt "$deadline" ] || fail "Staging did not settle in $wait_min minutes. ${verdict/#ok/Runs are still in progress.}"
  sleep "$poll"
done
