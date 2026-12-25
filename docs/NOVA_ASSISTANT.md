# Nova: how an answer is made

Nova answers from the shop's own records and changes nothing without a yes. This is
the path a message takes, the rules that have to stay true, and how to change and
check it. Why it is built this way, and what was measured before and after, is in
[the design](superpowers/specs/2026-12-25-ai-rebuild-design.md). The server around it
(sign-in, database, models, settings) is in
[BACKEND_ARCHITECTURE.md](../BACKEND_ARCHITECTURE.md).

## The idea

**One short question to a small model, and code for everything else.** The model turns
what was said into a form. It never answers, never adds up, and never decides.

```
"kal se kitna maggi bika aur kisse paise lene hai"
        │
        ├─ known already?  phrases.json, or read before ──────────────┐  free
        │                                                             │
        └─ reader.py: one call, with the shop's names ────────────────┤  about 0.09 cent
                                                                      ▼
                     the form (asks.py): what is wanted, of what, when
        [{do: look, about: sales, things: [Maggi], when: yesterday}, {do: look, about: owed}]
                                                                      │
              checked: is this name in the shop? was this number said?
                                                                      │
        ┌───────────────┬──────────────────┬──────────────────┬───────┴──────┐
     a figure        a change           an opinion         the app       small talk
   answers.py       changes.py          advice.py          talk.py        talk.py
   sums.py: sums    a card, then        verdict by code    handbook.json
   and words        a yes, then done    where it can be
```

The form is the whole contract between the model and the code. So the worst the model
can do is misunderstand, and that is seen: a change is a card with the product and the
number on it, and an answer says what it is about.

## Rules that must stay true

1. **No figure comes from a model.** `answers.py` and `sums.py` work out every number and
   write every sentence with one. In advice and help, where the model does write, each
   sentence is looked at first (`honest.py`): one with a number it was not given, or that
   says something was done, is left out.
2. **A yes is one word for word** (`pending.is_confirmation`), or a tap with the right
   `action_id`. The model once took "good day wala" for a yes. Its yes carries nothing out.
   "Accha" and "ok" are said to every answer, so they only count for the card that was shown
   last. "Sahi hai?" asks, and is no yes at all.
3. **Nova never says something was done unless it was**, nor that nothing was changed when
   she cannot know. A yes sent twice does it once.
4. **Not sure is a question with choices to tap**, never a guess. "Amul 5" asks which Amul.
5. **A number counts only if it was said** (`reader._checked`). So does the direction: "add"
   never becomes "take out", whatever the model made of it (`reader._way`).
6. **Bills, dues, buying prices, profit and expenses need the same permission as in the
   app** (`who.py`). Nobody is offered a button for something they may not do.
7. **What to buy, how fast it sells and how long it lasts come from one formula**, the
   same on the server (`demand.py`) and on the phone (`lib/services/demand.dart`).
   `demand_cases.json` holds both to it.
8. **Nothing that was said or photographed is written to a log.** `log.py` notes what kind
   of thing was asked, how long it took and what it cost.
9. **Medicines:** what to take and how much is a doctor's business, and Nova says so.

## Where things are

| File | What it does |
| :--- | :--- |
| `nova.py` | One turn: the yes, the answer to her question, or something new |
| `reader.py`, `asks.py` | The one call, its prompt, the form, and what code corrects in it |
| `phrases.py`, `phrases.json` | Sentences whose meaning is known; every button's sentence is one |
| `names.py`, `hearing.py`, `spoken_numbers.py` | Which product is meant, by sound and script; numbers as they are said |
| `answers.py`, `sums.py` | The figures and the words around them |
| `advice.py` | Should I, what if, why, which is better |
| `changes.py`, `actions.py`, `writes.py`, `pending.py` | What is missing, the card, the yes, and the change itself |
| `talk.py`, `handbook.json` | Hello, thanks, "how do I…", and what is not for her |
| `honest.py` | What the model's own sentences may say |
| `who.py` | Who is asking, and what they may see and do |
| `facts.py` | The shop, read once and shared by everything above |
| `persona.py`, `language.py`, `voice_text.py` | How she talks, and writes Hindi for the voice |
| `voice_words.py`, `voice_sound.py`, `voice_cloud.py` | Her voice: what is said for a sum, how it sounds, and Google. [One voice](superpowers/specs/2026-12-26-one-voice-design.md) has the rules |
| `memory.py` | The last question and the last offer of a talk |

## What the app gets

`POST /api/chat/stream` sends one JSON object per event:

