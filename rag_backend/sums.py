"""The shop's figures: what was sold, who owes what, what the shop owes.

Every number an answer or an advice contains comes from here or from ``facts.py``.
Nothing in this file knows about words, languages or models.
"""

from __future__ import annotations

from collections import defaultdict
from dataclasses import dataclass, field
from datetime import date, timedelta
from typing import Any, Callable, Dict, Iterable, List, Optional, Sequence, Tuple

import facts as fact_layer
from facts import InventoryFacts, InvoiceFact, ProductFact, SaleLine


# ---------------------------------------------------------------------------
# Days
# ---------------------------------------------------------------------------


@dataclass(frozen=True)
class Days:
    """From one day to another, both in it, and what to hold them against."""

    start: date
    end: date
    name: str = "today"                  # one of ``asks.WHEN``
    count: int = 0                       # for "the last 10 days"

    @property
    def one(self) -> bool:
        return self.start == self.end

    @property
    def length(self) -> int:
        return (self.end - self.start).days + 1

    def holds(self, day: date) -> bool:
        return self.start <= day <= self.end


def days_for(name: str, count: int = 0, today: Optional[date] = None) -> Days:
    """The days a word stands for. Weeks begin on Monday, as in the app's reports."""
    now = today or fact_layer.today()
    monday, first = now - timedelta(days=now.weekday()), now.replace(day=1)
    if name == "yesterday":
        return Days(now - timedelta(days=1), now - timedelta(days=1), name)
    if name == "day_before":
        return Days(now - timedelta(days=2), now - timedelta(days=2), name)
    if name == "this_week":
        return Days(monday, now, name)
    if name == "last_week":
        return Days(monday - timedelta(days=7), monday - timedelta(days=1), name)
    if name == "this_month":
        return Days(first, now, name)
    if name == "last_month":
        end = first - timedelta(days=1)
        return Days(end.replace(day=1), end, name)
    # April to March, as the taxman counts it, and the Reports page.
    april = date(now.year if now.month >= 4 else now.year - 1, 4, 1)
    if name == "this_year":
        return Days(april, now, name)
    if name == "last_year":
        return Days(april.replace(year=april.year - 1), april - timedelta(days=1), name)
    if name == "last_days":
        n = max(1, min(count or 30, fact_layer.BILL_DAYS))
        return Days(now - timedelta(days=n - 1), now, name, n)
    if name == "all":
        return Days(now - timedelta(days=fact_layer.BILL_DAYS), now, name)
    return Days(now, now, "today")


def too_old(days: Days) -> bool:
    """Whether some of these days are further back than bills are read."""
    return days.start < fact_layer.today() - timedelta(days=fact_layer.BILL_DAYS)


def before(days: Days) -> Optional[Days]:
    """The same stretch just before, for "more than yesterday". None when that says little.

    The same days as on the Reports page (``ReportRange.before``)."""
    if days.name == "all":
        return None
    if days.name == "today":
        return days_for("yesterday", today=days.end)
    n, until = days.length, days.start - timedelta(days=1)
    if days.name == "this_week":
        found = Days(days.start - timedelta(days=7), days.end - timedelta(days=7), "before", n)
    elif days.name in {"this_month", "this_year"}:
        # As far into last month as this one has got, or every first of the month is a bad
        # month. February has no 31st: then it is all of February.
        start = until.replace(day=1) if days.name == "this_month" else days.start.replace(year=days.start.year - 1)
        found = Days(start, min(start + timedelta(days=n - 1), until), "before", n)
    elif days.name == "last_month":
        found = Days(until.replace(day=1), until, "before", until.day)
    else:
        found = Days(days.start - timedelta(days=n), until, "before", n)
    return None if too_old(found) else found


# ---------------------------------------------------------------------------
# Sales
# ---------------------------------------------------------------------------


@dataclass
class Row:
    """What one thing in a list came to."""

    key: str
    name: str
    units: int = 0
    paid: float = 0.0
    profit: float = 0.0
    bills: int = 0
    # Some of it has no cost at all, and is not in the profit.
    cost_missing: bool = False
    # Some of it had no buying price and counts as if it had cost nothing.
    at_most: bool = False
    _on: set = field(default_factory=set, repr=False)

    @property
    def sure(self) -> bool:
        """Whether [profit] is the whole truth."""
        return not self.cost_missing and not self.at_most

    def earn(self, line: SaleLine) -> None:
        if line.profit is None:
            self.cost_missing = True
        else:
            self.profit += line.profit
            self.at_most = self.at_most or line.free

    def add(self, line: SaleLine) -> None:
        self.units += line.units
        self.paid += line.paid
        self.earn(line)
        if line.bill and line.units > 0:
            self._on.add(line.bill)
            self.bills = len(self._on)


