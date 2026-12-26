# The marketing site

`smartshelfkart.com` runs a Flutter **CanvasKit** app. Every heading and
paragraph the app draws is a pixel painted into a `<canvas>`, so Googlebot's
renderer finds no text nodes and nothing to index. Before this directory
existed, the entire indexable content of the domain was a `<title>`, one meta
description and a two-line splash — which is why the site did not rank, and
could not rank, for anything at all including its own brand name.

The app cannot be made crawlable without abandoning CanvasKit. So the marketing
site is a separate, hand-authored, static HTML site sharing the domain:

```
/                    static marketing homepage   <- indexable
/features, /pricing, /tools/*, /blog/*, /compare/*
/privacy-policy, /terms, /support, /data-deletion
/app                 the Flutter app shell       <- Disallow in robots.txt
```

## Running it

```bash
flutter build web --release   # must run first
node seo/build.mjs            # or: npm run seo
```

`deploy_all.sh` does both in order. **Deploying without `seo/build.mjs`
publishes a site with no indexable content at all** — `build/web/index.html`
would still be the Flutter shell.

## The look

`shop.mjs` holds the toy shop on the first page: the elephant, the goods and the
script. The app draws the same toys from the same path text in
`lib/widgets/brand/`. The lettering is Anek, served from `assets/fonts`; give a
font file a new number when it changes, because browsers keep it for a year.
Keep the first page short: what needs explaining has a page of its own.

## What the generator does

1. Content-hashes `site.css` into `/static/site.<hash>.css` (safe to cache for
   a year, which is what `firebase.json` does).
2. Moves the Flutter shell from `index.html` to `app.html`, so the crawlable
   homepage can own `/`. `cleanUrls` then serves it at `/app`.
3. Repoints `flutter_service_worker.js` at `/app` when the build still emits
   Flutter's older caching worker: its cache key becomes `app` (not `app.html`,
   which `cleanUrls` 301s — and the Cache API refuses to store a redirected
   response, which would fail the whole install), it stops claiming `/`, and
   generated files are pruned from its manifest so the output is identical
   whether or not `flutter clean` ran. Flutter 3.41+ emits a stub that only
   unregisters itself; that file is left unchanged because it no longer caches
   `/` or the app shell.
4. Renders every page from `pages/*.mjs` through `layout.mjs`.
5. Dresses the four hand-written pages of `web/` (support, privacy policy, terms,
   data deletion) like the rest of the site. Their words stay in `web/*.html`,
   where the white-label builds use them as they are.
6. Writes `sitemap.xml` and `robots.txt`.
7. Checks: every internal link resolves, titles are under 65 chars,
   descriptions are 110–175, no duplicate titles or descriptions, exactly one
   `<h1>` per page. Link, title, description and heading failures fail the
   build. Other warnings stay warnings locally; CI sets `SEO_STRICT=1` so they
   fail the pull request as well.

## Layout

| File | Purpose |
| --- | --- |
| `site.mjs` | Brand, nav, feature catalogue, and the live bindings the plan catalogue is written into. Features mirror `lib/config/feature_map.dart`. |
| `plans.mjs` | Reads the tier catalogue and the two switches of the platform from Firestore, plus every helper that turns plans into copy. |
| `program.mjs` | What the two switches mean in words: free for everyone, and by invitation. |
| `layout.mjs` | HTML shell, header, footer, JSON-LD graph, breadcrumbs. |
| `blocks.mjs` | Reusable sections: cards, tables, FAQ, CTA, schema helpers. |
| `site.css` | The whole stylesheet. The lettering is Anek, served from `/static/fonts/` and not from Google. |
| `shop.mjs`, `toys.mjs` | The shop to play with on the first page, the elephant and the goods, as SVG. The app draws the same ones in `lib/widgets/brand/`. |
| `scenes.mjs` | The pictures of the day page. The page of each feature opens with one of them. |
| `pages/*.mjs` | Page content. Each exports an array of page objects. `day.mjs` is `/features`, `price.mjs` is `/pricing`. |
| `build.mjs` | The generator. |

