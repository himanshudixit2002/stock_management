#!/usr/bin/env node
/**
 * Validate the public web surface: source HTML/JS, then the built marketing
 * site (landing pages, calculators, legal pages).
 *
 *   node scripts/check_web_assets.mjs --source
 *   node scripts/check_web_assets.mjs --built
 *
 * Source checks catch syntax errors and missing document basics before a
 * Flutter build. Built checks catch broken internal links, calculator script
 * syntax, and SEO/meta regressions on the pages Google actually indexes.
 */

import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { createHash } from 'node:crypto';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const args = new Set(process.argv.slice(2));
const runSource = args.has('--source') || args.size === 0;
const runBuilt = args.has('--built') || args.size === 0;

const errors = [];
const fail = (msg) => errors.push(msg);

const walk = (dir, pred, acc = []) => {
  if (!fs.existsSync(dir)) return acc;
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    if (entry.name === 'node_modules' || entry.name === '.git') continue;
    const p = path.join(dir, entry.name);
    if (entry.isDirectory()) walk(p, pred, acc);
    else if (pred(p)) acc.push(p);
  }
  return acc;
};

const read = (p) => fs.readFileSync(p, 'utf8');

const nodeCheck = (file) => {
  const r = spawnSync(process.execPath, ['--check', file], { encoding: 'utf8' });
  if (r.status !== 0) {
    fail(`${path.relative(ROOT, file)}: ${((r.stderr || r.stdout) ?? '').trim() || 'syntax error'}`);
  }
};

const extract = (html, re) => [...html.matchAll(re)].map((m) => m[1]);

