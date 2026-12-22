#!/usr/bin/env bash
# Fixtures for scripts/staging_functions_state.sh, with a fake `gh`.
# Run: bash scripts/__tests__/staging_functions_state_test.sh
set -uo pipefail
SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/staging_functions_state.sh"
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
mkdir -p "$dir/bin" "$dir/api"
cat > "$dir/bin/gh" <<'G'
#!/usr/bin/env bash
url="$2"
case "$url" in
  *artifacts\?name=*) f=artifacts.json ;;
  */zip) id=${url%/zip}; cat "$FAKE/zip-${id##*/}"; exit 0 ;;
  *) f="run-${url##*/}.json" ;;
esac
[ -e "$FAKE/$f" ] || exit 1
jq -r "$4" "$FAKE/$f"
G
chmod +x "$dir/bin/gh"
export FAKE="$dir/api" GITHUB_REPOSITORY=me/app

zip_state() { # artifact id, content
  printf '%s' "$2" > "$dir/staging-functions-state.json"
  rm -f "$dir/a.zip"
  (cd "$dir" && python3 -m zipfile -c a.zip staging-functions-state.json)
  mv "$dir/a.zip" "$FAKE/zip-$1"
}
run() { # run id, event, path, repo
  printf '{"event":"%s","path":"%s","head_repository":{"full_name":"%s"}}' "$2" "$3" "$4" > "$FAKE/run-$1.json"
}
fail=0
check() { # name, expected content of the output file ("" = no file), expected exit
  rm -f "$dir/out"
  PATH="$dir/bin:$PATH" bash "$SCRIPT" "$dir/out" > "$dir/log" 2>&1
  local code=$? got=""
  [ ! -e "$dir/out" ] || got=$(cat "$dir/out")
  if [ "$got" = "$2" ] && [ "$code" = "$3" ]; then echo "PASS $1"
  else echo "FAIL $1: exit $code, got '$got'"; cat "$dir/log"; fail=1; fi
}
D=.github/workflows/deploy-firebase.yml
A='{"artifacts":[%s]}'
art() { printf '{"id":%s,"expired":%s,"created_at":"%s","workflow_run":{"id":%s}}' "$1" "$2" "$3" "$4"; }

printf "$A" "" > "$FAKE/artifacts.json"
check "no artifact writes nothing" "" 0

run 11 workflow_dispatch "$D" me/app; zip_state 1 '{"landed":{"a":"old"}}'
run 12 workflow_dispatch "$D" me/app; zip_state 2 '{"landed":{"a":"new"}}'
printf "$A" "$(art 1 false 2026-01-01T00:00:00Z 11),$(art 2 false 2026-01-02T00:00:00Z 12)" > "$FAKE/artifacts.json"
check "the newest wins, whatever order the API answers in" '{"landed":{"a":"new"}}' 0

run 13 pull_request .github/workflows/evil.yml fork/app; zip_state 3 '{"landed":{"a":"forged"}}'
run 14 workflow_dispatch .github/workflows/other.yml me/app; zip_state 4 '{"landed":{"a":"other"}}'
printf "$A" "$(art 4 false 2026-01-04T00:00:00Z 14),$(art 3 false 2026-01-03T00:00:00Z 13),$(art 2 false 2026-01-02T00:00:00Z 12)" > "$FAKE/artifacts.json"
check "an artifact from another workflow is ignored" '{"landed":{"a":"new"}}' 0

run 13 pull_request "$D" me/app
run 14 workflow_dispatch "$D" fork/app
check "the workflow path alone is not enough" '{"landed":{"a":"new"}}' 0

printf "$A" "$(art 2 true 2026-01-02T00:00:00Z 12)" > "$FAKE/artifacts.json"
check "an expired artifact is ignored" "" 0

zip_state 2 'broken'
printf "$A" "$(art 1 false 2026-01-01T00:00:00Z 11),$(art 2 false 2026-01-02T00:00:00Z 12)" > "$FAKE/artifacts.json"
check "an unreadable newest state never falls back to an older one" "" 0

rm "$FAKE/artifacts.json"
check "a failed read stops the deploy" "" 1
exit $fail
