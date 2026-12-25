# Platform layer

The product is a Flutter app over Firestore with a Python server for its
assistant, Nova. This page covers what keeps that server honest: the exam, the
log, and the check of replies against the app. Then the reporting service and CI.

How Nova works is in [docs/NOVA_ASSISTANT.md](docs/NOVA_ASSISTANT.md).

Tests, the exam and CI run offline and free. Nothing in CI needs an API key.

---

## 1. The exam: `rag_backend/evals/`

Over a thousand short talks in Hindi, Hinglish and English, graded on what Nova
would do, never on its wording.

```bash
cd rag_backend
venv/bin/python -m evals.exam              # every set, from recorded replies
venv/bin/python -m evals.exam --failures   # with what went wrong
venv/bin/python -m evals.exam --live       # ask the real model and record it
```

What the model said to each line is kept in `evals/replies.json`, so a normal run
is free and needs no network. CI runs it with `--at-least 99`: it fails below 99
in 100, or when a line was never recorded. After a change to the prompt the
recordings are out of date, so record them again with `--live`.

`evals/medical.json` was written by somebody who had never seen the code. Keep it
that way, and write a new set like it before trusting a large change.

`python -m evals.setup_talk` asks the real model about the setup talk. It costs
money and nothing runs it by itself.

---

## 2. The log: `rag_backend/log.py`

One line of JSON for each thing that was asked, in Cloud Logging
(`jsonPayload.event="turn"`). It says what kind of thing was asked, whether code
or the model answered, how long it took, the tokens and a rough cost. A shop is a
short code. What was said or photographed is never written.

`event="failed"` names the kind of error and the place in the code.
`event="old_app"` shows who still uses an app from before 1.0.42.

The command to read the lines is in
[BACKEND_ARCHITECTURE.md](BACKEND_ARCHITECTURE.md#the-log).

---

## 3. The check of replies, from both sides

`rag_backend/replies_for_app.json` holds a real reply of every kind.

| Side | Test | Fails when |
|---|---|---|
| Server | `rag_backend/tests/test_app_contract.py` | the server would send something else, or offers a page the app does not have |
| App | `test/services/nova_replies_test.dart` | the app cannot read a reply, draw it, or open the page behind a button |

After a change to a reply:

```bash
cd rag_backend && venv/bin/python tools/record_replies.py
```

Then run the app's tests.

---

## 4. The financial read model — `reporting_service/`

Spring Boot over PostgreSQL, holding a projection of the financial data.

It exists because the reports — tax summary, aging, profit and loss, customer
exposure — were computed in memory on the client, over collections loaded in
full, with **no `.limit()` anywhere** in the reporting path. Around two thousand
lines of it. And because those questions are relational: *group by tax rate
across a quarter, bucket receivables by age, join lines to invoices to payments
and subtract.* Firestore is a good operational store and a poor analytical one.

```bash
cd reporting_service
JAVA_HOME=$(/usr/libexec/java_home -v 17) mvn test   # no DB, no Docker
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

## 5. CI: `.github/workflows/ci.yml`

Nine jobs, none of which needs a secret.

| Job | Gate |
|---|---|
| `flutter` | format on changed Dart files, `flutter analyze`, tests, coverage floor |
| `flutter-web` | `flutter build web --release` |
| `flutter-android` | release APK for each flavor |
| `web` | source HTML/JS, marketing-site build, the offline helper's test, SEO, calculators, links |
| `backend` | `ruff`, `python -m pytest -q tests`, `python -m evals.exam --at-least 99` |
| `reporting` | JVM tests, run twice: H2, then real PostgreSQL |
| `rules` | Firestore emulator tests with `npm ci` and pinned `firebase-tools` |
| `security` | blocking `pip-audit`, `npm audit` of the rules tests (reported only), gitleaks |
| `image` | both container images build; Trivy scans assistant and reporting |

Two details that are not boilerplate:

**`lib/firebase_options.dart` and `lib/firebase_options_gpb.dart` are
gitignored**, so a fresh checkout cannot even be analyzed. Every Flutter job
copies the `.example` files into place first. They hold no secrets and reach no
live project.

**`OFFLINE_MODE` is never set at the job level.** Every permission is granted
when it is set, so the permission tests would prove nothing. The tests that need
the offline shop set it themselves.

---

## Running everything locally

```bash
# Assistant service: tests, then the exam
cd rag_backend
venv/bin/pip install -r requirements.txt pytest ruff
venv/bin/ruff check .
venv/bin/python -m pytest -q tests
venv/bin/python -m evals.exam

# Reporting service
cd ../reporting_service
JAVA_HOME=$(/usr/libexec/java_home -v 17) mvn test

# Firestore rules (needs JDK 25)
cd ../test/rules && npm ci && npm run test:all

# Client
cd ../..
flutter analyze --no-pub
flutter test --no-pub
```

Full-tree `dart format` is still not a gate: most of `lib/` and `test/` are
not formatter-clean, and rewriting them would hide every real review. CI does
fail if a Dart file changed in the pull request is not formatted.
