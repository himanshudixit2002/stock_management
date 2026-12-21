import { site, plans } from '../site.mjs';
import {
  rupees, allFree, listPriceRange, listLabel, shortLabel, aiTiers, nonAiTiers,
} from '../plans.mjs';
import { faqLd } from '../layout.mjs';
import {
  section, wrap, cards, faqBlock, cta, related, table, toc, articleLd,
} from '../blocks.mjs';

const FREE = allFree(plans);
const RANGE = listPriceRange(plans);
const AI = aiTiers(plans);
const NO_AI = nonAiTiers(plans);
const SWITCH = 'Bring your Excel export — 1-click import';
const PUBLISHED = '2026-12-21';

const starterUsers = plans[0]?.limits?.['Team members'] || 'a published cap';

const priceNowLine = FREE
  ? `Every SmartShelfKart tier is ${rupees(0)} during the current launch. List prices run from ${RANGE}.`
  : `SmartShelfKart list prices currently run from ${RANGE}.`;

const switchCta = () =>
  cta({
    title: 'Move the catalogue without retyping it',
    body: `Create a workspace, then import the Excel file you already keep. ${priceNowLine} Export stays available on every tier if you later decide to leave.`,
    primary: { href: site.appUrl, label: SWITCH },
    secondary: { href: '/pricing', label: 'See SmartShelfKart pricing' },
  });

const switchHeroCtas = `
  <div class="btnrow" style="margin-top:24px">
    <a class="btn btn--lg" href="${site.appUrl}" data-app-link>${SWITCH}</a>
    <a class="btn btn--ghost btn--lg" href="/pricing">See pricing</a>
  </div>`;

const calculatorStrip = (lead) =>
  section({
    alt: true,
    title: 'Free calculators while you compare',
    lead,
    body: cards([
      { title: 'Safety stock calculator', body: 'How much buffer to hold, and what that buffer costs to carry.', href: '/tools/safety-stock-calculator', more: 'Open' },
      { title: 'Reorder point calculator', body: 'When to place the next order, from lead time and demand.', href: '/tools/reorder-point-calculator', more: 'Open' },
      { title: 'EOQ calculator', body: 'How much to order each time, given ordering and holding cost.', href: '/tools/economic-order-quantity-calculator', more: 'Open' },
      { title: 'Inventory turnover calculator', body: 'Whether the shelf is moving, using cost of goods rather than sales.', href: '/tools/inventory-turnover-calculator', more: 'Open' },
    ]),
  });

const otherComparisons = (except) =>
  [
    { href: '/compare/smartshelfkart-vs-vyapar', label: 'SmartShelfKart vs Vyapar' },
    { href: '/compare/smartshelfkart-vs-mybillbook', label: 'SmartShelfKart vs myBillBook' },
    { href: '/compare/smartshelfkart-vs-khatabook', label: 'SmartShelfKart vs Khatabook' },
    { href: '/compare/inventory-management-software-vs-excel', label: 'Inventory software vs Excel' },
    { href: '/pricing', label: 'SmartShelfKart pricing and limits' },
    { href: '/features', label: 'The full SmartShelfKart feature list' },
  ].filter((l) => l.href !== except);

/* ------------------------------------------------------------------ */
/* /compare/smartshelfkart-vs-vyapar                                   */
/* ------------------------------------------------------------------ */

