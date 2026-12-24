# A new shop's first day

24 December 2026. Follows the [Products design](2026-12-24-products-design.md).

## Why

The owner asked for the app to be used step by step like a new shopkeeper: make
an account, add products, sell, then find what is hard and make it smoother.

Five new shops were made on the local emulators with the real security rules:
phone (390 and 360 wide), laptop, desktop, light and dark, as Owner and as Staff.

## What was wrong, and what it does now

| Found | Now |
|---|---|
| A mistake taken back with Undo still counted as a sale in profit and reports | Undone changes are left out of every figure, and stay in the history |
| Profit counted goods with no buying price as pure profit, and did not say so | The report names the amount and offers "Add buying prices"; Home says "up to" |
| Most new shops stayed "My Shop": the name box was below the fold in setup | The name comes before the long list |
| Home flashed by between sign-up and setup | A plain page until setup opens. It always gives way to Home, even if setup fails |
| Home had many tools but not the one number an owner wants | "Sold today": amount, bills, earned, last seven days |
| The first steps were counted loosely | Three steps with a ring: 10 products, first sale, shop name. A small cheer at the end |
| "Add, then next" filed the next product under the last category | The category is guessed again from the name, and says it is a guess |
| Messages lined up: "Now the next one" showed two products late, on Home | A new message replaces the old one |
| "None went out in 1 days", and a red graph from before the product existed | A new product says how it is going from its own first day |
| Stock In and Adjust asked for a place when there is only one | The only place is picked |
| "Add stock" broke in two lines at 360 wide | It stays on one line |
| Web with a screen reader on: a buying price of 543 was saved as 5. The "You earn" line pushed the box out while typing | The line has a place that is always there. 12 of 12 right, 9 of 12 were wrong |
| "Your Admin Password" when adding a helper | "Your own password" |

## Calls made

- No points, streaks or daily rewards. Progress, the next step and small cheers.
- The guess for a category comes from a short list of everyday Indian goods. What
  the shop itself did before always beats it.
- A test build (`USE_FIREBASE_EMULATORS=true`) refuses to start if it cannot
  leave the real project. A phone starts Firebase from its built-in settings
  file before Dart runs, so the old code failed quietly and went on with the
  real project. The Android test copy leaves that file out and has its own id
  (`.test`), so it sits beside the real app.

## Not done

- Not tried on a real Android phone: camera, printing, vibration, hold-to-count.
- Nova's server still counts undone changes when it guesses how fast an item
  sells (`rag_backend/facts.py`, `_OUT_TYPES`). Needs its own deploy.
- "Low stock" starts at 10 for every product, so a new item with 8 in the shop
  is called low at once.
- The page for people who work in the shop is still called "User Management"
  and is mostly empty for a new shop.
