import { site, plans } from '../site.mjs';
import { rupees, allFree, listPriceRange, aiTiers } from '../plans.mjs';
import { faqLd } from '../layout.mjs';
import { FREE_FOR_ALL, IF_IT_CHANGES, inEveryPlan, inviteLine } from '../program.mjs';
import { section, wrap, cards, faqBlock, cta, related, table, toc, humanDate, articleLd } from '../blocks.mjs';
import blog1 from './blog.mjs';
import blog2 from './blog2.mjs';

const allGuides = [...blog1, ...blog2];

const FREE = allFree(plans);
const RANGE = listPriceRange(plans);
const AI = aiTiers(plans);

/* What it costs, in the same words on every page here: today, and later too. */
const TODAY = FREE_FOR_ALL
  ? 'SmartShelfKart is <a href="/pricing">free for everyone</a>, with every feature.'
  : FREE
  ? `Every plan is <a href="/pricing">${rupees(0)} while we are launching</a>.`
  : `The plans cost ${RANGE}. The <a href="/pricing">price page</a> shows what each one costs today.`;
const PRICE = FREE_FOR_ALL
  ? `${TODAY} ${IF_IT_CHANGES}`
  : `${FREE ? `${TODAY} Later the plans will cost ${RANGE}.` : TODAY} We tell you before anything changes.`;

/* The stylesheet gives every table a least width, so on a phone the last column
   slides out of sight. The tables here have a few words in a cell and fit. Their
   own margin would leave an empty strip under the last line. */
const smallTable = (headers, rows) =>
  table(headers, rows).replace('<table>', '<table style="min-width:0;margin:0">');

/* These names stay in one piece. A line on a phone may end after a hyphen, and
   then "GSTR-" stands alone with "3B" under it. */
const whole = (name) => `<span style="white-space:nowrap">${name}</span>`;

/* ------------------------------------------------------------------ */
/* /blog/                                                              */
/* ------------------------------------------------------------------ */

const blogIndex = {
  path: '/blog',
  file: 'blog.html',
  title: 'Inventory Management Guides — Formulas, Methods, Benchmarks',
  description:
    'Guides to inventory management: when to reorder, safety stock, ABC analysis, stock turnover, barcodes and stock counting. With formulas and examples.',
  trail: [
    { href: '/', label: 'Home' },
    { href: '/blog', label: 'Guides' },
  ],
  priority: '0.8',
  changefreq: 'monthly',
  schema: [
    {
      '@type': 'CollectionPage',
      name: 'Inventory management guides',
      description: 'Practical guides to inventory management methods and formulas.',
      url: site.origin + '/blog',
      hasPart: allGuides.map((g) => ({
        '@type': 'Article',
        headline: g.title,
        url: site.origin + g.path,
        datePublished: g.published,
      })),
    },
  ],
  body: `
<section class="hero">${wrap(`
  <h1>Guides to inventory management</h1>
  <p class="hero__lead">These guides show when to buy again, how much to buy and how to count your stock. They have formulas and examples, and say when a method does not fit. You can do the sums in Excel.</p>
`)}</section>

${section({
    tight: true,
    body: cards([
      { title: 'What is inventory management?', body: 'The whole discipline in one page: the four decisions it exists to answer, the terms that matter, and how to tell when a spreadsheet has stopped being enough.', href: '/blog/what-is-inventory-management', more: 'Start here' },
      { title: 'The reorder point formula', body: 'Lead time demand plus safety stock — with the variance split that tells you whether your real problem is demand or your supplier.', href: '/blog/reorder-point-formula', more: 'Read' },
      { title: 'The safety stock formula', body: 'Where the Z-score comes from, how to pick a service level, and why a flat "two weeks of cover" over-stocks and under-stocks simultaneously.', href: '/blog/safety-stock-formula', more: 'Read' },
      { title: 'ABC analysis', body: 'Finding the fifth of the catalogue that carries three quarters of the value, and what to do differently for each class.', href: '/blog/abc-analysis-inventory', more: 'Read' },
      { title: 'The inventory turnover ratio', body: 'The formula, sector benchmarks, why you must use COGS rather than revenue, and the blended-average trap.', href: '/blog/inventory-turnover-ratio', more: 'Read' },
      { title: 'Inventory for a small business', body: 'What to fix first, in order — and the six reasons implementations fail, almost none of which are software problems.', href: '/blog/inventory-management-for-small-business', more: 'Read' },
      { title: 'Setting up a barcode system', body: 'What hardware you actually need, SKU versus barcode, labelling products that have none, and a one-week rollout.', href: '/blog/barcode-inventory-system-guide', more: 'Read' },
      { title: 'Stock audits and cycle counting', body: 'Running a full count honestly, moving to cycle counting, count frequency by class, and handling variances.', href: '/blog/stock-audit-cycle-counting', more: 'Read' },
    ]),
  })}

${section({
    alt: true,
    title: 'Free calculators',
    lead: 'No sign-up, and nothing is saved.',
    body: cards([
      { title: 'Reorder point calculator', body: 'When to buy again.', href: '/tools/reorder-point-calculator', more: 'Open' },
      { title: 'Safety stock calculator', body: 'How much extra to keep.', href: '/tools/safety-stock-calculator', more: 'Open' },
      { title: 'EOQ calculator', body: 'How much to order each time.', href: '/tools/economic-order-quantity-calculator', more: 'Open' },
      { title: 'Turnover calculator', body: 'Shows if you keep too much.', href: '/tools/inventory-turnover-calculator', more: 'Open' },
    ]),
  })}

${cta()}`,
};

