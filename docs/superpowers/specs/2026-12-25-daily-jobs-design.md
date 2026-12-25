# The daily jobs of a shop, one by one

25 December 2026. Follows [the first look](2026-12-24-first-look-design.md) and
[the app on a computer](2026-12-25-desktop-design.md).

## Why

The owner asked for every daily job to be looked at by itself: who works in the
shop and what they may do, lists in and out of Excel, taking in many goods at
once, changing many at once, categories, companies and places, sending goods to
another place, keeping goods for somebody, buying, customers, bills, taking
money, and the pages that show how the shop is doing. Find what is missing
elsewhere and here, and build it, for people who are not technical.

Eight studies were made first: our own code, line by line, then the help pages
and the forums of about twenty other apps.

## What people complain about elsewhere

| Job | What sellers say | Where |
|---|---|---|
| Helpers | The sales person sees what goods cost | [myBillBook](https://mybillbook.featurebase.app/p/request-for-restricting-salesperson-access-to-purchase-price-information), [Vyapar](https://play.google.com/store/apps/details?id=in.android.vyapar&hl=en_IN) |
| Lists | An import wipes the stock, makes doubles, or changes nothing and says it did | [Shopify](https://community.shopify.com/t/inventory-values-deleted-from-csv-upload/260795), [Square](https://community.squareup.com/t5/Payments-Troubleshooting/SKU-s-Duplicating-Not-Updating/td-p/228933), [Trustpilot](https://au.trustpilot.com/review/vyaparapp.in?page=1) |
| Goods that come | "Raising a PO isn't what takes time. Receiving is." Work is lost by leaving the page | [Shopify](https://community.shopify.com/t/how-are-you-currently-managing-purchase-orders-and-supplier-inventory-in-shopify/636598), [Square](https://squareup.com/help/us/en/article/6110) |
| Prices | Old and new packs lie side by side with two MRPs. Undo that does not undo | [Zoho](https://help.zoho.com/portal/ja/community/topic/different-mrp-pricing-for-same-product-but-different-batches?page=4), [Shopify](https://apps.shopify.com/reviews/730914) |
| Shelves | Two categories for one thing, and no way to join them. Only the owner knows where things lie | [Square](https://community.squareup.com/t5/Questions-How-To/How-do-I-delete-duplicate-categories-and-integrate-categories/td-p/293853), [Square](https://community.squareup.com/t5/Feature-Requests/Specify-a-location-floor-backstore-for-inventory-management/idi-p/718320) |
| Kept goods | A deposit has no place: asked for since 2016 | [Square](https://community.squareup.com/t5/Feature-Requests/Square-Retail-Register-Take-a-Deposit-or-layaway/idi-p/696109) |
| Udhaar | Money that is not tied to bills: the balance and the open bills disagree. Entries that cannot be corrected. Messages that shame | [Swipe](https://community.getswipe.in/t/getting-difference-between-the-total-pending-invoice-amount-and-the-party-payable-receivable-balance/4755), [Trustpilot](https://ie.trustpilot.com/review/vyaparapp.in) |
| The evening | The cash is wrong and nobody can say why. Yesterday asks to be closed again | [Shopify](https://community.shopify.com/t/major-issues-with-cash-balancing-at-the-end-of-session/256120), [Shopify](https://community.shopify.com/t/sessions-closing-but-prompting-to-close-next-day/310770) |

Indian shopkeepers themselves write little in public. Reviews on the Play Store
could mostly not be read, so nothing here is proof that nobody else has a thing.

## The one thought

Every feature is a thing that already lies in a real shop, and is named and drawn
like it. A person who never used a computer knows it before reading a word.

| In the shop | In the app | Was called |
|---|---|---|
| The van at the door | **Goods came in** | Stock In, Bulk Stock In, receive an order |
| The parcel for the other shop | **Send to another place**, **On the way** | Transfer, Transfer Orders |
| The name slip on a tied bundle | **Kept aside** | Hold, Release |
| The list for Gupta ji | **To buy** | Buy again, Purchase orders |
| The red khata | **Khata**, **Who owes** | Statement, Late payments, Credit Control |
| The bill book | **New bill** | New invoice |
| The diary and the drawer | **Day book**, **Close the day** | Register shifts, Payments |
| The shelves | **Your shelves**, **Where is it?** | Categories, Companies, Locations |
| The price tags | **Change prices**, **Change together** | Bulk Edit |
| The key and the rooms | **People** | User management, Roles, Special permissions |
| The list on paper or in Excel | **Bring your list** | Import from Excel, Update from Excel |

Old names still find the pages: `_alsoCalled` in `lib/config/feature_visibility.dart`.
Old addresses and saved Home blocks open the new page.

## The jobs

**People.** A helper gets a key: a number and six digits, no email. The shop is
drawn as a house. A room that is lit is open: Counter, Godown, Price tags, Khata,
Buying, Your cupboard, Eraser, Repair bench. Two sentences say what matters most:
"They can: sell, take money. They cannot: see what you pay and earn." Every single
switch is still there, folded away. Buying prices, profit and the worth of the
stock are shown only to those who may see them (`UserModel.seesCosts`).

**Goods came in.** One page and one save for everything a supplier brings, with or
without a list that was sent. When somebody stands at the door who was asked for
something, their list is offered: one tap, and only what is different is typed. What
this supplier usually brings is one tap away.
Free pieces, broken pieces, another price, "the rest comes another day". The bill's
amount is typed once, and the page says where the difference is. Afterwards: "Oil
went up. You sell at 150 and keep 8, before 12." It can all be taken back. It is
kept on the phone without internet (`goods_in_service.dart`).

**Goods went out.** Used in the shop, given free, sent back: with a reason, because
only what was really sold may count as sold.

**Send to another place.** A parcel is packed, sent, counted when it arrives.
What is on the road is on no shelf and cannot be sold. In the morning the app says
what the shop needs from the godown, worked out from what sells there: a list to
send, to print or to pack at once (`bring_list.dart`).

**Kept aside.** A name slip on the goods: whose, till when, what was given for it.
The bill is made from the slip, the deposit pays first, and what stays tied up
stays. At the counter it says for whom something is kept.

**To buy.** One slip for each supplier, filled from what really sells
(`lib/services/demand.dart`). It goes out on WhatsApp in the supplier's language,
without prices. What they answer, what came and what did not is on the same slip.

**Khata.** One lined page for each customer and supplier with what was given, what
was got, and what is left. One amount pays the old balance and the oldest bills by
itself. A wrong slip is struck through and stays readable. One function says what
somebody owes, for every page (`oweBook`, `khataView`).

**Bills.** All bills are saved in one step with their goods and their money
(`counter_sale_service.dart`), from the counter, the bill page, an order, a
quotation or a name slip. An unfinished bill waits without taking goods. "Is it
paid?" has three answers: paid, later, a part. Goods that come back go through one
sheet, and each time it asks: money back, or keep it for the next bill.

**The day.** The drawer counts every way cash comes and goes. "Close the day" asks
for the count first and shows the expected number after it. If it does not match it
names likely reasons. In the morning Home shows at most five things that wait.

**Your shelves.** Categories, companies and places as shelves with toys on them.
Two that look the same can be put together, and taken apart again days later. A
rack is learned from "Where is it?" and shown at the counter. A place gets another
name everywhere at once, also for a bill that waits on a phone without internet
(`place_names.dart`). It can be closed: its goods go to another place with every
bundle that is kept there, and come back when it opens again.

**Change prices, Change together, What was changed.** By percent or rupees, for a
company, a shelf or a handful, with every row to see before. A higher MRP asks:
"You still have 302 with 10 on the pack. Sell those first, then 12?" Everything can
be put back any day (`ChangeBook`).

**Count stock.** What nobody counted stays as it is. Sales during a count are taken
into account.

**Bring your list.** From Excel, Tally, Vyapar, Khatabook, or pasted from WhatsApp.
It asks about one product, not about columns. Nothing is overwritten with an empty
cell. A list that was brought in can be taken back with its stock. The rate list of a
supplier shows what got dearer and what is earned now. Customers and suppliers come
with what is open in the old khata.

## Rules for the numbers

- A sale is a bill, or goods that went out as "Sold without a bill". Goods used,
  given, sent back, assembled or called off are no sale (`gone_without_bill.dart`,
  and the same in `rag_backend/facts.py`).
- What somebody owes = open bills + what is left of the old balance - money of
  theirs that the shop holds.
- Money that was given before is no new money on the day it pays a bill.
- A bill is late only when a later day to pay was agreed. Else it is "12 days old".
- The buying price of a product is the last one paid. Free pieces lower it: 10 paid
  and 1 free is the money divided by 11.
- The price on a name slip is the one of the day it was written.
- The day ends at midnight. Until 4 in the morning "Close the day" offers yesterday.

## Decided for the owner, easy to change

- Whoever may do Goods came in may take in a whole van. Without the right to see
  prices they type none, and the owner finds the delivery on "Write the prices".
- A kept piece may be sold to somebody else only by those who may decide about all
  kept goods, and it is written down.
- A helper may take up to 2,000 out of the drawer at a time, under their own name.
- A helper may let go of up to 10 rupees when taking money.
- On Home a helper who may not see reports sees their own bills of today.
- "Who owes" for the whole shop needs its own right or the reports.
- An invite is for one person. A key can be taken back at once.
- No message goes out by itself. Profit is never in one.
- No points, badges or streaks. What brings people back is that their own numbers
  are right and today's work is on one short list.

## Going live

`firestore.rules` with the new index first (paid out of the drawer, by date), then the
server, then the app. With the rules of before, the new app would be refused in some
places: keys, khata, parcels, name slips with a deposit.

An old app goes on working. Everything the version before this one (1.0.44) saves was
recorded, 1,068 times, and written once more against the old and the new rules: nothing
that was allowed is refused now. A shop that the old version had written opened in this
one, and in the old one again after that. Two things need the new app:

- coming in with an invite for another job than Staff,
- a place that gets another name or is closed. A phone with an old app learns it when it
  has read the settings, so helpers update first.

This version writes four things into a shop by itself when it is opened first: which
place is the main one, the new right "sees what we pay" in the five jobs that come with
the app, and, as before, bills that became late and the alerts of the day.

## Not tried

A real Android phone (the link of a key, a number from the contacts, saving and sending
files), the camera and scanners, a printed name slip, a real WhatsApp message, and a
photo of a bill with the real reader. Text and look were checked at 360, 390, 768, 1024,
1366, 1440 and 1920 wide, by day and by night.
