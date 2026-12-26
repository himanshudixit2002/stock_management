import { site, plans } from '../site.mjs';
import { rupees, allFree, aiTiers, nonAiTiers } from '../plans.mjs';
import { faqLd } from '../layout.mjs';
import { FREE_FOR_ALL } from '../program.mjs';
import { section, wrap, faqBlock, cta, related, table } from '../blocks.mjs';
import { pictures } from '../scenes.mjs';

const AI = aiTiers(plans);
const NO_AI = nonAiTiers(plans);
const FREE = allFree(plans);

/* A table of a few short words fits on a phone as it is. The least width that
   tables have in site.css would make it scroll sideways there, and their margin
   leaves an empty strip under the last line. */
const smallTable = (headers, rows) =>
  table(headers, rows).replace('<table>', '<table style="min-width:0;margin:0">');

/**
 * A feature page. It opens with the hour of the day page it belongs to: the
 * same ground (`hour`, 1 to 6) and the same picture. `crumb` is its short name.
 */
function featurePage({ slug, title, crumb, hour, picture, h1, description, lead, sections, faqs, links }) {
  const path = '/features/' + slug;
  const trail = [
    { href: '/', label: 'Home' },
    { href: '/features', label: 'What it does' },
    { href: path, label: crumb },
  ];
  const body = `
<section class="hour hour--${hour} hour--top">${wrap(`
  <div class="hour__words">
    <h1>${h1}</h1>
    <p>${lead}</p>
    <a class="btn btn--lg" href="${site.appUrl}?go=start" data-app-link>Open my shop</a>
  </div>
  <div class="hour__art">${pictures[picture]()}</div>
`)}</section>
<section class="sec">${wrap(`<div class="prose">${sections}</div>${related('Keep reading', links)}`, 'wrap--narrow')}</section>
${section({ alt: true, title: 'Questions', body: faqBlock(faqs) })}
${cta()}`;

  return {
    path,
    file: 'features/' + slug + '.html',
    title,
    description,
    trail,
    priority: '0.8',
    changefreq: 'monthly',
    schema: [faqLd(faqs)],
    body,
  };
}

/* ------------------------------------------------------------------ */
/* individual feature pages                                            */
/* ------------------------------------------------------------------ */

