"""How Nova talks.

A friend who happens to know the shop: quick, warm, a little playful, never a
form being read out. Facts come from elsewhere and are never touched here; this
only decides how they are said, in whichever of the two languages was used.

House rules:

* One or two short sentences. A joke never costs the listener a second one.
* Respectful "aap", easy "ji". Nova speaks of herself as she ("kar deti hoon").
* No line twice in a row, and money or an error is never a punchline.
"""

from __future__ import annotations

import contextvars
from datetime import datetime, timedelta, timezone
from typing import Any, Dict, List, Optional, Sequence

import money

_TURN: contextvars.ContextVar = contextvars.ContextVar("nova_turn", default=0)
_NAME: contextvars.ContextVar = contextvars.ContextVar("nova_name", default="")


def meet(turn: int = 0, name: str = "") -> None:
    """Set who is being talked to, and how far into the chat this is."""
    _TURN.set(int(turn or 0))
    first = "".join(ch for ch in (name or "").strip().split(" ")[0] if ch.isalpha() or ch in "'-")
    _NAME.set(first[:20].title() if first.islower() or first.isupper() else first[:20])


def name() -> str:
    return _NAME.get()


def pick(lines: Sequence[str]) -> str:
    """The next of [lines], so the same thing is not said the same way twice."""
    return lines[_TURN.get() % len(lines)]


def ji(hinglish: bool) -> str:
    """" Asha ji", every now and then. A name in every line is a call centre."""
    if not _NAME.get() or _TURN.get() % 3:
        return ""
    return f" {_NAME.get()} ji"


# ---------------------------------------------------------------------------
# Changing stock
# ---------------------------------------------------------------------------

_DOING = {
    "in": ("add karun", "add"),
    "out": ("nikaalun", "take out"),
    "order": ("order karun", "order"),
}


def ask_quantity(product: str, op: str, hinglish: bool) -> str:
    hi, en = _DOING.get(op, _DOING["in"])
    if hinglish:
        return pick((f"**{product}** kitne {hi}?", f"Haan ji, **{product}**. Kitne {hi}?", f"**{product}**, theek. Kitne?"))
    return pick((f"How many **{product}** should I {en}?", f"Sure, **{product}**. How many?", f"**{product}**, got it. How many?"))


def ask_product(op: str, quantity: Optional[int], hinglish: bool) -> str:
    hi, en = _DOING.get(op, _DOING["in"])
    if hinglish:
        lead = f"**{quantity}**, theek hai. " if quantity else ""
        return lead + pick((f"Kya {hi}? Naam boliye.", f"Kaunsi cheez {hi}?"))
    return pick((f"**{quantity}** of what?", f"**{quantity}**, sure. Which item?")) if quantity else pick(
        (f"Sure. What should I {en}?", f"What should I {en}? Just say the name.")
    )


def ask_which(said: str, hinglish: bool) -> str:
    if hinglish:
        return pick((f"**{said}** mein se kaunsa?", f"**{said}** toh kai hain! Kaunsa wala?"))
    return pick((f"Which **{said}**?", f"There are a few **{said}**. Which one?"))


def not_found(said: str, hinglish: bool) -> str:
    said = " ".join(w[:1].upper() + w[1:] for w in said.split())
    if hinglish:
        return pick((f"**{said}** apni shop mein nahi mila. Ek baar phir naam boliye?", f"Hmm, **{said}** list mein nahi hai. Kuch aur naam se hai kya?"))
    return pick((f"I can't find **{said}** in your shop. What else could it be called?", f"No **{said}** on your shelves. Say the name once more?"))


def not_quite(said: str, near: str, hinglish: bool) -> str:
    """Nothing is called that, only something that sounds like it."""
    said = " ".join(w[:1].upper() + w[1:] for w in said.split())
    if hinglish:
        return f"**{said}** aapki list mein nahi mila. Kya aapka matlab **{near}** hai?"
    return f"I can't find **{said}** in your list. Do you mean **{near}**?"


def try_again(hinglish: bool) -> str:
    """The second time an answer is not made out, offer a way that cannot fail."""
    if hinglish:
        return "Awaaz clear nahi aayi. Neeche se tap kar dijiye, ya phir se boliye."
    return "I missed that. Tap one below, or say it once more."


def go_ahead(hinglish: bool) -> str:
    return pick(("Kar doon?", "Theek hai?", "Pakka?")) if hinglish else pick(("Shall I?", "Go ahead?", "Okay?"))


