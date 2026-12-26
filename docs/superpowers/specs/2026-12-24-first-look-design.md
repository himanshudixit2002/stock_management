# The first look: website, sign-in, setup, tips and cards

24 December 2026. Follows [the first day](2026-12-24-first-day-design.md).

## Why

The owner said that the first pages, sign-in, sign-up, setup, the tips and the
cards "look AI generated or generic", that the first web page is too crowded,
and asked for something unique, premium and nice to come back to.

They were right, and the reason was simple. The logo is a marigold wooden
elephant on peacock teal, and nobody else has one. After the logo nothing used
it: the website was teal gradients and forty equal boxes, the app was grey with
steel blue, and the assistant was a glowing purple ball.

## What we found out

| Found | What we did with it |
|---|---|
| Our first page had 2,536 words. Of twelve sites looked at it was the longest. Duolingo has 313 | About 300 words |
| Vyapar, myBillBook, Khatabook, Swipe and Zoho all open with a headline on the left and a picture of a laptop on the right. On none can you touch anything | The first page is a shop you can run |
| Pages in school-level words did better in Unbounce's data (57 million conversions): 11.1% against 5.3% for "professional" writing | Short, plain sentences |
| Introduction screens did not help people in Nielsen Norman Group's test (70 people, four apps): 91% success with, 94% without | The five-box tour is gone. Two or three hints wait in a corner and block nothing |
| Moving sign-up behind a first try raised daily users by about 20% at Duolingo, by their own account | Try first, then the name of your shop, then an account |
| People finish more often what has visibly begun (car wash cards, 34% against 19%) | The first stretch of the road is already done: the shop is open |

Caution: the Unbounce, Duolingo and demo figures were published by the companies
themselves, and the two studies are small or old. They point a way, no more.