## Adding a page

Add a page object to one of `pages/*.mjs`:

```js
{
  path: '/tools/abc-calculator',        // canonical URL
  file: 'tools/abc-calculator.html',    // where it lands in build/web
  title: '…',                           // < 65 chars
  description: '…',                     // 110–175 chars
  trail: [{href:'/',label:'Home'}, …],  // breadcrumbs, visible + schema
  schema: [faqLd(faqs)],                // extra JSON-LD nodes
  scene: 'day',                         // optional: opens with a coloured scene, header on it
  body: '…',
}
```

Then link to it from somewhere — the build fails its link check if a page links
to nothing, but it will not tell you about a page nothing links to.

## Pricing comes from the platform console, not from the code

`plans/{id}` and `publicConfig/platform` are world-readable in `firestore.rules`
("a price list is public information, and the signed-out register screen needs
it"), so `seo/plans.mjs` reads them over plain REST with the web API key — no
service account.

This is not optional tidiness. The constants in
`PlanCatalog.seedDefaults` are only a seed; the console had since moved every
tier to a tenth of them, and the site spent its first day quoting ₹999–₹9,999
against a real ₹99–₹999. The same drift had the AI assistant listed as MAX-only
when the console had already unlocked it on Pro.

Since 1.0.48 the seeds are the plans that were published last, and
`test/config/plans_on_the_website_test.dart` keeps them the same as the
committed snapshot. On a database with no plans in it the app goes by them, and
so does this build.

So: **no page writes a price, a tier name, or which tiers include a feature by
hand.** Everything routes through the helpers in `plans.mjs` —
`priceLabel`, `listLabel`, `listPriceRange`, `aiTiers`, `nonAiTiers`. Change a tier in the console, rebuild, and every sentence follows.

Resolution order is Firestore → `seo/assets/plans.json` (the last successful
fetch, committed) → the compiled seeds. **The seed path fails the build**, because
publishing old prices is worse than not publishing;
override with `ALLOW_SEED_PRICES=1` only if you mean it.

`build.mjs` therefore imports the page modules *dynamically*, after the
catalogue resolves — pages read `plans` at module scope, and a static import
would be hoisted above the fetch and capture the seeds.

### Free for everyone, and by invitation

Two switches in super admin (Settings) decide what the pages say, and
`program.mjs` puts them into words:

- **Free for everyone** (`freeForAll`): no page speaks of plans, limits or later
  prices, and `/pricing` is another page altogether. Off, every sentence about
  the plans is there again, from the live catalogue. Both ways are kept.
- **By invitation** (`signups.byInvitation`): wherever a button leads to the
  sign-up, it says that one needs an invitation and how to ask for one: on
  WhatsApp when super admin has a phone number under "How shops reach you", and
  else by email.

A field that is missing counts as "yes" for both, as in the app and in
`firestore.rules`; `test/config/program_test.dart` holds them together. When the
switches cannot be read, the build says so and takes the ones in the committed
snapshot.

The pages are made when the site is built. **After one of the switches is turned
in super admin the app follows at once, and the website with the next build.**

"Free" is only written while nobody pays anything, and never "for ever": nobody
has promised that. In India the consumer authority also asks for it (Guidelines
for Prevention of Misleading Advertisements, 2022, on free claims).

## Rules for content here

- **Never claim a feature the app does not have.** `site.mjs` mirrors
  `feature_map.dart`, and the tiers come live from the console, for exactly
  this reason. The
  GST pages say plainly what is *not* supported (the product does not file
  the return on the GST or IRP portal) because discovering that in the last
  week of a quarter is worse than reading it here.
- **Never say more than the app does.** The limits on bills and orders count
  everything ever made, not one month, so no page says "a month" for them. If
  the app learns to count by month, change the pages with it.
- **Never quote a price the product does not charge.** Every tier is at ₹0
  during launch; the list price is shown struck through.
- Prices, limits and which tiers unlock the AI assistant are read from the
  console at build time — never edit them here. The feature count and the
  feature groups are mirrored from Dart; if you change those, change them here.
