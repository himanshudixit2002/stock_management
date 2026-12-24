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
 * They are known to be stale: the console has every tier at a tenth of these
 * figures. Never quote them on the site without saying where they came from.
 */
const SEED_PLANS = [
  { id: 'starter', label: 'Starter', nominalPrice: 999, promotionalPrice: 0, sortOrder: 0,
    description: 'For a single location finding its feet. Core stock control.',
    lockedFeatures: ['aiAssistant'],
    limits: { users: 3, products: 250, invoices: 100, salesOrders: 100, purchaseOrders: 100 } },
  { id: 'growth', label: 'Growth', nominalPrice: 2999, promotionalPrice: 0, sortOrder: 1,
    description: 'A growing team with real order volume and multiple locations.',
    lockedFeatures: ['aiAssistant'],
    limits: { users: 10, products: 2000, invoices: 1000, salesOrders: 1000, purchaseOrders: 1000 } },
  { id: 'pro', label: 'Pro', nominalPrice: 5999, promotionalPrice: 0, sortOrder: 2,
    description: 'Full operations suite with generous headroom.',
    lockedFeatures: [], limits: { users: 50, products: 20000 } },
  { id: 'max', label: 'MAX Tier', nominalPrice: 9999, promotionalPrice: 0, sortOrder: 3,
    description: 'Ultimate business suite. Full access to every feature including AI Assistant.',
    lockedFeatures: [], limits: {} },
];

/**
 * Live bindings. seo/build.mjs resolves the catalogue and calls
 * [setPlanCatalog] before it imports any page module, so a page that reads
 * `plans` at module scope gets the console's figures, not the seeds.
 */
export let plans = SEED_PLANS.map(seedToPlan);
export let promo = null;
export let planSource = 'seed';

export function setPlanCatalog(catalog) {
  if (catalog?.plans?.length) plans = catalog.plans;
  promo = catalog?.promo ?? null;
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
      ['Stock In', 'Add what came in, with or without an order.'],
      ['Stock Out', 'Take out what left the shop.'],
      ['Transfer', 'Move stock from one place to another.'],
      ['Correct stock', 'Put a wrong count right, and say why.'],
      ['Damage', 'Write down what broke or spoiled.'],
      ['Keep stock aside', 'Keep goods for a customer, and free them again.'],
      ['Fast POS', 'Bills at the counter, as fast as you can tap.'],
      ['Barcode Scanner', 'Scan with the phone’s camera, or a USB scanner on the computer.'],
    ],
  },
  {
    title: 'Orders and people',
    items: [
      ['Purchase Orders', 'Order from suppliers. Goods may come in parts.'],
      ['Sales Orders', 'What customers ordered, until it is delivered.'],
      ['Returns', 'Goods that come back, and goods you send back.'],
      ['Customers', 'Phone, bills, and what each one owes.'],
      ['Suppliers', 'Who you buy from, and at what price.'],
      ['Supplier statements', 'What you bought and what you paid, as a PDF.'],
    ],
  },
  {
    title: 'Bills and money',
    items: [
      ['Billing', 'GST bills from the counter or from an order.'],
      ['Payments', 'Money that came, in full or in part.'],
      ['Credit notes', 'When goods come back after the bill.'],
      ['Customer statements', 'Every bill and payment of one customer, as a PDF.'],
      ['Bills and payments', 'What came in, what is open, what is late.'],
      ['Credit Control', 'A limit for each customer, and who is over it.'],
      ['Late payments', 'Who is how many days late, and whom you must pay (party ageing).'],
      ['Tax Summary', 'GST by rate, with files for GSTR-1, GSTR-3B and Tally.'],
    ],
  },
  {
    title: 'Looking after stock',
    items: [
      ['Low Stock', 'What will soon be finished.'],
      ['Buy again', 'How much to reorder, worked out from what you really sell.'],
      ['How long stock lasts', 'When each thing will be finished (stock forecast).'],
      ['Batches and expiry', 'Batch and lot numbers, with their dates.'],
      ['Expiry Alerts', 'Told in time, while you can still sell it.'],
      ['Count stock', 'Count the shelf (stock take). The app shows what does not match.'],
      ['Warehouse Zones', 'Which rack, which shelf.'],
      ['Categories', 'Your products in groups, also in the reports.'],
    ],
  },
  {
    title: 'Reports',
    items: [
      ['Dashboard', 'How your stock is doing, on one page.'],
      ['Profit & Loss', 'What you really earned.'],
      ['Best sellers', 'The few products that bring most of the money (ABC analysis).'],
      ['Stock value', 'What everything on your shelves is worth.'],
      ['Stock not selling', 'Dead stock, and the money stuck in it.'],
      ['Stock history', 'Every in and out of one product, in order (stock ledger).'],
      ['Price changes', 'What you paid and what you charged, over time.'],
      ['Full History', 'Everything that ever happened, easy to search.'],
    ],
  },
  {
    title: 'Helpers and safety',
    items: [
      ['User Management', 'Give each helper their own sign-in.'],
      ['Roles', 'Choose who may see and do what.'],
      ['Audit Log', 'Who changed what, and when.'],
      ['Activity Timeline', 'Every stock change, in one list.'],
      ['Data Health', 'Finds double and broken entries.'],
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
