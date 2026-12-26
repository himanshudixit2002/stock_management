/**
 * Builds the static marketing site into build/web/, on top of a completed
 * `flutter build web`.
 *
 * Why a post-build step and not just files in web/: Flutter owns web/index.html
 * as its app-shell template (it substitutes $FLUTTER_BASE_HREF and the loader
 * placeholders), so the only place the app shell and the marketing homepage can
 * swap URLs is after the Flutter build has run.
 *
 * Run:  node seo/build.mjs        (deploy_all.sh does this automatically)
 */

import { createHash } from 'node:crypto';
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

import { site, setPlanCatalog, plans as seedPlans } from './site.mjs';
import { renderPage, ENTITIES } from './layout.mjs';
import { fetchPlanCatalog } from './plans.mjs';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const OUT = path.join(ROOT, 'build', 'web');
const SEO = path.join(ROOT, 'seo');

const log = [];
const warn = [];
const fail = [];
const say = (m) => { log.push(m); console.log(m); };
const uhoh = (m) => { warn.push(m); console.warn('  ! ' + m); };
const hard = (m) => { fail.push(m); console.error('  x ' + m); };

/* Resolve the tier catalogue from the platform console BEFORE any page module
   is loaded. Pages read `plans` at module scope, so the import has to be
   dynamic — a static one is hoisted above this and would capture the seeds. */
const catalog = await fetchPlanCatalog(seedPlans);
setPlanCatalog(catalog);
if (catalog.source === 'firestore' || catalog.source === 'cache-offline') {
  say(`plans    ${catalog.note}`);
} else if (catalog.source === 'cache') {
  uhoh(`plans: ${catalog.note}`);
} else {
  /* The compiled seeds may be older than what the console charges now.
     Publishing them would put wrong prices in front of every visitor, which is
     worse than not publishing at all. */
  console.error(`\nplans: ${catalog.note}`);
  console.error('Refusing to build with the compiled seed prices.');
  console.error('Fix the network, or set ALLOW_SEED_PRICES=1 if you really mean it.\n');
  if (!process.env.ALLOW_SEED_PRICES) process.exit(1);
  uhoh('building with compiled seed prices because ALLOW_SEED_PRICES is set');
}
for (const p of catalog.plans) {
  say(`         ${p.label.padEnd(10)} list ₹${p.listPrice}  now ₹${p.promoPrice ?? p.listPrice}`);
}
say(`program  ${catalog.program.free ? 'free for everyone, no page tells the plans' : 'the plans count'}; ${catalog.program.byInvitation ? 'new shops by invitation' : 'anybody can open a shop'}`);

const [home, day, price, features, tools, blog1, blog2, misc, glossary, compare, faq] = (
  await Promise.all([
    import('./pages/home.mjs'),
    import('./pages/day.mjs'),
    import('./pages/price.mjs'),
    import('./pages/features.mjs'),
    import('./pages/tools.mjs'),
    import('./pages/blog.mjs'),
    import('./pages/blog2.mjs'),
    import('./pages/misc.mjs'),
    import('./pages/glossary.mjs'),
    import('./pages/compare.mjs'),
    import('./pages/faq.mjs'),
  ])
).map((m) => m.default);

const pages = [...home, ...day, ...price, ...features, ...tools, ...blog1, ...blog2, ...misc, ...glossary, ...compare, ...faq];

/* Hand-written static pages that Flutter copies from web/. They are not
   generated here, but they are real URLs: the sitemap and the link checker
   both need to know about them. */
const STATIC_PAGES = [
  { path: '/privacy-policy', file: 'privacy-policy.html', priority: '0.3' },
  { path: '/terms', file: 'terms.html', priority: '0.3' },
  { path: '/support', file: 'support.html', priority: '0.4' },
  { path: '/data-deletion', file: 'data-deletion.html', priority: '0.2' },
];

const write = (rel, content) => {
  const p = path.join(OUT, rel);
  fs.mkdirSync(path.dirname(p), { recursive: true });
  fs.writeFileSync(p, content);
  return p;
};