const vyaparFaqs = [
  {
    q: 'Is SmartShelfKart a Vyapar alternative for GST billing?',
    a: 'Yes, if you want GST invoices and live inventory in the same workspace. SmartShelfKart raises invoices from the same catalogue as stock, with GSTIN, per-line tax, HSN and a CGST/SGST or IGST split. It does not file the GST return on the portal for you.',
  },
  {
    q: 'Does SmartShelfKart charge a separate licence for each device?',
    a: `No. Staff sign in to one cloud workspace from the web, Android or iOS. Access is limited by the tier's team-member cap — currently ${starterUsers} on ${shortLabel(plans[0])} — rather than by a per-device desktop licence.`,
  },
  {
    q: 'Is batch and expiry tracking included on every SmartShelfKart tier?',
    a: 'Yes. Batch tracking and expiry alerts are part of the inventory catalogue on every tier. The Nova AI assistant is the feature held back: it is included on ' + AI + ', and ' + NO_AI + ' do not include it.',
  },
  {
    q: 'Can I keep using Vyapar and try SmartShelfKart?',
    a: 'Yes. Export your Vyapar catalogue or stock list to Excel, import it into a SmartShelfKart workspace, and run both until you trust the new numbers. Do not retype the catalogue.',
  },
  {
    q: 'Does SmartShelfKart replace Vyapar accounting?',
    a: 'Not as a full set of books. SmartShelfKart covers GST invoicing, payments, credit notes, stock, orders and reports. It is not a general ledger. If you need statutory accounts beyond invoicing and inventory, keep that work with your accountant or accounting package.',
  },
  {
    q: 'What does SmartShelfKart cost compared with Vyapar?',
    a: `This page does not quote Vyapar prices, because those change by product and plan. ${priceNowLine} Confirm Vyapar's current plan page before you decide.`,
  },
];

