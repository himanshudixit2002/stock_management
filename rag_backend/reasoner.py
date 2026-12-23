"""Run a plan over the shop graph and say what it found.

``planner`` decides *what* was asked; this module works it out. Every filter,
join and sum it performs is also recorded as a step with the count that came
out of it, so the thinking Nova shows is the working itself — there is no
separate, prettier story written for the screen.

No model is involved anywhere here. The same solver is offered to the model as
the ``query_inventory`` tool, so even a model-written answer gets its figures
from this code.
"""

from __future__ import annotations

from collections import Counter
from dataclasses import dataclass, field
from datetime import datetime, timezone
from typing import Any, Callable, Dict, List, Optional, Sequence, Tuple

import conversation
import naming
import deterministic as bank
import language
import money
import planner
from facts import LOW_MARGIN_PCT, InventoryFacts, ProductFact
from knowledge_graph import KnowledgeGraph, graph_for, stem, words
from planner import Plan, Query, Range

MAX_ROWS = 20
CHART_ROWS = 8


@dataclass
class Step:
    step: str
    detail: str = ""
    kind: str = "filter"

    def to_dict(self) -> Dict[str, Any]:
        out = {"step": self.step, "kind": self.kind}
        if self.detail:
            out["detail"] = self.detail
        return out


@dataclass
class Part:
    """The answer to one question."""

    text: str
    question: str = ""
    kind: str = "report"
    visual: Optional[Dict[str, Any]] = None
    items: Optional[List[Dict[str, Any]]] = None
    options: Optional[List[Dict[str, Any]]] = None
    steps: List[Step] = field(default_factory=list)
    suggestions: List[Dict[str, str]] = field(default_factory=list)
    used: Counter = field(default_factory=Counter)
    # Machine-readable result, for the model's query tool.
    data: Dict[str, Any] = field(default_factory=dict)


@dataclass
class Reasoned:
    parts: List[Part]
    unanswered: List[str] = field(default_factory=list)

    @property
    def text(self) -> str:
        if len(self.parts) == 1:
            body = self.parts[0].text
        else:
            body = "\n\n".join(f"#### {p.question}\n\n{p.text}" for p in self.parts)
        if self.unanswered:
            missed = " and ".join(f"“{q}”" for q in self.unanswered)
            body += (
                f"\n\n> **Not answered yet:** I couldn't work out {missed} from your "
                "records. Try asking that part on its own."
            )
        return body

    @property
    def steps(self) -> List[Step]:
        many = len(self.parts) + len(self.unanswered) > 1
        out: List[Step] = []
        if many:
            asked = [p.question for p in self.parts] + self.unanswered
            out.append(Step(f"Split into {len(asked)} questions", " · ".join(asked), "plan"))
        for part in self.parts:
            out.extend(part.steps)
        if many:
            total = len(self.parts) + len(self.unanswered)
            out.append(
                Step("Checked every part is answered", f"{len(self.parts)} of {total}", "verify")
            )
        return out

    @property
    def visual(self) -> Optional[Dict[str, Any]]:
        return next((p.visual for p in self.parts if p.visual), None)

    @property
    def items(self) -> Optional[List[Dict[str, Any]]]:
        return next((p.items for p in self.parts if p.items), None)

    @property
    def kind(self) -> str:
        return self.parts[0].kind if len(self.parts) == 1 else "report"

    @property
    def sections(self) -> Optional[List[Dict[str, Any]]]:
        if len(self.parts) < 2:
            return None
        return [
            {"title": p.question, "text": p.text, "visual": p.visual, "items": p.items}
            for p in self.parts
        ]

    def evidence(self, facts: InventoryFacts) -> Dict[str, Any]:
        used: Counter = Counter()
        for part in self.parts:
            used |= part.used
        return evidence(facts, used)


def evidence(facts: InventoryFacts, used: Dict[str, int]) -> Dict[str, Any]:
    """What an answer rests on: how many records, and how fresh they are."""
    return {
        "as_of": datetime.fromtimestamp(facts.generated_at, tz=timezone.utc).isoformat(),
        "records": [{"kind": k, "count": n} for k, n in used.items() if n],
    }


# ---------------------------------------------------------------------------
# Wording
# ---------------------------------------------------------------------------

_money = money.money


def _num(value: float) -> str:
    return f"{value:,.0f}" if float(value).is_integer() else f"{value:,.1f}"


def _plural(n: int, one: str, many: str = "") -> str:
    return f"{n:,} {one if n == 1 else (many or one + 's')}"


def _and(values: Sequence[str]) -> str:
    values = list(values)
    if len(values) < 2:
        return "".join(values)
    return ", ".join(values[:-1]) + " and " + values[-1]


def _sentence(question: str) -> str:
    """A sub-question as a heading: "what expires" -> "What expires"."""
    text = question.strip(" .,?!")
    return text[:1].upper() + text[1:]


_table = bank._table


# ---------------------------------------------------------------------------
# Measures
# ---------------------------------------------------------------------------

@dataclass(frozen=True)
class Measure:
    label: str
    value: Callable[[ProductFact, int], Optional[float]]
    format: str = "number"           # number | currency | percent | days
    additive: bool = False
    unit: str = ""

    def show(self, value: Optional[float]) -> str:
        if value is None:
            return "—"
        if self.format == "currency":
            return _money(value)
        if self.format == "percent":
            return f"{value:.1f}%"
        if self.format == "days":
            return f"{value:.0f} days"
        return _num(value)


def _margin_pct(p: ProductFact, _: int = 0) -> Optional[float]:
    """None when cost or price is missing: unknown is not zero."""
    if p.cost_price <= 0 or p.selling_price <= 0:
        return None
    return round(p.unit_margin / p.selling_price * 100, 1)


def _cover(p: ProductFact, _: int = 0) -> Optional[float]:
    return None if p.daily_burn_rate <= 0 or p.days_of_supply >= 999 else round(p.days_of_supply, 1)


MEASURES: Dict[str, Measure] = {
    # The int is the units being counted: the total, or one shelf's share.
    "stock": Measure("Stock", lambda p, n: n, additive=True, unit="units"),
    "value": Measure("Retail value", lambda p, n: n * p.selling_price, "currency", True),
    "cost_value": Measure("Cost value", lambda p, n: n * p.cost_price, "currency", True),
    "price": Measure("Price", lambda p, n: p.selling_price or None, "currency"),
    "cost": Measure("Cost price", lambda p, n: p.cost_price or None, "currency"),
    "margin": Measure("Margin", _margin_pct, "percent"),
    "sold": Measure("Sold", lambda p, n: p.units_out_window, additive=True, unit="sold"),
    "cover": Measure("Days of cover", _cover, "days"),
    "threshold": Measure("Minimum", lambda p, n: p.min_threshold, unit="units"),
}

_STATUS_EN = {
    "low": ("is low on stock", "are low on stock"),
    "out": ("is out of stock", "are out of stock"),
    "dead": ("hasn't sold in {days} days", "haven't sold in {days} days"),
    "overstocked": ("is overstocked", "are overstocked"),
    "reorder": ("needs reordering", "need reordering"),
    "expiring": ("expires within {days} days", "expire within {days} days"),
    "expired": ("has expired stock", "have expired stock"),
    "low_margin": (f"has a margin under {LOW_MARGIN_PCT:.0f}%", f"have a margin under {LOW_MARGIN_PCT:.0f}%"),
    "loss": ("sells at or below cost", "sell at or below cost"),
    "in_stock": ("is in stock", "are in stock"),
}
_STATUS_NOT = {
    "low": "is not low on stock",
    "out": "is not out of stock",
    "dead": "has sold in the last {days} days",
    "overstocked": "is not overstocked",
    "reorder": "doesn't need reordering yet",
    "expiring": "has nothing expiring within {days} days",
    "expired": "has no expired stock",
    "low_margin": f"keeps a margin of {LOW_MARGIN_PCT:.0f}% or more",
    "loss": "sells above cost",
    "in_stock": "is not in stock",
}
_STATUS_HI = {
    "low": "kam hain",
    "out": "khatam hain",
    "dead": "{days} din se nahi bike",
    "overstocked": "zaroorat se zyada hain",
    "reorder": "order karne chahiye",
    "expiring": "{days} din mein expire honge",
    "expired": "expire ho chuke hain",
    "low_margin": f"ka margin {LOW_MARGIN_PCT:.0f}% se kam hai",
    "loss": "cost ya usse kam pe bik rahe hain",
    "in_stock": "stock mein hain",
}
# One thing takes the singular: "Maggi kam hai", never "hain".
_STATUS_HI_ONE = {
    "low": "kam hai",
    "out": "khatam hai",
    "dead": "{days} din se nahi bika",
    "overstocked": "zaroorat se zyada hai",
    "reorder": "mangwana chahiye",
    "expiring": "{days} din mein expire hoga",
    "expired": "expire ho chuka hai",
    "low_margin": f"ka margin {LOW_MARGIN_PCT:.0f}% se kam hai",
    "loss": "cost ya usse kam pe bik raha hai",
    "in_stock": "stock mein hai",
}
_STATUS_STEP = {
    "low": "Kept what is at or below its minimum",
    "out": "Kept what is at zero",
    "dead": "Kept what has not sold in {days} days",
    "overstocked": "Kept what has over 90 days of cover",
    "reorder": "Kept what is below its reorder point",
    "expiring": "Kept what has a batch expiring within {days} days",
    "expired": "Kept what has an expired batch",
    "low_margin": f"Kept margins under {LOW_MARGIN_PCT:.0f}%",
    "loss": "Kept what sells at or below cost",
    "in_stock": "Kept what is in stock",
}


