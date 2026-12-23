/**
 * Renders every copy of the logo in the repo from brand/logo.svg.
 *
 *   npm run brand:icons
 *
 * There is no SVG rasteriser on this machine, so headless Chrome draws each
 * size straight from the vector and posts the pixels back; the PNGs are encoded
 * here so opaque icons carry no alpha channel (the App Store rejects one that
 * does). Set CHROME to use a different Chromium-based browser.
 *
 * The social cards also show the logo but are drawn by seo/og.mjs. Run
 * `npm run seo:og` after this.
 *
 * Shipping a changed logo: Hosting caches icons/ and assets/ as immutable for a
 * year, so bump the `?v=` on the icon URLs (web/index.html, web/manifest.json,
 * seo/layout.mjs) and rename the BrandLogo asset, or returning visitors keep
 * the old one.
 */

import { spawn } from 'node:child_process';
import fs from 'node:fs';
import http from 'node:http';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import zlib from 'node:zlib';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const CHROME = process.env.CHROME || '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';

/* ---- what to render --------------------------------------------------- */
/* kind: rounded     the logo as people see it, transparent outside the tile
         square      full-bleed tile, for platforms that cut their own corners
         foreground  the elephant alone, for Android's two-layer icon
   art:  scale of the elephant (square, foreground) or of the whole tile
         (rounded) inside the canvas */

const jobs = [];
const add = (file, size, kind, art = 1) => jobs.push({ file, size, kind, art });

add('logo.png', 1024, 'square');
add('assets/images/brand_logo.png', 384, 'rounded');

for (const px of [32, 36, 40, 64, 72, 96, 128, 256, 512]) add(`seo/assets/logo-${px}.png`, px, 'rounded');

add('web/favicon.png', 48, 'rounded');
for (const px of [192, 512]) {
  add(`web/icons/Icon-${px}.png`, px, 'square');
  // Maskable icons may be cropped to a circle of 80% width.
  add(`web/icons/Icon-maskable-${px}.png`, px, 'square', 0.86);
}

const RES = 'android/app/src/main/res';
for (const [dpi, scale] of Object.entries({ mdpi: 1, hdpi: 1.5, xhdpi: 2, xxhdpi: 3, xxxhdpi: 4 })) {
  add(`${RES}/mipmap-${dpi}/ic_launcher.png`, 48 * scale, 'rounded');
  // ic_launcher.xml insets this by 16%, so 0.88 here keeps the elephant inside
  // the circle Android guarantees not to crop.
  add(`${RES}/drawable-${dpi}/ic_launcher_foreground.png`, 108 * scale, 'foreground', 0.88);
}

const IOS = 'ios/Runner/Assets.xcassets';
const appIcons = JSON.parse(fs.readFileSync(path.join(ROOT, IOS, 'AppIcon.appiconset/Contents.json'), 'utf8'));
const iosSizes = new Map(
  appIcons.images.map((i) => [i.filename, Math.round(parseFloat(i.size) * parseInt(i.scale, 10))]),
);
for (const [file, px] of iosSizes) add(`${IOS}/AppIcon.appiconset/${file}`, px, 'square');
// Half the canvas: 128pt, so the launch screen hands over to the app's own
// 120dp splash logo without a jump in size.
for (const [suffix, scale] of [['', 1], ['@2x', 2], ['@3x', 3]]) {
  add(`${IOS}/LaunchImage.imageset/LaunchImage${suffix}.png`, 256 * scale, 'rounded', 0.5);
}

/* ---- PNG encoding ----------------------------------------------------- */

const crcTable = Array.from({ length: 256 }, (_, n) => {
  for (let k = 0; k < 8; k++) n = n & 1 ? 0xedb88320 ^ (n >>> 1) : n >>> 1;
  return n >>> 0;
});
const crc = (buf) => {
  let c = 0xffffffff;
  for (const b of buf) c = crcTable[(c ^ b) & 0xff] ^ (c >>> 8);
  return (c ^ 0xffffffff) >>> 0;
};
const chunk = (type, data) => {
  const body = Buffer.concat([Buffer.from(type, 'latin1'), data]);
  const out = Buffer.alloc(body.length + 8);
  out.writeUInt32BE(data.length, 0);
  body.copy(out, 4);
  out.writeUInt32BE(crc(body), body.length + 4);
  return out;
};