const barcode = featurePage({
  slug: 'barcode-inventory-management',
  title: 'Barcode Inventory Management — Scan Stock In and Out',
  crumb: 'Barcodes',
  hour: 2,
  picture: 'scan',
  h1: 'Barcodes, with just your phone.',
  description:
    'Scan barcodes with a phone camera or a USB barcode scanner. Sell, add stock or take it out, count the shelf, and print your own barcode labels.',
  lead: 'Point the phone at the barcode. The product comes up, and you sell it, add it or count it.',
  sections: `
<h2 id="two-ways">Phone or scanner, both work</h2>
<ul>
<li><b>In the Android app</b>, the phone’s camera is the scanner. There is nothing extra to buy.</li>
<li><b>On a computer</b>, use a USB or Bluetooth barcode scanner. Nearly all of them work like a keyboard, so there is nothing to install. A cheap one is fine.</li>
</ul>
<p>If a label is torn, type the code.</p>

<h2 id="where-scanning-lands">What a scan does</h2>
${smallTable(
  ['Where you scan', 'What happens'],
  [
    ['Fast POS', 'The item goes on the bill with its price, and the total goes up.'],
    ['Scan a code', 'The product comes up. You see how many are left. Add stock, take it out, or correct the count.'],
    ['Products', 'The list shows this product. Open it to see its price and its history.'],
  ]
)}

<h2 id="counting">Count your shelf</h2>
<p>Open Count stock. Choose the whole shop, one category or one place. Go to the shelf and write down how many are really there. The app shows what is missing, what is too much, and by how many.</p>
<p>When you finish, the app changes the stock to what you counted. It writes down that this came from a count, on which day, and who did it.</p>

<h2 id="labels">Goods without a barcode</h2>
<p>Loose dal and your own packets have no barcode. Give each one a code of your own (SKU) and print labels with it. You can also work without barcodes, because every product can be found by its name.</p>

<h2 id="ledger">Every change is written down</h2>
<p>When you add, sell or correct stock, the app writes down how many, when, why, and who did it. If a number looks wrong, you can go back and see what happened. The <a href="/features/inventory-reports-and-analytics">reports</a> use the same record.</p>
<p>To find mistakes early, read <a href="/blog/stock-audit-cycle-counting">how often to count your stock</a>.</p>`,
  faqs: [
    { q: 'Which barcodes can the camera read?', a: 'The usual ones on packets: EAN-13, EAN-8, UPC-A and Code 128. It also reads QR codes. A USB scanner types in whatever it can read.' },
    { q: 'What if two products have the same barcode?', a: 'This happens, for example with goods you packed again. Fast POS and Scan a code tell you, and you pick the right one.' },
    { q: 'Can I scan without internet?', a: 'Yes. You can still find a product and sell in Fast POS. The bills are sent when the internet is back. Adding stock needs the internet. The app is not made for long times without internet.' },
    { q: 'Can I print barcode labels?', a: 'Yes. The app makes a PDF for A4 sheets: 12, 24 or 40 labels on a sheet, or 8 strips for the shelf. Choose Code 128, EAN-13 or QR. If your thermal printer needs another size, take your product list out as an Excel file. The barcodes are in it. They are not in the CSV file.' },
  ],
  links: [
    { href: '/features/low-stock-alerts-and-reorder-points', label: 'Low stock and what to buy' },
    { href: '/blog/barcode-inventory-system-guide', label: 'Guide: how to start with barcodes' },
    { href: '/blog/stock-audit-cycle-counting', label: 'Guide: how to count your stock' },
    { href: '/features', label: 'Everything it does' },
  ],
});

const lowStock = featurePage({
  slug: 'low-stock-alerts-and-reorder-points',
  title: 'Low Stock Alerts & Reorder Points — SmartShelfKart',
  crumb: 'Low stock',
  hour: 3,
  picture: 'low',
  h1: 'Low stock, told in time.',
  description:
    'Give each product its own limit and get low stock alerts. See what to reorder, how much to buy, and which batches will expire soon.',
  lead: 'Every product has its own limit. When it falls under that, you hear about it, and you see how much to buy.',
  sections: `
<h2 id="threshold">Each product has its own limit</h2>
<p>Biscuits that sell all day may need a limit of 60. A spare part that sells slowly may need only 2. You set the limit on each product. If the supplier takes long, set it higher.</p>
<p>The <a href="/tools/reorder-point-calculator">free reorder point calculator</a> helps you find the number. <a href="/blog/reorder-point-formula">This guide</a> explains how it is worked out.</p>

<h2 id="the-list">The Low Stock list</h2>
<p>Open Low Stock to see everything that is under its limit. The most urgent is at the top. The app also tells you how many products are finished, because there you are losing sales today.</p>

<h2 id="reorder">How much to buy</h2>
<p>The page To buy says how much to buy of each product that is low. It goes by what you really sold in the last weeks. When a product becomes slow, the number gets smaller, so your money does not get stuck in it.</p>
<p>You can change every number. Then make a <a href="/features/purchase-orders-and-sales-orders">purchase order</a> from it.</p>
<p>The page How long stock lasts (a stock forecast) counts the days until each product is finished, if it keeps selling as it does now. So you see early if the supplier needs longer than that.</p>

<h2 id="expiry">Goods with an expiry date</h2>
<p>For medicines, food or cosmetics, save the batch number and the expiry date. Expiring soon warns you before the date comes. Then you can still sell the goods cheaper or give them back to the supplier.</p>

<h2 id="tuning">Set many limits at once</h2>
<ul>
<li><b>Change together:</b> pick many products and say "enough for 7 days". Each one gets its own limit, by how much of it sells. Or give them all the same number.</li>
<li><b>Bring your list:</b> take your list out to Excel, write the limits there, and bring it in again.</li>
</ul>
<p>Set the limit with care for the few products that bring most of your money. <a href="/blog/abc-analysis-inventory">ABC analysis</a> shows you which ones. The rest can stay on the usual limit.</p>`,
  faqs: [
    { q: 'What limit does a new product get?', a: 'The usual one. You set it once for the shop, and every new product starts with it. You can change it on the product.' },
    { q: 'Do I get an alert, or must I look myself?', a: 'Both. While the app is open, it shows alerts for low stock and for expiry. The Low Stock list is the one to trust, so look at it before you order.' },
    { q: 'How does the app know how much I should buy?', a: 'From what you sold in the last weeks, and from what is left now. When you sell more or less, the number changes too. It is only a suggestion.' },
    { q: 'Does it order from the supplier by itself?', a: 'No. Nothing goes to a supplier until you make a purchase order and send it.' },
  ],
  links: [
    { href: '/tools/reorder-point-calculator', label: 'Free calculator: when to reorder' },
    { href: '/tools/safety-stock-calculator', label: 'Free calculator: safety stock' },
    { href: '/blog/reorder-point-formula', label: 'Guide: reorder point formula' },
    { href: '/features/purchase-orders-and-sales-orders', label: 'Purchase orders and sales orders' },
  ],
});

