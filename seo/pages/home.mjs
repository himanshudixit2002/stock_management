import { site, plans, promo } from '../site.mjs';
import { rupees, priceLabel, listLabel, allFree, listPriceRange, aiTiers, isDiscounted } from '../plans.mjs';

const FREE = allFree(plans);
const RANGE = listPriceRange(plans);
const AI = aiTiers(plans);
import { faqLd, esc } from '../layout.mjs';
import {
  section, wrap, cards, featureList, faqBlock, cta, softwareLd, table,
} from '../blocks.mjs';

const faqs = [
  {
    q: 'Is SmartShelfKart free?',
    a: `Yes. Every plan tier is priced at ${rupees(0)} during the current launch period, including the tiers that normally carry a list price of up to ${listPriceRange(plans).split(' to ').slice(-1)[0].replace(' a month', '')} a month. You do not need a card to create a workspace, and nothing expires into a paywall without notice.`,
  },
  {
    q: 'How fast can I start billing?',
    a: 'Signup asks for an email, a password and an optional shop name. After that you pick a shop type — kirana, pharmacy, hardware or general retail — and you can raise a GST invoice from the same catalogue as your stock. The web app runs in the browser; the Android app is on Google Play.',
  },
  {
    q: 'Does it make GST invoices?',
    a: 'Yes. Invoices carry your GSTIN, a tax rate on each line, HSN where you have entered it, and a CGST/SGST split for a sale inside your state or IGST for a sale outside it. Tax Summary reports output and input tax by rate. It does not file the return on the GST portal for you.',
  },
  {
    q: 'Can I export GSTR-1, GSTR-3B or Tally files?',
    a: 'Yes. From Tax Summary you can export a GSTR-1 Excel workbook (B2B, B2C, credit/debit notes and HSN summary) and a GSTR-3B summary workbook, plus a Tally XML voucher file for TallyPrime or Tally.ERP 9. From an invoice you can export e-invoice JSON (version 1.1) and e-way bill JSON. You or your CA still upload and file on the GST, IRP and e-way bill portals.',
  },
  {
    q: 'Can I see who owes what, and send a statement?',
    a: 'Yes. Credit Control shows each customer against the limit and payment terms you set, with a WhatsApp reminder when money is due. Ageing splits receivables and payables into Not due, 1–30, 31–60, 61–90 and 90+ days. Customer and vendor statements print as PDFs for a chosen period.',
  },
  {
    q: 'Can I send the bill on WhatsApp?',
    a: 'Yes. From an invoice you can share a WhatsApp message with the total, amount due and a UPI pay link when you have saved a UPI ID. Purchase orders can be shared the same way, in English or Hinglish. Payment reminders go out from the invoice and from credit control.',
  },
  {
    q: 'Can I scan a supplier bill instead of typing it?',
    a: 'Yes. Photograph the bill, pick it from the gallery, or upload a PDF. SmartShelfKart reads the supplier, bill number, date, lines and totals, then shows you a review screen. Nothing is written to stock until you confirm. You can correct a line before that.',
  },
  {
    q: 'Does it work without installing anything?',
    a: 'Yes. The web app runs in any modern browser at smartshelfkart.com/app. The Android app on Google Play is the same product against the same database — stock counted on a phone on the floor shows up on the office browser immediately.',
  },
  {
    q: 'Can Nova answer in Hinglish?',
    a: `Yes. Nova is the built-in inventory assistant. Ask in English or Hinglish — “low stock dikhao”, “aaj kitna maal bika” — and it answers from your live stock and sales, not from a guess. It is included on ${AI}.`,
  },
  {
    q: 'Can I move my existing spreadsheet in?',
    a: 'Yes. Import from Excel reads an .xlsx or .csv file. It can take the SmartShelfKart template, or an item or party list exported from Vyapar, myBillBook, TallyPrime or Khatabook, and columns can be remapped before import. Opening balances on a party list are saved in the party notes. Update from Excel takes the .xlsx catalogue you downloaded, matches existing products, and edits what already exists. Export writes the catalogue back out as .xlsx or .csv. None of these three screens is locked behind a paid tier.',
  },
  {
    q: 'Do I pay extra for each phone or computer?',
    a: 'No. Web, Android and iOS open the same live workspace. Plans limit team members, products and monthly documents — not devices. Invite staff, give each a role, and the phone on the floor and the browser in the office share one count.',
  },
  {
    q: 'Can I switch from a billing app such as Vyapar or myBillBook?',
    a: 'Yes, if what you need is GST billing, live stock, party credit and a way to get the books out again. Import from Excel can read an item or party list exported from Vyapar, myBillBook, TallyPrime or Khatabook as .xlsx or .csv. It does not read a proprietary backup file, and historical invoices stay in the old app. Opening balances on a party list are saved in the party notes. Keep exporting whenever you want the data back, and hand your CA the GSTR workbooks or the Tally XML. SmartShelfKart does not file the GST return for you.',
  },
  {
    q: 'Does it handle barcodes?',
    a: 'Yes. On Android and iOS the camera scans the barcode directly. On the web a USB or Bluetooth barcode scanner works as a keyboard wedge — focus the field, scan, and the product is found. Each product can carry both a SKU and a barcode.',
  },
  {
    q: 'Is my data isolated from other businesses?',
    a: 'Yes. Every record is scoped to a company workspace, and access is enforced in Firestore security rules on the server — not merely hidden in the interface. A user who is not a member of your workspace cannot read a single document in it.',
  },
];