# ---------------------------------------------------------------------------
# Solver
# ---------------------------------------------------------------------------

class Solver:
    def __init__(self, graph: KnowledgeGraph, query: Query, hinglish: bool = False):
        self.graph = graph
        self.facts = graph.facts
        self.q = query
        self.hi = hinglish
        self.steps: List[Step] = []
        self.used: Counter = Counter()
        self.shelves = query.scopes.get("location", [])

    def solve(self) -> Optional[Part]:
        for wrong, right in self.q.corrections:
            self.step(f"Read “{wrong}” as {right.title()}", kind="link")
        if self.q.nearly:
            self.step(f"Didn't recognise “{self.q.unknown[0]}”", "answered without it", "link")
        handler = getattr(self, f"_{self.q.kind}")
        part: Optional[Part] = handler()
        if part is None:
            return None
        part.steps = self.steps
        part.used = self.used
        part.question = _sentence(self.q.text)
        if self.q.nearly:
            part.text += f"\n\n_I didn't recognise “{self.q.unknown[0]}”, so I answered without it._"
        return part

    def step(self, text: str, detail: str = "", kind: str = "filter") -> None:
        self.steps.append(Step(text, detail, kind))

    # ---------------- shared pieces ----------------

    def units(self, p: ProductFact) -> int:
        return self.graph.stock_at(p, self.shelves)

    def value(self, name: str, p: ProductFact) -> Optional[float]:
        return MEASURES[name].value(p, self.units(p))

    def days(self, status: str) -> int:
        days = planner.window_for(self.q, status)
        return min(days, self.facts.window_days) if status == "dead" else days

    def scoped(self) -> List[ProductFact]:
        """The products the question's names point at."""
        rows = list(self.facts.products)
        total = len(rows)
        for kind, label in (("category", "category"), ("supplier", "supplier"), ("location", "location")):
            names = self.q.scopes.get(kind)
            if not names:
                continue
            ids = {p.id for name in names for p in self.graph.groups(kind).get(name, ())}
            rows = [p for p in rows if p.id in ids]
            self.step(f"Followed the {label} link to {_and(names)}", f"{len(rows)} of {total} products", "link")
        for kind, names in self.q.excluded.items():
            out = {p.id for name in names for p in self.graph.groups(kind).get(name, ())}
            before = len(rows)
            rows = [p for p in rows if p.id not in out]
            self.step(f"Left out {_and(names)}", f"{len(rows)} of {before} products remain")
        for name in self.q.scopes.get("name", ()):
            wanted = [stem(w) for w in words(name)]
            rows = [p for p in rows if _contains([stem(w) for w in words(p.name)], wanted)]
            self.step(f"Matched products named “{name.title()}”", f"{len(rows)} of {total} products", "link")
        return rows

    def kept(self, rows: List[ProductFact], statuses: Optional[List[str]] = None) -> List[ProductFact]:
        """[rows] that meet every status and range in the question."""
        for status in self.q.statuses if statuses is None else statuses:
            before = len(rows)
            rows = self.with_status(rows, status)
            self.step(
                _STATUS_STEP[status].format(days=self.days(status)), f"{len(rows)} of {before}"
            )
        for condition in self.q.ranges:
            before = len(rows)
            unknown = sum(1 for p in rows if self.value(condition.field, p) is None)
            rows = [p for p in rows if condition.holds(self.value(condition.field, p))]
            detail = f"{len(rows)} of {before}"
            if unknown:
                detail += f" · {unknown} skipped, not recorded"
            self.step(f"Kept {self.range_text(condition)}", detail)
        return rows

    def with_status(self, rows: List[ProductFact], status: str) -> List[ProductFact]:
        if status == "low":
            return [p for p in rows if p.quantity <= p.min_threshold or self.units(p) <= 0]
        if status == "out":
            return [p for p in rows if self.units(p) <= 0]
        if status == "in_stock":
            return [p for p in rows if self.units(p) > 0]
        if status == "dead":
            ids = {p.id for p in self.facts.dead_stock_in_window(self.days("dead"))}
            return [p for p in rows if p.id in ids]
        if status == "overstocked":
            return [p for p in rows if p.health == "overstocked"]
        if status == "reorder":
            return [p for p in rows if p.needs_reorder]
        if status == "low_margin":
            ids = {p.id for p in self.facts.low_margin_products()}
            return [p for p in rows if p.id in ids]
        if status == "loss":
            return [p for p in rows if p.cost_price > 0 and 0 < p.selling_price <= p.cost_price]
        batches = self.expiring() if status == "expiring" else self.facts.expired_batches()
        ids = {b.id for b in batches}
        return [p for p in rows if any(b.id in ids for b in self.graph.batches.get(p.id, ()))]

    def expiring(self) -> List[Any]:
        return self.facts.expiring_soon(self.days("expiring"))

    def batches_for(self, p: ProductFact) -> List[Any]:
        """The batches of [p] the question is about, soonest first."""
        chosen = {b.id for b in (self.facts.expired_batches() if "expired" in self.q.statuses else self.expiring())}
        rows = [b for b in self.graph.batches.get(p.id, ()) if b.id in chosen]
        return sorted(rows, key=lambda b: b.days_until_expiry() if b.days_until_expiry() is not None else 9999)

    def range_text(self, r: Range) -> str:
        measure = MEASURES[r.field]
        noun = {"price": "priced", "stock": "with stock", "cost": "costing"}.get(
            r.field, f"with {measure.label.lower()}"
        )
        if r.low is not None and r.high is not None:
            return f"{noun} between {measure.show(r.low)} and {measure.show(r.high)}"
        if r.low is not None:
            return f"{noun} {'above' if r.strict else 'at least'} {measure.show(r.low)}"
        return f"{noun} {'below' if r.strict else 'at most'} {measure.show(r.high)}"

    def noun(self, n: int, adjective: str = "") -> str:
        """"3 Dairy products from Amul Distributors in Cold Room"."""
        words_ = [adjective] if adjective else []
        words_ += [_and([x.title() for x in self.q.scopes.get("name", [])])] if self.q.scopes.get("name") else []
        words_ += [_and(self.q.scopes["category"])] if self.q.scopes.get("category") else []
        text = " ".join([*words_, "product" if n == 1 else "products"])
        if self.q.scopes.get("supplier"):
            text += f" from {_and(self.q.scopes['supplier'])}"
        if self.shelves:
            text += f" in {_and(self.shelves)}"
        if self.q.excluded:
            text += f" outside {_and([n for names in self.q.excluded.values() for n in names])}"
        for r in self.q.ranges:
            text += f" ({self._range_hi(r)})" if self.hi else f" {self.range_text(r)}"
        return text

    def _range_hi(self, r: Range) -> str:
        measure = MEASURES[r.field]
        label = {"price": "rate", "stock": "stock", "cost": "laagat"}.get(r.field, measure.label.lower())
        if r.low is not None and r.high is not None:
            return f"{label} {measure.show(r.low)} se {measure.show(r.high)}"
        return f"{label} {measure.show(r.low)} se zyada" if r.low is not None else f"{label} {measure.show(r.high)} se kam"

    def predicate(self, n: int) -> str:
        if self.hi:
            wording = _STATUS_HI_ONE if n == 1 else _STATUS_HI
            said = [wording[s].format(days=self.days(s)) for s in self.q.statuses]
            return " aur ".join(said)
        said = [_STATUS_EN[s][0 if n == 1 else 1].format(days=self.days(s)) for s in self.q.statuses]
        return _and(said).replace("within 0 days", "today").replace("within 1 days", "by tomorrow")

    def chart(
        self, title: str, rows: Sequence[Tuple[str, Optional[float], str, str]], measure: Measure
    ) -> Optional[Dict[str, Any]]:
        """(label, value, secondary, tone) rows as a bar chart, if it shows anything."""
        shown = [r for r in rows if r[1] is not None][:CHART_ROWS]
        if len(shown) < 2 or not any(r[1] for r in shown):
            return None
        return bank._bar_chart_visual(
            title,
            [
                {"label": label, "value": round(float(value), 2), "secondary": note or None, "tone": tone}
                for label, value, note, tone in shown
            ],
            unit={"percent": "%", "days": "d"}.get(measure.format, measure.unit),
            format_kind={"currency": "currency", "days": "days"}.get(measure.format, "number"),
        )

    # ---------------- a set of products ----------------

    def _products(self) -> Optional[Part]:
        q = self.q
        if "dead" in q.statuses and not self.facts.history_is_reliable:
            # The bank explains missing history better than an empty list would.
            return Part(bank._dead_stock(self.facts, q.text), kind="no_history")
        scope = self.scoped()
        rows = self.kept(scope)
        self.used["products"] = len(rows) or len(scope)
        if {"expiring", "expired"} & set(q.statuses):
            self.used["batches"] = sum(len(self.batches_for(p)) for p in rows)

        if not rows:
            return Part(self._none(scope), kind="prose", data={"count": 0, "products": []})

        measure = q.measures[0] if q.measures else None
        if q.agg == "avg":
            return self._average(rows, measure or "price")
        counting_units = q.agg == "count" and measure == "stock" and not q.statuses
        if (q.agg == "sum" or counting_units) and measure and MEASURES[measure].additive:
            return self._total(rows, measure)
        if q.agg == "sum" and q.statuses and measure is None:
            return self._total(rows, "cost_value")
        if q.order and (measure or not q.statuses):
            return self._ranked(rows, measure or "stock")
        # "Value of Beverages" names a sum without saying total.
        if measure in {"value", "cost_value"} and not q.order:
            return self._total(rows, measure)
        return self._list(rows, measure, counted=q.agg == "count")

    def _none(self, scope: List[ProductFact]) -> str:
        everything = f"all {len(scope)}" if len(scope) != 1 else f"**{scope[0].name}**" if scope else ""
        if not scope:
            where = self.noun(2)
            if self.hi:
                return f"**{where}** mein abhi koi product nahi hai."
            return f"There are no {where} in your catalog."
        if not self.q.statuses:
            closest = ""
            if self.q.ranges:
                field_ = self.q.ranges[0].field
                values = [v for v in (self.value(field_, p) for p in scope) if v is not None]
                if values:
                    show = MEASURES[field_].show
                    closest = f" They run from **{show(min(values))}** to **{show(max(values))}**."
            ranges, self.q.ranges = self.q.ranges, []
            base = self.noun(2)
            self.q.ranges = ranges
            return f"No {base} {_and([self.range_text(r) for r in ranges])}." + closest
        if self.hi:
            return f"Aisa kuch nahi hai, **{len(scope)}** {self.noun(2)} dekhe."
        return f"No {self.noun(2)} {self.predicate(2)}. I checked {everything}."

    def _lead(self, rows: List[ProductFact]) -> str:
        n = len(rows)
        noun = self.noun(n)
        if not self.q.statuses:
            if self.hi:
                return f"**{n} {noun}** mile"
            return f"You have **{n} {noun}**"
        lead = f"**{n} {noun}** {self.predicate(n)}"
        if self.q.statuses == ["low"]:
            empty = sum(1 for p in rows if self.units(p) <= 0)
            if empty and n > empty:
                lead += (
                    f" — {empty} khatam, {n - empty} minimum se neeche"
                    if self.hi
                    else f" — {empty} out of stock, {n - empty} at or below minimum"
                )
        return lead

    def _list(self, rows: List[ProductFact], measure: Optional[str], counted: bool) -> Part:
        q = self.q
        expiry = bool({"expiring", "expired"} & set(q.statuses))
        if expiry:
            rows = sorted(rows, key=lambda p: (self.batches_for(p)[0].expiry_date or datetime.max.replace(tzinfo=timezone.utc)) if self.batches_for(p) else datetime.max.replace(tzinfo=timezone.utc))
        elif {"low", "out", "reorder"} & set(q.statuses):
            rows = sorted(rows, key=lambda p: (self.units(p) > 0, p.days_of_supply, self.units(p)))
        elif measure or q.ranges:
            key = measure or q.ranges[0].field
            rows = sorted(rows, key=lambda p: -(self.value(key, p) or 0))
        else:
            rows = sorted(rows, key=lambda p: p.name.lower())

        # Said first, so the answer is whole before the table: how many, which
        # ones, and the one thing worth doing about it.
        lead = self._lead(rows)
        advice = self._advice(rows)
        if len(rows) == 1 and not expiry:
            p = rows[0]
            text = f"{lead}: **{p.name}**, {self._stock_phrase(p)}.{advice}"
        elif q.agg == "sum" or counted and len(rows) > MAX_ROWS:
            text = f"{lead}.{advice}"
        else:
            text = f"{lead}{self._who(rows)}.{advice}{self._table_for(rows, measure)}"
        return Part(
            text,
            visual=self._list_visual(rows, measure),
            items=bank.item_rows(rows),
            suggestions=self._next_questions(rows),
            data={"count": len(rows), "products": [self._row(p) for p in rows[:MAX_ROWS]]},
        )

    def _who(self, rows: List[ProductFact]) -> str:
        """": **Milk** and **Atta**", or the first two of a longer list."""
        names = [f"**{p.name}**" for p in rows]
        if len(names) <= 3:
            return f": {_and(names)}"
        if self.hi:
            return f", jaise {names[0]} aur {names[1]}"
        return f", including {names[0]} and {names[1]}"

    def _stock_phrase(self, p: ProductFact) -> str:
        unit = p.unit or "units"
        n = self.units(p)
        if self.hi:
            return f"{'sirf ' if p.is_low_stock else ''}{n} bache hain" if n > 0 else "ek bhi nahi bacha"
        minimum = f"{p.min_threshold} minimum"
        return f"{n} {unit} left against a {minimum}" if n > 0 else f"none left, {minimum}"

    def _table_for(self, rows: List[ProductFact], measure: Optional[str]) -> str:
        q = self.q
        columns: List[Tuple[str, Callable[[ProductFact], str]]] = []
        if {"expiring", "expired"} & set(q.statuses):
            def when(p: ProductFact) -> str:
                batch = next(iter(self.batches_for(p)), None)
                days = batch.days_until_expiry() if batch else None
                if days is None:
                    return "—"
                if days < 0:
                    return f"{-days}d ago"
                return "today" if days == 0 else f"in {days}d"

            columns += [
                ("Expires", when),
                ("Batch units", lambda p: _num(sum(b.quantity for b in self.batches_for(p)))),
            ]
        extra = [m for m in ([measure] if measure else []) + [r.field for r in q.ranges] + q.measures if m]
        for name in dict.fromkeys(extra):
            if name != "stock":
                spec = MEASURES[name]
                columns.append((spec.label, lambda p, n=name, s=spec: s.show(self.value(n, p))))
        columns.append(("Stock", lambda p: _num(self.units(p))))
        if {"low", "out", "reorder", "expiring"} & set(q.statuses):
            columns.append(("Minimum", lambda p: _num(p.min_threshold)))
        if "reorder" in q.statuses:
            columns.append(("Order", lambda p: f"+{_num(p.suggested_reorder_qty)}"))
        elif {"low", "out"} & set(q.statuses):
            columns.append(("Lasts", bank._cover))
        if "dead" in q.statuses:
            columns.append(("Tied up", lambda p: _money(p.cost_value)))
        if not q.statuses and not extra:
            columns += [("Price", lambda p: _money(p.selling_price)), ("Status", lambda p: self._status_word(p))]
        body = [
            "| " + " | ".join([f"**{p.name}**", *(show(p) for _, show in columns)]) + " |"
            for p in rows[:MAX_ROWS]
        ]
        more = f"\n\n_{len(rows) - MAX_ROWS} more not shown._" if len(rows) > MAX_ROWS else ""
        return "\n\n" + _table(["Product", *(name for name, _ in columns)], body) + more

    def _status_word(self, p: ProductFact) -> str:
        if self.units(p) <= 0:
            return "Out of stock"
        return "Low" if p.is_low_stock else "OK"

    def _advice(self, rows: List[ProductFact]) -> str:
        """The one thing worth doing about it, when the data points at one."""
        statuses = set(self.q.statuses)
        if not statuses & {"low", "out", "reorder"}:
            return ""
        moving = [p for p in rows if p.daily_burn_rate > 0 and p.suggested_reorder_qty > 0]
        if not moving:
            return ""
        first = max(moving, key=lambda p: p.daily_burn_rate if self.units(p) <= 0 else p.daily_burn_rate / (1 + p.days_of_supply))
        if self.hi:
            return f" Pehle **{first.suggested_reorder_qty} {first.name}** mangwaiye."
        return f" Order **{first.suggested_reorder_qty} {first.name}** first."

    def _list_visual(self, rows: List[ProductFact], measure: Optional[str]) -> Optional[Dict[str, Any]]:
        q = self.q
        if len(rows) == 1:
            return bank._product_visual(rows[0])
        if {"expiring", "expired"} & set(q.statuses):
            return None
        name = measure or (q.ranges[0].field if q.ranges else None) or (
            "cost_value" if "dead" in q.statuses else "stock"
        )
        spec = MEASURES[name]
        low = bool({"low", "out", "reorder"} & set(q.statuses))

        def tone(p: ProductFact) -> str:
            if name != "stock":
                return "primary"
            if self.units(p) <= 0:
                return "danger"
            return "warning" if p.is_low_stock else "primary"

        title = "Stock against minimum" if low and name == "stock" else spec.label

        def note(p: ProductFact) -> str:
            if name != "stock":
                return p.category
            said = f"min {p.min_threshold}"
            if "reorder" in q.statuses:
                return f"{said} · order {_num(p.suggested_reorder_qty)}"
            if low and p.daily_burn_rate > 0 and self.units(p) > 0:
                return f"{said} · lasts {_plural(round(p.days_of_supply), 'day')}"
            return said

        chart = self.chart(title, [(p.name, self.value(name, p), note(p), tone(p)) for p in rows], spec)
        if chart and low and name == "stock":
            for item, p in zip(chart["items"], rows):
                item["target"] = p.min_threshold
            # Stock, minimum and how long it lasts are all on the bars now, so
            # the table would only say it again.
            chart["replaces_table"] = len(rows) <= CHART_ROWS
        return chart

    def _row(self, p: ProductFact) -> Dict[str, Any]:
        out = p.brief()
        out.update(category=p.category, supplier=self.graph.supplier_of(p) or None, location=p.location or None)
        if self.shelves:
            out["stock_here"] = self.units(p)
        return out

    def _total(self, rows: List[ProductFact], name: str) -> Part:
        spec = MEASURES[name]
        values = {p.id: float(self.value(name, p) or 0) for p in rows}
        total = sum(values.values())
        self.step(f"Added up {spec.label.lower()}", f"{_plural(len(rows), 'product')} = {spec.show(total)}", "compute")
        ranked = sorted(rows, key=lambda p: -values[p.id])
        noun = self.noun(len(rows))
        about = f"**{len(rows)} {noun}**" + (f" that {self.predicate(len(rows))}" if self.q.statuses else "")

        if name == "stock":
            text = (
                f"Kul **{_num(total)} units** hain, **{len(rows)}** products mein."
                if self.hi
                else f"You have **{_num(total)} units** across {about}."
            )
        elif name == "sold":
            text = f"{about} sold **{_num(total)} units** in the last {self.facts.window_days} days."
        else:
            cost = sum(self.units(p) * p.cost_price for p in rows)
            retail = sum(self.units(p) * p.selling_price for p in rows)
            if self.hi:
                text = f"{about} ki value **{_money(retail)}** hai (cost **{_money(cost)}**)."
            elif name == "cost_value":
                text = (
                    f"{about} {'holds' if len(rows) == 1 else 'hold'} **{_money(cost)}** at cost, "
                    f"worth **{_money(retail)}** at selling price."
                )
            else:
                text = (
                    f"{about} {'is' if len(rows) == 1 else 'are'} worth **{_money(retail)}** at selling "
                    f"price (**{_money(cost)}** at cost)."
                )
        if len(rows) > 1 and total > 0:
            body = [
                f"| **{p.name}** | {_num(self.units(p))} | {spec.show(values[p.id])} | {values[p.id] / total * 100:.0f}% |"
                for p in ranked[:MAX_ROWS]
            ]
            if name == "stock":
                body = [
                    f"| **{p.name}** | {_num(values[p.id])} | {values[p.id] / total * 100:.0f}% |"
                    for p in ranked[:MAX_ROWS]
                ]
                text += "\n\n" + _table(["Product", "Units", "Share"], body)
            else:
                text += "\n\n" + _table(["Product", "Stock", spec.label, "Share"], body)
            if len(rows) > MAX_ROWS:
                text += f"\n\n_{len(rows) - MAX_ROWS} smaller ones not shown._"
        return Part(
            text,
            visual=self.chart(spec.label, [(p.name, values[p.id], p.category, "primary") for p in ranked], spec),
            items=bank.item_rows(ranked) if self.q.statuses else None,
            suggestions=self._next_questions(rows),
            data={"measure": name, "total": round(total, 2), "count": len(rows)},
        )

    def _average(self, rows: List[ProductFact], name: str) -> Part:
        spec = MEASURES[name]
        known = [(p, v) for p in rows if (v := self.value(name, p)) is not None]
        if not known:
            return Part(f"None of those products has a {spec.label.lower()} on record, so there is nothing to average.", kind="prose")
        mean = sum(v for _, v in known) / len(known)
        skipped = len(rows) - len(known)
        self.step(
            f"Averaged {spec.label.lower()}",
            f"{_plural(len(known), 'product')}" + (f" · {skipped} without a figure left out" if skipped else ""),
            "compute",
        )
        ranked = sorted(known, key=lambda row: -row[1])
        noun = self.noun(len(known))
        text = f"The average {spec.label.lower()} across **{len(known)} {noun}** is **{spec.show(mean)}**"
        if len(known) > 1:
            text += (
                f", from {spec.show(ranked[-1][1])} (**{ranked[-1][0].name}**) "
                f"to {spec.show(ranked[0][1])} (**{ranked[0][0].name}**)"
            )
        text += "."
        if skipped:
            text += f" I left out {_plural(skipped, 'product')} with no figure recorded."
        return Part(
            text,
            visual=self.chart(spec.label, [(p.name, v, p.category, "primary") for p, v in ranked], spec),
            data={"measure": name, "average": round(mean, 2), "count": len(known), "skipped": skipped},
        )

    def _ranked(self, rows: List[ProductFact], name: str) -> Part:
        spec = MEASURES[name]
        known = [(p, v) for p in rows if (v := self.value(name, p)) is not None]
        if name == "sold":
            known = [(p, v) for p, v in known if v > 0 or self.q.order == "asc"]
        if not known:
            if self.hi:
                text = "Abhi bikri likhi nahi hai, isliye nahi bata sakti." if name == "sold" else (
                    f"Kisi product ka {spec.label.lower()} likha nahi hai, isliye nahi bata sakti."
                )
            elif name == "sold":
                text = "No sales are written down yet, so I can't tell. Record stock out as you sell and I can."
            else:
                text = f"No product has its {spec.label.lower()} written down, so I can't tell."
            return Part(text, kind="prose")
        ranked = sorted(known, key=lambda row: row[1], reverse=self.q.order != "asc")
        asked = min(self.q.limit or 1, planner.MAX_LIMIT)
        highest = self.q.order != "asc"
        self.step(
            f"Sorted by {spec.label.lower()}",
            "highest first" if highest else "lowest first",
            "compute",
        )
        top, value = ranked[0]
        word = {
            ("price", True): "most expensive", ("price", False): "cheapest",
            ("sold", True): "best seller", ("sold", False): "slowest seller",
        }.get((name, highest), f"{'highest' if highest else 'lowest'} {spec.label.lower()}")
        amount = spec.show(value) + (f" {spec.unit}" if spec.unit and name != "sold" else "")
        if name == "sold":
            amount = f"{_num(value)} sold in {self.facts.window_days} days"

        if asked == 1:
            tied = [p for p, v in ranked if v == value]
            who = _and([f"**{p.name}**" for p in tied[:4]])
            scope = self._scope_suffix()
            if self.hi:
                hindi = {
                    ("price", True): "sabse mehenga", ("price", False): "sabse sasta",
                    ("sold", True): "sabse zyada bikta hai", ("sold", False): "sabse kam bikta hai",
                }.get((name, highest), f"sabse {'zyada' if highest else 'kam'} {spec.label.lower()} wala")
                sold = f"{self.facts.window_days} din mein **{_num(value)}**"
                text = f"{who} {hindi}{'' if name == 'sold' else ' hai'}{scope}: {sold if name == 'sold' else f'**{amount}**'}."
            elif name in {"price", "sold"}:
                verb = "is" if len(tied) == 1 else "are"
                noun = "" if name == "sold" else (" product" if len(tied) == 1 else " products")
                text = f"{who} {verb} the {word}{noun}{scope} at **{amount}**."
            else:
                text = f"{who} {'has' if len(tied) == 1 else 'have'} the {word}{scope} at **{amount}**."
            runner = [row for row in ranked if row[1] != value][:4]
            if runner:
                body = [f"| **{p.name}** | {spec.show(v)} | {_num(self.units(p))} |" for p, v in ranked[: len(tied) + len(runner)]]
                text += "\n\n" + _table(["Product", spec.label, "Stock"], body)
            shown = ranked[: max(1, len(tied) + len(runner))]
        else:
            shown = ranked[:asked]
            noun = self.noun(len(shown))
            body = [
                f"| {i} | **{p.name}** | {spec.show(v)} | {_num(self.units(p))} |"
                for i, (p, v) in enumerate(shown, 1)
            ]
            if name == "price":
                opening = f"The {len(shown)} {word} {noun}"
            else:
                opening = f"{'Top' if highest else 'Bottom'} {len(shown)} {noun} by {'units sold' if name == 'sold' else spec.label.lower()}"
            text = (
                f"{opening}, starting with **{top.name}** at **{amount}**:\n\n"
                + _table(["#", "Product", spec.label, "Stock"], body)
            )
            if len(ranked) < asked:
                text += f"\n\n_Only {len(ranked)} have a figure to rank._"
        return Part(
            text,
            visual=self.chart(spec.label, [(p.name, v, p.category, "primary") for p, v in shown], spec),
            items=bank.item_rows([p for p, _ in shown]),
            suggestions=self._next_questions([p for p, _ in shown]),
            data={"measure": name, "ranked": [{**self._row(p), name: v} for p, v in shown]},
        )

    def _scope_suffix(self) -> str:
        noun = self.noun(1)
        if noun == "product":
            return ""
        bits = []
        if self.q.scopes.get("name"):
            bits.append(f"among {_and([n.title() for n in self.q.scopes['name']])} products")
        if self.q.scopes.get("category"):
            bits.append(f"in {_and(self.q.scopes['category'])}")
        if self.q.scopes.get("supplier"):
            bits.append(f"from {_and(self.q.scopes['supplier'])}")
        if self.shelves:
            bits.append(f"in {_and(self.shelves)}")
        if self.q.excluded:
            bits.append(f"outside {_and([n for names in self.q.excluded.values() for n in names])}")
        bits += [self.range_text(r) for r in self.q.ranges]
        return (" " + " ".join(bits)) if bits else ""

    def _next_questions(self, rows: List[ProductFact]) -> List[Dict[str, str]]:
        """Follow-ups inside the same scope, each one this module can answer."""
        q = self.q
        where = next(
            (f"{'from' if k == 'supplier' else 'in'} {q.scopes[k][0]}" for k in ("category", "supplier", "location") if q.scopes.get(k)),
            "",
        )
        if not where:
            return []
        chips = []
        if "reorder" not in q.statuses:
            chips.append({"label": f"Reorder {where}", "prompt": f"what needs reordering {where}"})
        if "low" not in q.statuses:
            chips.append({"label": f"Low stock {where}", "prompt": f"what is low on stock {where}"})
        if "value" not in q.measures:
            chips.append({"label": f"Stock value {where}", "prompt": f"total stock value {where}"})
        if "sold" not in q.measures and any(p.units_out_window for p in self.facts.products):
            chips.append({"label": f"Best sellers {where}", "prompt": f"top 5 best sellers {where}"})
        return chips[:3]

    # ---------------- one line per category, supplier or shelf ----------------

    def _group(self) -> Optional[Part]:
        q = self.q
        dimension = q.group_by or "category"
        rows = {p.id for p in self.kept(self.scoped())}
        chosen = q.scopes.get(dimension)
        name = q.measures[0] if q.measures else None
        if name is None or (q.statuses and name == "stock"):
            name = "count" if q.statuses or q.ranges else "value"
        spec = (
            Measure("Products", lambda p, n: 1, additive=True, unit="products")
            if name == "count"
            else MEASURES[name]
        )

        found: List[Tuple[str, float, List[ProductFact]]] = []
        unlabelled = 0
        for label, members in self.graph.groups(dimension).items():
            if chosen and label not in chosen:
                continue
            inside = [p for p in members if p.id in rows]
            values = []
            for p in inside:
                units = self.graph.stock_at(p, [label]) if dimension == "location" else self.units(p)
                v = spec.value(p, units)
                if v is not None:
                    values.append(float(v))
            if not values:
                if chosen:
                    found.append((label, 0.0, inside))
                continue
            found.append((label, sum(values) if spec.additive else sum(values) / len(values), inside))
        labelled = {p.id for members in self.graph.groups(dimension).values() for p in members}
        unlabelled = len(rows - labelled)
        if not found:
            what = f" that {self.predicate(2)}" if q.statuses else ""
            return Part(f"No {dimension} has products{what}.", kind="prose", data={"groups": []})

        found.sort(key=lambda g: g[1], reverse=q.order != "asc")
        total = sum(v for _, v, _ in found)
        self.used["products"] = len({p.id for _, _, ps in found for p in ps})
        self.step(f"Grouped by {dimension}", f"{_plural(len(found), dimension, _many(dimension))}", "compute")
        how = "Counted" if name == "count" else ("Added up" if spec.additive else "Averaged")
        self.step(f"{how} {spec.label.lower()} in each", "highest first" if q.order != "asc" else "lowest first", "compute")

        value = found[0][1]
        tied = [g[0] for g in found if g[1] == value]
        shown_value = f"{_num(value)} {'product' if value == 1 else 'products'}" if name == "count" else spec.show(value)
        if spec.unit and name in {"stock", "sold"}:
            shown_value += " units"
        share = f", {value / total * 100:.0f}% of the total" if spec.additive and total > 0 and len(found) > 1 and len(tied) == 1 else ""
        what = f" that {self.predicate(int(value) if name == 'count' else 2)}" if q.statuses else ""
        edge = "least" if q.order == "asc" else "most"
        who = _and([f"**{t}**" for t in tied[:4]])
        have = "has" if len(tied) == 1 else "each have" if len(tied) > 2 else "both have"
        if len(found) > 1 and chosen and not q.order:
            # Asked for these by name, so each one's figure is the answer.
            each = _and([f"**{g}** {_num(v) if name == 'count' else spec.show(v)}" for g, v, _ in found])
            text = f"{spec.label}{what}: {each}"
            text += f", **{_num(total) if name == 'count' else spec.show(total)}** together." if spec.additive else "."
        elif self.hi:
            text = f"{who} — {shown_value}{share}."
        elif name == "count":
            text = f"{who} {have} the {edge}: **{shown_value}**{what}{share}."
        elif name == "sold":
            sells = "sells" if len(tied) == 1 else "sell"
            text = f"{who} {sells} the {edge}: **{shown_value}** in {self.facts.window_days} days{share}."
        elif spec.additive:
            text = f"{who} {have} the {edge} {spec.label.lower()}: **{shown_value}**{share}."
        else:
            text = f"{who} {have} the {'lowest' if q.order == 'asc' else 'highest'} average {spec.label.lower()}: **{shown_value}**."
        limit = q.limit or MAX_ROWS
        head = [dimension.title(), spec.label if spec.additive else f"Avg {spec.label.lower()}"]
        body = []
        for name_, v, ps in found[:limit]:
            cells = [f"**{name_}**", _num(v) if name == "count" else spec.show(v)]
            if spec.additive and total > 0:
                cells.append(f"{v / total * 100:.0f}%")
            if name == "count":
                cells.append(", ".join(p.name for p in ps[:3]) + (f" +{len(ps) - 3}" if len(ps) > 3 else ""))
            else:
                cells.append(_num(len(ps)))
            body.append("| " + " | ".join(cells) + " |")
        if spec.additive and total > 0:
            head.append("Share")
        head.append("Which" if name == "count" else "Products")
        if len(found) > 1:
            text += "\n\n" + _table(head, body)
        notes = []
        if unlabelled:
            notes.append(f"{_plural(unlabelled, 'product')} without a {dimension} left out")
        if dimension == "location" and name == "count":
            notes.append("a product on two shelves counts on both")
        if notes:
            text += "\n\n_" + "; ".join(notes).capitalize() + "._"
        top = found[0][0]
        prep = "from" if dimension == "supplier" else "in"
        return Part(
            text,
            visual=self.chart(
                f"{spec.label} by {dimension}",
                [(g, v, _plural(len(ps), "product"), "primary") for g, v, ps in found[:limit]],
                spec,
            ),
            suggestions=[
                {"label": f"Low stock {prep} {top}", "prompt": f"what is low on stock {prep} {top}"},
                {"label": f"Best sellers {prep} {top}", "prompt": f"top 5 best sellers {prep} {top}"},
            ],
            data={"group_by": dimension, "measure": name, "groups": [{"name": g, "value": round(v, 2), "products": len(ps)} for g, v, ps in found[:limit]]},
        )

    # ---------------- named products ----------------

    def _compare(self) -> Optional[Part]:
        q = self.q
        products = q.products[:4]
        self.used["products"] = len(products)
        self.step("Found the products", _and([p.name for p in products]), "link")
        facts_ = [
            ("Stock", "stock", None), ("Price", "price", None), ("Cost price", "cost", None),
            ("Margin", "margin", "desc"), (f"Sold ({self.facts.window_days}d)", "sold", "desc"),
            ("Days of cover", "cover", None), ("Retail value", "value", None),
        ]
        rows = []
        for label, name, better in facts_:
            values = [self.value(name, p) for p in products]
            if all(v is None for v in values) or (name == "sold" and not any(values)):
                continue
            rows.append((label, name, better, values))
        self.step("Compared them line by line", ", ".join(r[0].lower() for r in rows), "compute")

        text = self._winner(products)
        table = _table(
            ["", *(p.name for p in products)],
            [f"| **{label}** | " + " | ".join(MEASURES[name].show(v) for v in values) + " |" for label, name, _, values in rows]
            + (["| **Supplier** | " + " | ".join(self.graph.supplier_of(p) or "—" for p in products) + " |"] if any(self.graph.supplier_of(p) for p in products) else []),
        )

        def best(better: Optional[str], values: List[Optional[float]]) -> Optional[int]:
            known = [v for v in values if v is not None]
            if better is None or len(known) < 2 or len(set(known)) == 1:
                return None
            target = max(known) if better == "desc" else min(known)
            return values.index(target) if known.count(target) == 1 else None

        return Part(
            text + "\n\n" + table,
            visual={
                "type": "comparison",
                "title": " vs ".join(p.name for p in products),
                "columns": [p.name for p in products],
                "rows": [
                    {
                        "label": label,
                        "values": values,
                        "format": MEASURES[name].format,
                        "best": best(better, values),
                    }
                    for label, name, better, values in rows
                ],
                # The card holds everything the table does.
                "replaces_table": True,
            },
            items=bank.item_rows(products),
            data={"products": [self._row(p) for p in products]},
        )

    def _winner(self, products: List[ProductFact]) -> str:
        q = self.q
        asked = [m for m in q.measures if m in MEASURES]
        if not asked:
            ranked = sorted(products, key=lambda p: -p.units_out_window)
            hinglish = language.is_hinglish("")
            if ranked[0].units_out_window > ranked[1].units_out_window and hinglish:
                lead = f"**{ranked[0].name}** zyada bikta hai, {self.facts.window_days} din mein **{ranked[0].units_out_window}**, doosra **{ranked[1].units_out_window}**"
            elif hinglish:
                lead = "Dono barabar bikte hain"
            elif ranked[0].units_out_window > ranked[1].units_out_window:
                lead = f"**{ranked[0].name}** sells faster ({ranked[0].units_out_window} vs {ranked[1].units_out_window} in {self.facts.window_days} days)"
            else:
                lead = "They sell at about the same pace"
            margins = [(p, _margin_pct(p)) for p in products]
            known = [m for m in margins if m[1] is not None]
            if len(known) == len(products) and len({m[1] for m in known}) > 1:
                top = max(known, key=lambda m: m[1])
                lead += (
                    f". Kamai **{top[0].name}** mein zyada hai, {top[1]:.1f}%"
                    if hinglish
                    else f", and **{top[0].name}** keeps the better margin at {top[1]:.1f}%"
                )
            return lead + "."
        out = []
        for name in asked:
            spec = MEASURES[name]
            values = [(p, self.value(name, p)) for p in products]
            known = [v for v in values if v[1] is not None]
            missing = [p.name for p, v in values if v is None]
            if len(known) < 2 or not q.order:
                line = " · ".join(f"**{p.name}** {spec.show(v)}" for p, v in values)
                out.append(f"{spec.label}: {line}.")
            elif len({v for _, v in known}) == 1:
                out.append(f"They are level on {spec.label.lower()} at **{spec.show(known[0][1])}**.")
            else:
                known.sort(key=lambda v: v[1], reverse=q.order != "asc")
                (top, best), (_, next_) = known[0], known[1]
                word = "lower" if q.order == "asc" else "higher"
                if len(known) > 2:
                    word = "lowest" if q.order == "asc" else "highest"
                out.append(f"**{top.name}** has the {word} {spec.label.lower()}: **{spec.show(best)}** vs {spec.show(next_)}.")
            if missing:
                out.append(f"{_and(missing)} has no {spec.label.lower()} recorded.")
        return " ".join(out)

    def _lookup(self) -> Optional[Part]:
        q = self.q
        p = q.products[0]
        self.used["products"] = 1
        self.step(f"Found {p.name}", " · ".join(x for x in (p.category, p.location) if x), "link")
        unit = p.unit or "units"
        said: List[str] = []
        for status in q.statuses:
            yes = bool(self.with_status([p], status))
            verdict = _STATUS_EN[status][0].format(days=self.days(status))
            self.step(_STATUS_STEP[status].format(days=self.days(status)).replace("Kept what", "Checked whether it"), "yes" if yes else "no")
            if status == "dead" and not self.facts.history_is_reliable:
                said.append(f"I can't tell whether **{p.name}** is selling: too few stock movements are recorded.")
            elif self.hi:
                state = _STATUS_HI_ONE[status].format(days=self.days(status))
                said.append(
                    f"Haan, **{p.name}** {state}, {self._stock_phrase(p)}."
                    if yes
                    else f"Nahi nahi, **{p.name}** theek hai, {self._stock_phrase(p)}."
                )
                if status == "reorder" and yes:
                    said.append(f"**{p.suggested_reorder_qty}** mangwa lijiye.")
                continue
            elif yes:
                said.append(f"Yes, **{p.name}** {verdict}: {self._stock_phrase(p)}.")
            else:
                denied = _STATUS_NOT[status].format(days=self.days(status))
                said.append(f"No, **{p.name}** {denied}: {self._stock_phrase(p)}.")
            if status == "reorder" and yes:
                said.append(f"I'd order **{p.suggested_reorder_qty} {unit}**.")
        # A product on its own ("is there any milk left") asks how much there is.
        for name in q.measures or ([] if q.statuses else ["stock"]):
            v = self.value(name, p)
            spec = MEASURES[name]
            self.step(f"Read {spec.label.lower()}", spec.show(v), "compute")
            if name == "stock" and self.shelves and not self.units(p):
                held = [f"**{k}** ({_num(n)})" for k, n in p.location_quantities.items() if n > 0]
                said.append(
                    f"**{p.name}** {_and(self.shelves)} mein nahi hai"
                    + (f", {_and(held)} mein hai." if held else ", kahin bhi nahi.")
                    if self.hi
                    else f"There is no **{p.name}** in {_and(self.shelves)}"
                    + (f". It is in {_and(held)}." if held else ", or anywhere else.")
                )
            elif name == "stock":
                n = self.units(p)
                where = _and(self.shelves)
                if self.hi:
                    said.append(
                        f"**{p.name}** {f'{where} mein ' if where else ''}khatam hai!"
                        if n <= 0
                        else f"{f'{where} mein ' if where else ''}**{p.name}** ke **{_num(n)} {unit}** hain"
                        + (", thoda kam hai." if p.is_low_stock and not where else ".")
                    )
                else:
                    said.append(f"You have **{_num(n)} {unit}** of **{p.name}**" + (f" in {where}" if where else "") + ".")
            elif name == "sold":
                said.append(
                    f"**{p.name}** {self.facts.window_days} din mein **{_num(v or 0)}** bike, roz kareeb {p.daily_burn_rate:.1f}."
                    if self.hi
                    else f"**{p.name}** sold **{_num(v or 0)} {unit}** in the last {self.facts.window_days} days, about {p.daily_burn_rate:.1f} a day."
                )
            elif name == "cover":
                said.append(
                    (
                        f"**{p.name}** kareeb **{v:.0f} din** aur chalega."
                        if v is not None
                        else f"**{p.name}** ki bikri record nahi hai, isliye kitne din chalega nahi bata sakti."
                    )
                    if self.hi
                    else f"At {p.daily_burn_rate:.1f} a day, **{p.name}** lasts about **{v:.0f} days**."
                    if v is not None
                    else f"I can't project how long **{p.name}** lasts: no sales are recorded in the last {self.facts.window_days} days."
                )
            elif name == "price":
                said.append(
                    f"**{p.name}** ka rate **{_money(p.selling_price)}** hai."
                    if self.hi
                    else f"**{p.name}** sells for **{_money(p.selling_price)}**."
                )
            elif name == "cost":
                if self.hi:
                    said.append(f"**{p.name}** aapko **{_money(p.cost_price)}** ka padta hai." if p.cost_price else f"**{p.name}** ka kharid rate likha nahi hai.")
                else:
                    said.append(f"**{p.name}** costs you **{_money(p.cost_price)}**." if p.cost_price else f"No cost price is recorded for **{p.name}**.")
            elif name == "threshold":
                said.append(f"The minimum for **{p.name}** is **{p.min_threshold} {unit}**; its reorder point works out at {p.reorder_point}.")
            elif v is None:
                said.append(f"**{p.name}** has no {spec.label.lower()} I can compute: cost or price is missing.")
            else:
                said.append(f"The {spec.label.lower()} of **{p.name}** is **{spec.show(v)}**.")
        if not said:
            return None
        return Part(
            " ".join(said), kind="product_detail", visual=bank._product_visual(p), data={"product": self._row(p)}
        )

    # ---------------- joins ----------------

    def _supplier_of(self) -> Part:
        said = []
        for p in self.q.products[:6]:
            supplier = self.graph.supplier_of(p)
            self.step(f"Followed {p.name} to its supplier", supplier or "none on record", "link")
            if not supplier:
                said.append(
                    f"**{p.name}** ka supplier abhi likha nahi hai."
                    if self.hi
                    else f"No supplier is set for **{p.name}**, and no purchase invoice names one."
                )
                continue
            others = len(self.graph.suppliers.get(supplier, [])) - 1
            more = f" They supply {_plural(others, 'other product')} too." if others > 0 else ""
            if self.hi:
                said.append(f"**{p.name}** **{supplier}** se aata hai" + (f", {p.lead_time_days} din lagte hain." if p.vendor_name else "."))
            elif p.vendor_name:
                said.append(f"**{supplier}** supplies **{p.name}**, with a lead time of {_plural(p.lead_time_days, 'day')}.{more}")
            else:
                said.append(f"You last bought **{p.name}** from **{supplier}**. It has no preferred supplier set.{more}")
        self.used["products"] = len(self.q.products)
        vendor = self.graph.supplier_of(self.q.products[0])
        return Part(
            " ".join(said),
            kind="product_detail" if len(self.q.products) == 1 else "prose",
            suggestions=[
                {"label": f"Everything from {vendor}", "prompt": f"products from {vendor}"},
                {"label": f"Reorder from {vendor}", "prompt": f"what needs reordering from {vendor}"},
            ] if vendor else [],
            data={"suppliers": {p.name: self.graph.supplier_of(p) for p in self.q.products}},
        )

    def _location_of(self) -> Part:
        said = []
        for p in self.q.products[:6]:
            shelves = {k: v for k, v in p.location_quantities.items() if k}
            if not shelves and p.location:
                shelves = {p.location: p.quantity}
            self.step(f"Followed {p.name} to its shelves", _and(list(shelves)) or "none set", "link")
            if not shelves:
                said.append(f"**{p.name}** ki jagah likhi nahi hai." if self.hi else f"No location is set for **{p.name}**.")
            elif len(shelves) == 1:
                place, n = next(iter(shelves.items()))
                said.append(
                    f"**{p.name}** **{place}** mein hai, {_num(n)} {p.unit or 'units'}."
                    if self.hi
                    else f"**{p.name}** is in **{place}**, {_num(n)} {p.unit or 'units'} there."
                )
            else:
                listed = _and([f"**{k}** ({_num(v)})" for k, v in sorted(shelves.items(), key=lambda kv: -kv[1])])
                said.append(f"**{p.name}** {listed} mein rakha hai." if self.hi else f"**{p.name}** is split across {listed}.")
        self.used["products"] = len(self.q.products)
        return Part(" ".join(said), kind="product_detail" if len(self.q.products) == 1 else "prose",
                    data={"locations": {p.name: p.location_quantities or p.location for p in self.q.products}})

    def _expiry_loss(self) -> Part:
        rows = {p.id: p for p in self.scoped()}
        batches = [
            (b, p) for p in rows.values() for b in self.graph.batches.get(p.id, ())
            if b.id in {x.id for x in self.expiring()}
        ]
        days = self.days("expiring")
        self.step(f"Found batches expiring within {days} days", _plural(len(batches), "batch", "batches"), "link")
        if not batches:
            return Part(f"Nothing is recorded as expiring within {days} days, so nothing is at risk.", kind="prose")
        cost = sum(b.quantity * p.cost_price for b, p in batches)
        retail = sum(b.quantity * p.selling_price for b, p in batches)
        self.step("Priced the units in each batch", f"{_money(cost)} at cost", "compute")
        self.used.update(products=len({p.id for _, p in batches}), batches=len(batches))
        batches.sort(key=lambda bp: -(bp[0].quantity * bp[1].cost_price))
        body = [
            f"| **{p.name}** | {_num(b.quantity)} | {b.days_until_expiry()}d | {_money(b.quantity * p.cost_price)} | {_money(b.quantity * p.selling_price)} |"
            for b, p in batches[:MAX_ROWS]
        ]
        spec = MEASURES["cost_value"]
        return Part(
            f"You'd lose **{_money(cost)}** at cost if none of it sells, and miss **{_money(retail)}** in sales. "
            f"That is {_plural(len(batches), 'batch', 'batches')} expiring within {days} days:\n\n"
            + _table(["Product", "Units", "Expires in", "Cost", "Sale value"], body),
            visual=self.chart("Cost at risk", [(p.name, b.quantity * p.cost_price, f"{b.days_until_expiry()}d left", "warning") for b, p in batches], spec),
            data={"cost_at_risk": round(cost, 2), "retail_at_risk": round(retail, 2)},
        )

    # ---------------- customers ----------------

    def _buyers(self) -> Part:
        p = self.q.products[0]
        buyers = sorted(self.graph.buyers.get(p.id, {}).items(), key=lambda kv: -kv[1])
        self.step(f"Followed {p.name} through its invoices", _plural(len(buyers), "customer"), "link")
        self.used.update(products=1, customers=len(buyers))
        if not buyers:
            return Part(
                f"**{p.name}** kisi bill mein nahi hai, isliye kisne liya nahi bata sakti."
                if self.hi
                else f"No sales invoice on file includes **{p.name}**, so I can't say who bought it.",
                kind="prose",
            )
        name, units = buyers[0]
        if len(buyers) == 1:
            text = f"**{name}** is the only customer who bought **{p.name}**: {_num(units)} {p.unit or 'units'}."
        else:
            body = [f"| **{c}** | {_num(n)} |" for c, n in buyers[:MAX_ROWS]]
            text = f"**{len(buyers)} customers** bought **{p.name}**, most of all **{name}** ({_num(units)}):\n\n" + _table(["Customer", "Units"], body)
        return Part(text, visual=self.chart(f"Units of {p.name} bought", [(c, n, "", "primary") for c, n in buyers], MEASURES["stock"]),
                    data={"buyers": dict(buyers)})

    def _purchases(self) -> Optional[Part]:
        names = self.q.scopes.get("customer", [])
        if not names:
            return None
        said = []
        for name in names[:3]:
            invoices = self.graph.invoices.get(name, [])
            bought = sorted(self.graph.purchases.get(name, {}).items(), key=lambda kv: -kv[1])
            owed = sum(i.outstanding for i in invoices)
            self.step(f"Followed {name} to their invoices", _plural(len(invoices), "invoice"), "link")
            self.used["invoices"] += len(invoices)
            self.used["customers"] += 1
            if not invoices:
                said.append(f"There are no sales invoices for **{name}** yet.")
                continue
            line = f"**{name}** has {_plural(len(invoices), 'invoice')} totalling **{_money(sum(i.grand_total for i in invoices))}**"
            line += f", with **{_money(owed)}** still unpaid." if owed > 0.01 else ", all paid."
            if bought:
                body = [f"| **{self.facts.by_id(pid).name}** | {_num(n)} |" for pid, n in bought[:MAX_ROWS] if self.facts.by_id(pid)]
                line += "\n\n" + _table(["Bought", "Units"], body)
            said.append(line)
        return Part("\n\n".join(said), kind="report", data={"customers": names})

    def _customers(self) -> Part:
        q = self.q
        billed = {
            name: sum(i.grand_total for i in rows if i.status not in {"cancelled", "draft", "refunded"})
            for name, rows in self.graph.invoices.items()
        }
        known = {p["name"] for p in self.facts.customers if p.get("name")} | set(billed)
        self.used.update(customers=len(known), invoices=sum(1 for i in self.facts.invoices if i.is_sales))
        self.step("Followed every sales invoice to its customer", _plural(len(known), "customer"), "link")
        if q.agg == "count" and not q.order:
            active = sum(1 for v in billed.values() if v > 0)
            return Part(
                f"You have **{_plural(len(known), 'customer')}**, {active} of them with sales invoices.",
                kind="prose", data={"customers": len(known)},
            )
        ranked = sorted(((n, v) for n, v in billed.items() if v > 0), key=lambda r: r[1], reverse=q.order != "asc")
        if not ranked:
            return Part("No sales invoices are on file yet, so there is nothing to rank customers by.", kind="prose")
        self.step("Added up what each was billed", "highest first" if q.order != "asc" else "lowest first", "compute")
        shown = ranked[: q.limit or 5]
        name, value = shown[0]
        body = [f"| **{n}** | {_money(v)} | {_plural(len(self.graph.invoices[n]), 'invoice')} |" for n, v in shown]
        return Part(
            f"**{name}** is your {'biggest' if q.order != 'asc' else 'smallest'} customer by billing: **{_money(value)}**."
            + ("\n\n" + _table(["Customer", "Billed", "On"], body) if len(shown) > 1 else ""),
            visual=self.chart("Billed by customer", [(n, v, "", "primary") for n, v in shown], MEASURES["value"]),
            data={"customers": [{"name": n, "billed": round(v, 2)} for n, v in shown]},
        )

    def _receivables(self) -> Optional[Part]:
        q = self.q
        parties = self.facts.overdue_parties()
        names = q.scopes.get("customer")
        self.step("Matched unpaid invoices to customers", _plural(len(parties), "customer") + " overdue", "link")
        if names:
            rows = []
            for name in names:
                invoices = [i for i in self.graph.invoices.get(name, []) if i.is_open_receivable]
                late = [i for i in invoices if i.is_overdue()]
                rows.append((name, sum(i.outstanding for i in invoices), sum(i.outstanding for i in late), invoices, late))
            self.used.update(customers=len(names), invoices=sum(len(r[3]) for r in rows))
            said = []
            for name, owed, overdue, invoices, late in rows:
                if self.hi:
                    late_by = max((i.days_overdue() for i in late), default=0)
                    said.append(
                        f"**{name}** ka kuch baki nahi hai, hisaab saaf!"
                        if owed <= 0.01
                        else f"**{name}** se **{_money(owed)}** lena hai"
                        + (f", **{late_by}** din se late hai." if late_by else ", par abhi time hai.")
                    )
                elif owed <= 0.01:
                    said.append(f"**{name}** owes nothing right now.")
                elif overdue <= 0.01:
                    said.append(f"**{name}** owes **{_money(owed)}** on {_plural(len(invoices), 'invoice')}, none of it overdue yet.")
                else:
                    oldest = max(i.days_overdue() for i in late)
                    extra = "" if abs(owed - overdue) < 0.01 else f" **{_money(overdue)}** of that is overdue."
                    said.append(f"**{name}** owes **{_money(owed)}** on {_plural(len(invoices), 'invoice')}, the oldest {_plural(oldest, 'day')} overdue.{extra}")
            self.step("Added up what each still owes", " · ".join(_money(r[1]) for r in rows), "compute")
            return Part(" ".join(said), kind="report", data={"owed": {r[0]: round(r[1], 2) for r in rows}})

        kept = [p for p in parties if p.customer_name not in q.exclude_customers]
        total = sum(p.overdue_amount for p in kept)
        self.used.update(customers=len(kept), invoices=sum(p.invoice_count for p in kept))
        if q.exclude_customers:
            paid = sum(p.overdue_amount for p in parties if p.customer_name in q.exclude_customers)
            who = _and(q.exclude_customers)
            self.step(f"Took out what {who} owes", _money(paid), "compute")
            if not kept:
                return Part(f"Nothing would be left overdue: **{who}** is the only one, at **{_money(paid)}**.", kind="prose")
            listed = _and([f"**{p.customer_name}** ({_money(p.overdue_amount)})" for p in kept[:5]])
            return Part(
                f"**{_money(total)}** would still be overdue once **{who}** pays their **{_money(paid)}**, from {listed}.",
                kind="report", data={"remaining": round(total, 2)},
            )
        if not kept:
            return Part("Kisi ka payment late nahi hai!" if self.hi else "No customer has an overdue payment today.", kind="prose")
        self.step("Added up what is overdue", _money(total), "compute")
        ranked = sorted(kept, key=lambda p: p.overdue_amount, reverse=q.order != "asc")
        if q.agg == "count" and not q.order:
            lead = f"**{_plural(len(kept), 'customer')}** {'owes' if len(kept) == 1 else 'owe'} you overdue money, **{_money(total)}** in all"
        else:
            top = ranked[0]
            lead = f"**{top.customer_name}** owes the {'least' if q.order == 'asc' else 'most'}: **{_money(top.overdue_amount)}**, {_plural(top.oldest_days, 'day')} overdue"
        if self.hi:
            first = ranked[0]
            lead = (
                f"**{len(kept)}** logon se **{_money(total)}** lena hai"
                if q.agg == "count" and not q.order
                else f"Sabse {'kam' if q.order == 'asc' else 'zyada'} **{first.customer_name}** se: "
                f"**{_money(first.overdue_amount)}**, {first.oldest_days} din se late"
            )
        ranked = ranked[: q.limit or MAX_ROWS]
        body = [f"| **{p.customer_name}** | {_money(p.overdue_amount)} | {p.oldest_days}d |" for p in ranked]
        return Part(
            lead + ".\n\n" + _table(["Customer", "Overdue", "Oldest"], body),
            visual=self.chart(
                "Overdue by customer",
                [(p.customer_name, p.overdue_amount, f"{p.oldest_days}d oldest", "danger" if p.oldest_days >= 30 else "warning") for p in ranked],
                MEASURES["value"],
            ),
            data={"total_overdue": round(total, 2), "customers": len(kept)},
        )

    # ---------------- a name the shop does not have ----------------

    def _unknown_customer(self) -> Part:
        said = " ".join(self.q.unknown).title()
        self.step(f"Looked for a customer called “{said}”", "none on your invoices", "link")
        owing = self.facts.overdue_parties()[:5]
        text = (
            f"**{said}** naam ka koi customer nahi mila." if self.hi else f"I don't have a customer called **{said}**."
        )
        if owing:
            listed = _and([f"**{p.customer_name}** ({_money(p.overdue_amount)})" for p in owing])
            text += f" Inka baki hai: {listed}." if self.hi else f" Overdue right now: {listed}."
        return Part(text, kind="prose")

    def _unknown_scope(self) -> Part:
        said = " ".join(self.q.unknown).title()
        self.step(f"Looked for “{said}”", "not a category, supplier or location here", "link")
        known = []
        for dimension, plural in (("category", "Categories"), ("supplier", "Suppliers"), ("location", "Locations")):
            names = self.graph.names(dimension)
            if names:
                more = f" and {len(names) - 8} more" if len(names) > 8 else ""
                known.append(f"- **{plural}:** {', '.join(names[:8])}{more}")
        return Part(
            f"I don't have a category, supplier or location called **{said}**, so I haven't guessed. "
            "Here's what I can look in:\n\n" + "\n".join(known),
            kind="prose",
            suggestions=[
                {"label": f"In {name}", "prompt": self.q.text.lower().replace(said.lower(), name)}
                for name in self.graph.names("category")[:3]
            ],
        )


