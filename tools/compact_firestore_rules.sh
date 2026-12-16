#!/usr/bin/env bash
# Firebase refuses a rules release whose sources exceed 262144 bytes, and
# firestore.rules is mostly comments. Deploy workflows run this on their own
# checkout before `firebase deploy`: it deletes whole-line `//` comments and
# blank lines in place. A rules string cannot span lines, so a line that starts
# with `//` is never inside one. The committed file keeps its comments.
set -euo pipefail
f="${1:-firestore.rules}"
limit=262144
before=$(wc -c < "$f")
sed -i -E '/^[[:space:]]*\/\//d; /^[[:space:]]*$/d' "$f"
after=$(wc -c < "$f")
echo "compact_firestore_rules: $f $before -> $after bytes (limit $limit)"
if [ "$after" -ge "$limit" ]; then
  echo "::error::$f is $after bytes after removing comments; Firebase allows less than $limit." >&2
  exit 1
fi