const offerBlock = `
  <div class="offer">
    <p class="offer__kicker">${FREE ? '₹0 Founding User · Free Launch' : 'Current launch pricing'}</p>
    <p class="offer__line">${FREE
      ? `Every plan is <b>${rupees(0)}</b> right now. No card. Start in the browser or on Google Play.`
      : `Plans currently run from ${RANGE}.`}</p>
    ${promo ? `<p class="offer__promo"><b>${esc(promo.headline)}.</b> ${esc(promo.subtext)}</p>` : ''}
  </div>`;

const body = `
<section class="hero hero--home">${wrap(`
  <p class="eyebrow">For kirana, pharmacy, hardware and wholesale shops</p>
  <h1>GST bills, live stock, and the profit you actually kept</h1>
  <p class="hero__lead">Free stock and GST billing for Indian shops. Invoice at the counter, export GSTR workbooks and Tally XML for your CA, track who owes what, and bring the catalogue in from Excel without an export paywall.</p>
  ${offerBlock}
  <div class="btnrow hero__cta">
    <a class="btn btn--lg" href="${site.appUrl}" data-app-link>Start Free in 30 Seconds</a>
    <a class="btn btn--ghost btn--lg" href="${site.playStoreUrl}" rel="noopener">Get it on Google Play</a>
  </div>
  <p class="hero__note">Web app: <a href="${site.appUrl}" data-app-link>smartshelfkart.com/app</a> &middot; Android on Google Play &middot; Same workspace on iOS &middot; Nothing to install for the browser</p>
  <ul class="hero__points">
    <li><b>Fast GST billing</b><span>GSTIN, tax on each line, CGST/SGST or IGST on the invoice.</span></li>
    <li><b>GSTR and Tally export</b><span>GSTR-1 and GSTR-3B Excel workbooks, plus Tally XML for your CA.</span></li>
    <li><b>Credit, ageing, statements</b><span>Who owes what, how overdue it is, and a PDF statement for the party.</span></li>
    <li><b>Excel in and out</b><span>Import, bulk-update and export .xlsx. Not locked behind a paid tier.</span></li>
  </ul>
