#!/usr/bin/env node
// Packs the finished web build so the app can open without internet.
//
//   node scripts/build_offline_app.mjs
//
// Run it last, after `flutter build web` and after seo/build.mjs where that is
// used: the copy must hold the files exactly as they are deployed.
//
// It writes build/web/offline/app.<hash>.json, which is every script of the
// release in one file, and fills in build/web/app_worker.js. One file instead
// of the 500 chunks a build makes: a third of the download, and it cannot
// arrive half from one release and half from the next.

import fs from 'node:fs';
import path from 'node:path';
import { createHash } from 'node:crypto';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const out = path.resolve(process.argv[2] ?? path.join(root, 'build/web'));
const stop = (why) => {
  console.error(`build_offline_app: ${why}`);
  process.exit(1);
};
const read = (rel) => fs.readFileSync(path.join(out, rel));
const has = (rel) => fs.existsSync(path.join(out, rel));
const sha = (data) => createHash('sha256').update(data).digest('hex');

if (!has('main.dart.js') || !has('app_worker.js')) stop(`no finished web build in ${out}`);

// smartshelfkart.com serves the app at /app beside its public pages; a site
// that is only the app serves it at /.
const home = has('app.html') ? { path: '/app', file: 'app.html' } : { path: '/', file: 'index.html' };
// Without the mark of an earlier run, so packing twice gives the same release.
const page = read(home.file).toString().replace(/<html data-release="[^"]*">/, '<html data-release="">');
if (!page.includes('_flutter.loader.load')) stop(`${home.file} is not the app's page`);

const engine = page.match(/"engineRevision":\s*"([0-9a-f]+)"/)?.[1];
const firebase = page.match(/\/firebasejs\/([0-9.]+)\//)?.[1];
if (!engine || !firebase) stop('cannot tell which engine and Firebase version the page uses');

const walk = (rel) =>
  fs.readdirSync(path.join(out, rel), { withFileTypes: true }).flatMap((e) => {
    const next = path.posix.join(rel, e.name);
    // Hosting does not serve hidden files.
    if (e.name.startsWith('.')) return [];
    return e.isDirectory() ? walk(next) : [next];
  });

const scripts = fs
  .readdirSync(out)
  .filter((f) => /^main\.dart\.js(_\d+\.part\.js)?$/.test(f))
  .concat(['manifest.json', 'version.json'].filter(has));
// The licence texts are 1.5 MB that nobody needs without internet.
const loose = [...walk('assets').filter((f) => f !== 'assets/NOTICES'), ...walk('icons'), 'favicon.png']
  .filter(has);

const pack = JSON.stringify(Object.fromEntries(scripts.sort().map((f) => [`/${f}`, read(f).toString()])));
const packHash = sha(pack);
const files = Object.fromEntries(loose.sort().map((f) => [`/${f}`, sha(read(f))]));
const id = sha(JSON.stringify([packHash, files, sha(page)])).slice(0, 16);
const marked = page.replace('<html data-release="">', `<html data-release="${id}">`);
if (marked === page) stop(`${home.file} has no data-release to fill in`);
fs.writeFileSync(path.join(out, home.file), marked);
const homeHash = sha(marked);

fs.rmSync(path.join(out, 'offline'), { recursive: true, force: true });
fs.mkdirSync(path.join(out, 'offline'));
const packPath = `/offline/app.${packHash.slice(0, 16)}.json`;
fs.writeFileSync(path.join(out, packPath), pack);

const copy = `{
  id: '${id}',
  home: '${home.path}',
  homeHash: '${homeHash}',
  pack: '${packPath}',
  packHash: '${packHash}',
  packed: /^\\/(main\\.dart\\.js(_\\d+\\.part\\.js)?|manifest\\.json|version\\.json)$/,
  engine: '${engine}',
  firebase: '${firebase}',
  files: ${JSON.stringify(files, null, 2).replace(/\n/g, '\n  ')},
}`;
const worker = read('app_worker.js').toString();
const filled = worker.replace(/^const COPY = (null|\{[\s\S]*?^\});$/m, () => `const COPY = ${copy};`);
if (!filled.includes(`id: '${id}'`)) stop('app_worker.js has no COPY line to fill in');
fs.writeFileSync(path.join(out, 'app_worker.js'), filled);

const mb = (n) => (n / 1024 / 1024).toFixed(1);
console.log(
  `offline  release ${id} at ${home.path}: ${scripts.length} files in ${packPath} (${mb(pack.length)} MB), ` +
    `${loose.length} beside it`
);
