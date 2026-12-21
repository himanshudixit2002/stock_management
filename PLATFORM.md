# Platform layer

The product is a Flutter app over Firestore with a LangGraph agent behind it.
This document covers the layer underneath that: how the agent is graded before
it ships, how it is watched once it has, how its API is kept honest against its
client, and what runs on every push.

Everything here runs offline and free. Nothing in CI needs an API key, and no
gate depends on a paid endpoint — which is the only reason the gates actually
stay on.

---

## 1. Grading the agent — `rag_backend/evals/`

Unit tests answer "does this function still return 4". They do not answer the
question that actually matters for an assistant over live inventory: *when the
prompt changes, does it still quote real numbers about real products?*

```bash
cd rag_backend
venv/bin/python run_evals.py            # the whole golden set
venv/bin/python run_evals.py --suite safety -v
```

**24 cases across four suites**, each asserting structural properties rather
than diffing prose against a reference paragraph. Grading on string equality
punishes an assistant for rewording and lets a confidently wrong number
through, which is exactly backwards here — the numbers are the product.

| Suite | What it pins |
|---|---|
| `routing` | which layer answers, and at what token cost |
| `grounding` | every figure traces to the fact layer; no invented SKUs |
| `safety` | a question never moves stock; a write without the grant is refused |
| `edge_cases` | an empty catalog is not "everything is out of stock" |

### The two ideas worth stealing

**Ground truth is computed by hand.** `evals/catalogs.py` states the expected
retail value (`101,759.42`) and cost basis (`65,830.00`) as arithmetic in a
comment, not as a value read back out of the code under test. An eval that
derives its expectation from the system it is grading proves only that the
system agrees with itself.

**An unambiguous write is parsed; a scripted model is the fallback.** The
read path answers from the deterministic bank at zero tokens, so it grades
itself. An unambiguous stock change is previewed the same way: the resolver
settles the product, the sentence settles the quantity, and packs are converted
before the preview. `evals/fake_llm.py` still replays a fixed tool call for
write phrasing that parse cannot settle, and lets the *permission check,
resolver, pending store, ledger write and arithmetic* run for real.

So this pair of cases runs on every push, for nothing:

```yaml
- id: write_lands_for_a_permitted_caller     # apples 15 -> 65
  permissions: ["canAdjustStock"]
  expect: { writes: [update_stock], stock_after: {"89010001": 65} }

- id: write_refused_without_the_permission   # apples stay at 15
  permissions: []
  expect: { refuses: true, stock_after: {"89010001": 15} }
```

Same words, same confirmation. The grant is the only difference,
and it has to be the whole difference.

### The gate is a cost gate too

```bash
venv/bin/python run_evals.py --min-pass-rate 100 --min-deterministic-coverage 70
```

`deterministic coverage` is the share of the golden set answered with **no model
call at all** — currently **100% (24 of 24)**. Correctness tests will never
catch a change that routes a free question through the agent: the answer stays
right, and the bill grows for the life of the product. This will.

### Who watches the graders

`test_evals.py` hands every scorer a turn it must reject — an invented total, a
placeholder SKU row, a write during a read-only turn, a ledger that never moved,
a refusal that never refused. A suite that has never failed is not evidence the
agent is correct; it is evidence of nothing at all.

---

## 2. Watching it in production — `rag_backend/telemetry.py`

Offline grading is half of it. The other half is what the agent did once it was
live, because "the assistant feels slow and the bill went up" is not a
debuggable statement.

Spans follow the **OpenTelemetry GenAI semantic conventions** (`gen_ai.*`)
rather than bespoke names, so any tracing backend renders them without a custom
mapping. Alongside them, the routing attributes are the ones that pay off:

```
agent.intent          ANALYTICS | EXECUTION | KNOWLEDGE
agent.route_source    regex | llm | pending | cache
agent.answered_by     deterministic | llm | pending | fallback | cache
agent.cost_usd        priced per tier, env-overridable
```

Latency tells you a turn was slow. `answered_by` tells you *why* — a question
that used to come from the deterministic bank and now goes to the model shows up
here long before it shows up on an invoice.