const orders = featurePage({
  slug: 'purchase-orders-and-sales-orders',
  title: 'Purchase Orders & Sales Orders — Inventory Order Management',
  crumb: 'Orders',
  hour: 1,
  picture: 'goodsIn',
  h1: 'What you ordered. What they ordered.',
  description:
    'Purchase orders for suppliers, sales orders for customers. Take goods in parts, keep stock aside, make the bill from the order, and note returns.',
  lead: 'Purchase orders for your suppliers, sales orders for your customers. When the goods move, the stock moves with them.',
  sections: `
<h2 id="po">Buying with a purchase order</h2>
<p>Write down what you want from the supplier, how many, and at what price. The order stays a draft until you send it.</p>
<p>Say you ordered 100 and only 80 came. You enter 80. The stock goes up by 80, and the order stays open for the other 20. When they come, the order is closed.</p>

<h2 id="so">Selling with a sales order</h2>
<p>When you confirm a customer’s order, the goods are kept aside. So the last piece is not promised to two customers.</p>
<p>When you send the goods, the stock goes down. You make the bill from the order, so nobody has to type it again.</p>

<h2 id="returns">When goods are returned</h2>
${smallTable(
  ['Return', 'Stock', 'Money'],
  [
    ['From a customer, still good', 'Goes up again', 'Credit note, if the bill is not paid yet'],
    ['From a customer, damaged', 'Counts as damage', 'Credit note, if the bill is not paid yet'],
    ['To the supplier', 'Goes down', 'Noted on the purchase'],
  ]
)}
<p>Damage is kept apart from counting mistakes. So you can see how much you really lose, and why.</p>

<h2 id="parties">Customers and suppliers</h2>
<p>For a supplier, you see what you bought, at what price, and if they sent all you ordered. For a customer, you see their orders and bills, what they paid and what they still owe. You can send the customer a statement of the bills and payments.</p>

<h2 id="earned">What you earned</h2>
<p>The app knows the price you paid and the price you charged. So <a href="/features/inventory-reports-and-analytics">Profit &amp; Loss</a> can show what you earned.</p>`,
  faqs: [
    { q: 'Can I make a purchase order from the low stock list?', a: 'Yes. To buy puts what is low on the list of its supplier, and says how much. You can change it before you send it on WhatsApp.' },
    { q: 'Can I make a bill without an order?', a: 'Yes. A bill can come from a sales order, or you make one on its own.' },
    { q: 'Can I keep something aside without an order?', a: 'Yes, with Keep stock aside. The app notes who kept it aside and why. Free or send makes it free to sell again.' },
    { q: 'Can I see old buying prices?', a: 'Yes. When goods come in, the app keeps the price you paid. So you see how the price changed over time.' },
  ],
  links: [
    { href: '/features/gst-billing-and-invoicing', label: 'GST bills' },
    { href: '/features/low-stock-alerts-and-reorder-points', label: 'Low stock and what to buy' },
    { href: '/features/inventory-reports-and-analytics', label: 'Reports and profit' },
    { href: '/blog/what-is-inventory-management', label: 'Guide: what is inventory management?' },
  ],
});

