"""Changing stock by talking about it.

Nobody behind a counter says "add 20 units of Maggi 2-Minute Noodles 70g". They
say "maggi bees daal do", or "maggi add karo" and then, when asked, "bees". This
reads whatever was said, keeps what it understood, and asks only for the piece
that is missing. Saying "nahi, tees" changes the number, not the whole sentence.

It writes nothing. Every path through here ends in a question or in a card that
names the product and the number, and only a yes to that card moves stock.
"""

from __future__ import annotations

import re
from dataclasses import dataclass, field
from typing import Any, Dict, List, Optional, Sequence, Tuple

import hearing
import naming
from facts import InventoryFacts, ProductFact
from hearing import Heard, Named

# The pending-store marker for a change that is missing something.
TOOL = "__change__"

MAX_ITEMS = 12
MAX_OPTIONS = 6
# A figure longer than this is a barcode or a phone number, not a count.
MAX_QUANTITY = 99999

IN, OUT, ORDER = "in", "out", "order"
TOOLS = {IN: "update_stock", OUT: "update_stock", ORDER: "create_purchase_order"}

_NO = {"nahi", "nahin", "nai", "no", "not", "nope", "galat", "wrong", "sorry", "instead", "actually", "balki"}
_ALSO = re.compile(r"^(?:aur|and|also|plus|saath mein|sath me|iske saath)\b")
_NOT_STOCK = re.compile(
    r"\b(?:customers?|suppliers?|vendors?|categor\w+|expenses?|kharch\w*|payments?|paid|bills?|invoices?|new|naya|nayi|naye"
    r"|products?|price|rate|limit|credit|udhaar|udhar|threshold|minimum|remind\w*|transfer\w*|move|shift|audit|count(?:ed)?)\b"
)
_ORDINALS = (
    {"pehla", "pehle", "pehli", "first", "1", "1st"},
    {"doosra", "dusra", "doosre", "dusre", "doosri", "dusri", "second", "2", "2nd"},
    {"teesra", "tisra", "teesre", "teesri", "third", "3", "3rd"},
    {"chautha", "chauthi", "fourth", "4", "4th"},
)
_BESIDE_A_COUNT = {"aur", "and", "ka", "ke", "ki", "of", "bhi", "please", "ji", "bhai", "haan"}
_THE_ONE = {"wala", "wali", "wale", "vala", "vali", "waala", "waali", "one"}
_LAST = {"last", "aakhri", "akhri", "aakhiri"}
# What someone calls a delivery before saying what is in it.
_GOODS = {"saman", "samaan", "saaman", "maal", "mal", "delivery", "cheez", "cheezein", "cheeze", "goods"}
_MEASURED = {"mg", "mcg", "kg", "kgs", "kilo", "gram", "grams", "g", "gm", "litre", "litres", "liter", "liters", "l", "ml"}
_SIZE_UNIT = {"kgs": "kg", "kilo": "kg", "gram": "g", "grams": "g", "gm": "g", "litre": "l", "litres": "l", "liter": "l", "liters": "l"}


@dataclass
class Item:
    """One product and how many. Several ids while it is not clear which."""

    products: List[str] = field(default_factory=list)
    quantity: Optional[int] = None

    @property
    def settled(self) -> bool:
        return len(self.products) == 1 and self.quantity is not None


@dataclass
class Change:
    op: str = ""
    items: List[Item] = field(default_factory=list)
    location: str = ""
    # A name nothing in this shop sounds like, as it was said.
    unknown: str = ""
    # How often the open question has gone unanswered.
    tries: int = 0
    # The words the numbers came from, for "2 boxes" of a ten-to-a-box product.
    said: str = ""

    def to_dict(self) -> Dict[str, Any]:
        return {
            "op": self.op, "items": [{"products": i.products, "quantity": i.quantity} for i in self.items],
            "location": self.location, "unknown": self.unknown, "tries": self.tries, "said": self.said,
        }

    @classmethod
    def from_dict(cls, raw: Dict[str, Any]) -> "Change":
        return cls(
            op=str(raw.get("op") or ""),
            items=[Item(list(i.get("products") or []), i.get("quantity")) for i in raw.get("items") or []],
            location=str(raw.get("location") or ""), unknown=str(raw.get("unknown") or ""),
            tries=int(raw.get("tries") or 0), said=str(raw.get("said") or ""),
        )

    @property
    def missing(self) -> str:
        """The next thing to ask for: product | which | quantity | op | "" for nothing."""
        if not self.items or any(not i.products for i in self.items):
            return "product"
        if any(len(i.products) > 1 for i in self.items):
            return "which"
        if not self.op:
            return "op"
        if any(i.quantity is None for i in self.items):
            return "quantity"
        return ""

    @property
    def open_item(self) -> Optional[Item]:
        """The item the open question is about."""
        kind = self.missing
        if kind == "which":
            return next(i for i in self.items if len(i.products) > 1)
        if kind == "quantity":
            return next(i for i in self.items if i.quantity is None)
        if kind == "product":
            return next((i for i in self.items if not i.products), None)
        return None


