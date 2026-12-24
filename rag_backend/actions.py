"""Things Nova can do for you, beyond answering.

One request, one card. Each action here reads a sentence, asks for whatever is
missing, refuses what cannot work, and otherwise describes exactly what will
happen. It never does it: the *app* carries the action out when the person taps
Confirm, through the same code its own screens use.

That split is the point. Recording a payment has to refuse credit notes, refuse
overpayment and keep a part-paid late invoice overdue. The app already does all
of that. A second copy here would be the one that got it wrong.

To add an action: a class with ``match`` (is this it, and what was said?) and
``settle`` (ask, refuse or propose), listed in ``ACTIONS``. Then its counterpart
in ``lib/screens/ai/actions/nova_actions.dart``. ``actions.json`` ties the two
together, and a test on each side fails if they drift apart.
"""

from __future__ import annotations

import re
from dataclasses import dataclass, field
from typing import Any, Dict, List, Optional, Sequence, Tuple, Union

import planner
import units
from facts import InventoryFacts, InvoiceFact, ProductFact
from knowledge_graph import KnowledgeGraph, Mention, graph_for, words
from money import money

# The pending-store marker for a question that is waiting for its answer.
QUESTION = "__action__"

MAX_TARGETS = 100
MAX_OPTIONS = 6

Slots = Dict[str, Any]


# ---------------------------------------------------------------------------
# What an action comes back with
# ---------------------------------------------------------------------------

@dataclass
class Ask:
    """One thing is missing, or what was given cannot be right."""

    slot: str
    text: str
    # {name, note}: tapping one answers the question.
    options: List[Dict[str, Any]] = field(default_factory=list)


@dataclass
class Refuse:
    """It cannot be done, and this is why."""

    text: str


@dataclass
class Propose:
    """The card: what will happen, in full."""

    title: str
    args: Dict[str, Any]
    fields: List[Tuple[str, str]] = field(default_factory=list)
    # Many of the same change: {name, before, after}.
    targets: List[Dict[str, str]] = field(default_factory=list)
    warning: str = ""
    # The button, where the action's usual wording does not fit.
    confirm: str = ""


Outcome = Union[Ask, Refuse, Propose]


# ---------------------------------------------------------------------------
# Hearing a sentence
# ---------------------------------------------------------------------------

_POLITE = re.compile(
    r"^(?:(?:hey|ok|okay|nova|please|pls|kindly|can you|could you|will you|i want to|i need to|let s|lets|and|also|now)\s+)+"
)
_ASKING = re.compile(
    r"^(?:how|what|whats|which|who|whom|whose|why|when|where|is|are|do|does|did|has|have|should|show|list|tell|"
    r"compare|explain|find|if|agar|kitn\w*|kaun\w*|kya|kab|kaha\w*|kis\w*|kyu\w*)\b"
)
_PHONE = re.compile(r"(?<!\d)(?:\+?91[\s-]?|0)?([6-9]\d{4}[\s-]?\d{5})(?!\d)")
_NUMBER = re.compile(r"^(\d+(?:\.\d+)?)(k|l)?$")
_SCALE = {"k": 1e3, "thousand": 1e3, "hazar": 1e3, "hazaar": 1e3, "l": 1e5, "lakh": 1e5, "lakhs": 1e5, "lac": 1e5}
_COUNTED = {
    "unit", "units", "pc", "pcs", "piece", "pieces", "nos", "kg", "kgs", "box", "boxes", "pack",
    "packs", "packet", "packets", "bottle", "bottles", "strip", "strips", "bag", "bags", "carton",
    "cartons", "dozen", "litre", "litres", "liter", "liters", "tin", "tins", "jar", "jars",
}
_METHODS = (
    ("upi", r"upi|g ?pay|google pay|phone ?pe|paytm|bhim"),
    ("card", r"card|swipe"),
    ("bank", r"bank(?: transfer)?|neft|rtgs|imps|transfer(?:red)?"),
    ("cheque", r"cheque|check no|chq"),
    ("cash", r"cash|nakad"),
)
_METHOD_LABEL = {"cash": "Cash", "upi": "UPI", "card": "Card", "bank": "Bank transfer", "cheque": "Cheque"}


class Heard:
    """A request, with this shop's names and figures picked out of it."""

    def __init__(self, text: str, graph: KnowledgeGraph, prefer: Sequence[str] = ()):
        self.raw = (text or "").strip()
        self.graph = graph
        found = _PHONE.search(self.raw)
        self.phone = re.sub(r"\D", "", found.group(1)) if found else ""
        spoken = _PHONE.sub(" ", self.raw) if found else self.raw
        self.reader = planner._Reader(spoken)
        self.text = _POLITE.sub("", self.reader.text)
        self.asking = bool(_ASKING.match(self.text))
        self.mentions = planner._link(self.reader, graph, list(prefer), planner.Query(text=""))

    def has(self, pattern: str) -> bool:
        return bool(re.search(rf"(?<!\S)(?:{pattern})(?!\S)", self.text))

    def names(self, kind: str) -> List[str]:
        return list(dict.fromkeys(m.name for m in self.mentions if m.kind == kind))

    @property
    def products(self) -> List[ProductFact]:
        """Products named exactly; a name shared by several is left out."""
        out: Dict[str, ProductFact] = {}
        for m in self.mentions:
            if m.kind == "product" and len(m.products) == 1:
                out[m.products[0].id] = m.products[0]
        return list(out.values())

    @property
    def families(self) -> List[Mention]:
        return [m for m in self.mentions if m.kind == "product" and len(m.products) > 1]

    def numbers(self) -> List[Tuple[int, float]]:
        """(position, value) of every figure that is not part of a name."""
        out = []
        tokens = self.reader.tokens
        for i, token in enumerate(tokens):
            hit = _NUMBER.match(token)
            if not hit or self.reader.used[i]:
                continue
            value = float(hit[1])
            after = tokens[i + 1] if i + 1 < len(tokens) else ""
            out.append((i, value * _SCALE.get(hit[2] or after, 1)))
        return out

    def _after(self, i: int) -> str:
        tokens = self.reader.tokens
        return tokens[i + 1] if i + 1 < len(tokens) else ""

    def amount(self) -> Optional[float]:
        """The money in the sentence: never a count, a percent or a pack size."""
        money_ = [
            (i, v) for i, v in self.numbers()
            if self._after(i) not in _COUNTED and self._after(i) != "percent"
        ]
        if not money_:
            return None
        marked = [v for i, v in money_ if (i and self.reader.tokens[i - 1] == "rupees") or self._after(i).startswith("rupee")]
        return marked[0] if marked else money_[-1][1]

    def percent(self) -> Optional[float]:
        return next((v for i, v in self.numbers() if self._after(i) == "percent"), None)

    def quantity(self, product: Optional[ProductFact] = None) -> Optional[int]:
        """A count, in the product's own unit when it was said in packs."""
        counted = [(i, v) for i, v in self.numbers() if self._after(i) != "percent"]
        if not counted:
            return None
        i, value = next(((i, v) for i, v in counted if self._after(i) in _COUNTED), counted[0])
        if product is not None and product.has_pack and units.names_unit(self._after(i), product.pack_unit):
            value *= product.units_per_pack
        elif self._after(i) == "dozen":
            value *= 12
        return int(value) if value == int(value) and value > 0 else None

    def method(self) -> str:
        return next((name for name, pattern in _METHODS if self.has(pattern)), "")