const vsVyapar = {
  path: '/compare/smartshelfkart-vs-vyapar',
  file: 'compare/smartshelfkart-vs-vyapar.html',
  title: 'SmartShelfKart vs Vyapar — Honest Comparison',
  description:
    'SmartShelfKart vs Vyapar for Indian shops: multi-user cloud access without per-device licences, batch and expiry on every tier, and GST invoicing with live inventory.',
  trail: [
    { href: '/', label: 'Home' },
    { href: '/compare/smartshelfkart-vs-vyapar', label: 'vs Vyapar' },
  ],
  priority: '0.8',
  changefreq: 'monthly',
  ogType: 'article',
  published: PUBLISHED,
  schema: [
    articleLd({
      path: '/compare/smartshelfkart-vs-vyapar',
      title: 'SmartShelfKart vs Vyapar',
      description: 'A structural comparison of SmartShelfKart and Vyapar for GST billing and inventory.',
      published: PUBLISHED,
    }),
    faqLd(vyaparFaqs),
  ],
  body: `
<section class="hero" style="padding-bottom:30px">${wrap(`
  <p class="eyebrow">Comparison</p>
  <h1 style="max-width:22ch">SmartShelfKart vs Vyapar</h1>
  <p class="hero__lead">Vyapar is widely used for GST billing and accounts. SmartShelfKart is built as one workspace for GST invoicing and live inventory, with web and mobile sync, multi-user access, and batch tracking on every tier. This page compares the shape of the two products. It does not invent Vyapar prices.</p>
  ${switchHeroCtas}
`)}</section>

<section class="sec sec--tight">${wrap(
    `${toc([
      { id: 'fit', label: 'Who each product is built for' },
      { id: 'side', label: 'Side by side' },
      { id: 'why', label: 'Where SmartShelfKart is different' },
      { id: 'switch', label: 'How to switch from a Vyapar export' },
    ])}
  <div class="prose">
  <h2 id="fit">Who each product is built for</h2>
  <p><b>Vyapar</b> is a GST billing and accounting product used by many Indian shops and small firms. If your main job is raising bills and keeping books, it is a serious option, and you should judge it on its current plan page rather than on a competitor's summary.</p>
  <p><b>SmartShelfKart</b> starts from the shelf. Stock movements, purchase and sales orders, Fast POS, GST invoices, batch and expiry, and reports all write to one catalogue. The same workspace opens in the browser and on the phone, so a count on the floor is the quantity the counter sees.</p>
  <div class="callout"><p><b>Fairness note.</b> Vyapar's features, device rules and prices depend on the product line and plan you buy, and they change. Check Vyapar's own site for the current offer. Figures below describe SmartShelfKart as this site publishes it, and describe Vyapar only in structural terms.</p></div>

  <h2 id="side">Side by side</h2>
  ${table(
    ['', 'Vyapar', 'SmartShelfKart'],
    [
      ['Primary job', 'GST billing and accounting for Indian businesses', 'GST invoicing and live inventory in one workspace'],
      ['Web and mobile', 'Desktop and mobile apps; confirm which plan covers each device', 'Web, Android and iOS against one live cloud workspace'],
      ['Multi-user access', 'Depends on the Vyapar plan and any extra user or device add-on', `Included, subject to the tier's team-member cap (${starterUsers} on ${shortLabel(plans[0])})`],
      ['Per-device licence', 'Confirm whether each computer needs its own licence', 'No per-device licence fee; staff sign in to the workspace'],
      ['Inventory depth', 'Billing-led; stock features vary by plan', 'Movements, transfers, stock takes, batches, expiry, reorder'],
      ['Batch and expiry', 'Confirm whether the plan you want includes lot and expiry tracking', 'Included on every tier'],
      ['GST invoice', 'Core strength', 'GSTIN, per-line tax, HSN, CGST/SGST or IGST'],
      ['GST return filing', 'Often paired with return workflows — confirm on Vyapar', 'Exports GSTR-1 / GSTR-3B workbooks and e-invoice JSON; does not file on the portal'],
      ['Excel import and export', 'Confirm export on the plan you use', 'Import, bulk update and export on every tier, not gated'],
      ['Price today', 'See Vyapar\'s current plan page', FREE ? `Every tier ${rupees(0)} during launch; list ${RANGE}` : `List prices ${RANGE}`],
    ]
  )}

  <h2 id="why">Where SmartShelfKart is different</h2>
  <ul>
  <li><b>Multi-device and multi-user access included, with no per-device licence fees.</b> Invite staff, give each person a role, and open the same workspace on the counter PC and the floor phone. The limit that binds is team members on the tier, published on the <a href="/pricing">pricing page</a>.</li>
  <li><b>Batch and expiry tracking on every tier.</b> Lots travel with every movement, and expiry alerts fire before dated stock becomes unsellable. This is not held back for a higher plan.</li>
  <li><b>Web and mobile cloud sync.</b> A sale on Android updates the browser workspace. There is no separate desktop file to copy around.</li>
  <li><b>GST invoicing and inventory in one workspace.</b> The invoice line and the stock movement come from the same product record, so the bill and the shelf do not drift apart.</li>
  </ul>
  <p>Vyapar remains a strong fit if you mainly need billing and books and you are happy with its device and plan model. SmartShelfKart is the better fit if the daily problem is stock that several people touch, dated batches, and a GST bill that must match the shelf.</p>

  <h2 id="switch">How to switch from a Vyapar export</h2>
  <ol>
  <li>Export your item list from Vyapar to Excel. Keep SKU or barcode, name, unit, tax rate and opening quantity.</li>
  <li>Clean the sheet: one row per product, no merged cells, no colour-as-data.</li>
  <li>Create a SmartShelfKart workspace and use <b>Import from Excel</b>. Match on SKU or barcode rather than retyping.</li>
  <li>Do one physical count as the opening position if the export quantities are stale.</li>
  <li>Run both systems for a short overlap if that helps confidence, then stop. Two systems of record is worse than either alone.</li>
  </ol>
  <p>After the catalogue is in, set thresholds with the <a href="/tools/reorder-point-calculator">reorder point calculator</a> and <a href="/tools/safety-stock-calculator">safety stock calculator</a> rather than guessing a flat number for every SKU.</p>
  </div>`,
    'wrap--narrow'
  )}</section>

${calculatorStrip('Use these before you migrate, so opening thresholds are calculated rather than copied from habit.')}

${section({ title: 'Questions', body: faqBlock(vyaparFaqs) })}
<section class="sec sec--tight">${wrap(related('Other comparisons', otherComparisons('/compare/smartshelfkart-vs-vyapar')), 'wrap--narrow')}</section>
${switchCta()}`,
};

/* ------------------------------------------------------------------ */
/* /compare/smartshelfkart-vs-mybillbook                               */
/* ------------------------------------------------------------------ */

