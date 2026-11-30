#!/usr/bin/env bash
# Prints the test files (test/unit by default) that belong to one shard, round-robin over the
# sorted file list. `flutter test --shard-index` cuts the sorted list into
# contiguous slices, so a heavy directory (services/, viewmodels/) lands in a
# single shard; striding spreads every directory over all shards.
set -euo pipefail

total="${1:?usage: unit_shard_files.sh <total-shards> <shard-index> [dir]}"
index="${2:?usage: unit_shard_files.sh <total-shards> <shard-index> [dir]}"
dir="${3:-test/unit}"

find "$dir" -name '*_test.dart' | LC_ALL=C sort |
  awk -v t="$total" -v i="$index" '(NR - 1) % t == i'
