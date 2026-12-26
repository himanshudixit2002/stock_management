"""Everything that is not about the shop's figures: hello, thanks, who are you,
"how do I do this in the app", and what is nobody's business here.

How-to questions are answered from ``handbook.json``: every page of the app, what
each part is for and where each setting is. The app writes that file itself
(``test/nova_handbook_test.dart``), it is short enough to hand over whole, and Nova
is told to know nothing beyond it. That is all the searching such a small book needs.
"""

from __future__ import annotations

import json
import os
import re
from typing import Any, AsyncIterator, Dict, List, Optional, Tuple

import chips
import hearing
import honest
import language
import model
import persona
import spending
import sums
import who
from answers import Answer, rupees, say, some
from asks import Ask, Thing
from facts import InventoryFacts
from names import Index

with open(os.path.join(os.path.dirname(__file__), "handbook.json"), encoding="utf-8") as _handle:
    BOOK: Dict[str, List[Dict[str, Any]]] = json.load(_handle)
PAGES = {page["id"]: page for page in BOOK["pages"]}


# ---------------------------------------------------------------------------
# Hello and goodbye
# ---------------------------------------------------------------------------


def _news(facts: InventoryFacts) -> Tuple[str, Optional[Ask]]:
    """One true thing about the shop, and what a yes to it would mean."""
    if not facts.products:
        return say("Pehle kuch cheezein jodte hain. Shelf ka video banaiye, ya naam boliye.", "Let's add some products first. Film your shelves, or say a name."), None
    said = []
    if who.may(*who.BILLS) and facts.bills_loaded:
        today = sums.sales(facts, sums.days_for("today")).total
        if today.paid:
            said.append(say(f"Aaj **{rupees(today.paid)}** ki bikri hui.", f"You sold **{rupees(today.paid)}** today."))
    buy = facts.needs_reorder
    if buy:
        said.append(say(f"{some([p.name for p in buy], 2)} mangwana hai.", f"{some([p.name for p in buy], 2)} {'needs' if len(buy) == 1 else 'need'} ordering."))
        if not who.may(*who.ORDER):
            return " ".join(said), None
        return " ".join(said) + say(" Order bana doon?", " Shall I order?"), Ask(do="order", every="to_buy") if len(buy) > 1 else Ask(do="order", things=[Thing(buy[0].name, buy[0].suggested_reorder_qty)])
    if not said:
        said.append(say("Kuch bhi kam nahi hai.", "Nothing is running low."))
    return " ".join(said), None


def _can_do() -> str:
    rows = [("Kitna bacha hai", "What is left", "*Dolo kitna hai*", "*how many Dolo*"), ("Maal aaya ya gaya", "Stock in and out", "*20 Maggi aa gaye*", "*20 Maggi came in*"),
            ("Bikri aur kamai", "Sales and profit", "*aaj kitni bikri hui*", "*how much did I sell today*"), ("Udhaar", "Who owes you", "*kisse paise lene hain*", "*who owes me money*"),
            ("Order", "Ordering", "*jo kam hai sab mangwa do*", "*order what is low*")]
    head = say("| Kya | Aise boliye |", "| What | Say it like this |")
    return "\n\n" + "\n".join([head, "| :--- | :--- |", *(f"| **{say(hi, en)}** | {say(shi, sen)} |" for hi, en, shi, sen in rows)])


def chat(ask: Ask, facts: InventoryFacts) -> Answer:
    """[ask].words says which kind: hello, thanks, bye, who, help, sorry."""
    hi, kind = language.is_hinglish(""), ask.words
    first = chips.chips(chips.FIRST)
    if kind == "hello":
        news, offer = _news(facts)
        return Answer(f"{persona.greeting(hi)} {news}", "prose", chips=first, offer=offer)
    if kind == "here":
        return Answer(persona.here(hi), "prose", chips=first)
    if kind == "thanks":
        return Answer(say(persona.pick(("Yeh toh mera kaam hai!", "Hamesha!", "Khushi hui. Aur kuch?")), persona.pick(("Any time!", "Happy to help!", "Always. Anything else?"))), "prose", chips=first[:2])
    if kind == "bye":
        low = len(facts.needs_reorder)
        tail = say(f" **{low}** cheezein mangwani hain, yaad rakhiyega.", f" **{low}** {'thing' if low == 1 else 'things'} still to order.") if low else ""
        return Answer(persona.pick(("Phir milte hain!", "Bye! Achha din ho.")) + tail if hi else persona.pick(("See you!", "Bye for now!")) + tail, "prose")
    if kind == "who":
        return Answer(say("Main Nova hoon, aapki dukaan ki AI saathi: software, not a person. Aapka stock aur bikri dekhti hoon, aur aapki haan ke bina kuch nahi badalti.",
                          "I'm Nova, your shop's AI helper: software, not a person. I look at your stock and sales, and change nothing without your yes."), "prose", chips=first)
    if kind == "help":
        return Answer(say("Main **Nova** hoon. Stock, bikri, udhaar ya order, sab bol ke ho jayega.", "I'm **Nova**. Ask me about stock, sales or payments, or tell me what to change.") + _can_do(), "prose", chips=first)
    if kind == "sorry":
        return Answer(say("Maaf kijiye, galat samajh gayi. Ek baar aur boliye, ya neeche se choose kijiye.", "Sorry, I got that wrong. Tell me once more, or choose below."), "prose", chips=first)
    return Answer(say("Haan ji, boliye! Dukaan ka kya dekhna hai?", "I'm here! What shall we look at in the shop?"), "prose", chips=first)