const billFaqs = [
  {
    q: 'Is SmartShelfKart a myBillBook alternative?',
    a: 'Yes, if you want GST billing together with full inventory, Fast POS, and batch and expiry tracking in one workspace. myBillBook is a GST billing product; confirm which of those inventory features sit on the myBillBook plan you are considering.',
  },
  {
    q: 'Is SmartShelfKart free to start?',
    a: FREE
      ? `Yes. Every tier is ${rupees(0)} during the current launch, including the top tier. List prices — ${RANGE} — are published on the pricing page. No card is required to create a workspace.`
      : `Current prices are on the SmartShelfKart pricing page. List prices run from ${RANGE}.`,
  },
  {
    q: 'Are SmartShelfKart prices hidden behind add-ons?',
    a: `No. Tier names, list prices and limits are published on the pricing page and read from the same catalogue the app enforces. ${plans.map((p) => `${shortLabel(p)} lists at ${listLabel(p)}`).join(', ')}. Core stock, GST billing, POS, batch and expiry, and Excel export are not sold as surprise extras.`,
  },
  {
    q: 'Does SmartShelfKart lock inventory or POS behind a higher tier?',
    a: `Inventory movements, Fast POS, GST invoicing, batch tracking and expiry alerts are on every tier. The Nova AI assistant is included on ${AI} only. User, product and order caps still apply — those limits are listed, not discovered later.`,
  },
  {
    q: 'Can I import a myBillBook Excel export?',
    a: 'Yes. Export items from myBillBook, clean the sheet, and import into SmartShelfKart matched on SKU or barcode. Export from SmartShelfKart remains available on every tier if you leave.',
  },
  {
    q: 'What does myBillBook cost?',
    a: 'This page does not quote myBillBook prices. Plans, renewals and add-ons change. Read myBillBook\'s current pricing page, including what happens at renewal, before you compare totals.',
  },
];

