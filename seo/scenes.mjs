/**
 * The pictures of the day page. Each feature page opens with one of them, so a
 * page about bills starts with a bill and one about low stock with a shelf.
 * The shop, its people and its figures are made up.
 */
import { drawing, elephant, goods } from './shop.mjs';
import { toy } from './toys.mjs';

const good = (id) => drawing(goods.find((g) => g.id === id));

const tag = (id, name, price, left, low = false) =>
  `<li>${good(id)}<span class="tag${low ? ' tag--low' : ''}"><b>${name}</b><span class="tag__p">₹${price}</span><span class="tag__n">${left}</span></span></li>`;

const owed = (name, days, amount, colour) =>
  `<li><i style="background:${colour}">${name[0]}</i><span><b>${name}</b>${days}</span><strong>₹${amount}</strong></li>`;

/** The days of a week as piles of crates, today in marigold. */
const piles = (days) => {
  const step = 15;
  return `<svg class="piles" viewBox="0 0 ${days.length * 40} 166" aria-hidden="true">${days
    .map((n, i) =>
      Array.from({ length: n }, (_, k) => {
        const today = i === days.length - 1;
        const [x, y] = [i * 40, 166 - (k + 1) * step];
        return `<rect x="${x}" y="${y}" width="26" height="13" rx="3" fill="${today ? '#FFA91F' : '#12788D'}"/><rect x="${x + 10}" y="${y}" width="6" height="5" fill="${today ? '#F07F0E' : '#0E677A'}"/>`;
      }).join('')
    )
    .join('')}</svg>`;
};

/** A supplier's bill with the phone held over it: three lines read, three ticks. */
const snap = `<svg class="snap" viewBox="0 0 150 220" aria-hidden="true"><path d="M10 20h112v186l-14-10-14 10-14-10-14 10-14-10-14 10-14-10-14 10z" fill="#fff"/><rect x="24" y="36" width="54" height="9" rx="4.5" fill="#07333F"/>${[0, 1, 2]
  .map((i) => `<rect x="24" y="${66 + i * 30}" width="48" height="7" rx="3.5" fill="#A9C9C8"/>`)
  .join('')}<rect x="44" y="6" width="100" height="196" rx="18" fill="#07333F"/><rect x="52" y="22" width="84" height="150" rx="6" fill="#FFF6E5"/><circle cx="94" cy="187" r="8" fill="#D93A5E"/>${[0, 1, 2]
  .map(
    (i) => `<rect x="64" y="${46 + i * 38}" width="34" height="8" rx="4" fill="#07333F"/><circle cx="118" cy="${50 + i * 38}" r="11" fill="#1F9D6B"/><path d="M112.500 ${50 + i * 38}l4 4 7-8" fill="none" stroke="#fff" stroke-width="3.4" stroke-linecap="round" stroke-linejoin="round"/>`
  )
  .join('')}</svg>`;

const day = () => elephant({ cls: 'el--day' });

/* Functions, because an elephant drawn twice on one page needs its own ids. */
export const pictures = {
  goodsIn: () => `<div class="stand stand--in">${day()}${toy('cartons')}${snap}</div>`,

  sell: () => `<div class="stand stand--sell">${good('chai')}${good('oil')}${good('biscuit')}</div>
      <div class="bill bill--day"><div class="bill__paper">
        <p class="bill__shop">Sharma Kirana</p>
        <ul class="bill__rows"><li><span>Chai</span><b>₹140</b></li><li><span>Oil</span><b>₹165</b></li><li><span>Biscuit</span><b>₹30</b></li></ul>
        <p class="bill__sum"><span>Total</span><b>₹335</b></p>
      </div></div>`,

  low: () =>
    `<ul class="ledge">${tag('soap', 'Soap', 45, '31 left')}${tag('atta', 'Atta', 260, '2 left, buy 15', true)}${tag('achaar', 'Achaar', 120, '12 left')}</ul>`,

  owed: () =>
    `<ul class="owed">${owed('Ramesh', '3 days', '450', '#0A5566')}${owed('Sunita Stores', '12 days', '1,200', '#1F9D6B')}${owed('Anil', '28 days', '2,800', '#D93A5E')}</ul>`,

  close: () =>
    `<div class="closing"><p><b>₹19,246</b> 41 bills. You earned ₹3,180.</p><div class="closing__week">${piles([3, 5, 4, 6, 5, 8, 11])}${day()}</div></div>`,

  ask: () =>
    `<div class="chat"><p class="chat__me">Kal kitna bika?</p><p class="chat__it"><b>₹14,120 in 33 bills.</b> Atta sold the most.</p><div class="chat__el">${day()}</div></div>`,

  /* The phone is held in front of the shelf; what it sees, it names. */
  scan: () =>
    `<div class="stand stand--sell stand--scan">${good('soap')}<span class="lens">${good('oil')}<i></i></span>${good('chai')}</div>
      <p class="seen"><span class="tag"><b>Oil</b><span class="tag__p">₹165</span><span class="tag__n">23 left</span></span></p>`,
};
