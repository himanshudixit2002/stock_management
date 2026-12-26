import { site, plans } from '../site.mjs';
import { rupees, allFree, aiTiers, listPriceRange } from '../plans.mjs';
import { faqLd } from '../layout.mjs';
import { BY_INVITATION, FREE_FOR_ALL, IF_IT_CHANGES, howToGetIn } from '../program.mjs';
import { section, wrap, faqBlock, cta } from '../blocks.mjs';

const AI = aiTiers(plans);
const RANGE = listPriceRange(plans);

/* These names stay in one piece. A line on a phone may end after a hyphen, and
   then "GSTR-" stands alone with "3B" under it. */
const whole = (name) => `<span style="white-space:nowrap">${name}</span>`;

/* These stood on the first page. They are for somebody who is already
   interested and wants to check one thing, so they have a page of their own
   and the first page links here. An answer is at most 45 words, and its first
   word is the answer. */
const groups = [
  {
    title: 'Price and starting',
    faqs: [
      {
        q: 'Is SmartShelfKart free?',
        a: FREE_FOR_ALL
          ? `Yes. Every feature is free for everyone, and you do not need a card. ${IF_IT_CHANGES}`
          : allFree(plans)
          ? `Yes. Every plan is ${rupees(0)} while we are launching, and you do not need a card. Later the <a href="/pricing">plans</a> will cost ${RANGE}. We tell you before anything changes.`
          : `Not every plan. They cost ${RANGE}, and the <a href="/pricing">price page</a> shows what each one costs today. You do not need a card to start.`,
      },
      ...(BY_INVITATION ? [howToGetIn] : []),
      {
        q: 'What do I need to start?',
        a: BY_INVITATION
          ? 'An invitation, an email address and a password. Then you pick your kind of shop, like kirana, pharmacy or hardware, and you can make a GST bill.'
          : 'An email address and a password. Then you pick your kind of shop, like kirana, pharmacy or hardware, and you can make a GST bill.',
      },
      {
        q: 'Do I have to install anything?',
        a: 'No. Open smartshelfkart.com/app in any modern browser. There is also an Android app on Google Play. Both show the same shop.',
      },
      {
        q: 'Do I pay for each phone or computer?',
        a: FREE_FOR_ALL
          ? 'No. Open your shop on as many as you like.'
          : 'No. The plans limit people, products, bills and orders. They do not count phones or computers.',
      },
    ],
  },
  {
    title: 'Bills and GST',
    faqs: [
      {
        q: 'Does it make GST invoices?',
        a: 'Yes. Each bill has your GSTIN, the tax on every line, and the HSN if you entered it. A sale in your own state has CGST and SGST, a sale to another state has IGST. The app does not file the GST return for you.',
      },
      {
        q: 'Does it make GSTR-1, GSTR-3B and Tally files?',
        a: `Yes. Tax summary makes ${whole('GSTR-1')} and ${whole('GSTR-3B')} Excel files, and Tally XML. From a bill you can also get an ${whole('e-invoice')} or ${whole('e-way bill')} file. The app does not upload or file anything. You or your CA do that.`,
      },
      {
        q: 'Can I send the bill on WhatsApp?',
        a: 'Yes. The message has the total, what is still to pay, and a UPI link if you have saved your UPI ID. Purchase orders and payment reminders can go the same way, in English or Hinglish.',
      },
      {
        q: 'Can I see who owes me money?',
        a: 'Yes. Every customer has a khata: what you gave, what you got, and what is left. The page Who owes shows how late each one is. You can send a reminder on WhatsApp, the page as a picture, or a statement as a PDF.',
      },
    ],
  },
  {
    title: 'Stock and lists',
    faqs: [
      {
        q: 'Do I have to type in the supplier’s bill?',
        a: `No. Take a photo of it, or upload a PDF. The app reads the supplier, the date, the items and the total. You check it, and nothing goes into stock before you say yes.${FREE_FOR_ALL ? '' : ` This is only in these plans: ${AI}.`}`,
      },
      {
        q: 'Can I scan barcodes?',
        a: 'Yes. On Android the phone’s camera reads the barcode. On a computer, use a USB or Bluetooth scanner.',
      },
      {
        q: 'Can I bring my list from Excel?',
        a: `Yes. Bring your list reads .xlsx and .csv files, and lists you paste from WhatsApp. You can also change many products in Excel, or take the whole list out.${FREE_FOR_ALL ? '' : ' This is in every plan.'}`,
      },
      {
        q: 'Can I move from Vyapar or myBillBook?',
        a: 'Yes, also from TallyPrime or Khatabook. Save the product and party lists there as Excel or CSV, and bring them in. A backup file cannot be read. Old bills stay in the old app. What people still owe you comes along as the first line of their khata.',
      },
    ],
  },
  {
    title: 'Nova and your data',
    faqs: [
      {
        q: 'Can I ask Nova in Hinglish?',
        a: `Yes. Nova is the assistant in the app. Ask in English or Hinglish, like “aaj kitna maal bika”. The answer comes from your own stock and sales.${FREE_FOR_ALL ? '' : ` Nova is only in these plans: ${AI}.`}`,
      },
      {
        q: 'Can other shops see my data?',
        a: 'No. The data of each shop is kept apart, and the server checks who is asking.',
      },
    ],
  },
];

const faqs = groups.flatMap((g) => g.faqs);

export default [
  {
    path: '/faq',
    file: 'faq.html',
    title: 'Questions About Billing, Stock and GST | SmartShelfKart',
    description:
      'Short answers about SmartShelfKart: the price, GST bills, GSTR-1 and Tally files, moving from Excel or another app, barcodes, and who can see your data.',
    trail: [
      { href: '/', label: 'Home' },
      { href: '/faq', label: 'Questions' },
    ],
    priority: '0.7',
    changefreq: 'monthly',
    schema: [faqLd(faqs)],
    body: `
<section class="hero">${wrap(`
  <h1>Questions shop owners ask</h1>
  <p class="hero__lead">Something not here? Write to <a href="mailto:${site.email}">${site.email}</a>.</p>
`)}</section>
${section({
      tight: true,
      body: groups
        .map((g) => `<div class="asked" style="margin-bottom:clamp(30px,4vw,48px)"><h2>${g.title}</h2>${faqBlock(g.faqs)}</div>`)
        .join(''),
    })}
${cta()}`,
  },
];