const vsMyBillBook = {
  path: '/compare/smartshelfkart-vs-mybillbook',
  file: 'compare/smartshelfkart-vs-mybillbook.html',
  title: 'SmartShelfKart vs myBillBook — Comparison',
  description:
    'SmartShelfKart vs myBillBook: published list prices, a free launch start, and inventory, POS, batch and expiry in one workspace without surprise tier lock-ins.',
  trail: [
    { href: '/', label: 'Home' },
    { href: '/compare/smartshelfkart-vs-mybillbook', label: 'vs myBillBook' },
  ],
  priority: '0.8',
  changefreq: 'monthly',
  ogType: 'article',
  published: PUBLISHED,
  schema: [
    articleLd({
      path: '/compare/smartshelfkart-vs-mybillbook',
      title: 'SmartShelfKart vs myBillBook',
      description: 'A structural comparison of SmartShelfKart and myBillBook for GST billing and inventory.',
      published: PUBLISHED,
    }),
    faqLd(billFaqs),
  ],
  body: `
<section class="hero" style="padding-bottom:30px">${wrap(`
  <p class="eyebrow">Comparison</p>
  <h1 style="max-width:22ch">SmartShelfKart vs myBillBook</h1>
  <p class="hero__lead">myBillBook is a GST billing app used by many Indian shops. SmartShelfKart publishes its list prices, starts at ${rupees(0)} during launch, and keeps inventory, Fast POS, and batch and expiry on every tier. This page compares product shape and pricing transparency. It does not invent myBillBook prices.</p>
  ${switchHeroCtas}
`)}</section>

<section class="sec sec--tight">${wrap(
    `${toc([
      { id: 'fit', label: 'Who each product is built for' },
      { id: 'side', label: 'Side by side' },
      { id: 'price', label: 'Pricing you can read before you buy' },
      { id: 'switch', label: 'How to switch from a myBillBook export' },
    ])}
  <div class="prose">
  <h2 id="fit">Who each product is built for</h2>
  <p><b>myBillBook</b> is built around GST billing for small businesses. Many shops start there because raising a tax invoice is the daily job. Inventory, POS and batch tracking may exist on some plans — confirm that on myBillBook's current site rather than assuming every tier includes them.</p>
  <p><b>SmartShelfKart</b> treats the bill and the shelf as one record. Fast POS, stock movements, GST invoices, batch and expiry, and Excel import sit in the same workspace. ${priceNowLine}</p>
  <div class="callout"><p><b>Fairness note.</b> myBillBook prices, renewal terms and which features sit on which plan change. This page does not quote those numbers. Read their pricing page, including renewal, before you decide.</p></div>

  <h2 id="side">Side by side</h2>
  ${table(
    ['', 'myBillBook', 'SmartShelfKart'],
    [
      ['Primary job', 'GST billing for small businesses', 'GST invoicing and inventory in one workspace'],
      ['List pricing', 'See myBillBook\'s current plan page, including renewal', `Published list prices: ${plans.map((p) => `${shortLabel(p)} ${listLabel(p)}`).join(', ')}`],
      ['Price today', 'Confirm on myBillBook', FREE ? `Every tier ${rupees(0)} during launch` : 'See the pricing page'],
      ['Free start', 'Confirm whether a free tier or trial is offered today', 'Create a workspace with an email address; no card'],
      ['Inventory', 'Confirm depth and which plan includes it', 'Movements, orders, stock takes, reorder, valuation'],
      ['POS', 'Confirm whether counter billing is on the plan you want', 'Fast POS on every tier, writing to the same catalogue'],
      ['Batch and expiry', 'Confirm whether lot and expiry tracking is included', 'Included on every tier'],
      ['Add-ons and lock-in', 'Read renewal terms and any paid extras before you buy', 'Core stock, billing, POS, batch, expiry and Excel export are not upsold as extras'],
      ['Data export', 'Confirm export on the plan you use', 'Excel export on every tier, not gated'],
      ['GST return filing', 'Confirm on myBillBook', 'GSTR workbooks and e-invoice JSON; you or your CA still file'],
    ]
  )}

  <h2 id="price">Pricing you can read before you buy</h2>
  <ul>
  <li><b>Transparent list pricing.</b> SmartShelfKart shows each tier's list price and today's price on the <a href="/pricing">pricing page</a>. Those figures come from the platform console, not from a sales call.</li>
  <li><b>No renewal-shock add-ons or surprise tier lock-ins</b> for the core shop loop. Inventory, Fast POS, GST billing, batch and expiry, and Excel export are not withheld to force an upgrade. Caps on users, products and monthly documents still apply, and they are listed.</li>
  <li><b>${rupees(0)} launch / free start.</b> ${FREE ? `Every tier is currently ${rupees(0)}. Existing workspaces will be given notice before list prices apply.` : 'See the pricing page for the current offer.'}</li>
  <li><b>Full inventory, POS and batch/expiry without upsell traps.</b> A pharmacy or kirana that needs lots and expiry dates does not have to buy a higher SmartShelfKart tier to get them. ${AI} add the Nova assistant; ${NO_AI} do not.</li>
  </ul>
  <p>If myBillBook already covers billing for your shop and you do not need deeper stock control, staying put can be the cheaper operational choice. Switch when the bill and the shelf have started to disagree, or when dated stock is being tracked in a notebook beside the billing app.</p>

  <h2 id="switch">How to switch from a myBillBook export</h2>
  <ol>
  <li>Export items from myBillBook to Excel.</li>
  <li>Keep one row per product, with SKU or barcode, tax rate and opening quantity.</li>
  <li>Import into SmartShelfKart matched on SKU or barcode.</li>
  <li>Count the shelf once if the export is not current.</li>
  <li>Use the <a href="/tools/economic-order-quantity-calculator">EOQ calculator</a> and <a href="/tools/inventory-turnover-calculator">turnover calculator</a> once movements exist, so reorder quantities are based on your own history.</li>
  </ol>
  </div>`,
    'wrap--narrow'
  )}</section>

${calculatorStrip('Billing tells you what sold. These calculators tell you what to hold and when to buy again.')}

${section({ title: 'Questions', body: faqBlock(billFaqs) })}
<section class="sec sec--tight">${wrap(related('Other comparisons', otherComparisons('/compare/smartshelfkart-vs-mybillbook')), 'wrap--narrow')}</section>
${switchCta()}`,
};