def _contains(name: List[str], phrase: List[str]) -> bool:
    size = len(phrase)
    return any(name[i : i + size] == phrase for i in range(len(name) - size + 1))


def _many(dimension: str) -> str:
    return "categories" if dimension == "category" else f"{dimension}s"


# ---------------------------------------------------------------------------
# Entry points
# ---------------------------------------------------------------------------

_INVOICE_KINDS = {"receivables", "buyers", "purchases", "customers", "unknown_customer"}


def solve(query: Query, facts: InventoryFacts, *, can_view_invoices: bool = True) -> Optional[Part]:
    """Answer one query, or None when it is not something the graph can settle."""
    if query.kind in _INVOICE_KINDS:
        if not can_view_invoices:
            denied = bank._invoice_permission_denied(query.text)
            return Part(denied.text, question=_sentence(query.text), kind="prose",
                        steps=[Step("Checked your access to invoices", "not permitted", "verify")])
        if not facts.has_receivables_data:
            return _from_bank(query.text or "who owes me money", facts, can_view_invoices)
    return Solver(graph_for(facts), query, language.is_hinglish(query.text)).solve()


def _from_bank(
    question: str, facts: InventoryFacts, can_view_invoices: bool, **context: Any
) -> Optional[Part]:
    found = bank.answer(question, facts, can_view_invoices=can_view_invoices, **context)
    if found is None or found.clarification_options:
        return None
    counted = len(found.items or [])
    return Part(
        found.text,
        question=_sentence(question),
        kind=found.kind,
        visual=found.visual,
        items=found.items,
        steps=[
            Step(
                f"Looked up {_topic(question)}",
                _plural(counted, "product") if counted else "",
                "lookup",
            )
        ],
        used=Counter(products=counted),
    )