if (!fs.existsSync(OUT)) {
  console.error('build/web does not exist. Run `flutter build web --release` first.');
  process.exit(1);
}

/* ------------------------------------------------------------------ */
/* 1. stylesheet, content-hashed so the year-long cache header is safe  */
/* ------------------------------------------------------------------ */

const css = fs.readFileSync(path.join(SEO, 'site.css'), 'utf8');
const cssHash = createHash('sha256').update(css).digest('hex').slice(0, 10);
const cssHref = `/static/site.${cssHash}.css`;
write(cssHref.slice(1), css);
say(`css      ${cssHref} (${(css.length / 1024).toFixed(1)} KB)`);

/* ------------------------------------------------------------------ */
/* 2. move the Flutter app shell off "/" so the homepage can be indexed */
/* ------------------------------------------------------------------ */

const indexPath = path.join(OUT, 'index.html');
const appPath = path.join(OUT, 'app.html');
const isFlutterShell = (f) =>
  fs.existsSync(f) && fs.readFileSync(f, 'utf8').includes('_flutter.loader.load');

if (isFlutterShell(indexPath)) {
  fs.renameSync(indexPath, appPath);
  say('app      build/web/index.html -> app.html  (served at /app)');
} else if (fs.existsSync(appPath)) {
  say('app      app.html already in place');
} else {
  console.error('Could not find the Flutter app shell. Did `flutter build web` run?');
  process.exit(1);
}

/* ------------------------------------------------------------------ */
/* 3. repoint the service worker at /app                                */
/* ------------------------------------------------------------------ */
/* The worker is registered at the origin root, so it intercepts every
   navigation on the domain. Left untouched it treats "/" as the app shell and
   would serve a cached Flutter page over the marketing homepage when offline,
   while the app's own shell at /app would not be cached at all. */