const billing = featurePage({
  slug: 'gst-billing-and-invoicing',
  title: 'Billing & GST Invoicing From Your Inventory — SmartShelfKart',
  crumb: 'GST bills',
  hour: 2,
  picture: 'sell',
  h1: 'GST bills, ready in seconds.',
  description:
    'Make GST invoices with CGST, SGST or IGST. Get GSTR-1, GSTR-3B and Tally XML files, send bills on WhatsApp, and see who still has to pay.',
  lead: 'Tap what is sold. The tax is worked out, the stock goes down, and the bill goes to paper or to WhatsApp.',
  sections: `
<h2 id="where-from">Making and sending a bill</h2>
<ul>
<li><b>At the counter:</b> sell in Fast POS and the bill is ready.</li>
<li><b>From a sales order:</b> the items, quantities and prices are already filled in.</li>
<li><b>On its own:</b> an invoice without any order.</li>
</ul>
<p>You can send the bill on WhatsApp. The customer sees the total and what is still to pay. If you saved your UPI ID, there is also a link to pay.</p>

<h2 id="tax">The GST on the bill</h2>
<p>Each item can have its own GST rate. Your GSTIN is printed on the bill, and so is the HSN code if you entered one. A sale in your own state has CGST and SGST. A sale to another state has IGST.</p>
<p>Tax summary adds up the GST you took and the GST you paid, for each rate. Choose a month, a quarter or a financial year.</p>

<h2 id="files">GSTR, Tally and e-invoice files</h2>
${smallTable(
  ['File', 'What is in it'],
  [
    ['GSTR-1 (Excel)', 'B2B and B2C bills, credit and debit notes, HSN summary'],
    ['GSTR-3B (Excel)', 'GST on sales and on purchases, after credit and debit notes, and what is left to pay'],
    ['Tally XML', 'Sales, purchases, credit and debit notes'],
    ['e-invoice JSON', 'One bill for the e-invoice portal (NIC version 1.1)'],
    ['e-way bill JSON', 'One bill for the e-way bill portal'],
  ]
)}
<p>You find the first three in Tax summary, and the last two on the bill itself. When the portal gives you an IRN or an e-way bill number, you can save it on the bill.</p>
<div class="callout callout--warn"><p><b>The app does not file your GST return.</b> It makes the bills and the files. The GSTR files are for you and your CA, who files the return on the GST site. You upload the e-invoice and e-way bill files on their portals (IRP) yourself.</p></div>

<h2 id="money">Who owes you</h2>
<p>Write down each payment, also when the customer pays only a part. The app shows what is left.</p>
<ul>
<li><b>Who owes</b> (party ageing) shows who is late and for how long: up to 30, 60 or 90 days, or more. The money you will get and the money you must pay are kept apart.</li>
<li><b>Udhaar limits:</b> give each customer a limit and a time to pay. The app warns you near the limit, or when a bill is 30 days late. It allows no new credit over the limit, at 60 days late, or when you stop the customer yourself.</li>
<li><b>Statements:</b> the bills and payments of one customer or one supplier, as a PDF you can send.</li>
</ul>
<p>When money is due, send a reminder on WhatsApp.</p>

<h2 id="stock">Bill and stock go together</h2>
<p>When you sell something, the app takes it out of the stock. It also knows what you paid when you <a href="/features/purchase-orders-and-sales-orders">bought the goods</a>. So <a href="/features/inventory-reports-and-analytics">Profit &amp; Loss</a> can show what each product earned.</p>`,
  faqs: [
    { q: 'Does SmartShelfKart file my GST return?', a: 'No. It makes the bills and the files. You or your CA file the return on the GST portal.' },
    { q: 'Can I take my bills to Tally?', a: 'Yes. Tax summary makes a Tally XML file for TallyPrime or Tally.ERP 9, and you import it in Tally yourself. There is no live link between the two. Drafts, cancelled bills, delivery challans and proformas are left out.' },
    { q: 'Must I enter the GST rate each time?', a: 'No. You set your usual rate once. Change it only where an item has another rate.' },
    { q: 'How do I correct an invoice I already sent?', a: 'Make a credit note. It lowers what the customer owes. The old bill stays as it is, so an auditor can see both.' },
    { q: 'Can I put my shop name and GSTIN on the bill?', a: 'Yes. You enter your shop name, address and GSTIN once, in Settings under Bills and GST. They are then on every bill.' },
  ],
  links: [
    { href: '/features/purchase-orders-and-sales-orders', label: 'Purchase orders and sales orders' },
    { href: '/features/inventory-reports-and-analytics', label: 'Reports and profit' },
    { href: '/compare/switch-from-billing-apps', label: 'Moving from another billing app' },
    { href: '/pricing', label: 'What it costs' },
    { href: '/features', label: 'Everything it does' },
  ],
});

