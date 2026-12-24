#!/usr/bin/env node
// Tests web/app_worker.js, the part that opens the app without internet:
//
//   node --test scripts/test_app_worker.mjs
//
// It packs a small made-up site with scripts/build_offline_app.mjs and runs the
// real worker against it, with the browser's cache and network played by the
// classes below. What a real browser adds (tabs, reloads) is not covered here.

import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import vm from 'node:vm';
import { execFileSync } from 'node:child_process';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const ORIGIN = 'https://shop.test';
const ENGINE = (v) => `https://www.gstatic.com/flutter-canvaskit/${v}/chromium/canvaskit.wasm`;
const FIREBASE = (v) => `https://www.gstatic.com/firebasejs/${v}/firebase-app.js`;

function release(say, { engine = 'aaa1', firebase = '12.0.0', home = 'app.html' } = {}) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'app-worker-'));
  const put = (rel, text) => {
    fs.mkdirSync(path.dirname(path.join(dir, rel)), { recursive: true });
    fs.writeFileSync(path.join(dir, rel), text);
  };
  put(home, `<html data-release=""><script src="https://www.gstatic.com/firebasejs/${firebase}/x.js"></script>
    {"engineRevision":"${engine}"} _flutter.loader.load ${say}`);
  put('main.dart.js', `main ${say}`);
  put('main.dart.js_1.part.js', `part ${say}`);
  put('assets/fonts/a.ttf', 'the font');
  put('assets/NOTICES', 'licences');
  put('icons/i.png', `icon ${say}`);
  put('favicon.png', 'f');
  fs.copyFileSync(path.join(root, 'web/app_worker.js'), path.join(dir, 'app_worker.js'));
  execFileSync('node', [path.join(root, 'scripts/build_offline_app.mjs'), dir]);
  return dir;
}

class Cache {
  store = new Map();
  key = (r, o) => {
    const u = new URL(r.url ?? r, ORIGIN);
    return o?.ignoreSearch ? u.origin + u.pathname : u.href;
  };
  async put(r, response) {
    this.store.set(this.key(r), response);
  }
  async match(r, o) {
    return this.store.get(this.key(r, o))?.clone();
  }
  async keys() {
    return [...this.store.keys()].map((url) => ({ url }));
  }
  async delete(r) {
    return this.store.delete(this.key(r));
  }
}

/** One browser: its caches and pages outlive the workers it runs. */
class Browser {
  caches = new Map();
  pages = [{ url: `${ORIGIN}/app` }];
  online = true;
  asked = [];

  constructor(site) {
    this.site = site;
  }

  fetch = async (request) => {
    const url = new URL(request.url ?? request, ORIGIN);
    this.asked.push(url.pathname);
    if (!this.online) throw new TypeError('Failed to fetch');
    if (url.origin !== ORIGIN) return new Response(`outside ${url.pathname}`);
    const rel = url.pathname === '/app' ? 'app.html' : url.pathname === '/' ? 'index.html' : url.pathname;
    const file = path.join(this.site, rel);
    return fs.existsSync(file) ? new Response(fs.readFileSync(file)) : new Response('', { status: 404 });
  };

  worker() {
    const on = {};
    const did = { skipped: false, claimed: false, gone: false };
    const self = {
      location: new URL(ORIGIN),
      addEventListener: (name, f) => (on[name] = f),
      skipWaiting: async () => (did.skipped = true),
      clients: { matchAll: async () => this.pages, claim: async () => (did.claimed = true) },
      registration: { unregister: async () => (did.gone = true) },
    };
    const caches = {
      open: async (n) => this.caches.get(n) ?? this.caches.set(n, new Cache()).get(n),
      keys: async () => [...this.caches.keys()],
      delete: async (n) => this.caches.delete(n),
      match: async (r, { cacheName }) => this.caches.get(cacheName)?.match(r),
    };
    vm.runInNewContext(fs.readFileSync(path.join(this.site, 'app_worker.js'), 'utf8'), {
      self, caches, fetch: this.fetch, crypto, URL, Response, Promise, Uint8Array, setTimeout, Set, Error, console,
    });
    const send = async (name, extra = {}) => {
      const waits = [];
      let answer;
      on[name]({ ...extra, waitUntil: (p) => waits.push(p), respondWith: (p) => (answer = p) });
      await Promise.all(waits);
      return answer;
    };
    const get = async (p, { mode = 'no-cors', method = 'GET' } = {}) => {
      const url = new URL(p, ORIGIN).href;
      const answer = await send('fetch', {
        clientId: 'c', request: { url, mode, method, headers: new Headers() },
      });
      return answer && (await answer).text();
    };
    return { did, send, get, install: () => send('install'), activate: () => send('activate') };
  }

  names = () => [...this.caches.keys()].filter((n) => n.startsWith('smartshelf-app-'));
}

const start = async (say, options) => {
  const browser = new Browser(release(say, options));
  const worker = browser.worker();
  await worker.install();
  await worker.activate();
  return { browser, worker };
};

