/**
 * The toy shop on the first page: the elephant from the logo, a shelf of goods
 * drawn the same way, and the script that lets a visitor sell them.
 *
 * Everything is drawn here as flat SVG shapes in the logo's own colours. There
 * are no images to load, and the drawings are the same objects the app draws
 * in lib/widgets/brand/ — change one and the other should follow.
 */

/* ------------------------------------------------------------------ */
/* the elephant                                                        */
/* ------------------------------------------------------------------ */

/* The paths are those of brand/logo.svg. The wheels are groups of their own so
   they can turn, and the small mark on each is what makes the turning show. */
const wheel = (cx) => `
  <g class="el__wheel" style="transform-origin:${cx}px 378px">
    <circle cx="${cx}" cy="378" r="44" fill="#FFF6E5"/>
    <circle cx="${cx}" cy="378" r="14" fill="#0A5566"/>
    <circle cx="${cx}" cy="350" r="6" fill="#F07F0E"/>
    <circle cx="${cx}" cy="406" r="6" fill="#F07F0E"/>
  </g>`;

let holes = 0;

/** @param {{cls?: string, load?: string}} o  load: what stands on its back. */
export const elephant = ({ cls = '', load = closedBox } = {}) => {
  const id = `holes${++holes}`;
  return `<svg class="el ${cls}" viewBox="40 60 440 366" aria-hidden="true">
  <mask id="${id}" maskUnits="userSpaceOnUse" x="0" y="0" width="512" height="512">
    <rect width="512" height="512" fill="#fff"/><circle cx="132" cy="378" r="56"/><circle cx="291" cy="378" r="56"/>
  </mask>
  <g class="el__load">${load}</g>
  <g class="el__body">
    <g mask="url(#${id})">
      <path class="el__trunk" d="M359 266v76a39 39 0 0 0 78 0v-22" fill="none" stroke="#FFA91F" stroke-width="46" stroke-linecap="round"/>
      <path d="M58 364V268a94 94 0 0 1 94-94h134a96 96 0 0 1 96 96v108H72a14 14 0 0 1-14-14z" fill="#FFA91F"/>
      <path class="el__ear" d="M200 174h86v62a70 70 0 0 1-70 70 16 16 0 0 1-16-16z" fill="#F07F0E"/>
    </g>
    <circle class="el__eye" cx="328" cy="248" r="14" fill="#07333F"/>
  </g>
  ${wheel(132)}${wheel(291)}
</svg>`;
};

const closedBox = `<path d="M120 92h108a14 14 0 0 1 14 14v84H106v-84a14 14 0 0 1 14-14z" fill="#FFF6E5"/><path d="M162 92h24v40l-12-9-12 9z" fill="#F07F0E"/>`;

/** An open crate: goods stand between its back and its front board. */
const openCrate = `
  <path d="M84 118h172v64H84z" fill="#E9D9B8"/>
  <g class="el__goods"></g>
  <path d="M78 140h184v40a10 10 0 0 1-10 10H88a10 10 0 0 1-10-10z" fill="#FFF6E5"/>
  <path d="M78 160h184" stroke="#E9D9B8" stroke-width="5"/>`;

/* ------------------------------------------------------------------ */
/* the goods                                                           */
/* ------------------------------------------------------------------ */

/* Each is drawn standing on the bottom edge of its own box, so they line up on
   a shelf by themselves. Sizes differ on purpose: a shelf where everything is
   the same height is a chart. */