Sources: [Unbounce](https://prnewswire.com/news-releases/unbounces-2024-conversion-benchmark-report-proves-that-attention-spans-are-declining-and-so-are-conversion-rates-302239407.html),
[Nielsen Norman Group](https://www.nngroup.com/articles/mobile-tutorials/),
[Duolingo](https://review.firstround.com/the-tenets-of-a-b-testing-from-duolingos-master-growth-hacker),
[endowed progress](https://www.coglode.com/nuggets/endowed-progress-effect).

## The idea

**The toy elephant runs the shop.** Everything is drawn as painted wood: flat
colour, round corners, a darker foot under what can be pressed.

- **Peacock teal** `#0A5566` is the ground. **Marigold** `#FFA91F` is the one
  next thing to press, and nothing else. **Cream** `#FFF6E5` belongs to the toys.
- **Anek**, by Ek Type in Mumbai, in its wide heavy cut for headings and
  amounts. Inter stays for reading text in the app.
- **Nova is the elephant.** One character with one name, and "an elephant never
  forgets" is what the assistant is for.
- No gradients, glow, sparkle icons, small capitals over headings, or bars
  beside titles.

## What changed

**Website.** Tap something on the shelf: it hops into the crate, the bill
prints, the stock falls, the profit shows. Taking the money tells how many
seconds it took. Then a shelf that lists itself as you pull a phone along it,
three questions the elephant answers *from the shop you just ran*, price tags
leading to the detail pages, four questions, and a board for the name of your
shop. That name goes along into sign-up. The long questions moved to `/faq`.
Every other page got the same letters, colours, header and footer.

**Behind the first page.** "What it does" was a list of fifty screens. It is now
one day in a shop: goods come in at 8, something runs low at 2, the shop closes
at 9. The ground of the page goes from morning to night, and the old list is
folded away below. "Price" was four boxes with 28 numbers; it is one price tag,
and four sizes of box on a shelf. The pages about one feature open with their own
hour of that day. The board that asks for the name of the shop closes every page.
Help, Privacy, Terms and Delete my data keep their words (`web/*.html`) and get
the site's header and lettering when it is built.

**First screen, sign-in, sign-up.** One line and two buttons, where there was a
second website. The name is painted on the board while it is typed. The elephant
shuts its eyes for the password. `/app?go=start` and `?go=signin` lead straight
to the form.

**Setup.** Pick a toy for what you sell; typing or speaking comes second. The
elephant rolls towards a stall with your name on it, each step that is really
done puts something in its crate, and at the end the shutter goes up.

**Home.** The day's sale stands on teal: the week as piles of crates, one more
thing on the elephant's back for every bill. Shortcuts are blocks on a shelf.
Three counts in three boxes became one shelf that shows how much is fine, low
and finished. Recent activity says "5 damaged", not "DMG 5".

**Everywhere.** Cards, fields, buttons, empty pages, loading.

## Where it lives

| What | File |
|---|---|
| Colours, lettering | `lib/config/theme.dart` (`AppTheme.display`) |
| Elephant, goods, blocks, road, speech bubble | `lib/widgets/brand/` |
| Which product gets which toy | `lib/utils/product_look.dart` |
| The counter's shelf, flight and bill | `lib/screens/pos/widgets/` |
| The same drawings for the website, and its shop | `seo/shop.mjs`, `seo/toys.mjs` |
| Signed-out scene and frame | `lib/screens/auth/widgets/` |
| The card of a record, its state, and the list of them | `lib/widgets/record_card.dart`, `lib/widgets/record_list.dart` |
| Tests of the inner pages: small phones, big letters, night | `test/screens/inside/` |
| The day page, its pictures, the price page | `seo/pages/day.mjs`, `seo/scenes.mjs`, `seo/pages/price.mjs` |

## Inside the shop

The first round stopped at the door. Behind it, products were grey line icons in
pale boxes, and the billing counter, where the owner is all day, was a plain list.
The website had promised "Sell one thing. See what happens".

| What | How |
|---|---|
| Products | Each has a painted toy, picked by its name: 75 of them, from chai to cement. A name that says nothing gets its first letter on a painted block |
| Counter, wide screen | The website's shelf: goods on boards, price tags under them. A tapped toy flies into the elephant's crate, and the crate holds what is on the bill |
| Counter, phone | Rows for the thumb, and the elephant with the bill on a teal bar below |
| After a sale | The elephant rolls in with what was sold. "Bill made in 7 seconds" is measured, from the first item to the money, and left out when it is not known |
| Nova | In the middle of the bottom bar. She used to float over the page and cover words |
| Lists of rows | One panel with thin lines, not a card for each row |
| Lists of records | One card everywhere (`RecordCard`): picture, who or what, state in a word, amount on the right. Bills, orders, customers, batches, repairs and thirty more had a card each |
| Pages of one record | The amount and the state first, then the items with their toys, then the facts, and at the bottom the one next step in marigold |
| Forms | Two to four short sections with a name that is a question or a thing ("What came in", "How many"), and the button in marigold |
| What Nova noticed | Was "Nova AI, 9 signals" with four boxes of counts. Now a list of things to look at, the worst first |
| Nova's first page | The elephant on its own ground and five questions, not ten |
| Computers | Since 25 December a menu that stays, tables, and records beside their list: see [the app on a computer](2026-12-25-desktop-design.md) |
| The platform console | The same cards and words, for the people who run the platform: "company" and "stop", not "workspace" and "suspend" |
| Night | 700 fixed colours became ones that know about the night. Before, most were under 3 to 1 on a night card |

## Rules to keep

The sizes, the shared parts and the words are in
[one scale](2026-12-26-one-scale-design.md), since 26 December.

- **One marigold thing in view**, for what comes next: `ShimmerButton`, or the
  round button of a list. All other buttons are ordinary.
- **Colours come from the context**: `AppTheme.primary(context)`,
  `AppTheme.danger(context)` and so on. The fixed ones (`AppTheme.dangerColor`)
  are for const tables, for a solid ground under white words, and for things that
  are white in both themes. On a ground of `AppTheme.primary(context)` words are
  `Theme.of(context).colorScheme.onPrimary`, never plain white.
- **Pictures**: a product is `ProductAvatar`, a person or a firm is
  `LetterBlock`, a thing one can open is `ToyBlock`. No thin icon in a pale box or
  circle.
- **Headings** are words in Anek. No icon in front of them, no bar beside them, no
  small capitals.
- **Amounts people look for** are in `AppTheme.display`. Reading text is Inter.
- **Chips** take their look from the theme. Give them a label and what they do.
- **Rows that belong together** share a `RowPanel`. Records with their own
  actions (a bill, a customer) may keep a card.
- **Nothing to show yet** is `EmptyStateWidget`. Then there is no round button as
  well: both would say the same.
- Paint is flat: no gradients, glow, blur, or tinted boxes with a border of the
  same colour.
- The elephant moves when something happened. It never moves to be looked at,
  except while loading.
- Its load is a true count. No points, streaks or made-up rewards.
- The drawings of the website's shelf exist twice, in Dart and in SVG
  (`seo/shop.mjs`), from the same path text. Change one and change the other.
- A font file on the website gets a new number when it changes; browsers keep
  the old one for a year.
- A person or a firm gets a letter, also when its name sounds like goods: "Suraj
  Home Appliances" is not a plug (`ProductLook.letterOf`).
- The website says only what the app does. Before a sentence about a feature goes
  on a page, look for it in `lib/`. A check on 24 December found a stock count that
  "hides its number", a search by SKU, a logo on bills: none of them exist.
- One name for one thing: the menu (`feature_map.dart`), the page title and the
  website's list (`test/config/feature_names_test.dart`). When a page is renamed,
  its old name goes to the search words.
- Messages say what to do, in short words, without "please": "Choose a location.",
  "Not enough stock at Main Store. Only 4 pcs are free there."
- A list of records is `Records`: cards on a phone, a table on a computer.
- The room at the sides of a page in `AppScreenScaffold` comes from
  `Responsive.sideInPage`, never from the width of the window: the page stops at
  1600, and on a 2560 screen the list between two such sides was gone. Look at new
  pages at 1920 and 2560 too, not only on a laptop.

## Not done

- Not tried on a real Android phone.
- The first page has far fewer words for Google. The text went to pages of its
  own, but places in search can move. Watch Search Console for some weeks.
- Play Store pictures show the old look.
- The guides under `/blog`, the glossary and the calculators have the new look and
  the old, longer English.