# ---------------------------------------------------------------------------
# Shared pieces
# ---------------------------------------------------------------------------

def _dues(graph: KnowledgeGraph, customer: str) -> List[InvoiceFact]:
    """What a customer still owes on, oldest first."""
    rows = [i for i in graph.invoices.get(customer, []) if i.is_open_receivable]
    return sorted(rows, key=lambda i: (i.due_date.timestamp() if i.due_date else float("inf"), i.invoice_number))


def _owing(graph: KnowledgeGraph) -> List[Dict[str, Any]]:
    """Customers who owe something, most first, as options to tap."""
    owed = [(name, sum(i.outstanding for i in _dues(graph, name))) for name in graph.invoices]
    owed = sorted((o for o in owed if o[1] > 0.01), key=lambda o: -o[1])
    return [{"name": name, "note": money(total)} for name, total in owed[:MAX_OPTIONS]]


def _customer_id(graph: KnowledgeGraph, name: str) -> str:
    for c in graph.facts.customers or []:
        if (c.get("name") or "").strip() == name:
            return c.get("id") or ""
    return next((i.customer_id for i in graph.invoices.get(name, []) if i.customer_id), "")


def _products(graph: KnowledgeGraph, slots: Slots) -> List[ProductFact]:
    found = [graph.facts.by_id(pid) for pid in slots.get("products") or []]
    return [p for p in found if p is not None]


def _product_options(mentions: Sequence[Mention]) -> List[Dict[str, Any]]:
    return [
        {"name": p.name, "barcode": p.barcode, "stock": p.quantity}
        for m in mentions for p in m.products
    ][:MAX_OPTIONS]


def _ask_product(h_options: List[Dict[str, Any]], text: str) -> Ask:
    return Ask("products", text, h_options)


def _spoken_name(raw: str, after: str) -> str:
    """The free-text name following a keyword, tidied: "add customer ravi k" -> "Ravi K"."""
    text = _PHONE.sub(" ", raw)
    hit = re.search(rf"\b(?:{after})\b(?:\s+(?:called|named|name|is|naam))*[\s:]*(.*)$", text, re.IGNORECASE)
    name = hit.group(1) if hit else ""
    name = re.split(r"\b(?:phone|mobile|number|no|contact|with|having|whose|ka number)\b", name, flags=re.IGNORECASE)[0]
    name = re.sub(r"[^\w&.\-'/() ]+", " ", name)
    name = " ".join(name.split()).strip(" .-'")
    return name.title() if name.islower() else name


# ---------------------------------------------------------------------------
# The actions
# ---------------------------------------------------------------------------

class Action:
    name = ""
    # Completes "You don't have permission to …".
    does = ""
    permission = ""
    # The app feature it belongs to, so a plan or a switched-off module applies.
    feature = ""
    confirm = "Confirm"
    example = ""
    # Kinds of name the wording points at, tried first when linking.
    prefer: Tuple[str, ...] = ()

    def match(self, h: Heard) -> Optional[Slots]:
        raise NotImplementedError

    def settle(self, slots: Slots, graph: KnowledgeGraph) -> Outcome:
        raise NotImplementedError

    def fill(self, slot: str, h: Heard) -> Any:
        """The value a reply gives for [slot], or None if it does not give one."""
        if slot == "customer":
            return next(iter(h.names("customer")), None)
        if slot == "products":
            return [p.id for p in h.products] or None
        if slot in {"amount", "limit"}:
            return h.amount()
        if slot == "quantity":
            return h.quantity()
        if slot in {"category", "supplier", "location"}:
            return next(iter(h.names(slot)), None)
        if slot == "phone":
            return h.phone or None
        if slot in {"name", "label"}:
            short = 0 < len(words(h.raw)) <= 6 and not h.asking and not h.raw.endswith("?")
            return (h.raw.title() if h.raw.islower() else h.raw) if short else None
        return None


