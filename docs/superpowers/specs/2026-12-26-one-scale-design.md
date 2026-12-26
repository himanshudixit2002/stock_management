# One scale, one edge, one word

26 December 2026. What an audit of 177 pages on a small phone, a phone, a tablet, a
laptop and a big desktop found, and the rules that came out of it.

## Why

Every page had been rebuilt once in the three days before, each by itself. Side by
side they did not fit together:

- 103 different kinds of letters (font, size, weight) on a phone.
- On a tablet the first line of a page began at 21 different places, on a laptop at 24,
  so the eye had to look for it on every page.
- The same thing had several names and several looks: four kinds of minus, three
  arrows for a list that opens, three ways to count one more.
- Some things could not be found or read at all: a saved bill message lay over the
  button to save, the menu of a computer hid the page that was open, words on paper
  were dark on dark at night.

## The sizes

There is one list for each. A test holds the letters (`test/config/letters_test.dart`).

| What | Sizes | Where |
|---|---|---|
| Letters | 12, 13, 14, 15, 16, 17, 20, 24, 28, 44 | `Letters` in `lib/config/theme.dart` |
| Weights | Inter 400 and 600. Anek 700 below 24, 800 from 24 on | `AppTheme.display` |
| Buttons | 50 high, 44 in a row of a list. A computer takes 8 off | the theme |
| Boxes to write in | 54 high, 48 on a computer | the theme |
| To touch | 48 on a phone, also when the picture is smaller | |
| Corners | 24 sheets, 20 cards, 14 fields and buttons, 10 and 6 for small things | `AppTheme.radius...` |
| Pictures | icons 18, 20, 24; painted blocks 32, 40, 56 | |
| Pages | 760 for one thing, 1240 for a form or a record, 1600 for a list, 900 on a tablet | `PageWidths` |
| Room at the sides | 16 on a phone, 24 on a tablet, 32 on a computer | `Responsive.horizontalPadding` |

From 1920 the counter has bigger goods and letters (`PosLayout.big`), and the website
grows as a whole (`seo/site.css`).

## The parts

Use these. A new page that draws its own is a fault.

- **The head of a page** is `PageScaffold`. Title, page and buttons begin and end on the
  same two lines. Buttons in it have words: `HeadActions`.
- **The main button of a form** stays at the lower edge of a phone (`FormColumn`,
  `BottomActionBar`). A message stands over it, never on it. When something is missing,
  `checkForm` brings the first mistake into view.
- **A pop-up** begins with `SheetHead`: a thin bar, a title, a cross. Its main button is
  `ShimmerButton.inDialog`. Red is only for deleting.
- **The round button of a list** has words, and the list fades out under it.
- **One more, one less** is `CountStepper` in a row, `QuantityStepper` in a form.
- **A list that opens** has `Icons.expand_more_rounded`.
- **Two or more views of a list** are chips. No tabs with a line below.
- **Nothing there yet** is `EmptyStateWidget`, `NothingHere` in a card of a report. The
  elephant always begins at the same height. In a shop without products the next step
  is a product, whatever the page is about (`NoProductsYet`).
- **"To the top"** goes away when the list stands still.

## The words

- Only the first word has a big letter: "Add customer".
- "Save" saves, on every form. "Add" is for a new product or person.
- What may stay empty says "(optional)". Nothing has a star.
- A minus before an amount is `Money.minus`, with no space after it: −₹1,035.
- A day is "6 Dec", a time "4:56 PM": `AppDates`. A day typed as 5/12 is the fifth of
  December, also in Flutter's own calendar (`ShopLocalizations`).
- "pcs" behind a number, "pieces" in a sentence, "things" for how many kinds. Long
  numbers have commas: `countText`, `piecesSaid`, `thingsOf`.
- A customer without a name is "Walk-in customer" everywhere (`walkInName`). What is
  stored did not change.
- Papers have a number to say on the phone, SO-0012, counted for each shop
  (`PaperNumbers`). Old ones keep their letters.
- "Who did what" is written in sentences (`auditWords`).

## Finding things

- The menu of a computer and "All features" have the same six groups: Sell, Stock, Move
  stock, Buy, Money, Reports.
- The search finds pages, settings and jobs by what people call them, in Hindi too
  (`findPages`, `wordScore`), and shows what was opened last.
- When a page is renamed, its old name goes to the search words, to Nova
  (`nova_open.dart`) and to the guide (`guide_words.dart`).
- What runs low has "Put on the list" as its first button, on Home as well: that is the
  next step.
- A computer opens the first record beside its list, and the first shelf. Half of the
  screen was empty until somebody clicked. It does so once, and never with a record
  that opens somewhere else than beside the list (`Records.offers`). As soon as
  somebody touches that record it is theirs, and asks before typed work is lost.
- A list to choose from waits for the first letter. It never lies over a page that
  nobody has looked at yet.
- A form knows what it can know: the only place there is, or the place of this device.
  A count never begins at a place without the product while it lies somewhere else: it
  would be in the shop twice.

## A good day

- A new shop has three crates on the elephant: the first product, the first bill, the
  first evening. Each fills when it is really done (`FirstDay`).
- Every sale ends the same nice way, at the counter and on New bill (`SoldScene`).
- A big day is said when it is true: the 100th bill, the best week, the best month
  (`big_day.dart`). No points, no streaks, nothing about a day that was missed.
- After money is taken: "₹16,500 came in this week."
- The evening message with what was sold is off until somebody wants it. The app asks
  once, after the day was closed. Android only. Its sum is written hours before it is
  read, so it says from when it is: "₹2,000 until 11:04 AM".
- A small tile for the home screen of an Android phone shows today's sale and has a
  button for a new bill. It says nothing while amounts are hidden.

## How it was checked

- 175 pages at six sizes and at night, from a demo shop. Nothing spills over, and no
  page has an error.
- Kinds of letters: from 103 to 43 on a phone, from 106 to 55 on a laptop. What is left
  is mostly paper (bills, the khata) and the pictures of the setup.
- Where a page begins: on a tablet 155 of 176 pages at the same line, before 47. On a
  laptop the titles stand at 8 places, before 16; the others are records beside their
  list, narrow pages, the counter, the camera and the setup.
- Things too small to touch on a phone: from 18 to 6. What is left is inside the counter
  row and the chips of Products, at 44.
- Somebody who had not written it then read the parts that touch money and saved papers,
  and found ten faults that neither tests nor pictures had shown. Among them: a count
  saved for the wrong place, a second counter over the first that lost the bills put
  aside, and an unfinished bill that opened again and again on a big screen. All are
  fixed, and `desk_shell_test.dart`, `moves_pages_test.dart`, `evening_call_test.dart`
  and `next_paper_number_test.dart` hold them.

## The numbers of orders

Two devices that make an order in the same second must not get one number. Every new
order already changes the shop's own record, which counts them, so each is saved in a
transaction that reads this record first (`_addNumbered`). Tried with two browsers
making orders at once on the emulator: without it 8 of 8 numbers were there twice, with
it none. No new safety rules were needed.

Returns are not counted in that record. Two returns that are made in the same second can
get one number; both are kept.

## Not tried

- The evening message and the tile were compiled, but never seen on a real phone.
- Nothing of this was tried on a real Android phone.
- Signing up with a phone number instead of an email. It costs money for each message,
  so the owner decides.
