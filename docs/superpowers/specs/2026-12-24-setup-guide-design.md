# Setup with Nova: the whole app, one question at a time

**Asked for (24 Dec 2026).** Setup must cover everything, not a few things. A
one-on-one talk with the AI that turns features on, shows what each one is with
animated previews, says where it is in the app, lets people change any setting
by telling the AI, and can be left and picked up later. The people using it are
not technical and do not know what the app has.

**How it was decided.** The user asked for no stops ("go as far as you can"), so
the choices below are mine and are listed for them to change.

## What was missing

| Gap | Today |
| --- | --- |
| Few things are covered | Setup fills name, GST number, rate, phone, address, UPI and lists. About 35 other settings are only in Settings. |
| Nobody sees what a feature is | One line of text per feature. No picture, no place. |
| It is one shot | Close it and it is gone. Nothing says what is left. |
| It is a form after the first sentence | The AI answers once, then there are cards with boxes. |
| The AI cannot change a setting | "Make GST 18%" gets a link to a screen. |
| "Low stock" starts at 10 for everything | No setting for it at all. |

## Ways to build it

1. **Let the model run the whole talk.** Free, but slow, costs money for every
   line, stops with no internet, and can say it saved something it did not.
2. **A longer form with pictures.** Simple, but it is still a form.
3. **The app leads, the AI understands.** The app knows every question, asks one
   at a time and saves. The AI is used where people use their own words.

Picked **3**. It works offline, answers at once, and can never claim something
that did not happen. It is also the rule Nova already follows: *Nova proposes,
the app does.*

## How it works

**One list of everything** (`lib/config/shop_options.dart`). Each thing that can
be set is one entry: its question in plain words, why it matters, how to read
it, how to save it, what people call it, and which preview shows it. Tests fail
when a bill setting, a need, an alert or a Home section has no entry, so a new
setting cannot be forgotten.

**Nine short parts**: your shop, selling, bills, products and stock, buying and
making, money, alerts and look, helpers, adding products. Each takes a minute or
two. Only what fits the shop is asked: no GST number for a shop without GST.
What is already known counts as done. Small things ("words above the signature")
are not asked, but listed at the end of their part.

**The talk** (`lib/screens/setup/setup_chat_screen.dart`). Nova asks, shows the
preview, and the answer is one tap, one word or by voice. Each answer is saved
at once, so stopping loses nothing. Any answer can be changed. At any time
people can type something else: "GST 18 kar do", "what is a challan?", "we also
repair phones".

**Understanding** (`lib/services/setup_talk.dart`, then
`POST /api/setup/chat`). The device reads the plain cases by itself. The server
is asked only when it cannot. Both may only pick from the list above, and a
number, name or id is only accepted when the person said it. A change that was
not the answer to the question is shown as a card first ("Usual GST: 5% to
18%"), with Undo after.

**Previews** (`lib/screens/setup/scenes/`). A small moving picture for each
thing the app can do, drawn in code, with the shop's own products in it. Plays,
then rests. Still for people who turned movement off. Under it, a small phone
shows where the thing is.

**Later** (`settings.setupGuide`). What was answered is saved with the shop, so
it goes on from another phone too. Home shows a slim line with how much is done
and the next part. It can be closed; Settings and All features keep the way in.

**Everything the app can do**: a page with all previews and a switch on each.

**In Nova's own chat** the same reader makes a confirm card for "turn on expiry
dates" or "GST 18%", for people allowed to change settings.

## Rules

- Nothing already recorded is touched. Turning something off only hides it.
- Bank account and next bill number ask for care: the number may not go back.
- Only people who may change the shop's settings can open setup.
- Alerts, colours and Home are for this phone only, and say so.
- Simple words. No sentence that needs reading twice.

## Choices made on the way

Agreed on 25 Dec 2026:

- Nova may change settings herself, GST included, after a yes. Before, she only opened
  the page. The card with the old and the new value comes first.

Told, and open to change:

- A shop is asked only about what its kind usually does, about 25 questions. The rest
  is shown as pictures.
- UPI ID and bank account are not in what the app tells the assistant. A sentence the
  phone cannot read by itself still goes there as it was typed.
- A new low stock limit is for new products only.
- Helpers are explained in the talk and added on their own page.

## Not in this round

- Making helper accounts inside the talk. It explains and opens the page.
- Changing the low stock limit of products that already exist.