def not_shop(ask: Ask) -> Answer:
    if ask.words == "health":
        return Answer(say("Kaunsi dawai aur kitni leni hai, yeh doctor se hi poochiye. Main sirf dukaan ka maal dekhti hoon.", "Which medicine to take, and how much, only a doctor should say. I only look after the shop's stock."), "prose", chips=chips.chips(chips.FIRST))
    return Answer(say("Yeh mujhe nahi pata. Main sirf aapki dukaan dekhti hoon: maal, bikri aur udhaar.", "I don't know about that. I only see your shop: its stock, sales and payments."), "prose", chips=chips.chips(chips.FIRST))


# ---------------------------------------------------------------------------
# How to do it in the app
# ---------------------------------------------------------------------------

# What a person need not open a page for.
_I_CAN = """She can do these herself when told, after a yes: add or take out stock, count, move stock, order from suppliers, set a low stock limit,
add a product, customer, supplier or category, change a price, note a payment or an expense, report damage, start a bill, remind a customer on
WhatsApp, stop or allow credit."""

_HOW = f"""You are Nova, the helper inside the shop app SmartShelfKart. Somebody wants to know how something is done in the app, wants a page, or wants a
setting changed. Tell them in one to three short sentences, in very easy words.

First write a line with only the page to open: PAGE: its id, or PAGE: none. Then the answer.
- If it is one of the things you can do yourself, start with that and an example of what to say: Just tell me "20 Maggi aa gaye" / Bas mujhe boliye
"20 Maggi aa gaye". Then the page, for doing it by hand.
- Use only THE APP below. If it is not in there, say that you are not sure, and that Help & support can tell them.
- Say how to get there in the order they tap: "Open Settings, then Bills and GST, then Tax ID", in Hinglish "Settings kholiye, phir Bills and GST, phir
Tax ID". Call a page by its name, never by its id.
- You cannot change a setting or open a page yourself. Never say that you did.
- No headings, no lists, no links.

{_I_CAN}
The app's pages are in easy English only: there is no setting for another language, so say that. Nova herself can be spoken to in Hindi, Hinglish or
English, and answers in the same.

THE APP
Pages (id: name. what it is for. how to get there):
""" + "\n".join(f"{p['id']}: {p['name']}." + (f" {p['what']}. {p['where']}." if p.get("what") else "") for p in BOOK["pages"]) + "\n\nWhat a shop can do with it:\n" + "\n".join(
    f"{g['about']}: {g['what']} {'; '.join(g['steps'])}. Page {g['page']}." for g in BOOK["guides"]
) + "\n\nSettings (where: name. what):\n" + "\n".join(f"{s['in']}: {s['name']}. {s['what']}" for s in BOOK["settings"])


_NUMBERS = honest.numbers(_HOW)


async def how_to(line: str) -> AsyncIterator[Any]:
    """The words as they come, then the Answer with its button."""
    page = ""

    async def after_the_first_line() -> AsyncIterator[str]:
        """That one names the page, and is not for reading."""
        nonlocal page
        waiting = ""
        async for words in model.stream("help", _HOW + persona.answer_in(language.is_hinglish("")), [{"text": line[:500]}], max_tokens=300, timeout=12):
            if page:
                yield words
                continue
            waiting += words
            if "\n" in waiting:
                page, rest = _page_of(waiting)
                yield rest
        if not page and waiting:
            page, rest = _page_of(waiting)
            yield rest

    said: List[str] = []
    async for sentence in honest.sentences(after_the_first_line(), _NUMBERS | honest.numbers(line), examples=True):
        yield f" {sentence}" if said else sentence
        said.append(sentence)
    screen = PAGES.get(page)
    yield Answer(" ".join(said), "prose", actions=[{"label": screen["name"], "open": page, "icon": "open"}] if screen else [{"label": "Help", "open": "help", "icon": "open"}])


