"""The shop as a graph: products joined to everything they touch.

The fact layer knows each product's numbers. It does not know that "Amul" is a
supplier, that "Godown" is a shelf, or that Sharma Traders once bought Bisleri —
so a question that crosses one of those joins ("low stock from Metro", "who
bought X") had nowhere to go and was answered with the whole catalog instead.

This is the knowledge half of the KAG (knowledge-augmented generation) design:

    category ─┐                 ┌─ batch (expiry)
    supplier ─┼── product ──────┤
    location ─┘                 └─ invoice line ── invoice ── customer

It is built in memory from the same snapshot every other answer reads, so it
can never disagree with them, needs no graph database, and is thrown away with
the snapshot when stock changes.

`link` is the important method. It finds which of *this company's* names a
question mentions, using the company's own vocabulary, so nothing has to be
taught about any particular shop.
"""

from __future__ import annotations

import re
from collections import defaultdict
from dataclasses import dataclass, field
from typing import Any, Dict, Iterable, List, Optional, Sequence, Tuple

import naming
from facts import BatchFact, InventoryFacts, InvoiceFact, ProductFact

MAX_NGRAM = 12
TYPO_CUTOFF = 84

# When two names of the same length fit the same words, the broader one wins:
# "dairy" is the Dairy category before it is "Mother Dairy Curd".
_KIND_RANK = {"category": 0, "location": 1, "supplier": 2, "customer": 3, "product": 4}

# Trailing words that say what sort of business it is, not which one. "Sharma"
# should find "Sharma Traders".
_BUSINESS_SUFFIX = {
    "agency", "agencies", "and", "bazaar", "bros", "brothers", "co", "company", "corp",
    "corporation", "dealer", "dealers", "distributor", "distributors",
    "enterprise", "enterprises", "general", "group", "inc", "india", "industries", "kirana", "limited",
    "llp", "ltd", "mart", "private", "pvt", "retail", "shop", "sons", "stockist",
    "store", "stores", "super", "supermarket", "supplier", "suppliers", "supply", "trader", "traders",
    "trading", "vendor", "wholesale", "wholesaler", "wholesalers",
}

# Everyday inventory words. A shop may well have a category called "General" or
# a shelf called "Store"; on its own such a word is almost never that name.
COMMON_WORDS = {
    "all", "available", "back", "basic", "best", "box", "buy", "cash", "cost",
    "counter", "day", "front", "general", "good", "item", "items", "less", "low",
    "main", "margin", "more", "new", "other", "others", "out", "pack", "pcs",
    "piece", "price", "product", "products", "rate", "sale", "sell", "shop",
    "stock", "store", "total", "unit", "units", "value",
}

_TOKEN = re.compile(r"\d+\.\d+|[^\W_]+")
_THOUSANDS = re.compile(r"(?<=\d),(?=\d{2,3}\b)")


def words(text: str) -> List[str]:
    return _TOKEN.findall(_THOUSANDS.sub("", (text or "").lower()))


def stem(token: str) -> str:
    """Fold plurals together so "snack" finds the Snacks category."""
    if len(token) > 4 and token.endswith("ies"):
        return token[:-3] + "y"
    if len(token) > 3 and token.endswith("s") and not token.endswith("ss"):
        return token[:-1]
    return token


@dataclass
class Mention:
    """One of the company's own names, found in a question."""

    kind: str                       # category | supplier | location | customer | product
    name: str
    start: int                      # token span, end exclusive
    end: int
    products: List[ProductFact] = field(default_factory=list)
    said: str = ""                  # what the user typed, when it was a near miss


