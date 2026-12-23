# Fast POS: gaps and plan

Status: built, on branch `fast-pos-overhaul`.
Base: `origin/main` at `fc0986b`. PR 30 has merged since, so this needs `main`
merged in, and Flutter 3.41.9, before it can go up as a PR.

## What it is for

A shopkeeper or cashier with a customer standing in front of them. The measure
is seconds per bill, and never having to wonder whether a sale went through.
It has to feel first-rate on a phone, a tablet, a laptop and in the browser.

## How it was checked

- Read the whole path: screen, checkout builder, billing provider, stock and
  invoice writes, register shifts, receipts, UPI, returns, `firestore.rules`.
- Ran the current app on local emulators with the real rules, as Owner and as
  Staff, at phone, tablet and desktop sizes. No production data was touched.
- Read competitors' own help pages where they could be opened.

## Problems in today's Fast POS

Seen while running it:

1. **Staff cannot complete a sale.** With default settings every sale also
   creates a sales order, which the default Staff role may not do. The sale is
   undone: stock goes out and comes back, a draft invoice is left behind and an
   invoice number is used up. Two attempts gave two stray drafts.
2. **The error is invisible.** Messages appear underneath the checkout sheet, so
   the cashier sees the button come back and presses it again.
3. **A USB or Bluetooth barcode scanner does nothing** on desktop and web.
4. **The cart is lost** on leaving the screen, with no warning.
5. **Slow and costly saving.** A 3-item sale made 33 database requests. The
   whole product list is also reloaded twice per sale, so the cost of a sale
   grows with the size of the catalogue.
6. **A sale can half-finish.** The number, invoice, each stock line and the
   final status are separate writes, so a dropped connection can leave a mess.
7. **Tiles show no price**, and any product stocked in two places opens a
   "choose location" sheet on every tap.

Found by reading the code:

8. **A paid bill cannot be refunded.** Cancelling is refused once money is
   recorded, and a credit note can only cover what is still unpaid. A return
   puts the stock back but records no refund.
9. **A walk-in sale can use up stock held for someone else**, because manual
   holds are consumed first even when free stock exists.
10. **Stock without a location cannot be sold**: it is offered, then refused as
    out of stock.
11. **One tax rate for everything.** Products have no GST rate of their own.
12. **Offline selling is impossible.** A queue class exists but nothing uses it.
13. The screen switches to two panes at 560 px with a fixed 360 px cart, which
    leaves about 200 px for products on a small tablet or a phone on its side.

## Gaps against the market

"Not found" means the pages read did not say, not that the product lacks it.

| What a counter needs | Ours today | Who has it |
| --- | --- | --- |
| Hold a bill, serve the next customer | No | myBillBook [1], Loyverse [2], Shopify [3], Lightspeed [4] |
| Cash received and change to return | No | TallyPrime [5], Shopify split payments [6] |
| Split payment | No | TallyPrime [5], Square [7], Loyverse [8], Shopify [6] |
| Part paid now, rest later | No | Shopify [6] |
| Item and bill discounts | No | myBillBook [1], Loyverse [9], Shopify [10] |
| Hardware scanner adds the item | No | Vyapar [11], TallyPrime [5] |
| Keyboard use at the counter | No | TallyPrime [5], Lightspeed [4] |
| Sell offline, sync later | No | Vyapar [12], Loyverse [13], Shopify cash sales [14] |
| Refund a finished sale | No | Loyverse, item by item, stock returned [15]; Shopify [3] |
| Sell something not in the product list | No | Shopify custom sale [3] |
| Warn on low or zero stock but show it | Blocks | myBillBook warns in red [1]; Vyapar alerts [11] |
| Manager control over discounts | No | Shopify manager approval [3] |
| Reprint an earlier bill from the counter | No | myBillBook, from reports [1] |
| Share the bill on WhatsApp or SMS | Not from POS | Vyapar [12]; Shopify email or SMS [3] |
| UPI QR for the exact amount | Not from POS | Khatabook has a shop QR [16]; not found at checkout elsewhere |
| GST rate per product | No | Vyapar fills tax from the scan [12] |
| Weighing scale, card machine link | No | Vyapar [11] |
| Loyalty points | No | Vyapar [12] |

GST matters more than it looks. Since 22 September 2025 India uses nil, 5%, 18%
and 40%. Toothpaste, shampoo and soap went from 18% to 5%, and paneer is nil
[17]. One flat rate gives a wrong bill for an ordinary mixed basket.

Khatabook's page is a 2020 ledger overview and says nothing about counter
billing. Two Lightspeed pages refused automated reading, so [4] rests on the
search excerpt.

## Approaches

**A. Rebuild the counter on a single-step sale (recommended).** A new cart
engine, one all-or-nothing save, and a new screen built from small files. It is
the only one of the three that fixes half-finished sales and makes offline
selling safe. Costs the most change, all inside Fast POS plus one new save path.

**B. Improve the current screen in place.** Quicker to start. Keeps the
many-step save, so offline, double sales and speed stay unsolved, and the
2,400-line file grows further.

**C. Post sales through a server function.** Strong control over discounts and
prices. Needs a new backend service, cannot sell offline without A's queue
anyway, and has to be deployed to both Firebase projects.

## The plan, in order

Each step is a reviewable piece with its own tests.

### 1. A sale you can trust
- Number, invoice, stock, ledger and usage counts saved in one step: all of it
  happens or none of it.
- Every sale carries its own id from the moment payment opens, so a double tap,
  a retry or a lost reply cannot create a second sale.
