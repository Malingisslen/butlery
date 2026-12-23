#!/usr/bin/env bash
# Waits until every Firestore index in $1 is READY. Read-only.
#
# `firebase deploy --only firestore:indexes` returns once the build has STARTED.
# Functions deployed before it ends run queries Firestore refuses.
#
# Exit 1 on an index that needs repair, on a listing that fails or is empty, and
# when the wait (INDEX_WAIT_TRIES x INDEX_WAIT_SECONDS) runs out.
set -euo pipefail
project="${1:?usage: wait_for_indexes.sh <project>}"
tries="${INDEX_WAIT_TRIES:-120}"
pause="${INDEX_WAIT_SECONDS:-15}"

for ((i = 1; i <= tries; i++)); do
  composite=$(gcloud firestore indexes composite list --project "$project" --format=json)
  fields=$(gcloud firestore indexes fields list --project "$project" --format=json)
  # One line per index: "<state> <resource name>".
  states=$(jq -rn --argjson c "$composite" --argjson f "$fields" '
    ($c[] | "\(.state) \(.name)"),
    ($f[] | .name as $n | .indexConfig.indexes[]? | "\(.state) \($n) (\(.queryScope))")')
  if [ -z "$states" ]; then
    echo "::error::No indexes were listed for $project, so nothing is proven." >&2
    exit 1
  fi
  if grep '^NEEDS_REPAIR ' <<<"$states" >&2; then
    echo "::error::The indexes above need repair." >&2
    exit 1
  fi
  left=$(grep -v '^READY ' <<<"$states" || true)
  if [ -z "$left" ]; then
    echo "All $(wc -l <<<"$states") indexes are READY."
    exit 0
  fi
  echo "Not ready yet ($i/$tries):"
  echo "$left"
  if ((i < tries)); then sleep "$pause"; fi
done
echo "::error::Some indexes are still not READY. Do not deploy the functions that need them." >&2
exit 1