/* ------------------------------------------------------------------ */
/* /compare/smartshelfkart-vs-khatabook                                */
/* ------------------------------------------------------------------ */

const khataFaqs = [
  {
    q: 'Is SmartShelfKart a Khatabook alternative?',
    a: 'Yes, if you have outgrown a digital udhaar ledger and now need stock, GST invoices and payment reminders in one place. Khatabook is built around customer credit and a digital khata. SmartShelfKart is built around inventory plus GST billing.',
  },
  {
    q: 'Does SmartShelfKart call me to sell add-ons?',
    a: 'No. SmartShelfKart does not run a sales-call funnel. Support is email and in-app. You can create a workspace and import Excel without speaking to anyone.',
  },
  {
    q: 'Can I export my SmartShelfKart data without paying?',
    a: 'Yes. Excel export is available on every tier and is not gated. Catalogue and report data can leave with you at any time.',
  },
  {
    q: 'Does SmartShelfKart send WhatsApp reminders?',
    a: 'Yes. You can share an invoice on WhatsApp and send a payment reminder from the invoice or from credit control. Low-stock nudges can also be shared on WhatsApp. These are actions you trigger, not a paid reminder add-on.',
  },
  {
    q: 'Can I keep Khatabook for udhaar and use SmartShelfKart for stock?',
    a: 'You can, for a short overlap. Two systems of record drift. If GST billing and stock now matter as much as the khata, move the catalogue into SmartShelfKart and keep customer balances on the invoice and payment screens.',
  },
  {
    q: 'What does Khatabook cost?',
    a: `This page does not quote Khatabook prices or plan rules. Confirm those on Khatabook's current site, including whether export is included. ${priceNowLine}`,
  },
];

