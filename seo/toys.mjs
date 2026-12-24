/**
 * More toys for the pages behind the first one, drawn from the same shapes as
 * the app's (lib/widgets/brand/toys.dart). The goods of the first page are in
 * shop.mjs.
 */
export const toys = {
  cartons: { w: 116, h: 110, art: `<rect x="26" y="0" width="60" height="52" rx="6" fill="#FFA91F"/><rect x="48" y="0" width="16" height="20" fill="#F07F0E"/><rect x="0" y="56" width="56" height="54" rx="6" fill="#E9D9B8"/><rect x="20" y="56" width="16" height="20" fill="#F07F0E"/><rect x="60" y="56" width="56" height="54" rx="6" fill="#FFF6E5"/><rect x="80" y="56" width="16" height="20" fill="#D93A5E"/>` },
  parcel: { w: 104, h: 92, art: `<rect x="0" y="0" width="104" height="92" rx="9" fill="#FFA91F"/><rect x="42" y="0" width="20" height="92" fill="#F07F0E"/><rect x="62" y="50" width="34" height="28" rx="5" fill="#FFF6E5"/><rect x="68" y="57" width="22" height="5" rx="2.5" fill="#07333F"/><rect x="68" y="66" width="14" height="5" rx="2.5" fill="#07333F"/>` },
  box: { w: 96, h: 72, art: `<rect x="0" y="0" width="96" height="72" rx="10" fill="#FFF6E5"/><path d="M38 0h20v36l-10-8-10 8z" fill="#F07F0E"/>` },
  phone: { w: 62, h: 112, art: `<rect x="0" y="0" width="62" height="112" rx="13" fill="#07333F"/><rect x="6" y="8" width="50" height="96" rx="8" fill="#6CC4DE"/><rect x="22" y="12" width="18" height="5" rx="2.5" fill="#07333F"/><rect x="13" y="34" width="36" height="26" rx="6" fill="#FFF6E5"/><circle cx="23" cy="47" r="7" fill="#FFA91F"/><rect x="13" y="68" width="36" height="9" rx="4.5" fill="#FFF6E5"/><rect x="13" y="83" width="22" height="9" rx="4.5" fill="#FFF6E5"/>` },
  tiffin: { w: 82, h: 116, art: `<path d="M12 34V16a10 10 0 0 1 10-10h38a10 10 0 0 1 10 10v18" fill="none" stroke="#07333F" stroke-width="7" stroke-linecap="round" stroke-linejoin="round"/><rect x="4" y="24" width="74" height="28" rx="8" fill="#6CC4DE"/><rect x="4" y="56" width="74" height="28" rx="8" fill="#FFA91F"/><rect x="4" y="88" width="74" height="28" rx="8" fill="#D93A5E"/><rect x="0" y="49" width="82" height="7" rx="3.5" fill="#FFF6E5"/><rect x="0" y="81" width="82" height="7" rx="3.5" fill="#FFF6E5"/><rect x="35" y="92" width="12" height="18" rx="4" fill="#FFF6E5"/>` },
  medicine: { w: 74, h: 108, art: `<rect x="12" y="0" width="50" height="24" rx="6" fill="#07333F"/><path d="M6 26h62a6 6 0 0 1 6 6v64a12 12 0 0 1-12 12H12a12 12 0 0 1-12-12V32a6 6 0 0 1 6-6z" fill="#F07F0E"/><rect x="0" y="44" width="74" height="44" fill="#FFF6E5"/><path d="M31 50h12v10h10v12H43v10H31V72H21V60h10z" fill="#D93A5E"/>` },
};

/** A toy, standing on the bottom of its box. `u` is the size of one unit. */
export const toy = (id, cls = 'good') => {
  const t = toys[id];
  return `<svg class="${cls}" viewBox="0 0 ${t.w} ${t.h}" style="--w:${t.w};--h:${t.h}" aria-hidden="true">${t.art}</svg>`;
};
