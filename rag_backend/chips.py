"""Short names for questions, and what is worth asking next.

A chip sends its sentence as if it had been typed. Every sentence here is in
``phrases.json``, so tapping one never needs the model.
"""

from __future__ import annotations

from typing import Dict, List, Sequence, Tuple

import sums
import who
from answers import say, when_text
from asks import TIMED, Ask

# about -> (Hindi, English, what the chip sends)
SHORT: Dict[str, Tuple[str, str, str]] = {
    "low": ("Kya kam hai", "What is low", "what is running low"),
    "out": ("Kya khatam hai", "What is finished", "what is out of stock"),
    "to_buy": ("Kya mangwana hai", "What to order", "what should i order"),
    "finish_first": ("Pehle kya khatam hoga", "What ends first", "what will finish first"),
    "not_selling": ("Kya nahi bik raha", "What is not selling", "what is not selling"),
    "too_much": ("Kya zyada hai", "What is too much", "what do i have too much of"),
    "expiring": ("Kya expire hoga", "What expires soon", "what is expiring soon"),
    "expired": ("Kya expire ho gaya", "What has expired", "what has expired"),
    "loss": ("Nuksaan wali cheezein", "What loses money", "what sells at a loss"),
    "low_profit": ("Kam kamai wali", "Least profit", "which products earn least"),
    "high_profit": ("Zyada kamai wali", "Most profit", "which products earn most"),
    "costliest": ("Sabse mehenga", "The costliest", "which product is costliest"),
    "cheapest": ("Sabse sasta", "The cheapest", "which product is cheapest"),
    "products": ("Sab cheezein", "All products", "show all products"),
    "worth": ("Maal kitne ka hai", "What stock is worth", "what is my stock worth"),
    "sales": ("Aaj ki bikri", "Sold today", "how much did i sell today"),
    "earned": ("Aaj ki kamai", "Earned today", "how much did i earn today"),
    "best_sellers": ("Sabse zyada kya bika", "What sells most", "best sellers"),
    "slow_sellers": ("Sabse kam kya bika", "What sells least", "what sells least"),
    "bills": ("Aaj ke bill", "Bills today", "how many bills today"),
    "owed": ("Kisse paise lene hain", "Who owes me", "who owes me money"),
    "i_owe": ("Kisko paise dene hain", "Whom I owe", "whom do i have to pay"),
    "overview": ("Dukaan ka haal", "How is the shop", "how is my shop doing"),
    "grow": ("Kamai kaise badhegi", "How to earn more", "how do i grow my business"),
    "on_order": ("Kya aana baaki hai", "What is on order", "what is on order"),
    "came_in": ("Aaj kya aaya", "What came in", "what stock came in today"),
    "paid_in": ("Aaj kitna paisa aaya", "Money received", "how much money did i get today"),
    "spent": ("Kitna kharcha hua", "What was spent", "how much did i spend this month"),
}
# The sales of a time, by the names of ``asks.WHEN``.
TIMES: Tuple[Tuple[str, str, str], ...] = (
    ("this_month", "Is mahine", "this month"), ("last_month", "Pichle mahine", "last month"), ("this_week", "Is hafte", "this week"),
    ("yesterday", "Kal", "yesterday"),
)
_NEXT: Dict[str, Tuple[str, ...]] = {
    "low": ("to_buy", "finish_first"), "out": ("to_buy", "low"), "to_buy": ("not_selling", "on_order"),
    "finish_first": ("to_buy", "best_sellers"), "not_selling": ("too_much", "best_sellers"), "too_much": ("not_selling", "best_sellers"),
    "expiring": ("expired", "not_selling"), "expired": ("expiring", "not_selling"), "loss": ("low_profit", "high_profit"),
    "low_profit": ("loss", "high_profit"), "high_profit": ("low_profit", "best_sellers"), "costliest": ("cheapest", "high_profit"),
    "cheapest": ("costliest", "high_profit"), "products": ("low", "worth"), "count_products": ("products", "low"), "worth": ("not_selling", "best_sellers"),
    "best_sellers": ("not_selling", "high_profit"), "slow_sellers": ("not_selling", "best_sellers"), "buyers": ("owed", "best_sellers"),
    "owed": ("sales", "overview"), "i_owe": ("owed", "sales"), "came_in": ("on_order", "to_buy"), "paid_in": ("owed", "sales"), "spent": ("earned", "sales"), "grow": ("best_sellers", "not_selling"), "on_order": ("to_buy", "low"), "setup": ("products", "low"),
}
# The first three that whoever asks may know.
FIRST = ("sales", "low", "owed", "to_buy", "not_selling")


def chip(about: str) -> Dict[str, str]:
    hindi, english, sentence = SHORT[about]
    return {"label": say(hindi, english), "prompt": sentence}


def chips(abouts: Sequence[str]) -> List[Dict[str, str]]:
    return [chip(a) for a in abouts if not who.missing(a)][:3]


def after(ask: Ask, product: str = "") -> List[Dict[str, str]]:
    """What somebody may want to know next."""
    if product:
        sold = {"label": say("Kitna bika", "How many sold"), "prompt": f"how many {product} sold"}
        lasts = {"label": say("Kitne din chalega", "How long it lasts"), "prompt": f"how many days will {product} last"}
        price = {"label": "Rate", "prompt": f"price of {product}"}
        return [c for c, about in ((sold, "sales"), (lasts, "days_left"), (price, "price")) if about != ask.about][:2]
    if ask.about in {"sales", "earned", "bills"} and not ask.things:
        noun = {"sales": ("bikri", "sales"), "earned": ("kamai", "profit"), "bills": ("bill", "bills")}[ask.about]
        when = [t for t in TIMES if t[0] != (ask.when or "today")][:2]
        return [{"label": say(f"{hindi} ki {noun[0]}", f"{noun[1].capitalize()} {english}"), "prompt": f"{noun[1]} {english}"} for _, hindi, english in when]
    return chips(_NEXT.get(ask.about, FIRST))


def title(ask: Ask) -> str:
    """A few words for a heading over one of several answers."""
    if ask.do != "look":
        return {"advice": say("Salah", "Advice"), "sum": say("Hisaab", "The sum"), "chat": "Nova"}.get(ask.do, say("Kaam", "To do"))
    if ask.about in {"stock", "price", "cost", "profit_each", "days_left", "place", "supplier", "details"}:
        return ", ".join(t.name for t in ask.things[:2]) or ask.category or ask.supplier or say("Maal", "Stock")
    hindi, english, _ = SHORT.get(ask.about, ("Jawab", "Answer", ""))
    if ask.about not in TIMED or not ask.days and ask.when in {"", "today"}:
        return say(hindi, english)
    short = {"sales": say("Bikri", "Sales"), "earned": say("Kamai", "Profit"), "bills": "Bills"}.get(ask.about) or say(hindi, english)
    return f"{short}, {when_text(sums.days_for(ask.when or 'last_days', ask.days))}"