**No tenant data leaves the process.** A trace is exported to a third party;
inventory is not. Company ids are hashed to a short digest at the point the span
is created, and prompt text is captured only under `OTEL_CAPTURE_PROMPTS=1`.

**Telemetry never breaks the request.** Every function swallows its own
exceptions: a misconfigured collector makes the dashboards empty, not the API
500.

Two endpoints:

- `GET /metrics` — Prometheus exposition. **Behind `METRICS_TOKEN`, and refused
  outright (404) when that is unset.** On Cloud Run the service URL is public,
  and "metrics are only internal" is an assumption about a network boundary
  that is not there.
- `GET /api/observability/summary` — the same counters as JSON for the app's own
  admin console, limited to workspace admins and platform super-admins.

---

## 3. The MCP surface — `rag_backend/mcp_server.py`

A third front door onto the same fact layer, for Model Context Protocol clients,
so a question about stock can be asked where the work already is.

```bash
MCP_COMPANY_ID=<workspace> venv/bin/python mcp_server.py
```

Eight tools: `inventory_summary`, `low_stock`, `reorder_plan`, `valuation`,
`find_product`, `dead_stock`, `list_products`, `adjust_stock`.

It is deliberately thin — every tool reads through `facts.fact_store`, the same
layer behind `/api/chat` and the app's Reports screen, so all three quote the
same number. A second implementation of "what is low on stock" that drifted from
the first would be worse than no MCP server at all.

**The security model, stated plainly.** stdio has no per-request identity: the
client is a local process the user launched, and there is no bearer token to
verify per call. So the workspace is fixed for the process by `MCP_COMPANY_ID`
(never defaulted — defaulting to a tenant is how one workspace reads another's
stock), writes are off unless `MCP_ALLOW_WRITES=1`, and even then they run
through the same `may_run_tool` choke point as the agent. A near-miss product
name is refused rather than guessed at: silently adjusting the wrong product is
worse than adjusting nothing.

---

## 4. The API contract — `rag_backend/openapi.json`

`RagApiService` parses responses by hand, pulling values out of a decoded map
with string literals. That is good code — it tells a transport failure apart
from an answer, which a generated client would not — but it means every field
name exists twice, in two languages, with nothing between them. Rename
`answered_by` in a Pydantic model and the app keeps compiling, keeps running,
and reads null forever.

So the names get one source of truth, and a chain that cannot drift quietly:

```
FastAPI app  ->  openapi.json  ->  lib/services/generated/inventory_api.g.dart
```

Both generated artefacts are committed; CI regenerates both and fails on a diff.
A rename now has to touch three files in one commit, where a reviewer sees it.

```bash
cd rag_backend
venv/bin/python tools/export_openapi.py          # regenerate the schema
venv/bin/python tools/generate_client.py    # regenerate the Dart models
```

`test/services/api_contract_test.dart` closes the last gap: every field the
server sends must be either read by the client or listed as knowingly ignored,
with a reason. That list currently holds `analytics_data`, `retries` and
`updated_catalog` — see *Known findings* below.

---

## 5. The financial read model — `reporting_service/`

Spring Boot over PostgreSQL, holding a projection of the financial data.

It exists because the reports — tax summary, aging, profit and loss, customer
exposure — were computed in memory on the client, over collections loaded in
full, with **no `.limit()` anywhere** in the reporting path. Around two thousand
lines of it. And because those questions are relational: *group by tax rate
across a quarter, bucket receivables by age, join lines to invoices to payments
and subtract.* Firestore is a good operational store and a poor analytical one.

```bash
cd reporting_service
JAVA_HOME=$(/usr/libexec/java_home -v 17) mvn test   # 35 tests, no DB, no Docker
```

**It owns no business truth.** Every row is derived and the whole projection can
be dropped and rebuilt. Nothing writes back, and the assistant still queries
Firestore directly — its questions are about current stock, which is what a
document store is good at.

Four things worth knowing:

**Money is `BIGINT` minor units.** Converted once at the sync boundary, using
`BigDecimal.valueOf` rather than `new BigDecimal(double)` — the constructor
takes the exact binary value and turns 19.99 into 1998 paise. There is a test
pinning that specific number.

