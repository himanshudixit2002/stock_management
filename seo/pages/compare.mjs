import { site, plans } from '../site.mjs';
import {
  rupees, allFree, listPriceRange, listLabel, shortLabel, aiTiers, nonAiTiers,
} from '../plans.mjs';
import { faqLd } from '../layout.mjs';
import { FREE_FOR_ALL, IF_IT_CHANGES, inEveryPlan, invitePlain } from '../program.mjs';
import {
  section, wrap, cards, faqBlock, cta, related, table, toc, articleLd,
} from '../blocks.mjs';

const FREE = allFree(plans);
const RANGE = listPriceRange(plans);
const AI = aiTiers(plans);
const NO_AI = nonAiTiers(plans);
const SWITCH = 'Bring my list from Excel';
const PUBLISHED = '2026-12-21';

const starterUsers = plans[0].limits['Team members'];
/** "3 people", "any number of people": who may sign in on the smallest plan. */
const starterPeople = starterUsers === 'Unlimited' ? 'any number of people' : `${starterUsers} people`;

const priceCell = FREE_FOR_ALL ? 'Free for everyone' : FREE ? `${rupees(0)} while we are launching. Later ${RANGE}` : `List prices ${RANGE}`;

/* The names stay in one piece. A line may end after a hyphen, and a narrow cell
   would show "GSTR-" with "3B" under it. */
const whole = (name) => `<span style="white-space:nowrap">${name}</span>`;
const gstReturn = `Makes ${whole('GSTR-1')}, ${whole('GSTR-3B')} and ${whole('e-invoice')} files. You or your CA file the return`;

const switchCta = () =>
  cta({
    title: 'Bring your list from Excel',
    body: 'Open your shop and add the Excel list you already have. You can take it out again on any day.',
    link: { href: '/pricing', label: 'See the price' },
  });

const switchHeroCtas = `
  <div class="btnrow" style="margin-top:24px">
    <a class="btn btn--lg" href="${site.appUrl}" data-app-link>${SWITCH}</a>
    <a class="btn btn--ghost btn--lg" href="/pricing">See the price</a>
  </div>`;

/* site.css gives every table a least width, so on a phone the last column slides
   out of sight. The three columns here have a few words in a cell. They fit a
   phone 360px wide when the cells have a little less air. The last line is for
   the same phone set to large display, which leaves 320px. */
const head = `<style>
.prose .tablewrap table { min-width: 0; margin: 0; }
@media (max-width: 480px) { .prose .tablewrap th, .prose .tablewrap td { padding: 12px; } }
@media (max-width: 340px) { .prose .tablewrap th, .prose .tablewrap td { padding: 10px 6px; } .prose .tablewrap table { font-size: .95rem; } }
</style>`;

const moreAboutMoving =
  '<p>Old bills stay in the old app. Read more about <a href="/compare/switch-from-billing-apps">moving from another app</a>.</p>';

const importStep =
  '<li>Use <b>Bring your list</b> in SmartShelfKart. It reads .xlsx and .csv files. If a product is already there, the app finds it by its code, its barcode or its name. Before anything is saved it shows you one of your own products and asks if it is right.</li>';

const gstRateStep =
  '<li>The GST rates come with the file. 12% and 28% have ended for most goods, so the app asks you what those products have now.</li>';

const calculatorStrip = () =>
  section({
    alt: true,
    title: 'Free calculators',
    lead: 'They tell you how much to keep and when to buy again. You type in your own numbers.',
    body: cards([
      { title: 'Safety stock calculator', body: 'How much extra stock to keep, and what it costs.', href: '/tools/safety-stock-calculator', more: 'Open' },
      { title: 'Reorder point calculator', body: 'When to buy again.', href: '/tools/reorder-point-calculator', more: 'Open' },
      { title: 'EOQ calculator', body: 'How much to buy each time.', href: '/tools/economic-order-quantity-calculator', more: 'Open' },
      { title: 'Inventory turnover calculator', body: 'How fast your stock sells.', href: '/tools/inventory-turnover-calculator', more: 'Open' },
    ]),
  });