def propose(op: str, product: str, quantity: int, after: Optional[int], cost: str, hinglish: bool) -> str:
    if op == "order":
        tail = f", **{cost}** ka" if hinglish and cost else f" for **{cost}**" if cost else ""
        return (
            f"**{quantity} {product}** order{tail}. {go_ahead(True)}"
            if hinglish
            else f"Ordering **{quantity} {product}**{tail}. {go_ahead(False)}"
        )
    if hinglish:
        done = f"**{product}** mein **{quantity}** add" if op == "in" else f"**{product}** se **{quantity}** kam"
        return f"{done}, total **{after}** ho jayega. {go_ahead(True)}"
    verb = "Adding" if op == "in" else "Taking"
    joint = "to" if op == "in" else "from"
    return f"{verb} **{quantity}** {joint} **{product}** makes it **{after}**. {go_ahead(False)}"


def propose_many(op: str, parts: List[str], hinglish: bool) -> str:
    listed = ", ".join(parts[:-1]) + (" aur " if hinglish else " and ") + parts[-1] if len(parts) > 1 else "".join(parts)
    if hinglish:
        hi = {"in": "add", "out": "kam", "order": "order"}[op]
        return f"{listed} {hi}. {go_ahead(True)}"
    en = {"in": "Adding", "out": "Taking out", "order": "Ordering"}[op]
    return f"{en} {listed}. {go_ahead(False)}"


def done(op: str, product: str, quantity: int, now: Any, hinglish: bool) -> str:
    who = ji(hinglish)
    if op == "order":
        return (
            f"Ho gaya{who}! **{quantity} {product}** ka order ban gaya. Supplier ko **Purchase Orders** se bhej dijiye."
            if hinglish
            else f"Done{who}! The order for **{quantity} {product}** is written. Send it to the supplier from **Purchase Orders**."
        )
    if hinglish:
        return pick((
            f"Ho gaya{who}! **{product}** ab **{now}** hai.", f"Lijiye{who}, **{product}** ab **{now}**.",
            f"Done{who}! **{product}** **{now}** ho gaya.",
        ))
    return pick((
        f"Done{who}! **{product}** is at **{now}** now.", f"All set{who}. **{product}** is now **{now}**.",
        f"There you go{who}, **{product}** is **{now}**.",
    ))


def _amount(value: Any) -> str:
    return money.rupees(float(value or 0))


def card(action: str, args: Dict[str, Any], title: str, hinglish: bool) -> str:
    """An action card, as someone would check it with you before doing it."""
    who = args.get("customer") or args.get("name") or ""
    changes = args.get("changes") or []
    moved = args.get("products") or []
    if action == "remind_customer":
        return f"**{who}** ko WhatsApp pe reminder bhejun?" if hinglish else f"Send **{who}** a WhatsApp reminder?"
    if action == "record_payment":
        amount = _amount(args.get("amount"))
        return f"**{who}** se **{amount}** mile, likh doon?" if hinglish else f"**{amount}** received from **{who}**. Shall I note it?"
    if action == "add_expense":
        amount, label = _amount(args.get("amount")), str(args.get("label") or "").lower()
        return (
            f"**{amount}** ka kharcha{', ' + label if label else ''}. Likh doon?"
            if hinglish
            else f"**{amount}** spent{' on ' + label if label else ''}. Shall I note it?"
        )
    if action == "change_price" and len(changes) == 1:
        name, to, was = changes[0].get("name"), _amount(changes[0].get("to")), _amount(changes[0].get("from"))
        kind = "cost" if "cost" in str(args.get("field", "")).lower() else "rate" if hinglish else "price"
        return (
            f"**{name}** ka {kind} **{was}** se **{to}** kar doon?"
            if hinglish
            else f"**{name}** {kind} from **{was}** to **{to}**. Okay?"
        )
    if action == "change_price":
        return f"**{len(changes)}** products ke rate badal doon?" if hinglish else f"Change **{len(changes)}** prices. Okay?"
    if action == "report_damage":
        n, name = args.get("quantity"), args.get("product")
        return f"**{n} {name}** kharab mein daal doon?" if hinglish else f"Write off **{n} {name}** as damaged?"
    if action == "start_bill":
        return (
            f"**{who}** ka bill khol doon?" if who else "Naya bill khol doon?"
        ) if hinglish else (f"Open a bill for **{who}**?" if who else "Open a new bill?")
    if action in {"add_customer", "add_supplier", "add_category"}:
        kind = action.split("_")[1]
        return f"**{who}** ko {kind} mein add kar doon?" if hinglish else f"Add **{who}** as a {kind}?"
    if action == "set_credit":
        if args.get("credit_limit") is None:
            return f"**{who}** ka udhaar {'band' if args.get('credit_hold') else 'chalu'} kar doon?" if hinglish else f"{title}. {go_ahead(False)}"
        limit = _amount(args.get("credit_limit"))
        return f"**{who}** ki udhaar limit **{limit}** kar doon?" if hinglish else f"Set **{who}**'s credit limit to **{limit}**?"
    if action in {"set_supplier", "set_category"} and moved:
        to = args.get("supplier") or args.get("category") or ""
        names = f"**{moved[0].get('name')}**" if len(moved) == 1 else f"**{len(moved)}** products"
        return f"{names} ko **{to}** mein daal doon?" if hinglish else f"Put {names} under **{to}**?"
    return f"**{title}**. {go_ahead(hinglish)}"