/* ------------------------------------------------------------------ */
/* /compare/inventory-management-software-vs-excel                     */
/* ------------------------------------------------------------------ */

const vsExcelFaqs = [
  { q: 'Can I manage inventory in Excel?', a: 'Yes. For one person with a small list it is a good choice. It is not enough when two people change the stock.' },
  { q: 'Will I lose my data when I move?', a: 'No. Bring your list reads your .xlsx file, and you can take your list out again at any time.' },
  { q: 'Is a stock app harder than Excel?', a: 'The daily work is mostly easier. Starting is more work, because your list must be clean first.' },
];

const vsExcel = {
  path: '/compare/inventory-management-software-vs-excel',
  file: 'compare/inventory-management-software-vs-excel.html',
  title: 'Inventory Software vs Excel — An Honest Comparison',
  description:
    'Inventory software vs Excel: where Excel is better, the one thing it cannot do, six signs that it is not enough, and how to move your stock list.',
  trail: [
    { href: '/', label: 'Home' },
    { href: '/compare/inventory-management-software-vs-excel', label: 'vs. Excel' },
  ],
  priority: '0.8',
  changefreq: 'yearly',
  ogType: 'article',
  published: '2026-05-27',
  schema: [
    articleLd({
      path: '/compare/inventory-management-software-vs-excel',
      title: 'Inventory management software vs. Excel',
      description: 'An honest comparison of spreadsheets and inventory software for stock management.',
      published: '2026-05-27',
      modified: '2026-09-08',
    }),
    faqLd(vsExcelFaqs),
  ],
  body: `
<section class="hero" style="padding-bottom:30px">${wrap(`
  <h1 style="max-width:30ch">Inventory software vs Excel</h1>
  <p class="hero__lead">We sell inventory software ourselves, so keep that in mind. Excel is good for stock, but at some point it is not enough. This page shows when.</p>
`)}</section>

<section class="sec sec--tight">${wrap(
    `<p class="meta"><time datetime="2026-05-27">Published ${humanDate('2026-05-27')}</time> &middot; <time datetime="2026-09-08">updated ${humanDate('2026-09-08')}</time></p>
  ${toc([
    { id: 'excel-wins', label: 'Where Excel is better' },
    { id: 'structural', label: 'What Excel cannot do' },
    { id: 'side', label: 'Side by side' },
    { id: 'signals', label: 'Six signs that Excel is not enough' },
    { id: 'cost', label: 'What too much stock costs' },
    { id: 'move', label: 'How to move your list' },
  ])}
  <div class="prose">
  <h2 id="excel-wins">Where Excel is better</h2>
  <ul>
  <li>Everybody knows it already.</li>
  <li>It is free, or nearly free, and your list is already there.</li>
  <li>You can add any column, or make a quick sum and throw it away. No stock app is as good at that.</li>
  <li>It works without internet. A file from 2011 still opens.</li>
  </ul>
  <p>If you have 80 products and work alone, Excel is very likely right for you.</p>

  <h2 id="structural">What Excel cannot do</h2>
  <p>A cell in Excel holds one number. You type 37 over the old number, and the old one is gone. Nothing says what happened, or why.</p>
  <p>A stock app writes down every stock in and stock out, and adds them up. Here is one kind of soap:</p>
  ${smallTable(
    ['What', 'Pieces', 'Who and when'],
    [
      ['Came in', '+50', 'Asha, 2 Sep'],
      ['Sold', '&minus;11', 'Ravi, 4 Sep'],
      ['Damaged', '&minus;2', 'Asha, 5 Sep'],
      ['In the shop', '<b>37</b>', ''],
    ]
  )}
  <p>Without this history you cannot see where missing pieces went, or what you really earned. A better Excel file cannot fix that. The history is not in it.</p>

  <h2 id="side">Side by side</h2>
  ${smallTable(
    ['', 'Excel', 'Stock app'],
    [
      ['Time to start', 'Minutes', 'Hours or days'],
      ['Price', 'Free, or nearly free', 'It depends on the app'],
      ['Two people', 'Can write over each other', 'Can work together'],
      ['Why a number changed', 'Only if you write it', 'Kept, with name and date'],
      ['Barcode', 'Types a number', 'Finds the product'],
      ['Low stock', 'You must look', 'A list, with your limits'],
      ['Orders, returns', 'By hand', 'The stock changes too'],
      ['Profit', 'Much work, soon out of date', 'Added up for you'],
      ['Who sees what', 'All or nothing', 'You choose'],
      ['No internet', 'Works', 'Works partly'],
      ['A wrong paste', 'Can spoil the list', 'Old entries stay'],
    ]
  )}
  <div class="callout callout--warn"><p><b>Be careful when you sort.</b> If you sort only one column, the numbers end up next to the wrong products. The file still looks fine.</p></div>

  <h2 id="signals">Six signs that Excel is not enough</h2>
  <ol>
  <li>Two people need the file at the same time.</li>
  <li>Nobody knows who changed a number.</li>
  <li>The last piece was sold twice.</li>
  <li>Only one person understands the file.</li>
  <li>It takes an evening to see what you earned in three months.</li>
  <li>Your helpers go and look at the shelf, because they do not trust the file.</li>
  </ol>

  <h2 id="cost">What too much stock costs</h2>
  <p>Without good numbers you buy extra, to be safe. But your money is stuck in that stock, and some of it spoils. It costs you about 20 to 30% of its value in a year.</p>
  <p>For ₹20 lakh of stock that is about ₹5 lakh. Cut that by a tenth, and you save ₹50,000 a year. The <a href="/tools/reorder-point-calculator">reorder point calculator</a> helps you see when to buy.</p>

  <h2 id="move">How to move your list</h2>
  <ol>
  <li><b>Clean the file.</b> One row for each product, with a code (SKU) or barcode that stays the same. No merged cells, no empty rows.</li>
  <li><b>Delete</b> what you do not sell any more.</li>
  <li><b>Import it.</b> Do not type it all again.</li>
  <li><b>Count everything once,</b> and start with that count.</li>
  <li><b>Use both for two weeks</b> if you like. Then stop one.</li>
  </ol>
  <p><a href="/features">SmartShelfKart</a> reads your list from Excel and gives it back as Excel, so you can still do your own sums there.</p>
  </div>
  ${related('Keep reading', [
    { href: '/blog/inventory-management-for-small-business', label: 'Inventory for a small business' },
    { href: '/blog/what-is-inventory-management', label: 'What is inventory management?' },
    { href: '/compare/free-inventory-management-software-india', label: 'What “free” means in inventory software' },
    { href: '/compare/switch-from-billing-apps', label: 'Moving from another billing app' },
    { href: '/pricing', label: 'What SmartShelfKart costs' },
  ])}`,
    'wrap--narrow'
  )}</section>

${section({ alt: true, title: 'Questions', body: faqBlock(vsExcelFaqs) })}
${cta()}`,
};