const otherComparisons = (except) =>
  [
    { href: '/compare/smartshelfkart-vs-vyapar', label: 'SmartShelfKart vs Vyapar' },
    { href: '/compare/smartshelfkart-vs-mybillbook', label: 'SmartShelfKart vs myBillBook' },
    { href: '/compare/smartshelfkart-vs-khatabook', label: 'SmartShelfKart vs Khatabook' },
    { href: '/compare/inventory-management-software-vs-excel', label: 'Inventory software vs Excel' },
    { href: '/pricing', label: 'What SmartShelfKart costs' },
    { href: '/features', label: 'Everything SmartShelfKart does' },
  ].filter((l) => l.href !== except);

/* ------------------------------------------------------------------ */
/* /compare/smartshelfkart-vs-vyapar                                   */
/* ------------------------------------------------------------------ */

const vyaparFaqs = [
  {
    q: 'Is SmartShelfKart a Vyapar alternative for GST billing?',
    a: 'Yes, if you want GST bills and stock in one app. It does not file the GST return for you.',
  },
  {
    q: FREE_FOR_ALL ? 'Do batch and expiry cost extra?' : 'Are batch and expiry in every plan?',
    a: FREE_FOR_ALL ? 'No. Every feature is free for everyone.' : `Yes.${NO_AI ? ` But Nova, the AI assistant, is not. It comes with ${AI}, not with ${NO_AI}.` : ''}`,
  },
  {
    q: 'Does SmartShelfKart replace Vyapar accounting?',
    a: 'No, it does not keep full accounts. It has GST bills, payments, credit notes, stock, orders and reports. For the accounts the law asks for, keep your accountant or your accounting app.',
  },
];

const vsVyapar = {
  path: '/compare/smartshelfkart-vs-vyapar',
  file: 'compare/smartshelfkart-vs-vyapar.html',
  title: 'SmartShelfKart vs Vyapar — Honest Comparison',
  description:
    'SmartShelfKart vs Vyapar for Indian shops: GST billing, stock, batch and expiry, users and devices side by side, and when Vyapar is the better choice.',
  trail: [
    { href: '/', label: 'Home' },
    { href: '/compare/smartshelfkart-vs-vyapar', label: 'vs Vyapar' },
  ],
  priority: '0.8',
  changefreq: 'monthly',
  ogType: 'article',
  published: PUBLISHED,
  head,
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
  <h1 style="max-width:22ch">SmartShelfKart vs Vyapar</h1>
  <p class="hero__lead">Many shops use Vyapar for GST bills and accounts. SmartShelfKart does GST bills and stock together, on the phone and on the computer.</p>
  ${switchHeroCtas}
`)}</section>

<section class="sec sec--tight">${wrap(
    `${toc([
      { id: 'fit', label: 'Which one is for you' },
      { id: 'side', label: 'Side by side' },
      { id: 'switch', label: 'How to move from Vyapar' },
    ])}
  <div class="prose">
  <h2 id="fit">Which one is for you</h2>
  <p><b>Use Vyapar</b> if you mainly need GST bills and accounts, and you are happy with its plans.</p>
  <p><b>Use SmartShelfKart</b> if several people work with your stock, or if your goods have expiry dates.</p>
  <p>In SmartShelfKart, bills and stock use one product list. Make a bill, and the stock goes down. Count the soap with your phone, and the counter soon shows the new number.</p>

  <h2 id="side">Side by side</h2>
  <div class="callout"><p><b>Check Vyapar's own site before you decide.</b> Its features, prices and rules for devices depend on the plan, and they change. So we show no Vyapar prices here.</p></div>
  ${table(
    ['', 'Vyapar', 'SmartShelfKart'],
    [
      ['Made for', 'GST bills and accounts', 'GST bills and stock'],
      ['Works on', 'Computer and phone. Check the plan', 'Browser and Android app'],
      ['Several people', 'Depends on the plan and extras', `Yes, each with a role. ${FREE_FOR_ALL ? 'As many as you like' : `${shortLabel(plans[0])} is for ${starterPeople}`}`],
      ['Fee for each device', 'Check their site', 'None'],
      ['Stock', 'Depends on the plan', 'Stock in and out, transfers, counting, reorder'],
      ['Batch and expiry', 'Check the plan', `Yes, ${inEveryPlan}. The app warns you before the date`],
      ['GST bill', 'Its main strength', 'GSTIN, HSN, tax on each line, CGST/SGST or IGST'],
      ['GST return', 'Check their site', gstReturn],
      ['Excel in and out', 'Check the plan', `Yes, ${inEveryPlan}`],
      ['Price today', 'Check their site', priceCell],
    ]
  )}

  <h2 id="switch">How to move from Vyapar</h2>
  <ol>
  <li>Save your item list from Vyapar as an Excel file. Keep the name, code (SKU) or barcode, unit, prices and quantity.</li>
  <li>Put one product in one row. Do not merge cells or mark things with colours.</li>
  ${importStep}
  ${gstRateStep}
  <li>If the quantities are old, count the shelf once.</li>
  <li>Use both apps until you trust the new numbers. Then stop one, because two lists never stay the same.</li>
  </ol>
  ${moreAboutMoving}
  </div>`,
    'wrap--narrow'
  )}</section>

${calculatorStrip()}

${section({ title: 'Questions', body: faqBlock(vyaparFaqs) })}
<section class="sec sec--tight">${wrap(related('More to compare', otherComparisons('/compare/smartshelfkart-vs-vyapar')), 'wrap--narrow')}</section>
${switchCta()}`,
};

