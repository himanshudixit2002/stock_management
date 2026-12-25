# Runbook: the assistant stops answering

The assistant runs on Cloud Run (service `rag-backend`, `asia-south1`). It reads
the shop from Firestore and asks Google's models through Vertex AI. The rest of
the app talks to Firestore by itself and keeps working while it is down, so an
outage here is easy to read as a fault in the app.

## What people see

| Message in Nova begins | Likely cause |
| :--- | :--- |
| "I am not working right now." | the server answered with 500 or more |
| "I could not connect." | no answer reached the phone |
| "I am not allowed to answer for this business." | sign-in or membership (401, 403) |
| "Too many people are asking me now." | the per-minute limit (429) |

## Check in this order

```bash
# 1. Is the server serving at all?
curl -s -w '\n%{http_code}\n' \
  https://rag-backend-647731796550.asia-south1.run.app/health

# 2. If not 200, read the reason. Cloud Run explains itself here.
gcloud logging read 'resource.type="cloud_run_revision" AND
  resource.labels.service_name="rag-backend"' --limit 20 --freshness=1h \
  --format='value(timestamp,severity,httpRequest.status,textPayload)'
```

**A 200 with `"model_answering": false`** means the server is up but Google is
refusing or not answering the model. Nova then answers only what needs no model.
Look for lines starting `[model]` in the log.

**Errors inside the server** are logged as `jsonPayload.event="failed"`, with the
kind of error and the file and line.

**A 500 or 503 that returns in well under a second never reached the container.**
Cloud Run rejected it at the front door, so the service description looks healthy
(`ContainerHealthy: True`, 100% traffic, `allUsers` invoker). Do not start there.
This happened on 2026-09-09: the request log said `The request failed because
billing is disabled for this project`, because the billing account had been
closed.

`gcloud billing projects describe` reports `billingEnabled: true` when an account
is only attached. A **closed** account still reports true and still refuses every
request. Check `open` on the account itself:

```bash
gcloud billing accounts describe ACCOUNT_ID --format='value(open)'
```

`bash scripts/restore_ai_backend.sh` does the billing check, sets the instance
limits and polls `/health` until it answers. It does not link billing: which
account pays is a decision for a person.

## Cost settings

`./deploy_backend.sh` deploys with these. Each but the last can be overridden
from the environment.

| Setting | Value |
| :--- | :--- |
| Minimum instances | 0 |
| Maximum instances | 1 |
| CPU, memory | 1 vCPU, 512Mi |
| Concurrency | 40 |
| Request timeout | 120 seconds |
| CPU billing | only while a request runs; no startup CPU boost |

With a minimum of 0, the first request after a quiet time waits for the server to
start. The app tries again, and falls back from the streamed answer to a plain
request. The maximum bounds the cost, since a request can call a paid model.

Deploying runs the server's tests and the exam first.
