"""What somebody wants, as a filled-in form.

``reader.py`` fills one in from a sentence; ``answers.py`` and ``changes.py``
work from it. It holds what was said and nothing worked out: names as they were
understood, numbers as they were given.
"""

from __future__ import annotations

import re
from dataclasses import asdict, dataclass, field, fields
from typing import Any, Dict, List

# What they want to happen.
LOOK = "look"
STOCK = ("stock_in", "stock_out", "order")
# Things the app does after a yes: the name here -> the action in actions.py.
IN_APP = {
    "payment": "record_payment", "expense": "add_expense", "price": "change_price", "remind": "remind_customer",
    "bill": "start_bill", "damage": "report_damage", "credit": "set_credit", "new_customer": "add_customer",
    "new_supplier": "add_supplier", "new_category": "add_category", "set_supplier": "set_supplier",
    "set_category": "set_category",
}
DO = (
    LOOK, *STOCK, *IN_APP, "move", "count", "limit", "new_product", "setting", "open", "how_to", "advice", "sum",
    "chat", "not_shop", "unsure", "yes", "no",
)
# What a question is about.
ABOUT = (
    # which products
    "low", "out", "to_buy", "finish_first", "not_selling", "too_much", "expiring", "expired", "loss", "low_profit",
    "high_profit", "costliest", "cheapest", "products", "count_products",
    # one figure of the products, categories or places that are named, or of all
    "stock", "price", "cost", "profit_each", "days_left", "place", "supplier", "worth", "details",
    # what was sold
    "sales", "earned", "best_sellers", "slow_sellers", "bills", "buyers",
    # money still to be paid
    "owed", "i_owe",
    # what came in, and what was spent
    "came_in", "paid_in", "spent",
    # the shop as a whole
    "overview", "grow", "on_order", "setup",
)
WHEN = (
    "today", "yesterday", "day_before", "this_week", "last_week", "this_month", "last_month", "last_days", "this_year",
    "last_year", "all",
)
# What goes by days, and which of these come to one figure that two times can be held against.
TIMED = {"sales", "earned", "best_sellers", "slow_sellers", "bills", "buyers", "came_in", "paid_in", "spent"}
OVER_TIME = {"sales", "earned", "bills"}
PER = ("product", "category", "brand", "supplier", "customer", "place", "day", "weekday", "month")


@dataclass
class Thing:
    name: str
    qty: float = 0.0
    unit: str = ""


@dataclass
class Ask:
    do: str = LOOK
    about: str = ""
    things: List[Thing] = field(default_factory=list)
    party: str = ""
    category: str = ""
    supplier: str = ""
    place: str = ""
    to_place: str = ""
    leave_out: List[str] = field(default_factory=list)
    when: str = ""
    days: int = 0
    per: str = ""
    rank: str = ""                       # most | least
    top: int = 0
    above: float = 0.0
    below: float = 0.0
    late: bool = False
    # A change to every one of a group: "add 5 to all dairy", "order what is low".
    every: str = ""                      # low | out | to_buy | all
    amount: float = 0.0
    percent: bool = False
    way: str = ""                        # to | up | down, for a price
    buying: bool = False                 # the buying price, not the selling one
    method: str = ""
    name: str = ""
    phone: str = ""
    words: str = ""
    # For "unsure": up to three things it could mean, as plain sentences.
    maybe: List[str] = field(default_factory=list)

    def to_dict(self) -> Dict[str, Any]:
        """Only what is filled in."""
        out = {k: v for k, v in asdict(self).items() if v not in ("", 0, 0.0, False, [], None)}
        if self.things:
            out["things"] = [{k: v for k, v in asdict(t).items() if v} for t in self.things]
        return out


_NUMBERS = {"days": int, "top": int, "above": float, "below": float, "amount": float}
_ONE_OF = {"do": DO, "about": ABOUT, "when": WHEN, "per": PER, "rank": ("most", "least"), "way": ("to", "up", "down"),
           "every": ("low", "out", "to_buy", "all")}


