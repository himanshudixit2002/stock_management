# By invitation, free for everyone, and every feature with a switch

26 December 2026.

## Why

The owner said: "for now we are giving founding member program, replace that to invite only
program till I remove that, then subscription based. Now show in UI to free for everyone,
all features." And then: "make sure everything smoother and in best UI and logics and best
presentable, and sync super admin and main app and shops properly, and for now don't mention
any plan, everything should be disable and controllable from super admin."

So there are two times:

| | Who can open a shop | What it costs |
|---|---|---|
| **Now** | Shops with an invitation | Nothing. Every feature, for everyone |
| **Later**, when the owner says so | Anybody | What their plan costs, as before |

Two switches in super admin (Settings) lead from the one to the other. Neither needs a
release.

## What was there

- The offer for the first shops: a line on the sign-up page, "one of the first 1000", a
  counter that nobody counted. It gave nothing that a shop did not get anyway.
- Sign-ups were open or closed. Nothing in between.
- Every shop was on the biggest plan, for ₹0, beside a price that was struck out. The
  website told what it will cost later on nine pages.

## What others say

Mostly founders and companies about themselves, so take it as a hint and not as proof.

- [Eight months by invitation](https://www.indiehackers.com/post/i-launched-invite-only-for-8-months-here-s-why-i-like-it-3bda7e6986):
  it keeps the group small enough to listen to everybody. That is a reason for doing it.
- [An open door or an invitation](https://www.indiehackers.com/post/invite-only-vs-anyone-can-sign-up-7b990275ba):
  being hard to get helps only whoever is talked about already. A small app that hides behind
  a code just loses people. So whoever comes without one has to find a way to ask, on the
  same page.
- [Superhuman](https://www.producthunt.com/stories/how-to-launch-without-launching-advice-from-the-founder-of-superhuman)
  let in as many as it could look after, and dropped the list later.
- **Google Play** wants a way in for its reviewers that
  [always works](https://support.google.com/googleplay/android-developer/answer/15748846):
  a test account, under App content, App access. An invitation that is used up does not do.
- **"Free" in India**: the
  [guidelines on misleading advertisements](https://pib.gov.in/PressReleasePage.aspx?PRID=1832906)
  allow the word only when nobody pays anything but unavoidable costs. So nowhere it says
  "for ever", and the one limit there is (Nova, each month) is told on the price page.
- **A switch has to cover every part**, not only the screen
  ([VWO](https://vwo.com/blog/feature-flag-best-practices/),
  [Statsig](https://statsig.com/perspectives/killswitches-emergency-controls)), and
  [each change of it belongs in a log](https://www.getunleash.io/blog/feature-flag-security-best-practices).
- **What was said for one shop goes before what holds for all**
  ([a control plane for flags](https://dev.to/therizwansaleem/building-a-feature-flag-control-plane-for-modern-web-apps-5anj)).
  So something can be off for everybody and on for the one shop that tries it.
- **The app asks for the feature and never for the plan**
  ([WorkOS](https://workos.com/blog/entitlements),
  [Salable](https://dev.to/salable/your-pricing-will-change-your-code-shouldnt-2dk)). Then a
  plan can come and go without a change in any page.
- **Hide what nobody can use, and explain it to whoever gets there all the same**
  ([hidden or disabled](https://smart-interface-design-patterns.com/articles/hidden-vs-disabled/),
  [inactive buttons](https://www.uxtigers.com/post/inactive-buttons)).
- **One field for a code**, which writes the groups by itself and takes what is pasted
  ([Chrome](https://developer.chrome.com/docs/modern-web-guidance/guides/forms/sms-otp-form?hl=en),
  [Twilio](https://www.twilio.com/en-us/blog/developers/best-practices/otp-input-forms-html)).
- **Shops in India are won face to face**, and everybody there knows a QR code
  ([YourStory](https://yourstory.com/2020/08/phonepe-digitise-25million-small-merchants-india),
  [Open](https://openthemagazine.com/business/kirana-goes-formal-how-70-crore-qr-codes-are-rewriting-indias-retail-economy)).

## What it is

### An invitation

A code of eight letters and digits, "KX7M 2QPA", without the ones people mix up. It has a
name (whom it is for), a number of shops that can come with it (mostly 1, or more for a
market or a class), and a last day.

- **Making one**: super admin, "Invite a shop". Then "Send on WhatsApp": the message has the
  link, the code for the Android app, and that it is free. Or a QR code, for whoever stands
  in the shop: they point the camera of their phone at it.
- **The link** opens the sign-up with the code already in it and looked at. When it is for one
  shop, the name on it hangs over the door of the shop on that page already, and nobody has to
  type it.
- **Without a link** the sign-up asks for the code first, and for nothing else. It is typed on
  the ticket itself, in the two groups it is written in, and looked at as soon as it is
  complete. A link or a whole message can be pasted. Whoever has none asks for one there: on
  WhatsApp when super admin has a phone number, else by email.
- **What does not count** says why: used, too old, taken back, not known. "If that was you,
  sign in below", because many tap the link of the first day whenever they want to open the
  app.
- **The page Invitations** shows who was invited, who came, and takes one back.

Whoever has a shop here opens the next one without an invitation. Helpers come with a key,
as before. Super admin can open a company for somebody without one.

### Free for everyone

No plan locks or limits anything, and nobody sees a price: not in the app, not from Nova, not
on the website. What was set for one company alone still holds, so that there is a way to
stop somebody who does harm.

**No word of plans.** While it is so, not even super admin speaks of them: no page, no column,
no filter, no chip, no trial. The one place is Settings, "What it costs": the switch, and
behind it "Get the plans ready" for whoever wants to prepare them. On the day the switch goes
off, all of it is there again, and every company has the plan that stands on its record, at
once, also in an app that is open. Before that, super admin says how many shops will lose
something. What was done with plans before stays in the log.

**There is still nothing that collects money.** A plan has a price, and no bill is sent.

### Every feature has a switch

Super admin has a page **Features**: every page of the app, every helper in it (Nova, her
voice, bills from photos, Chiku, the setup talk), and what stands around the pages (the bell,
the list "For today", the evening message and the tile on an Android phone), with a switch for
all shops, and a menu for a whole part such as Billing at once. Only Home, the products and the
settings have none: they are the app.

- **Off** asks first. Then it goes from the menus of every open shop, in less than a second.
  Whoever is on such a page can finish: what they have typed would be gone. Whoever gets there
  later, by a button on another page or an old address, reads "Switched off for now. What you
  saved is safe." Nova and Chiku say the same, and Nova does not do it either.
- **No button leads to a closed page.** "Damaged or lost" on a product, "Put on the list" under
  a low shelf or a line in "For today" goes together with the page behind it. What a shop has
  only taken out of its own menus is still there, and such a button stays.
- **What cannot do without another one goes with it**: the supplier report with the suppliers,
  bills from photos with "Goods came in", the evening message with "Close the day". Its own
  switch stays as it is, and super admin says why it is off.
- **One shop another way**: always on or always off, whatever holds for all. On the page of the
  feature, on the page of the shop, or for many shops at once from the list of companies.
- **What a shop has saved can always be looked at.** A single bill or order still opens. Only
  the lists and the forms are shut.
- **What was begun can be finished**: a bill that was put down, a delivery that waits for its
  prices, goods that lie there for the van of a supplier. And a bill or a delivery that the
  server did not take can always be settled: only this phone knows of it, so for that the page
  opens in any case, and "For today" says so.
- **The AI** has one switch above all of that. It goes for everybody, because it is about what
  Google costs, and the apps hide what would not answer.
- Limits (people, products, bills, orders, AI) are for one shop alone while no plan counts.

### Super admin and the shops stay in step

| What changes in super admin | What an open shop does |
|---|---|
| A feature, for all or for it alone, or the AI | The menus change at once |
| A limit | The next thing that is too much is refused, with the number |
| Stopped, started | It shuts and says why, and opens by itself |
| A break, how to reach us, a message | There at once |

The other way round super admin counts a shop again ten seconds after it has made something or
somebody has come into it, and asks the server anew every five minutes for what only the server
knows (who used the app, what the AI cost). Nobody has to press "Count again".

## Ways it could have been built

1. **Only other words in the old line on the sign-up page.** An hour of work, and a lie:
   everybody could still come in.
2. **The server looks at the code and opens the shop.** Then nobody can sign up while the
   server is down, and opening a shop would be the one thing the app does not do itself.
3. **The database looks at it** (chosen). A shop and a place on its invitation are written in
   one step, and the rules take both or neither. Old apps cannot go around it.

And for "free": putting every shop on the biggest plan would have done today. But then the
plan each shop had before would be forgotten, and the way back would be handwork. One switch
that every part asks leaves the records alone.

## How it works

| What | Where |
|---|---|
| The switches | `publicConfig/platform`: `signups.open`, `signups.byInvitation`, `freeForAll`, `features.{id}`, `ai.on` |
| The same for one shop | `plan.featureOverrides.{id}`, `plan.limitOverrides` on the company |
| The invitations | `invitations/{code}` |
| Which one a shop came with | `invitation` on the company, which nobody can change |
| Whether somebody may, and all of it in one step | `ShopOpening` in the app |
| Who holds to it | `firestore.rules`: `comesInvited`, `takesPlace`, `hasShopHere`, `isFreeForAll` |
| The server | `plan_limits.free_for_all`, `plan_limits.closed` |
| Who has a feature | `CompanyPlan.allowsFeature` in the app: own word, then all shops, then the plan |
| The door in front of a page | `FeatureDoor`, put there by the router (`FeatureMap.ofRoute`) |
| Whether a button has somewhere to lead to | `pageIsOpen(context, route)` |
| What was begun, and what is stuck on this phone | `goesOn`, `somethingIsStuck` |
| What goes with what | `FeatureMap.needs` |
| The website | `seo/program.mjs`, made when the site is built |

- **Nothing written counts as "yes" for both.** The app, the rules, the server and the website
  each read it for themselves, and `test/config/program_test.dart` holds them together.
- **"By invitation" is stored as "not open, but with an invitation".** The app of 1.0.48 knows
  only the first half. So it says that new people should write to us, and shows no form that
  cannot work.
- **A sign-up is one step now**: the shop, the record of its owner and the place on the
  invitation. It used to be three, and one that broke off in the middle left a shop without an
  owner behind. For somebody who has an account already it is two, because the rules ask for the
  record of the shop first. When the line drops between them, the second try finds the shop by
  their invitation and goes on with it. When the database says no, the new account is taken away again, so that the
  email is free for the next try.
- **A code can be read by whoever has it**, before they have an account. So nothing stands on
  an invitation that they may not see. Nobody can list them.
- **A save may look at ten other records**, and support, who come in through a door, need the
  most of them. So the rules ask whose shop it is before anything else, then for the limit of
  its plan, and only when that is full whether everything is free. Asked the other way round,
  support could add nothing to a shop any more on the day the plans count.
- **A switch for a feature is a field of its own**, so two people can turn two of them at the
  same moment. Off is stored as `false`, and on is no field at all.
- **The database does not hold to these switches.** They are for the apps and the server: they
  take a page away, they are no lock against somebody who writes to the database with a tool
  of their own. What such a person may do in their own shop is what the rules say.

## Rules to keep

- A page that leads to the sign-up says that one needs an invitation, as long as one does.
  On the website that is `inviteLine`.
- No page writes "free" by hand: `FREE_FOR_ALL` in `seo/program.mjs`, `freeForAll` in the app.
  Both ways have to read well, because the other one comes back. "With every feature" only
  while none is switched off (`PlatformConfig.hasEverything`).
- A page about plans in super admin asks `context.plansCount` first. A test walks through all of
  it and finds no word of a plan (`console_features_test.dart`).
- A new page gets its switch by being in `FeatureMap`. When its address does not begin with the
  one of its feature, it goes into `FeatureMap._alsoPagesOf`. A test knows the few pages that
  need none, and fails for any other (`feature_switches_test.dart`).
- Whatever helps on the way and costs something, or that somebody may not want, goes into
  `FeatureMap.helpers`. What the menus, Home or the phone show by themselves goes into
  `FeatureMap.around`.
- A button that leads to the page of another feature asks `pageIsOpen` first.
- "Suppliers" is also a choice of the shop itself. `SettingsProvider.vendorsEnabled` is both
  together; what is saved is only what the shop chose (`vendorsChosen`).
- After a switch is turned the app follows at once, **the website with its next build**.
- Words: "invitation" is the way to a shop of one's own. "Invite" and "code" are the way into
  a shop that is there already.

## What it does not do

- **Shops cannot invite other shops.** Every invitation comes from super admin.
- **There is no list of people who asked.** What they write arrives by WhatsApp or email. A
  form on the website would need a place that strangers can write to.
- **An older Android app cannot open a new shop.** 1.0.48 says "write to us" once the owner has
  chosen something under "Who can open a shop"; the ones before say that it did not work, and
  the account that was made then can sign in later and open a shop with an invitation. Nor does
  it know the switches of the features: it goes on showing them. For that there is "Oldest
  Android app" in the settings.
- **The website does not know the switches of the features.** It goes on telling of one that is
  off. For a few days that does not matter.

## How it was checked

- **The rules**: 643 tests on the real rules engine. Among the new ones two people who
  take the last place at the same moment, naming a code without taking a place, taking a place
  without opening a shop, records that somebody forged about themselves, and support that adds
  something in a shop on the day the plans count. A second pair of eyes tried to break them for
  most of an hour, with ten thousand random saves and forty people at once on seven places.
  Nobody came in without a place, and what it found is repaired.
- **The app**: its own tests, with the sign-up on screens from 320 wide, with big letters.
- **The server**: 2,557 tests, and Nova's exam.
- **The website**: built and checked both ways, with the switches on and off.
- **By hand, in the real app** with the real rules and the real server on this computer, on a
  computer and on a phone's screen: an empty platform, the first invitation, the shop that
  comes with it, somebody with the same link, somebody without one, letting everybody in while
  they look at the page, the plans that count again while an owner looks at the price, one more
  shop, and an account without a shop. And super admin beside two open shops: every switch, one
  after the other, and what the shops do seen in super admin. A switch took half a second.
- **With 1.0.49 under it.** The big clean-up of all screens came in between. These pages follow
  its sizes, its parts and its words now (`2026-12-26-one-scale-design.md`).
- **All features off at once**, in a copy: 1,400 tests of pages. Many a button was gone, and no
  page broke.
- **Read by somebody who had not written it**: 15 faults that neither tests nor clicks had
  shown, all repaired. The worst: a delivery the server had refused could not be found any more,
  and an invitation could be used up without a shop to show for it.

Not tried: a real Android phone, and a real WhatsApp message.