/* ------------------------------------------------------------------ */
/* /compare/free-inventory-management-software-india                   */
/* ------------------------------------------------------------------ */

const freeFaqs = [
  { q: 'What is the catch in a free plan?', a: 'Mostly a limit that you reach when you need the app most. Check first if export costs money.' },
  { q: 'Is SmartShelfKart free?', a: `${FREE_FOR_ALL || FREE ? 'Yes.' : 'Not every plan.'} ${PRICE}` },
  { q: 'Can I take my data out of a free plan?', a: 'In SmartShelfKart you can take out your products, your stock history and your GST files. With any other app, check it before you start.' },
  { q: 'Is open source cheaper?', a: 'Only the software is free. The server, the updates and the backups are not. It is a good choice if you have somebody who can run it.' },
];

const freeIndia = {
  path: '/compare/free-inventory-management-software-india',
  file: 'compare/free-inventory-management-software-india.html',
  title: 'Free Inventory Management Software: What "Free" Really Means',
  description:
    'Free inventory management software in India: the three kinds of free, what each one really costs, and seven questions to ask before you start.',
  trail: [
    { href: '/', label: 'Home' },
    { href: '/compare/free-inventory-management-software-india', label: 'Free inventory software' },
  ],
  priority: '0.7',
  changefreq: 'yearly',
  ogType: 'article',
  published: '2026-07-29',
  schema: [
    articleLd({
      path: '/compare/free-inventory-management-software-india',
      title: 'Free inventory management software: what "free" really means',
      description: 'The three kinds of free inventory software and what each actually costs.',
      published: '2026-07-29',
      modified: '2026-09-08',
    }),
    faqLd(freeFaqs),
  ],
  body: `
<section class="hero" style="padding-bottom:30px">${wrap(`
  <h1 style="max-width:22ch">Free inventory software: what “free” means</h1>
  <p class="hero__lead">Three different things are called free. Here is how they differ, and what to ask. We do not say which app is best, because we make one ourselves.</p>
`)}</section>

<section class="sec sec--tight">${wrap(
    `<p class="meta"><time datetime="2026-07-29">Published ${humanDate('2026-07-29')}</time> &middot; <time datetime="2026-09-08">updated ${humanDate('2026-09-08')}</time></p>
  ${toc([
    { id: 'three', label: 'Three kinds of free' },
    { id: 'limits', label: 'Where free plans stop' },
    { id: 'questions', label: 'Seven questions to ask first' },
    { id: 'trap', label: 'Try the export on day one' },
    { id: 'ours', label: 'How SmartShelfKart does it' },
  ])}
  <div class="prose">
  <h2 id="three">Three kinds of free</h2>
  ${smallTable(
    ['Kind', 'You pay', 'Good for'],
    [
      ['Open source', 'Server, updates, backups, and somebody to run it', 'Shops with a computer person'],
      ['Free plan of a paid app', 'Nothing, until you reach a limit', 'Shops that stay under the limits'],
      ['Launch price', 'Nothing now, the full price later', 'Shops that like to start early'],
    ]
  )}
  <p>All three can be right. But a free plan has limits, and it may not last for ever.</p>

  <h2 id="limits">Where free plans stop</h2>
  <p>These are the usual limits. The ones at the top usually come first.</p>
  <ul>
  <li><b>People.</b> A plan for one person is no use once you have a helper.</li>
  <li><b>Products.</b> Fine, until your list grows.</li>
  <li><b>Bills in a month.</b> You reach this one when business is good.</li>
  <li><b>Shops and godowns.</b> The second one often costs money.</li>
  <li><b>Reports and export.</b> They may be missing in the free plan.</li>
  <li><b>Old records.</b> They may be deleted. Then you cannot compare with last year.</li>
  </ul>

  <h2 id="questions">Seven questions to ask first</h2>
  <ol>
  <li><b>Can I take out all my data without paying?</b> If not, stop here.</li>
  <li><b>Which limit will I reach first, and when?</b></li>
  <li><b>What does it cost after that?</b></li>
  <li><b>How long are old records kept?</b></li>
  <li><b>Does it work on a phone?</b> If not, you type it in at night, from memory.</li>
  <li><b>Can I choose what a helper sees?</b> If not, everybody needs the owner’s password.</li>
  <li><b>Does it keep the history, or only the number?</b> With only the number, it is just a nicer Excel.</li>
  </ol>
  <div class="callout"><p><b>The first question matters most.</b> If you can take your data with you, you can always leave.</p></div>

  <h2 id="trap">Try the export on day one</h2>
  <p>Some free plans let you put in as much as you like, and ask for money when you want it out. So test it on the first day. Make a few products, export them and open the file. If something is missing, or if it costs money, look for another app.</p>

  <h2 id="ours">How SmartShelfKart does it</h2>
  <ul>
  ${
    FREE_FOR_ALL
      ? `<li>${PRICE}</li>
  <li>There is no limit on people, products, bills or orders. Only the assistant has a limit for each month, because every answer costs us money.</li>${
    inviteLine ? `\n  <li>${inviteLine}</li>` : ''
  }`
      : `<li>${FREE ? 'It is the third kind, a launch price. ' : ''}${PRICE}</li>
  <li>There are ${plans.length} plans. They differ in how many people, products, bills and orders you can have. The <a href="/pricing">limits</a> are on the price page.</li>`
  }
  <li>You can always take your products and your stock history out to Excel. You also get the files for ${whole('GSTR-1')}, ${whole('GSTR-3B')}, Tally and ${whole('e-invoice')}. The app does not file your GST return.</li>
  <li><a href="/features/ai-inventory-assistant">Nova, the assistant</a>, and reading a supplier’s bill from a photo ${FREE_FOR_ALL ? 'are for everyone too' : `come only with ${AI}. Everything else is in every plan`}.</li>
  </ul>
  <p>Ask these seven questions about every app, also about ours.</p>
  </div>
  ${related('Keep reading', [
    { href: '/pricing', label: 'What SmartShelfKart costs' },
    { href: '/compare/inventory-management-software-vs-excel', label: 'Inventory software vs Excel' },
    { href: '/compare/switch-from-billing-apps', label: 'Moving from another billing app' },
    { href: '/blog/inventory-management-for-small-business', label: 'Inventory for a small business' },
    { href: '/features', label: 'Everything the app does' },
  ])}`,
    'wrap--narrow'
  )}</section>

${section({ alt: true, title: 'Questions', body: faqBlock(freeFaqs) })}
${cta()}`,
};