/* ------------------------------------------------------------------ */
/* /compare/smartshelfkart-vs-mybillbook                               */
/* ------------------------------------------------------------------ */

const billFaqs = [
  {
    q: 'Is SmartShelfKart a myBillBook alternative?',
    a: 'Yes, if you want GST bills, stock, Fast POS, batch and expiry in one app.',
  },
  {
    q: 'Is SmartShelfKart free to start?',
    a: FREE_FOR_ALL
      ? `Yes. Every feature is free for everyone, and you need no card. ${IF_IT_CHANGES}${invitePlain ? ` ${invitePlain}` : ''}`
      : FREE
      ? `Yes. Every plan is ${rupees(0)} while we are launching, the biggest one too. You need no card. Later the plans cost ${RANGE}. We tell you before that starts.`
      : `Today's prices are on our price page. The list prices are ${RANGE}.`,
  },
  ...(FREE_FOR_ALL ? [] : [{
    q: 'What do I get in a bigger plan?',
    a: `Room for more people, products, bills and orders. The <a href="/pricing">price page</a> shows the limits. Nova, the AI assistant, comes with ${AI}${NO_AI ? `, not with ${NO_AI}` : ''}. Stock, Fast POS, GST bills, batch and expiry, and Excel export are in every plan and cost nothing extra.`,
  }]),
];