# ---------------------------------------------------------------------------
# Picking a sentence apart
# ---------------------------------------------------------------------------

@dataclass
class Bits:
    """What one sentence contributes, in the order it was said."""

    tokens: List[str]
    op: str = ""
    names: List[Named] = field(default_factory=list)
    numbers: List[Tuple[int, int]] = field(default_factory=list)     # (position, value)
    location: str = ""
    no_at: int = -1                                                  # position of the last "nahi"
    leftover: List[str] = field(default_factory=list)
    asking: bool = False


_OPS = [(op, re.compile(rf"(?<!\S)(?:{hearing.VERBS[op]})(?!\S)")) for op in (ORDER, OUT, IN)]
_ARRIVED = re.compile(r"\b(?:aa ?ga\w*|aay[aei]\w*|aaye|aaya|received|came|mila|mile|mili)\b")


def _op_in(line: str) -> str:
    for op, pattern in _OPS:
        if pattern.search(line):
            # "Order aa gaya": it has been delivered, not asked for.
            if op == ORDER and _ARRIVED.search(line):
                return IN
            return op
    return ""


def _place(tokens: Sequence[str], taken: set, facts: InventoryFacts) -> Tuple[str, set]:
    """A shelf named in the sentence, by sound, and the tokens that named it."""
    places = list(facts.known_locations)
    best: Tuple[float, str, set] = (0.0, "", set())
    for name in places:
        want = hearing.words(name)
        for at in range(len(tokens) - len(want) + 1):
            span = set(range(at, at + len(want)))
            if span & taken:
                continue
            score = min(hearing.alike(tokens[at + k], w) for k, w in enumerate(want))
            after = tokens[at + len(want)] if at + len(want) < len(tokens) else ""
            before = tokens[at - 1] if at else ""
            pointed = after in {"mein", "me", "se", "main", "ke", "wale", "wala"} or before in {"in", "from", "at", "to"}
            everyday = all(t in hearing.COMMON_WORDS or t in hearing.planner._NEUTRAL for t in want)
            if score >= (0.8 if pointed else 0.88) and (pointed or not everyday or len(tokens) <= 2) and score > best[0]:
                best = (score, name, span)
    return best[1], best[2]


def scan(heard: Heard, facts: InventoryFacts) -> Bits:
    tokens = heard.tokens or hearing.words(heard.said)
    bits = Bits(tokens=tokens, names=list(heard.names))
    taken = {i for n in bits.names for i in range(n.start, n.end)}
    bits.location, where = _place(tokens, taken, facts)
    taken |= where
    line = " ".join("#" if i in taken else t for i, t in enumerate(tokens))
    bits.op = _op_in(line)
    bits.asking = hearing.is_question(line)
    absent = set(hearing.ear_for(facts).brands_not_sold(tokens))
    for i, t in enumerate(tokens):
        if i in taken:
            continue
        if i in absent:
            bits.leftover.append(t)
        elif t.isdigit() and 0 < int(t) <= MAX_QUANTITY:
            after = tokens[i + 1] if i + 1 < len(tokens) else ""
            if after in _MEASURED and _is_pack_size(t, after, bits.names):
                continue                      # "5 kg atta" is the 5kg bag, not five bags
            if _is_strength(t, i, bits.names):
                continue                      # "Dolo 650" is its name, not six hundred and fifty of it
            bits.numbers.append((i, int(t)))
        elif t in _NO:
            bits.no_at = i
        elif t in _GOODS:
            continue
        elif not hearing.ear_for(facts).known(t) and not t.isdigit():
            bits.leftover.append(t)
    return bits


def _is_pack_size(number: str, unit: str, names: List[Named]) -> bool:
    size = number + _SIZE_UNIT.get(unit, unit)
    return any(size in hearing.words(p.name) for n in names for p in n.products)


def _is_strength(number: str, at: int, names: List[Named]) -> bool:
    """Whether a number straight after a name is the end of that name."""
    ways = {number, f"{number}mg", f"{number}mcg"}
    return any(
        n.end == at and n.products and all(ways & set(hearing.words(p.name)) for p in n.products) for n in names
    )