/* ------------------------------------------------------------------ */
/* /about, /contact, 404                                               */
/* ------------------------------------------------------------------ */

const about = {
  path: '/about',
  file: 'about.html',
  title: 'About SmartShelfKart — Who Built It and Why',
  description:
    'SmartShelfKart is GST billing and inventory management software for small shops. What it does, the rules we follow, and what it does not do.',
  trail: [
    { href: '/', label: 'Home' },
    { href: '/about', label: 'About' },
  ],
  priority: '0.5',
  changefreq: 'yearly',
  body: `
<section class="hero" style="padding-bottom:30px">${wrap(`
  <h1>An app for small shops</h1>
  <p class="hero__lead">For some shops Excel is not enough, but big software that takes six months to set up is too much. We make SmartShelfKart for them.</p>
`)}</section>

<section class="sec sec--tight">${wrap(
    `<div class="prose">
  <h2 style="margin-top:0">What it does</h2>
  <p>It makes your bills, and writes down stock in and stock out. It also has purchase orders, sales orders, returns, batch and expiry, stock counts and reports. You choose what each helper can see and do.</p>

  <h2>The rules we follow</h2>
  <ul>
  <li>Every stock in and stock out is written down, with the day and the name. If a number looks wrong, you can go back and see what happened.</li>
  <li>If a count is wrong, you correct it and can write why. The old entries stay in the history.</li>
  <li>Your data is yours. On any day you can take your products and your stock history out to Excel.</li>
  <li>Nova, the assistant, must not make things up. It answers from your own bills and stock, and its numbers must be the same as in Reports. If it cannot find a product, it says so.</li>
  </ul>

  <h2>What it does not do</h2>
  <ul>
  <li><b>It does not file your GST return.</b> It makes the bills, and the files for ${whole('GSTR-1')}, ${whole('GSTR-3B')}, Tally, ${whole('e-invoice')} and ${whole('e-way bill')}. You or your CA do the uploading and the filing.</li>
  <li><b>It does not do your full accounts.</b> It has bills, payments, credit notes, statements and the file for Tally.</li>
  <li><b>It is not for big warehouses.</b> You can say on which rack each thing stands. It does not plan who picks what, or run conveyor belts.</li>
  <li><b>It does not order by itself.</b> It tells you how much to buy. You send the order.</li>
  <li><b>It is not made for long times without internet.</b> When the internet goes, you can still sell. Adding stock needs the internet.</li>
  </ul>

  <h2>Where to find it</h2>
  <p>In the browser at <a href="${site.appUrl}" data-app-link>smartshelfkart.com/app</a>, and for Android on <a href="${site.playStoreUrl}" rel="noopener">Google Play</a>. Both show the same shop. The app runs on Google’s servers (Firebase and Google Cloud).</p>
  <p>${TODAY}</p>
  <p>If something does not work or is missing, <a href="/contact">write to us</a>.</p>
  </div>`,
    'wrap--narrow'
  )}</section>
${cta()}`,
};