def _topic(question: str) -> str:
    kept = [w for w in words(question) if w not in planner._NEUTRAL]
    return " ".join(kept[:5]) or "your records"


def reason(
    plan: Plan,
    facts: InventoryFacts,
    *,
    can_view_invoices: bool = True,
    company_id: str = "default",
    business_type: str = "retail_store",
    history: Optional[List[Dict[str, str]]] = None,
    memory: Any = None,
    bank_tried: bool = False,
    last_resort: bool = False,
) -> Optional[Reasoned]:
    """Answer a planned message, or None to leave it to the answer bank.

    [bank_tried] says the bank has already passed on it, so a plain question it
    has no phrase for ("what is low on stock") is answered here instead.
    [last_resort] says the model cannot help either, so a question with one word
    nobody recognised is answered without it, and says so.

    A message with several questions is only taken on when at least two of them
    can be answered here; what is left goes in ``unanswered`` so the caller can
    ask the model for it, or admit it.
    """
    if not plan.queries or not facts.products:
        return None
    if not plan.multipart:
        query = plan.queries[0]
        ready = query.understood if bank_tried else query.specific
        ready = ready or (last_resort and query.nearly)
        part = solve(query, facts, can_view_invoices=can_view_invoices) if ready else None
        return Reasoned([part]) if part else None

    parts: List[Part] = []
    unanswered: List[str] = []
    chatty = 0
    for query in plan.queries:
        # One product's price, or who owes what, is a sentence; under a heading
        # of its own the bank's full report would bury it.
        ready = query.specific or (query.kind in {"lookup", "receivables"} and query.understood)
        part = solve(query, facts, can_view_invoices=can_view_invoices) if ready else None
        if part is None and not query.narrower_than_read:
            chatty += conversation.reply(naming.hold(query.text, facts), facts, business_type, history) is not None
            part = _from_bank(
                query.text, facts, can_view_invoices,
                company_id=company_id, business_type=business_type, history=history, memory=memory,
            )
        if part is None and (query.understood or query.nearly):
            part = solve(query, facts, can_view_invoices=can_view_invoices)
        if part is None:
            unanswered.append(query.text)
        elif all(part.text != seen.text for seen in parts):
            parts.append(part)
    if chatty == len(plan.queries):
        # "Who are you and what can you do?" is a conversation, not a report.
        return None
    if len(parts) + len(unanswered) < 2 or not parts:
        # Splitting bought nothing: "low stock, what is low" is one question.
        return Reasoned(parts) if parts and not unanswered else None
    return Reasoned(parts, unanswered)