def _pair(bits: Bits) -> List[Item]:
    """Match counts to products: "20 maggi aur 10 parle g", "maggi 20 parle g 10"."""
    items: List[Item] = []
    for n in bits.names:
        ids = [p.id for p in n.products]
        # The same thing named twice around one number is still one thing.
        if len(bits.numbers) > 1 or all(i.products != ids for i in items):
            items.append(Item(ids))
    numbers = list(bits.numbers)
    if not items or not numbers:
        return items
    if len(numbers) == 1:
        for item in items:
            item.quantity = numbers[0][1]
        return items
    ahead = numbers[0][0] < bits.names[0].start
    left = list(numbers)
    for item, name in zip(items, bits.names):
        near = [n for n in left if (n[0] < name.start) == ahead]
        if not near:
            continue
        pick = max(near) if ahead else min(near)
        item.quantity = pick[1]
        left.remove(pick)
    return items


# ---------------------------------------------------------------------------
# A new request
# ---------------------------------------------------------------------------

def read(heard: Heard, facts: InventoryFacts, focus: Optional[ProductFact] = None) -> Optional[Change]:
    """The stock change a sentence asks for, however much of it is there.

    [focus] is the product being talked about, for "20 aur daal do". None when
    this is a question, or about something other than counts of products.
    """
    bits = scan(heard, facts)
    line = " ".join(bits.tokens)
    if bits.asking or _NOT_STOCK.search(line) or not (bits.op or _only_counts(bits)):
        return None
    if any(m.kind == "customer" for m in _people(bits.tokens, facts)):
        return None                                       # "sold 5 vim to Sharma" is a bill
    change = Change(op=bits.op, items=_pair(bits)[:MAX_ITEMS], location=bits.location, said=line)
    if not change.items:
        if bits.leftover:
            if not bits.numbers or all(naming.is_everyday(w) for w in bits.leftover):
                return None                               # "give me 3 ideas" is not about goods
            change.unknown = " ".join(bits.leftover)
        amount = bits.numbers[0][1] if bits.numbers else None
        # "20 aur daal do" is about what was just discussed. Without a number it
        # is anyone's guess, and asking costs less than guessing.
        named = [focus.id] if focus is not None and amount is not None and not change.unknown else []
        change.items = [Item(named, amount)]
    return change


def _only_counts(bits: Bits) -> bool:
    """"Maggi 40": a product and how many, and not a word about what to do."""
    named = {i for n in bits.names for i in range(n.start, n.end)}
    numbered = {at for at, _ in bits.numbers}
    rest = [t for i, t in enumerate(bits.tokens) if i not in named and i not in numbered]
    return bool(named and numbered) and all(t in hearing.UNITS or t in _BESIDE_A_COUNT for t in rest)


def _people(tokens: Sequence[str], facts: InventoryFacts):
    return hearing.graph_for(facts).link(list(tokens), ["customer"])


# ---------------------------------------------------------------------------
# The rest of the conversation
# ---------------------------------------------------------------------------

def answer(pending: Dict[str, Any], heard: Heard, facts: InventoryFacts) -> Optional[Change]:
    """The change with its open question answered.

    None when the reply is about something else. A reply that was meant as an
    answer but could not be made out comes back with ``tries`` raised.
    """
    change = Change.from_dict(pending.get("change") or {})
    change.unknown = ""
    bits = scan(heard, facts)
    if bits.asking or _NOT_STOCK.search(" ".join(bits.tokens)):
        return None
    asked, item = change.missing, change.open_item
    if bits.op and bits.names and bits.numbers and bits.no_at < 0:
        return read(heard, facts)                         # they started over, complete
    if bits.op:
        change.op = bits.op
    if bits.location:
        change.location = bits.location

    if asked == "which" and item is not None:
        chosen = _choose(bits, heard, item.products, facts)
        if chosen:
            item.products = chosen
            if bits.numbers and item.quantity is None:
                item.quantity = bits.numbers[-1][1]
            change.tries = 0
            return change
    if bits.names:
        fresh = _pair(bits)
        if item is not None and len(fresh) == 1:
            item.products = fresh[0].products
            item.quantity = fresh[0].quantity if fresh[0].quantity is not None else item.quantity
        else:
            change.items = fresh
        change.tries, change.said = 0, " ".join(bits.tokens)
        return change
    if bits.numbers and asked in {"quantity", "product"}:
        target = item or (change.items[0] if change.items else None)
        if target is None:
            change.items = [Item([], bits.numbers[-1][1])]
        else:
            # "Nahi, tees", while the open question is which item: the latest
            # number said is the one meant.
            target.quantity = bits.numbers[-1][1]
        change.tries, change.said = 0, " ".join(bits.tokens)
        return change
    if asked == "op" and bits.op:
        change.tries = 0
        return change
    if len(bits.tokens) <= 5:
        change.unknown = " ".join(bits.leftover)
        change.tries += 1
        return change
    return None


