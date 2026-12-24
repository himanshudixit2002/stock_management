/**
 * Renders one 1200x630 social card per page.
 *
 * There is no image toolchain on this machine beyond `sips`, which cannot
 * draw text. So the cards are drawn in a real browser canvas: this script
 * serves the drawing page and a manifest, the page renders every card and
 * POSTs each PNG back, and this script writes them to build/web/static/og/.
 *
 *   node seo/build.mjs        # writes the manifest inputs
 *   node seo/og.mjs           # then open the printed URL in a browser
 *
 * `npm run seo:og` does the same. The server exits once every card is in.
 */

import fs from 'node:fs';
import http from 'node:http';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

import { site } from './site.mjs';
import { elephant } from './shop.mjs';
import home from './pages/home.mjs';
import day from './pages/day.mjs';
import price from './pages/price.mjs';
import features from './pages/features.mjs';
import tools from './pages/tools.mjs';
import blog1 from './pages/blog.mjs';
import blog2 from './pages/blog2.mjs';
import misc from './pages/misc.mjs';
import glossary from './pages/glossary.mjs';
import compare from './pages/compare.mjs';
import faq from './pages/faq.mjs';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
/* Written to seo/assets/og, not build/, because `flutter clean` wipes build/
   on every deploy and re-rendering needs a browser. build.mjs copies them in. */
const OUT = path.join(ROOT, 'seo', 'assets', 'og');
fs.mkdirSync(OUT, { recursive: true });

const pages = [...home, ...day, ...price, ...features, ...tools, ...blog1, ...blog2, ...misc, ...glossary, ...compare, ...faq];