export const goods = [
  {
    id: 'chai', name: 'Chai', price: 140, cost: 112, left: 12, w: 84, h: 118,
    art: `<path d="M6 14h72v98a6 6 0 0 1-6 6H12a6 6 0 0 1-6-6z" fill="#D93A5E"/><path d="M2 0h80l-4 16H6z" fill="#A9254A"/><circle cx="42" cy="66" r="25" fill="#FFF6E5"/><path d="M42 84c-15-8-15-25 0-37 15 12 15 29 0 37z" fill="#1F9D6B"/><path d="M42 82V58" stroke="#FFF6E5" stroke-width="3" stroke-linecap="round"/>`,
  },
  {
    id: 'biscuit', name: 'Biscuit', price: 30, cost: 25, left: 24, w: 128, h: 54,
    art: `<path d="M0 8l14 8v22L0 46zM128 8l-14 8v22l14 8z" fill="#D9690A"/><rect x="12" y="2" width="104" height="52" rx="10" fill="#F07F0E"/><circle cx="40" cy="28" r="17" fill="#FFD9A0"/><circle cx="88" cy="28" r="17" fill="#FFD9A0"/><circle cx="64" cy="28" r="19" fill="#FFF6E5"/><g fill="#C77A2B"><circle cx="58" cy="22" r="2.4"/><circle cx="70" cy="22" r="2.4"/><circle cx="64" cy="29" r="2.4"/><circle cx="58" cy="36" r="2.4"/><circle cx="70" cy="36" r="2.4"/></g>`,
  },
  {
    id: 'oil', name: 'Oil', price: 165, cost: 148, left: 6, w: 70, h: 138,
    art: `<rect x="22" y="0" width="26" height="18" rx="4" fill="#D9690A"/><path d="M24 16h22v12c0 10 24 12 24 34v64a12 12 0 0 1-12 12H12a12 12 0 0 1-12-12V62c0-22 24-24 24-34z" fill="#FFC247"/><rect x="0" y="70" width="70" height="44" fill="#FFF6E5"/><path d="M35 76c9 11 13 16 13 22a13 13 0 0 1-26 0c0-6 4-11 13-22z" fill="#F07F0E"/>`,
  },
  {
    id: 'soap', name: 'Soap', price: 45, cost: 36, left: 9, w: 98, h: 60,
    art: `<rect width="98" height="60" rx="9" fill="#1F9D6B"/><path d="M0 40h98v11a9 9 0 0 1-9 9H9a9 9 0 0 1-9-9z" fill="#157A52"/><ellipse cx="49" cy="28" rx="31" ry="17" fill="#FFF6E5"/><circle cx="41" cy="29" r="6" fill="#9ADCC0"/><circle cx="54" cy="24" r="4.5" fill="#9ADCC0"/><circle cx="59" cy="33" r="3" fill="#9ADCC0"/>`,
  },
  {
    id: 'atta', name: 'Atta', price: 260, cost: 236, left: 3, w: 112, h: 128,
    art: `<path d="M10 14h92c6 34 10 60 10 104a10 10 0 0 1-10 10H10a10 10 0 0 1-10-10C0 74 4 48 10 14z" fill="#FFF6E5"/><path d="M6 0h100l-4 18H10z" fill="#E9D9B8"/><path d="M14 9h84" stroke="#C9AE77" stroke-width="3" stroke-dasharray="7 6"/><rect x="1" y="96" width="110" height="18" fill="#D93A5E"/><g fill="#F07F0E"><path d="M54 88V40h4v48z"/><ellipse cx="56" cy="34" rx="6" ry="10"/><ellipse cx="45" cy="46" rx="5" ry="10" transform="rotate(-34 45 46)"/><ellipse cx="67" cy="46" rx="5" ry="10" transform="rotate(34 67 46)"/><ellipse cx="45" cy="64" rx="5" ry="10" transform="rotate(-34 45 64)"/><ellipse cx="67" cy="64" rx="5" ry="10" transform="rotate(34 67 64)"/></g>`,
  },
  {
    id: 'milk', name: 'Milk', price: 33, cost: 31, left: 14, w: 72, h: 116,
    art: `<path d="M14 0h44l14 28v78a10 10 0 0 1-10 10H10a10 10 0 0 1-10-10V28z" fill="#FFFFFF"/><path d="M14 0h44l3 7H11z" fill="#BFE3EE"/><path d="M0 28h72" stroke="#BFE3EE" stroke-width="4"/><path d="M0 70c12-10 24-10 36 0s24 10 36 0v36a10 10 0 0 1-10 10H10a10 10 0 0 1-10-10z" fill="#6CC4DE"/>`,
  },
  {
    id: 'achaar', name: 'Achaar', price: 120, cost: 92, left: 5, w: 88, h: 100,
    art: `<rect x="8" y="0" width="72" height="22" rx="6" fill="#1F9D6B"/><path d="M8 16h72v4c4 6 8 10 8 18v50a12 12 0 0 1-12 12H12A12 12 0 0 1 0 88V38c0-8 4-12 8-18z" fill="#E0532B"/><rect x="0" y="44" width="88" height="38" fill="#FFF6E5"/><path d="M24 58c6 12 26 14 40 4-2 12-28 20-40-4z" fill="#D93A5E"/><path d="M24 58c-2-4 0-7 4-8" stroke="#1F9D6B" stroke-width="4" fill="none" stroke-linecap="round"/>`,
  },
];

export const drawing = (g, cls = 'good') =>
  `<svg class="${cls}" viewBox="0 0 ${g.w} ${g.h}" style="--w:${g.w};--h:${g.h}" aria-hidden="true">${g.art}</svg>`;

/* ------------------------------------------------------------------ */
/* the counter: sell something                                         */
/* ------------------------------------------------------------------ */

