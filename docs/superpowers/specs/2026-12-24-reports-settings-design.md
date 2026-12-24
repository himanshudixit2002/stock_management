# Reports and Settings

24 December 2026. Third section of the feature-by-feature pass, after
[Fast POS](2026-12-23-fast-pos-design.md) and
[Products](2026-12-24-products-design.md).

## Why

The owner asked for every report, every settings page and every card to be
checked and made better: right numbers, simple words, smooth on a phone, a
laptop and a desktop, and something people like to open.

## How it was checked

A test kirana shop with 90 days of joined-up records (684 bills, 1,736 stock
changes, purchases, returns, credit, damage, rent, a price rise, two undone
mistakes, one cancelled bill). The script that makes the shop works out the true
totals on its own, so each page could be held against a known answer. All of it
ran on the local emulators with the real security rules.

## Wrong numbers found

| Where | What was wrong |
|---|---|
| My report and Profit & Loss | Two profits for the same days: 16,999 and 4,522 |
| Reports, My report, ABC, Stock value | Sales were stock taken out times *today's* price. Discounts, old prices and returns were ignored |
| Reports, Profit & Loss, ABC | "7 days" was 8 days, "30 days" was 31 |
| Profit & Loss, ABC | Choosing dates left out the whole last day |
| Profit & Loss | GST was taken out of the selling price but not out of the buying price, so a 10 rupee biscuit bought at 8.50 showed a loss |
| Profit & Loss | Damaged stock cost nothing |
| Billing Reports | "Sales summary" added purchases to the total, and suppliers were listed under sales |
| Billing Reports | Credit given back was still shown as owed in the late payments part |
| Stock value | December so far was held against all of November |
| Dead stock | An item added two days ago was "money stuck" |
| Data health | Every normal refund was a "serious" mistake |
| Tax Summary, GST file | CGST ran 97 paise ahead of SGST in a month: the odd paisa of each bill always went to one side. They must be equal |
| Bills settings | Saving anything wrote back the next bill number as it was when the page was opened. Five bills made meanwhile meant five numbers given out twice |
| Bills settings | A save that failed said nothing. "Track payments" did nothing |
| Price history | Price changes made by the owner were never recorded, only those from supplier bills |
| Report PDF | Carried the shop's database id in place of its name |
| Day book | Did not load expenses by itself, and called one day's in and out a "balance" |
| Change Home | Going back without Save lost every change without a word |
| About | "Rate us" was five stars that did nothing |

## What was missing or hard

- Every report had its own way to choose days, and forgot it on the next page.
- No comparison with the days before, busy hours, profit on each bill, or sales
  by customer or by helper.
- Export on Profit & Loss said "coming soon".
- Words such as "Cum %", "Burn: 0.6/d", "Compare PoP", "Output less credit
  notes, less net input tax", "Business State (for CGST/SGST vs IGST)", "Net 15".
- Price history, Stock history and Supplier report opened empty.
- Bills settings was one long form with a Save button and no picture of the
  bill being changed.

## What others do

- Square and Shopify hold every period against the one before, and a tap on a
  number opens its report. Square shows sales by hour.
- Vyapar has profit on each bill, each item and each party. Loyverse goes from
  sales, less returns and discounts, down to profit.
- Vyapar reviewers complain that staff can see profit. Here that needs the
  reports permission already.
- No local shop app was found that sends the owner a summary of the day.
- A normal GST shop takes GST out of both prices, because the GST it paid comes
  back as input credit. A composition shop does not.
- Android's settings guide: plain names, groups, show the present value, and
  keep dangerous actions apart at the bottom.

## The plan

1. **One calculation.** `ShopReport` is the only place that turns bills into
   sales, profit, money received and best sellers. Every report reads it.
2. **One choice of days** (`ReportRange`), kept from page to page. Days are whole
   days. A period that is still running is held against the same part of the one
   before.
3. **Reports home**: the sale, the change, the days as bars, profit, bills, money
   received, money to collect, what to know, best sellers, how people paid, busy
   hours, then every report by name with a live number.
4. **Sales by**: item, kind, brand, customer, helper, bill, hour, day.
5. **Each old report** fixed, reworded and put on the same days.
6. **Share the day**: a short message for WhatsApp.
7. **Settings**: a shop card that shows what is still to fill in, bills settings
   in small steps with a live bill, save as you go, text size, hide amounts.

## Calls made

- Sales are what customers paid, tax included. Profit is always without tax.
- "Is GST inside your buying prices?" is asked once, where profit is shown. Until
  it is answered nothing changes.
- No points or streaks. Progress, comparison and small cheers only.

## What was built

- `lib/services/shop_report.dart`, `lib/utils/report_range.dart`: the one
  calculation and the one choice of days.
- `lib/screens/reports/`: Reports home, Sales by, Profit & Loss, Best sellers,
  Late payments, Day book, Damage, Stock not selling, Stock value, Price
  changes, all on the pieces in `widgets/report_kit.dart`.
- `lib/screens/inventory/stock_forecast_screen.dart`: How long stock will last.
- `lib/services/report_files.dart`, `lib/utils/report_message.dart`: PDF, Excel
  and the WhatsApp message.
- `lib/screens/billing/billing_settings_screen.dart` with
  `lib/screens/settings/widgets/setting_rows.dart`: one line at a time, with a
  live bill. `BillingSettingsProvider.change` writes only what changed.
- Shop card in Settings, size of the words, hide amounts.

Old tabs, their charts' service and the old PDF were removed.

## How it was proved

- The 685-bill shop against its own true totals: nine choices of days, about
  twenty figures each, no difference.
- 200 random bills added up line by line in a test, looked at six ways.
- Every page at six sizes, from 320 wide with large text to 1920, light and
  dark, with a full shop and an empty one.
- By hand on the emulators with the real rules: answering the GST question,
  a wrong and a right UPI ID, an address changed while five bills were made
  (the counter stayed at 691), a price change that was then recorded.

## Not done

- Not tried on a real Android phone: sharing to WhatsApp, saving files, text size
  together with the phone's own.
- No summary is sent by itself at closing time. After six in the evening Home
  offers "Send today's total". Sending it unasked needs a scheduled alert that
  can only be tried on a phone.
- Reports that count stock changes see the newest 2,000 and say so. Bills have no
  such limit.
- "Low stock" still starts at 10 for every product.
- The Dashboard page, Audit log and Activity were not rebuilt.
