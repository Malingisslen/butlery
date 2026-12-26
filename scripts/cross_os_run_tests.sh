#!/usr/bin/env bash
# Runs one cell of the cross-os matrix in test.yml.
# Usage: cross_os_run_tests.sh <suite> <total-shards> <shard-index>
#
# The unit suite is split by FILE: `--shard-index` cuts inside every file, so
# each shard loaded the whole suite and the Windows cells hit the job limit.
# The files go to flutter in batches to stay under the Windows command line limit.
set -uo pipefail
suite="${1:?usage: cross_os_run_tests.sh <suite> <total-shards> <shard-index>}"
total="${2:?total-shards}"
index="${3:?shard-index}"
batch_size=40

# BUT-1192: a run can exit before any test has reported (an infra hang) and
# clears on a re-run. Only that case is retried: re-running tests that failed
# can push the cell past the job limit, and it then reads "cancelled".
run_retrying_hang() {
  if flutter test "$@" --reporter=expanded </dev/null 2>&1 | tee test_output.log; then
    return 0
  fi
  if grep -qE '^[0-9]+:[0-9]{2} \+([1-9]|[0-9 ~]+ -[1-9])' test_output.log; then
    return 1
  fi
  echo "::warning::no test reported for test/$suite; retrying once (BUT-1192)"
  sleep "${RETRY_SLEEP:-10}"
  flutter test "$@" --reporter=expanded </dev/null 2>&1 | tee test_output.log
}

status=0
if [ "$suite" = unit ]; then
  list="$(bash "$(dirname "$0")/unit_shard_files.sh" "$total" "$index")" || exit 1
  [ -n "$list" ] || { echo "::error::no unit test files for shard $index/$total"; exit 1; }
  batch=()
  while IFS= read -r file; do
    batch+=("$file")
    if [ "${#batch[@]}" -ge "$batch_size" ]; then
      run_retrying_hang "${batch[@]}" || status=1
      batch=()
    fi
  done <<<"$list"
  if [ "${#batch[@]}" -gt 0 ]; then
    run_retrying_hang "${batch[@]}" || status=1
  fi
else
  run_retrying_hang "test/$suite" --total-shards "$total" --shard-index "$index" || status=1
fi

[ "$status" -eq 0 ] || echo "::error::test/$suite failed"
exit "$status"