const contact = {
  path: '/contact',
  file: 'contact.html',
  title: 'Contact SmartShelfKart — Support and Enquiries',
  description:
    `Write to SmartShelfKart at ${site.email} for help with the app, to report a problem, or to ask about plans and your data.`,
  trail: [
    { href: '/', label: 'Home' },
    { href: '/contact', label: 'Contact' },
  ],
  priority: '0.4',
  changefreq: 'yearly',
  schema: [
    {
      '@type': 'ContactPage',
      name: 'Contact SmartShelfKart',
      url: site.origin + '/contact',
      mainEntity: { '@id': site.origin + '/#organization' },
    },
  ],
  body: `
<section class="hero" style="padding-bottom:30px">${wrap(`
  <h1>Write to us</h1>
  <p class="hero__lead">Send a mail to <a href="mailto:${site.email}"><b>${site.email}</b></a>. We read every one. Tell us the name of your shop. If something does not work, write what you did and what happened.</p>
  <a class="btn btn--lg" href="mailto:${site.email}">Write a mail</a>
`)}</section>

<section class="sec sec--tight">${wrap(`
  ${cards([
    { title: 'In the app', body: 'Help &amp; Support answers the common questions. The About screen shows the version number. Put it in your mail.' },
    { title: 'Android app', body: `If the Android app has a problem, you can also write to us on <a href="${site.playStoreUrl}" rel="noopener">Google Play</a>.` },
    { title: 'Your data', body: 'Read the <a href="/privacy-policy">privacy policy</a>, or ask us to <a href="/data-deletion">delete your account and data</a>.' },
  ])}
  ${related('Asked most often', [
    { href: '/pricing', label: 'What it costs' },
    { href: '/compare/inventory-management-software-vs-excel#move', label: 'How to bring a list from Excel' },
    { href: '/features/ai-inventory-assistant', label: FREE_FOR_ALL ? 'What Nova, the assistant, costs' : 'Which plans have Nova, the assistant' },
    { href: '/features/gst-billing-and-invoicing#tax', label: 'GST on the bill' },
    { href: '/faq', label: 'All questions' },
  ])}
`)}</section>`,
};

