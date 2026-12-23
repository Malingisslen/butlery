#!/usr/bin/env bash
# Fixtures for scripts/wait_for_indexes.sh, with a fake `gcloud`.
# Run: bash scripts/__tests__/wait_for_indexes_test.sh
set -uo pipefail
SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/wait_for_indexes.sh"
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
mkdir -p "$dir/bin"
# composite.N / fields.N answer the Nth listing; the last file answers the rest.
cat > "$dir/bin/gcloud" <<'G'
#!/usr/bin/env bash
kind=$3
n=$(($(cat "$STATE/$kind.count" 2>/dev/null || echo 0) + 1))
echo "$n" > "$STATE/$kind.count"
while [ ! -f "$STATE/$kind.$n" ] && [ "$n" -gt 1 ]; do n=$((n - 1)); done
[ -f "$STATE/$kind.$n" ] || exit 1
cat "$STATE/$kind.$n"
G
chmod +x "$dir/bin/gcloud"
fails=0
new() { STATE="$dir/$1"; mkdir -p "$STATE"; export STATE; }
composite() { echo "[{\"name\":\"c\",\"state\":\"$2\"}]" > "$STATE/composite.$1"; }
field() {
  echo "[{\"name\":\"f\",\"indexConfig\":{\"indexes\":[{\"queryScope\":\"COLLECTION\",\"state\":\"READY\"},{\"queryScope\":\"COLLECTION_GROUP\",\"state\":\"$2\"}]}},{\"name\":\"exempt\",\"indexConfig\":{}}]" > "$STATE/fields.$1"
}
expect() {
  local want=$1 text=$2 got out
  out=$(PATH="$dir/bin:$PATH" INDEX_WAIT_TRIES=3 INDEX_WAIT_SECONDS=0 bash "$SCRIPT" p 2>&1)
  got=$?
  if [ "$got" = "$want" ] && grep -q "$text" <<<"$out"; then
    echo "ok: $STATE" | sed "s|$dir/||"
  else
    echo "FAIL: ${STATE##*/} (exit $got, wanted $want and '$text')"; echo "$out"; fails=$((fails + 1))
  fi
}

new all-ready; composite 1 READY; field 1 READY; expect 0 "All 3 indexes are READY"
new field-builds-then-ready; composite 1 READY; field 1 CREATING; field 2 READY; expect 0 "CREATING f (COLLECTION_GROUP)"
new composite-never-ready; composite 1 CREATING; field 1 READY; expect 1 "still not READY"
new field-never-ready; composite 1 READY; field 1 CREATING; expect 1 "still not READY"
new needs-repair; composite 1 READY; field 1 NEEDS_REPAIR; expect 1 "need repair"
new empty-listing; echo '[]' > "$STATE/composite.1"; echo '[]' > "$STATE/fields.1"; expect 1 "No indexes were listed"
new listing-fails; composite 1 READY; expect 1 ""
exit $((fails > 0))
