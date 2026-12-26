# The control room (super admin)

26 December 2026.

## Why

The owner said: "Super admin should have all the controls, everything. For each
company, I can control everything, users to everything. Do the proper audit."
The database was emptied the same day, to start afresh.

## What was there

Every page, every rule and every server call was read. The console could look at
nearly everything and change nearly nothing.

| Found | What it meant |
|---|---|
| Nothing could be done to a person | No new password, no blocking, no other job, no deleting. A shop owner who forgot their password and has no mailbox could not be helped |
| "Past due", "Cancelled" and the end of a trial were only words | The shop kept its plan, and nobody was told |
| A limit of 0 meant "no limit" | Whoever wrote 0 for "none" gave everything away |
| Features could be locked for a plan, not for one company | A deal with one shop needed a plan of its own |
| Feedback from shops was saved where nobody could see it | The Help page says "Thanks", and it was never read |
| Changes to plans, prices and the sign-up offer were not in the log | And where something was logged, it was done first and logged afterwards, if that worked |
| Stopping a company gave no way to say why | Its people read "Suspended by platform admin" |
| A company that is stopped while its people work | They saw errors until the app was opened again |
| "Delete forever" left things behind | What the server writes (Nova's memory, bill imports), and the sign-in accounts |
| Without a record in the database nobody could sign in | Not even the owner of the platform, who has no company. And an old email could not sign up again |
| The console had no way back | The browser's back button on its first page left the site |
| The company page had eleven tabs | Eight of them the same list with other words |

## What others do

- [WorkOS on support access](https://workos.com/blog/support-impersonation-delegated-sessions)
  and [others](https://appmaster.io/blog/secure-admin-impersonation-controls-audit-scope):
  looking and changing are two different doors. The second one closes by itself,
  and the log names the person from support, never the customer.
- [Makerkit](https://makerkit.dev/blog/changelog/super-admin) and
  [Turbostarter](https://www.turbostarter.dev/docs/web/admin/ui), two kits for such
  consoles: find a person, block them, delete them, open their account.
- What an operator changes for one tenant (limits, features) stands beside the plan
  and not in it, so that the plan can change for everybody else.

These are vendors writing about themselves. They agree with each other, no more.

## What it is now

Eleven pages, one of them only once the plans count. On a computer the menu stays, on a phone the four that are used most
stand at the bottom and the others under "More".

| Page | What one can do |
|---|---|
| Home | How many, how many new, who uses it, what needs a decision, each with a way to it |
| Companies | Find, sort, filter. Open a new one for somebody. Stop, start or switch a feature for many at once |
| People | Everybody who can sign in, also those without a company. Make an account, help, block, delete |
| Invitations | Codes for new shops, whom they are for and who came. See [By invitation](2026-12-26-invite-only-design.md) |
| Messages | What shops write, with an answer that reaches them. What the platform tells them: all, one plan, one company |
| Features | Every feature with a switch for all shops, and which shops have it another way |
| Plans | Prices, limits, locked features. Only there once each shop has its plan. Until then the way to them is in the settings, and no other page speaks of them |
| AI | What it costs this month and whom, limits, and the switch |
| Health | What does not fit together, with a button that repairs it |
| Log | Who did what, to whom, when. Nobody can change it |
| Settings | Who can open a shop, whether everything is free, a break for repairs, the oldest app that still works, how to reach support, who runs the platform |

**A company** has its people, its plan, its features one by one, its settings, its
records and its log. For everything else there are two doors:

- **Look inside**: the app as its people see it. Nothing can be changed, and that is
  the database's rule, not only a missing button.
- **Work inside**: the same app with every right. So everything a shop can do,
  support can do for it, on the pages that already exist, and no second set of pages
  has to be kept up. A strip says so all the time. The door is a record in the
  database that names one company and closes after twelve hours at the latest.
  What a shop cannot take back, support cannot either: the shop's own log, the history
  of prices, its khata and its numbered bills. And in that log support stands with its
  own name, "SmartShelfKart support".

**A person** can be edited, given a new password (a link, or six digits for a key),
signed out everywhere, blocked at once, put into a company with a job, taken out,
made the owner, or deleted.

## How it works

| What | Where |
|---|---|
| Who may do what | `firestore.rules`: `isSuperAdmin` looks, `mayRunPlatform` changes, `hasDoorTo` works inside one company |
| Sign-in accounts and everything that touches many records | the server: `rag_backend/platform_*.py`, under `/api/platform/` |
| Plans, states, switches, messages | the app writes them itself, so they work when the server does not |
| What the platform says to every app | `publicConfig/platform`, which anybody may read |
| What only the platform knows | `platformConfig`, `platformNotes`, `platformAuditLogs` |

- **What is done and what is logged is one step.** Where the database can, both are
  written together or not at all. A sign-in account lies elsewhere: there the log says
  first that it is being done, and then that it was.
- **Who runs the platform** is a record in `superAdmins`, which no app can write. The
  server adds and removes them, and never the last one. Whom the server names as an owner
  (`PLATFORM_OWNERS`, by email or by the uid of the account) can always become one again,
  and nobody else can block or delete them or take that away. So emptying the database
  locks nobody out, and neither does another super admin.
- **Nobody is believed about themselves.** The list of shops on somebody's own record is
  written by them, and a shop writes what lies under it. So who is in a company says its
  list of members, whose account goes with a company says the sign-in service, and whose a
  shop code is says the index. An email counts as somebody's once the mailbox was proved.
- **Two at once.** What the server changes about a person or a company is one transaction.
  Whoever comes second sees what the first one did.
- **Broken off halfway** it is finished by asking again. Opening a company carries its id
  from the form, so that asking twice opens one.
- **A plan that ends** leads somewhere: `plan.afterPlanId` is the plan a company has
  once its trial is over or its plan is cancelled. Empty keeps what it has.
- **Features of one company** are `plan.featureOverrides`: on or off, whatever holds for
  all shops (`publicConfig/platform.features`) and whatever the plan says. **Its AI** is `plan.aiRupees`.
- **An open app hears it at once.** It watches its own company, its own person and
  `publicConfig/platform`. So stopping, blocking, a break or another plan is there
  within a second, and going on again too, without signing in anew.
- **Who is blocked** cannot sign in, and what they had open closes and says why. The
  database refuses them as well, so an old app cannot go on.
- **Somebody who only looks** (`level: look`) sees every page, and no button that
  changes something. They see what a shop's admin sees, but for the digits of keys.

- **What a shop leaves behind.** An owner who deletes their account takes the whole shop
  along, by way of the server. An older app, or one without the server, deletes what the
  rules let it, and the rest shows on the Health page with a button that clears it.

## Rules to keep

- A new collection under a company goes into `SuperAdminService.companyCollections`;
  a test compares it with the rules.
- A new change on the console writes its own line in the log, in the same step, and
  gets words in `platform_log_words.dart`. A test fails without.
- Words: "company", "people", "stop". Not "tenant", "workspace", "suspend".
- What takes something away asks first and says what happens. What cannot be undone
  asks for the name.
- A number that could not be read is "?" and never 0.
- The plans that come with the app are the ones that were published last, as the website
  tells them (`seo/assets/plans.json`). They count while the database has none, and
  "Publish" writes them there. A test keeps app and website the same.

## Older apps

An app from before 1.0.48 knows nothing of the messages, the break and "the oldest app
that still works". What the database itself decides holds for it too: stopped, blocked and
the limits of a plan. Two things to know:

- When new shops start with a trial or another plan than MAX, or when sign-ups are
  closed, an older Android app cannot open a new shop. It says that it did not work, and
  not why.
- It does not know features that were opened or locked for one company, and goes on
  showing the plan of a trial that is over. The limits of the plan that comes after hold.

So: first let 1.0.48 reach the phones, then change what a new company starts with.

## What it does not do

- **No money.** A plan has a price, but nothing collects it and nothing sends a bill.
- **Nobody is written to outside the app.** A new letter from a shop stands on Home and
  in Messages. There is no mail about it.
- **No signing in as somebody.** Support works inside a company under its own name. What
  only that person can see, such as their own talk with Nova, stays theirs.
- **What was deleted forever is gone from the app**, and not from the backups, which
  Google keeps for as long as the privacy page says.
- The list of people reads every person's record once for each visit to the console.
  With ten thousand people that is ten thousand reads, less than a rupee.

## How it was checked

- **The app's tests**: all of them, more than 6,100. Among them the whole console on a
  pretend platform, on screens from 320 to 2560 wide, by day and by night, with letters of
  twice the size, and with a screen reader.
- **The rules**: 623 tests on the real rules engine. Every kind of save that the live app
  1.0.47 makes was recorded and written once more, first with the old rules and then with
  the new ones: nothing that works today is refused.
- **The server**: 2,500 tests on a pretend database that keeps to what the real one does (a
  step is written whole or not at all, and two at once meet), and the whole of it again on
  Google's own test database and sign-in service, from an empty start.
- **By hand, in the real app** with the real rules and the real server on this computer:
  a fresh start, the first company, a sign-up, stopping, blocking, a break, a letter and its
  answer, both doors, two tabs at once, deleting forever, an owner who leaves. And a
  platform of 400 shops, on which no page makes anybody wait.
- **Three reviewers** who had not written it read everything: one for safety, one for the
  pages, one for the server. What they found is repaired, and each point has a test.

Not tried: a real Android phone, and the live sign-in service, which sends the real mails.
