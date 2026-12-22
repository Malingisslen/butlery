#!/usr/bin/env bash
# Writes to $1 what last landed on staging (scripts/staging_functions_deploy.mjs),
# from the newest `staging-functions-state` artifact of a Deploy Firebase run.
# Writes nothing when there is none.
# Env: GITHUB_REPOSITORY, GH_TOKEN.
set -euo pipefail
shopt -s inherit_errexit

out="$1"
rows=$(gh api "repos/$GITHUB_REPOSITORY/actions/artifacts?name=staging-functions-state&per_page=100" \
  --jq '[.artifacts[] | select(.expired | not)] | sort_by(.created_at) | reverse | .[] | "\(.id) \(.workflow_run.id)"')

while read -r artifact run; do
  [ -n "$artifact" ] || continue
  # The name alone proves nothing: this repository is public.
  origin=$(gh api "repos/$GITHUB_REPOSITORY/actions/runs/$run" \
    --jq '"\(.event) \(.path | split("@")[0]) \(.head_repository.full_name)"' < /dev/null)
  [ "$origin" = "workflow_dispatch .github/workflows/deploy-firebase.yml $GITHUB_REPOSITORY" ] || continue
  tmp=$(mktemp -d)
  gh api "repos/$GITHUB_REPOSITORY/actions/artifacts/$artifact/zip" < /dev/null > "$tmp/state.zip"
  # Falling back to an older artifact could call old code current, so stop here.
  if ! unzip -p "$tmp/state.zip" staging-functions-state.json > "$tmp/state.json" \
    || ! jq -e '.landed | type == "object"' "$tmp/state.json" > /dev/null; then
    echo "::warning::The state from run $run is unreadable. Every function is sent."
    exit 0
  fi
  mv "$tmp/state.json" "$out"
  echo "Continuing from run $run."
  exit 0
done <<< "$rows"
echo "No earlier staging run left its state. Every function is sent."
