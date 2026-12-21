#!/usr/bin/env bash
# Fixtures for scripts/ci_docs_only.sh.
# Run: bash scripts/__tests__/ci_docs_only_test.sh
set -uo pipefail
SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/ci_docs_only.sh"
fail=0

check() {
  local want="$1" input="$2" got
  got=$(printf '%b' "$input" | bash "$SCRIPT")
  if [ "$got" != "$want" ]; then
    echo "FAIL: want $want got $got for: $input"
    fail=1
  fi
}

check true  'docs/a.md\n'
check true  'README.md\ntasks/todo.md\n.claude/rules/x.md\nmemory/m.txt\ndocs/ops/y.md\n'
check false 'docs/a.md\nlib/main.dart\n'
check false '.github/workflows/test.yml\n'
check false 'pubspec.yaml\n'
check false 'functions/src/index.ts\n'
check false ''
check false '\n'
check false 'assets/legal/privacy_policy_sv.md\n'
check false 'docs/onboarding/workflow-map.html\n'
check true  'docs/loften/receptsidan.md\n'
check false 'docs/loften/receptsidan.md\nlib/main.dart\n'
check false 'CLAUDE.md\n'
check false 'docs/feature_inventory.csv\n'
check false 'test/unit/x/baseline.md\n'
check false 'functions/src/llm/PROMPT_CHANGELOG.md\n'
check false 'lib/notes/readme.md\n'
check false 'docsfoo/x.dart\n'
check false '.claude/rules/accepted-deviations.md\n'
check false 'docs/security/article-15-4-balancing-register.md\n'
check true  'docs/security/audit-logs-retention.md\n'
check false 'docs/tagging/data/nutrition_malin_review.csv\n'
check false 'docs/tagging/data/naring_granskning.json\n'
check false 'docs/tagging/data/Butlery_Ingredients_NUTRITION.csv\n'
check true  'docs/tagging/data/README.md\n'

if [ "$fail" -eq 0 ]; then echo "ci_docs_only: all fixtures passed"; fi
exit "$fail"