- Works for the default Staff role. The linked sales order is created only when
  the person may create one.
- Held stock is left alone. Stock with no location can be sold.
- Errors show inside the payment screen and say what to do.
- No full reload of products around each sale.
- If a role lacks something a sale needs, the screen says so on opening.

### 2. The new counter
- Phone: products first, one-tap add, quantity on the tile, cart bar and scan
  button within thumb reach, cart and payment as full sheets.
- Tablet: two panes that fit. Desktop and web: categories, products, bill.
- Search is always there, type anywhere to use it, Enter adds the top match.
- Price on every tile; category chips; best sellers from recent bills.
- "Selling from" location chosen once and remembered on the device.
- Hardware scanners work anywhere on the screen. Phone camera stays open for
  many scans, with sound and vibration. An unknown code offers to add the item.
- Keys on desktop: search, customer, hold, pay, quantity up and down, remove.

### 3. The bill
- Discount in % or rupees, on an item or the whole bill. Optional limit on what
  non-admins can give.
- Change price, sell by pack or piece, and by amount ("50 rupees of sugar")
  where the product's base unit is grams or millilitres.
- An item that is not in the product list.
- Customer by phone number, added in one step; dues and credit limit shown.
- GST rate on the product, falling back to the default rate.
- Hold several bills on the device and come back to them. The open bill
  survives leaving the screen, a refresh or a crash.
- Undo after removing a line or clearing the bill.

### 4. Payment and receipt
- Cash with quick amounts and a large "Return" figure. UPI QR for the exact
  amount. Card, bank, split between methods, part now and the rest on credit.
- The finished screen shows the change, then Print, WhatsApp, Share, Next
  customer. Auto-print is remembered.

### 5. After the sale
- Recent bills in the counter: reprint, share, open.
- Refund a paid bill, whole or by item: stock back, credit note raised, cash
  refund counted in the open shift. Needs the existing "process returns" right.
- Open a shift from the counter.

### 6. Offline
- Keep selling when the connection drops. Bills wait on the device with a
  temporary number and post themselves, once each, when it returns.
- Anything that cannot post is listed with the reason and what to do.
- Refunds stay online only, as Loyverse does.

### 7. Finish and proof
- Light and dark, large text, screen readers, reduced motion, long names,
  100-line bills, a 2,000-product catalogue, slow devices.
- Clicked through at phone, tablet and desktop sizes, with screenshots.

## Calls made here, to correct if wrong

- **Selling past zero stock:** today it is blocked. Plan: a setting for the
  owner, off to begin with. When on, the cashier is warned, and the missing
  pieces are written to the stock ledger as a correction so stock never goes
  negative and the books still add up. Offline bills use the same correction,
  because those goods have already left the shop.
- **GST per product:** one new optional field on the product form. The full
  invoice form and Excel import keep today's behaviour until their own turn.
- **Held bills** stay on the device that held them.
- **Discount limit** is enforced by the app, not by the database rules.
- **Existing behaviour kept:** invoice numbering, credit limits, price lists,
  shifts and receipt formats.

## Left open on purpose

- Quantities with decimals (1.5 kg). Stock is whole numbers across the whole
  app, so this is its own project. Selling in grams covers part of it.
- Weighing scales, card machine links, automatic UPI confirmation. Each needs
  hardware or a payment partner. The cashier confirms UPI by eye.
- Loyalty points and gift vouchers.
- Scanning with a phone's camera in the **browser**. The scanner package loads
  its reading library from a third-party site at run time, which does not belong
  on a billing page. It needs that library hosted with the app. The installed
  app scans with the camera, and hardware scanners work everywhere.
- Held bills shared between devices.

## What it touches

New files under `lib/screens/pos/`, a cart engine and a sale queue. One new save
method and one refund method in `database_service.dart`. Small additions to the
product model and form, billing settings and payment record. No change to
`firestore.rules` is expected; step 1 proves that against the real rules.

## Done means

Steps 1 to 7 built, `flutter analyze` clean, existing tests passing, new tests
for the cart, totals, single-step sale, retry, refund, offline queue and layouts
at each width, and the walk-through repeated with screenshots.

## Sources

1. https://knowledge.mybillbook.in/articles/8679710-how-to-use-pos-billing-in-mybillbook-web-app
2. https://help.loyverse.com/help/open-tickets
3. https://www.shopify.com/in/pos/features
4. https://x-series-support.lightspeedhq.com/hc/en-us/articles/25534134339867-Sell-screen-keyboard-shortcuts-on-desktop
5. https://help.tallysolutions.com/point-of-sale-tally/
6. https://help.shopify.com/en/manual/sell-in-person/shopify-pos/payment-management/multiple-partial-payments
7. https://squareup.com/help/us/en/article/5097-process-split-tender-payments-with-square
8. https://help.loyverse.com/help/payment-loyvers
9. https://help.loyverse.com/help/how-apply-discounts-during-sale
10. https://help.shopify.com/en/manual/sell-in-person/shopify-pos/discount-management
11. https://vyaparapp.in/guides/how-to-do-pos-billing-with-vyapar
12. https://vyaparapp.in/pos-software
13. https://help.loyverse.com/help/offline-work-of-pos
14. https://help.shopify.com/en/manual/sell-in-person/shopify-pos/selling-offline
15. https://help.loyverse.com/help/how-issue-refund-loyverse-pos
16. https://khatabook.com/blog/khatabook-app-features
17. https://www.india-briefing.com/news/india-gst-reform-2025-rate-revisions-list-goods-39619.html/