`)}</section>

${section({
  alt: true,
  eyebrow: 'The daily mess',
  title: 'The shop is busy. The numbers are somewhere else.',
  lead: 'A bill book, a stock register and a WhatsApp chat with the supplier can run a counter for a while. They stop agreeing the day you need to know what you sold, what is left, and what you actually earned.',
  body: `<div class="grid">
    <div class="card"><h3>The bill and the shelf disagree</h3><p>You sold the last strip, but the register still shows two. The next customer is told it is in stock, and it is not.</p></div>
    <div class="card"><h3>Margin is a guess</h3><p>You know the selling price. You do not always know the cost that was on the shelf that day, so “profit” is whatever is left in the drawer.</p></div>
    <div class="card"><h3>Supplier bills eat the evening</h3><p>Every purchase bill is typed again: item, quantity, rate, tax. One missed line and stock is wrong for the rest of the week.</p></div>
    <div class="card"><h3>The invoice never reaches the party</h3><p>A handwritten slip is photographed, or a PDF sits on the phone. The customer asks for the bill again, and the due amount is argued from memory.</p></div>
  </div>`,
})}

${section({
  eyebrow: 'What the shop gets',
  title: 'Bill, stock, purchase and profit on one record',
  lead: 'Every sale, receipt and correction writes to the same ledger. That is why the stock on the counter, the invoice you sent, and the profit report can be checked against each other.',
  body: `<div class="grid grid--2">
  <div class="card"><h3>GST billing at counter speed</h3><p style="margin-bottom:14px">Raise the invoice from a sale, a sales order, or a walk-in POS bill. Tax sits on the line. The printed bill and the on-screen bill show the same GSTIN and the same split.</p>${featureList([
    ['GST invoice', 'Your GSTIN, party GSTIN, per-line tax, HSN when you have entered it.'],
    ['CGST / SGST or IGST', 'Split from your state and the place of supply.'],
    ['Fast POS', 'A counter sale that cuts stock and produces the bill.'],
    ['Tax Summary', 'Output and input tax by rate, with GSTR-1 and GSTR-3B Excel export.'],
    ['Tally XML', 'Sales, purchase, credit-note and debit-note vouchers for TallyPrime or Tally.ERP 9.'],
  ])}</div>
  <div class="card"><h3>Stock that matches the shelf</h3><p style="margin-bottom:14px">Receive, sell, transfer, adjust and write off damage. Each movement has a reason. Low stock uses a threshold per product, not one number for the whole shop.</p>${featureList([
    ['Live quantity', 'The count changes when stock actually moves.'],
    ['Barcode scan', 'Phone camera on Android, USB scanner on the web.'],
    ['Batch and expiry', 'Dated stock for pharmacy and food, with alerts before it expires.'],
    ['Reorder', 'A suggested quantity from how the product has actually been selling.'],
  ])}</div>
  <div class="card"><h3>Supplier bill in, stock updated</h3><p style="margin-bottom:14px">Photograph the bill, pick a gallery image, or upload a PDF. The scan fills supplier, bill number, date, lines and totals. You review every line, then confirm. Stock and the purchase bill write only after that.</p>${featureList([
    ['Scan Supplier Bill', 'On Stock In, and from Nova.'],
    ['Review before commit', 'Correct a line, match a product, then confirm.'],
    ['Purchase orders', 'Raise a PO and share it on WhatsApp with the supplier.'],
    ['Excel import', 'Load or update the catalogue from a spreadsheet when you already have one.'],
  ])}</div>
  <div class="card"><h3>Profit you can open and check</h3><p style="margin-bottom:14px">Profit &amp; Loss uses the cost snapshotted when the item sold, so a later purchase price does not rewrite last month’s margin. Open a figure and walk it back to the sale.</p>${featureList([
    ['Realized margin', 'Selling price against the cost held at the time of sale.'],
    ['WhatsApp invoice', 'Total, amount due, and a UPI pay link when a UPI ID is saved.'],
    ['Credit Control', 'Limit, terms, hold, and a WhatsApp reminder when a party is overdue.'],
    ['Statements and ageing', 'Customer and vendor PDFs, plus receivables and payables in age buckets.'],
  ])}</div>
  </div>
  <p style="margin-top:26px"><a href="/features">See the full feature list &rarr;</a> &middot; <a href="/features/gst-billing-and-invoicing">How GST billing works &rarr;</a> &middot; <a href="/compare/switch-from-billing-apps">Switching from a billing app &rarr;</a></p>`,
})}

${section({
  alt: true,
  eyebrow: 'For the CA and the credit book',
  title: 'The invoice is only useful if the quarter and the party both add up',
  lead: 'A GST bill that cannot leave the app is a bill your accountant has to retype. A credit sale with no limit, no ageing and no statement is a conversation you will have from memory.',
  body: `<div class="grid grid--2">
  <div class="card"><h3>GST compliance files, not a portal login</h3><p style="margin-bottom:14px">Tax Summary reads issued invoices for the month, quarter or financial year. Drafts and cancelled documents stay out. From that screen you export the files a CA actually asks for.</p>${featureList([
    ['GSTR-1 workbook', 'Excel sheets for B2B, B2C, credit and debit notes, and HSN summary.'],
    ['GSTR-3B workbook', 'A summary of outward tax, eligible input tax, and net payable for the period.'],
    ['Tally XML', 'Voucher import for TallyPrime or Tally.ERP 9. You import the file; there is no live Tally sync.'],
    ['E-invoice and e-way JSON', 'Version 1.1 e-invoice JSON and e-way bill JSON from the invoice, for you to upload.'],
  ])}</div>
  <div class="card"><h3>Credit Control and party ageing</h3><p style="margin-bottom:14px">Wholesale runs on credit. The same invoices that raised the bill also decide who is near a limit, who is overdue, and what the statement should say.</p>${featureList([
    ['Credit Control', 'Outstanding against the limit, a warning near the limit or after 30 days overdue, and a block when the limit is crossed or 60 days have passed.'],
    ['Party ageing', 'Receivables and payables kept apart, in Not due, 1–30, 31–60, 61–90 and 90+ day buckets.'],
    ['Customer statement', 'A running account for a chosen period, including credit notes, as a PDF.'],
    ['Vendor statement', 'The same running account on the purchase side, as a PDF.'],
  ])}</div>
  </div>
  <div class="callout callout--warn" style="margin-top:22px"><p><b>What this is not.</b> SmartShelfKart prepares the invoice, the Excel workbooks, the Tally XML and the JSON files. It does not file GSTR-1 or GSTR-3B on the GST portal, and it does not generate an IRN on the IRP. You or your CA still upload and file.</p></div>`,
})}

${section({
  eyebrow: 'Leaving a billing app',
  title: 'Bring the catalogue in. Keep a way to take the books out.',
  lead: 'Indian shops often leave a billing or stock app because every extra phone is another fee, the renewal is higher than the first year, or export is locked until you pay. SmartShelfKart is built so those three traps are not how the product works.',
  body: `<div class="grid">
    <div class="card"><h3>One workspace, not a fee per device</h3><p>Open the same live workspace in the browser, on Android, and on iOS. Plans cap team members, products and monthly documents. They do not charge per phone or per computer. Roles decide which screens each person can open.</p></div>
    <div class="card"><h3>Excel import, update and export</h3><p>Import an .xlsx or .csv catalogue, including an item or party list exported from Vyapar, myBillBook, TallyPrime or Khatabook. Download the catalogue as .xlsx, edit it, and upload it back with Update from Excel. Export the catalogue as .xlsx or .csv whenever you want the data back. These screens are not locked behind a paid tier.</p></div>
    <div class="card"><h3>Files your CA can use</h3><p>GSTR-1 and GSTR-3B Excel workbooks, Tally XML vouchers, and e-invoice or e-way bill JSON. The books can leave with you. Filing on the government portals is still done by you or your CA.</p></div>
    <div class="card"><h3>What a switch actually takes</h3><p>Export the item list, and the party list if you need it, from the old app as Excel or CSV. Import from Excel can read those lists. It does not read a proprietary backup. Historical invoices stay in the old app, and opening balances on a party list are saved in the party notes.</p></div>
  </div>
  <p style="margin-top:22px"><a href="/compare/switch-from-billing-apps">How switching from a billing app works &rarr;</a></p>`,
})}

${section({
  alt: true,
  eyebrow: 'How it works',
  title: 'Open the shop workspace, then bill',
  body: `<div class="grid">
    <div class="card"><h3>1. Start free</h3><p>Email, password, optional shop name. No card. The workspace is yours, and other shops cannot see it.</p></div>
    <div class="card"><h3>2. Pick the shop type</h3><p>Kirana, pharmacy, hardware or general retail. Categories and units are filled in so you are not starting from a blank catalogue.</p></div>
    <div class="card"><h3>3. Load stock</h3><p>Scan a supplier bill, import Excel, or add items with barcode, cost, price and a low-stock level.</p></div>
    <div class="card"><h3>4. Bill and share</h3><p>Sell at the counter, send the GST invoice on WhatsApp, and check today’s stock and margin from the same phone.</p></div>
  </div>`,
})}

${section({
  eyebrow: 'Who it is for',
  title: 'Built for the shops that cannot wait on an ERP rollout',
  lead: 'If you bill at a counter, buy from suppliers, and need to know what is left on the shelf tonight, this is the size of business SmartShelfKart is for.',
  body: `<div class="grid">
    <div class="card"><h3>Kirana and grocery</h3><p>Fast POS, kg and pack units, low-stock alerts, and a GST bill the customer can take on WhatsApp.</p></div>
    <div class="card"><h3>Pharmacy and medical</h3><p>Batch and expiry carried through every movement, strip and bottle units, and a warning before dated stock becomes a write-off.</p></div>
    <div class="card"><h3>Hardware and spare parts</h3><p>A wide catalogue, barcode or SKU lookup, purchase orders to suppliers, and stock that still makes sense when the same item sits in two places.</p></div>
    <div class="card"><h3>Wholesale</h3><p>Sales orders, part payments, Credit Control, customer and vendor statements, credit notes and party ageing — plus a WhatsApp reminder when a party is overdue.</p></div>
    <div class="card"><h3>More than one person on the counter</h3><p>Invite staff, give each a role, and keep an audit log of who changed what. Web, Android and iOS share one live workspace. There is no per-device fee.</p></div>
    <div class="card"><h3>Leaving a bill book, a sheet, or a billing app</h3><p>Import the catalogue from Excel. Keep exporting whenever you want the data back. Hand the CA a GSTR workbook or Tally XML. The reports only become useful after real sales and receipts are in.</p></div>
  </div>`,
})}

${section({
  alt: true,
  eyebrow: 'Nova',
  title: 'Ask the shop a question in English or Hinglish',
  lead: 'Nova is the built-in assistant. It reads your live stock and sales and answers in the language you used. It is included on ' + AI + '. The numbers it quotes are the same numbers the reports use.',
  body: `<div class="grid grid--2">
    <div class="card"><h3>Ask what happened</h3><p>&ldquo;Low stock dikhao.&rdquo; &ldquo;Aaj kitna maal bika?&rdquo; &ldquo;Which items lost money last month?&rdquo; &ldquo;Is supplier se is quarter kitna maal aaya?&rdquo;</p></div>
    <div class="card"><h3>Ask it to prepare a change</h3><p>Describe a stock adjustment and Nova prepares an action card for you to confirm. Nothing is written without that confirmation. If a product is not in your catalogue, it says so instead of inventing one.</p></div>
  </div>
  <p style="margin-top:22px"><a href="/features/ai-inventory-assistant">How Nova works &rarr;</a></p>`,
})}

${section({
  eyebrow: 'Pricing',
  title: FREE ? '₹0 Founding User · Free Launch' : 'Plans and pricing',
  lead: `${plans.length} tiers exist, with list prices of ${RANGE}. ${FREE ? `All ${plans.length} are currently set to ${rupees(0)} while the product is in its launch period — including the tiers with Nova.` : 'Current prices are shown below.'}`,
  body:
    (promo ? `<div class="promo"><p class="promo__head">${esc(promo.headline)}</p><p class="promo__sub">${esc(promo.subtext)}</p></div>` : '') +
    table(
      ['Plan', 'List price', 'Now', 'Team members', 'Products'],
      plans.map((p) => [
        esc(p.label),
        isDiscounted(p)
          ? `<span style="text-decoration:line-through;opacity:.6">${listLabel(p)}</span>`
          : listLabel(p),
        `<b>${priceLabel(p)}</b>`,
        esc(p.limits['Team members']),
        esc(p.limits.Products),
      ])
    ) + `<p class="tablehint">Scroll the table sideways to see team and product limits.</p><p><a href="/pricing">Full plan comparison, limits and what happens after launch &rarr;</a></p>`,
})}

${section({
  alt: true,
  eyebrow: 'Free tools',
  title: 'Free calculators, no sign-up',
  lead: 'Work out reorder point, safety stock, order quantity and turnover in the browser. Nothing you type is sent anywhere. Use them even if you never create a workspace.',
  body: cards([
    { icon: 'alert', title: 'Reorder point calculator', body: 'The stock level at which you should place the next order, from your lead time, demand and service level.', href: '/tools/reorder-point-calculator', more: 'Calculate' },
    { icon: 'shield', title: 'Safety stock calculator', body: 'How much buffer you need to hit a chosen service level given how variable your demand and lead time actually are.', href: '/tools/safety-stock-calculator', more: 'Calculate' },
    { icon: 'layers', title: 'EOQ calculator', body: 'The order quantity that balances what ordering costs against what holding costs, using the Wilson formula.', href: '/tools/economic-order-quantity-calculator', more: 'Calculate' },
    { icon: 'chart', title: 'Inventory turnover calculator', body: 'How many times a year your stock sells through, and how many days of supply that leaves on the shelf.', href: '/tools/inventory-turnover-calculator', more: 'Calculate' },
  ]),
})}

${section({
  eyebrow: 'Guides',
  title: 'How inventory management actually works',
  lead: 'Practical explanations of the methods the software implements — written so you could apply them on paper if you had to.',
  body: cards([
    { title: 'What is inventory management?', body: 'The whole discipline in one page: what it covers, the terms that matter, and the four decisions every stock system exists to answer.', href: '/blog/what-is-inventory-management', more: 'Read the guide' },
    { title: 'The reorder point formula', body: 'Why lead time demand plus safety stock is the whole formula, and the three ways businesses get it wrong.', href: '/blog/reorder-point-formula', more: 'Read the guide' },
    { title: 'Safety stock, properly', body: 'Where the service-level Z-score comes from, and why a flat "two weeks of cover" costs you money at both ends.', href: '/blog/safety-stock-formula', more: 'Read the guide' },
    { title: 'ABC analysis', body: 'Sorting a catalogue by the value it actually carries, so your counting effort goes where the money is.', href: '/blog/abc-analysis-inventory', more: 'Read the guide' },
    { title: 'Inventory turnover ratio', body: 'What the number means, what counts as good in your sector, and why days-of-supply is easier to act on.', href: '/blog/inventory-turnover-ratio', more: 'Read the guide' },
    { title: 'Moving off a spreadsheet', body: 'An honest comparison — what Excel is genuinely better at, and the specific point at which it stops being enough.', href: '/compare/inventory-management-software-vs-excel', more: 'Read the comparison' },
    { title: 'Switching from a billing app', body: 'What to check before you leave a per-device billing app: item and party lists from Excel, GSTR and Tally files, and one live workspace across devices.', href: '/compare/switch-from-billing-apps', more: 'Read the comparison' },
  ]),
})}

${section({
  alt: true,
  title: 'Common questions',
  body: faqBlock(faqs),
})}

${cta({
  title: 'Start free in 30 seconds',
  body: `Open the web app, or install from Google Play. Every plan is ${FREE ? rupees(0) : 'shown on the pricing page'} during launch. No card required.`,
  primary: { href: site.appUrl, label: 'Start Free in 30 Seconds' },
  secondary: { href: site.playStoreUrl, label: 'Get it on Google Play' },
})}
`;

