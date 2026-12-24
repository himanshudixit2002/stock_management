import { featureGroups } from '../site.mjs';
import { esc } from '../layout.mjs';
import { wrap, cta, featureList } from '../blocks.mjs';
import { pictures } from '../scenes.mjs';

/* What the app does, told as one day in a shop. It was a list of fifty screens
   with a line about each. The list is still here, folded, for whoever looks for
   one thing by name. The ground of the page goes from morning to night. */

/** The clock on the shop's wall. Without an hour its hands keep going round. */
const clock = (hour) => {
  const hand = (deg, len, w, cls) =>
    `<g class="${cls}" style="transform:rotate(${deg}deg)"><path d="M50 50V${50 - len}" stroke="#07333F" stroke-width="${w}" stroke-linecap="round"/></g>`;
  return `<svg class="clock${hour === null ? ' clock--runs' : ''}" viewBox="0 0 100 100" aria-hidden="true"><circle cx="50" cy="50" r="48" fill="#D93A5E"/><circle cx="50" cy="50" r="38" fill="#FFF6E5"/>${[0, 90, 180, 270]
    .map((a) => `<circle cx="50" cy="19" r="3.4" fill="#F07F0E" transform="rotate(${a} 50 50)"/>`)
    .join('')}${hand((hour ?? 10) * 30, 17, 8, 'clock__h')}${hand(0, 26, 6, 'clock__m')}<circle cx="50" cy="50" r="5" fill="#07333F"/></svg>`;
};

const hours = [
  {
    at: '8 am',
    hour: 8,
    title: 'Goods come in.',
    text: 'Take a photo of the supplier’s bill. The app reads it, you check it, and the stock goes up.',
    more: ['Buying and orders', '/features/purchase-orders-and-sales-orders'],
    art: pictures.goodsIn(),
  },
  {
    at: '11 am',
    hour: 11,
    title: 'You sell.',
    text: 'Tap it or scan it. The GST bill is ready in seconds, on paper or on WhatsApp. No internet? Keep selling.',
    more: ['GST bills', '/features/gst-billing-and-invoicing'],
    art: pictures.sell(),
  },
  {
    at: '2 pm',
    hour: 2,
    title: 'Something runs low.',
    text: 'You hear about it before it is finished, and how much to buy.',
    more: ['Low stock', '/features/low-stock-alerts-and-reorder-points'],
    art: pictures.low(),
  },
  {
    at: '5 pm',
    hour: 5,
    title: 'Somebody pays later.',
    text: 'The app remembers who owes you, and since when. One tap sends a reminder on WhatsApp.',
    more: ['Who owes you', '/features/gst-billing-and-invoicing'],
    art: pictures.owed(),
  },
  {
    at: '9 pm',
    hour: 9,
    title: 'You close.',
    text: 'Sold today, earned today, still to come. All added up.',
    more: ['Reports', '/features/inventory-reports-and-analytics'],
    art: pictures.close(),
  },
  {
    at: 'Any time',
    hour: null,
    title: 'You ask.',
    text: 'Nova, the elephant, answers from your own bills. In English, Hindi or both.',
    more: ['Nova', '/features/ai-inventory-assistant'],
    art: pictures.ask(),
  },
];

const body = `
<section class="scene scene--day">${wrap(`
  <h1>One day in your shop.</h1>
  <p>GST bills, stock, credit and profit: what the app does while you work. The shop in the pictures is made up.</p>
`)}</section>

${hours
  .map(
    (h, i) => `<section class="hour hour--${i + 1}">${wrap(`
  <div class="hour__words">
    <p class="hour__at">${clock(h.hour)}${h.at}</p>
    <h2>${h.title}</h2>
    <p>${h.text}</p>
    <p class="hour__more"><a href="${h.more[1]}">${esc(h.more[0])}</a></p>
  </div>
  <div class="hour__art">${h.art}</div>
`)}</section>`
  )
  .join('\n')}

<section class="scene">${wrap(`
  <div class="asked">
    <h2>Looking for one thing?</h2>
    <div class="faq">${featureGroups
      .map((g) => `<details><summary>${esc(g.title)}</summary>${featureList(g.items)}</details>`)
      .join('')}</div>
    <p><a href="/faq">Questions</a> <a href="/pricing">Price</a> <a href="/compare/switch-from-billing-apps">Moving from another app</a></p>
  </div>
`)}</section>

${cta()}`;

export default [
  {
    path: '/features',
    file: 'features.html',
    title: 'What It Does: GST Bills, Stock and Profit | SmartShelfKart',
    ogTitle: 'One day in your shop, with SmartShelfKart',
    description:
      'One day in an Indian shop with SmartShelfKart: goods come in, GST bills go out, low stock is noticed, credit is remembered and the day adds itself up.',
    trail: [
      { href: '/', label: 'Home' },
      { href: '/features', label: 'What it does' },
    ],
    priority: '0.9',
    changefreq: 'monthly',
    scene: 'day',
    body,
  },
];
