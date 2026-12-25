<div align="center">
  <img src="brand/logo.svg" alt="SmartShelfKart" width="110" />

  # SmartShelfKart

  **A multi-tenant inventory platform with an AI assistant that refuses to guess.**

  [![CI](https://github.com/himanshudixit2002/stock_management/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/himanshudixit2002/stock_management/actions/workflows/ci.yml)
  [![Java](https://img.shields.io/badge/Java%2017-Spring%20Boot%203-6DB33F?logo=springboot&logoColor=white)](reporting_service/)
  [![Python](https://img.shields.io/badge/Python%203.12-FastAPI-3776AB?logo=python&logoColor=white)](rag_backend/)
  [![Flutter](https://img.shields.io/badge/Flutter-Web%20%C2%B7%20Android%20%C2%B7%20iOS-02569B?logo=flutter&logoColor=white)](https://flutter.dev)
  [![PostgreSQL](https://img.shields.io/badge/PostgreSQL-Flyway-4169E1?logo=postgresql&logoColor=white)](reporting_service/)

  **[Live app](https://smartshelfkart.com/app)** · **[Google Play](https://play.google.com/store/apps/details?id=com.stockmanager.stock_management)** · **[Architecture reference (PDF)](SmartShelfKart-Architecture.pdf)** · **[Platform notes](PLATFORM.md)**

</div>

---

## What this is

Inventory software for small businesses: purchasing, sales, warehousing, light
manufacturing, service jobs and the financial reports that come out of them. It
runs in production on the web and Google Play.

It has an assistant called Nova. You can ask it *"what's running low"* or
*"add 50 units of the blue widgets"*, in Hindi, Hinglish or English. One short
call to a small model turns the sentence into a form. Code works out every figure
from the shop's records and words the answer. Nothing changes without a yes.

---

## Architecture

Four runtimes, with a deliberate imbalance in how much each is trusted.

```mermaid
flowchart TD
    C["Client<br/><i>Flutter · web, Android, iOS</i>"]
    R["firestore.rules"]
    FS[("Firestore")]
    A["Assistant service<br/><i>FastAPI</i>"]
    RS["Reporting service<br/><i>Spring Boot · JPA</i>"]
    PG[("PostgreSQL<br/><i>analytical read model</i>")]

    C -->|"client SDK"| R --> FS
    C -->|"HTTPS + ID token"| A
    C -->|"HTTPS + ID token"| RS
    A  -.->|"Admin SDK — bypasses rules"| FS
    RS -.->|"Admin SDK — bypasses rules"| FS
    RS -->|"projection rebuild"| PG

    style R fill:#fff4e6,stroke:#e8a33d
    style FS fill:#e8f0fe,stroke:#4a7fb5
    style PG fill:#e8f0fe,stroke:#4a7fb5
```

| Runtime | Responsibility | Trusted? |
|---|---|---|
| **Client** (Flutter) | All user interaction; reads and writes Firestore directly | No — every write is re-checked by rules |
| **Firestore + rules** | System of record, and the primary authorization boundary | Rules are authoritative for the client SDK |
| **Assistant** (Python) | Nova: questions, changes after a yes, photos of bills and shelves, the setup talk | Runs on the Admin SDK, which **bypasses rules** — so it re-implements them |
| **Reporting** (Java) | Tax, aging, P&L over a PostgreSQL projection | Same — and read-only with respect to business data |

> The dotted arrows are the whole security story. The Admin SDK ignores
> `firestore.rules` completely, so **both** back-end services re-implement the
> authorization model — 117 permission keys, resolved the same way the rules
> resolve them. Miss that and the assistant becomes a way around every permission
> in the product.

---

## How the assistant answers

```mermaid
flowchart LR
    Q([what was said]) --> K{meaning<br/>already known?}
    K -->|yes| F[the form]
    K -->|no| M[one short call<br/>to a small model] --> F
    F --> C[checked by code:<br/>names, numbers]
    C -->|a question| S[sums and words<br/>by code]
    C -->|a change| Y[a card, then a yes,<br/>then done]
    C -->|advice| AD[sums by code,<br/>figures checked]

    style M fill:#fce8e6,stroke:#d93025
    style S fill:#e6f4ea,stroke:#34a853
```

The model never works out a figure. When Nova is not sure which product is
meant, it asks and gives choices to tap. When Google does not answer, known
sentences still work. The whole path is in
[docs/NOVA_ASSISTANT.md](docs/NOVA_ASSISTANT.md).

---

## Decisions worth reading

Six choices that look odd until you know why.

<table>
<tr><th align="left" width="34%">Decision</th><th align="left">Reasoning</th></tr>

<tr><td><strong>The model reads, code answers.</strong></td>
<td>The model turns a sentence into a form of what is wanted, about what, and when. Code checks that each name is in the shop and each number was said, then does the sums and writes the sentence. So the worst the model can do is misunderstand, and that can be seen on the card or in the answer.</td></tr>

<tr><td><strong>No vector search.</strong></td>
<td>Inventory is structured, relational, numeric data. <em>"How many units of SKU 89010001 do I have"</em> has an exact answer a query returns exactly; embedding the stock table and hoping cosine similarity surfaces the right row is strictly worse — slower, dearer, and capable of returning a confidently wrong neighbour. And no amount of nearest-neighbour search computes a <code>SUM</code>.</td></tr>

<tr><td><strong>Money is <code>BIGINT</code> minor units</strong>, never a float.</td>
<td>A <code>DOUBLE</code> column accumulates error across a quarter and eventually reports a tax total of <code>4999.999999997</code>. The conversion happens once, at the sync boundary, using <code>BigDecimal.valueOf</code> — <code>new BigDecimal(19.99)</code> takes the exact binary value and yields <strong>1998</strong> paise instead of 1999. There is a test pinning that number.</td></tr>

<tr><td><strong><code>company_id</code> leads every primary key and index.</strong></td>
<td>Tenancy is the physical layout, not a filter the application remembers to apply — so a query that forgets it is simultaneously a tenancy bug <em>and</em> a full table scan, and gets caught in review rather than in an incident.</td></tr>

<tr><td><strong>Every write is preview → confirm.</strong></td>
<td>Nova shows a card and changes nothing until the person says yes or taps it. The permission is checked again before the change, so rewording a request does not get around a refusal.</td></tr>

<tr><td><strong>The sync is a full rebuild</strong>, not an incremental merge.</td>
<td>Incremental sync of a document store means detecting deletes, which Firestore will not tell you about after the fact — a deleted invoice would linger in the projection forever and quietly inflate every report. A rebuild is a few thousand rows in one transaction: all or nothing.</td></tr>
</table>

---

## Grading the assistant

The exam is over a thousand short talks in Hindi, Hinglish and English. It
grades what Nova would do, never its wording.

```bash
cd rag_backend && venv/bin/python -m evals.exam
```

What the model said to each line is recorded in `evals/replies.json`, so the exam
is free and needs no network. CI fails below 99 in 100, or when a line was never
recorded. After a change to the prompt, record again with `--live`. That is the one check
that costs money, so it does not start without `AI_REAL=1`.

---

## Features

Collapsed so they do not bury the engineering above. Expand for the full list.

<details>
<summary><b>Show all features</b> — inventory, purchasing, sales, manufacturing, service, finance, governance</summary>

<br>

- 🤖 **Nova, the assistant**
  - Ask in Hindi, Hinglish or English, by typing or by voice: what is left, what to buy, what was sold, who owes money.
  - Ask for a change: it shows a card and does it after a yes.
  - Read a supplier's bill or film a shelf to add goods without typing.
  - Set up the shop by talking to it.

- 📊 **Real-Time Analytics Dashboard**
  - Instantly view critical metrics: Total Products, Low Stock Alerts, Out of Stock, Pending Sales, and Purchase Orders.
  - Beautiful, dynamic charting using `fl_chart`.

- 📦 **End-to-End Inventory Control**
  - Create, manage, and categorize products with advanced SKU/Barcode tracking.
  - Set Custom Low-Stock Thresholds to proactively trigger restocking alerts.

- 🧾 **Order & Invoice Management**
  - Track complete lifecycles for **Sales Orders** and **Purchase Orders**.
  - Generate and manage professional invoices dynamically.

- 🔒 **Role-Based Access Control (RBAC)**
  - Enterprise-grade staff permissions.
  - Secure authentication flows managed by Firebase Auth.

- 🏭 **Manufacturing & Assembly**
  - Define a finished product as a bill of materials, with per-component wastage.
  - Build and unbuild in one atomic movement — components out, finished goods in, never half-done.

- 🔖 **Serial Number Tracking**
  - Track individual units below the batch, with status, location and a full movement history.
  - Warranty dates and case-insensitive lookup, for RMA and recall work.

- 🚚 **Transfer Orders with In-Transit Stock**
  - Draft → dispatched → received, with partial receipts and shortage reporting.
  - Stock in a truck sits in an explicit in-transit bucket, so totals reconcile the whole way.

- 📝 **Purchase Requisitions & Approvals**
  - Ask for stock without committing company money; approval is its own permission.
  - Approved requests convert straight into a draft purchase order.

- 🧮 **Tax (GST) Summary**
  - Output and input tax by rate for a month, quarter or financial year, with the net position.

- 🔁 **Recurring Invoices**
  - Templates on a weekly-to-yearly cadence; generating is idempotent, so nobody is billed twice.

- 💸 **Customer Price Lists**
  - Per-customer prices, blanket discounts and quantity slabs, applied in both invoicing and the POS.

- 🏷️ **Barcode & Shelf Label Printing**
  - Printable A4 label sheets with Code 128, EAN-13 or QR, in configurable grids.

- 🪦 **Dead Stock Analysis**
  - Ranks products by how long they have sat still and the capital they tie up.

- ⚓ **Landed Cost Allocation**
  - Spread freight, duty and handling across a receipt by value, quantity or evenly.
  - Applying updates cost prices and writes to Price History; reversal restores them exactly.

- 📄 **Sales Quotations**
  - Price an offer, set how long it stands, and chase it before it lapses.
  - An accepted quote converts into a sales order at the prices the customer agreed to.

- 📦 **Pick, Pack & Ship**
  - Ordered, picked and packed per line, so a short pick is caught at the bench.
  - Dispatching a shipment goes through the sales order, which is the only path that moves stock.

- 💰 **Operating Expenses**
  - Rent, wages, freight out and the rest, by head and by month.
  - Feeds the Profit & Loss report, which finally reports a net profit rather than a gross margin.

- 🧾 **Register Shifts & Cash-Up**
  - Open a till with a float, record drops and payouts, and close it on a blind count.
  - Every Fast POS sale is stamped with its shift, so the Z-report tallies what should be in the drawer.

- 🛡️ **Customer Credit Control**
  - Credit limits, payment terms and holds per customer, with live exposure from unpaid invoices.
  - Checked at the invoice screen and the till, before the credit is extended rather than after.

- 📊 **Vendor Scorecard**
  - On-time delivery, fill rate, lead time against the promise and price movement, graded A–D.
  - Built entirely from purchase orders already in the workspace.

- 🏆 **Sales Commissions**
  - Revenue or margin basis, category rates, and payment on collection rather than on issue.
  - Statements computed from the invoices, so anyone can reproduce the figure.

- 🎯 **Budgets & Variance**
  - Period budgets for revenue, purchases and each expense head, measured against actuals.
  - Pace-aware: 60% spent is fine in month eight and a problem in month two.

- 🔧 **Warranty & Service Jobs**
  - Book a unit in against its serial, diagnose it, fit parts and hand it back.
  - Parts leave stock for real, in one transaction, so a service department cannot quietly lose spares.

- 🤝 **Subcontracting (Job Work)**
  - Issue components to a vendor and hold them in an explicit *At vendor* bucket while they are away.
  - Receiving consumes them and creates finished goods costed at components plus the job charge.

---

</details>

---

## Tech stack

| Layer | Choices |
|---|---|
| **Client** | Flutter (web · Android · iOS), Provider, `fl_chart`, `mobile_scanner`, PDF generation |
| **System of record** | Cloud Firestore with security rules |
| **Assistant service** | Python 3.12, FastAPI, Google Gemini over plain HTTP: `gemini-3.5-flash-lite` reads; `gemini-3.5-flash` for a bill or shelf the first could not make sense of |
| **Reporting service** | Java 17, Spring Boot 3, Spring Security, Spring Data JPA, Flyway, PostgreSQL |
| **Retrieval** | **None, by design.** A shop's records are queried, not embedded. See [Decisions](#decisions-worth-reading) |
| **Logs** | One JSON line for each question: what kind, how long, what it cost. Never what was said |
| **Delivery** | GitHub Actions (9 jobs), Docker, Trivy, gitleaks, Dependabot, Cloud Run, Firebase Hosting |

---

## Quick start

**Prerequisites:** Flutter 3.50+, Python 3.12+, JDK 21+, and a Firebase project.
The reporting service runs on JDK 17, but Android release builds need 21 or newer:
the Android lint step calls Java 21 methods. Android Studio's bundled JDK works.

```bash
git clone https://github.com/himanshudixit2002/stock_management.git
cd stock_management
```

> [!IMPORTANT]
> The `lib/firebase_options*.dart` files are gitignored, so a fresh clone
> **cannot even be analyzed** — `main.dart` imports one and
> `config/firebase_app_options.dart` imports both. Copy the placeholders first,
> or generate the real ones with `flutterfire configure`:
> ```bash
> cp lib/firebase_options.dart.example     lib/firebase_options.dart
> cp lib/firebase_options_gpb.dart.example lib/firebase_options_gpb.dart
> ```
> An Android build also needs a `google-services.json` per flavor. The
> placeholders sit beside where the real ones go:
> ```bash
> cp android/app/google-services.json.example         android/app/google-services.json
> cp android/app/src/gpb/google-services.json.example android/app/src/gpb/google-services.json
> ```

<details>
<summary><b>Client</b> — Flutter, runs on web / Android / iOS</summary>

```bash
flutter pub get
flutter run                 # -d chrome for web
```
</details>

<details>
<summary><b>Assistant service</b> — FastAPI</summary>

```bash
cd rag_backend
python3 -m venv venv && source venv/bin/activate
pip install -r requirements.txt

cp .env.example .env        # offline: made-up shops, no database, no Google
uvicorn main:app --reload --port 8787
```

The AI answers are practice ones, so trying things out costs nothing. That is so for
`flutter run` too, also against the live server. For the real database, remove
`OFFLINE_MODE` from `.env`. For the real models, which cost money, add `AI_REAL=1` and
`GEMINI_API_KEY`, or sign in with `gcloud auth application-default login`. Point the app
at your server with `--dart-define=AI_BACKEND_URL=http://127.0.0.1:8787`.
</details>

<details>
<summary><b>Reporting service</b> — Spring Boot + PostgreSQL</summary>

```bash
cd reporting_service
export DATABASE_URL=jdbc:postgresql://localhost:5432/smartshelfkart_reporting
mvn spring-boot:run
```

Flyway owns the schema; Hibernate is set to `validate` and never `update`.
</details>

---

## Two brands, one codebase

The client ships against two independent Firebase projects. They share every
line of Dart and nothing else: separate Firestore databases, separate auth user
pools, separate hosting. A company created in one does not exist in the other.

| | `smartshelf` (default) | `gpb` |
|---|---|---|
| Firebase project | `stockmanagement-27af8` | `gpbstockinventory` |
| Android `applicationId` | `com.stockmanager.stock_management` | `com.gbp.android` |
| Launcher label | SmartShelfKart | GPB Stock |
| Web | smartshelfkart.com, app at `/app` | `gpbstockinventory.web.app`, app at `/` |
| Hosting config | `firebase.json` | `firebase.gpb.json` |
| Pipeline | `./deploy_all.sh` (web only) | `./deploy_gpb.sh` (APK + web + rules + indexes + hosting) |

`com.gbp.android` is not a typo in this table. The brand is GPB; the package
name was registered with the letters transposed, and an `applicationId` cannot
be changed after publication, so it is frozen that way. Everything else — flavor
id, project, label, file names — is `gpb`.

```bash
./deploy_gpb.sh                 # build APK + web, deploy rules + indexes + hosting
./deploy_gpb.sh --build-only    # build both, deploy nothing
./deploy_gpb.sh --aab           # also produce an App Bundle for Play
```

Or by hand:

```bash
# Android / iOS — Gradle picks the flavor, and the flavor picks google-services.json
flutter run --flavor gpb
flutter build apk --release --flavor gpb
flutter build appbundle --release --flavor gpb

# Web — `flutter build web` does not accept --flavor, so the brand is a dart-define
flutter build web --release --dart-define=FLAVOR=gpb
```

Two knobs rather than one is not an oversight: on a device the Firebase config
is baked in natively by Gradle long before Dart runs, so `--flavor` has to be
the one that decides, and web has no `--flavor` to give. `AppBrand` in
[`lib/config/flavor.dart`](lib/config/flavor.dart) reads whichever is present,
prefers `--flavor`, and throws if the two disagree rather than letting a build
authenticate against one project and read Firestore from the other.

> [!WARNING]
> Declaring a Gradle flavor dimension removes the flavorless variant, so
> **`flutter build apk` / `appbundle` / `run` now require `--flavor`**. The
> existing Play Store app is `--flavor smartshelf`.

One consequence worth knowing: because the selector imports both options
files and picks between them at runtime, dart2js cannot tree-shake the unused
one, so **every web bundle contains both projects' Firebase config**. These are
public client identifiers rather than secrets — the real access boundary is
`firestore.rules` — but it does mean you cannot tell from the bundle alone
which project it will talk to. `deploy_gpb.sh` therefore checks the APK
negatively (Gradle bakes in exactly one `google-services.json`, so the other
project's id must be absent) and the web bundle only positively, leaving the
live site as the real proof.

Adding a third brand is four things: a case in `AppBrand`, a
`lib/firebase_options_<id>.dart` (plus its `.example`), a `productFlavors` entry
with its own `src/<id>/google-services.json`, and a `firebase.<id>.json`. Brand
*strings* are not wired through `AppBrand` yet — "SmartShelfKart" is still
hardcoded across ~28 Dart and HTML files, and the Android label is the only one
that varies today.

---

## Testing

Everything below runs offline. No API key, no container runtime, no cloud project.

```bash
# Client
flutter test

# Assistant service: tests, then the exam
cd rag_backend
venv/bin/pip install pytest ruff
venv/bin/python -m pytest -q tests
venv/bin/python -m evals.exam

# Reporting service: H2 in PostgreSQL mode
cd ../reporting_service && mvn test
```

The server and the app are checked against each other with
`rag_backend/replies_for_app.json`. `tests/test_app_contract.py` fails when the
server would send something else. `test/services/nova_replies_test.dart` fails
when the app cannot read or draw it.

> [!WARNING]
> Never set `OFFLINE_MODE=1` for a whole test run. Every permission is granted
> when it is set, so permission tests prove nothing. The tests that need the
> offline shop set it themselves.

---

## Continuous integration

Nine jobs, none of which needs a secret.

| Job | Gate |
|---|---|
| Flutter | format on changed Dart files, `flutter analyze`, tests, coverage floor |
| Web build | `flutter build web --release` |
| Android build | release APK for each flavor |
| Public site | HTML/JS validation, site build, the offline helper's test, SEO, calculators, links |
| Assistant server | `ruff`, `pytest tests`, the exam at 99% or more |
| Reporting service | tests on H2 *and* on real PostgreSQL |
| Firestore rules | emulator tests via `npm ci` and a pinned Firebase CLI |
| Security | blocking `pip-audit`, `npm audit` of the rules tests (reported only), gitleaks over full history |
| Images | assistant and reporting containers build; Trivy scans both |

The dual-database run has already earned its place: PostgreSQL rejected an aging
query H2 had accepted, because a named parameter used twice expands to two
different placeholders and the planner will not match the `CASE` expressions.
H2 alone would have shipped it.

---

## Repository map

```
lib/                    Flutter client
rag_backend/            Assistant service (FastAPI)
  ├── nova.py             one turn
  ├── reader.py, asks.py  the one model call and the form
  ├── answers.py, sums.py the figures and the words around them
  ├── changes.py          the card, the yes, the change
  ├── evals/              the exam and its recorded replies
  └── tests/              server tests
reporting_service/      Spring Boot analytical read model (PostgreSQL, Flyway)
seo/                    Static marketing site, calculators, and SEO generator
docs/                   Assistant documents, runbooks, architecture reference + PDF build
firestore.rules         The primary authorization boundary
lib/config/flavor.dart  Which brand/Firebase project this build talks to
firebase.gpb.json       Hosting + Firestore config for the second project
```

---

## Documentation

| Document | What it covers |
|---|---|
| **[Architecture reference (PDF)](SmartShelfKart-Architecture.pdf)** | Data model, authorization, domain modules, buying maths, the assistant |
| **[docs/NOVA_ASSISTANT.md](docs/NOVA_ASSISTANT.md)** | How Nova understands and answers, and how to change and check it |
| **[BACKEND_ARCHITECTURE.md](BACKEND_ARCHITECTURE.md)** | The server around it: permissions, data, models, settings |
| **[docs/ASSISTANT_RUNBOOK.md](docs/ASSISTANT_RUNBOOK.md)** | What to do when the assistant stops answering |
| **[docs/SHOP_SCAN.md](docs/SHOP_SCAN.md)** | Adding products by video |
| **[docs/WORKSPACE_SETUP.md](docs/WORKSPACE_SETUP.md)** | Fitting the app to a business |
| **[docs/BACKUP_AND_DR.md](docs/BACKUP_AND_DR.md)** | Firestore backups and recovery |
| **[PLATFORM.md](PLATFORM.md)** | The exam, the log, the check of replies, the reporting service, CI |
| **[reporting_service/README.md](reporting_service/README.md)** | The projection, its schema, and its open items |

---

## License

Proprietary. Built and maintained for SmartShelfKart — all rights reserved.

<div align="center">
  <sub>Built by <a href="https://github.com/himanshudixit2002">Himanshu Dixit</a></sub>
</div>