const decode = (s) =>
  String(s)
    .replace(/&quot;/g, '"')
    .replace(/&#39;/g, "'")
    .replace(/&amp;/g, '&')
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>');

const has = (html, re) => re.test(html);

function checkHtmlBasics(file, html, { requireLang = true, requireViewport = true } = {}) {
  const rel = path.relative(ROOT, file);
  if (!/^<!doctype html>/i.test(html.trim())) fail(`${rel}: missing <!DOCTYPE html>`);
  if (!has(html, /<html[\s>]/i)) fail(`${rel}: missing <html>`);
  if (requireLang && !has(html, /<html[^>]*\slang=/i)) fail(`${rel}: missing html lang`);
  if (!has(html, /<meta[^>]*charset=/i)) fail(`${rel}: missing charset`);
  if (requireViewport && !has(html, /<meta[^>]*name=["']viewport["']/i)) {
    fail(`${rel}: missing viewport`);
  }
  if (!has(html, /<title>[^<]+<\/title>/i)) fail(`${rel}: missing <title>`);
}

const SITE_ORIGIN = 'https://smartshelfkart.com';

function checkLdImageUrl(rel, out, raw) {
  if (typeof raw !== 'string') return;
  let local = null;
  if (raw.startsWith(`${SITE_ORIGIN}/`)) local = raw.slice(SITE_ORIGIN.length);
  else if (raw.startsWith('/')) local = raw;
  if (!local) return;
  const clean = local.split(/[?#]/)[0];
  if (clean && !fs.existsSync(path.join(out, clean.slice(1)))) {
    fail(`build/web/${rel}: JSON-LD image ${raw} does not exist`);
  }
}

function checkLdImages(rel, out, node) {
  if (!node) return;
  if (Array.isArray(node)) {
    for (const item of node) checkLdImages(rel, out, item);
    return;
  }
  if (typeof node !== 'object') return;
  if ('image' in node) {
    const img = node.image;
    if (typeof img === 'string') checkLdImageUrl(rel, out, img);
    else checkLdImages(rel, out, img);
  }
  if (node['@type'] === 'ImageObject' && typeof node.url === 'string') {
    checkLdImageUrl(rel, out, node.url);
  }
  if (node['@graph']) checkLdImages(rel, out, node['@graph']);
  for (const [k, v] of Object.entries(node)) {
    if (k !== '@graph' && k !== 'image' && v && typeof v === 'object') {
      checkLdImages(rel, out, v);
    }
  }
}

function checkInlineScripts(file, html, out) {
  const rel = path.relative(ROOT, file);
  const scripts = [...html.matchAll(/<script\b([^>]*)>([\s\S]*?)<\/script>/gi)];
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'ssk-js-'));
  let i = 0;
  for (const [, attrs, body] of scripts) {
    if (/type=["']application\/ld\+json["']/i.test(attrs)) {
      try {
        const parsed = JSON.parse(body);
        if (out) checkLdImages(rel, out, parsed);
      } catch (e) {
        fail(`${rel}: JSON-LD does not parse (${e.message})`);
      }
      continue;
    }
    if (/\ssrc=/i.test(attrs)) continue;
    if (!body.trim()) continue;
    const scriptPath = path.join(tmp, `inline-${i++}.js`);
    fs.writeFileSync(scriptPath, body);
    const r = spawnSync(process.execPath, ['--check', scriptPath], { encoding: 'utf8' });
    if (r.status !== 0) {
      fail(`${rel}: inline script syntax error: ${((r.stderr || r.stdout) ?? '').trim()}`);
    }
  }
  fs.rmSync(tmp, { recursive: true, force: true });
}

function sourceChecks() {
  const jsFiles = [
    ...walk(path.join(ROOT, 'seo'), (p) => p.endsWith('.mjs') || p.endsWith('.js')),
    ...walk(path.join(ROOT, 'scripts'), (p) => p.endsWith('.mjs') || p.endsWith('.js')),
    ...walk(path.join(ROOT, 'test', 'rules'), (p) => p.endsWith('.mjs') || p.endsWith('.js')),
  ];
  for (const file of jsFiles) nodeCheck(file);

  const css = path.join(ROOT, 'seo', 'site.css');
  if (!fs.existsSync(css) || !read(css).trim()) fail('seo/site.css is missing or empty');

  const flutterShell = path.join(ROOT, 'web', 'index.html');
  checkHtmlBasics(flutterShell, read(flutterShell), { requireLang: false });

  for (const name of ['privacy-policy.html', 'terms.html', 'support.html', 'data-deletion.html']) {
    const file = path.join(ROOT, 'web', name);
    const html = read(file);
    checkHtmlBasics(file, html);
    const h1s = html.match(/<h1[\s>]/gi) || [];
    if (h1s.length !== 1) fail(`web/${name}: expected exactly one <h1>, found ${h1s.length}`);
    for (const href of extract(html, /href="(\/[^"]+)"/g)) {
      const clean = href.replace(/\.html$/, '');
      const candidates = [
        path.join(ROOT, 'web', href.slice(1)),
        path.join(ROOT, 'web', `${clean.slice(1)}.html`),
      ];
      if (!candidates.some((c) => fs.existsSync(c))) {
        fail(`web/${name}: internal link ${href} does not resolve to a source page`);
      }
    }
  }

  const architecture = path.join(ROOT, 'docs', 'architecture.html');
  checkHtmlBasics(architecture, read(architecture), { requireViewport: false });
}

function builtFileFor(urlPath) {
  const out = path.join(ROOT, 'build', 'web');
  const clean = urlPath.replace(/\/+$/, '') || '/';
  const candidates = [];
  if (clean === '/') candidates.push(path.join(out, 'index.html'));
  else {
    const rel = clean.slice(1);
    candidates.push(path.join(out, rel));
    candidates.push(path.join(out, `${rel}.html`));
    candidates.push(path.join(out, rel, 'index.html'));
  }
  return candidates.find((c) => fs.existsSync(c));
}

/**
 * The copy the browser keeps must be this very build. The worker compares every
 * file with these hashes and keeps nothing when one differs, so a step that
 * touches build/web after the packing would switch offline opening off without
 * a word.
 */
function checkOfflineCopy(out) {
  const worker = fs.readFileSync(path.join(out, 'app_worker.js'), 'utf8');
  const field = (name) => (worker.match(new RegExp(`^  ${name}: '([^']+)'`, 'm')) || [])[1];
  if (!field('id')) {
    fail('build/web/app_worker.js is not filled in — run scripts/build_offline_app.mjs last');
    return;
  }
  const sha = (rel) =>
    createHash('sha256').update(fs.readFileSync(path.join(out, rel))).digest('hex');
  const home = field('home') === '/' ? 'index.html' : 'app.html';
  const expected = { [home]: field('homeHash'), [field('pack').slice(1)]: field('packHash') };
  const files = JSON.parse(worker.match(/^  files: (\{[\s\S]*?^  \})/m)[1]);
  for (const [p, hash] of Object.entries(files)) expected[p.slice(1)] = hash;
  for (const [rel, hash] of Object.entries(expected)) {
    if (!fs.existsSync(path.join(out, rel))) fail(`offline copy: build/web/${rel} missing`);
    else if (sha(rel) !== hash) fail(`offline copy: build/web/${rel} changed after it was packed`);
  }
  const pack = JSON.parse(fs.readFileSync(path.join(out, field('pack').slice(1)), 'utf8'));
  const chunks = fs.readdirSync(out).filter((f) => /^main\.dart\.js(_\d+\.part\.js)?$/.test(f));
  for (const f of chunks) {
    if (pack[`/${f}`] !== fs.readFileSync(path.join(out, f), 'utf8')) {
      fail(`offline copy: ${f} is missing from the pack or differs`);
    }
  }
}

function builtChecks() {
  const out = path.join(ROOT, 'build', 'web');
  if (!fs.existsSync(path.join(out, 'index.html'))) {
    fail('build/web/index.html missing — run flutter build web and seo/build.mjs first');
    return;
  }

  for (const required of ['app.html', 'sitemap.xml', 'robots.txt', 'llms.txt', 'feed.xml']) {
    if (!fs.existsSync(path.join(out, required))) fail(`build/web/${required} missing`);
  }

  checkOfflineCopy(out);

  const htmlFiles = walk(out, (p) => p.endsWith('.html'));
  const marketing = htmlFiles.filter((f) => {
    const rel = path.relative(out, f).replaceAll('\\', '/');
    return rel !== 'app.html' && rel !== '404.html';
  });

  const titles = new Map();
  const descriptions = new Map();

  for (const file of marketing) {
    const rel = path.relative(out, file).replaceAll('\\', '/');
    const html = read(file);
    checkHtmlBasics(file, html);
    checkInlineScripts(file, html, out);

    const title = decode((html.match(/<title>([^<]*)<\/title>/i) || [])[1] || '');
    const desc = decode((html.match(/<meta[^>]*name=["']description["'][^>]*content=["']([^"']*)["']/i) ||
      html.match(/<meta[^>]*content=["']([^"']*)["'][^>]*name=["']description["']/i) ||
      [])[1] || '');
    const canonical = (html.match(/<link[^>]*rel=["']canonical["'][^>]*href=["']([^"']+)["']/i) ||
      html.match(/<link[^>]*href=["']([^"']+)["'][^>]*rel=["']canonical["']/i) ||
      [])[1] || '';
    const h1s = html.match(/<h1[\s>]/gi) || [];

    if (!desc) fail(`build/web/${rel}: missing meta description`);
    if (!canonical) fail(`build/web/${rel}: missing canonical link`);
    if (h1s.length !== 1) fail(`build/web/${rel}: expected exactly one <h1>, found ${h1s.length}`);
    if (title.length > 65) fail(`build/web/${rel}: title is ${title.length} chars (>65)`);
    if (desc && (desc.length < 110 || desc.length > 175) && !/noindex/i.test(html)) {
      fail(`build/web/${rel}: description is ${desc.length} chars (want 110-175)`);
    }
    if (titles.has(title)) fail(`duplicate title "${title}" on ${rel} and ${titles.get(title)}`);
    else titles.set(title, rel);
    if (desc) {
      if (descriptions.has(desc)) {
        fail(`duplicate description on ${rel} and ${descriptions.get(desc)}`);
      } else descriptions.set(desc, rel);
    }

    const refs = [
      ...extract(html, /(?:href|src)="(\/[^"#?]*)(?:[#?][^"]*)?"/g),
      ...extract(html, /content="(\/static\/[^"]*)"/g),
    ];
    for (const href of new Set(refs)) {
      if (href.startsWith('/static/') || href.startsWith('/icons/') || href === '/favicon.png') {
        const asset = path.join(out, href.slice(1));
        if (!fs.existsSync(asset)) fail(`build/web/${rel}: missing asset ${href}`);
        continue;
      }
      if (href === '/manifest.json' || href.endsWith('.xml') || href.endsWith('.txt')) {
        if (!fs.existsSync(path.join(out, href.slice(1)))) {
          fail(`build/web/${rel}: missing ${href}`);
        }
        continue;
      }
      if (!builtFileFor(href) && !fs.existsSync(path.join(out, href.slice(1)))) {
        fail(`build/web/${rel}: broken internal link ${href}`);
      }
    }
  }

  const sitemap = read(path.join(out, 'sitemap.xml'));
  if (!sitemap.includes('<urlset')) fail('sitemap.xml is not a urlset');
  const robots = read(path.join(out, 'robots.txt'));
  if (!robots.includes('Sitemap:')) fail('robots.txt is missing a Sitemap line');
  if (!robots.includes('Disallow: /app')) fail('robots.txt does not disallow the Flutter app shell');
}

if (runSource) sourceChecks();
if (runBuilt) builtChecks();

if (errors.length) {
  console.error(`Web asset check failed with ${errors.length} issue(s):`);
  for (const e of errors) console.error('  - ' + e);
  process.exit(1);
}

console.log(
  `Web asset check passed (${runSource ? 'source' : ''}${runSource && runBuilt ? ' + ' : ''}${
    runBuilt ? 'built site' : ''
  }).`
);