const reports = featurePage({
  slug: 'inventory-reports-and-analytics',
  title: 'Inventory Reports — P&L, ABC, Valuation, Party Ageing',
  crumb: 'Reports',
  hour: 5,
  picture: 'close',
  h1: 'What you sold. What you earned.',
  description:
    'Profit and loss by product, ABC analysis, stock value, party ageing and dead stock. All worked out from your own bills and stock, never typed in.',
  lead: 'Every number comes from your own bills and stock, so it can be checked.',
  sections: `
<h2 id="which">Which report tells you what</h2>
<p>You never type a profit or a stock value. The app works them out from what you bought and sold.</p>
${smallTable(
  ['Report', 'What it tells you'],
  [
    ['My shelves', 'How your stock is doing'],
    ['Profit &amp; Loss', 'What you really earned'],
    ['Best sellers (ABC analysis)', 'The few products that bring most of the money'],
    ['Stock value (valuation)', 'What all your goods are worth'],
    ['Who owes (party ageing)', 'Who pays late, and by how many days'],
    ['Stock not selling (dead stock)', 'What nobody buys, and the money stuck in it'],
    ['Damage report', 'What broke or spoiled, and where'],
    ['What was changed (price history)', 'What you paid and charged before, and the way back'],
    ['Stock history (stock ledger)', 'Stock in and stock out of one product'],
    ['Stock changes', 'What came in and went out, in the whole shop'],
    ['Who did what', 'Who changed what, and when'],
  ]
)}

<h2 id="pl">Profit on each product</h2>
<p>To show a profit, the app needs two prices: what you paid and what you charged. Then you see what you earned on each product, in each category, and in the days you choose. Sometimes the product you sell most is the one you earn least on.</p>

<h2 id="abc">The products that bring the most money</h2>
<p>Often about one product in five brings most of the money. The report Best sellers (ABC analysis) shows you which ones. Count these more often, and set their low stock limits with care. <a href="/blog/abc-analysis-inventory">This guide</a> shows how it is done.</p>

<h2 id="ledger">When a number looks wrong</h2>
<p>Open the stock history of that product. It shows what came in and what went out, in order. Each line says why, from which bill or order, and who did it. Most of the time it is a delivery nobody wrote down, or a sale written down twice.</p>`,
  faqs: [
    { q: 'Can I take the reports out to Excel?', a: 'Yes. Your products, your customers and suppliers with what is still open, the bills of a month and the stock changes come out as Excel or CSV. Some other reports come out as CSV. Tax summary makes Excel files for GSTR-1 and GSTR-3B, and an XML file for Tally.' },
    { q: 'How does the app know what my stock is worth?', a: 'It takes what is in the shop now, at your buying price.' },
    { q: 'I keep goods in two places. Can I see both?', a: 'Yes. You see the stock of each place, and of all places together. When you move goods to another place, that is written down too.' },
    { q: 'Can I see who changed something?', a: 'Yes. Who did what shows who changed something, and when. Stock changes shows every piece that moved, day by day. What was changed shows who changed a price, and puts it back.' },
    { q: 'Does Nova give the same numbers?', a: 'Yes. <a href="/features/ai-inventory-assistant">Nova</a> uses the same bills and stock as the reports.' },
  ],
  links: [
    { href: '/blog/abc-analysis-inventory', label: 'Guide: ABC analysis' },
    { href: '/blog/inventory-turnover-ratio', label: 'Guide: inventory turnover ratio' },
    { href: '/tools/inventory-turnover-calculator', label: 'Free calculator: stock turnover' },
    { href: '/features/ai-inventory-assistant', label: 'Nova, the assistant' },
  ],
});