class RecordPayment(Action):
    name = "record_payment"
    does = "record payments"
    permission = "canRecordPayments"
    feature = "paymentsLedger"
    confirm = "Record payment"
    example = "Sharma paid 5000 by UPI"
    prefer = ("customer",)

    def match(self, h: Heard) -> Optional[Slots]:
        customer = next(iter(h.names("customer")), None)
        told = h.has(r"received|recieved|got|collected|paid|payment|cleared|settled|jama|mila|mile|diya|diye|de diy[ae]|bheja")
        started = h.has(r"(?:record|add|enter|note|save) (?:a |the )?payment|payment (?:received|aaya|mila)")
        if h.products or h.families or not (started or (customer and told)):
            return None
        if h.has(r"(?:i|we)(?: have| ve)? paid|paid to|remind\w*|reminder|limit|bill|yaad dila\w*"):
            return None
        invoice = next(
            (i for rows in h.graph.invoices.values() for i in rows
             if i.invoice_number and re.search(rf"\b{re.escape(i.invoice_number)}\b", h.raw, re.I)),
            None,
        )
        amount = h.amount()
        if invoice is not None:
            # The 1 in INV-1 is not a rupee.
            rest = re.sub(re.escape(invoice.invoice_number), " ", h.raw, flags=re.I)
            customer, amount = customer or invoice.customer_name, Heard(rest, h.graph, self.prefer).amount()
        return {
            "customer": customer,
            "amount": amount,
            "full": h.has(r"full|fully|all|everything|pura|poora|cleared|settled|sab|saara"),
            "method": h.method(),
            "invoice": invoice.invoice_number if invoice is not None else None,
        }

    def settle(self, slots: Slots, graph: KnowledgeGraph) -> Outcome:
        name = slots.get("customer")
        if not name:
            owing = _owing(graph)
            if not owing:
                return Refuse("Nobody owes you anything right now, so there is no invoice to put a payment against.")
            return Ask("customer", "Who paid?", owing)
        dues = _dues(graph, name)
        if slots.get("invoice"):
            dues = [i for i in dues if i.invoice_number == slots["invoice"]] or dues
        owed = round(sum(i.outstanding for i in dues), 2)
        if owed <= 0:
            return Refuse(f"**{name}** owes nothing right now, so there is no invoice to put this against.")
        everything = [{"name": money(owed), "note": "all of it"}]
        amount = slots.get("amount") or (owed if slots.get("full") else None)
        if not amount:
            return Ask("amount", f"How much did **{name}** pay? They owe **{money(owed)}**.", everything)
        amount = round(float(amount), 2)
        if amount > owed + 0.01:
            return Ask(
                "amount",
                f"**{name}** owes **{money(owed)}**, so I can't record **{money(amount)}**. How much was it?",
                everything,
            )
        left = amount
        split = []
        for inv in dues:
            part = round(min(left, inv.outstanding), 2)
            if part <= 0:
                break
            split.append({"invoice_id": inv.id, "invoice_number": inv.invoice_number or inv.id, "amount": part})
            left = round(left - part, 2)
        method = slots.get("method") or "cash"
        after = round(owed - amount, 2)
        goes = ", ".join(
            s["invoice_number"] + (f" ({money(s['amount'])})" if len(split) > 1 else "") for s in split
        )
        return Propose(
            title=f"Record {money(amount)} from {name}",
            args={"customer": name, "amount": amount, "method": method, "allocations": split, "owed_after": after},
            fields=[
                ("Paid by", _METHOD_LABEL[method]),
                ("Goes to", goes),
                ("Still owed after", money(after) if after > 0 else "Nothing"),
            ],
        )


_EXPENSE_HEADS: Tuple[Tuple[str, str, str], ...] = (
    ("rent", "Rent & premises", r"rent|kiraya|lease"),
    ("salaries", "Salaries & wages", r"salar(?:y|ies)|wages?|staff pay\w*|pagaa?r|tankhwa\w*"),
    ("utilities", "Light, water, phone", r"electric(?:ity)?|bijli|water bill|internet|wifi|broadband|phone bill|power|recharge"),
    ("freightOut", "Sending goods", r"freight|transport(?:ation)?|delivery charges?|courier|bhada|tempo|cartage"),
    ("marketing", "Marketing", r"ads?|advert\w*|marketing|banners?|pamphlets?|promotion"),
    ("repairs", "Repairs & maintenance", r"repairs?|repairing|maintenance|servicing|mistri|plumber|electrician"),
    ("professionalFees", "Accountant and other fees", r"accountant|ca fees?|lawyer|legal|consultant|audit fees?"),
    ("travel", "Travel", r"travel|petrol|diesel|fuel|taxi|cab|auto fare|bus|train|parking|toll"),
    ("insurance", "Insurance", r"insurance|premium"),
    ("bankCharges", "Bank charges", r"bank charges?|bank fees?"),
    ("taxes", "Taxes & duties", r"tax(?:es)?|gst payment|licen[cs]e fees?"),
)


class AddExpense(Action):
    name = "add_expense"
    does = "add expenses"
    permission = "canManageExpenses"
    feature = "expenses"
    confirm = "Add expense"
    example = "add expense 500 for tea"

    def match(self, h: Heard) -> Optional[Slots]:
        named = h.has(r"expenses?|kharch\w*|spent|spend")
        # "Expense 500 for tea" is tea somebody drank, not the tea on the shelf.
        if h.names("customer") or (h.products or h.families) and not named:
            return None
        head = next((key for key, _, pattern in _EXPENSE_HEADS if h.has(pattern)), None)
        paid = h.has(r"paid|pay|bill|gave|diya|diye") and head is not None and h.amount() is not None
        if not (named or paid) or h.has(r"report|summary|total"):
            return None
        return {
            "amount": h.amount(),
            "head": head,
            "label": self._label(h, head),
            "method": h.method(),
            "unpaid": h.has(r"unpaid|not paid|due|to pay later|baa?ki"),
        }

    @staticmethod
    def _label(h: Heard, head: Optional[str]) -> str:
        hit = re.search(r"\b(?:for|on|towards|of)\s+(?!rs|₹|\d)(.+)$", h.raw, re.IGNORECASE) or re.search(
            r"^(?:aaj |kal )?([^\W\d]+(?: [^\W\d]+)?) (?:pe|par|ke liye|mein|me|ka|ki|ke) (?=.*\d)", h.raw, re.IGNORECASE
        )
        said = hit.group(1) if hit else ""
        said = re.split(r"\b(?:by|via|in cash|using|through|yesterday|today)\b", said, flags=re.IGNORECASE)[0]
        said = " ".join(w for w in re.sub(r"[^\w&' ]+", " ", said).split() if not w.isdigit())
        if said:
            return said[:1].upper() + said[1:]
        spoken = next((p for key, _, p in _EXPENSE_HEADS if key == head), None)
        hit = re.search(rf"(?<!\S)(?:{spoken})(?!\S)", h.text) if spoken else None
        return hit.group(0).capitalize() if hit else ""

    def settle(self, slots: Slots, graph: KnowledgeGraph) -> Outcome:
        amount = slots.get("amount")
        if not amount or amount <= 0:
            about = f" was the {slots['label'].lower()} expense" if slots.get("label") else " was it"
            return Ask("amount", f"How much{about}?")
        if not slots.get("label"):
            return Ask("label", f"What was the **{money(amount)}** for?", [
                {"name": n} for n in ("Rent", "Electricity", "Salary", "Transport", "Tea and snacks")
            ])
        head = slots.get("head") or next(
            (key for key, _, p in _EXPENSE_HEADS if re.search(rf"\b(?:{p})\b", slots["label"].lower())), "other"
        )
        title = next((t for key, t, _ in _EXPENSE_HEADS if key == head), "Other")
        fields = [("For", slots["label"]), ("Head", title)]
        if slots.get("unpaid"):
            fields.append(("Status", "Not paid yet"))
        elif slots.get("method"):
            fields.append(("Paid by", _METHOD_LABEL[slots["method"]]))
        return Propose(
            title=f"Add expense {money(amount)}",
            args={"amount": round(float(amount), 2), "category": head, "label": slots["label"],
                  "method": slots.get("method") or "", "paid": not slots.get("unpaid")},
            fields=fields,
        )