const notFound = {
  path: '/404',
  file: '404.html',
  title: 'Page Not Found — SmartShelfKart',
  description: 'This page is not here. Go to the first page of SmartShelfKart.',
  noindex: true,
  skipSitemap: true,
  trail: [{ href: '/', label: 'Home' }],
  body: `
<section class="hero">${wrap(`
  <h1>This page is not here</h1>
  <p class="hero__lead">The link may be old, or the address has a mistake in it.</p>
  <div class="btnrow" style="margin-top:24px">
    <a class="btn btn--lg" href="/">Go to the first page</a>
    <a class="btn btn--ghost btn--lg" href="${site.appUrl}" data-app-link>Open the app</a>
  </div>
  ${related('Or go here', [
    { href: '/features', label: 'What it does' },
    { href: '/pricing', label: 'What it costs' },
    { href: '/tools', label: 'Free calculators' },
    { href: '/blog', label: 'Guides' },
  ])}
`)}</section>`,
};

/* ------------------------------------------------------------------ */
/* /compare/switch-from-billing-apps                                   */
/* ------------------------------------------------------------------ */

const switchFaqs = [
  { q: 'Can I bring a Vyapar or myBillBook backup?', a: 'No, a backup file cannot be read. Save the product and party lists there as Excel or CSV, and bring those.' },
  { q: 'Can my CA get GSTR or Tally files?', a: 'Yes, both come from Tax summary. You or your CA file the GST return on the GST site, and import the Tally file in Tally.' },
  { q: 'Will it cost more after the first year?', a: `${PRICE} We tell you before anything changes, and you can still take your list out.` },
];