def describe(plan: Plan) -> str:
    """One line on what was understood, for the first thinking step."""
    said = []
    for q in plan.queries:
        bits = [name for names in q.scopes.values() for name in names]
        bits += [p.name for p in q.products[:3]]
        bits += [s.replace("_", " ") + " stock" if s in {"low", "dead", "in"} else s.replace("_", " ") for s in q.statuses]
        bits += [MEASURES[m].label.lower() for m in q.measures if m in MEASURES]
        if q.group_by:
            bits.append(f"by {q.group_by}")
        if q.kind == "receivables":
            bits.insert(0, "unpaid invoices")
        said.append(" · ".join(dict.fromkeys(bits)))
    return "  |  ".join(s for s in said if s)


# ---------------------------------------------------------------------------
# The same solver, as a tool for the model
# ---------------------------------------------------------------------------

def query_inventory(args: Dict[str, Any], facts: InventoryFacts, *, can_view_invoices: bool = True) -> Dict[str, Any]:
    """Run a query the model wrote as structured arguments."""
    graph = graph_for(facts)
    q = Query(text="", specific=True)
    for dimension in ("category", "supplier", "location"):
        wanted = str(args.get(dimension) or "").strip()
        if not wanted:
            continue
        hit = next((m for m in graph.link(words(wanted), [dimension]) if m.kind == dimension), None)
        if hit is None:
            return {"error": f"no {dimension} called {wanted!r}", "known": graph.names(dimension)[:20]}
        q.scopes[dimension] = [hit.name]
    if args.get("name_contains"):
        q.scopes["name"] = [str(args["name_contains"]).lower()]
    q.statuses = [s for s in (args.get("status") or []) if s in _STATUS_EN]
    if args.get("within_days"):
        q.window = max(0, min(365, int(args["within_days"])))
    if args.get("range_field") in MEASURES and (args.get("min") is not None or args.get("max") is not None):
        q.ranges.append(Range(args["range_field"], args.get("min"), args.get("max"), strict=False))
    if args.get("measure") in MEASURES:
        q.measures = [args["measure"]]
    q.agg = {"total": "sum", "average": "avg", "count": "count"}.get(str(args.get("calculate") or ""))
    q.order = {"highest": "desc", "lowest": "asc"}.get(str(args.get("order") or ""))
    q.limit = max(1, min(int(args.get("limit") or 10), planner.MAX_LIMIT))
    if args.get("group_by") in {"category", "supplier", "location"}:
        q.group_by, q.kind = args["group_by"], "group"
    part = solve(q, facts, can_view_invoices=can_view_invoices)
    if part is None:
        return {"error": "that combination can't be computed"}
    return {**part.data, "how": [f"{s.step}: {s.detail}" if s.detail else s.step for s in part.steps]}


def unaddressed(question: str, answer: str, facts: InventoryFacts) -> List[str]:
    """Names from the question that a model's answer never got round to.

    The judge step of the loop. Asking about two things and being told about
    one is the most common way a fluent answer fails.
    """
    graph = graph_for(facts)
    said = {stem(w) for w in words(answer)}
    missed = []
    for query in planner.plan(question, graph).queries:
        for names in query.scopes.values():
            missed += [n for n in names if not {stem(w) for w in words(n)} & said]
        missed += [p.name for p in query.products if not {stem(w) for w in words(p.name)} & said]
    return list(dict.fromkeys(missed))