class _AddParty(Action):
    noun = ""
    words_ = ""

    def match(self, h: Heard) -> Optional[Slots]:
        if not h.has(rf"(?:add|create|new|save|register|naya)(?: \w+){{0,4}} (?:{self.words_})|new (?:{self.words_})"):
            return None
        if h.products or h.families or h.has(r"limit|credit|bill|invoice|payment"):
            return None
        before = re.search(rf"\b(?:add|save|register)\s+(.+?)\s+as\s+(?:a\s+)?(?:new\s+)?(?:{self.words_})\b", h.raw, re.I)
        name = before.group(1).title() if before else _spoken_name(h.raw, self.words_)
        return {"name": name or None, "phone": h.phone or None}

    def existing(self, name: str, graph: KnowledgeGraph) -> bool:
        raise NotImplementedError

    def settle(self, slots: Slots, graph: KnowledgeGraph) -> Outcome:
        name = (slots.get("name") or "").strip()
        if not name:
            return Ask("name", f"What is the {self.noun}'s name?")
        if self.existing(name, graph):
            return Refuse(f"You already have a {self.noun} called **{name}**.")
        if not slots.get("phone"):
            return Ask("phone", f"What is **{name}**'s phone number?")
        return Propose(
            title=f"Add {self.noun} {name}",
            args={"name": name, "phone": slots["phone"]},
            fields=[("Name", name), ("Phone", slots["phone"])],
        )


class AddCustomer(_AddParty):
    name = "add_customer"
    does = "add customers"
    permission = "canAddCustomers"
    feature = "customers"
    confirm = "Add customer"
    example = "add customer Ravi 98765 43210"
    noun = "customer"
    words_ = "customers?|party|client|grahak"

    def existing(self, name: str, graph: KnowledgeGraph) -> bool:
        return name.lower() in {n.lower() for n in graph.invoices}


class AddSupplier(_AddParty):
    name = "add_supplier"
    does = "add suppliers"
    permission = "canAddVendors"
    confirm = "Add supplier"
    example = "add supplier Metro Wholesale 98200 11111"
    noun = "supplier"
    words_ = "suppliers?|vendors?|distributor"

    def existing(self, name: str, graph: KnowledgeGraph) -> bool:
        return name.lower() in {n.lower() for n in graph.suppliers}


class AddCategory(Action):
    name = "add_category"
    does = "add categories"
    permission = "canManageCategories"
    feature = "categories"
    confirm = "Add category"
    example = "add a category called Frozen"

    def match(self, h: Heard) -> Optional[Slots]:
        if not h.has(r"(?:add|create|new|make)(?: \w+){0,3} category") or h.products or h.families:
            return None
        name = _spoken_name(h.raw, "category")
        if not name:
            hit = re.search(r"\b(?:add|create|new|make)\s+(?:a\s+|the\s+|new\s+)*(.+?)\s+category\b", h.raw, re.I)
            name = hit.group(1).title() if hit and hit.group(1).lower() not in {"a", "new"} else ""
        return {"name": name or None}

    def settle(self, slots: Slots, graph: KnowledgeGraph) -> Outcome:
        name = (slots.get("name") or "").strip()
        if not name:
            return Ask("name", "What should the category be called?")
        if name.lower() in {c.lower() for c in graph.categories}:
            return Refuse(f"You already have a category called **{name}**.")
        return Propose(title=f"Add category {name}", args={"name": name}, fields=[("Name", name)])