const switchApps = {
  path: '/compare/switch-from-billing-apps',
  file: 'compare/switch-from-billing-apps.html',
  title: 'Switching From a Billing App — SmartShelfKart',
  description:
    'Moving from Vyapar, myBillBook, Tally or Khatabook: bring your product and party lists in Excel, get GSTR and Tally files, and pay no fee for each device.',
  trail: [
    { href: '/', label: 'Home' },
    { href: '/compare/switch-from-billing-apps', label: 'Switching apps' },
  ],
  priority: '0.8',
  changefreq: 'monthly',
  ogType: 'article',
  published: '2026-12-21',
  schema: [
    articleLd({
      path: '/compare/switch-from-billing-apps',
      title: 'Switching from a billing app to SmartShelfKart',
      description: 'What to check before leaving a billing or stock app, and what SmartShelfKart actually exports.',
      published: '2026-12-21',
    }),
    faqLd(switchFaqs),
  ],
  body: `
<section class="hero" style="padding-bottom:30px">${wrap(`
  <h1>Moving from another billing app</h1>
  <p class="hero__lead">Shops often look for a new app when each phone costs extra, or when the second year costs more. Some must even pay to get their own list out. Here is what to check.</p>
`)}</section>

<section class="sec sec--tight">${wrap(
    `<p class="meta"><time datetime="2026-12-21">Published ${humanDate('2026-12-21')}</time></p>
  ${toc([
    { id: 'checks', label: 'Four things to check' },
    { id: 'devices', label: 'No fee for each phone' },
    { id: 'excel', label: 'Excel in and out' },
    { id: 'ca', label: 'Files for your CA' },
    { id: 'credit', label: 'Who owes you money' },
    { id: 'move', label: 'How to move' },
  ])}
  <div class="prose">
  <h2 id="checks">Four things to check</h2>
  <p>Before you leave Vyapar, myBillBook or another app, ask this about the old app and about the new one:</p>
  <ol>
  <li>Can I take out my product list and my books without paying?</li>
  <li>Does every phone or computer cost extra?</li>
  <li>Can my CA get GSTR or Tally files? A PDF of each bill is not enough.</li>
  <li>Can I see who owes me, and send a statement?</li>
  </ol>
  <p>We cannot tell you what other apps cost. Prices change, so check their own site. Here are our answers.</p>

  <h2 id="devices">No fee for each phone</h2>
  <p>You open SmartShelfKart in the browser at <a href="${site.appUrl}" data-app-link>smartshelfkart.com/app</a>, or in the Android app from Google Play. Both show the same shop, so a sale at the counter is in the office right away.</p>
  <p>${FREE_FOR_ALL ? 'It costs nothing, on as many phones and computers as you like.' : 'The plans limit <a href="/pricing">people, products, bills and orders</a>. They do not count phones or computers.'}</p>

  <h2 id="excel">Excel in and out</h2>
  <p><b>Bring your list</b> reads .xlsx and .csv files. It knows the product and party lists that you save from Vyapar, myBillBook, TallyPrime or Khatabook. What a party still owed there (the opening balance) is the first line in their khata, and it is paid first.</p>
  <p><b>Take your list out</b> gives you your products, your customers and suppliers with what is still open, the bills of a month, and your stock history. Change prices in the file and bring it back: only what you changed is changed. Both are there ${inEveryPlan}. Try it on the first day.</p>

  <h2 id="ca">Files for your CA</h2>
  <p>You find these in <b>Tax summary</b>:</p>
  <ul>
  <li><b>GSTR-1</b> in Excel, with B2B, B2C, credit and debit notes, and HSN.</li>
  <li><b>GSTR-3B</b> in Excel, with the tax on sales, the tax you can claim, and what is left to pay.</li>
  <li><b>Tally XML</b> for TallyPrime or Tally.ERP 9. You import it in Tally yourself. There is no live link.</li>
  </ul>
  <p>From a bill you can also get the ${whole('e-invoice')} or ${whole('e-way bill')} file (JSON).</p>
  <div class="callout"><p><b>SmartShelfKart does not file ${whole('GSTR-1')} or ${whole('GSTR-3B')}.</b> You or your CA file the return on the GST site. You also upload the ${whole('e-invoice')} or ${whole('e-way bill')} file yourself. The IRN comes from the government site, not from us.</p></div>

  <h2 id="credit">Who owes you money</h2>
  <p><b>Who owes</b> shows what each customer owes, how late it is, and the limit you gave. You can send a reminder on WhatsApp, or make a statement as a PDF. What you must pay to suppliers is on the same page, in a list of its own.</p>
  <p>In a new shop the limits may be off. In Settings, open <b>What the app shows</b> and switch on <b>Sell on credit (udhaar)</b>.</p>

  <h2 id="move">How to move</h2>
  <ol>
  <li><b>Save your product list</b> from the old app as Excel or CSV. Save the party list too, if you want your customers and suppliers. A backup file cannot be read.</li>
  <li><b>Clean the file.</b> One row for each product or party, no merged cells.</li>
  <li><b>Bring it in.</b> Before anything is saved, the app shows you one of your own products and asks if it is right. Then count your stock once, and start with that count.</li>
  <li><b>Make new bills here.</b> Old bills stay in the old app. Save them from there if you need them.</li>
  </ol>
  </div>
  ${related('Keep reading', [
    { href: '/features/gst-billing-and-invoicing', label: 'GST bills, GSTR and Tally files' },
    { href: '/compare/inventory-management-software-vs-excel', label: 'Inventory software vs Excel' },
    { href: '/compare/free-inventory-management-software-india', label: 'What “free” means in inventory software' },
    { href: '/pricing', label: 'What SmartShelfKart costs' },
  ])}`,
    'wrap--narrow'
  )}</section>

${section({ alt: true, title: 'Questions', body: faqBlock(switchFaqs) })}
${cta()}`,
};

export default [blogIndex, vsExcel, freeIndia, switchApps, about, contact, notFound];