export const counter = () => `
<div class="shop" id="shop">
  <ul class="shelf" aria-label="A shelf in a pretend shop">
    ${goods.map((g) => `<li class="slot" data-id="${g.id}">
      <button class="slot__btn" type="button" aria-label="Sell ${g.name}, ₹${g.price}">
        ${drawing(g)}
        <span class="tag"><b>${g.name}</b><span class="tag__p">₹${g.price}</span><span class="tag__n"><i>${g.left}</i> left</span></span>
      </button>
    </li>`).join('')}
  </ul>
  <div class="floor">
    <div class="floor__cart">${elephant({ cls: 'el--shop', load: openCrate })}</div>
    <p class="floor__say" id="say" aria-live="polite">Tap anything on the shelf.</p>
    <div class="bill" id="bill">
      <div class="bill__paper">
        <p class="bill__shop">Your shop</p>
        <ul class="bill__rows" id="rows"><li class="bill__none">The bill prints here</li></ul>
        <p class="bill__sum"><span>Total</span><b id="sum">₹0</b></p>
        <button class="btn bill__pay" id="pay" type="button" disabled>Take the money</button>
        <span class="bill__paid" aria-hidden="true">Paid</span>
      </div>
    </div>
  </div>
</div>`;

/* ------------------------------------------------------------------ */
/* the shelf that fills itself                                         */
/* ------------------------------------------------------------------ */

export const walk = () => `
<div class="walk" id="walk" style="--at:0">
  <div class="walk__shelf">
    ${goods.map((g) => `<div class="walk__slot">${drawing(g)}<span class="walk__tag"><b>${g.name}</b> ₹${g.price}</span></div>`).join('')}
    <div class="walk__phone" aria-hidden="true"><i></i></div>
  </div>
  <label class="walk__pull">
    <span class="walk__label">Pull the phone along the shelf</span>
    <input type="range" min="0" max="100" value="0" id="pull" aria-describedby="count">
  </label>
  <p class="walk__count" id="count" aria-live="polite"><b>0</b> of ${goods.length} products are in</p>
</div>`;

/* ------------------------------------------------------------------ */
/* the script                                                          */
/* ------------------------------------------------------------------ */

const data = Object.fromEntries(
  goods.map((g) => [g.id, { n: g.name, p: g.price, c: g.cost, left: g.left }])
);

/* Plain script, no library. Without it the page still reads and every link
   still works; the shelf is then only a picture. */