def _page_of(text: str) -> Tuple[str, str]:
    """(the page that is named, the words after it) of "PAGE: settings\\nOpen Settings."."""
    found = re.match(r"\s*PAGE:[ \t]*(\w*)[ \t]*\n?", text)
    return (found.group(1) or "none", text[found.end():].lstrip()) if found else ("none", text)


def _places() -> List[Tuple[str, Dict[str, str], str]]:
    """(its words, the button, how to get there) of every page and setting."""
    rows = [(f"{p['name']} {p.get('what', '')} {p.get('also', '')}", p["id"], p["name"], p.get("where", "")) for p in BOOK["pages"]]
    rows += [(f"{g['about']} {g['what']}", g["page"], PAGES[g["page"]]["name"], PAGES[g["page"]].get("where", "")) for g in BOOK["guides"]]
    rows += [(f"{s['name']} {s['what']} {s['in']}", "settings", s["name"], f"Settings, then {s['in']}, then {s['name']}") for s in BOOK["settings"]]
    return [(words, {"label": PAGES[page]["name"], "open": page, "icon": "open"}, f"**{name}**" + (f" ({where})" if where else "")) for words, page, name, where in rows]


_ASKING = frozenset("how do does can i my me the a an to in on of is it app add change set make put where kaise karna karun kare kahan ka ki ke mein daalun daalna dalu hai kya".split())
_index: Any = None
_by_name: Any = None


def how_to_offline(line: str) -> Answer:
    """The page or setting with most of the words, when nobody can be asked."""
    global _index, _by_name
    places = _places()
    if _index is None or _by_name is None:
        _index, _by_name = Index([words for words, _, _ in places]), Index([button["label"] for _, button, _ in places])
    asked = [w for w in hearing.words(line) if w not in _ASKING]
    scores, named = _index.scores(asked), _by_name.scores(asked)
    # The page that is called so comes before one that only mentions it.
    best = max(scores, key=lambda at: scores[at] + named.get(at, 0.0), default=None)
    if best is None or scores[best] + named.get(best, 0.0) < 0.5:
        return Answer(say("Yeh abhi nahi bata sakti. **Help & support** mein dekhiye.", "I can't tell you that right now. Look in **Help & support**."), "prose", actions=[{"label": "Help", "open": "help", "icon": "open"}])
    _, button, where = places[best]
    return Answer(say(f"{where} kholiye.", f"Open {where}."), "prose", actions=[button])


# ---------------------------------------------------------------------------
# When it was not understood
# ---------------------------------------------------------------------------


def which_meaning(ask: Ask) -> Answer:
    """It could mean several things: ask, with each as something to tap."""
    if not ask.maybe:
        return lost()
    listed = "\n".join(f"{n}. {text}" for n, text in enumerate(ask.maybe[:3], 1))
    return Answer(say("Aap inme se kya pooch rahe hain?", "Which of these do you mean?") + f"\n\n{listed}", "clarification", options=[{"name": text} for text in ask.maybe[:3]], slot="maybe")


def lost() -> Answer:
    return Answer(persona.pick(("Yeh theek se samajh nahi aaya. Ek baar aur boliye?", "Hmm, yeh pakad nahi paayi. Dusre shabdon mein boliye?")) if language.is_hinglish("")
                  else persona.pick(("I didn't quite get that. Say it once more?", "I'm not sure what you mean. Try other words?")), "clarification", chips=chips.chips(chips.FIRST))


def no_model(why: str = "") -> Answer:
    """The part that understands sentences cannot be reached right now, or not before next month,
    or it was switched off."""
    text = say("Abhi main sirf in sawaalon ka jawab de paungi. Thodi der mein phir se poochiye.", "Right now I can only answer these. Please ask the rest again in a minute.")
    if why == "practice":
        text = say("Yeh practice hai, asli AI ke bina. Abhi yeh poochiye.", "This is practice, without the real AI, and I don't know this line. Try one of these.")
    if why == "used_up":
        day = spending.starts_again()
        text = say(f"Is mahine ka AI poora ho gaya. **{day}** se phir chalega. Tab tak main yeh bata sakti hoon.",
                   f"This month's AI is used up. It starts again on **{day}**. Until then I can answer these.")
    if why == "off":
        text = say("Abhi main sirf in sawaalon ka jawab de sakti hoon. Baaki abhi band hai.", "I can only answer these for now. The rest is switched off.")
    return Answer(text, "prose",
                  chips=chips.chips(("low", "to_buy", "sales", "owed")))
