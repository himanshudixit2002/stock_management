# Fitting the app to a business

A new owner says what their business does; the app sets itself up around that
and shows only what they need. Everything else stays one tap away.

## The one idea: needs

`lib/config/business_needs.dart` lists what a business can do, in an owner's
words ("Sell on credit", "Track expiry dates"). Each need owns a set of
features. Every switchable feature belongs to exactly one need, or to the
basics that are always on; `test/config/business_needs_test.dart` fails if a
new feature is added without a home.

Needs are not stored. Saving them writes the existing
`settings.hiddenFeatures`, `vendorsEnabled`, `barcodeEnabled` and
`billing.billingEnabled` / `enableTax`, and `WorkspaceNeeds` reads them back.
So there is still only one thing that decides what is visible.

## Setup (`lib/screens/onboarding/`)

1. **Describe.** Type, speak, or tap a kind of business. A company with records
   can also choose "go by what I already use".
2. **Check.** At most three yes/no questions, then what the app will do,
   business details, products they named, and starter lists.
3. **Build.** `WorkspaceSetupApplier` saves in steps that are safe to repeat.

Nothing is written before the owner approves. It opens by itself for a new,
empty workspace; others reach it from the card on Home, All features, or
Settings.

### Who works it out

| Source | When |
| --- | --- |
| `POST /api/setup/plan` (`rag_backend/workspace_setup.py`) | Normally |
| `business_description_reader.dart`, on the device | The assistant is slow, down or unreachable |
| `shop_type_presets.dart` | The owner taps a kind of business |
| `workspace_usage_probe.dart` | An existing company goes by its records |

The assistant only picks from the ids in `rag_backend/setup_vocab.json`, which
tests keep equal to the app's. It cannot invent a feature. Details it returns
(phone, GSTIN, prices, names) are dropped unless the owner said them.

### In a workspace already in use

- A need with records behind it is never switched off by setup.
- Its own categories, units and locations are left alone.
- A need that records cannot settle (such as GST) keeps its current state.

## The talk after it (`lib/screens/setup/`)

Describing the business settles what the app shows. Everything else that can be
set is asked afterwards, one question at a time, with a moving picture of what
it is about. It can be left at any point and picked up again, from any phone.

| Screen | Route | What it is |
| --- | --- | --- |
| `SetupHomeScreen` | `/setup` | What is done, what is next, and all nine parts |
| `SetupChatScreen` | `/setup/talk` | The talk, for one part, one setting, or anything |
| `EverythingScreen` | `/setup/everything` | Every need with its picture and a switch |

### One list of settings

`lib/config/shop_options.dart` holds everything a shop can choose. Each entry has
its question, why it matters, how to read and save it, and what people call it.
`shop_options_test.dart` fails when a bill setting, a need, an alert or a Home
section has no entry.

`SetupGuide` decides what to ask: only what fits this shop, and only what has no
answer yet. What this kind of shop seldom does is shown as pictures at the end of
the part instead of being asked. Answered ids are kept in
`settings.setupGuide.answered`; a value that is filled in counts by itself.

"I have none" is an answer too (`ShopOption.none`), or setup would never come to
its end. For the GST number it leads to an offer to turn GST off
(`noneTurnsOff`).

The next number of a bill can only go up: the database refuses to give one out
twice. So it is asked for once more on a card (`canGoBack: false`), and undo says
that it stays. Bills, delivery slips, proformas, purchase bills and goods sent
back are all numbered from `billingSequences/default`, and saving a next number
writes it there as well as in the settings.

### Who understands

`SetupTalk` reads the plain cases on the phone, in English and Hinglish: "GST 18
kar do", "turn on expiry and barcode", "what is a challan?". What it is not sure
of goes to `POST /api/setup/chat`. Both only pick from the list above. A number, a
name or an id is only taken when the person said it, and the server's reply loses
any sentence claiming that something was changed: only the app knows that.

The rule for all of it: never the opposite of what was meant. "We have no GST
number" must not turn GST on. Not being sure is fine, it is asked again.
`test/services/setup_talk_people_test.dart` holds what shop owners really type,
in English, Hinglish and Hindi. When somebody is misunderstood, add their line
there first.