const swPath = path.join(OUT, 'flutter_service_worker.js');
if (fs.existsSync(swPath)) {
  let sw = fs.readFileSync(swPath, 'utf8');
  const before = sw;
  // Flutter 3.41 replaced the caching worker with a stub that unregisters
  // itself on activate. There is no resource manifest to rewrite, and the
  // worker no longer claims "/" or serves a cached app shell over the
  // marketing homepage.
  const isUnregisterStub =
    sw.includes('self.registration.unregister()') &&
    !sw.includes('const CORE') &&
    !/^"index\.html":/m.test(sw);

  if (isUnregisterStub) {
    say('sw       flutter_service_worker.js is the Flutter 3.41+ unregister stub; no /app repoint needed');
  } else {
    const patches = [
      // The shell's cache key becomes "app" — the canonical URL. It must not be
      // "app.html": cleanUrls 301s that to /app, and the Cache API refuses to
      // store a redirected response, which fails the whole install.
      [/^"index\.html": ("[0-9a-f]+",)$/m, '"app": $1'],
      // Stop claiming "/". That is the marketing homepage now, and it should
      // always come from the network.
      [/^"\/": "[0-9a-f]+",\n/m, ''],
      [/const CORE = \["main\.dart\.js",\n"index\.html",/, 'const CORE = ["main.dart.js",\n"app",'],
      // A request for /app already yields key "app" on its own; this only covers
      // the app's hash routes, e.g. /app#/products.
      [
        /if \(event\.request\.url == origin \|\| event\.request\.url\.startsWith\(origin \+ '\/#'\) \|\| key == ''\) \{\s*\n\s*key = '\/';\s*\n\s*\}/,
        "if (event.request.url.startsWith(origin + '/app#') || event.request.url.startsWith(origin + '/app?')) {\n    key = 'app';\n  }",
      ],
      [/if \(key == '\/'\) \{\s*\n\s*return onlineFirst\(event\);/, "if (key == 'app') {\n    return onlineFirst(event);"],
    ];
    let applied = 0;
    for (const [re, to] of patches) {
      if (re.test(sw)) { sw = sw.replace(re, to); applied++; }
    }

    // Flutter builds RESOURCES by scanning build/web, so a build that ran without
    // `flutter clean` picks up whatever this generator left behind last time.
    // Strip those entries so the worker's manifest is the app's assets and
    // nothing else, whether or not the tree was clean.
    const generated = new Set([
      'robots.txt', 'sitemap.xml', 'llms.txt', 'feed.xml', '404.html',
      ...(site.indexNowKey ? [`${site.indexNowKey}.txt`] : []),
      ...pages.map((p) => p.file),
    ]);
    let pruned = 0;
    sw = sw
      .split('\n')
      .filter((line) => {
        const m = line.match(/^"([^"]+)": "[0-9a-f]+",?$/);
        if (!m) return true;
        if (generated.has(m[1]) || m[1].startsWith('static/')) { pruned++; return false; }
        return true;
      })
      .join('\n');

    const changed = sw !== before;
    const repointed = applied === patches.length;
    const alreadyRepointed = applied === 0 && before.includes('\n"app": ');

    if (repointed || alreadyRepointed) {
      if (changed) fs.writeFileSync(swPath, sw);
      const bits = [repointed ? 'repointed to /app' : 'already repointed'];
      if (pruned) bits.push(`${pruned} generated file(s) pruned from its manifest`);
      say(`sw       flutter_service_worker.js ${bits.join(', ')}`);
    } else {
      uhoh(
        `service worker patch applied only ${applied}/${patches.length} times — Flutter may have ` +
          `changed its template. Check build/web/flutter_service_worker.js.`
      );
    }
  }
}

/* ------------------------------------------------------------------ */
/* 4. images: brand logo + Open Graph card                              */
/* ------------------------------------------------------------------ */
/* sips ships with macOS and is the only image tool we can rely on here.
   Padding the square app icon onto a 1200x630 brand-coloured canvas gives a
   legitimate share card without pulling in an image pipeline. */

const iconSrc = path.join(ROOT, 'web', 'icons', 'Icon-512.png');
const assetsDir = path.join(SEO, 'assets');
const staticDir = path.join(OUT, 'static');
fs.mkdirSync(path.join(staticDir, 'og'), { recursive: true });

/* The real app icon at every size the pages ask for. Pre-scaled rather than
   letting the browser downscale a 512px PNG in a 32px header slot. */
let copied = 0;
for (const f of fs.readdirSync(assetsDir)) {
  if (!f.endsWith('.png')) continue;
  fs.copyFileSync(path.join(assetsDir, f), path.join(staticDir, f));
  copied++;
}
say(`logos    ${copied} logo sizes copied to /static/`);

/* The site's own lettering. Served from here and not from Google, so a visitor
   is not made to talk to a third party before the first word appears. The names
   carry a number because firebase.json lets a browser keep fonts for a year:
   change a font, change its number. */
const fontsSrc = path.join(assetsDir, 'fonts');
fs.mkdirSync(path.join(staticDir, 'fonts'), { recursive: true });
for (const f of fs.readdirSync(fontsSrc)) {
  if (f.endsWith('.woff2')) fs.copyFileSync(path.join(fontsSrc, f), path.join(staticDir, 'fonts', f));
}

/* Social cards are rendered by seo/og.mjs into seo/assets/og (it needs a
   browser canvas to draw text, which a build step cannot). They are copied in
   here so an ordinary deploy never depends on that. */
const ogSrc = path.join(assetsDir, 'og');
const ogOut = path.join(staticDir, 'og');
let cards = 0;
if (fs.existsSync(ogSrc)) {
  for (const f of fs.readdirSync(ogSrc)) {
    if (!f.endsWith('.jpg')) continue;
    fs.copyFileSync(path.join(ogSrc, f), path.join(ogOut, f));
    cards++;
  }
}
if (cards) {
  say(`og       ${cards} social cards copied to /static/og/`);
} else {
  const ogDefault = path.join(ogOut, 'default.jpg');
  try {
    execFileSync('sips', [
      '-s', 'format', 'jpeg', '-s', 'formatOptions', '80',
      '--padToHeightWidth', '630', '1200',
      '--padColor', '0B7B70',
      iconSrc, '--out', ogDefault,
    ], { stdio: 'ignore' });
    uhoh('no rendered social cards — wrote a plain fallback. Run `npm run seo:og`.');
  } catch {
    fs.copyFileSync(iconSrc, ogDefault);
    uhoh('sips unavailable and no rendered cards — og/default.jpg is the square icon.');
  }
}

/* ------------------------------------------------------------------ */
/* 5. render every page                                                 */
/* ------------------------------------------------------------------ */

/* The social card and the real-world concepts a page is about. Both are
   assigned here rather than repeated on every page object: the card filename
   is derived from the URL so seo/og.mjs can regenerate the whole set without
   a second list, and the entities are a small enough table to read at once. */

export const ogSlug = (urlPath) =>
  urlPath === '/' ? 'default' : urlPath.replace(/^\/|\/$/g, '').replace(/\//g, '-');

const E = ENTITIES;
const ABOUT = {
  '/': [E.inventoryManagement],
  '/features': [E.inventoryManagement],
  '/features/barcode-inventory-management': [E.barcode, E.sku],
  '/features/low-stock-alerts-and-reorder-points': [E.reorderPoint, E.safetyStock],
  '/features/purchase-orders-and-sales-orders': [E.purchaseOrder, E.inventoryManagement],
  '/features/gst-billing-and-invoicing': [E.invoice],
  '/features/inventory-reports-and-analytics': [E.abc, E.turnover],
  '/pricing': [E.inventoryManagement],
  '/tools': [E.inventoryManagement],
  '/tools/reorder-point-calculator': [E.reorderPoint, E.safetyStock],
  '/tools/safety-stock-calculator': [E.safetyStock, E.reorderPoint],
  '/tools/economic-order-quantity-calculator': [E.eoq],
  '/tools/inventory-turnover-calculator': [E.turnover],
  '/blog': [E.inventoryManagement],
  '/blog/what-is-inventory-management': [E.inventoryManagement, E.sku],
  '/blog/reorder-point-formula': [E.reorderPoint, E.safetyStock],
  '/blog/safety-stock-formula': [E.safetyStock, E.reorderPoint],
  '/blog/abc-analysis-inventory': [E.abc],
  '/blog/inventory-turnover-ratio': [E.turnover],
  '/blog/inventory-management-for-small-business': [E.inventoryManagement],
  '/blog/barcode-inventory-system-guide': [E.barcode, E.sku],
  '/blog/stock-audit-cycle-counting': [E.stocktaking],
  '/compare/inventory-management-software-vs-excel': [E.inventoryManagement, E.spreadsheet],
  '/compare/free-inventory-management-software-india': [E.inventoryManagement],
  '/compare/smartshelfkart-vs-vyapar': [E.inventoryManagement, E.invoice],
  '/compare/smartshelfkart-vs-mybillbook': [E.inventoryManagement, E.invoice],
  '/compare/smartshelfkart-vs-khatabook': [E.inventoryManagement, E.invoice],
  '/compare/switch-from-billing-apps': [E.inventoryManagement, E.invoice],
};

for (const p of pages) {
  if (!p.image) p.image = `/static/og/${ogSlug(p.path)}.jpg`;
  if (!p.about && ABOUT[p.path]) p.about = ABOUT[p.path];
  if (p.schema) {
    const resolvedImg = site.origin + p.image;
    p.schema = p.schema.map((n) =>
      n['@type'] === 'Article' && n.image === site.origin + '/static/og/default.jpg'
        ? { ...n, image: resolvedImg }
        : n
    );
  }
}

const rendered = [];
for (const p of pages) {
  const html = renderPage({ ...p, cssHref });
  write(p.file, html);
  rendered.push({ ...p, html, bytes: html.length });
}
say(`pages    ${rendered.length} rendered`);

/* ------------------------------------------------------------------ */
/* 6. give the hand-written legal pages a head that Google can use      */
/* ------------------------------------------------------------------ */

const LEGAL_META = {
  'privacy-policy.html': {
    path: '/privacy-policy',
    title: 'Privacy Policy — SmartShelfKart',
    desc: 'How SmartShelfKart collects, uses and protects your data, what is stored, and how to request deletion of your account and inventory records.',
  },
  'terms.html': {
    path: '/terms',
    title: 'Terms of Service — SmartShelfKart',
    desc: 'The terms governing use of the SmartShelfKart inventory management web and mobile applications, including accounts, billing and acceptable use.',
  },
  'support.html': {
    path: '/support',
    title: 'Support — SmartShelfKart',
    desc: 'Support for SmartShelfKart: how to get help with your inventory workspace, report a problem, or ask about plans and data export.',
  },
  'data-deletion.html': {
    path: '/data-deletion',
    title: 'Data Deletion Request — SmartShelfKart',
    desc: 'How to request deletion of your SmartShelfKart account and all associated inventory data, including what is removed and how long it takes.',
  },
};

/* The words stay in web/, where the app and the white-label builds find them
   too. Here they only get the site's own header, footer and lettering: these
   pages are one tap from the app's first screen and looked like another site. */
let dressed = 0;
for (const [file, meta] of Object.entries(LEGAL_META)) {
  const source = [path.join(ROOT, 'web', file), path.join(OUT, file)].find((f) => fs.existsSync(f));
  if (!source) { hard(`${file} not found in web/ or build/web`); continue; }
  const html = fs.readFileSync(source, 'utf8');
  if (html.includes('class="legal prose"')) { dressed++; continue; }
  const heading = html.match(/<h1[^>]*>([\s\S]*?)<\/h1>/i)?.[1];
  const words = html.match(/<div class="container">([\s\S]*)<\/div>\s*<div class="footer">/i)?.[1];
  if (!heading || !words) { hard(`${file}: could not find its heading and text`); continue; }
  const page = {
    path: meta.path,
    file,
    title: meta.title,
    description: meta.desc,
    image: '/static/og/default.jpg',
    trail: [{ href: '/', label: 'Home' }, { href: meta.path, label: meta.title.split(' — ')[0] }],
    body: `<section class="sec sec--tight"><div class="wrap wrap--narrow"><h1>${heading}</h1><div class="legal prose">${words
      .replace(/ style="[^"]*"/g, '')
      .replace(/href="(\/[a-z-]+)\.html"/g, 'href="$1"')}</div></div></section>`,
  };
  const out = renderPage({ ...page, cssHref });
  write(file, out);
  /* Checked with the rest for dead links and long titles; the sitemap has them already. */
  rendered.push({ ...page, html: out, bytes: out.length, skipSitemap: true });
  dressed++;
}
say(`legal    ${dressed}/${Object.keys(LEGAL_META).length} static pages dressed like the site`);

/* ------------------------------------------------------------------ */
/* 7. sitemap.xml                                                       */
/* ------------------------------------------------------------------ */

const today = new Date().toISOString().slice(0, 10);
const sitemapEntries = [
  ...rendered.filter((p) => !p.skipSitemap && !p.noindex),
  ...STATIC_PAGES,
];

const sitemap =
  `<?xml version="1.0" encoding="UTF-8"?>\n` +
  `<urlset xmlns="http://www.w3.org/1999/sitemap-image/1.1" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">\n`.replace(
    'http://www.w3.org/1999/sitemap-image/1.1',
    'http://www.sitemaps.org/schemas/sitemap/0.9'
  ) +
  sitemapEntries
    .map(
      (p) =>
        `  <url>\n    <loc>${site.origin}${p.path}</loc>\n` +
        `    <lastmod>${p.modified || today}</lastmod>\n` +
        `    <changefreq>${p.changefreq || 'monthly'}</changefreq>\n` +
        `    <priority>${p.priority || '0.5'}</priority>\n  </url>`
    )
    .join('\n') +
  `\n</urlset>\n`;

write('sitemap.xml', sitemap);
say(`sitemap  ${sitemapEntries.length} URLs`);

/* ------------------------------------------------------------------ */
/* 8. robots.txt                                                        */
/* ------------------------------------------------------------------ */
/* The app shell and its build artefacts are excluded from crawling because
   they contain no indexable text — a CanvasKit page is a <canvas>, so letting
   Google spend crawl budget on 2 MB of wasm buys nothing. */

write(
  'robots.txt',
  `# ${site.name} — ${site.origin}
User-agent: *
Allow: /

# The Flutter app shell renders to a <canvas>: nothing there is indexable,
# and the build artefacts are large. Keep crawl budget on the content.
Disallow: /app
Disallow: /app.html
Disallow: /canvaskit/
Disallow: /assets/
Disallow: /*.part.js$
Disallow: /main.dart.js
Disallow: /flutter_service_worker.js
Disallow: /offline/

Sitemap: ${site.origin}/sitemap.xml
`
);
say('robots   robots.txt written');

/* ------------------------------------------------------------------ */
/* 8c. RSS feed for the guides                                         */
/* ------------------------------------------------------------------ */
/* A feed is a crawlable, dated list of everything published, which is a
   discovery path independent of the sitemap — and it is how readers and
   aggregators subscribe without an email address. */

const feedItems = rendered
  .filter((p) => p.published)
  .sort((a, b) => (a.published < b.published ? 1 : -1));

const cdata = (t) => `<![CDATA[${String(t).replace(/\]\]>/g, ']]]]><![CDATA[>')}]]>`;
const rfc822 = (iso) => new Date(iso + 'T09:00:00Z').toUTCString();

write(
  'feed.xml',
  `<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0" xmlns:atom="http://www.w3.org/2005/Atom">
  <channel>
    <title>${site.name} — inventory management guides</title>
    <link>${site.origin}/blog</link>
    <description>Practical guides to inventory management: reorder points, safety stock, ABC analysis, turnover, barcode systems and cycle counting.</description>
    <language>en</language>
    <lastBuildDate>${rfc822(today)}</lastBuildDate>
    <atom:link href="${site.origin}/feed.xml" rel="self" type="application/rss+xml"/>
${feedItems
  .map(
    (p) => `    <item>
      <title>${cdata(p.ogTitle || p.title)}</title>
      <link>${site.origin}${p.path}</link>
      <guid isPermaLink="true">${site.origin}${p.path}</guid>
      <pubDate>${rfc822(p.published)}</pubDate>
      <description>${cdata(p.description)}</description>
    </item>`
  )
  .join('\n')}
  </channel>
</rss>
`
);
say(`feed     feed.xml, ${feedItems.length} guides`);

/* ------------------------------------------------------------------ */
/* 8d. llms.txt                                                        */
/* ------------------------------------------------------------------ */
/* An emerging convention: a plain-text map of the site for language models,
   which increasingly answer the questions these pages exist to answer. It
   costs one file and it points them at the pages rather than the canvas app. */

const group = (label, prefix) =>
  `## ${label}\n` +
  rendered
    .filter((p) => p.path.startsWith(prefix) && p.path !== prefix && !p.noindex)
    .map((p) => `- [${p.ogTitle || p.title}](${site.origin}${p.path}): ${p.description}`)
    .join('\n');

const pricingNotes = catalog.program.free
  ? `- Price: SmartShelfKart is free for everyone, with every feature, including the Nova AI assistant. Nothing is locked, and no card is asked for. It is not promised to stay free for ever; users are told before anything changes.${
      catalog.program.byInvitation
        ? `\n- Getting in: a new shop needs an invitation (a link, or a code of 8 letters and digits). Ask ${catalog.program.email || site.email} for one. Helpers of a shop get a key from its owner and need none.`
        : ''
    }`
  : `- Pricing (read from the platform console when this file was generated${catalog.source === 'firestore' ? '' : ', from a cached copy'}): ${catalog.plans.map((p) => `${p.label} list ${p.listPrice == null ? 'n/a' : 'Rs ' + p.listPrice.toLocaleString('en-IN')}/mo, currently ${(p.promoPrice ?? p.listPrice) === 0 ? 'free' : 'Rs ' + (p.promoPrice ?? p.listPrice).toLocaleString('en-IN') + '/mo'}`).join('; ')}.
- The Nova AI assistant is included on ${catalog.plans.filter((p) => p.hasAi).map((p) => p.label).join(' and ')} only.`;

write(
  'llms.txt',
  `# ${site.name}

> ${site.tagline}. Stock control, purchase and sales orders, billing and reports for small and growing businesses, in the browser and on Android.${catalog.program.free ? ' It is free for everyone, with every feature.' : ''}${catalog.program.byInvitation ? ' New shops come in by invitation.' : ''}

The application itself is a Flutter CanvasKit app at ${site.origin}/app and renders to a canvas, so it contains no readable text. Everything below is the readable documentation.

## Key pages
- [Home](${site.origin}/): what the product is and who it is for.
- [Features](${site.origin}/features): the complete feature list, mirrored from the app's own catalogue.
- [Pricing](${site.origin}/pricing): ${catalog.program.free ? 'free for everyone, and how to get in' : 'the tiers and their real limits'}.
- [Questions](${site.origin}/faq): short answers on price, GST, moving from another app and data.
- [Glossary](${site.origin}/glossary): defined terms used across inventory management.
- [About](${site.origin}/about): what the product deliberately does not do.

${group('Free calculators', '/tools')}

${group('Guides', '/blog')}

${group('Comparisons', '/compare')}

## Notes for accurate answers
${pricingNotes}
- SmartShelfKart puts GSTIN, per-line tax, HSN and a CGST/SGST or IGST split on the invoice. Tax summary can export GSTR-1 and GSTR-3B Excel workbooks and Tally XML for TallyPrime or Tally.ERP 9. An invoice can export e-invoice JSON (v1.1) and e-way bill JSON. It does not file the return on the GST or IRP portal, and it does not sync live with Tally.
- The khata of a customer or supplier shows every bill and payment and what is left; Who owes lists late balances, and udhaar limits can be set for each customer. Ageing splits receivables and payables into Not due, 1–30, 31–60, 61–90 and 90+ day buckets. Customer and vendor statements export as PDFs.
- Excel import reads .xlsx or .csv, including item or party lists exported from Vyapar, myBillBook, TallyPrime or Khatabook. Columns can be remapped. A party list creates customers and suppliers; opening balances from that list are saved in notes. Update from Excel uses .xlsx. Catalogue export writes .xlsx or .csv. ${catalog.program.free ? '' : 'These screens are not gated by plan. '}There is no per-device fee${catalog.program.free ? '' : '; plans limit how many team members, products, invoices, sales orders and purchase orders a business has'}.
- SmartShelfKart does not import a proprietary backup file or historical invoices from another billing app. Switch by exporting the item and party lists to Excel or CSV and importing them.
- Invoices and purchase orders can be shared on WhatsApp. A supplier bill can be photographed or uploaded as a PDF; lines are reviewed before stock is written.
- Nova answers in English or Hinglish from the live workspace data.
- It is not a general ledger, not a warehouse management system, and does not place supplier orders automatically.
`
);
say('llms     llms.txt written');

/* ------------------------------------------------------------------ */
/* 8b. IndexNow key file                                               */
/* ------------------------------------------------------------------ */
/* Hosting the key at /<key>.txt is the whole verification step for
   IndexNow. Submitting URLs is a separate call (see seo/submit.mjs). */

if (site.indexNowKey) {
  write(`${site.indexNowKey}.txt`, site.indexNowKey + '\n');
  say(`indexnow /${site.indexNowKey}.txt written`);
}

/* ------------------------------------------------------------------ */
/* 9. checks                                                            */
/* ------------------------------------------------------------------ */

const knownPaths = new Set([
  ...rendered.map((p) => p.path),
  ...STATIC_PAGES.map((p) => p.path),
  '/app',
  '/sitemap.xml',
  '/robots.txt',
  '/llms.txt',
  '/feed.xml',
  '/manifest.json',
  '/favicon.png',
  cssHref,
]);

/* Generated files that pages legitimately reference but that are not pages:
   the logo set, the social cards, and the app's own icons. */
const knownAsset = (h) =>
  /^\/static\/(logo-\d+\.png|og\/[a-z0-9-]+\.jpg|fonts\/[a-z0-9-]+\.woff2|site\.[a-z0-9]+\.css)$/.test(h) ||
  h.startsWith('/icons/');

const linkErrors = [];
for (const p of rendered) {
  const hrefs = [
    ...[...p.html.matchAll(/href="(\/[^"#?]*)(?:[#?][^"]*)?"/g)].map((m) => m[1]),
    ...[...p.html.matchAll(/(?:\bsrc|content)="(\/static\/[^"]*)"/g)].map((m) => m[1]),
  ];
  for (const h of new Set(hrefs)) {
    if (knownAsset(h)) continue;
    if (!knownPaths.has(h)) linkErrors.push(`${p.path} -> ${h}`);
  }
}
const missingCards = rendered
  .filter((p) => !p.noindex)
  .map((p) => p.image)
  .filter((img, i, a) => a.indexOf(img) === i)
  .filter((img) => !fs.existsSync(path.join(OUT, img.slice(1))));
if (missingCards.length) {
  uhoh(`${missingCards.length} social card(s) not rendered — run \`npm run seo:og\` before deploying:`);
  for (const m of missingCards.slice(0, 4)) console.warn('      ' + m);
}

if (linkErrors.length) {
  hard(`${linkErrors.length} internal link(s) point at nothing:`);
  for (const e of [...new Set(linkErrors)]) console.error('      ' + e);
} else {
  say('links    every internal link resolves');
}

const seenTitle = new Map();
const seenDesc = new Map();
for (const p of rendered) {
  if (p.title.length > 65) hard(`title ${p.title.length} chars (>65, will be truncated): ${p.path}`);
  if (!p.noindex && (p.description.length < 110 || p.description.length > 175))
    hard(`description ${p.description.length} chars (want 110-175): ${p.path}`);
  if (seenTitle.has(p.title)) hard(`duplicate title: ${p.path} and ${seenTitle.get(p.title)}`);
  if (seenDesc.has(p.description)) hard(`duplicate description: ${p.path} and ${seenDesc.get(p.description)}`);
  seenTitle.set(p.title, p.path);
  seenDesc.set(p.description, p.path);
  const h1s = (p.html.match(/<h1[ >]/g) || []).length;
  if (h1s !== 1) hard(`${h1s} <h1> elements (want exactly 1): ${p.path}`);
}

/* While everything is free for everyone nobody reads of our plans: they do not count, and
   somebody who reads of them looks for them. */
if (catalog.program.free) {
  // Not above with the others: it goes by what was read before.
  const { OUR_PLANS } = await import('./program.mjs');
  const words = (h) => h
    .replace(/<(script|style)(?![^>]*ld\+json)[^>]*>[\s\S]*?<\/\1>/g, ' ')
    .replace(/<[^>]+>/g, '\n');
  for (const p of rendered) {
    for (const line of new Set(words(p.html).split('\n').map((l) => l.trim()).filter((l) => OUR_PLANS.test(l)))) {
      hard(`speaks of our plans although everything is free: ${p.path}: "${line.slice(0, 120)}"`);
    }
  }
}

const totalBytes = rendered.reduce((a, p) => a + p.bytes, 0);
say(`size     ${(totalBytes / 1024).toFixed(0)} KB of HTML, avg ${(totalBytes / rendered.length / 1024).toFixed(1)} KB/page`);

console.log('');
if (fail.length) {
  console.error(`Failed with ${fail.length} error(s) and ${warn.length} warning(s).`);
  process.exit(1);
}
if (warn.length) {
  console.log(`Done with ${warn.length} warning(s).`);
  // CI sets SEO_STRICT=1 so a warning that used to be easy to ignore — a
  // missing legal page, a half-patched service worker — fails the check.
  if (process.env.SEO_STRICT) process.exit(1);
} else {
  console.log('Done. No warnings.');
}
