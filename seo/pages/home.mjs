import { site, plans } from '../site.mjs';
import { rupees, listPriceRange } from '../plans.mjs';
import { faqLd, esc } from '../layout.mjs';
import { FREE_FOR_ALL, IF_IT_CHANGES, NOTHING_TO_PAY, inviteLine, invitePlain, noCard } from '../program.mjs';
import { wrap, faqBlock, softwareLd } from '../blocks.mjs';
import { board, boardScript, counter, elephant, shopScript, walk } from '../shop.mjs';

const FREE = NOTHING_TO_PAY;

/* The first page does one thing: it lets a visitor run a shop for ten seconds.
   Everything that used to be explained here has a page of its own, and the tags
   further down lead there. Keep it short. It was 2,536 words, longer than any
   competitor's, and nobody reads that standing at a counter. */

const faqs = [
  {
    q: 'Is it really free?',
    a: FREE_FOR_ALL
      ? `Yes. Every feature is free for everyone, and no card is asked for. ${IF_IT_CHANGES}`
      : FREE
      ? `Yes. Every plan is ${rupees(0)} while we are launching, with everything in it. No card is asked for, and you are told before anything changes.`
      : `Plans run from ${listPriceRange(plans)}. You can start without a card.`,
  },
  {
    q: 'I have my list in Excel or another app. Can I bring it?',
    a: 'Yes. Bring an Excel or CSV list, also one saved from Vyapar, myBillBook, Tally or Khatabook. Old bills stay in the old app.',
  },
  {
    q: 'Does it file my GST return?',
    a: 'No. It makes the GST bills, and the GSTR-1, GSTR-3B and Tally files. You or your CA file the return.',
  },
  {
    q: 'What if the internet goes?',
    a: 'Keep selling. Fast POS makes the bills and sends them when the internet is back. Adding stock needs the internet.',
  },
];

/* Price tags on a rail, each a way into the page that explains it. */
const tags = [
  ['GST bills', '/features/gst-billing-and-invoicing'],
  ['GSTR and Tally files', '/features/gst-billing-and-invoicing'],
  ['Bill on WhatsApp', '/features/gst-billing-and-invoicing'],
  ['Who owes you', '/features/gst-billing-and-invoicing'],
  ['Barcodes', '/features/barcode-inventory-management'],
  ['Low stock', '/features/low-stock-alerts-and-reorder-points'],
  ['Profit', '/features/inventory-reports-and-analytics'],
  ['Excel in and out', '/compare/switch-from-billing-apps'],
];

const body = `
<section class="scene scene--shop">${wrap(`
  <div class="opening">
    <h1>Sell one thing. <span>See what happens.</span></h1>
    <div class="opening__side">
      <p>GST bills, stock and profit for Indian shops. ${FREE_FOR_ALL ? 'Free for everyone, with every feature.' : FREE ? 'Free.' : ''}</p>
      <a class="btn btn--lg" href="${site.appUrl}?go=start" data-app-link>Open my shop</a>
      ${inviteLine ? `<p class="opening__invite">${inviteLine}</p>` : ''}
    </div>
  </div>
  ${counter()}
`)}</section>

<section class="scene scene--walk">${wrap(`
  <div class="scene__head">
    <h2>Show it your shelves. The list writes itself.</h2>
    <p>Make a video and say the prices as you walk. You check the list before it is saved.</p>
  </div>
  ${walk()}
`)}</section>

<section class="scene scene--ask">${wrap(`
  <div class="ask">
    <div class="ask__who">${elephant({ cls: 'el--big' })}</div>
    <div class="ask__talk">
      <h2>An elephant never forgets. Ask it.</h2>
      <div class="ask__say" id="answer" aria-live="polite"><span><b>I am Nova.</b> I remember every sale. Ask me in English, Hindi or both.</span></div>
      <div class="ask__q">
        <button type="button" data-ask="sale" aria-pressed="false">Aaj kitni bikri hui?</button>
        <button type="button" data-ask="low" aria-pressed="false">Kya khatam ho raha hai?</button>
        <button type="button" data-ask="top" aria-pressed="false">Sabse zyada kya bika?</button>
      </div>
      <p class="ask__note">These answers come from the shop you ran above. In the app they come from your own bills.</p>
    </div>
  </div>
