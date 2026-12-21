# Deploy the assistant to Fly.io Mumbai (`bom`)

Low-cost India-region hosting for `rag_backend`. Machines scale to zero when
idle (`auto_stop_machines = "stop"`, `min_machines_running = 0`). This is
config only — nothing in this repo deploys itself.

Cloud Run in `asia-south1` remains available via `./deploy_backend.sh`. That
script now defaults `--min-instances` to `0` so an idle revision does not hold
a paid instance.

## Three commands

From `rag_backend/`, with the [Fly CLI](https://fly.io/docs/hands-on/install-flyctl/) installed and logged in:

```bash
fly apps create smartshelfkart-rag
fly secrets set \
  GEMINI_API_KEY="$GEMINI_API_KEY" \
  FIREBASE_SERVICE_ACCOUNT_JSON="$(cat /path/to/service-account.json)"
fly deploy --ha=false
```

`fly.toml` already sets `primary_region = "bom"`, so the Machine lands in
Mumbai. `--ha=false` keeps a single Machine, which is what scale-to-zero
expects.

Confirm:

```bash
curl -sS "https://smartshelfkart-rag.fly.dev/health"
```

## Required secrets

Set these with `fly secrets set`. Do not put values in `fly.toml`, `.env`, or
git.

| Secret | Why |
| :--- | :--- |
| `GEMINI_API_KEY` | Gemini API key. `GOOGLE_API_KEY` is accepted as a fallback by the process, but set `GEMINI_API_KEY` so the provider is unambiguous. |
| `FIREBASE_SERVICE_ACCOUNT_JSON` | Full JSON of a Firebase/GCP service account that can read and write Firestore for project `stockmanagement-27af8`. Fly has no GCP metadata server, so Application Default Credentials from Cloud Run do not apply. The image entrypoint writes this secret to a file and points `GOOGLE_APPLICATION_CREDENTIALS` at it. |

Optional, only if you use them:

| Secret | Why |
| :--- | :--- |
| `METRICS_TOKEN` | Shared secret for `/metrics` and `/api/observability/summary`. Leave unset to keep those routes closed. |
| `OTEL_EXPORTER_OTLP_ENDPOINT` | OTLP collector URL. Tracing stays off when this is empty. |
| `TINKER_API_KEY` | Only if `LLM_PROVIDER=tinker`. |

Non-secret model and project settings live in `fly.toml` `[env]`.

## Cost shape

- `shared-cpu-1x`, 1 GiB RAM — same memory Cloud Run uses for this image.
- Scale to zero after idle; the next request pays a cold start (the container
  has measured about six seconds to healthy on Cloud Run).
- HTTP health check: `GET /health`.

Point the Flutter client's assistant base URL at the Fly hostname after the
first successful `/health` response. CORS already allows the production web
origins; the API host can change without a client origin change.