function encodePng(rgba, size, alpha) {
  const channels = alpha ? 4 : 3;
  const stride = size * channels + 1; // leading filter byte per row, always 0
  const raw = Buffer.alloc(stride * size);
  for (let y = 0; y < size; y++) {
    for (let x = 0; x < size; x++) {
      rgba.copy(raw, y * stride + 1 + x * channels, (y * size + x) * 4, (y * size + x) * 4 + channels);
    }
  }
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(size, 0);
  ihdr.writeUInt32BE(size, 4);
  ihdr[8] = 8;
  ihdr[9] = alpha ? 6 : 2;
  return Buffer.concat([
    Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
    chunk('IHDR', ihdr),
    chunk('IDAT', zlib.deflateSync(raw, { level: 9 })),
    chunk('IEND', Buffer.alloc(0)),
  ]);
}

/* ---- drawing, in the browser ------------------------------------------ */

async function drawAll() {
  try {
    const source = await (await fetch('/logo.svg')).text();
    const jobs = await (await fetch('/jobs.json')).json();
    for (const [i, job] of jobs.entries()) {
      const doc = new DOMParser().parseFromString(source, 'image/svg+xml');
      const svg = doc.documentElement;
      const tile = doc.getElementById('tile');
      if (job.kind === 'square') tile.setAttribute('rx', '0');
      if (job.kind === 'foreground') tile.remove();
      if (job.art !== 1) {
        const inset = 256 * (1 - job.art);
        const transform = `translate(${inset} ${inset}) scale(${job.art})`;
        const parts = job.kind === 'rounded' ? ['tile', 'mark'] : ['mark'];
        for (const id of parts) doc.getElementById(id).setAttribute('transform', transform);
      }
      svg.setAttribute('width', job.size);
      svg.setAttribute('height', job.size);

      const img = new Image();
      img.src = URL.createObjectURL(new Blob([new XMLSerializer().serializeToString(doc)], { type: 'image/svg+xml' }));
      await img.decode();
      const canvas = document.createElement('canvas');
      canvas.width = canvas.height = job.size;
      const c = canvas.getContext('2d');
      c.drawImage(img, 0, 0, job.size, job.size);
      await fetch('/save?i=' + i, { method: 'POST', body: c.getImageData(0, 0, job.size, job.size).data });
    }
    await fetch('/done', { method: 'POST' });
  } catch (e) {
    await fetch('/fail', { method: 'POST', body: String(e) });
  }
}

/* ---- run --------------------------------------------------------------- */

const profile = fs.mkdtempSync(path.join(os.tmpdir(), 'brand-icons-'));
let browser;
let saved = 0;

function finish(code, message) {
  console.log(message);
  const cleanUp = () => {
    fs.rmSync(profile, { recursive: true, force: true, maxRetries: 5, retryDelay: 100 });
    process.exit(code);
  };
  if (!browser?.pid || browser.exitCode !== null) return cleanUp();
  browser.once('exit', cleanUp);
  browser.kill();
}

const server = http.createServer((req, res) => {
  const url = new URL(req.url, 'http://localhost');
  if (req.method === 'GET') {
    const routes = {
      '/': ['text/html; charset=utf-8', () => `<!DOCTYPE html><script>(${drawAll})()</script>`],
      '/logo.svg': ['image/svg+xml', () => fs.readFileSync(path.join(ROOT, 'brand/logo.svg'))],
      '/jobs.json': ['application/json', () => JSON.stringify(jobs)],
    };
    const route = routes[url.pathname];
    if (!route) return res.writeHead(404).end();
    return res.writeHead(200, { 'Content-Type': route[0] }).end(route[1]());
  }
  const parts = [];
  req.on('data', (d) => parts.push(d));
  req.on('end', () => {
    const body = Buffer.concat(parts);
    res.writeHead(204).end();
    if (url.pathname === '/save') {
      const job = jobs[Number(url.searchParams.get('i'))];
      fs.writeFileSync(path.join(ROOT, job.file), encodePng(body, job.size, job.kind !== 'square'));
      saved++;
    } else if (url.pathname === '/done') {
      finish(saved === jobs.length ? 0 : 1, `${saved}/${jobs.length} images written from brand/logo.svg`);
    } else if (url.pathname === '/fail') {
      finish(1, `Rendering failed: ${body}`);
    }
  });
});

server.listen(0, '127.0.0.1', () => {
  browser = spawn(
    CHROME,
    ['--headless=new', '--no-first-run', `--user-data-dir=${profile}`, '--remote-debugging-port=0', `http://127.0.0.1:${server.address().port}/`],
    { stdio: 'ignore' },
  );
  browser.on('error', (e) => finish(1, `Could not start Chrome (${e.message}). Set CHROME to its path.`));
});

setTimeout(() => finish(1, `Timed out with ${saved}/${jobs.length} images.`), 60000);