const ai = featurePage({
  slug: 'ai-inventory-assistant',
  title: 'Nova — AI Inventory Assistant You Can Ask in Plain Language',
  crumb: 'Nova',
  hour: 6,
  picture: 'ask',
  h1: 'Ask Nova about your shop.',
  description:
    'Nova is the AI assistant for your shop. Ask about your stock and sales in English or Hinglish. It changes stock only after you confirm.',
  lead: 'Nova is the assistant in the app. Ask in English or Hindi what sold, what is low or who owes you. The answer comes from your own bills.',
  sections: `
<h2 id="two-jobs">What you can ask</h2>
<p>Ask the way you would ask a helper:</p>
<ul>
<li>“What did I earn last month?”</li>
<li>“What has not sold for 90 days?”</li>
<li>“Who owes me the most?”</li>
</ul>
<p>A question only gives you an answer. It changes nothing in your shop.</p>

<h2 id="cards">Nothing changes until you say yes</h2>
<p>You can also give Nova work, like “Add 20 soap to stock” or “Mark 5 atta as damaged”. Nova then shows you a card with the product, how many, and the new stock. Read it, and correct it if something is wrong. The stock changes only when you confirm.</p>
<p>The change is then in your history, like any other.</p>

<h2 id="grounded">Where the numbers come from</h2>
<p>Nova uses the same bills and stock as the reports, so the numbers must match. If they do not, the mistake is ours.</p>
<p>Nova does not make up products. If it cannot find a name on your list, it asks you.</p>

<h2 id="availability">${FREE_FOR_ALL ? 'What Nova costs' : 'Which plans have Nova'}</h2>
${
      FREE_FOR_ALL
        ? '<p>Nova is <a href="/pricing">free for everyone</a>, like the rest of the app. She has a limit for each month, because every answer costs us money.</p>'
        : `<p>Nova comes with <b>${AI}</b>.${NO_AI ? ` It does not come with ${NO_AI}.` : ''}${FREE ? ` Every plan costs ${rupees(0)} while we are launching, so you can try Nova now.` : ''} See <a href="/pricing">what is in each plan</a>.</p>`
    }`,
  faqs: [
    { q: 'Can I ask in Hindi or Hinglish?', a: 'Yes. Ask in English, in Hindi, or in both mixed, the way you talk in the shop.' },
    { q: 'Can I say “reorder everything that is low”?', a: 'Yes. Nova takes only products that are on your own list, and shows them to you before anything happens.' },
    { q: 'Can Nova see other shops?', a: 'No. Nova reads only your shop. Each time, the server first checks that you belong to it. Nobody in another shop gets answers about yours.' },
    { q: 'Is my data used to train an AI?', a: 'No. Nova reads your data only to answer you.' },
  ],
  links: [
    { href: '/features/inventory-reports-and-analytics', label: 'Reports and profit' },
    { href: '/pricing', label: 'What it costs' },
    { href: '/features', label: 'Everything it does' },
    { href: '/about', label: 'About SmartShelfKart' },
  ],
});

export default [barcode, lowStock, orders, billing, reports, ai];
