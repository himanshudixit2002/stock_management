# One reader, one set of sums

25 December 2026. Built the same day; how it works now is in `docs/NOVA_ASSISTANT.md`
and `BACKEND_ARCHITECTURE.md`. This page is why, and what was measured.

## Why

The owner asked to go through everything the app does with AI and with
algorithms (RAG, CAG and the rest), look at what the market does, and rebuild it
around what the shops really need. Deleting was allowed; keeping something only
because it exists was not.

The shops: small and mid-size, in India. One owner, a few helpers, 50 to 2,000
products, Hindi, Hinglish and simple English, a cheap phone, a weak signal. They
want to know what is left, what to buy, what was sold and who owes them, and to
get a supplier's bill or a shelf into the app without typing.

## What was found

Measured on 25 December 2026, before anything was changed.

| Found | What it did |
|---|---|
| Understanding a sentence was about ten files of phrase rules, with an embedding search and a model behind them | On an exam written by somebody who had never seen the code, 72% right. Its own tests said 93% and more |
| "Who owes me money" counted late bills only | 4,943 instead of 7,327 |
| When the rules gave up, a model wrote freely | A month's profit was made up. Twice it said it had done something it had not |
| The tips on Home sent the whole product list to the server on every open, which then read the whole shop from the database, to send back sums the phone could do | Nearly all of those calls were refused, and the server was woken each time, 9 to 12 seconds |
| Three formulas for "how fast does it sell", one of them "mirroring" a file deleted the day before | Nova and the app's own pages could say different things |
| "Buy again" waited until ten were left, whatever the product | In a simulated year, 33 of every 100 sales lost on fast movers and slow suppliers |
| The "swarm" that "created orders by itself" | Wrote a line into a file on the server that nobody reads and that is gone at the next start |
| A bill that says "2 boxes" | Added 2 pieces, at the price of a box |

## What others found

- **RAG** finds passages in documents. A shop's records are rows: looking up a
  row beats finding one that looks alike. Not used for figures.