class ChangePrice(Action):
    name = "change_price"
    does = "change prices"
    permission = "canEditProducts"
    confirm = "Change price"
    example = "increase Dairy prices by 5%"

    _UP = r"increase|raise|hike|badha\w*|up"
    _DOWN = r"decrease|reduce|lower|drop|cut|ghata\w*|down"

    def match(self, h: Heard) -> Optional[Slots]:
        if not h.has(r"prices?|rates?|mrp|daam|kimat|cost(?: price)?"):
            return None
        if not h.has(rf"set|change|update|make|{self._UP}|{self._DOWN}|kar ?do|karo|kar dena"):
            return None
        if h.has(r"credit|limit|expense"):
            return None
        scopes = {k: h.names(k) for k in ("category", "supplier") if h.names(k)}
        return {
            "products": [p.id for p in h.products],
            "scopes": scopes,
            "unsure": _product_options(h.families) if not h.products and not scopes else [],
            "field": "cost" if h.has(r"cost(?: price)?|purchase (?:price|rate)|buying (?:price|rate)") else "price",
            "percent": h.percent(),
            "amount": None if h.percent() is not None else h.amount(),
            "way": "up" if h.has(self._UP) else "down" if h.has(self._DOWN) else "to",
            "by": h.has("by|se"),
        }

    def fill(self, slot: str, h: Heard) -> Any:
        if slot != "amount":
            return super().fill(slot, h)
        percent = h.percent()
        return {"percent": percent} if percent is not None else h.amount()

    def settle(self, slots: Slots, graph: KnowledgeGraph) -> Outcome:
        if isinstance(slots.get("amount"), dict):
            slots = {**slots, "percent": slots["amount"]["percent"], "amount": None}
        rows = _products(graph, slots)
        scopes = slots.get("scopes") or {}
        if not rows and scopes:
            rows = [
                p for p in graph.facts.products
                if all(any(p in graph.groups(k).get(n, ()) for n in names) for k, names in scopes.items())
            ]
        if not rows:
            options = slots.get("unsure") or []
            return _ask_product(options, "Which product's price should I change?")
        if len(rows) > MAX_TARGETS:
            return Refuse(f"That is {len(rows)} products. I change up to {MAX_TARGETS} prices at a time, so pick a smaller group.")

        cost = slots["field"] == "cost"
        label = "Cost price" if cost else "Selling price"
        now = [(p, p.cost_price if cost else p.selling_price) for p in rows]
        way, percent, amount = slots["way"], slots.get("percent"), slots.get("amount")
        one = rows[0]
        if percent is None and amount is None:
            if len(rows) == 1:
                verb = {"up": "go up by", "down": "come down by"}.get(way, "be")
                return Ask("amount", f"**{one.name}** is at **{money(now[0][1])}**. What should it {verb}?")
            return Ask("amount", f"By how much should I change those {len(rows)} prices? An amount or a percent.")
        if percent is not None and way == "to":
            return Ask("amount", "Should that be the new price? Tell me the amount, or say *increase by* or *reduce by* a percent.")

        changes = []
        for p, before in now:
            if percent is not None:
                after = before * (1 + percent / 100 if way == "up" else 1 - percent / 100)
            elif way != "to" and (slots.get("by") or len(rows) > 1):
                after = before + amount if way == "up" else before - amount
            else:
                after = amount
            after = round(after, 2)
            if before > 0 or way == "to":
                changes.append((p, before, after))
        skipped = len(rows) - len(changes)
        changes = [c for c in changes if c[1] != c[2]]
        if not changes:
            return Refuse(f"**{one.name}** is already at **{money(now[0][1])}**." if len(rows) == 1 else "None of those prices would change.")
        if any(after <= 0 for _, _, after in changes):
            return Ask("amount", "That would take a price to zero or below. What should it be?")

        warnings = []
        other = [(p, p.selling_price if cost else p.cost_price, after) for p, _, after in changes]
        losing = [p for p, o, after in other if o > 0 and (after >= o if cost else after <= o)]
        if losing:
            warnings.append(
                f"{losing[0].name} would then sell at or below its cost."
                if len(losing) == 1 else f"{len(losing)} of these would then sell at or below cost."
            )
        if skipped:
            warnings.append(f"{skipped} with no {label.lower()} set will be left alone.")
        args = {
            "field": "costPrice" if cost else "sellingPrice",
            "changes": [{"product_id": p.id, "name": p.name, "from": b, "to": a} for p, b, a in changes],
        }
        if len(changes) == 1:
            p, before, after = changes[0]
            fields = [(label, f"{money(before)} → {money(after)}")]
            sell, buy = (p.selling_price, after) if cost else (after, p.cost_price)
            if sell > 0 and buy > 0:
                fields.append(("Margin after", f"{(sell - buy) / sell * 100:.1f}%"))
            return Propose(f"Change {'cost' if cost else 'price'} of {p.name}", args, fields, warning=" ".join(warnings))
        return Propose(
            f"Change {len(changes)} {'cost' if cost else 'selling'} prices",
            args,
            [("Change", f"{'+' if way == 'up' else '-' if way == 'down' else 'to '}"
                        + (f"{percent:g}%" if percent is not None else money(amount)))],
            targets=[{"name": p.name, "before": money(b), "after": money(a)} for p, b, a in changes],
            warning=" ".join(warnings),
            confirm=f"Change {len(changes)} prices",
        )


class SetCredit(Action):
    name = "set_credit"
    does = "manage customer credit"
    permission = "canManageCreditLimits"
    feature = "creditControl"
    confirm = "Save"
    example = "set credit limit of Sharma to 20000"
    prefer = ("customer",)

    def match(self, h: Heard) -> Optional[Slots]:
        customer = next(iter(h.names("customer")), None)
        if h.has(r"(?:stop|block|hold|freeze|band|pause)(?: \w+){0,4} (?:credit|udha+r)|(?:credit|udha+r) band"):
            return {"customer": customer, "hold": True}
        if h.has(r"(?:allow|resume|release|unblock|restart|start)(?: \w+){0,4} (?:credit|udha+r)"):
            return {"customer": customer, "hold": False}
        if h.has(r"(?:credit|udha+r) limit|limit") and (customer or h.has(r"credit|udha+r")):
            return {"customer": customer, "limit": h.amount()}
        return None

    def settle(self, slots: Slots, graph: KnowledgeGraph) -> Outcome:
        name = slots.get("customer")
        if not name:
            return Ask("customer", "Which customer?", _owing(graph))
        customer_id = _customer_id(graph, name)
        if not customer_id:
            return Refuse(f"**{name}** is on your invoices but not saved as a customer, so there is nowhere to keep this. Add them first.")
        owed = round(sum(i.outstanding for i in _dues(graph, name)), 2)
        args: Dict[str, Any] = {"customer": name, "customer_id": customer_id}
        if "hold" in slots:
            stop = slots["hold"]
            return Propose(
                f"{'Stop' if stop else 'Allow'} credit for {name}",
                {**args, "credit_hold": stop},
                [("Credit sales", "Stopped" if stop else "Allowed"), ("Owes now", money(owed))],
            )
        limit = slots.get("limit")
        if limit is None:
            return Ask("limit", f"What should **{name}**'s credit limit be? They owe **{money(owed)}** now.")
        warning = "They already owe more than this, so new credit sales will be blocked." if 0 < limit < owed else ""
        return Propose(
            f"Set credit limit for {name}",
            {**args, "credit_limit": round(float(limit), 2)},
            [("Limit", money(limit) if limit else "No limit"), ("Owes now", money(owed))],
            warning=warning,
        )