`)}</section>

<section class="scene scene--more">${wrap(`
  <h2>And all the serious things.</h2>
  <ul class="rail">${tags
    .map(([label, href]) => `<li><a href="${href}">${esc(label)}</a></li>`)
    .join('')}</ul>
  <div class="asked">
    <h2>Four things people ask first</h2>
    ${faqBlock(faqs)}
    <p><a href="/faq">All questions</a> <a href="/features">Everything it does</a> <a href="/compare/switch-from-billing-apps">Moving from another app</a></p>
  </div>
`)}</section>

<section class="scene scene--open">${wrap(`
  ${board({
    action: site.appUrl,
    note: `${noCard} In your browser, or <a href="${site.playStoreUrl}" rel="noopener">on Android</a>.${inviteLine ? ` ${inviteLine}` : ''}`,
  })}
`)}</section>
`;

/* Client-side routing courtesies. Neither is user-agent based, so a crawler
   always gets the same page a signed-out visitor gets.
     1. Old bookmarks are of the form "/#/home" — the app used a hash router
        and the server never saw the fragment. Forward those to /app.
     2. A signed-in visitor who typed the bare domain wants the app, not the
        brochure. We look for a Firebase auth session in IndexedDB. An internal
        referrer means the visitor navigated here on purpose (clicked the logo,
        came from a guide), so we leave them alone — that also makes a redirect
        loop between / and /app impossible. */
const bootScript = `<script>
(function(){
  if(location.pathname!=='/')return;
  var h=location.hash;
  if(h&&h.charAt(1)==='/'){location.replace('/app'+h);return;}
  if(location.search)return;
  try{
    var r=document.referrer;
    if(r&&r.indexOf(location.origin)===0)return;
  }catch(e){}
  function go(){location.replace('/app');}
  function scan(){
    try{
      var q=indexedDB.open('firebaseLocalStorageDb');
      q.onupgradeneeded=function(){try{q.transaction.abort();}catch(e){}};
      q.onsuccess=function(){
        var db=q.result;
        try{
          if(!db.objectStoreNames.contains('firebaseLocalStorage')){db.close();return;}
          var k=db.transaction('firebaseLocalStorage','readonly')
                  .objectStore('firebaseLocalStorage').getAllKeys();
          k.onsuccess=function(){
            var hit=(k.result||[]).some(function(x){
              return String(x).indexOf('firebase:authUser:')===0;});
            db.close();
            if(hit)go();
          };
          k.onerror=function(){db.close();};
        }catch(e){try{db.close();}catch(_){}}
      };
    }catch(e){}
  }
  try{
    if(indexedDB.databases){
      indexedDB.databases().then(function(list){
        if((list||[]).some(function(d){return d.name==='firebaseLocalStorageDb';}))scan();
      }).catch(function(){});
    }else{scan();}
  }catch(e){}
})();
</script>`;

export default [
  {
    path: '/',
    file: 'index.html',
    title: 'GST Billing & Stock App for Indian Shops | SmartShelfKart',
    ogTitle: 'SmartShelfKart — GST billing, live stock and profit for Indian shops',
    description:
      'Free GST billing and live stock for Indian shops. Export GSTR-1, GSTR-3B and Tally XML, track party credit, and move a catalogue in from Excel.',
    priority: '1.0',
    changefreq: 'weekly',
    trail: [{ href: '/', label: 'Home' }],
    schema: [softwareLd(), faqLd(faqs)],
    script: bootScript + shopScript + boardScript,
    home: true,
    body,
  },
];
