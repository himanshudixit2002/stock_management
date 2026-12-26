# The app on a computer

25 December 2026. Follows [the first look](2026-12-24-first-look-design.md).

## Why

The owner said: the phone is fine, the web is nearly fine, but on a big desktop
"we have to struggle a lot to use the app". And: do not just make things bigger
or fill the gap. Show what is needed on each screen, in the place where it makes
sense.

All 108 pages were photographed at 1920 x 1080 with a full demo shop.

| Found | On |
|---|---|
| The menu had four icons, and was gone on every inside page. From bills to customers was: back, scroll Home, find the tile | all inside pages |
| The title sat in the far left corner, the buttons in the far right one, the "New" button in the bottom right one, and the page in the middle | all inside pages |
| Records were phone cards, three side by side. Names, dates and amounts did not stand under each other, so nothing could be compared or sorted | 30 lists |
| Opening a record left the list. Looking at ten bills was ten times back | all lists but Products |
| Forms were one thin strip of 600 to 900, with the save button below the fold | 25 forms |
| No keys, except search on Home and those of the counter | all but the counter |

Products was the exception. It had a table and a page beside it since
24 December. That is the pattern for the rest.

## What others say

- [Nielsen Norman Group on tables](https://www.nngroup.com/articles/data-tables/):
  the first column is a name a person knows, not a number the computer made. The
  next columns go by how much they matter, and the head stays while scrolling.
  Editing one record is best in a panel beside the table: a window on top hides
  the records next to it.
- [Android on wide windows](https://developer.android.com/develop/adaptive-apps/guides/canonical-layouts):
  list and record side by side from the "expanded" width, one at a time below it.
- [Zoho Books](https://www.zoho.com/books/help/getting-started/keyboard-shortcuts.html):
  `/` for search, a key pair for each new thing.

Vyapar and Tally have no public page about this that could be read. Shopify's
two pages have moved and were not read either.

## What a computer gets

**A menu that stays.** From 1100 wide, on every page, with the shop's own
features in six groups. From 1360 it has words; below that, icons whose groups
fold out. The counter always gets the small one. The camera, setup, sign-in and
the platform console have no menu.

**The head of a page in line with the page.** Title on the left edge of what is
below it, buttons on the right edge, the "New" button among them.

**Tables.** `Records` shows a table from 560 wide and the cards of the phone below
that. A click on a heading sorts. Columns that matter less go first when it gets
narrow.

**The record beside the list.** `openRecord` opens a page in a pane on the right
when the page is at least 1040 wide, else as before. Up and down go through the
list, Esc closes. What has lines of goods to type (a bill, an order) opens on the
whole page: `_wholePages` in `lib/config/router.dart`. In Settings the pane is the
bigger half and always there (`stays`).

**Nova beside the page.** From 1360 wide she opens in a column of her own and stays
while the pages change. What she opens, opens in the page.

**Goods by typing.** `GoodsSearch` and `GoodsTable`: a few letters or a scan, Enter,
how many, Enter, the next one. For bills, orders, quotations, transfers, requests,
recipes, labels and bulk stock in. `OrderFindField` does the same for people.

**Home with the things themselves.** Last bills, what runs low with its Stock In,
who still has to pay. A phone shows how many there are.

**Forms with two sides.** `FormSides`: what is filled in on the left, and on the
right what it comes to and the button. The right side stays in view.

**Questions in the middle.** `showSheet` slides up from the bottom on a phone and
is a window in the middle on a computer.

**Keys.** `/` or Ctrl+K search, `N` new, Ctrl+Enter the marigold button, Esc close.

## Rules to keep

The sizes, the shared parts and the words are in
[one scale](2026-12-26-one-scale-design.md), since 26 December.

- Ask `Desk.of(context)`, not the width of the window. Inside the menu and beside
  a pane a page has less than the window.
- A new list of records is `Records`, with columns, not `RecordList`.
- First column: the name a person knows. Figures on the right, in line.
- A column says one thing. No column that is empty for nearly every row.
- A new feature gets a line in `lib/config/desk_menu.dart`; a test fails without.
- The phone does not change. Everything here starts at `Desk.of`.
- The cursor stands in the first field when a form opens on a computer, and the
  marigold button is in view at 1440 x 900.
- A form that somebody uses many times a day stays open after saving when it was
  opened from the menu, with the cursor back in its first field.
- A field that moves the cursor on when something was picked does so after the
  frame. The field that was left asks for the cursor once more.
- Beside the menu every page is one click away. A form that does not ask by itself
  before typed work is lost goes into `_asksBeforeLeaving` in
  `lib/config/router.dart`.
- A question (`showDialog`) is answered with the context of its own builder. In a
  pane the page has another navigator, and the answer closed the bill.
- A number field on a computer is a `GoodsField`, or has a `ScanCatcher`: a scanner
  types wherever the cursor is, and "how many" became 8901234567890.
- After a scan the cursor stays in the search. After a typed name it goes to how
  many.
- Ctrl+Enter presses only the button of the page that is typed in, and nothing
  while the tick shows that something was saved.
- A navigator that is not inside the app's own needs `HeroControllerScope.none`.
  Without it no page opened any more once Nova had been closed.

## How it was checked

- 108 pages on a full demo shop at 1440 and 1920, many at 1100, 2560 and at night.
- The first screen of the same 108 pages on a phone (390) and a tablet (820)
  against the build from before: no difference.
- Every permission, confirm question, error banner, refresh, address and saving
  call of the old pages is still in the new ones (compared by script).
- Tests: `test/widgets/desk_shell_test.dart`, `test/config/desk_menu_test.dart`, and
  `test/screens/desk/` with every page at 1028, 1216 and 1696 wide.

A reviewer then read the shared pieces and found twelve faults that neither tests
nor pictures had shown, among them a bill that could not be cancelled beside its
list and a second bill from pressing Ctrl+Enter twice. All are fixed, and
`test/widgets/desk_shell_test.dart` and `goods_table_test.dart` hold them.

## Left as it was

- Sign-in, sign-up, setup, the camera and the platform console: they used a big
  window well already.
- The counter: it was made for a computer on 23 December. It only got the small
  menu.