export const shopScript = `<script>
(function(){
  var G=${JSON.stringify(data)};
  var $=function(s,r){return (r||document).querySelector(s);};
  var $$=function(s,r){return [].slice.call((r||document).querySelectorAll(s));};
  var still=matchMedia('(prefers-reduced-motion: reduce)');
  var rs=function(n){return '\\u20B9'+n.toLocaleString('en-IN');};
  var shop=$('#shop');if(!shop)return;
  var cart={},order=[],started=0,busy=false;
  var day={money:0,earned:0,bills:0,sold:{}};
  var say=$('#say'),rows=$('#rows'),sum=$('#sum'),pay=$('#pay'),bill=$('#bill');
  var el=$('.el--shop'),load=$('.el__goods',el);

  function total(k){return order.reduce(function(t,id){return t+cart[id]*G[id][k];},0);}
  function profit(){return total('p')-total('c');}

  /* What has been put in stands in the crate, newest in front. The crate is
     small: six show, and a full one simply looks full. */
  function fillCrate(){
    var all=[];order.forEach(function(id){for(var i=0;i<cart[id];i++)all.push(id);});
    var show=all.slice(-6);load.innerHTML='';
    show.forEach(function(id,i){
      var svg=$('.slot[data-id="'+id+'"] .good');
      var w=svg.viewBox.baseVal.width,h=svg.viewBox.baseVal.height,k=.62;
      var x=92+(i%3)*50+(i>2?18:0),y=(i>2?166:150)-h*k;
      var g=document.createElementNS('http://www.w3.org/2000/svg','g');
      g.setAttribute('transform','translate('+x+' '+y+') scale('+k+')');
      g.innerHTML=svg.innerHTML;load.appendChild(g);
    });
  }

  function drawBill(last){
    rows.innerHTML='';
    order.forEach(function(id){
      var li=document.createElement('li');
      li.innerHTML='<span>'+G[id].n+(cart[id]>1?' <i>\\u00D7 '+cart[id]+'</i>':'')+'</span><b>'+rs(G[id].p*cart[id])+'</b>';
      if(id===last)li.className='is-new';
      rows.appendChild(li);
    });
    if(!order.length)rows.innerHTML='<li class="bill__none">The bill prints here</li>';
    sum.textContent=rs(total('p'));
    pay.disabled=!order.length;
    pay.textContent=order.length?'Take '+rs(total('p')):'Take the money';
  }

  function tag(id){
    var slot=$('.slot[data-id="'+id+'"]'),n=G[id].left;
    $('.tag__n',slot).innerHTML=n?'<i>'+n+'</i> left':'Finished';
    slot.classList.toggle('is-low',n>0&&n<=2);
    slot.classList.toggle('is-out',!n);
  }

  function fly(slot){
    // On a big screen the page is enlarged, and what is placed on it too.
    var z=slot.offsetWidth?slot.getBoundingClientRect().width/slot.offsetWidth:1;
    function box(e){var r=e.getBoundingClientRect();return{left:r.left/z,top:r.top/z,width:r.width/z,height:r.height/z};}
    var from=box($('.good',slot)),to=box(el);
    var c=$('.good',slot).cloneNode(true);
    c.setAttribute('class','flying');
    c.style.cssText='left:'+from.left+'px;top:'+from.top+'px;width:'+from.width+'px;height:'+from.height+'px';
    document.body.appendChild(c);
    var dx=to.left+to.width*.29-from.left-from.width/2,dy=to.top+to.height*.2-from.top-from.height/2;
    var up=-Math.max(46,from.height*.55);
    var a=c.animate([
      {transform:'translate(0,0) rotate(0)',easing:'cubic-bezier(.2,.8,.4,1)'},
      {transform:'translate('+dx*.32+'px,'+up+'px) rotate(-9deg) scale(.95)',offset:.38,easing:'cubic-bezier(.5,0,.9,.6)'},
      {transform:'translate('+dx+'px,'+dy+'px) rotate(5deg) scale(.5)'}
    ],{duration:520});
    return a.finished.then(function(){c.remove();},function(){c.remove();});
  }

  function sell(id,slot){
    if(busy)return;
    if(!G[id].left){
      say.innerHTML='<b>'+G[id].n+' is finished.</b> The app tells you before that happens.';
      return;
    }
    if(!started)started=performance.now();
    shop.classList.add('is-on');
    G[id].left--;
    if(!cart[id]){cart[id]=0;order.push(id);}
    cart[id]++;
    tag(id);drawBill(id);
    var low=G[id].left<=2;
    say.innerHTML=(low
      ?(G[id].left?'<b>Only '+G[id].left+' '+G[id].n.toLowerCase()+' left.</b> Time to buy more.':'<b>That was the last '+G[id].n.toLowerCase()+'.</b> Time to buy more.')
      :'<b>'+G[id].n+' is on the bill,</b> and off the shelf.')
      +' You earn '+rs(profit())+'. Only you see that.';
    if(still.matches){fillCrate();return;}
    fly(slot).then(function(){
      fillCrate();
      el.classList.remove('is-hit');void el.getBoundingClientRect();el.classList.add('is-hit');
    });
  }

  $$('.slot',shop).forEach(function(slot){
    $('.slot__btn',slot).addEventListener('click',function(){sell(slot.dataset.id,slot);});
  });

  pay.addEventListener('click',function(){
    if(busy)return;
    if(bill.classList.contains('is-paid')){next();return;}
    if(!order.length)return;
    var secs=(performance.now()-started)/1000,money=total('p'),earned=profit();
    day.money+=money;day.earned+=earned;day.bills++;
    order.forEach(function(id){day.sold[id]=(day.sold[id]||0)+cart[id];});
    bill.classList.add('is-paid');pay.textContent='Next customer';
    var t=secs<60?secs.toFixed(1)+' seconds':Math.round(secs/60)+' min';
    say.innerHTML='<b class="floor__time">'+t+'</b> Bill made, stock counted, '+rs(earned)+' earned. <a href="#open">Now do it in your own shop</a>';
    if(still.matches){cart={};order=[];fillCrate();return;}
    busy=true;pay.disabled=true;
    el.classList.add('is-away');
    setTimeout(function(){
      cart={};order=[];fillCrate();
      el.classList.remove('is-away');el.classList.add('is-back');
      setTimeout(function(){el.classList.remove('is-back');busy=false;pay.disabled=false;},900);
    },900);
  });
  function next(){
    bill.classList.remove('is-paid');started=0;cart={};order=[];drawBill();fillCrate();
    say.textContent='Next customer. What do they want?';
  }

  /* ---- the shelf that fills itself ---- */
  var walk=$('#walk'),pull=$('#pull'),count=$('#count');
  /* A phone shows fewer of them, so count the ones that are really there. */
  var slots=[],was=-1;
  function onShow(){slots=$$('.walk__slot',walk).filter(function(s){return s.offsetWidth;});}
  addEventListener('resize',function(){onShow();was=-1;at(+pull.value);});
  function at(v){
    walk.style.setProperty('--at',v/100);
    var eye=$('.walk__phone',walk).getBoundingClientRect(),x=eye.left+eye.width/2,n=0;
    slots.forEach(function(s){
      var r=s.getBoundingClientRect(),seen=v>=99||(r.left+r.width/2)<=x+2;
      s.classList.toggle('is-in',v>0&&seen);if(v>0&&seen)n++;
    });
    if(n!==was){was=n;count.innerHTML=n===slots.length?'<b>All '+n+' products are in.</b> No typing.':'<b>'+n+'</b> of '+slots.length+' products are in';}
  }
  var touched=false;
  pull.addEventListener('input',function(){touched=true;at(+pull.value);});
  onShow();at(0);
  if('IntersectionObserver' in window&&!still.matches){
    var io=new IntersectionObserver(function(e){
      if(!e[0].isIntersecting)return;io.disconnect();
      var t0=performance.now();
      (function step(t){
        if(touched)return;
        var k=Math.min(1,(t-t0)/1500),v=36*(1-Math.pow(1-k,4));
        pull.value=v;at(v);if(k<1)requestAnimationFrame(step);
      })(t0);
    },{threshold:.55});
    io.observe(walk);
  }

  /* ---- ask the elephant: it answers from what was sold above ---- */
  var ans=$('#answer');
  var A={
    sale:function(){return day.bills
      ?'<b>'+rs(day.money)+'</b> in '+day.bills+(day.bills>1?' bills':' bill')+'. You earned '+rs(day.earned)+'.'
      :'<b>\\u20B90 so far.</b> Go up and sell something, then ask me again.';},
    low:function(){
      var l=Object.keys(G).filter(function(id){return G[id].left<=5;}).sort(function(a,b){return G[a].left-G[b].left;}).slice(0,3);
      return '<b>'+l.map(function(id){return G[id].n+' ('+(G[id].left||'none')+')';}).join(', ')+'.</b> Time to buy more.';},
    top:function(){
      var best=Object.keys(day.sold).sort(function(a,b){return day.sold[b]-day.sold[a];})[0];
      return best?'<b>'+G[best].n+'.</b> '+day.sold[best]+' sold today.':'<b>Nothing yet.</b> The shelf up there is waiting.';}
  };
  $$('[data-ask]').forEach(function(b){b.addEventListener('click',function(){
    $$('[data-ask]').forEach(function(o){o.setAttribute('aria-pressed',o===b);});
    ans.classList.remove('is-new');void ans.offsetWidth;ans.classList.add('is-new');
    ans.innerHTML='<span>'+A[b.dataset.ask]()+'</span>';
  });});
})();
</script>`;