const vsMyBillBook = {
  path: '/compare/smartshelfkart-vs-mybillbook',
  file: 'compare/smartshelfkart-vs-mybillbook.html',
  title: 'SmartShelfKart vs myBillBook — Comparison',
  description:
    'SmartShelfKart vs myBillBook for small shops in India: GST billing, stock, counter sales, batch and expiry side by side, and what SmartShelfKart costs.',
  trail: [
    { href: '/', label: 'Home' },
    { href: '/compare/smartshelfkart-vs-mybillbook', label: 'vs myBillBook' },
  ],
  priority: '0.8',
  changefreq: 'monthly',
  ogType: 'article',
  published: PUBLISHED,
  head,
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
  <h1 style="max-width:22ch">SmartShelfKart vs myBillBook</h1>
  <p class="hero__lead">Many Indian shops use myBillBook for GST bills. SmartShelfKart has GST bills, stock, counter sales, batch and expiry${FREE_FOR_ALL ? '' : ' in every plan'}. ${
    FREE_FOR_ALL ? 'It is free for everyone.' : FREE ? `All plans are ${rupees(0)} while we are launching.` : `The list prices are ${RANGE}.`
  }</p>
  ${switchHeroCtas}
`)}</section>

<section class="sec sec--tight">${wrap(
    `${toc([
      { id: 'fit', label: 'Which one is for you' },
      { id: 'side', label: 'Side by side' },
      { id: 'switch', label: 'How to move from myBillBook' },
    ])}
  <div class="prose">
  <h2 id="fit">Which one is for you</h2>
  <p><b>Use myBillBook</b> if you mainly need GST bills. If it already makes your bills and you need no more help with stock, stay with it. That can be cheaper for you.</p>
  <p><b>Use SmartShelfKart</b> if the bill and the shelf no longer match, or if you write expiry dates in a notebook. Here the bill and the stock are in one app.</p>

  <h2 id="side">Side by side</h2>
  <div class="callout"><p><b>Check myBillBook's own site before you decide.</b> Some of its plans may have stock, counter sales and batches. Plans and prices change, so also look at what you pay when you renew. We show no myBillBook prices here.</p></div>
  ${table(
    ['', 'myBillBook', 'SmartShelfKart'],
    [
      ['Made for', 'GST bills for small businesses', 'GST bills and stock'],
      ['Price today', 'Check their site', FREE_FOR_ALL ? 'Free for everyone' : FREE ? `${rupees(0)} in every plan` : 'See our price page'],
      ...(FREE_FOR_ALL ? [] : [[
        FREE ? 'Price later' : 'List price',
        'Check their site, also for renewal',
        `${plans.map((p) => `${shortLabel(p)}&nbsp;${listLabel(p).replace('/mo', '')}`).join(', ')} a&nbsp;month`,
      ]]),
      ['To start', 'Check for a free plan or trial', `${invitePlain ? 'An invitation, your' : 'Your'} email address, no card`],
      ['Stock', 'Check the plan', 'Stock in and out, orders, counting, reorder, stock value'],
      ['Counter sales', 'Check the plan', `Fast POS, ${inEveryPlan}`],
      ['Batch and expiry', 'Check the plan', `Yes, ${inEveryPlan}`],
      ['Excel export', 'Check the plan', `Yes, ${inEveryPlan}`],
      ['GST return', 'Check their site', gstReturn],
    ]
  )}

  <h2 id="switch">How to move from myBillBook</h2>
  <ol>
  <li>Save your items from myBillBook as an Excel file.</li>
  <li>Put one product in one row, with the code (SKU) or barcode, the prices and the quantity.</li>
  ${importStep}
  ${gstRateStep}
  <li>If the file is old, count the shelf once.</li>
  </ol>
  ${moreAboutMoving}
  </div>`,
    'wrap--narrow'
  )}</section>

${calculatorStrip()}

${section({ title: 'Questions', body: faqBlock(billFaqs) })}
<section class="sec sec--tight">${wrap(related('More to compare', otherComparisons('/compare/smartshelfkart-vs-mybillbook')), 'wrap--narrow')}</section>
${switchCta()}`,
};

/* ------------------------------------------------------------------ */
/* /compare/smartshelfkart-vs-khatabook                                */
/* ------------------------------------------------------------------ */

const khataFaqs = [
  {
    q: 'Is SmartShelfKart a Khatabook alternative?',
    a: 'Yes, if you now need stock, GST bills and payment reminders in one app.',
  },
  {
    q: 'Does SmartShelfKart send WhatsApp reminders?',
    a: "Yes, when you press the button. It is on the bill and on the customer's page. You can also send bills and a low-stock list on WhatsApp.",
  },
  {
    q: 'Can I keep Khatabook for udhaar and use SmartShelfKart for stock?',
    a: 'Yes, for a short time. Two apps soon show different numbers. SmartShelfKart also shows what each customer owes. It counts the bills you make there, not the old udhaar.',
  },
];

