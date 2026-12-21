#!/bin/sh
# Materialize Fly.io / generic container secrets that the Admin SDK expects as
# a file, then start the API. Cloud Run is unchanged: when the JSON secret is
# absent the process uses Application Default Credentials as it does today.
set -eu

if [ -n "${FIREBASE_SERVICE_ACCOUNT_JSON:-}" ] && [ -z "${GOOGLE_APPLICATION_CREDENTIALS:-}" ]; then
  umask 077
  creds_file="${FIREBASE_CREDENTIALS_FILE:-/tmp/firebase-service-account.json}"
  printf '%s' "$FIREBASE_SERVICE_ACCOUNT_JSON" > "$creds_file"
  chmod 600 "$creds_file"
  export GOOGLE_APPLICATION_CREDENTIALS="$creds_file"
fi

exec uvicorn main:app --host 0.0.0.0 --port "${PORT:-8080}" --workers 1 --timeout-keep-alive 65