A change that was not the answer to the open question is shown on a card first,
and can be undone (`SettingChanges`). Everything that comes along or goes away with
it is on the card too. While a card waits, a yes or a no is for the card. The same
cards work in Nova's own chat and voice (`nova_settings.dart`), but only for a line
that is about settings and nothing else: "GST of Tata Salt 5%" is about a product.

What is private (UPI ID, bank account) is never told to the server: not as a
setting, and not as an earlier line of the talk.

#### When it is not plain

- **More in the line than the phone has read** (`HeardGuess`): "the neighbour says
  GST has ended", "no GST on exports", "atta chawal dal" without a comma. The server
  is asked first. Without it the phone's guess is put on a card, never saved.
- **An answer the server worked out** is said back ("Round the bill to a full rupee:
  Yes, make it 100"), with a pencil next to the owner's words. A wrong reading may
  happen; one that nobody sees may not.
- **Names for a list** are ticked in the list on the screen, to be looked at and saved
  with the rest. A sentence is no name, and "kilo" is the kg that is there already.
- **A number that is not in the words** ("ஒரு மாதம்" for 30 days) comes back as `maybe`
  and waits on a card. Never a GST rate or a discount: those cost money when somebody
  just taps yes. A line for the bill that Nova was asked to write comes the same way.
- **Having none of it** ("it is all our own make" to "Which brands do you sell?") comes
  back as `none` and counts like the button for it. What is filled in already is not
  taken away on such a hint.
- **An answer that cannot be** is told what can: "Choose 7, 14, 30, 60 or 90."

"None" for the most a helper may take off is saved as 0.01, because 0 always meant
"no limit" (`BillingSettings.noHelperDiscount`). A number from the server is read as
one that somebody typed, so its 0 is "None" as well.

#### What Nova may not say

`_reply_text` in `workspace_setup.py` cuts any sentence that says or promises that
something was or will be done, names a GST rate nobody spoke of, says who has to
register, says that the app is free, sends people to Settings for what is changed right
here, or shows an inner name such as `price_lists`. What the app can do besides its
settings stands in `CHAT_PROMPT`; keep that list true when the app changes.

#### Checking it with the real model

After a change of the prompt, the list of settings or the model. It costs money, so ask the
owner first:

```bash
cd rag_backend && AI_REAL=1 venv/bin/python -m evals.setup_talk
```

It asks about 310 lines the way owners type them, in English, Hinglish, Hindi and
nine more languages, and costs about half a dollar. It needs a Google login and
touches no shop. On 25 Dec 2026, with `gemini-3.5-flash-lite` and the phone's own
reading in front of it, about 300 of them came out right, none of the others was saved
without being said back or put on a card, and an answer took 0.7 seconds, 1.9 at most.

### Without internet, and on two phones

A save that finds no internet is kept by the database on the phone and sent later.
`UnsentChanges` waits four seconds for an answer, then the talk goes on, with a
line that says so. Every part of a save has to start at once for this: what waits
for the part before it is lost when the app is closed.

The setup screens read the shop's settings again when they are opened and when
somebody comes back to them, so that a phone left open since morning does not ask
everything again, or write its old list over what was chosen on another one.

### Pictures

`lib/screens/setup/scenes/` draws one scene for each need and most settings, in
code, with the shop's own products in them. They play, then rest on the picture
that says the most, which is also what is shown when movement is turned off. The
picture of Home goes by Home's own rules (`HomeLook`). To look at all of them:

```bash
flutter test --dart-define=SHOTS=/tmp/scenes test/screens/setup_scenes_test.dart
```

## Home

- **Shortcuts** follow the needs until someone chooses their own on that device.
- **Your tools** shows six (eight on a wide screen), most used first. Use is
  counted per device and workspace in `FeatureUsage`, and the order is fixed
  until the next start so tiles do not move while someone works.
- **All features** lists everything, with a button to switch on what is off.

## Adding a feature

Add it to `FeatureMap`, then to a need in `business_needs.dart`. For a new need,
also add its id and description to `rag_backend/setup_vocab.json`, a guide in
`need_guides.dart` and a scene in `need_scenes.dart`.

## Adding a setting

Add it to `ShopOptions.all`. Then write the server's list again:

```bash
flutter test --dart-define=WRITE_VOCAB=true test/config/setup_vocab_test.dart
```