const vsKhatabook = {
  path: '/compare/smartshelfkart-vs-khatabook',
  file: 'compare/smartshelfkart-vs-khatabook.html',
  title: 'SmartShelfKart vs Khatabook — Comparison',
  description:
    'SmartShelfKart vs Khatabook for Indian shops: udhaar khata, stock, GST billing and WhatsApp reminders side by side, and when Khatabook is enough.',
  trail: [
    { href: '/', label: 'Home' },
    { href: '/compare/smartshelfkart-vs-khatabook', label: 'vs Khatabook' },
  ],
  priority: '0.8',
  changefreq: 'monthly',
  ogType: 'article',
  published: PUBLISHED,
  head,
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
  <h1 style="max-width:22ch">SmartShelfKart vs Khatabook</h1>
  <p class="hero__lead">Khatabook is a digital khata for udhaar. SmartShelfKart is for shops that need stock, GST bills and WhatsApp payment reminders in one app.</p>
  ${switchHeroCtas}
`)}</section>

<section class="sec sec--tight">${wrap(
    `${toc([
      { id: 'fit', label: 'Which one is for you' },
      { id: 'side', label: 'Side by side' },
      { id: 'switch', label: 'How to move from Khatabook' },
    ])}
  <div class="prose">
  <h2 id="fit">Which one is for you</h2>
  <p><b>Use Khatabook</b> if you only need to write down who owes you money and send a reminder. Many shops start with it.</p>
  <p><b>Use SmartShelfKart</b> if you also want to know what is on the shelf and what you really earned. GST bills are in the same app, so you do not need a second one.</p>

  <h2 id="side">Side by side</h2>
  <div class="callout"><p><b>Check Khatabook's own site before you decide.</b> Its plans, reminders and rules for export change. We show no Khatabook prices here.</p></div>
  ${table(
    ['', 'Khatabook', 'SmartShelfKart'],
    [
      ['Made for', 'Digital khata and udhaar', 'Stock, GST bills and counter sales'],
      ['Udhaar', 'Its main strength', 'Bills, payments and a statement for each customer'],
      ['Stock', 'Not its first job. Check their site', 'How many are left, after every stock in and stock out'],
      ['GST bill', 'Check the plan', 'GSTIN, HSN, tax on each line, CGST/SGST or IGST'],
      ['Batch and expiry', 'Check their site', `Yes, ${inEveryPlan}`],
      ['WhatsApp reminders', 'Often used for this. Check their site', 'Yes, you send them. No extra cost'],
      ['Sales calls', 'Ask them', 'None. We help by <a href="/contact">email or in the app</a>'],
      ['Excel export', 'Check the plan', `Products and reports, ${inEveryPlan}, at no extra cost`],
      ['Price today', 'Check their site', priceCell],
    ]
  )}

  <h2 id="switch">How to move from Khatabook</h2>
  <ol>
  <li>Save what Khatabook gives you as Excel or CSV: your customers, and the item list if there is one.</li>
  <li>If your stock is in another file, clean that file first. Put one product in one row, with its name, barcode and quantity.</li>
  <li>Use <b>Bring your list</b> in SmartShelfKart. It reads .xlsx and .csv files. You can also paste lines like "Ramesh 450".</li>
  <li>The old udhaar comes along. It stands as the first line in the khata of each customer, and when they pay, it is paid first. If the file does not say who owes whom, the app asks you once.</li>
  <li>Was it the wrong file? Take it back with one tap. What was paid since stays.</li>
  <li>Make new bills in SmartShelfKart. When money is due, send the reminder from there, on WhatsApp.</li>
  </ol>
  ${moreAboutMoving}
  </div>`,
    'wrap--narrow'
  )}</section>

${calculatorStrip()}

${section({ title: 'Questions', body: faqBlock(khataFaqs) })}
<section class="sec sec--tight">${wrap(related('More to compare', otherComparisons('/compare/smartshelfkart-vs-khatabook')), 'wrap--narrow')}</section>
${switchCta()}`,
};

export default [vsVyapar, vsMyBillBook, vsKhatabook];