| Event | Meaning |
| :--- | :--- |
| `step` | One real thing that was looked at: `{id, step, detail, kind, status}` |
| `delta` | Words of the answer |
| `reset` | Forget the words so far |
| `done` | The whole reply |

The reply: `answer`, `response_kind`, `pending_action` (the card), `clarification_options`,
`items` (rows to tap), `visual` (`bar_chart`, `metrics`, `product_card`, `comparison`),
`sections` (one for each question when several were asked), `suggestions` and `actions`
(buttons), `evidence`, `speech`, `expects_reply`, `trace`.

`rag_backend/replies_for_app.json` holds a real reply of every kind. The server's
`tests/test_app_contract.py` fails when the server would send something else;
`test/services/nova_replies_test.dart` fails when the app cannot read it, draw it, or
open the page behind a button. After a change to a reply:

```bash
cd rag_backend && venv/bin/python tools/record_replies.py
```

`POST /api/voice` says lines aloud, for every page of the app. It sends one JSON object per
piece as soon as it is made: `line`, `sound` (MP3), `ms`, `ends` (when each word is over),
`shape` (how loud), then `end`, or `quiet` with the reason why there is no more.

On screen (`lib/screens/ai/`) the question stays at the top and the answer is read from
its first line; a card scrolls to its buttons. `NovaStepFeed` spaces out steps so they can
be read and never holds an answer longer than 0.6 seconds.

## Changing things

`changes.py` asks for one missing detail at a time, refuses what cannot work, and returns
one card:

```
{tool, title, confirm_label, fields, targets, warning, args, action_id, runs}
```

- With `runs: "app"` the **app** carries it out after the yes
  (`lib/screens/ai/actions/nova_actions.dart`), signed in as the same person, through the
  same `DatabaseService` calls its own pages make. It then calls `/api/actions/done`, so
  that the next answer is worked out from the new figures.
- Stock, orders, new products, moving goods, counting and limits are done by the server
  (`writes.py`), after `auth.py` has checked the same permission the app's page needs.
- "Open day book" and settings are done in the app and work without the server.

- "Sharma paid 5000 and Gupta 2000" is two cards, one after the other. The first one says
  what comes next; for cards the app carries out, `/api/actions/done` returns the second.

To add one: an `Action` in `actions.py`, a case in `NovaActionRunner`, then
`tools/export_actions.py`. A test on each side holds them to the same list. What could be
added is in [NOVA_ACTIONS_PLAN.md](NOVA_ACTIONS_PLAN.md).

## Making her understand more

1. **Find out what kind of thing went wrong.** `python -m evals.exam --failures` shows what
   was read and what was said.
2. If the **form** was wrong, say it more clearly in `reader.SYSTEM`, or, when code can
   know better than any model, correct it in `reader._placed`. Not a rule for one sentence.
3. If the form was right and the **answer** poor, it is `answers.py`.
4. A new kind of figure: a word in `asks.ABOUT`, a line about it in `reader.SYSTEM`, a
   function in `answers.py`, a name in `chips.SHORT`.
5. Add the sentence, and two like it that you did not try, to a set in `evals/`.

After a change to the prompt every recording is out of date. Recording them again asks the
real model, about 900 calls for 100 rupees: with the owner's yes,
`AI_REAL=1 python -m evals.exam --live`. Nothing else here costs anything. After a
change to a page, a guide or a setting of the app, write her handbook again:

```bash
UPDATE_HANDBOOK=1 flutter test test/nova_handbook_test.dart
```

## Checking

```bash
cd rag_backend && venv/bin/python -m pytest -q tests
```

```bash
cd rag_backend && venv/bin/python -m evals.exam
```

The exam holds over a thousand short talks in Hindi, Hinglish and English, graded on what
Nova would do, never on her wording. It is free: what the model said to each line is kept
in `evals/replies.json`. `evals/medical.json` was written by somebody who had never seen
the code; keep it that way, and write a new one like it before trusting a large change.

To try it in the app without touching live data: `npx firebase emulators:start`, seed with
`scripts/ui_harness/seed.mjs`, start the server on port 8787 with `FIRESTORE_EMULATOR_HOST`
and `FIREBASE_AUTH_EMULATOR_HOST` set, and build the app with
`--dart-define=USE_FIREBASE_EMULATORS=true
--dart-define=AI_BACKEND_URL=http://127.0.0.1:8787`.

## Known limits

- Nova shows only for people allowed to view reports (`home_screen.dart`).
- Without Google she still answers known sentences and plain product names, and says that
  she cannot answer the rest right now.
- Sales are read for 400 days back, stock moves for 120.
- She reads one shop at a time and knows nothing about other shops, the market or the news.