/* Client-side routing courtesies. Neither is user-agent based, so a crawler
   always gets the same page a signed-out visitor gets.
     1. Old bookmarks are of the form "/#/home" — the app used a hash router
        and the server never saw the fragment. Forward those to /app.
     2. A signed-in visitor who typed the bare domain wants the app, not the
        brochure. We look for a Firebase auth session in IndexedDB. An internal
        referrer means the visitor navigated here on purpose (clicked the logo,
        came from a guide), so we leave them alone — that also makes a redirect
        loop between / and /app impossible. */
const bootScript = `<script>
(function(){
  if(location.pathname!=='/')return;
  var h=location.hash;
  if(h&&h.charAt(1)==='/'){location.replace('/app'+h);return;}
  if(location.search)return;
  try{
    var r=document.referrer;
    if(r&&r.indexOf(location.origin)===0)return;
  }catch(e){}
  function go(){location.replace('/app');}
  function scan(){
    try{
      var q=indexedDB.open('firebaseLocalStorageDb');
      q.onupgradeneeded=function(){try{q.transaction.abort();}catch(e){}};
      q.onsuccess=function(){
        var db=q.result;
        try{
          if(!db.objectStoreNames.contains('firebaseLocalStorage')){db.close();return;}
          var k=db.transaction('firebaseLocalStorage','readonly')
                  .objectStore('firebaseLocalStorage').getAllKeys();
          k.onsuccess=function(){
            var hit=(k.result||[]).some(function(x){
              return String(x).indexOf('firebase:authUser:')===0;});
            db.close();
            if(hit)go();
          };
          k.onerror=function(){db.close();};
        }catch(e){try{db.close();}catch(_){}}
      };
    }catch(e){}
  }
  try{
    if(indexedDB.databases){
      indexedDB.databases().then(function(list){
        if((list||[]).some(function(d){return d.name==='firebaseLocalStorageDb';}))scan();
      }).catch(function(){});
    }else{scan();}
  }catch(e){}
})();
</script>`;

export default [
  {
    path: '/',
    file: 'index.html',
    title: 'GST Billing & Stock App for Indian Shops | SmartShelfKart',
    ogTitle: 'SmartShelfKart — GST billing, live stock and profit for Indian shops',
    description:
      'Free GST billing and live stock for Indian shops. Export GSTR-1, GSTR-3B and Tally XML, track party credit, and move a catalogue in from Excel.',
    priority: '1.0',
    changefreq: 'weekly',
    trail: [{ href: '/', label: 'Home' }],
    schema: [softwareLd(), faqLd(faqs)],
    script: bootScript,
    body,
  },
];
