# The assistant's server (`rag_backend/`)

A small FastAPI service on Cloud Run in Mumbai. It answers the questions people ask
Nova, reads photos of bills and shelves, and listens in the setup talk. It also does what
super admin asks for and an app may not do by itself, such as making an account for
somebody. The rest of the app talks to Firestore by itself and keeps working when this
server does not.

How Nova understands and answers is in [docs/NOVA_ASSISTANT.md](docs/NOVA_ASSISTANT.md).
This page is about what is around that.

The folder is still called `rag_backend` because the scripts, the build and the Cloud Run
service know it by that name. There is no retrieval in it. A shop's records are rows, and
looking up a row beats finding one that looks alike.

## Who may do what

This service uses the Firebase **Admin SDK**, which does not look at `firestore.rules`.
Whatever the rules withhold has to be withheld again here (`auth.py`), or Nova becomes a
way around every permission in the app.

1. **Is this person in this shop?** The sign-in token is verified and looked up in
   `companies/{cid}/members/{uid}`, the record the rules use. The `x-company-id` header by
   itself proves nothing.
2. **May they do this?** `require_permission(...)` works out what they were granted exactly
   as `hasPermission()` does in the rules. It is asked again when a card is carried out,
   because a permission can be taken away while the card is open.
3. **What may they see?** `who.py` holds that for the length of a request. Buying prices
   and profit are taken out of the shop before anything is answered (`facts.for_asker`):
   what is not there cannot slip out, whichever way it is asked for.

| To see or do | Permission, as in the app |
| :--- | :--- |
| Bills, sales, who owes what | View Invoices |
| Profit | View Reports |
| Buying prices | View Reports or Edit Products |
| Expenses | View Expenses or Manage Expenses |
| Goods in, goods out, a corrected count | Stock In, Stock Out, Correct stock |

When the records about members and permissions cannot be read, nobody gets in and nobody
is thrown out: the app hears "try again" (503), and not that this person was let go.
Membership is kept for 5 minutes, permissions for 30 seconds: a stale permission would go
on granting what was just taken away.

A talk belongs to whoever is signed in: its key is made from the uid, so nobody can name
somebody else's.

Somebody the platform blocked gets 403 `blocked` within a minute, whatever pass they hold.
Whoever runs the platform and works inside a shop has every permission there for as long as
their door is open, as in the rules.

## The control room (`platform_*.py`)

Super admin in the app writes plans, states, switches and messages itself, under
`firestore.rules`. What needs a sign-in account, or touches many records at once, it asks
this server for, under `/api/platform/`.

| File | |
| :--- | :--- |
| `platform_admin.py` | who runs the platform, and the log of what they do |
| `platform_people.py` | make an account, edit, block, sign out, new password, put into a company, change the job, make the owner, delete |
| `platform_companies.py` | open one for somebody, rename, shop code, repair, delete forever |
| `platform_checks.py` | what does not fit together, and the button that repairs it |
| `platform_api.py` | the doors: what each takes and gives back |
| `accounts.py` | the sign-in accounts of Firebase, in few words |

- **Who may.** Looking needs a record in `superAdmins/{uid}`, changing needs the level
  `full` in it. No app can write that record.
- **The owner can never be locked out.** Whom `PLATFORM_OWNERS` names, by email or by the
  uid of their account, may claim full rights by themselves (`/claim`). By email only once
  Firebase has seen that the mailbox is theirs. It works on an empty database too, and nobody
  else can block or delete them or take their rights away. Without that setting nobody can
  claim anything.
- **An email proves nothing.** Anybody can sign up with any. So somebody new who is to run the
  platform has to have proved the mailbox, and an account that is in no shop and was never
  proved gets another password before it is given one: whoever opens the link comes in.
- **Who is in a shop says its member document.** What somebody wrote on their own record, or a
  shop about somebody else, is never the reason that an account is deleted or gets a job.
- **The log and the change are one step.** Where both lie in the database they are one
  transaction, and two who change the same thing at once come one after the other. An account
  lies elsewhere: then the log first says `begun`, and afterwards `done` or `failed`. A line
  that stays at `begun` is a server that went down half-way, and asking again finishes it.
- **What takes long goes in rounds** of up to 25 seconds: deleting a company, and the repairs
  of the Health page. The answer says what is left, and the app asks again. The company itself
  goes last, so that one that was cut short is still in the list.
- **An owner who deletes their account** takes the shop along (`/leave`): the one door here
  that is not for super admins. The rules let an app delete only a part of a shop. It is for
  their own shop, while nobody else is in it, and within a quarter of an hour of giving
  their password.
