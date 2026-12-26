#!/usr/bin/env bash
# Every unit file of a shard reaches flutter exactly once, and a failing batch
# fails the cell without stopping the batches after it.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
scripts="$here/.."
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export CALLS="$tmp/calls" FAIL_ON="$tmp/fail_on" RETRY_SLEEP=0

mkdir -p "$tmp/bin" "$tmp/work/test/unit"
cat >"$tmp/bin/flutter" <<'EOF'
#!/usr/bin/env bash
for a in "$@"; do case "$a" in *_test.dart) echo "$a" >>"$CALLS" ;; esac; done
if [ -f "$FAIL_ON" ] && printf '%s\n' "$@" | grep -qxF "$(cat "$FAIL_ON")"; then
  echo '00:01 +3 -1: Some tests failed.'
  exit 1
fi
echo '00:01 +3: All tests passed!'
EOF
chmod +x "$tmp/bin/flutter"
export PATH="$tmp/bin:$PATH"
for i in $(seq -w 1 95); do : >"$tmp/work/test/unit/f${i}_test.dart"; done
cd "$tmp/work"

expect() { # label want got
  if [ "$2" != "$3" ]; then echo "FAIL $1: want $2, got $3"; exit 1; fi
}

bash "$scripts/cross_os_run_tests.sh" unit 1 0 >/dev/null
expect "all files run once" 95 "$(sort -u "$CALLS" | wc -l | tr -d ' ')"
expect "no file runs twice" 95 "$(wc -l <"$CALLS" | tr -d ' ')"

: >"$CALLS"
echo 'test/unit/f01_test.dart' >"$FAIL_ON"
if bash "$scripts/cross_os_run_tests.sh" unit 1 0 >/dev/null; then
  echo "FAIL a failing batch must fail the cell"
  exit 1
fi
expect "later batches still run, failures are not retried" 95 "$(wc -l <"$CALLS" | tr -d ' ')"
echo "cross_os_run_tests_test: ok"