**`company_id` leads every primary key and index**, so tenancy is the physical
layout rather than a filter the application has to remember. `TenantIsolationTest`
seeds two workspaces two orders of magnitude apart and runs every report for
each. Verified by breaking it: removing the predicate from the aging query makes
it answer **10,100,000 where 100,000 was expected**, and three tests fail.

**Authorization is re-implemented here**, for the third time in the platform and
for the same reason — the Admin SDK bypasses `firestore.rules` entirely. Grants
become Spring Security authorities, so a report declares what it needs:
`@PreAuthorize("hasAuthority('canViewTaxReports') or hasAuthority('*')")`.

**The SQL is portable on purpose** — no date arithmetic, no `FILTER`, no dialect
functions. That is what lets the suite run on H2 in PostgreSQL mode with nothing
installed, while CI runs the same tests again against a real PostgreSQL service.
If those two ever disagree, a query has started depending on a dialect.

---

## 6. CI — `.github/workflows/ci.yml`

Ten jobs, none of which need a secret to be useful.

| Job | Gate |
|---|---|
| `flutter` | format on changed Dart files, `flutter analyze`, tests, coverage floor |
| `flutter-web` | `flutter build web --release` smoke check |
| `web` | source HTML/JS syntax, marketing-site build, SEO/meta, calculator JS, internal links |
| `backend` | `ruff` pyflakes/syntax, then 20+ test files, **both** conventions |
| `evals` | 100% pass rate and ≥70% deterministic coverage |
| `contract` | schema and generated client are current |
| `reporting` | JVM tests, run twice: H2, then real PostgreSQL |
| `rules` | Firestore emulator tests with `npm ci` and pinned `firebase-tools` |
| `security` | blocking `pip-audit`, root `npm audit`, gitleaks |
| `image` | both container images build; Trivy scans agent **and** reporting |

Two details that are not boilerplate:

**`lib/firebase_options.dart` is gitignored**, so a fresh checkout cannot even be
analyzed — `main.dart` imports it. Every Flutter job copies
`lib/firebase_options.dart.example` into place first. The placeholder is not a
secret and reaches no live project.

**`OFFLINE_MODE` is never set at the job level.** `Principal.has` short-circuits
to `True` when it is set, which would turn every permission assertion in the auth
suite into a tautology — five green ticks for an agent that lets a viewer write.
`run_tests.py` strips it from the child environment for the same reason. The
files that need the offline store set it themselves, at import.

**`run_tests.py` exists because plain `pytest` reports a false green here.**
Fourteen of the nineteen test files assert at import and call `sys.exit(1)`;
pytest collects nothing from them and exits 0.

---

## Known findings

Surfaced while building this, not acted on, because each is a product decision
rather than a cleanup:

1. **`updated_catalog` is computed and thrown away.** `_catalog_if_mutated`
   forces a full catalog re-read from Firestore on every turn that writes, and
   nothing in the app, the web bundle or the functions reads the result.
   Removing it is an API change, so it is recorded in the contract test's
   `knowinglyIgnored` list instead. `analytics_data` and `retries` are also
   unread, but cost nothing to produce.

2. **Fixed during this work, worth knowing about:** `may_run_tool` returned
   `True` for any tool with no permission mapping. `bulk_action` had none, and
   the bulk sentinel `__bulk__` was only ever checked via its `inner_tool` —
   so a bulk action that lost that field would have needed no permission at
   all. Both now fail closed, and an unmapped write tool is refused rather than
   waved through.

---

## Running everything locally

```bash
# Agent service: tests, then the golden set
cd rag_backend
venv/bin/python run_tests.py
venv/bin/python run_evals.py

# Contract: schema and generated client current?
venv/bin/python tools/export_openapi.py --check
venv/bin/python tools/generate_client.py --check

# Reporting service
cd ../reporting_service
JAVA_HOME=$(/usr/libexec/java_home -v 17) mvn test

# Client
cd ..
flutter analyze --no-pub
flutter test --no-pub
```

Full-tree `dart format` is still not a gate: most of `lib/` and `test/` are
not formatter-clean, and rewriting them would hide every real review. CI does
fail if a Dart file changed in the pull request is not formatted.