const ogSlug = (p) => (p === '/' ? 'default' : p.replace(/^\/|\/$/g, '').replace(/\//g, '-'));

/* The <title> is written for a search result and ends in the brand name; the
   card already shows the brand, so strip it rather than saying it twice. */
const cardTitle = (p) =>
  (p.ogTitle || p.title)
    .replace(/\s*[|—–-]\s*SmartShelfKart\s*$/i, '')
    .replace(/^SmartShelfKart\s*[—–-]\s*/i, '')
    .replace(/\s*\(Free[^)]*\)\s*$/i, '')
    .trim();

const cards = pages
  .filter((p) => !p.noindex)
  .map((p) => ({ slug: ogSlug(p.path), title: cardTitle(p) }));

const PAGE = `<!DOCTYPE html><html><head><meta charset="utf-8"><title>rendering…</title>
<style>@font-face{font-family:Anek;src:url(/font.woff2);font-weight:400 800;font-stretch:100% 118%}
@font-face{font-family:Anek;src:url(/rupee.woff2);font-weight:400 800;font-stretch:100% 118%;unicode-range:U+20B9}
body{margin:0;background:#0b1413;color:#cfe;font:14px/1.5 system-ui;padding:20px}
canvas{width:420px;height:auto;border-radius:8px;margin:8px 8px 0 0;vertical-align:top}</style>
</head><body><p id="status">starting…</p><div id="out"></div><script>
const W=1200,H=630;
const log=(m)=>{document.getElementById('status').textContent=m;document.title=m;};

function roundRect(c,x,y,w,h,r){c.beginPath();c.moveTo(x+r,y);c.arcTo(x+w,y,x+w,y+h,r);
  c.arcTo(x+w,y+h,x,y+h,r);c.arcTo(x,y+h,x,y,r);c.arcTo(x,y,x+w,y,r);c.closePath();}

function wrap(c,text,maxW){
  const words=text.split(/\\s+/);const lines=[];let line='';
  for(const w of words){const t=line?line+' '+w:w;
    if(c.measureText(t).width>maxW&&line){lines.push(line);line=w;}else{line=t;}}
  if(line)lines.push(line);return lines;
}

async function draw(card,elephant){
  const cv=document.createElement('canvas');cv.width=W;cv.height=H;
  const c=cv.getContext('2d');
  c.fontStretch='semi-expanded';

  // the shop: teal wall, a floor, and the elephant of the logo on it
  c.fillStyle='#0A5566';c.fillRect(0,0,W,H);
  c.fillStyle='#084A59';c.fillRect(0,H-84,W,84);
  c.drawImage(elephant,W-404,H-342,350,298);

  // the name on its board
  c.fillStyle='#FFF6E5';c.fillRect(104,0,6,52);c.fillRect(372,0,6,52);
  c.fillStyle='#FFA91F';roundRect(c,64,50,354,74,16);c.fill();
  c.fillStyle='#07333F';c.font='800 34px Anek';c.textBaseline='alphabetic';
  c.fillText('SmartShelfKart',241-c.measureText('SmartShelfKart').width/2,99);

  // the title steps down in size until it fits the room beside the elephant
  let size=88,lines=[];
  for(;size>=46;size-=3){
    c.font='800 '+size+'px Anek';
    lines=wrap(c,card.title,730);
    if(lines.length*size<=330&&lines.every((l)=>c.measureText(l).width<=740))break;
  }
  c.fillStyle='#ffffff';
  const lh=size*1.08;let y=172+size*.8;
  for(const l of lines.slice(0,6)){c.fillText(l,64,y);y+=lh;}

  c.fillStyle='#CFE3E6';c.font='600 28px Anek';
  c.fillText('smartshelfkart.com',64,H-32);

  const blob=await new Promise(r=>cv.toBlob(r,'image/jpeg',0.86));
  await fetch('/save?slug='+encodeURIComponent(card.slug),{method:'POST',body:blob});
  cv.style.width='260px';document.getElementById('out').appendChild(cv);
}

(async()=>{
  try{
    const cards=await (await fetch('/cards.json')).json();
    const logo=new Image();logo.src='/elephant.svg';
    await logo.decode();
    await document.fonts.load('800 76px Anek');
    await document.fonts.load('800 76px Anek','\u20B9');
    await document.fonts.ready;
    for(let i=0;i<cards.length;i++){log('rendering '+(i+1)+'/'+cards.length);await draw(cards[i],logo);}
    await fetch('/done',{method:'POST'});
    log('DONE '+cards.length);
  }catch(e){log('ERROR '+e.message);}
})();
</script></body></html>`;

let saved = 0;
const server = http.createServer((req, res) => {
  const u = new URL(req.url, 'http://localhost');
  if (u.pathname === '/card') {
    res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
    return res.end(PAGE);
  }
  if (u.pathname === '/cards.json') {
    res.writeHead(200, { 'Content-Type': 'application/json' });
    return res.end(JSON.stringify(cards));
  }
  if (u.pathname === '/elephant.svg') {
    res.writeHead(200, { 'Content-Type': 'image/svg+xml' });
    return res.end(
      elephant().replace('<svg ', '<svg xmlns="http://www.w3.org/2000/svg" width="880" height="732" ')
    );
  }
  const font = { '/font.woff2': 'anek-latin-1.woff2', '/rupee.woff2': 'anek-rupee-1.woff2' }[u.pathname];
  if (font) {
    res.writeHead(200, { 'Content-Type': 'font/woff2' });
    return res.end(fs.readFileSync(path.join(ROOT, 'seo', 'assets', 'fonts', font)));
  }
  if (u.pathname === '/save' && req.method === 'POST') {
    const slug = u.searchParams.get('slug');
    const chunks = [];
    req.on('data', (d) => chunks.push(d));
    req.on('end', () => {
      const buf = Buffer.concat(chunks);
      fs.writeFileSync(path.join(OUT, slug + '.jpg'), buf);
      saved++;
      console.log(`  ${String(saved).padStart(2)}/${cards.length}  ${slug}.jpg  ${(buf.length / 1024).toFixed(0)} KB`);
      res.writeHead(204).end();
    });
    return;
  }
  if (u.pathname === '/done') {
    res.writeHead(204).end();
    console.log(`\nDone. ${saved} cards written to seo/assets/og/ — run \`npm run seo\` to copy them into the build.`);
    setTimeout(() => { server.close(); process.exit(saved === cards.length ? 0 : 1); }, 120);
    return;
  }
  res.writeHead(404).end();
});

server.listen(0, '127.0.0.1', () => {
  const { port } = server.address();
  console.log(`Rendering ${cards.length} social cards for ${site.origin}`);
  console.log(`Open: http://127.0.0.1:${port}/card\n`);
});

setTimeout(() => {
  console.error(`Timed out with ${saved}/${cards.length} cards.`);
  process.exit(1);
}, 180000).unref?.();