def ask_from(raw: Any) -> Ask:
    """A form from the model's reply or from a file. Anything it should not hold is dropped."""
    if not isinstance(raw, dict):
        return Ask(do="unsure")
    raw = _as_meant(raw)
    ask = Ask()
    for f in fields(Ask):
        value = raw.get("except" if f.name == "leave_out" and "except" in raw else f.name)
        if value is None:
            continue
        if f.name == "things":
            ask.things = [t for t in (_thing(v) for v in value[:20]) if t] if isinstance(value, list) else []
            if not ask.things and isinstance(value, list) and len(value) == 1 and isinstance(value[0], dict):
                ask.amount = max(0.0, _number(value[0].get("qty")))      # "15 order karo": of what comes next
        elif f.name in ("leave_out", "maybe"):
            ask_list = [str(v).strip()[:120] for v in value[:5] if str(v).strip()] if isinstance(value, list) else []
            setattr(ask, f.name, ask_list)
        elif f.name in _NUMBERS:
            setattr(ask, f.name, _NUMBERS[f.name](max(0.0, _number(value))) or getattr(ask, f.name))
        elif f.name in ("late", "percent", "buying"):
            setattr(ask, f.name, value is True)
        else:
            # "Dairy and Snacks" may come as a list.
            text = " ".join((", ".join(str(v) for v in value) if isinstance(value, list) else str(value)).split())[:200]
            allowed = _ONE_OF.get(f.name)
            if f.name == "method":
                ask.method = _method(text)
            elif allowed is None or text in allowed:
                setattr(ask, f.name, text)
            elif f.name == "do":
                return Ask(do="unsure")
    return ask


_METHODS = (("upi", r"upi|g ?pay|google ?pay|phone ?pe|paytm|bhim|online|scan|qr"), ("cash", r"cash|nagad|naqad|nakad"), ("card", r"card|swipe|debit|credit"),
            ("cheque", r"che(?:que|ck)"), ("bank", r"bank|neft|imps|rtgs|transfer"))


def _method(said: str) -> str:
    """How it was paid, as the app calls it. "GPay" is UPI. Empty when it is none it knows."""
    return next((name for name, words in _METHODS if re.search(words, said.lower())), "")


def _as_meant(raw: Dict[str, Any]) -> Dict[str, Any]:
    """The same with a few fields put right that the model now and then writes its own way."""
    raw = dict(raw)
    percent, when, things = raw.get("percent"), raw.get("when"), raw.get("things")
    if _number(percent) and not _number(raw.get("amount")):
        raw["amount"], raw["percent"] = percent, True            # "percent": 20
    if isinstance(when, dict) and len(when) == 1:
        (raw["when"], days), = when.items()                      # "when": {"last_days": 7}
        raw["days"] = raw.get("days") or days
    if isinstance(things, (dict, str)):
        raw["things"] = things = [things]
    if isinstance(things, list):
        for t in things:
            for group in ("category", "supplier"):               # "things": [{"category": "Dairy"}]
                if isinstance(t, dict) and isinstance(t.get(group), str) and not t.get("name"):
                    raw[group] = raw.get(group) or t[group]
        raw["things"] = [{"name": t} if isinstance(t, str) else t for t in things]
    for name in ("except", "leave_out", "maybe"):
        if isinstance(raw.get(name), str):
            raw[name] = [raw[name]]
    return raw


def _thing(raw: Any) -> Thing | None:
    if not isinstance(raw, dict) or not str(raw.get("name") or "").strip():
        return None
    return Thing(" ".join(str(raw["name"]).split())[:120], max(0.0, _number(raw.get("qty"))), str(raw.get("unit") or "").strip()[:20])


def _number(value: Any) -> float:
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        return 0.0
    return float(value) if abs(value) < 1e9 else 0.0