def _choose(bits: Bits, heard: Heard, options: List[str], facts: InventoryFacts) -> List[str]:
    """Which of [options] a reply picks: by place in the list, or by name."""
    said = set(bits.tokens)
    for at, names in enumerate(_ORDINALS):
        if said & names and at < len(options) and len(bits.tokens) <= 4:
            return [options[at]]
    if said & _LAST and options:
        return [options[-1]]
    offered = [p for p in (facts.by_id(pid) for pid in options) if p is not None]
    barcode = heard.said.strip().lower()
    exact = [p.id for p in offered if barcode in {str(p.barcode).lower(), p.name.lower()}]
    if exact:
        return exact[:1]
    # Only the words that tell the options apart: "butter wala", "the milk one".
    ear = hearing.ear_for(facts)
    scores = []
    for p in offered:
        own = ear.name_words.get(p.id, [])
        score = 0.0
        for t in bits.tokens:
            hits = dict(ear.near(t))
            fits = max([hits.get(w, 0.0) for w in own] + [hearing.alike(t, w) if not ear.known(t) else 0.0 for w in own], default=0.0)
            shared = sum(1 for q in offered if any(w in hits for w in ear.name_words.get(q.id, [])))
            if fits >= 0.74 and shared < len(offered):
                score += fits
        scores.append((score, p.id))
    top = max(scores, default=(0.0, ""))
    if top[0] <= 0:
        return []
    return [pid for score, pid in scores if top[0] - score < 0.05]


def from_card(pending: Dict[str, Any]) -> Optional[Change]:
    """The change a card on screen stands for, ready to be amended."""
    tool, args = pending.get("tool"), pending.get("args") or {}
    if tool == "update_stock":
        delta = int(args.get("qty_change") or 0)
        return Change(
            op=IN if delta >= 0 else OUT, items=[Item([str(pending.get("product_id") or "")], abs(delta))],
            location=str(args.get("location") or ""),
        )
    if tool == "create_purchase_order":
        return Change(op=ORDER, items=[Item([str(pending.get("product_id") or "")], int(args.get("reorder_qty") or 0))])
    if tool == "__bulk__" and pending.get("mode") == "each":
        rows = pending.get("targets") or []
        first = int(rows[0].get("change") or 0) if rows else 0
        op = ORDER if pending.get("inner_tool") == "create_purchase_order" else IN if first >= 0 else OUT
        return Change(op=op, items=[Item([str(r.get("id"))], abs(int(r.get("change") or 0))) for r in rows])
    return None


def amend(pending: Dict[str, Any], heard: Heard, facts: InventoryFacts) -> Optional[Change]:
    """A correction to the card on screen: "nahi, tees", "maggi nahi parle g".

    None when it is not one. The result is always shown again before a yes.
    """
    change = from_card(pending)
    if change is None:
        return None
    bits = scan(heard, facts)
    line = " ".join(bits.tokens)
    if bits.asking or _NOT_STOCK.search(line):
        return None
    if bits.op and bits.names and bits.no_at < 0:
        fresh = read(heard, facts)
        if fresh is not None and fresh.missing == "quantity" and len(change.items) == 1:
            fresh.items[0].quantity = change.items[0].quantity if _same(fresh, change) else None
        return fresh
    if _ALSO.match(line) and bits.names and bits.numbers:
        change.items = [*change.items, *_pair(bits)][:MAX_ITEMS]
        return change

    # What follows "nahi" is what was meant; without one, the last thing said.
    names = [n for n in bits.names if n.start > bits.no_at] or ([] if bits.no_at >= 0 else bits.names)
    numbers = [v for at, v in bits.numbers if at > bits.no_at] or [v for _, v in bits.numbers][-1:]
    after = " ".join(bits.tokens[bits.no_at + 1 :]) if bits.no_at >= 0 else line
    op = _op_in(after) if bits.no_at >= 0 else ""
    changed = False
    target = change.items[0]
    if len(change.items) > 1 and bits.names:
        ids = {p.id for n in bits.names for p in n.products}
        target = next((i for i in change.items if i.products[0] in ids), None)
        if target is None:
            return None
    # "Parle wala": which one it is, said about the card. The same one again
    # brings the card back rather than changing the subject.
    pointing = bool(names) and len(bits.tokens) <= 4 and bool(set(bits.tokens) & _THE_ONE) and len(change.items) == 1
    if pointing:
        changed = True
    if names and (bits.no_at >= 0 or pointing):
        ids = [p.id for p in names[-1].products]
        if ids != target.products:
            target.products, change.location, changed = ids, "", True
    if numbers and (len(change.items) == 1 or bits.names):
        target.quantity, changed = numbers[-1], True
    if op and op != change.op:
        change.op, changed = op, True
    if bits.location and bits.location != change.location:
        change.location, changed = bits.location, True
    change.said = line
    return change if changed else None


def _same(a: Change, b: Change) -> bool:
    return [i.products for i in a.items] == [i.products for i in b.items]