/* ------------------------------------------------------------------ */
/* the board over the door                                             */
/* ------------------------------------------------------------------ */

/** Asks for the name of the shop and opens the app with it. The last thing on
    every page that wants something of the reader. */
export const board = ({ action, note }) => `
  <form class="board" id="open" action="${action}" method="get">
    <div class="board__sign">
      <label for="shopname">What is your shop called?</label>
      <input id="shopname" type="text" maxlength="60" autocomplete="organization" placeholder="Sharma Kirana" enterkeyhint="go">
    </div>
    <button class="btn btn--lg" type="submit">Open it</button>
    <p>${note}</p>
  </form>`;

/** The name on the board goes along into the app. */
export const boardScript = `<script>
(function(){
  var name=document.getElementById('shopname'),form=document.getElementById('open');
  if(!name||!form)return;
  /* A long name gets smaller letters, as a painter would do it. */
  function fit(){name.style.fontSize='';var k=name.clientWidth/name.scrollWidth;
    if(k<1)name.style.fontSize=Math.max(13,parseFloat(getComputedStyle(name).fontSize)*k*.97)+'px';}
  name.addEventListener('input',fit);addEventListener('resize',fit);
  form.addEventListener('submit',function(e){
    e.preventDefault();
    try{
      var v=name.value.trim().slice(0,60);
      if(v)localStorage.setItem('flutter.pending_shop_name',JSON.stringify(v));
      else localStorage.removeItem('flutter.pending_shop_name');
    }catch(err){}
    location.href=form.getAttribute('action')+'?go=start';
  });
})();
</script>`;