const vsKhatabook = {
  path: '/compare/smartshelfkart-vs-khatabook',
  file: 'compare/smartshelfkart-vs-khatabook.html',
  title: 'SmartShelfKart vs Khatabook — Comparison',
  description:
    'SmartShelfKart vs Khatabook: inventory, GST billing and WhatsApp reminders beyond a digital ledger, with free data export and no sales-call funnel.',
  trail: [
    { href: '/', label: 'Home' },
    { href: '/compare/smartshelfkart-vs-khatabook', label: 'vs Khatabook' },
  ],
  priority: '0.8',
  changefreq: 'monthly',
  ogType: 'article',
  published: PUBLISHED,
  schema: [
    articleLd({
      path: '/compare/smartshelfkart-vs-khatabook',
      title: 'SmartShelfKart vs Khatabook',
      description: 'A structural comparison of SmartShelfKart and Khatabook for shops moving beyond a digital ledger.',
      published: PUBLISHED,
    }),
    faqLd(khataFaqs),
  ],
  body: `
<section class="hero" style="padding-bottom:30px">${wrap(`
  <p class="eyebrow">Comparison</p>
  <h1 style="max-width:22ch">SmartShelfKart vs Khatabook</h1>
  <p class="hero__lead">Khatabook is built for digital khata and udhaar tracking. SmartShelfKart is for shops that now need inventory, GST billing and WhatsApp payment reminders in the same workspace — with Excel export on every tier, and without a sales-call funnel. This page does not invent Khatabook prices.</p>
  ${switchHeroCtas}
`)}</section>

<section class="sec sec--tight">${wrap(
    `${toc([
      { id: 'fit', label: 'Ledger app or shop workspace' },
      { id: 'side', label: 'Side by side' },
      { id: 'why', label: 'Where SmartShelfKart goes further' },
      { id: 'switch', label: 'How to switch from a Khatabook export' },
    ])}
  <div class="prose">
  <h2 id="fit">Ledger app or shop workspace</h2>
  <p><b>Khatabook</b> is a digital ledger. It is a good fit when the job is recording who owes you money and sending a reminder. Many shops start there, and a khata that people actually update is better than a notebook nobody opens.</p>
  <p><b>SmartShelfKart</b> starts when the khata is no longer enough: the shelf quantity is unknown, GST invoices are raised in a second app, and dated stock is tracked on paper. Inventory, GST billing, Fast POS, batch and expiry, and WhatsApp invoice or payment reminders live in one workspace.</p>
  <div class="callout"><p><b>Fairness note.</b> Khatabook's plans, reminder features and export rules change. Confirm them on Khatabook's own site. This page describes SmartShelfKart as published here, and describes Khatabook by the job it is built for.</p></div>

  <h2 id="side">Side by side</h2>
  ${table(
    ['', 'Khatabook', 'SmartShelfKart'],
    [
      ['Primary job', 'Digital khata and udhaar tracking', 'Inventory, GST billing and shop operations'],
      ['Customer credit', 'Core strength', 'Customer ledger, invoices, payments and statements'],
      ['Stock quantity', 'Not the original job; confirm any inventory add-on', 'Live quantity from recorded movements'],
      ['GST invoice', 'Confirm billing features on the plan you use', 'GSTIN, per-line tax, HSN, CGST/SGST or IGST'],
      ['Batch and expiry', 'Confirm on Khatabook', 'Included on every tier'],
      ['WhatsApp reminders', 'Often used for payment reminders — confirm current features', 'Invoice share and payment reminders you trigger on WhatsApp, included'],
      ['Sales contact', 'Confirm how Khatabook contacts customers of the app', 'No sales-call funnel; support is email and in-app'],
      ['Data export', 'Confirm whether export is included on your plan', 'Excel export on every tier, anytime, not gated'],
      ['Price today', 'See Khatabook\'s current plan page', FREE ? `Every tier ${rupees(0)} during launch; list ${RANGE}` : `List prices ${RANGE}`],
    ]
  )}

  <h2 id="why">Where SmartShelfKart goes further</h2>
  <ul>
  <li><b>Zero spam calls.</b> You can start, import and run the workspace without a sales team phoning you. Questions go to <a href="/contact">email or in-app support</a>.</li>
  <li><b>No data-export paywall.</b> Export your catalogue and reports to Excel whenever you want. A ledger you cannot leave is not a ledger you control.</li>
  <li><b>Full inventory management, GST billing, and WhatsApp reminders.</b> Stock in and out, Fast POS, GST invoices, batch and expiry, and payment reminders sit together. That is a different job from tracking udhaar alone.</li>
  </ul>
  <p>Stay with Khatabook if the only record you need is who owes what. Move when you also need to know what is on the shelf, what the GST bill should say, and what margin you actually kept. After stock starts moving, the <a href="/tools/safety-stock-calculator">safety stock calculator</a> and <a href="/tools/reorder-point-calculator">reorder point calculator</a> turn that history into thresholds.</p>

  <h2 id="switch">How to switch from a Khatabook export</h2>
  <ol>
  <li>Export customers and any item list Khatabook can give you as Excel or CSV, then save as .xlsx if needed.</li>
  <li>If you also keep a stock sheet, clean that file: one row per product, SKU or barcode, opening quantity.</li>
  <li>Import products into SmartShelfKart. Add customers as you raise the first invoices if a customer export is thin.</li>
  <li>Enter opening udhaar as outstanding invoices or customer balances rather than as a second notebook.</li>
  <li>Send the next payment reminder from SmartShelfKart on WhatsApp, so the reminder and the invoice stay on the same record.</li>
  </ol>
  </div>`,
    'wrap--narrow'
  )}</section>

${calculatorStrip('A khata tells you who owes money. These calculators tell you how much stock to hold once the shelf is in the system.')}

${section({ title: 'Questions', body: faqBlock(khataFaqs) })}
<section class="sec sec--tight">${wrap(related('Other comparisons', otherComparisons('/compare/smartshelfkart-vs-khatabook')), 'wrap--narrow')}</section>
${switchCta()}`,
};

export default [vsVyapar, vsMyBillBook, vsKhatabook];
