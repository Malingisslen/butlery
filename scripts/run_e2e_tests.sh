#!/bin/bash
# Called by staging-journeys.yml with a staging-only credential.
set -euo pipefail

if [[ "$#" != 2 || "$1" != "--tier" || "$2" != "staging" ]]; then
  echo "Usage: $0 --tier staging" >&2
  exit 2
fi

cd functions
npm run build
node scripts/staging-journeys.js --project butlery-app-staging