- **CAG** ([Chan et al.](https://arxiv.org/abs/2412.15605)) gives the model
  everything at once and keeps it ready. It wins while everything fits. A small
  shop's *names* fit, its bills do not. Used for names, up to 300 products; a
  larger shop sends the names nearest to what was said.
- **KAG** ([Liang et al.](https://arxiv.org/abs/2409.13731)) is for pulling
  structure out of documents with many calls to a large model. A shop's records
  already have their structure.
- **A model that picks from defined figures** beats one that writes its own query:
  17 to 23 points in [one benchmark](https://arxiv.org/abs/2604.25149), and
  [dbt's](https://docs.getdbt.com/blog/semantic-layer-vs-text-to-sql-2026) points
  the same way. This is the design here.
- **Buying again.** Published comparisons of Croston, SBA, TSB and plain averages
  ([one of them](https://orca.cardiff.ac.uk/id/eprint/73482/)) disagree with each other
  and mostly measure forecast error, not empty shelves. So it was simulated (below).
- **Reading bills.** General models now read invoices as well as the special services
  ([a comparison](https://arxiv.org/abs/2509.04469)) and also know what a "ctn" is. What
  they do not know is when they are wrong. A bill does: its sums have to fit.

## The design

```
what was said ──▶ known sentence? ──▶ the form, for nothing
       │                 no
       ▼
  one short call to a small model, with the shop's names ──▶ the form
       ▼
  checked: every name is in the shop, every number was said
       ▼
  a question: sums, by code ──▶ words, by code
  a change:   a card ──▶ yes ──▶ done
  advice:     the sums it needs, by code ──▶ a model writes, figures checked
```

1. **One reader** (`reader.py`). One call turns a line into a typed form
   (`asks.py`): what is wanted, about which things, which days, how ranked. It
   never answers and never adds up. The talk so far and the card on the screen go
   along, so "no, thirty" and "and its price?" need no rules of their own.
2. **Known sentences cost nothing** (`phrases.json`). The buttons in the app and the
   commonest questions are kept with their form. What was read once is remembered
   with the names taken out, for every shop.
3. **One set of sums** (`sums.py`). Sales by any days, product, customer, category
   or supplier; dues, late or not; what the shop owes; stock, worth, expiry. It
   follows the rules of the app's Reports page.
4. **Changes** go through a card, as before: read, shown, confirmed, then done by
   the app itself wherever the app can.
5. **One formula for buying** (`demand.py`, `demand.dart`), held together by
   `demand_cases.json`.
6. **The phone does what the phone can.** The tips on Home are worked out there, so
   they are instant, free and work without internet.
7. **Photos.** Pictures are made small and picked on the phone. A bill is checked by
   its own arithmetic: quantity times rate is the line, the lines are the total. Only
   where that fails does the stronger model look again. What a supplier calls a product
   is remembered once the owner has matched it.
8. **Finding a product** on the phone understands Hindi script, sounds and slips.

### Other ways, and why not

- **Keep the rules and add more.** They already pass their own tests. New people use
  new words; the exam shows what that costs.
- **Let the model answer with tools in a loop.** Fewer lines, two to four calls, and
  figures written by a model. The made-up profit came from exactly this.
- **Everything on the phone.** No model there reads Hinglish well enough yet, and the
  sums would have to be written a second time. The tips do move, because the phone
  has everything they need.

### Rules that must stay true

- No figure is written by a model unless it was found in the sums it was given.
- Nothing changes without a yes on a card, and Nova never says that something was done
  unless it was.
- Not sure is a question, with choices to tap. Never a guess.
- Bills, dues, buying prices and profit need the same permission as in the app.
- A change is made completely or not at all. When nobody can tell, she says so.
- When Google does not answer, known sentences still work, and Nova says plainly that
  she cannot answer the rest right now.
- Old versions of the app keep working: `old_apps.py` holds what only they ask for.

## What came out

| | Before | After |
|---|---|---|
| Independent exam, a medical shop, 108 talks nobody had tuned to | 70 right (65%) | 101 right (94%) |
| How long an answer takes there: half of them, nine in ten | 0.37 s, 2.1 s | 0.50 s, 0.72 s |
| Bills: 23 made-up bills, 223 rows, clear photos. Rows wrong and not marked as unsure | 74 | 0 |
| The same bills: quantity right, price right | 197, 154 | 223, 208 |
| What reading a clear bill costs, and takes | 0.28 cent, 3.3 s | 0.44 cent, 4.5 s |
| Finding a product on the phone, 225 ways of writing one | 160 found, 90 to 142 ms | 224 found, 2 to 4 ms |
| Records read for a question, in a test shop with 800 bills and 1,500 stock changes | 2,143 every time | 2,485 the first time, then 243 |
| The server: start, memory, packages, lines of code | 3.4 to 6.6 s, 129 MB, 90, 29,200 | 0.3 s, 92 MB, 43, 15,800 |

- A question that needs the model costs about 0.09 cent. A known sentence costs nothing.
- The half that answer slower are the ones rules used to answer without asking anybody.
- The exam was opened once. Afterwards its misses were looked at and most were mended, so
  it cannot be used a second time: write a new one before the next large change.
- One reviewer read the finished code and found 20 faults. A tester wrote 1,600 tests from
  what the shop should see, not from the code, and about 100 of them failed at first. All
  of it is mended. The worst: half a bill in stock after a lost connection, an old card
  carried out by an "ok" that was about something else, and helpers seeing buying prices.
- Shops, bills and exam are made up. Real photos, a real phone and a week in real shops
  are still to come.

## Buying again: the simulation

A year for 400 made-up products (fast, slow, new, dying, festivals, suppliers a few
days late), seen for the first time by the finished formula:

| Rule | Sales lost | Money on the shelf |
|---|---|---|
| "Buy again" page: wait until 10 are left | 33% | 0.55 million |
| Nova: 90 days by 90, plus a margin | 5.1% | 1.45 million |
| New, supplier's days known | 1.6% | 1.63 million |
| New, supplier's days not known | 1.3% | 1.93 million |

With less to go by it is hardly worse: a month of history loses 1.7 of 100 sales, four
months 1.5. So the server plans by the same newest 2,000 stock changes that a phone holds,
and the two say the same in a busy shop as well.

It is a simulation: it shows which rule is better, not what one real shop will save.
