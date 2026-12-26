// Single source of truth for the static marketing site.
//
// Why this exists at all: smartshelfkart.com is a Flutter CanvasKit app. Every
// heading and paragraph the app renders is a pixel painted into a <canvas>, so
// Googlebot's renderer finds no text nodes and nothing to index. The app cannot
// be made crawlable without abandoning CanvasKit. So the marketing site is a
// separate, hand-authored, static HTML site that shares the domain's authority
// with the app; the app keeps its own shell at /app.

export const site = {
  name: 'SmartShelfKart',
  legalName: 'SmartShelfKart',
  origin: 'https://smartshelfkart.com',
  locale: 'en_IN',
  lang: 'en',
  themeColor: '#0A5566',
  email: 'support@smartshelfkart.com',
  appUrl: '/app',
  playStoreUrl:
    'https://play.google.com/store/apps/details?id=com.stockmanager.stock_management',
  androidAppId: 'com.stockmanager.stock_management',
  github: 'https://github.com/himanshudixit2002/stock_management',
  // Bumped whenever the CSS changes; the filename is content-hashed at build
  // time so the year-long immutable cache header is safe.
  tagline: 'GST billing, live stock and profit for Indian shops',
  // IndexNow lets Bing, Yandex, Seznam and Naver be told about new and
  // changed URLs directly, with no account and no verification beyond
  // hosting this key at /<key>.txt. Google does not participate — that
  // still needs Search Console. Changing this key invalidates it.
  indexNowKey: 'caf86a3dc77afe583a54be9a1c8931e5',
};

/** Top navigation. Kept short on purpose — every link here is a crawl path. */
export const nav = [
  { href: '/features', label: 'What it does' },
  { href: '/pricing', label: 'Price' },
  { href: '/faq', label: 'Questions' },
];

/**
 * Plan tiers.
 *
 * The live catalogue comes from the root `plans` collection the platform
 * console edits — see seo/plans.mjs. These constants are only what
 * PlanCatalog.seedDefaults holds in lib/models/company_plan_model.dart, kept
 * as a last-resort fallback for a build with no network and no cache.
 *
 * They are the plans that were published last, as in seo/assets/plans.json;
 * test/config/plans_on_the_website_test.dart keeps all three the same. The
 * console may have moved on since, so never quote them on the site without
 * saying where they came from.
 */
const SEED_PLANS = [
  { id: 'starter', label: 'Starter', nominalPrice: 99, promotionalPrice: 0, sortOrder: 0,
    description: 'For a single location finding its feet. Core stock control.',
    lockedFeatures: ['aiAssistant'],
    limits: { users: 3, products: 250, invoices: 100, salesOrders: 100, purchaseOrders: 100 } },
  { id: 'growth', label: 'Growth', nominalPrice: 299, promotionalPrice: 0, sortOrder: 1,
    description: 'A growing team with real order volume and multiple locations.',
    lockedFeatures: ['aiAssistant'],
    limits: { users: 10, products: 2000, invoices: 1000, salesOrders: 1000, purchaseOrders: 1000 } },
  { id: 'pro', label: 'Pro', nominalPrice: 599, promotionalPrice: 0, sortOrder: 2,
    description: 'Full operations suite with generous headroom.',
    lockedFeatures: [], limits: { users: 50, products: 20000 } },
  { id: 'max', label: 'MAX Tier', nominalPrice: 999, promotionalPrice: 0, sortOrder: 3,
    description: 'Ultimate business suite. Full access to every feature including AI Assistant.',
    lockedFeatures: [], limits: {} },
];

/**
 * Live bindings. seo/build.mjs resolves the catalogue and calls
 * [setPlanCatalog] before it imports any page module, so a page that reads
 * `plans` at module scope gets the console's figures, not the seeds.
 */
export let plans = SEED_PLANS.map(seedToPlan);
/** Free for everyone, and by invitation: see program.mjs for what the pages make of it. */
export let program = { free: true, byInvitation: true };
export let planSource = 'seed';

export function setPlanCatalog(catalog) {
  if (catalog?.plans?.length) plans = catalog.plans;
  if (catalog?.program) program = catalog.program;
  planSource = catalog?.source ?? 'seed';
}

/** The seeds in the shape seo/plans.mjs produces, so both paths render alike. */
function seedToPlan(d) {
  const limits = d.limits || {};
  const labels = [
    ['users', 'Team members'], ['products', 'Products'], ['invoices', 'Invoices'],
    ['salesOrders', 'Sales orders'], ['purchaseOrders', 'Purchase orders'],
  ];
  return {
    id: d.id, label: d.label, description: d.description,
    listPrice: d.nominalPrice, promoPrice: d.promotionalPrice,
    sortOrder: d.sortOrder, archived: false, locked: d.lockedFeatures, rawLimits: limits,
    limits: Object.fromEntries(labels.map(([k, l]) => [
      l, typeof limits[k] === 'number' ? limits[k].toLocaleString('en-IN') : 'Unlimited',
    ])),
    get hasAi() { return !this.locked.includes('aiAssistant'); },
  };
}