- An error is `{"detail": {"error": code, "message": words}}`, and the app shows the words
  as they are. A fault nobody foresaw says "not possible right now" and goes into the log
  of the server.

## Reading the shop (`facts.py`)

One snapshot for each shop, shared by everything that answers.

| What | How far back | Read again |
| :--- | :--- | :--- |
| Products, customers, suppliers, batches, orders, unpaid bills | all | when the snapshot is 45 seconds old, or something was changed here |
| Stock moves and bills of the last 3 days | 3 days | the same |
| Older moves and bills | 120 and 400 days | every 30 minutes, and whatever changed in between |
| Expenses | 400 days | only when somebody asks for them |

In a test shop with 800 bills and 1,500 stock changes the first question reads 2,485
documents and the ones after it 243.

`sums.py` follows the app's Reports page: drafts and cancelled bills are not sales, returns
are taken off, tax is not income, goods that left without a bill are counted apart. For
what to buy, the server uses the newest 2,000 stock changes, because that is what a phone
holds; with more, the two would disagree in a busy shop.

## Changing the shop (`writes.py`, `bills.py`)

- **All or nothing.** Every change is one transaction, and so is a whole supplier's bill
  with its new products and its history. Half a bill would be worse than none: nobody can
  tell which half.
- **The answer of the database can get lost after it has written.** So after an error the
  server looks whether it is there. It then says "done", "nothing was changed", or, when
  it cannot look, "I can't tell, please check first". It never guesses.
- **A question that arrives twice is worked on once.** The app sends the same `request_id`
  with every try, and the second gets the reply to the first (`chat_api._once`). Without
  that, a "haan" that had arrived would be a yes to the next card.
- Goods always stand in some place, because the app adds up the places to get the total.

## Asking a model (`model.py`)

The only door to Google. It is a plain web call; there is no framework.

| | Model | Used for |
| :--- | :--- | :--- |
| `AGENT_MODEL` | `gemini-3.5-flash-lite` | what somebody means, advice in words, bills, shelves, setup |
| `HEAVY_MODEL` | `gemini-3.5-flash` | a bill or shelf the quick one could not make sense of |

When Google says "too many" or does not answer, the next model in `MODEL_FALLBACKS` is
tried. After three failures in a row nobody is asked for a minute, so that nobody waits
for nothing. All models have to be served in `GCP_LOCATION`; `/health` says whether one
answers.

## Testing for nothing (`practice.py`)

**No test asks Google's paid models by itself.** Practice answers stand in for every feature:
lines to Nova that the real model once read (`evals/replies.json`), a made-up bill that is
read twice and matched, a shelf with prices that were "said", the setup talk. They go through
the same checks as real ones, and say "Practice" where a person reads them.

| Who asks | Answered by |
| :--- | :--- |
| the tests, the exam | made-up or recorded answers |
| a server started on your own machine, key or no key | practice |
| an app in debug (`flutter run`) or built for the emulators, asking the live server | practice; it sends `x-device-id: practice` |
| a release of the app | Google |

- To ask Google on purpose: `AI_REAL=1` for a server or a check run by hand, and
  `--dart-define=REAL_AI=true` for an app in debug. **It costs money: ask the owner first.**
- `/health` of a server run by hand says `"provider": "practice"`.
- Practice answers are never learnt, never counted against a shop's photos, and never
  kept for a customer's app. Anybody may call their device `practice`; made-up answers
  are all they get.
- A server hosted somewhere else than Cloud Run or Fly needs `AI_REAL=1`.

## What a device may cost (`spending.py`)

**One device may use 100 rupees of Google in a calendar month**, by the Indian clock. The
price of every call is worked out from the tokens Google says it used, and added up in
`ai_spending/{month}_device_{…}`. When the 100 are gone, Nova still answers what needs no
model, and bills and shelves say when it starts again.

- **Which device it is**, the app says (`x-device-id`, `lib/services/device_id.dart`). On
  Android that is the phone's own name for this app, and it survives removing the app.
  A browser's is made up, and is new after its data was cleared.
- **So one person may use 300 over all their devices.** Otherwise a new name for every
  question would be a new 100 rupees. Apps from before send no name: they get 100 for
  each person.
- **No limit on a developer's machine.** It is on where Cloud Run or Fly hosts the server.
  With `AI_RUPEES_PER_DEVICE=1` it can be tried out there, on practice answers.
- Platform admins (`superAdmins/{uid}`) have no limit, to try the live server with the real
  model.
