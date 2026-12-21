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
    a: 'Yes. Invoices carry your GSTIN, a tax rate on each line, HSN where you have entered it, and a CGST/SGST split for a sale inside your state or IGST for a sale outside it. Tax Summary reports output and input tax by rate, and can export GSTR-1 and GSTR-3B Excel workbooks plus e-invoice JSON for you to upload. It does not file the return on the GST portal for you.',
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
    a: 'Yes. Import from Excel reads an .xlsx file and creates products in bulk; Update from Excel matches on SKU or barcode and edits what already exists, so a supplier price list becomes a single bulk update rather than hundreds of edits. Export to Excel goes the other way whenever you want your data back.',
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
  <p class="hero__lead">Free stock and GST billing for Indian shops. Invoice at the counter, see live stock and real margin, WhatsApp the bill or PO, and scan a supplier bill instead of typing every line.</p>
  ${offerBlock}
  <div class="btnrow hero__cta">
    <a class="btn btn--lg" href="${site.appUrl}" data-app-link>Start Free in 30 Seconds</a>
    <a class="btn btn--ghost btn--lg" href="${site.playStoreUrl}" rel="noopener">Get it on Google Play</a>
  </div>
  <p class="hero__note">Web app: <a href="${site.appUrl}" data-app-link>smartshelfkart.com/app</a> &middot; Android on Google Play &middot; Nothing to install for the browser</p>
  <ul class="hero__points">
    <li><b>Fast GST billing</b><span>GSTIN, tax on each line, CGST/SGST or IGST on the invoice.</span></li>
    <li><b>Live stock and real margin</b><span>Quantity updates as you sell. Profit uses the cost snapshotted at sale.</span></li>
    <li><b>1-tap WhatsApp share</b><span>Send the invoice or purchase order, with a UPI link when you have saved one.</span></li>
    <li><b>Scan the supplier bill</b><span>Photo or PDF in, lines filled, you review and confirm. No typing every item.</span></li>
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
    ['Tax Summary', 'Output and input tax by rate, plus GSTR-1 and GSTR-3B Excel export.'],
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
    ['Credit and reminders', 'Outstanding, overdue, and a WhatsApp reminder from the same record.'],
    ['Day book', 'Cash in and out for the day, next to the bills that caused it.'],
  ])}</div>
  </div>
  <p style="margin-top:26px"><a href="/features">See the full feature list &rarr;</a> &middot; <a href="/features/gst-billing-and-invoicing">How GST billing works &rarr;</a></p>`,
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
    <div class="card"><h3>Wholesale</h3><p>Sales orders, part payments, customer statements, credit notes and ageing — plus a WhatsApp reminder when a party is overdue.</p></div>
    <div class="card"><h3>More than one person on the counter</h3><p>Invite staff, give each a role, and keep an audit log of who changed what. The phone on the floor and the browser in the office share one live count.</p></div>
    <div class="card"><h3>Leaving a bill book or a sheet</h3><p>Import the catalogue from Excel. Keep exporting whenever you want the data back. The reports only become useful after real sales and receipts are in.</p></div>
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
      'Free GST billing and live stock for kirana, pharmacy, hardware and wholesale shops. See real margins, share invoices on WhatsApp, and scan supplier bills.',
    priority: '1.0',
    changefreq: 'weekly',
    trail: [{ href: '/', label: 'Home' }],
    schema: [softwareLd(), faqLd(faqs)],
    script: bootScript,
    body,
  },
];