/**
 * The real feature catalogue, taken from lib/config/feature_map.dart. Grouped
 * the way the app groups it so the site never promises a screen that does not
 * exist.
 */
export const featureGroups = [
  {
    title: 'Every day',
    items: [
      ['Goods came in', 'What the van brought: count it, see what is missing, and what got dearer.'],
      ['Goods went out', 'Used in the shop, given back, or sold without a bill.'],
      ['Send to another place', 'Pack a parcel for the shop or the godown. They count it when it comes.'],
      ['Correct stock', 'Put a wrong count right, and say why.'],
      ['Damage', 'Write down what broke or spoiled.'],
      ['Kept aside', 'Goods with a name slip on them, until the customer comes.'],
      ['Fast POS', 'Bills at the counter, as fast as you can tap.'],
      ['Scan a code', 'With the phone’s camera, or a USB scanner on the computer.'],
    ],
  },
  {
    title: 'Orders and people',
    items: [
      ['To buy', 'One list for each supplier. Send it on WhatsApp, and see what is on the way.'],
      ['Customer orders', 'What customers asked for, until they have it.'],
      ['Returns', 'Goods that come back, and goods you send back.'],
      ['Khata', 'One page for each customer: what you gave, what you got, what is left.'],
      ['Suppliers', 'Their khata, what you buy there, and at what price.'],
      ['Supplier statements', 'What you bought and what you paid, as a PDF.'],
    ],
  },
  {
    title: 'Bills and money',
    items: [
      ['Billing', 'GST bills from the counter or from an order.'],
      ['Payments', 'Money that came and went, in full or in part.'],
      ['Credit notes', 'When goods come back after the bill.'],
      ['Customer statements', 'Every bill and payment of one customer, as a PDF.'],
      ['Bills and payments', 'What came in, what is open, what is late.'],
      ['Who owes', 'Who has to pay, how late it is, whom to ask today, and whom you must pay (party ageing).'],
      ['Udhaar limits', 'How much each customer may owe, and who gets no more.'],
      ['Close the day', 'Count the cash, see what is missing, and pull the shutter.'],
      ['Tax summary', 'GST by rate, with files for GSTR-1, GSTR-3B and Tally.'],
    ],
  },
  {
    title: 'Looking after stock',
    items: [
      ['Low stock', 'What will soon be finished, and how much to buy, worked out from what you really sell.'],
      ['Change prices', 'Ten rupees more for a whole company, in one step. And back again.'],
      ['How long stock lasts', 'When each thing will be finished (stock forecast).'],
      ['Batches and expiry', 'Batch and lot numbers, with their dates.'],
      ['Expiring soon', 'Told in time, while you can still sell it.'],
      ['Count stock', 'Count the shelf (stock take). The app shows what does not match.'],
      ['Where is it?', 'Which place, which rack, which board. For the helper who is new.'],
      ['Your shelves', 'Your products by kind, by company and by place. Move them as you move them in the shop.'],
    ],
  },
  {
    title: 'Reports',
    items: [
      ['Day book', 'Every day on one page: what was sold, the money in and out, the cash count.'],
      ['My shelves', 'How your stock is doing, on one page.'],
      ['Profit and loss', 'What you really earned.'],
      ['Best sellers', 'The few products that bring most of the money (ABC analysis).'],
      ['Stock value', 'What everything on your shelves is worth.'],
      ['Stock not selling', 'Dead stock, and the money stuck in it.'],
      ['Stock history', 'Every in and out of one product, in order (stock ledger).'],
      ['What was changed', 'New prices and more, by whom. Put them back any day.'],
      ['Stock changes', 'Everything that came in, went out or was put right.'],
    ],
  },
  {
    title: 'Helpers and safety',
    items: [
      ['People', 'Give each helper a key: a number and six digits. No email needed.'],
      ['Jobs', 'Open and close the rooms of your shop for each job.'],
      ['Who did what', 'Who changed what, and when.'],
      ['Check the numbers', 'Finds stock and bills that do not match.'],
      ['Excel in and out', 'Bring your lists from Vyapar, myBillBook, Tally or Khatabook. Change many products at once, and take everything out again.'],
    ],
  },
];

/** Cross-link targets used in page footers and related-content strips. */
export const money = {
  home: '/',
  pricing: '/pricing',
  app: '/app',
};
