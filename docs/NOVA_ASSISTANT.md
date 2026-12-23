# Nova: how an answer is made

Nova answers from the shop's own records. This describes the path a message takes,
why it is built this way, and how to run and check it.

## The problem it solves

The answer bank (`deterministic.py`) matches phrases. "Low stock in Dairy" contains
"low stock", so it returned every low item in the shop and dropped "in Dairy". The
result looked right, which made it worse than no answer. Of 28 ordinary shop
questions tried against it, one got the right figure, mixed in with rows nobody had
asked for: "total value of Beverages" gave the value of the whole shop, and a two-part
question got one answer.

## The path of a message

```
message
  │
  ├─ hearing.py          spelling, accent, Hindi script, spoken numbers, product names
  ├─ comprehend.py       what it means, whatever words were used (see below)
  ├─ planner.py          split into questions; turn each into a logical form
  │                      every word is accounted for, or the plan says what it missed
  ├─ knowledge_graph.py  product ─ category, supplier, shelf, batch, invoice ─ customer
  ├─ reasoner.py         run the form: follow links, filter, group, total, rank, compare
  │                      each operation is recorded as a step
  ├─ judge               is every part answered? if not: the model, once, or say so
  │
  └─ stream              step · step · step · text · done
```

`nodes._answer` tries the cheapest certain source first:

1. **The graph**, when the question has a scope, a condition, a join or several parts.
2. **The answer bank**, for the everyday reports it already does well.
3. **The graph again**, for plain questions the bank has no phrase for.
4. **The model**, with the same solver as a tool (`query_inventory`), so its figures
   come from code. A draft that skips something asked about, or states a figure found
   nowhere in its data, is sent back once. What still can't be matched is flagged.