class SetSupplier(Action):
    name = "set_supplier"
    does = "edit products"
    permission = "canEditProducts"
    confirm = "Set supplier"
    example = "set supplier of Tata Salt to Metro"
    prefer = ("supplier",)

    def match(self, h: Heard) -> Optional[Slots]:
        if not h.has(r"suppliers?|vendors?") or not h.has(r"set|change|make|update|use|assign|add") or not h.products:
            return None
        supplier = next(iter(h.names("supplier")), None)
        said = None if supplier else re.search(r"\bto\s+(.+?)[.!?]*$", h.raw, re.I)
        return {
            "products": [p.id for p in h.products],
            "supplier": supplier,
            "unknown": said[1].strip() if said else None,
        }

    def settle(self, slots: Slots, graph: KnowledgeGraph) -> Outcome:
        rows = _products(graph, slots)
        if not rows:
            return _ask_product([], "Which product?")
        supplier = slots.get("supplier")
        if not supplier:
            ranked = sorted(graph.suppliers.items(), key=lambda item: -len(item[1]))
            names = [
                {"name": n, "note": f"{len(ps)} product{'' if len(ps) == 1 else 's'}" if ps else "No products yet"}
                for n, ps in ranked
            ]
            unknown = slots.get("unknown")
            lead = f"**{unknown}** isn't saved as a supplier. " if unknown else ""
            return Ask("supplier", f"{lead}Who supplies **{rows[0].name}**?", names[:MAX_OPTIONS])
        return Propose(
            f"Set supplier to {supplier}",
            {"supplier": supplier, "products": [{"product_id": p.id, "name": p.name} for p in rows]},
            [("Product" if len(rows) == 1 else "Products", ", ".join(p.name for p in rows)),
             ("Supplier now", graph.supplier_of(rows[0]) or "None")],
        )


class SetCategory(Action):
    name = "set_category"
    does = "edit products"
    permission = "canEditProducts"
    confirm = "Move"
    example = "move Parle-G to the Snacks category"

    def match(self, h: Heard) -> Optional[Slots]:
        if not h.products or not h.names("category") or h.names("location") or h.numbers():
            return None
        if not h.has(r"move|put|shift|set|change|assign|add"):
            return None
        return {"products": [p.id for p in h.products], "category": h.names("category")[-1]}

    def settle(self, slots: Slots, graph: KnowledgeGraph) -> Outcome:
        category = slots["category"]
        rows = [p for p in _products(graph, slots) if p.category != category]
        if not rows:
            return Refuse(f"That is already in **{category}**.")
        known = graph.facts.category_by_name(category) or {}
        return Propose(
            f"Move to {category}",
            {"category": category, "category_id": known.get("id", ""),
             "products": [{"product_id": p.id, "name": p.name} for p in rows]},
            [("Product" if len(rows) == 1 else "Products", ", ".join(p.name for p in rows)),
             ("Category now", rows[0].category or "None")],
        )


class ReportDamage(Action):
    name = "report_damage"
    does = "report damage"
    permission = "canDamage"
    feature = "damage"
    confirm = "Report damage"
    example = "2 Tata Salt damaged"

    _WORDS = r"damaged?|broken|breakage|spoil(?:t|ed)|wasted?|rotten|leak(?:ed|ing|age)|kharab|toot\w*|tut gay\w*|sad gay\w*|expired"

    def match(self, h: Heard) -> Optional[Slots]:
        if not h.has(self._WORDS) or not (h.products or h.families or h.has(r"report damage")):
            return None
        product = h.products[0] if h.products else None
        reason = next((w for w in ("expired", "leaked", "broken", "spoiled", "spoilt") if h.has(w)), "damaged")
        return {
            "products": [product.id] if product else [],
            "unsure": [] if product else _product_options(h.families),
            "quantity": h.quantity(product),
            "location": next(iter(h.names("location")), None),
            "reason": reason.title(),
        }

    def settle(self, slots: Slots, graph: KnowledgeGraph) -> Outcome:
        rows = _products(graph, slots)
        if not rows:
            return _ask_product(slots.get("unsure") or [], "Which product was damaged?")
        p = rows[0]
        if p.quantity <= 0:
            return Refuse(f"**{p.name}** shows none in stock, so there is nothing to write off.")
        n = slots.get("quantity")
        if not n:
            return Ask("quantity", f"How many **{p.name}** were damaged? You have {p.quantity}.")
        held = {k: v for k, v in p.location_quantities.items() if k and v > 0} or {p.location: p.quantity}
        place = slots.get("location") or (next(iter(held)) if len(held) == 1 else None)
        if place is None:
            return Ask("location", f"Where were the **{n}** damaged?",
                       [{"name": k, "stock": v} for k, v in held.items()])
        if n > held.get(place, 0):
            return Ask("quantity", f"{place} has only **{held.get(place, 0)}** of **{p.name}**. How many were damaged?")
        return Propose(
            f"Write off {n} {p.name}",
            {"product_id": p.id, "product": p.name, "quantity": n, "location": place, "reason": slots["reason"]},
            [("Location", place), ("Stock", f"{p.quantity} → {p.quantity - n}"), ("Reason", slots["reason"]),
             ("Loss at cost", money(n * p.cost_price) if p.cost_price else "Cost not set")],
        )