class KnowledgeGraph:
    def __init__(self, facts: InventoryFacts):
        self.facts = facts
        self.categories: Dict[str, List[ProductFact]] = defaultdict(list)
        self.suppliers: Dict[str, List[ProductFact]] = defaultdict(list)
        self.locations: Dict[str, List[ProductFact]] = defaultdict(list)
        self.batches: Dict[str, List[BatchFact]] = defaultdict(list)
        self.invoices: Dict[str, List[InvoiceFact]] = defaultdict(list)
        # product id -> {customer: units bought}, and the reverse edge.
        self.buyers: Dict[str, Dict[str, int]] = defaultdict(lambda: defaultdict(int))
        self.purchases: Dict[str, Dict[str, int]] = defaultdict(lambda: defaultdict(int))
        self._bought_from: Dict[str, str] = {}
        self._phrases: Dict[Tuple[str, ...], List[Mention]] = defaultdict(list)
        self._name_grams: Dict[Tuple[str, ...], List[ProductFact]] = defaultdict(list)
        self._build()

    # ------------------------------------------------------------------
    # Construction
    # ------------------------------------------------------------------

    def _build(self) -> None:
        by_name: Dict[str, ProductFact] = {}
        for p in self.facts.products:
            by_name.setdefault(p.name.strip().lower(), p)

        def product_for(pid: str, name: str) -> Optional[ProductFact]:
            return (self.facts.by_id(pid) if pid else None) or by_name.get(
                (name or "").strip().lower()
            )

        # Few shops fill in a preferred supplier, but every purchase invoice
        # says who the goods came from. The latest purchase wins.
        bought = [i for i in self.facts.invoices if i.invoice_type == "purchase" and i.vendor_name]
        for inv in sorted(bought, key=lambda i: i.invoice_date.timestamp() if i.invoice_date else 0):
            for line in inv.lines:
                product = product_for(line.product_id, line.product_name)
                if product is not None:
                    self._bought_from[product.id] = inv.vendor_name

        for p in self.facts.products:
            if (p.category or "").strip():
                self.categories[p.category.strip()].append(p)
            if self.supplier_of(p):
                self.suppliers[self.supplier_of(p)].append(p)
            shelves = {loc for loc in p.location_quantities if loc}
            if p.location:
                shelves.add(p.location)
            for loc in shelves:
                self.locations[loc].append(p)
            self._index_product(p)

        # Configured but still empty: "nothing in Snacks" is an answer, and a
        # different one from "I don't know what Snacks is".
        for c in self.facts.categories or []:
            self.categories.setdefault(str(c.get("name", "")).strip(), [])
        for loc in self.facts.known_locations:
            self.locations.setdefault(loc, [])
        self.categories.pop("", None)
        # A bill may spell a supplier in other capitals; that is not a second one.
        seen = {name.lower() for name in self.suppliers}
        for name in self.facts.supplier_names:
            if name and name.lower() not in seen:
                seen.add(name.lower())
                self.suppliers[name] = []

        for b in self.facts.batches:
            product = product_for(b.product_id, b.product_name)
            if product is not None:
                self.batches[product.id].append(b)

        for customer in self.facts.customers or []:
            if (customer.get("name") or "").strip():
                self.invoices.setdefault(customer["name"].strip(), [])
        for inv in self.facts.invoices:
            if not inv.is_sales:
                continue
            self.invoices[inv.customer_name].append(inv)
            if inv.status in {"cancelled", "draft", "refunded"}:
                continue
            for line in inv.lines:
                product = product_for(line.product_id, line.product_name)
                if product is None:
                    continue
                self.buyers[product.id][inv.customer_name] += line.quantity
                self.purchases[inv.customer_name][product.id] += line.quantity

        self._index_names("category", self.categories)
        self._index_names("location", self.locations)
        self._index_names("supplier", self.suppliers)
        self._index_names("customer", {name: [] for name in self.invoices})

    def _index_product(self, product: ProductFact) -> None:
        tokens = [stem(t) for t in words(product.name)]
        seen = set()
        for i in range(len(tokens)):
            for j in range(i + 1, min(len(tokens), i + MAX_NGRAM) + 1):
                gram = tuple(tokens[i:j])
                if gram not in seen:
                    seen.add(gram)
                    self._name_grams[gram].append(product)

    def _index_names(self, kind: str, names: Dict[str, List[ProductFact]]) -> None:
        shorts: Dict[Tuple[str, ...], List[str]] = defaultdict(list)
        for name, products in names.items():
            raw = words(name)
            full = tuple(stem(t) for t in raw)
            if not full:
                continue
            self._phrases[full].append(Mention(kind, name, 0, 0, products))
            if kind == "category":
                # "Mugs" for Mugs & Drinkware, "manga" for Manga & Graphic Novels.
                halves = re.split(r"\s*(?:&|,|/|\band\b)\s*", name, flags=re.IGNORECASE)
                for half in halves if len(halves) > 1 else ():
                    said = words(half)
                    if said and not all(naming.is_everyday(w) for w in said):
                        shorts[tuple(stem(t) for t in said)].append(name)
            if kind not in {"supplier", "customer"}:
                continue
            # "Green Leaf" for Green Leaf Supermarket, and "Shree Ganesh" for a
            # name six words long: any opening of two words or more, or a single
            # word when only the kind of business follows it.
            for size in range(1, len(raw)):
                lone = size == 1 and not all(w in _BUSINESS_SUFFIX for w in raw[1:])
                if raw[0] not in COMMON_WORDS and not lone:
                    shorts[tuple(stem(t) for t in raw[:size])].append(name)
        for short, owners in shorts.items():
            # "Sharma" is only a name for Sharma Traders while there is one Sharma.
            if len(owners) == 1:
                self._phrases[short].append(Mention(kind, owners[0], 0, 0, names[owners[0]]))

    # ------------------------------------------------------------------
    # Entity linking
    # ------------------------------------------------------------------

    def link(
        self, tokens: Sequence[str], prefer: Iterable[str] = (), skip: Iterable[int] = ()
    ) -> List[Mention]:
        """Every name in [tokens], longest first, never overlapping.

        [prefer] lists kinds the wording already points at — "supplied by Amul"
        means the supplier even though Amul also starts three product names.
        """
        stems = [stem(t) for t in tokens]
        taken = set(skip)
        rank = dict(_KIND_RANK)
        for kind in prefer:
            rank[kind] = -1
        found: List[Mention] = []

        for size in range(min(MAX_NGRAM, len(tokens)), 0, -1):
            for i in range(len(tokens) - size + 1):
                span = range(i, i + size)
                if any(k in taken for k in span):
                    continue
                gram = tuple(stems[i : i + size])
                best = self._best(gram, tokens[i : i + size], rank, tokens, i)
                if best is None:
                    continue
                found.append(Mention(best.kind, best.name, i, i + size, best.products))
                taken.update(span)
        return sorted(found, key=lambda m: m.start)

    def _best(
        self,
        gram: Tuple[str, ...],
        raw: Sequence[str],
        rank: Dict[str, int],
        tokens: Sequence[str],
        at: int,
    ) -> Optional[Mention]:
        if len(raw) == 1 and raw[0].startswith("zq"):
            known = naming.held(raw[0], self.facts)
            if known:
                return Mention("product", known[0], 0, 0, known[1])
        options = list(self._phrases.get(gram, ()))
        everyday = all(t in COMMON_WORDS or stem(t) in COMMON_WORDS for t in raw)
        if everyday:
            # "in Store", "General category" — said as a place or a group.
            before = tokens[at - 1] if at else ""
            after = tokens[at + len(raw)] if at + len(raw) < len(tokens) else ""
            named = before in {"in", "at", "from", "category", "location", "shelf"} or after in {
                "category", "location", "shelf", "mein", "me",
            }
            # Everyday words that are together the whole of a name, such as
            # "Main Store", are that name wherever they appear.
            whole = len(gram) > 1 and any(
                tuple(stem(w) for w in words(m.name)) == gram for m in options
            )
            options = options if (named or whole) and "stock" not in raw else []
        elif not all(re.fullmatch(r"[\d.]+", t) for t in raw):
            products = self._name_grams.get(gram)
            clear = any(not naming.is_everyday(t) and not t.isdigit() for t in raw)
            if products and not clear:
                products = [p for p in products if naming.meant(tokens, at, at + len(raw), p.name)]
            if products:
                options.append(Mention("product", " ".join(raw), 0, 0, products))
        if not options:
            return None
        return min(options, key=lambda m: rank[m.kind])

    def closest(self, token: str) -> Optional[str]:
        """The company's own word a typo most likely meant, or None."""
        if len(token) < 5 or token.isdigit():
            return None
        vocabulary = self._vocabulary()
        try:
            from rapidfuzz import process

            hit = process.extractOne(token, vocabulary, score_cutoff=TYPO_CUTOFF)
            return hit[0] if hit else None
        except ImportError:  # pragma: no cover - rapidfuzz is a requirement
            from difflib import get_close_matches

            near = get_close_matches(token, vocabulary, n=1, cutoff=TYPO_CUTOFF / 100)
            return near[0] if near else None

    def _vocabulary(self) -> List[str]:
        cached = getattr(self, "_vocab", None)
        if cached is None:
            cached = sorted(
                {
                    w
                    for name in (
                        *self.categories, *self.suppliers, *self.locations,
                        *self.invoices, *(p.name for p in self.facts.products),
                    )
                    for w in words(name)
                    if len(w) >= 5 and not w.isdigit() and w not in COMMON_WORDS
                }
            )
            self._vocab = cached
        return cached

    # ------------------------------------------------------------------
    # Edges
    # ------------------------------------------------------------------

    def supplier_of(self, product: ProductFact) -> str:
        """The set supplier, or whoever it was last bought from."""
        return (product.vendor_name or "").strip() or self._bought_from.get(product.id, "")

    def stock_at(self, product: ProductFact, locations: Sequence[str]) -> int:
        """Units of [product] on the named shelves, or its total for none."""
        if not locations:
            return product.quantity
        held = product.location_quantities
        if not held:
            return product.quantity if product.location in locations else 0
        return sum(held.get(loc, 0) for loc in locations)

    def groups(self, dimension: str) -> Dict[str, List[ProductFact]]:
        return {
            "category": self.categories,
            "supplier": self.suppliers,
            "location": self.locations,
        }.get(dimension, {})

    def names(self, dimension: str) -> List[str]:
        return sorted(self.invoices if dimension == "customer" else self.groups(dimension))


def graph_for(facts: Any) -> KnowledgeGraph:
    """The graph for a snapshot, built once and kept with it."""
    cached = getattr(facts, "_graph", None)
    if cached is None:
        cached = KnowledgeGraph(facts)
        try:
            facts._graph = cached
        except Exception:
            pass
    return cached