@dataclass
class Sales:
    days: Days
    total: Row
    rows: List[Row] = field(default_factory=list)
    per: str = ""
    # Goods that went out with no bill, when there are bills as well.
    without_bill: float = 0.0
    # No bills at all: what left the shelf, at the selling price.
    from_stock: bool = False
    # Money that came in, by how it was paid, whichever day the bill was from.
    received: Dict[str, float] = field(default_factory=dict)
    # Of these bills, still to be paid.
    on_credit: float = 0.0


@dataclass(frozen=True)
class Only:
    """Which sales are asked about. Empty means all of them."""

    products: frozenset = frozenset()
    customer: str = ""

    def takes(self, line: SaleLine) -> bool:
        if self.products and line.product_id not in self.products:
            return False
        return not self.customer or line.customer == self.customer


def _lines(facts: InventoryFacts, days: Days) -> Tuple[List[SaleLine], List[SaleLine]]:
    """(on bills, without one) in these days."""
    billed = [ln for i in facts.invoices for ln in i.lines if days.holds(ln.day)]
    return billed, [ln for ln in facts.loose_sales if days.holds(ln.day)]


PER: Dict[str, Callable[[SaleLine, Optional[ProductFact]], Tuple[str, str]]] = {
    "product": lambda ln, p: (ln.product_id or ln.name, p.name if p else ln.name),
    "category": lambda ln, p: ((p.counts_in,) * 2 if p else ("", "No category")),
    "brand": lambda ln, p: ((p.brand,) * 2 if p and p.brand else ("", "No brand")),
    "supplier": lambda ln, p: ((p.vendor_name,) * 2 if p and p.vendor_name else ("", "No supplier")),
    "customer": lambda ln, p: ((ln.customer,) * 2 if ln.customer else ("", "Walk-in customers")),
    "place": lambda ln, p: ((ln.place,) * 2 if ln.place else ("", "Place not written down")),
    "day": lambda ln, p: (ln.day.isoformat(), ln.day.isoformat()),
    "weekday": lambda ln, p: (str(ln.day.weekday()),) * 2,
    "month": lambda ln, p: (f"{ln.day:%Y-%m}",) * 2,
}


def sales(facts: InventoryFacts, days: Days, only: Only = Only(), per: str = "", by_bills: bool = False) -> Sales:
    """What was sold in [days], and what each product, customer or day came to.

    Days without a single bill are told by what left the shelf, unless [by_bills]."""
    billed, loose = _lines(facts, days)
    narrowed = bool(only.products or only.customer)
    billed, loose = [ln for ln in billed if only.takes(ln)], [ln for ln in loose if only.takes(ln)]
    bills = [i for i in facts.invoices if i.counts and i.at is not None and days.holds(fact_layer.local_day(i.at))]
    from_stock = not by_bills and not billed and bool(loose) and not any(i.is_sale for i in bills)

    # A product is counted wherever it went out. Money is what is on the bills,
    # as in the app's reports, and what left without one is said beside it.
    counted = [*billed, *loose]
    total = Row("", "")
    for line in counted if from_stock or only.products else billed:
        total.add(line)
    result = Sales(days, total, per=per, from_stock=from_stock)
    if not narrowed:
        if not from_stock:
            total.paid = sum(i.total for i in bills if i.is_sale) - sum(i.total for i in bills if i.kind == "creditNote")
            total.bills = sum(1 for i in bills if i.is_sale)
            result.without_bill = sum(ln.paid for ln in loose)
            for line in loose:
                total.earn(line)                 # earned all the same, as on the Reports page
            result.on_credit = sum(i.owing for i in bills if i.is_sale)
        for invoice in facts.invoices:
            if invoice.is_sale and invoice.counts:
                for day, amount, how in invoice.payments:
                    if days.holds(day):
                        result.received[how] = result.received.get(how, 0.0) + amount
    if per:
        rows: Dict[str, Row] = {}
        for line in counted if per in {"product", "category", "brand", "supplier"} or from_stock else billed:
            if per == "product" and not line.product_id and line.units == 0:
                continue
            key, name = PER[per](line, facts.by_id(line.product_id))
            rows.setdefault(key, Row(key, name)).add(line)
        if per in {"day", "weekday", "month"} and not from_stock and not narrowed:
            for line in loose:
                key, name = PER[per](line, None)
                rows.setdefault(key, Row(key, name)).earn(line)
        result.rows = sorted(rows.values(), key=lambda r: (-r.paid, r.name.lower()))
    return result


def held(facts: InventoryFacts, times: Sequence[Days], only: Only = Only(), per: str = "") -> List[Sales]:
    """The sales of several times, to hold against each other: all counted the same way.

    With bills in one week and none in the next, one would be bills and the other whatever
    left the shelf, and "half as much" would mean nothing."""
    found = [sales(facts, d, only, per) for d in times]
    if any(s.from_stock for s in found) and any(s.total.bills for s in found):
        found = [sales(facts, d, only, per, by_bills=True) for d in times]
    return found