class RemindCustomer(Action):
    name = "remind_customer"
    does = "see what customers owe"
    permission = "canViewInvoices"
    feature = "invoices"
    confirm = "Open WhatsApp"
    example = "remind Sharma to pay"
    prefer = ("customer",)

    def match(self, h: Heard) -> Optional[Slots]:
        customer = next(iter(h.names("customer")), None)
        if h.has(r"remind\w*|nudge|yaad dila\w*|payment reminders?|follow ?up"):
            return {"customer": customer}
        about = h.has(r"message|whatsapp|text|msg") and h.has(r"payment|dues?|pay|money|udha+r|paisa|balance")
        return {"customer": customer} if customer and about else None

    def settle(self, slots: Slots, graph: KnowledgeGraph) -> Outcome:
        name = slots.get("customer")
        if not name:
            owing = _owing(graph)
            return Ask("customer", "Who should I remind?", owing) if owing else Refuse("Nobody owes you anything right now.")
        dues = _dues(graph, name)
        owed = round(sum(i.outstanding for i in dues), 2)
        if owed <= 0:
            return Refuse(f"**{name}** owes nothing right now, so there is nothing to remind them about.")
        late = [i for i in dues if i.is_overdue()]
        return Propose(
            f"Remind {name} on WhatsApp",
            {"customer": name, "customer_id": _customer_id(graph, name), "total_due": owed, "overdue_count": len(late)},
            [("Owes", money(owed)),
             ("Overdue", (f"{len(late)} of {len(dues)} invoices" if len(dues) > 1 else "Yes") if late else "Not yet"),
             ("You send it", "I write the message and open WhatsApp")],
        )


class StartBill(Action):
    name = "start_bill"
    does = "create bills"
    permission = "canCreateInvoices"
    feature = "invoices"
    confirm = "Open the bill"
    example = "bill Sharma for 2 milk and 3 salt"
    prefer = ("customer",)

    def match(self, h: Heard) -> Optional[Slots]:
        verb = h.has(r"(?:make|create|new|start|raise|generate|prepare)(?: \w+){0,3} (?:bill|invoice)|(?:bill|invoice) (?:bana\w*|kar\w*)")
        if not verb and not re.match(r"(?:bill|invoice)\b", h.text):
            return None
        customer = next(iter(h.names("customer")), None)
        if not verb and not (customer or h.products or h.families):
            return None
        items = []
        tokens, used = h.reader.tokens, h.reader.used
        figures = dict(h.numbers())
        for m in h.mentions:
            if m.kind != "product":
                continue
            product = m.products[0]
            back = m.start - 1
            while back >= 0 and not used[back] and (tokens[back] in _COUNTED or tokens[back] == "of"):
                back -= 1
            ahead = m.end + (1 if m.end < len(tokens) and tokens[m.end] == "x" else 0)
            n = figures.get(back) or figures.get(ahead) or 1
            if product.has_pack and any(units.names_unit(t, product.pack_unit) for t in tokens[back + 1 : m.start]):
                n *= product.units_per_pack
            items.append({"product_id": product.id if len(m.products) == 1 else "", "name": product.name,
                          "said": m.name, "quantity": int(n)})
        return {"customer": customer, "items": items}

    def settle(self, slots: Slots, graph: KnowledgeGraph) -> Outcome:
        items = [i for i in slots.get("items") or [] if i["product_id"]]
        unclear = [i["said"] for i in slots.get("items") or [] if not i["product_id"]]
        short = [i for i in items if (p := graph.facts.by_id(i["product_id"])) and p.available_qty < i["quantity"]]
        warnings = []
        if unclear:
            warnings.append(f"“{', '.join(unclear)}” matches more than one product, so add it on the bill.")
        if short:
            warnings.append("Not enough in stock: " + ", ".join(i["name"] for i in short) + ".")
        name = slots.get("customer")
        return Propose(
            f"New bill for {name}" if name else "New bill",
            {"customer": name or "", "customer_id": _customer_id(graph, name) if name else "",
             "items": [{k: i[k] for k in ("product_id", "name", "quantity")} for i in items]},
            [("Items", ", ".join(f"{i['quantity']} × {i['name']}" for i in items) or "Add them on the bill"),
             ("Next", "Opens the bill filled in, for you to check and save")],
            warning=" ".join(warnings),
        )


# Tried in this order: the more particular wording first. "Bill Sharma for 2
# milk" must not be read as an expense, nor "stop credit" as a payment.
ACTIONS: Tuple[Action, ...] = (
    RemindCustomer(), SetCredit(), AddCustomer(), SetSupplier(), AddSupplier(), SetCategory(), AddCategory(),
    ChangePrice(), ReportDamage(), StartBill(), RecordPayment(), AddExpense(),
)
BY_NAME: Dict[str, Action] = {a.name: a for a in ACTIONS}


# ---------------------------------------------------------------------------
# From a sentence to a card
# ---------------------------------------------------------------------------

@dataclass
class Draft:
    """An action being put together. Plain data, so it can wait for a reply."""

    action: Action
    slots: Slots
    asking: str = ""
    options: List[Dict[str, Any]] = field(default_factory=list)

    def to_pending(self) -> Dict[str, Any]:
        return {"tool": QUESTION, "name": self.action.name, "slots": self.slots, "asking": self.asking,
                "options": self.options}


def read(question: str, facts: InventoryFacts) -> Optional[Draft]:
    """The action a message asks for, or None when it asks for none."""
    graph = graph_for(facts)
    first = Heard(question, graph)
    if first.asking or not first.text:
        return None
    for action in ACTIONS:
        heard = Heard(question, graph, action.prefer) if action.prefer else first
        slots = action.match(heard)
        if slots is not None:
            return Draft(action, slots)
    return None


def resume(pending: Dict[str, Any], reply: str, facts: InventoryFacts) -> Optional[Draft]:
    """The draft with its open question answered, or None if [reply] does not."""
    action = BY_NAME.get(str(pending.get("name")))
    if action is None:
        return None
    slot = str(pending.get("asking") or "")
    value = _picked(pending.get("options") or [], slot, reply, facts)
    if value is None:
        value = action.fill(slot, Heard(reply, graph_for(facts), action.prefer))
    if value is None:
        return None
    return Draft(action, {**(pending.get("slots") or {}), slot: value})