test('opens the app and every part of it without internet', async () => {
  const { browser, worker } = await start('one');
  browser.online = false;
  assert.match(await worker.get('/app', { mode: 'navigate' }), /one/);
  assert.match(await worker.get('/app/products?x=1', { mode: 'navigate' }), /one/);
  assert.equal(await worker.get('/main.dart.js'), 'main one');
  assert.equal(await worker.get('/main.dart.js_1.part.js?dart2jsRetry=2'), 'part one');
  assert.equal(await worker.get('/icons/i.png?v=2'), 'icon one');
});

test('leaves the public pages, the database and licences alone', async () => {
  const { worker } = await start('one');
  assert.equal(await worker.get('/', { mode: 'navigate' }), undefined);
  assert.equal(await worker.get('/features', { mode: 'navigate' }), undefined);
  assert.equal(await worker.get('/assets/NOTICES'), undefined);
  assert.equal(await worker.get('https://firestore.googleapis.com/x'), undefined);
});

test('a site that is only the app opens at /', async () => {
  const { browser, worker } = await start('gpb', { home: 'index.html' });
  browser.online = false;
  assert.match(await worker.get('/', { mode: 'navigate' }), /gpb/);
});

test('a new release waits, and the old one keeps all its files', async () => {
  const { browser, worker } = await start('one');
  browser.site = release('two');
  const next = browser.worker();
  await next.install();
  assert.equal(next.did.skipped, false);
  assert.equal(browser.names().length, 2);
  assert.equal(await worker.get('/main.dart.js_1.part.js'), 'part one');
  await next.activate();
  assert.equal(browser.names().length, 1);
  assert.equal(await next.get('/main.dart.js_1.part.js'), 'part two');
});

test('a release that changes while it is fetched is refused', async () => {
  const { browser, worker } = await start('one');
  browser.site = release('two');
  fs.appendFileSync(path.join(browser.site, 'app.html'), 'three');
  await assert.rejects(browser.worker().install(), /not the file of release/);
  assert.equal(browser.names().length, 1);
  assert.equal(await worker.get('/main.dart.js'), 'main one');
});

test('going back to the release in use never touches its copy', async () => {
  const { browser, worker } = await start('one');
  const broken = fs.mkdtempSync(path.join(os.tmpdir(), 'app-worker-'));
  fs.copyFileSync(path.join(browser.site, 'app_worker.js'), path.join(broken, 'app_worker.js'));
  browser.site = broken;
  await browser.worker().install();
  browser.online = false;
  assert.match(await worker.get('/app', { mode: 'navigate' }), /one/);
});

test('brings the engine and Firebase of the new release along', async () => {
  const { browser, worker } = await start('one');
  await worker.send('message', {
    data: { type: 'outside', urls: [ENGINE('aaa1'), FIREBASE('12.0.0'), 'https://evil.test/x.js'] },
    ports: [],
  });
  browser.site = release('two', { engine: 'bbb2', firebase: '13.0.0' });
  const next = browser.worker();
  await next.install();
  await next.activate();
  const kept = (await browser.caches.get('smartshelf-outside').keys()).map((k) => k.url).sort();
  assert.deepEqual(kept, [FIREBASE('13.0.0'), ENGINE('bbb2')].sort());
});

test('takes over only when no other tab is open', async () => {
  const { browser } = await start('one');
  const ask = async (worker) => {
    const said = [];
    await worker.send('message', { data: { type: 'take-over' }, ports: [{ postMessage: (m) => said.push(m.alone) }] });
    return [said[0], worker.did.skipped];
  };
  browser.pages.push({ url: `${ORIGIN}/app#/products` });
  assert.deepEqual(await ask(browser.worker()), [false, false]);
  browser.pages = [{ url: `${ORIGIN}/app` }, { url: `${ORIGIN}/features` }];
  assert.deepEqual(await ask(browser.worker()), [true, true]);
});

test('takes charge of a first visit only for the same release', async () => {
  const { browser, worker } = await start('one');
  const page = fs.readFileSync(path.join(browser.site, 'app.html'), 'utf8');
  await worker.send('message', { data: { type: 'claim', release: 'another' }, ports: [] });
  assert.equal(worker.did.claimed, false);
  await worker.send('message', { data: { type: 'claim', release: page.match(/data-release="(\w+)"/)[1] }, ports: [] });
  assert.equal(worker.did.claimed, true);
});

test('packing twice gives the same release', () => {
  const dir = release('one');
  const before = fs.readFileSync(path.join(dir, 'app_worker.js'), 'utf8');
  execFileSync('node', [path.join(root, 'scripts/build_offline_app.mjs'), dir]);
  assert.equal(fs.readFileSync(path.join(dir, 'app_worker.js'), 'utf8'), before);
});

test('unfilled, it removes itself and everything it kept', async () => {
  const { browser } = await start('one');
  browser.site = path.join(root, 'web');
  const off = browser.worker();
  await off.install();
  await off.activate();
  assert.equal(off.did.gone, true);
  assert.equal([...browser.caches.keys()].length, 0);
  assert.equal(await off.get('/app', { mode: 'navigate' }), undefined);
});