def came_in(facts: InventoryFacts, days: Days, only: Only = Only()) -> List[Row]:
    """Goods that arrived, the most first."""
    rows: Dict[str, Row] = {}
    for got in facts.arrivals:
        if days.holds(got.day) and (not only.products or got.product_id in only.products):
            p = facts.by_id(got.product_id)
            row = rows.setdefault(got.product_id, Row(got.product_id, p.name if p else got.name))
            row.units += got.units
            row.paid += got.units * (p.cost_price if p else 0.0)
    return sorted(rows.values(), key=lambda r: (-r.units, r.name.lower()))


@dataclass
class Payment:
    day: date
    party: str
    amount: float
    how: str


def paid_in(facts: InventoryFacts, days: Days, customer: str = "") -> List[Payment]:
    """Money customers paid, the newest first, whichever day the bill was from."""
    found = [Payment(day, i.party, amount, how) for i in facts.invoices if i.is_sale and i.counts and (not customer or i.party == customer)
             for day, amount, how in i.payments if days.holds(day) and amount]
    return sorted(found, key=lambda p: (-p.day.toordinal(), -p.amount))


def spent(facts: InventoryFacts, days: Days) -> List[Row]:
    """What was spent, by what for, the most first."""
    rows: Dict[str, Row] = {}
    for e in facts.expenses or []:
        if days.holds(e.day):
            row = rows.setdefault(e.head.lower(), Row(e.head.lower(), e.head))
            row.paid += e.amount
            row.units += 1
    return sorted(rows.values(), key=lambda r: (-r.paid, r.name))


def of_products(products: Iterable[ProductFact]) -> Only:
    return Only(products=frozenset(p.id for p in products))


# ---------------------------------------------------------------------------
# Who has to pay whom
# ---------------------------------------------------------------------------


@dataclass
class Due:
    party_id: str
    party: str
    amount: float = 0.0
    late: float = 0.0
    days_late: int = 0
    bills: List[InvoiceFact] = field(default_factory=list)


def _dues(bills: Sequence[InvoiceFact]) -> List[Due]:
    found: Dict[str, Due] = {}
    for bill in bills:
        if bill.owing <= 0:
            continue
        due = found.setdefault(bill.party_id or bill.party.lower(), Due(bill.party_id, bill.party or "Walk-in customer"))
        late = bill.days_late()
        due.amount = round(due.amount + bill.owing, 2)
        due.late = round(due.late + (bill.owing if late else 0.0), 2)
        due.days_late = max(due.days_late, late)
        due.bills.append(bill)
    return sorted(found.values(), key=lambda d: (-d.amount, d.party.lower()))


def owed_to_shop(facts: InventoryFacts, customer: str = "", late_only: bool = False) -> List[Due]:
    """Everyone who still has to pay, the most first. Late or not: money is owed from the day of the bill."""
    found = [d for d in _dues([i for i in facts.invoices if i.is_sale]) if not customer or d.party == customer]
    return sorted((d for d in found if d.late > 0), key=lambda d: (-d.late, d.party.lower())) if late_only else found


def owed_by_shop(facts: InventoryFacts, supplier: str = "") -> List[Due]:
    """What the shop still has to pay on its purchase bills."""
    return [d for d in _dues([i for i in facts.invoices if i.kind == "purchase"]) if not supplier or d.party == supplier]


def has_purchase_bills(facts: InventoryFacts) -> bool:
    return any(i.kind == "purchase" for i in facts.invoices)


# ---------------------------------------------------------------------------
# What stands on the shelves
# ---------------------------------------------------------------------------


def stock_at(p: ProductFact, places: Sequence[str]) -> int:
    """How many are at [places], or in the whole shop."""
    return sum(p.location_quantities.get(place, 0) for place in places) if places else p.quantity


def worth(products: Iterable[ProductFact], places: Sequence[str] = ()) -> Dict[str, Any]:
    """What goods would sell for, and what they cost."""
    rows = list(products)
    return {
        "selling": sum(max(0, stock_at(p, places)) * p.selling_price for p in rows),
        "buying": sum(max(0, stock_at(p, places)) * p.cost_price for p in rows),
        "units": sum(max(0, stock_at(p, places)) for p in rows),
        "no_cost": sum(1 for p in rows if p.cost_price <= 0 and p.quantity > 0),
    }


def by_group(facts: InventoryFacts, kind: str) -> Dict[str, List[ProductFact]]:
    """Products by category, supplier, brand or place. Those without one are left out."""
    found: Dict[str, List[ProductFact]] = defaultdict(list)
    for p in facts.products:
        names = (
            [k for k, v in p.location_quantities.items() if k and v > 0] if kind == "place"
            else [{"category": p.counts_in, "supplier": p.vendor_name, "brand": p.brand}.get(kind, "")]
        )
        for name in names:
            if name:
                found[name].append(p)
    return dict(sorted(found.items(), key=lambda kv: kv[0].lower()))