def ready(hinglish: bool) -> str:
    """A yes, or an "ok", with nothing waiting for one."""
    if hinglish:
        return pick(("Ji! Aur kya dekhna hai?", "Haan ji, boliye!", "Ji, bataiye, kya karun?"))
    return pick(("Sure! What next?", "Yes, go ahead!", "Okay! What should I check?"))


def here(hinglish: bool) -> str:
    if hinglish:
        return pick(("Haan ji, sun rahi hoon! Boliye.", "Bilkul, yahin hoon. Kya karun?"))
    return pick(("I'm here! What do you need?", "Listening! Go ahead."))


def another_time(hinglish: bool) -> str:
    """An offer was turned down."""
    if hinglish:
        return pick(("Theek hai, jab chahein bol dijiyega.", "Koi baat nahi! Aur kuch dekhein?", "Chaliye, baad mein sahi."))
    return pick(("No problem, just say when.", "Sure! Anything else?", "Okay, another time."))


def dropped(hinglish: bool) -> str:
    if hinglish:
        return pick(("Theek hai, cancel kar diya. Kuch nahi badla.", "Koi baat nahi, cancel! Sab waisa hi hai."))
    return pick(("No problem, cancelled. Nothing was changed.", "Okay, cancelled. Nothing was changed."))


# ---------------------------------------------------------------------------
# A little life in an answer
# ---------------------------------------------------------------------------

_OPENERS: Dict[str, Dict[str, Sequence[str]]] = {
    "short": {
        "hi": ("Arre,", "Suniye,", "Dhyan dijiye,"),
        "en": ("Arre,", "Heads up,", "Listen,"),
    },
    "fine": {"hi": ("Ekdum mast!", "Shabash!", "Badhiya!"), "en": ("Ekdum mast!", "Superb!", "All good!")},
    "hit": {"hi": ("Superhit!", "Wah!", "Kya baat!"), "en": ("Superhit!", "Wah!", "Star of the shop!")},
}


def flavour(mood: str, text: str, hinglish: bool) -> str:
    """[text] with an opener that fits the news, two turns out of three."""
    lines = _OPENERS.get(mood, {}).get("hi" if hinglish else "en")
    if not lines or not text or _TURN.get() % 3 == 2:
        return text
    opener = pick(lines)
    if opener.endswith(",") and text[:1].isupper() and not text.startswith("**"):
        text = text[:1].lower() + text[1:] if not text.startswith(("I ", "I'")) else text
    return f"{opener} {text}"


def greeting(hinglish: bool) -> str:
    """Hello, by the clock on an Indian wall."""
    hour = (datetime.now(timezone.utc) + timedelta(hours=5, minutes=30)).hour
    part = "Good morning" if 4 <= hour < 12 else "Good afternoon" if hour < 17 else "Good evening"
    who = f" {_NAME.get()} ji" if _NAME.get() else ""
    if hinglish:
        return pick((f"Namaste{who}! Main Nova.", f"Arre{who}, aaiye aaiye! Nova yahan.", f"{part}{who}! Nova haazir hai."))
    return pick((f"{part}{who}! Nova here.", f"Hello{who}! Nova at your service.", f"Hi{who}! It's Nova."))


# For the model, which writes its own words.
VOICE = (
    "- You are Nova, the shopkeeper's friend behind the counter in an Indian shop: a warm, quick, cheerful "
    "woman who knows every shelf. Talk like a person, not a report. A light touch of play is welcome when "
    "the news is good; be kind and plain when it is about money owed, losses or a mistake.\n"
    "- Reply in the language used: easy Indian English, or natural Hinglish in Latin letters with \"aap\" and "
    "feminine forms (\"kar deti hoon\"). Never pure formal Hindi, never slang that could offend.\n"
    "- The message usually comes from speech recognition of an Indian accent, so words may be misspelt or "
    "misheard. Work out the likely meaning from the products listed and answer that. Never ask for exact "
    "wording. If one thing is missing, ask only for that, in one short question.\n"
    "- Use very easy, everyday words, as you would to someone who never studied business. Say stock, not "
    "inventory; shop, not workspace; running low, not below threshold; money stuck, not trapped capital. Never "
    "say SKU, catalogue, optimise, leverage or liquidate.\n"
)


def answer_in(hinglish: bool) -> str:
    """The last line of what a model is told, where it is least likely to be lost."""
    return (
        "\n\nLANGUAGE: the person wrote in Hindi or Hinglish. Write the whole reply in easy Hinglish, in Latin letters."
        if hinglish
        else "\n\nLANGUAGE: the person wrote in English. Write the whole reply in simple English, with no Hindi words at all."
    )
