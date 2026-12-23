#!/bin/bash
set -euo pipefail

PROJECT_ID="stockmanagement-27af8"
REGION="asia-south1"
SERVICE="rag-backend"
# Strict minimum-cost defaults: scale to 0 when idle, cap at 1 instance,
# request-only CPU billing (throttled between requests), 1 vCPU / 512Mi RAM,
# no startup CPU boost. Override via env vars if needed.
MIN_INSTANCES="${MIN_INSTANCES:-0}"
MAX_INSTANCES="${MAX_INSTANCES:-1}"
CPU="${CPU:-1}"
MEMORY="${MEMORY:-512Mi}"
CONCURRENCY="${CONCURRENCY:-40}"
TIMEOUT="${TIMEOUT:-120}"
# Nova's natural Indian voice (rag_backend/voice_cloud.py). "Sulafat" turns it on,
# "off" turns it off, and empty leaves the service as it is. Needs, once:
#   gcloud services enable texttospeech.googleapis.com --project "$PROJECT_ID"
# Free up to 1,000,000 characters a month; it stops itself at 900,000.
NOVA_CLOUD_VOICE="${NOVA_CLOUD_VOICE:-}"

cd "$(dirname "$0")/rag_backend"

if [ -x ./venv/bin/python ]; then
  PYTHON=./venv/bin/python
elif [ -x .venv/bin/python ]; then
  PYTHON=.venv/bin/python
elif command -v python3 >/dev/null 2>&1; then
  PYTHON=python3
else
  echo "ABORT: no Python interpreter found (checked ./venv/bin/python, .venv/bin/python, python3)." >&2
  exit 1
fi
"$PYTHON" -c "import fastapi" >/dev/null 2>&1 || {
  echo "ABORT: $PYTHON is missing backend dependencies; install rag_backend/requirements.txt first." >&2
  exit 1
}

echo "=== Running backend tests before deploy ==="
"$PYTHON" run_tests.py

echo "=== Deploying $SERVICE to Cloud Run ==="
# Minimum-bill shape:
#   --min-instances=0 / --min=0  -> scales to 0 when idle ($0 idle compute)
#   --max-instances=1 / --max=1  -> never scales past 1 instance
#   --cpu-throttling             -> request-based billing only (no idle CPU)
#   --no-cpu-boost               -> no extra startup CPU allocation
#   --cpu=1 --memory=512Mi       -> smallest config allowing >1 concurrent req
gcloud run deploy "$SERVICE" \
  --source . \
  --region "$REGION" \
  --project "$PROJECT_ID" \
  --allow-unauthenticated \
  --min-instances="${MIN_INSTANCES}" \
  --max-instances="${MAX_INSTANCES}" \
  --min="${MIN_INSTANCES}" \
  --max="${MAX_INSTANCES}" \
  --cpu-throttling \
  --no-cpu-boost \
  --cpu="${CPU}" \
  --memory="${MEMORY}" \
  --concurrency="${CONCURRENCY}" \
  --timeout="${TIMEOUT}" \
  --update-env-vars="ROUTER_MODEL=gemini-3.5-flash-lite,AGENT_MODEL=gemini-3.5-flash-lite,HEAVY_MODEL=gemini-3.5-flash,GCP_PROJECT=$PROJECT_ID,GCP_LOCATION=$REGION,FACTS_TTL_SECONDS=45,FACTS_WINDOW_DAYS=90${NOVA_CLOUD_VOICE:+,NOVA_CLOUD_VOICE=$NOVA_CLOUD_VOICE}"

# Set GEMINI_API_KEY explicitly rather than relying on the silent fall-through
# to Vertex, so which provider serves a request is never a mystery:
#   gcloud run services update $SERVICE --region $REGION \
#     --update-secrets=GEMINI_API_KEY=gemini-api-key:latest

echo "=== Deployment complete ==="
URL=$(gcloud run services describe "$SERVICE" --region "$REGION" --project "$PROJECT_ID" \
  --format='value(status.url)')
echo "$URL"
curl -fsS "$URL/health" >/dev/null
echo "  ok    $URL/health"
