#!/usr/bin/env bash
# GitHub gives a Dependabot pull request none of the repository's secrets, so
# the Android jobs had no google-services.json and no signing key and every such
# pull request stayed red. This writes stand-ins, so the job still proves that
# the new versions build, without giving third-party updates a real key.
#
#   scripts/ci_dependabot_android_files.sh              google-services.json
#   scripts/ci_dependabot_android_files.sh --signing    also a throwaway key
#
# The Firebase values are the committed ones in lib/firebase_options.dart: the
# app compares them with the native ones at startup.
set -euo pipefail

cd "$(git rev-parse --show-toplevel)"

block=$(sed -n '/static const FirebaseOptions android = /,/);/p' lib/firebase_options.dart)
value() {
  local v
  v=$(sed -n "s/^ *$1: '\([^']*\)',\$/\1/p" <<<"$block")
  [ -n "$v" ] || { echo "::error::$1 not found in the android block of lib/firebase_options.dart" >&2; exit 1; }
  printf '%s' "$v"
}
api_key=$(value apiKey)
app_id=$(value appId)
sender=$(value messagingSenderId)
project=$(value projectId)
bucket=$(value storageBucket)

jq -n --arg key "$api_key" --arg app "$app_id" --arg sender "$sender" \
  --arg project "$project" --arg bucket "$bucket" '{
    project_info: {project_number: $sender, project_id: $project, storage_bucket: $bucket},
    client: [{
      client_info: {mobilesdk_app_id: $app, android_client_info: {package_name: "se.butlery.app"}},
      oauth_client: [],
      api_key: [{current_key: $key}],
      services: {appinvite_service: {other_platform_oauth_client: []}}
    }],
    configuration_version: "1"
  }' > android/app/google-services.json

if [ "${1:-}" = "--signing" ]; then
  password=$(od -An -N16 -tx1 /dev/urandom | tr -d ' \n')
  rm -f android/app/upload-keystore.jks
  keytool -genkeypair -keystore android/app/upload-keystore.jks -alias throwaway \
    -storepass "$password" -keypass "$password" -keyalg RSA -keysize 2048 \
    -validity 2 -dname "CN=Butlery CI throwaway" 2>/dev/null
  cat > android/key.properties <<EOF
storePassword=$password
keyPassword=$password
keyAlias=throwaway
storeFile=upload-keystore.jks
EOF
fi
