import { site, plans } from '../site.mjs';
import {
  rupees, priceNow, isFree, isDiscounted, priceLabel, listLabel, allFree,
  listPriceRange, shortLabel, aiTiers, nonAiTiers, LIMIT_LABELS,
} from '../plans.mjs';
import { faqLd, esc } from '../layout.mjs';
import { wrap, faqBlock, cta, table } from '../blocks.mjs';
import { toy } from '../toys.mjs';
import {
  BY_INVITATION, FREE_FOR_ALL, IF_IT_CHANGES, howToGetIn, inviteLine, invitePlain,
} from '../program.mjs';

/* One price tag. The four sizes come after it, because they cost nothing yet,
   and every number in the full table is one tap further. All figures are the
   live ones from the platform console, by way of plans.mjs.

   While everything is free for everyone (program.mjs) there are no sizes at all:
   only that it is free, what is in it, and how somebody gets in. */

const FREE = allFree(plans);
const RANGE = listPriceRange(plans);
const AI = aiTiers(plans);
const NO_AI = nonAiTiers(plans);
const lowest = Math.min(...plans.map(priceNow));

const faqsOfPlans = [
  {
    q: 'Is it really free?',
    a: FREE
      ? `Yes. All sizes are ${rupees(0)} while we are launching. Later they will cost ${RANGE}. No card is asked for.`
      : `The sizes cost ${RANGE}. A size that is cheaper for now shows it here.`,
  },
  {
    q: 'What happens when the free time is over?',
    a: `We tell you before anything changes. Then the prices are ${plans
      .map((p) => `${shortLabel(p)} ${listLabel(p).replace('/mo', '')}`)
      .join(', ')} a month. You can take your lists out to Excel on any day, also then.`,
  },
  {
    q: 'How are products counted?',
    a: 'Each product on your list counts once. If you keep sizes or colours as products of their own, each of them counts. Products you have put away do not.',
  },
  {
    q: 'Who gets Nova, the assistant?',
    a: `${AI} have her. ${NO_AI} do not. The same is true for reading a supplier’s bill from a photo.${FREE ? ' All of them are free now, so you can simply take one that has her.' : ''}`,
  },
  { q: 'Can I change the size later?', a: 'Yes, up or down. Your data stays as it is. Only the limits change.' },
  { q: 'Do I pay for each phone or computer?', a: 'No. Open your shop on as many as you like. Only people, products and bills are counted.' },
  { q: 'Can I take my data with me?', a: 'Yes, in every size. Products and reports come out as Excel or CSV, GST as GSTR-1 and GSTR-3B Excel files, and vouchers for Tally.' },
];

const faqsOfFree = [
  {
    q: 'Is it really free?',
    a: 'Yes. Every feature is free for everyone. Nothing is locked, and no card is asked for.',
  },
  ...(BY_INVITATION ? [howToGetIn] : []),
  {
    q: 'Will it stay free?',
    a: `We do not promise that it is free for ever. ${IF_IT_CHANGES} You can take your lists out to Excel on any day, also then.`,
  },
  {
    q: 'Is there a limit?',
    a: 'Not on people, products, bills or orders. Only Nova, the assistant, has a limit for each month, because every answer costs us money.',
  },
  { q: 'Do I pay for each phone or computer?', a: 'No. Open your shop on as many as you like.' },
  { q: 'Can I take my data with me?', a: 'Yes. Products and reports come out as Excel or CSV, GST as GSTR-1 and GSTR-3B Excel files, and vouchers for Tally.' },
];

const faqs = FREE_FOR_ALL ? faqsOfFree : faqsOfPlans;

/** "3 people", "Unlimited people": the figure as somebody would say it. */
const many = (p, key, word) =>
  p.limits[key] === 'Unlimited' ? `Any number of ${word}` : `${esc(p.limits[key])} ${word}`;

const perMonth = (label) => label.replace('/mo', ' <small>a month</small>');

const size = (p, i) => `<li style="--k:${(0.5 + (0.5 * i) / Math.max(1, plans.length - 1)).toFixed(2)}">
  <div class="size__box">${toy('box')}</div>
  <div class="size__tag">
    <h3>${esc(shortLabel(p))}</h3>
    <p class="size__price">${perMonth(isDiscounted(p) && !isFree(p) ? priceLabel(p) : listLabel(p))}</p>
    <p>${many(p, 'Team members', 'people')}<br>${many(p, 'Products', 'products')}<br>${
      many(p, 'Invoices', 'bills')
    }<br>${p.hasAi ? 'With Nova, and bills read from a photo' : 'Without Nova'}</p>
  </div>
</li>`;

/* In every size. Each leads to the page that explains it. */
const always = [
  ['GST bills', '/features/gst-billing-and-invoicing'],
  ['GSTR and Tally files', '/features/gst-billing-and-invoicing'],
  ['Barcodes', '/features/barcode-inventory-management'],
  ['All reports', '/features/inventory-reports-and-analytics'],
  ['Orders', '/features/purchase-orders-and-sales-orders'],
  ['Excel in and out', '/compare/switch-from-billing-apps'],
];