def _picked(options: List[Dict[str, Any]], slot: str, reply: str, facts: InventoryFacts) -> Any:
    """What a tapped option stands for.

    Checked before the reply is read as language: a shelf called "Front" is an
    everyday word, but it was one of two things on offer.
    """
    said = reply.strip().lower()
    chosen = next(
        (o for o in options if said and said in {str(o.get("name", "")).lower(), str(o.get("barcode", "")).lower()}), None
    )
    if chosen is None:
        return None
    if slot == "products":
        product = facts.by_barcode(str(chosen.get("barcode") or ""))
        return [product.id] if product is not None else None
    return chosen["name"] if slot in {"customer", "location", "category", "supplier", "label"} else None


def revise(pending: Dict[str, Any], number: float, facts: InventoryFacts) -> Optional[Draft]:
    """"Make it 600", said to a card that is already up."""
    action = BY_NAME.get(str(pending.get("tool")))
    slots = pending.get("slots") or {}
    slot = next((s for s in ("amount", "limit", "quantity") if s in slots), None)
    if action is None or slot is None:
        return None
    changed = {**slots, slot: int(number) if slot == "quantity" else float(number)}
    if slot == "amount" and "percent" in changed:
        # "Make it 30" names the price itself, whatever was said before.
        changed.update(percent=None, way="to")
    return Draft(action, changed)


def settle(draft: Draft, facts: InventoryFacts) -> Outcome:
    outcome = draft.action.settle(draft.slots, graph_for(facts))
    draft.asking = outcome.slot if isinstance(outcome, Ask) else ""
    draft.options = outcome.options if isinstance(outcome, Ask) else []
    return outcome


def card(draft: Draft, proposal: Propose) -> Dict[str, Any]:
    """The pending action the app shows and, on Confirm, carries out."""
    return {
        "tool": draft.action.name,
        "runs": "app",
        "title": proposal.title,
        "confirm_label": proposal.confirm or draft.action.confirm,
        "fields": [{"label": label, "value": value} for label, value in proposal.fields],
        "targets": proposal.targets,
        "warning": proposal.warning,
        "args": proposal.args,
        "slots": draft.slots,
    }


def from_model(name: str, said: str, facts: InventoryFacts) -> Optional[Draft]:
    """An action the model chose, with the request re-read as if spoken.

    The model says *which* action and puts the request in plain English. Names
    and figures still go through the same reading, so it cannot invent one.
    """
    action = BY_NAME.get(name)
    if action is None:
        return None
    slots = action.match(Heard(said, graph_for(facts), action.prefer))
    return Draft(action, slots) if slots is not None else None


def catalogue() -> List[Dict[str, str]]:
    """What ``actions.json`` holds: the contract with the app."""
    return [
        {"name": a.name, "permission": a.permission, "feature": a.feature, "confirm": a.confirm, "example": a.example}
        for a in sorted(ACTIONS, key=lambda a: a.name)
    ]


def allowed(permission: str, permissions: Any) -> bool:
    if permissions is None:
        return False
    return "*" in permissions or not permission or permission in permissions


# ---------------------------------------------------------------------------
# The next step, offered with an answer
# ---------------------------------------------------------------------------

MAX_NEXT = 3


def next_steps(plan: Any, facts: InventoryFacts, permissions: Any) -> List[Dict[str, str]]:
    """Buttons that act on what an answer just showed.

    ``prompt`` is said to Nova and ends in a card, so a button can never do more
    than the same words would. ``open`` names a screen.
    """
    queries = list(getattr(plan, "queries", None) or [])
    if not queries or not facts.products:
        return []
    graph = graph_for(facts)
    out: List[Dict[str, str]] = []

    def say(label: str, prompt: str, permission: str, icon: str) -> None:
        if allowed(permission, permissions):
            out.append({"label": label, "prompt": prompt, "icon": icon})

    def go(label: str, screen: str) -> None:
        out.append({"label": label, "open": screen, "icon": "open"})

    for q in queries:
        statuses = set(q.statuses)
        if q.kind in {"receivables", "customers", "purchases"} and allowed("canViewInvoices", permissions):
            named = (q.scopes.get("customer") or [None])[0]
            owing = [o["name"] for o in _owing(graph)]
            # The answer ranks by what is overdue, so the button must too: "Green
            # Leaf owes the most" with "Remind Shree" under it is a mistake.
            late = [p.customer_name for p in facts.overdue_parties() if p.customer_name not in q.exclude_customers]
            first = next(iter(late or owing), None)
            who = named if named in owing else (first if not named and q.kind == "receivables" else None)
            if who:
                short = " ".join(who.split()[:2])
                say(f"Remind {short}", f"remind {who} to pay", "canViewInvoices", "remind")
                say("Record payment", f"record a payment from {who}", "canRecordPayments", "payment")
            elif named:
                say(f"Bill {named.split()[0]}", f"bill {named}", "canCreateInvoices", "bill")
        elif q.kind == "lookup" and q.products:
            p = q.products[0]
            if p.needs_reorder and p.suggested_reorder_qty > 0:
                say(f"Order {p.suggested_reorder_qty}", f"order {p.suggested_reorder_qty} units of {p.name}",
                    "canCreatePurchaseOrders", "order")
            say("Change price", f"change price of {p.name}", "canEditProducts", "price")
            if p.quantity > 0:
                say("Report damage", f"report damage of {p.name}", "canDamage", "damage")
        elif statuses & {"low", "out", "reorder"}:
            if not q.scopes and not q.excluded and not q.ranges and facts.needs_reorder:
                say("Order what's needed", "order what each low stock item needs", "canCreatePurchaseOrders", "order")
            go("Buy again", "reorder")
        elif statuses & {"expiring", "expired"} or q.kind == "expiry_loss":
            go("Expiry alerts", "expiryAlerts")
        elif statuses & {"dead", "overstocked"}:
            go("Stock not selling", "deadStock")
        elif statuses & {"low_margin", "loss"}:
            weak = facts.low_margin_products()
            if weak:
                say(f"Reprice {weak[0].name}", f"change price of {weak[0].name}", "canEditProducts", "price")
        elif q.kind == "group" and set(q.measures) & {"value", "cost_value"}:
            go("Stock value", "valuationTrends")
    unique = {(a["label"]): a for a in out}
    return list(unique.values())[:MAX_NEXT]
