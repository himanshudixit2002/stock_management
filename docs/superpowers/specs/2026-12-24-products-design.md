# Products: gaps and plan

Status: built on branch `feat/products-overhaul`, from `main` at `bf98f7e`. Not
released. Not yet tried on a real phone.

## What it is for

A shop owner or helper who wants to know three things fast: do I have it, what
does it cost, and is anything wrong. Adding a product should take seconds, and
keeping the list right should feel like a small game, not like office work.

## How it was checked

- Read the whole path: list, card, product page, form, variants, provider,
  database writes, rules, and the places that read a product (counter, labels,
  video add, unit conversion, notifications).
- Ran the current app on local emulators with the real rules, at phone and
  laptop sizes. No live data was touched.
- Searched for what other shop apps offer and what their users complain about.

## Wrong today

1. **The barcode on the product page is fake.** It draws stripes from the
   length of the code, not from its digits. A printed one can never be scanned.
   Saving it also fails in the browser.
2. **"Make a copy" is labelled "Product already there"**, left over from the
   simple-words sweep.
3. **Every product typed in gets a made-up barcode**, starting with numbers that
   belong to real companies. The code on the real pack is then unknown.
4. **Two answers to "is it in stock".** The card looks at everything in the
   shop, the filter at what is free to sell. With all of it kept aside, the card
   is green and the filter says it is out. The same product counted as both low
   and out.
5. **A to Z puts small letters after capital Z.**
6. **A correction upwards shows as minus** in the stock history.
7. **In and Out buttons show to everyone** on the phone list, also to someone
   whose role refuses them.
8. **A failed delete says nothing**, and the question before it says the stock
   history is deleted too. It is not.
9. **The product page starts its history again on every change**, which flashes
   and reads the database again. It can also say "not found" for a product past
   the first 200.
10. The same barcode can be given to two products without a word.

Found while building and testing, and fixed too:

11. **A scanned code matched prices.** A code with 70 somewhere in it "found"
    every product costing 70, so an unknown pack looked known.
12. **Search stopped at 150 results** without saying so, and filters looked only
    among those.
13. Helpers saw what was paid and earned on every product.

## Hard to use today

- Phone: four products on a screen. "Low stock" hides behind all categories.
- Laptop: no price in the list, half the screen empty, no stock action.
- Product page: stock buttons are below two screens of rows, all as loud as each
  other. Nothing says how the product is doing.
- Form: 14 fields before the price. Stock cannot be entered at all.

## Gaps against the market

| What a shop needs | Ours today | Who has it |
| --- | --- | --- |
| Stock while adding the product | No | Vyapar [1], myBillBook [2] |
| MRP on the product | No | Vyapar [1], myBillBook [3] |
| A picture or colour for each product | No | Vyapar photos [1], Loyverse colour and shape [4] |
| Prices in the list on a laptop | No | common |
| Change stock or prices of many at once | Category, brand, limit only | Shopify [5] |
| How a product is doing: sales, history | History only | Zoho Inventory [6] |
| Stops the same item being added twice | Exact name only | Vyapar users complain of this [7] |
| Tells you what is missing in your list | No | not found |

Selling a packed item above its MRP is against the law in India [8], so the app
should warn. The size of the fine was not confirmed, so the app names none.

For "playful", the evidence found is thin. The one study found says that seeing
progress and being shown the next step help [9]. So the playful part is built
from those two. No points, no streaks, nothing that nags.

## Approaches

**A. New screens on the same data (chosen).** One new optional field (MRP), no
change to the database rules, no new service. Can be released with the web app
alone.

**B. Polish the current screens.** Faster, but the form, the page and the laptop
list have the wrong shape, not the wrong colours.

**C. The same as A with real product photos.** Best looking. Needs a place to
keep pictures, a rules change and a running cost, so it is the owner's call.
A icons picked from the product's name do most of the job for free.

## The plan

### 1. Right first
Everything under "Wrong today". One meaning of low, out and in stock everywhere.

### 2. The list
- Tiles on top: all, low, finished. Each filters. Always in sight.
- Phone: short rows with an icon, price and a stock bar, about eight to a
  screen. One button for stock.
- Laptop: a table with price, buying price and what you earn. Click a heading to
  sort. A product opens beside the list, so the place is never lost.
- More ways to sort: price, newest, sells most. The choice is shown.
- Pick many: change prices, share a price list, edit together.

### 3. Quick stock
Came in, went out, or counted. Big plus and minus, a bar that fills and changes
colour, and undo.

### 4. The product page
What you have and what to do, first. Then price and what you earn, then "sells
about 2 a day, lasts about 8 days", places, details, a barcode that scans, and
history.

### 5. The form
Name, price, how many, category. The rest is folded away. Shows what you earn as
you type, warns below cost and above MRP, shows products like it, guesses the
category, and can go straight on to the next one.

### 6. The game
"Your list is 72% ready." One product at a time, one question each: what do you
sell it for, what did you pay, what kind is it. The ring fills as you answer.

## Calls made here, to correct if wrong

- **Category is no longer a must.** Without one it is under "No category", and
  the game asks later.
- **No barcode is made unless asked.** "Make one" is one tap away and uses the
  number range meant for a shop's own codes.
- **Stock typed in the form** is written as "Opening stock" in the history, for
  those who may do Stock In.
- **What you paid and earn** is shown only to people who may edit products or see
  reports. The default Staff role can do neither, and used to see both.
- **MRP** stays in the app for now. Excel and bills get it in their own turn.

- **Undo** writes the opposite change to the history, because the history is never
  rewritten. Such pairs are left out of "how it goes".

## Left open on purpose

- Product photos (see approach C).
- A right of its own for seeing buying prices (see the call above).
- Decimal quantities, as in the counter's plan.

## Done means

`flutter analyze` clean, all tests passing, new tests for the rules above and the
layouts at each width, and the walk repeated with before and after pictures.

Checked on 24 December 2026: an ordinary barcode reader finds nothing in the old
picture and reads the new one. Saving, undo and price changes were checked in the
emulator's database, as Owner and as Staff. With 3,000 products the list, search
and form stay at 60 frames a second in a desktop browser.

## Sources

1. https://vyaparapp.in/guides/how-to-manage-stock-inventory-in-vyapar
2. https://mybillbook.featurebase.app/en/help/articles/4381436-how-to-add-and-manage-inventory-in-mybillbook
3. https://knowledge.mybillbook.in/articles/5967655-how-to-add-mrp-of-an-item-in-mybillbook
4. https://help.loyverse.com/help/how-add-items-loyverse-back-office
5. https://help.shopify.com/en/manual/inventory-and-locations/adjusting-inventory/bulk-editing-inventory
6. https://www.zoho.com/inventory/help/items/item-details.html
7. https://au.trustpilot.com/review/vyaparapp.in
8. https://www.mondaq.com/india/dodd-frank-consumer-protection-act/1654334/overpricing-beyond-mrp-violates-consumer-law-thrissur-forum-orders-refund-and-compensation
9. https://www.utupub.fi/handle/11111/20236

These were read as search results, not page by page.