Requests to *do* something keep their own path: preview, confirm, write. See
[Doing things](#doing-things).

## Understanding other words

Everything after this point knows a fixed set of words. "Which product is flying off
the shelf" has none of them, though it only means "best sellers". On 129 questions
written after the code was finished, the version before this answered 64 and this one
120; in 6 of the 9 it missed it offered the right choice.

`comprehend.py` runs before anything is routed, cheapest first:

1. **What this shop taught her.** A choice made at "did you mean" is kept in
   `companies/{id}/ai_usage/meanings`, with names and numbers taken out.
2. **Rules** (`understanding._RULES`) for small words that turn a meaning round: who pays
   whom, "what if", "should I", "sell X at 15" against "sell 15 X".
3. **Nearness in meaning.** Names and numbers are lifted out ("{p} kitne din chalega"),
   and the rest is compared with about 900 examples of 54 meanings in `meanings.txt`,
   by Google's `gemini-embedding-001` and by the ideas in `concepts.py` together.
4. **The model**, only when two meanings are too close. It may pick from the list, no more.
5. **"Did you mean one of these?"**, up to three choices, also said aloud.

A sure reading is swapped for the plain sentence ("best sellers"), so the figures still
come from the same tested code. An answer that was already right is left alone, and with
no network it works from `concepts.py` (68% of those 129).

One call to Google per new sentence, given 1.5 seconds at most. After three failures
it is left alone for a minute. `MEANINGS=off` turns the whole step off, `EMBEDDINGS=off`
only the call. `/health` shows `model_answering` and `understands_by_meaning`.

Design follows the usual order for these systems (rules, then embeddings, then a model,
then asking): [uncertainty-driven routing](https://arxiv.org/abs/2507.01541),
[Google on embeddings](https://docs.cloud.google.com/gemini/platform/models/embeddings/get-text-embeddings).

## Finding a product by its name

`naming.py` decides whether some words are enough to mean a product, and everything that
looks for one asks it. It was written after trying Nova on a live bookshop of 700 titles,
where "the", "one" and "rich" are all in some title, and 44 of 70 books were found by
their short name. All 70 are now.

- One word that is not everyday speech (`everyday_words.txt`) is a name: "maggi".
- Everyday words are a name when they are all of it, or its start, and stand where a name
  belongs: "how many **the power** do i have", but not "how **rich** is my stock".
- A long name said exactly as written wins over everything that begins like it.
- When several products fit, what is kept is the longest name they share ("elegant board
  game"), never one word of it.
- Before a sentence is read for its meaning, names made of ordinary words are swapped for
  a marker (`naming.hold`), so "price of The Best of Me" is not about best sellers and
  "The Splendid and the Vile" is not two questions. The marker is never shown.

`evals/shops.py` has six made-up shops (books, gifts, medicines, clothes, hardware,
mobiles) with these shapes. Add a shop there when a new kind of catalogue gives trouble.
Never copy a customer's list into it.

## Sales by day

`sales_days.py` answers "aaj kitni bikri hui" from the sales bills already loaded: a day,
a week, a month, the last N days, the best weekday, one product, and profit where the cost
was kept with the bill. Drafts and cancelled bills are left out and returns taken off, as
in the app's reports. It needs `canViewInvoices`.

## Why this shape

**KAG, sized for a shop.** Knowledge-augmented generation
([paper](https://arxiv.org/html/2409.13731v2), [OpenSPG/KAG](https://github.com/OpenSPG/KAG))
splits a question into logical-form sub-queries, runs each with symbolic operators over
a graph, judges whether the question is resolved, and only then writes. The full stack
(graph database, model-built graph, embeddings) exists to pull structure out of
documents. Shop data already *is* structured, so the graph is built in memory from the
live snapshot in about 8 ms for 2,000 products, and thrown away when stock changes.

**Numbers from code, not from the model.** Benchmarks that let a model pick a governed
query instead of writing raw SQL report clearly higher accuracy
([dbt Labs](https://docs.getdbt.com/blog/semantic-layer-vs-text-to-sql-2026), a vendor;
[an academic study](https://arxiv.org/pdf/2604.25149) of a related design points the
same way).

**Thinking that is the working.** Assistants show a reasoning trace that folds away once
the answer starts. [Nielsen Norman](https://www.nngroup.com/articles/explainable-ai/)
warns such traces can look careful without being accurate, and
[a 2026 study](https://arxiv.org/html/2601.16720v1) found people let down when the
thinking promised more than the answer gave. So Nova's steps are the operations
themselves, each with the count that came out of it. None is written for show.

## What the client gets

`POST /api/chat/stream` sends server-sent events:

| Event | Meaning |
| :--- | :--- |
| `step` | One real operation: `{id, step, detail, kind, status, ms}`. Work that takes time arrives `active`, then `done` under the same id. |
| `status` | A plain line, for clients older than `step`. |
| `delta` | Answer text. |
| `reset` | Discard the text so far: it was a note before a tool call, or a draft that failed its check. |
| `done` | The whole answer, plus `trace`, `visual`, `sections`, `evidence`, `actions`. |

- `sections` has one entry per question when a message held several.
- `evidence` is what the answer rests on: `{as_of, records: [{kind, count}]}`.
- `visual.replaces_table` means the card shows everything the table does.
- `items[].target` on a bar chart is the level each bar is measured against.

On screen (`lib/screens/ai/`):

- Steps appear above the answer. `NovaStepFeed` spaces out steps that arrive together so
  they can be read, and never holds an answer longer than `maxHold` (0.6 s). With reduced
  motion on, it holds nothing.
- The question stays at the top and its answer is read from the first line. A preview
  scrolls to its buttons instead.
- A fact is shown once: low items as cards with Restock, or a table, or a chart.

## Doing things

The plan, and what each wave covers, is in [NOVA_ACTIONS_PLAN.md](NOVA_ACTIONS_PLAN.md).

`actions.py` reads the request, asks for one missing detail at a time, refuses what
can't work, and returns one card in `pending_action`:

```
{tool, runs: "app", title, confirm_label, fields, targets, warning, args}
```

On Confirm the **app** carries it out (`lib/screens/ai/actions/nova_actions.dart`)
through `DatabaseService`, signed in as the same person, so the app's own business rules
and Firestore's rules decide. Then it calls `POST /api/actions/done`, which clears the
card and the cached facts so the next answer includes the change.

- The seven stock and ordering actions still run in the backend, behind the same card.
- The app sends `client_actions: true`. Without it, Nova never offers a card that the
  client could not carry out.
- "Open day book" is answered in the app (`nova_open.dart`) and works offline.
- `actions` in the response holds up to three next-step buttons for the answer.
- `actions.json` lists every app-side action and its permission. Regenerate it with
  `tools/export_actions.py`; a backend test and a Flutter test both check against it.

To add one: an `Action` in `actions.py`, a case in `NovaActionRunner`, then regenerate
`actions.json`.

## Adding to it

- **A new condition** ("on offer"): a pattern in `planner._STATUSES`, a filter in
  `Solver.with_status`, its wording in the `_STATUS_*` tables.
- **A new figure**: a pattern in `planner._MEASURES` and a `Measure` in `reasoner.MEASURES`.
  Return `None` for unknown. It is never treated as zero.
- **A new link**: an edge in `KnowledgeGraph._build`.
- Then a case in `evals/golden/reasoning.yaml` with the figure worked out by hand.

- **Another way of saying something**: a line under its meaning in `meanings.txt`, then
  `venv/bin/python tools/build_meanings.py` (needs a `gcloud` sign-in). A test fails until
  that is run. Add the question to `PRACTICE` in `evals/meaning.py` and run
  `venv/bin/python tools/record_evals.py`. Never copy a line from `LOCKED` or `STRANGERS`
  into `meanings.txt`: they are there to find out how she does with words nobody planned.
- **A new meaning**: a new `[id] ask: plain sentence` there, and how it is shown in
  `understanding._SHOWN`.

If a neutral word blocks an answer, add it to `planner._NEUTRAL`. If a word should have
been a name, do not.

## Running and checking

```bash
cd rag_backend && venv/bin/python run_tests.py
```

```bash
cd rag_backend && venv/bin/python run_evals.py --min-pass-rate 100
```

To try it in the app without touching live data, start `firebase-emulators` and
`nova-backend` from `.claude/launch.json`, seed with `scripts/ui_harness/seed.mjs`, and
build with `--dart-define=USE_FIREBASE_EMULATORS=true
--dart-define=AI_BACKEND_URL=http://127.0.0.1:8787`.

## Known limits

- Nova shows only for people allowed to view reports (`home_screen.dart`), so counter
  staff without that permission can't use its actions.
- Hindi script is turned into Latin letters by `hearing.py` before the planner reads it.
- With no working model (see `/health`), anything outside the 54 meanings and the planner
  gets "did you mean" or an honest "I don't know".
- Orders and their status are not in the snapshot, so "pending purchase orders" goes to
  the model.
- "Who bought X" sees the invoices loaded into the snapshot (up to `FACTS_MAX_INVOICES`).
