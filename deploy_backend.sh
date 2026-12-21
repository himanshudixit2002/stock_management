#!/bin/bash
set -euo pipefail

PROJECT_ID="stockmanagement-27af8"
REGION="asia-south1"
SERVICE="rag-backend"
# Default 0 so an idle revision does not hold a paid instance. Override with
# MIN_INSTANCES=1 when a deploy needs to avoid cold starts.
MIN_INSTANCES="${MIN_INSTANCES:-0}"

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
# --min-instances=0 is the idle-cost default. The first request after idle
# takes several seconds; --cpu-boost speeds that start. Set MIN_INSTANCES=1
# to keep one instance warm (~$8-12/month).
# --cpu-boost speeds up container start when it does have to scale up.
gcloud run deploy "$SERVICE" \
  --source . \
  --region "$REGION" \
  --project "$PROJECT_ID" \
  --allow-unauthenticated \
  --min-instances="${MIN_INSTANCES}" \
  --cpu-boost \
  --concurrency=40 \
  --memory=1Gi \
  --timeout=120 \
  --update-env-vars="ROUTER_MODEL=gemini-2.5-flash-lite,AGENT_MODEL=gemini-2.5-flash,HEAVY_MODEL=gemini-2.5-pro,GCP_PROJECT=$PROJECT_ID,GCP_LOCATION=$REGION,FACTS_TTL_SECONDS=45,FACTS_WINDOW_DAYS=90"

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