const bodyOfPlans = `
<section class="scene scene--price">${wrap(`
  <div class="price">
    <div class="price__words">
      <h1>${FREE ? 'Everything in it. Nothing to pay.' : 'What it costs.'}</h1>
      <p>${
        FREE
          ? 'It is free while we are launching. No card. You are told before anything changes.'
          : `${RANGE}, and no card to start.`
      }</p>
      <a class="btn btn--lg" href="${site.appUrl}?go=start" data-app-link>Open my shop</a>
      ${inviteLine ? `<p class="price__invite">${inviteLine}</p>` : ''}
    </div>
    <div class="price__tag" role="img" aria-label="${FREE ? 'Zero rupees' : `From ${rupees(lowest)} a month`}"><span>${rupees(lowest)}</span></div>
  </div>
`)}</section>

<section class="scene scene--sizes">${wrap(`
  <div class="scene__head">
    <h2>${FREE ? 'Later it comes in four sizes.'.replace('four', ['no', 'one', 'two', 'three', 'four', 'five'][plans.length] ?? plans.length) : 'Pick your size.'}</h2>
    <p>${FREE ? `These prices start when the free time is over. Until then every size is ${rupees(0)}.` : 'You can change it on any day.'}</p>
  </div>
  <ul class="sizes" style="--n:${plans.length}">${plans.map(size).join('')}</ul>
`)}</section>

<section class="scene scene--more">${wrap(`
  <h2>In every size.</h2>
  <ul class="rail">${always.map(([label, href]) => `<li><a href="${href}">${esc(label)}</a></li>`).join('')}</ul>
  <div class="asked">
    <h2>What people ask about the price</h2>
    ${faqBlock(faqs)}
    <div class="asked__more faq"><details><summary>All limits, side by side</summary>${table(
      ['', ...plans.map((p) => esc(shortLabel(p)))],
      [
        ['Price today', ...plans.map((p) => `<b>${priceLabel(p)}</b>`)],
        ['Price later', ...plans.map((p) => listLabel(p) || '&mdash;')],
        ...LIMIT_LABELS.map(([, label]) => [label, ...plans.map((p) => esc(p.limits[label]))]),
        ['Nova', ...plans.map((p) => (p.hasAi ? 'Yes' : 'No'))],
        ['Everything else', ...plans.map(() => 'Yes')],
      ]
    )}</details></div>
  </div>
`)}</section>

${cta()}`;

/* All that is in it, when it is free for everyone. */
const everything = [...always, ['Nova, the assistant', '/features/ai-inventory-assistant']];

const bodyOfFree = `
<section class="scene scene--price">${wrap(`
  <div class="price">
    <div class="price__words">
      <h1>Free for everyone.</h1>
      <p>Every feature is in it. No card, and nothing is locked. ${IF_IT_CHANGES}</p>
      <a class="btn btn--lg" href="${site.appUrl}?go=start" data-app-link>Open my shop</a>
      ${inviteLine ? `<p class="price__invite">${inviteLine}</p>` : ''}
    </div>
    <div class="price__tag" role="img" aria-label="Zero rupees"><span>${rupees(0)}</span></div>
  </div>
`)}</section>

<section class="scene scene--more">${wrap(`
  <h2>All of this is in it.</h2>
  <ul class="rail">${everything.map(([label, href]) => `<li><a href="${href}">${esc(label)}</a></li>`).join('')}</ul>
  <div class="asked">
    <h2>What people ask about the price</h2>
    ${faqBlock(faqs)}
  </div>
`)}</section>

${cta()}`;

const body = FREE_FOR_ALL ? bodyOfFree : bodyOfPlans;

export default [
  {
    path: '/pricing',
    file: 'pricing.html',
    title: `Price: ${FREE_FOR_ALL ? 'Free for Everyone' : FREE ? 'Free While We Are Launching' : RANGE} | SmartShelfKart`,
    description: FREE_FOR_ALL
      ? `SmartShelfKart is free for everyone, with every feature: GST bills, stock, reports and the assistant. No card, and nothing is locked.${invitePlain ? ` ${invitePlain}` : ''}`
      : FREE
      ? `SmartShelfKart costs nothing while we are launching, with GST bills, stock, reports and the assistant in it. No card. Later the four sizes cost ${RANGE}.`
      : `SmartShelfKart costs ${RANGE}, by how many people, products and bills a shop has. GST bills, stock and reports are in every size. No card to start.`,
    trail: [
      { href: '/', label: 'Home' },
      { href: '/pricing', label: 'Price' },
    ],
    priority: '0.9',
    changefreq: 'monthly',
    scene: 'price',
    schema: [
      faqLd(faqs),
      {
        '@type': 'Product',
        name: 'SmartShelfKart',
        description: 'GST billing, stock and profit for small shops in India.',
        brand: { '@id': site.origin + '/#organization' },
        offers: FREE_FOR_ALL
          ? {
              '@type': 'Offer',
              price: '0',
              priceCurrency: 'INR',
              description: `Free for everyone, with every feature.${invitePlain ? ` ${invitePlain}` : ''}`,
              availability: `https://schema.org/${BY_INVITATION ? 'LimitedAvailability' : 'InStock'}`,
              url: site.origin + '/pricing',
            }
          : plans.map((p) => ({
          '@type': 'Offer',
          name: p.label,
          price: String(priceNow(p)),
          priceCurrency: 'INR',
          description: p.description,
          availability: 'https://schema.org/InStock',
          url: site.origin + '/pricing',
          ...(isDiscounted(p)
            ? { priceSpecification: { '@type': 'UnitPriceSpecification', price: String(p.listPrice), priceCurrency: 'INR', valueAddedTaxIncluded: false } }
            : {}),
        })),
      },
    ],
    body,
  },
];