- **Super admin can change it without a new server** (`platformConfig/ai`): other limits, one
  for a whole company, and a switch that stops every model at once. One company can have a
  limit of its own (`plan.aiRupees`), and a feature of its plan can be closed: then no model
  is asked for it. Below nought is no limit, nought is no AI. A change is known here within
  a minute. What was counted for a company is `{month}_company_{…}`.
- The call that crosses the line is still finished, so it can end a few rupees above.
- A call that was given up on is counted by estimate, because Google is paid for it too.
- A PDF of more than about 35 pages is refused. One of a thousand would cost over 100
  rupees in one go. Google counts the pages for nothing.
- Nova's voice is not in it: it stops by itself inside what Google gives away
  ([one voice](docs/superpowers/specs/2026-12-26-one-voice-design.md)).
- When Google changes its prices, change `_PRICES`. A model that is not in the list is
  counted as the dearest.
- **The server goes live before the web app.** A browser may not send `x-device-id` to a
  server that does not list it, and then nothing of Nova works. For the same reason the
  server cannot go back alone to a version from before this.

## Photos

- **A supplier's bill** (`bill_reader`, `bill_sums`, `bill_units`, `bill_match`, `bills`): the
  model copies what is printed. Then the bill checks itself: quantity times rate is the
  line, the lines are the total. Only where that fails does the stronger model look again,
  told what does not fit. A row that still does not add up is marked for the owner. What a
  supplier calls a product is remembered once the owner has matched it.
- **A shelf** (`shop_scan.py`): see [docs/SHOP_SCAN.md](docs/SHOP_SCAN.md).

Photos are held in memory for the length of the request. They are not stored or logged.

## Settings

| Name | Default | |
| :--- | :--- | :--- |
| `GCP_PROJECT`, `GCP_LOCATION` | the live project, `asia-south1` | where the models and the database are |
| `AGENT_MODEL`, `HEAVY_MODEL`, `MODEL_FALLBACKS` | see above | |
| `GEMINI_API_KEY` | none | goes through the Gemini API instead of signing in to Vertex |
| `NOVA_CLOUD_VOICE` | off | who speaks: `Sulafat`. Without it the app is silent, there is no other voice |
| `NOVA_VOICE_PACE` | 0.9 | how fast. After a change put `voice_cloud.TAKE` up by one |
| `NOVA_VOICE_MONTHLY_CHARS`, `NOVA_VOICE_PERSON_CHARS` | 900000, 30000 | where she stops: for everybody in a month, for one person in a day |
| `FACTS_TTL_SECONDS`, `FACTS_PAST_SECONDS` | 45, 1800 | how long a snapshot, and its older part, is kept |
| `READER_TIMEOUT_SECONDS` | 6 | how long a sentence may take to read |
| `AI_RUPEES_PER_DEVICE` | 100 when hosted, else 0 | what one device may cost in a month; 0 is no limit |
| `AI_RUPEES_PER_PERSON` | three times that | the same for one person over all their devices; 0 is no limit |
| `RUPEES_PER_DOLLAR` | 110 | about 93, and 18% GST |
| `SHOP_SCAN_MONTHLY_PHOTOS` | 300 | photos of shelves for each shop and month |
| `PLATFORM_OWNERS` | none | whoever may always become super admin: emails or uids, with commas between |
| `AI_REAL` | off | `1` lets a server run by hand ask Google, which costs money |
| `OFFLINE_MODE` | off | made-up shops, no database, no Google. **Every permission is granted then: never set it for a whole test run** |

## The log

One line of JSON for each thing that was asked, in Cloud Logging. It says what kind of
thing, by whom it was answered (code or model), how long it took, how many tokens and what
that cost. A shop is a short code there, and what was said is not in it.

```bash
gcloud logging read 'resource.labels.service_name="rag-backend" AND jsonPayload.event="turn"' \
  --limit 50 --format='value(timestamp,jsonPayload.did,jsonPayload.by,jsonPayload.ms,jsonPayload.usd)'
```

`event="old_app"` shows who still uses an app from before 1.0.42. When nobody does, delete
`old_apps.py`.

## Running it

```bash
cd rag_backend
python3 -m venv venv && venv/bin/pip install -r requirements.txt pytest ruff
OFFLINE_MODE=1 venv/bin/uvicorn main:app --port 8787
```

Checking it, and what to do after a change, is in
[docs/NOVA_ASSISTANT.md](docs/NOVA_ASSISTANT.md#checking). `./deploy_backend.sh` runs the
tests and the exam before it deploys. The other way to host it is in
[rag_backend/DEPLOY_INDIA.md](rag_backend/DEPLOY_INDIA.md).
