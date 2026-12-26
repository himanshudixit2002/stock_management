/**
 * What the platform says today, in the words the pages use.
 *
 * Two switches in super admin (Settings), read when the site is built (plans.mjs):
 *
 * - `free`: everything is free for everyone. Then no page speaks of plans, limits
 *   or later prices, because none of them counts. Off, the pages tell the plans.
 * - `byInvitation`: a new shop needs an invitation. Every page that sends somebody
 *   to the sign-up says so and how to get one, or they would meet a closed door.
 *
 * "Free" is only said while nothing at all has to be paid, and it is never said to
 * last for ever: nobody has promised that.
 */
import { site, program, plans } from './site.mjs';
import { allFree, rupees } from './plans.mjs';

export const FREE_FOR_ALL = program.free;
export const BY_INVITATION = program.byInvitation;

/** Nobody pays anything today, whatever the reason. */
export const NOTHING_TO_PAY = FREE_FOR_ALL || allFree(plans);

/* As in the app (WhatsAppShare.normalizePhone): a number without a country is Indian. */
function whatsapp(phone) {
  const digits = phone.replace(/\D/g, '').replace(/^00/, '').replace(/^0(?=\d{10}$)/, '');
  return digits.length === 10 ? `91${digits}` : digits;
}

/* On WhatsApp where super admin has a number for it, and else by email. */
const wish = encodeURIComponent('I would like an invitation to SmartShelfKart for my shop');
const phone = whatsapp(program.phone ?? '');
const ask = phone
  ? `href="https://wa.me/${phone}?text=${wish}" rel="noopener"`
  : `href="mailto:${program.email || site.email}?subject=${wish}"`;

/** A link to ask for an invitation. */
export const askForOne = (words = 'Ask us for one') => `<a ${ask}>${words}</a>`;

/** The line under a button that opens a shop. Empty when anybody can. */
export const inviteLine = BY_INVITATION
  ? `New shops come in by invitation. No invitation yet? ${askForOne()}.`
  : '';

/** The same without a link, for a description. */
export const invitePlain = BY_INVITATION ? 'New shops come in by invitation.' : '';

/** "₹0, no card." for the line beside a button. */
export const noCard = NOTHING_TO_PAY ? `${rupees(0)}, no card.` : 'No card to start.';

/** "in every plan", where no page speaks of plans. */
export const inEveryPlan = FREE_FOR_ALL ? 'for everyone' : 'in every plan';

/** "Free for everyone.", at the end of a line that tells what is in the app. */
export const freeLine = FREE_FOR_ALL
  ? 'Free for everyone.'
  : NOTHING_TO_PAY ? 'Free in every plan for now.' : 'In every plan.';

/**
 * Words that speak of our plans, for the check at the end of the build: while
 * everything is free for everyone no page has them. A page that tells of the plans of
 * other apps may say "plan", and does.
 */
export const OUR_PLANS = /\b(every tier|any tier|our plans?|no plans\b|which plans have|starter|growth plan|max plan|pro plan)\b/i;

/** How long it stays free, in a sentence that promises no more than is true. */
export const IF_IT_CHANGES = 'If that changes one day, we tell you before.';

/** How somebody gets in, as a question with its answer. */
export const howToGetIn = {
  q: 'How do I get an invitation?',
  a: `${askForOne('Write to us')} and tell us the name of your shop, and where it is. You get a link that opens your shop, and a code of 8 letters and digits for the Android app. Helpers of a shop need no invitation: the owner gives them a key.`,
};
